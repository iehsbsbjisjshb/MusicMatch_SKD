import EventEmitter from 'node:events';
import { PassThrough } from 'node:stream';
import test from 'node:test';
import assert from 'node:assert/strict';
import { AudioPlayerStatus, VoiceConnectionStatus } from '@discordjs/voice';
import { VoiceEngine } from '../src/voiceEngine.js';

function createFakeSpawn(startedArgs) {
  return (cmd, args) => {
    startedArgs.push({ cmd, args });
    const proc = new EventEmitter();
    proc.stdout = new PassThrough();
    proc.stderr = new PassThrough();
    proc.killed = false;
    proc.exitCode = null;
    proc.signalCode = null;
    proc.kill = (sig = 'SIGTERM') => {
      proc.killed = true;
      proc.signalCode = sig;
      proc.stdout.end();
      proc.stderr.end();
      proc.emit('exit', null, sig);
      return true;
    };
    return proc;
  };
}

function createMockPlayer(initialStatus = AudioPlayerStatus.Idle) {
  const player = new EventEmitter();
  player.state = { status: initialStatus };
  player.playCalls = 0;
  player.stopCalls = 0;
  player.lastResource = null;

  player.play = (resource) => {
    player.playCalls += 1;
    player.lastResource = resource;
    // Mirror @discordjs/voice: play() transitions directly to Buffering (never emits Idle)
    const prev = player.state;
    player.state = { status: AudioPlayerStatus.Buffering, resource };
    player.emit(AudioPlayerStatus.Buffering, prev, player.state);
  };

  player.stop = (force = false) => {
    player.stopCalls += 1;
    if (player.state.status === AudioPlayerStatus.Idle) {
      return false;
    }
    const prev = player.state;
    player.state = { status: AudioPlayerStatus.Idle };
    if (force) {
      player.emit(AudioPlayerStatus.Idle, prev, player.state);
    }
    return true;
  };

  return player;
}

function attachTestSession(engine, guildId = 'g1', { initialStatus = AudioPlayerStatus.Playing } = {}) {
  const player = createMockPlayer(initialStatus);
  const notifications = [];

  const session = {
    guildId,
    channelId: 'vc-1',
    connection: { state: { status: VoiceConnectionStatus.Ready }, destroy() {} },
    player,
    ffmpeg: null,
    resource: null,
    idleTimer: null,
    emptyTimer: null,
    suppressNextIdle: false,
    playToken: 0,
    consecutiveErrors: 0,
    lastStderr: '',
  };

  engine.sessions.set(guildId, session);
  engine._bindPlayerEvents(session);

  engine._notifyTextChannel = async (_gid, content) => {
    notifications.push(content);
  };
  engine._sendNowPlayingToTextChannel = async () => {};

  return { session, player, notifications };
}

test('VoiceEngine real _startCurrentTrack + skip does not leave suppressNextIdle stuck and auto-advances on natural Idle', () => {
  const spawned = [];
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: createFakeSpawn(spawned),
  });
  const { session, player } = attachTestSession(engine, 'g1', {
    initialStatus: AudioPlayerStatus.Playing,
  });

  const q = engine.getQueue('g1');
  q.enqueueMany([
    { videoId: 't1', title: 'Track 1', artist: 'A', durationSeconds: 180 },
    { videoId: 't2', title: 'Track 2', artist: 'B', durationSeconds: 180 },
    { videoId: 't3', title: 'Track 3', artist: 'C', durationSeconds: 180 },
  ]);

  // Skip while Playing -> real _startCurrentTrack swaps directly to t2 without emitting Idle
  const skipRes = engine.skip('g1');
  assert.equal(skipRes.ok, true);
  assert.equal(q.current.videoId, 't2');
  assert.equal(session.suppressNextIdle, false);
  assert.equal(spawned.length, 1);
  assert.equal(player.lastResource.metadata.videoId, 't2');

  // Simulate t2 transitioning Buffering -> Playing -> natural Idle
  player.state = { status: AudioPlayerStatus.Playing, resource: player.lastResource };
  player.emit(AudioPlayerStatus.Playing, { status: AudioPlayerStatus.Buffering }, player.state);

  const prev = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prev, player.state);

  // Must auto-advance cleanly to t3!
  assert.equal(q.current.videoId, 't3');
  assert.equal(spawned.length, 2);
  assert.equal(player.lastResource.metadata.videoId, 't3');

  // Simulate t3 finishing naturally -> queue empties & idle timer starts
  player.state = { status: AudioPlayerStatus.Playing, resource: player.lastResource };
  const prev3 = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prev3, player.state);

  assert.equal(q.current, null);
  assert.ok(session.idleTimer !== null);

  engine.destroyAll();
});

