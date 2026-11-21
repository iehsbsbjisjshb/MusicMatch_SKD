import EventEmitter from 'node:events';
import http from 'node:http';
import { PassThrough } from 'node:stream';
import test from 'node:test';
import assert from 'node:assert/strict';
import { AudioPlayerStatus, VoiceConnectionStatus } from '@discordjs/voice';
import { GuildQueue, QueueRegistry } from '../src/queueManager.js';
import { VoiceEngine } from '../src/voiceEngine.js';
import { MusicMatchBridge } from '../src/bridge.js';

function makeTrack(id, durationSeconds = 180) {
  return {
    videoId: id,
    title: `Stress Track ${id}`,
    artist: `Artist ${id}`,
    thumbnailUrl: `https://example.com/${id}.jpg`,
    durationSeconds,
    source: 'youtube',
    requestedBy: 'StressTester',
  };
}

function createFakeSpawn() {
  return () => {
    const proc = new EventEmitter();
    proc.stdout = new PassThrough();
    proc.stderr = new PassThrough();
    proc.killed = false;
    proc.kill = (sig = 'SIGTERM') => {
      proc.killed = true;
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

  player.play = (resource) => {
    player.playCalls += 1;
    const prev = player.state;
    player.state = { status: AudioPlayerStatus.Buffering, resource };
    player.emit(AudioPlayerStatus.Buffering, prev, player.state);
  };

  player.stop = (force = false) => {
    player.stopCalls += 1;
    if (player.state.status === AudioPlayerStatus.Idle) return false;
    const prev = player.state;
    player.state = { status: AudioPlayerStatus.Idle };
    if (force) {
      player.emit(AudioPlayerStatus.Idle, prev, player.state);
    }
    return true;
  };

  return player;
}

test('Stress: QueueRegistry handles 25 guilds x 2000+ queue, shuffle, loop, skip, prev, and volume mutations', () => {
  const registry = new QueueRegistry();
  const guildCount = 25;

  for (let g = 0; g < guildCount; g++) {
    const q = registry.getOrCreate(`guild-${g}`);
    const batch = [];
    for (let i = 0; i < 80; i++) {
      batch.push(makeTrack(`g${g}_t${i}`, 120 + (i % 180)));
    }
    const res = q.enqueueMany(batch);
    assert.equal(res.added, 80);
    assert.equal(res.startedImmediately, true);

    q.shuffle();
    assert.equal(q.queue.length, 79);

    for (let step = 0; step < 30; step++) {
      if (step % 7 === 0) q.cycleLoop();
      q.setVolume((step * 19) % 250);
      assert.ok(q.volume >= 0 && q.volume <= 200);
      q.next();
    }
    for (let back = 0; back < 10; back++) {
      q.previous();
    }
    assert.ok(q.history.length <= 50);

    // Invalid volume inputs never produce NaN
    assert.equal(q.setVolume(Number.NaN), q.volume);
    assert.ok(Number.isFinite(q.getPositionSeconds()));
  }

  assert.equal(registry.size, guildCount);
});

test('Stress: VoiceEngine survives rapid skip/control storm and 30 consecutive Buffering->Idle failures without hanging', async () => {
  const engine = new VoiceEngine({
    idleTimeoutMs: 60_000,
    spawnFn: createFakeSpawn(),
  });

  const player = createMockPlayer(AudioPlayerStatus.Playing);
  const notifications = [];
  const session = {
    guildId: 'g-stress',
    channelId: 'vc-stress',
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

  engine.sessions.set('g-stress', session);
  engine._bindPlayerEvents(session);
  engine._notifyTextChannel = async (_gid, content) => notifications.push(content);
  engine._sendNowPlayingToTextChannel = async () => {};

  const q = engine.queues.getOrCreate('g-stress');
  const tracks = Array.from({ length: 40 }, (_, i) => makeTrack(`vid_stress_${i}`));
  q.enqueueMany(tracks);
  q.loopMode = 'track';

  // Имитируем 30 подряд сбоев буферизации при loopMode='track' (не должно уйти в бесконечный цикл!)
  for (let i = 0; i < 30; i++) {
    const prev = { status: AudioPlayerStatus.Buffering };
    player.state = { status: AudioPlayerStatus.Idle };
    player.emit(AudioPlayerStatus.Idle, prev, player.state);
    await new Promise((r) => setImmediate(r));
  }

  assert.equal(session.suppressNextIdle, false);
  assert.ok(notifications.length > 0);
});

test('Stress: MusicMatchBridge handles 100 concurrent remote play/control commands and ACKs', async () => {
  const SECRET = 'stress-bot-secret';
  const totalCmds = 100;
  const pending = [];
  for (let i = 0; i < totalCmds; i++) {
    if (i % 2 === 0) {
      pending.push({
        id: `cmd-p-${i}`,
        type: 'play',
        discord_user_id: 'user-stress',
        track: {
          video_id: `vid_${i}`,
          title: `Song ${i}`,
          artist: 'Artist',
          duration_seconds: 180,
          source: 'youtube',
        },
        play_now: i % 4 === 0,
      });
    } else {
      pending.push({
        id: `cmd-c-${i}`,
        type: 'control',
        discord_user_id: 'user-stress',
        action: 'volume',
        value: String((i * 3) % 200),
      });
    }
  }

  const acks = [];
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.headers['x-discord-bot-secret'] !== SECRET) {
      res.writeHead(401).end();
      return;
    }
    if (req.method === 'GET' && url.pathname === '/discord/internal/commands') {
      const batch = pending.splice(0, 25);
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ commands: batch }));
      return;
    }
    if (req.method === 'POST' && url.pathname === '/discord/internal/commands/ack') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        acks.push(JSON.parse(Buffer.concat(chunks).toString('utf8')));
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: true }));
      });
      return;
    }
    res.writeHead(404).end();
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();

  try {
    const vc = { id: 'vc-s', name: 'Music' };
    const guild = {
      id: 'g-s',
      name: 'Stress Guild',
      voiceStates: { cache: new Map([['user-stress', { channel: vc, member: { id: 'user-stress', displayName: 'Tester' } }]]) },
      channels: { cache: new Map() },
    };
    const mockClient = {
      user: { id: '999', username: 'MusicMatch' },
      guilds: { cache: new Map([[guild.id, guild]]) },
    };
    const mockVoiceEngine = {
      getGuildChannelId: () => 'vc-s',
      async playTrack(_vc, track) {
        return { startedImmediately: true, position: 0, track };
      },
      async playTracks(_vc, tracks) {
        return { startedImmediately: false, added: tracks.length };
      },
      async _sendNowPlayingToTextChannel() {},
      setVolume(_gid, vol) {
        return { ok: true, volume: vol, message: `Vol ${vol}` };
      },
      getVoiceSessionsByDiscordUser: () => ({}),
    };

    const bridge = new MusicMatchBridge({
      apiUrl: `http://127.0.0.1:${port}`,
      internalSecret: SECRET,
      client: mockClient,
      voiceEngine: mockVoiceEngine,
    });

    while (pending.length > 0) {
      const batch = await bridge.pollCommands();
      await Promise.all(batch.map((cmd) => bridge.executeRemoteCommand(cmd)));
    }

    assert.equal(acks.length, totalCmds);
    assert.ok(acks.every((a) => a.ok === true));
  } finally {
    server.close();
  }
});