test('VoiceEngine stop and empty skip on already-Idle player do not leave suppressNextIdle dangling', () => {
  const spawned = [];
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: createFakeSpawn(spawned),
  });
  const { session, player } = attachTestSession(engine, 'g1', {
    initialStatus: AudioPlayerStatus.Idle,
  });

  const q = engine.getQueue('g1');
  q.enqueue({ videoId: 'only1', title: 'Only Track', artist: 'A', durationSeconds: 120 });

  // Skip last track when player is already Idle (player.stop returns false)
  const skipRes = engine.skip('g1');
  assert.equal(skipRes.ok, true);
  assert.equal(session.suppressNextIdle, false);

  // Stop when already Idle
  const stopRes = engine.stop('g1');
  assert.equal(stopRes.ok, true);
  assert.equal(session.suppressNextIdle, false);

  // Now enqueue 2 tracks and let first finish naturally -> must advance to second!
  q.enqueueMany([
    { videoId: 'n1', title: 'Next 1', artist: 'A', durationSeconds: 100 },
    { videoId: 'n2', title: 'Next 2', artist: 'B', durationSeconds: 100 },
  ]);
  player.state = { status: AudioPlayerStatus.Playing };
  const prev = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prev, player.state);

  assert.equal(q.current.videoId, 'n2');
  assert.equal(spawned.length, 1);

  engine.destroyAll();
});

test('VoiceEngine routes Buffering -> Idle stream failure through error handler and avoids loopMode=track infinite loop', () => {
  const spawned = [];
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: createFakeSpawn(spawned),
  });
  const { session, player, notifications } = attachTestSession(engine, 'g1', {
    initialStatus: AudioPlayerStatus.Buffering,
  });

  const q = engine.getQueue('g1');
  q.enqueueMany([
    { videoId: 'broken1', title: 'Broken Stream', artist: 'Bad', durationSeconds: 180 },
    { videoId: 'good2', title: 'Good Track', artist: 'Good', durationSeconds: 180 },
  ]);
  q.setLoop('track');
  session.lastStderr = 'HTTP error 500 Internal Server Error';

  // Stream dies with 0 bytes -> Buffering -> Idle
  const prev = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prev, player.state);

  // Must NOT loop broken1; must skip to good2 and notify text channel
  assert.equal(q.current.videoId, 'good2');
  assert.equal(session.consecutiveErrors, 1);
  assert.equal(spawned.length, 1);
  assert.equal(player.lastResource.metadata.videoId, 'good2');
  assert.equal(notifications.length, 1);
  assert.ok(notifications[0].includes('Broken Stream'));

  // Now simulate hitting MAX_CONSECUTIVE_ERRORS (5 total) -> stops playback cleanly
  q.enqueueMany([
    { videoId: 'b2', title: 'Bad 2', artist: 'X', durationSeconds: 60 },
    { videoId: 'b3', title: 'Bad 3', artist: 'X', durationSeconds: 60 },
    { videoId: 'b4', title: 'Bad 4', artist: 'X', durationSeconds: 60 },
    { videoId: 'b5', title: 'Bad 5', artist: 'X', durationSeconds: 60 },
  ]);
  for (let i = 0; i < 4; i += 1) {
    player.state = { status: AudioPlayerStatus.Buffering };
    const p = player.state;
    player.state = { status: AudioPlayerStatus.Idle };
    player.emit(AudioPlayerStatus.Idle, p, player.state);
  }

  assert.equal(session.consecutiveErrors, 5);
  assert.equal(q.current, null);
  assert.equal(q.queue.length, 0);
  assert.ok(session.idleTimer !== null);
  assert.ok(notifications.at(-1).includes('нескольких ошибок подряд'));

  engine.destroyAll();
});

test('VoiceEngine.setVolume rejects empty string, null, undefined, and NaN without muting to 0', () => {
  const engine = new VoiceEngine();
  const q = engine.getQueue('g1');
  assert.equal(q.volume, 100);

  for (const bad of ['', '   ', null, undefined, Number.NaN, 'abc', false]) {
    const res = engine.setVolume('g1', bad);
    assert.equal(res.ok, false, `Expected setVolume(${String(bad)}) to fail`);
    assert.equal(q.volume, 100);
  }

  const okZero = engine.setVolume('g1', 0);
  assert.equal(okZero.ok, true);
  assert.equal(q.volume, 0);
});

test('VoiceEngine catches mid-stream ffmpeg non-zero close, manages single active card, and guards moved connections', () => {
  const procs = [];
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: (cmd, args) => {
      const p = createFakeSpawn([])(cmd, args);
      procs.push({ p, cmd, args });
      return p;
    },
  });
  const { session, player, notifications } = attachTestSession(engine, 'g1', {
    initialStatus: AudioPlayerStatus.Idle,
  });

  const q = engine.getQueue('g1');
  q.enqueueMany([
    { videoId: 't1', title: 'Track 1', artist: 'A1', durationSeconds: 200 },
    { videoId: 't2', title: 'Track 2', artist: 'A2', durationSeconds: 200 },
  ]);

  const cardEdits = [];
  const msg1 = {
    id: 'msg-1',
    async edit(payload) {
      cardEdits.push({ id: 'msg-1', payload });
    },
  };
  const msg2 = {
    id: 'msg-2',
    async edit(payload) {
      cardEdits.push({ id: 'msg-2', payload });
    },
  };
  engine.registerPlayerMessage('g1', msg1);
  engine.registerPlayerMessage('g1', msg2);
  assert.equal(cardEdits.length, 1);
  assert.equal(cardEdits[0].id, 'msg-1');
  assert.deepEqual(cardEdits[0].payload, { components: [] });

  engine._startCurrentTrack(session, { announce: false });
  assert.equal(procs.length, 1);
  assert.ok(!procs[0].args.includes('0') || procs[0].args[procs[0].args.indexOf('-analyzeduration') + 1] === '2000000');

  // Simulate player entering Playing, then ffmpeg crashing mid-stream with exit code 1
  player.state = { status: AudioPlayerStatus.Playing };
  player.emit(AudioPlayerStatus.Playing, { status: AudioPlayerStatus.Buffering }, player.state);
  procs[0].p.emit('close', 1);
  const prevState = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prevState, player.state);

  assert.equal(q.current.videoId, 't2');
  assert.equal(session.consecutiveErrors, 1);
  assert.ok(notifications[0].includes('Track 1'));

  // Old connection emitting Destroyed after a channel move must not destroy active moved session
  const oldConn = new EventEmitter();
  oldConn.state = { status: VoiceConnectionStatus.Ready };
  oldConn.destroy = () => {};
  const newConn = new EventEmitter();
  newConn.state = { status: VoiceConnectionStatus.Ready };
  newConn.destroy = () => {};

  session.connection = oldConn;
  engine._bindConnectionEvents(session, oldConn);
  session.connection = newConn;
  engine._bindConnectionEvents(session, newConn);

  oldConn.emit(VoiceConnectionStatus.Destroyed);
  assert.equal(engine.sessions.get('g1'), session);

  engine.destroyAll();
});

test('VoiceEngine reuses existing player card instead of spamming new messages on track/queue repeat', () => {
  const spawned = [];
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: createFakeSpawn(spawned),
  });
  const { session, player } = attachTestSession(engine, 'g1', {
    initialStatus: AudioPlayerStatus.Playing,
  });

  let announceCount = 0;
  engine._sendNowPlayingToTextChannel = async () => {
    announceCount += 1;
  };

  const edits = [];
  const activeCard = {
    id: 'card-1',
    async edit(payload) {
      edits.push(payload);
    },
  };
  engine.registerPlayerMessage('g1', activeCard);

  const q = engine.getQueue('g1');
  q.enqueue({ videoId: 'rep1', title: 'Anime Edit', artist: 'An1mu', durationSeconds: 51 });
  q.setLoop('track');

  // Track finishes naturally 3 times while loopMode='track' -> must NOT send new messages, only edit existing card
  for (let i = 0; i < 3; i += 1) {
    player.state = { status: AudioPlayerStatus.Playing };
    const prev = player.state;
    player.state = { status: AudioPlayerStatus.Idle };
    player.emit(AudioPlayerStatus.Idle, prev, player.state);
  }

  assert.equal(announceCount, 0);
  assert.equal(edits.length, 3);
  assert.equal(q.current.videoId, 'rep1');

  // Queue loop with existing card also reuses card instead of spamming
  q.enqueue({ videoId: 'rep2', title: 'Second Track', artist: 'Artist 2', durationSeconds: 60 });
  q.setLoop('queue');
  player.state = { status: AudioPlayerStatus.Playing };
  const prevQ = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prevQ, player.state);

  assert.equal(announceCount, 0);
  assert.equal(edits.length, 4);
  assert.equal(q.current.videoId, 'rep2');

  // When loopMode is 'off', advancing to next track still announces normally
  q.setLoop('off');
  q.enqueue({ videoId: 'next3', title: 'Third Track', artist: 'Artist 3', durationSeconds: 60 });
  player.state = { status: AudioPlayerStatus.Playing };
  const prevOff = player.state;
  player.state = { status: AudioPlayerStatus.Idle };
  player.emit(AudioPlayerStatus.Idle, prevOff, player.state);

  assert.equal(announceCount, 1);

  engine.destroyAll();
});
