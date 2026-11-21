import test from 'node:test';
import assert from 'node:assert/strict';
import { MessageFlags } from 'discord.js';
import { InteractionRouter } from '../src/commands.js';
import { QueueRegistry } from '../src/queueManager.js';

function createFakeVoiceEngine() {
  const queues = new QueueRegistry();
  const calls = [];
  let connectedChannelId = 'vc-1';

  return {
    calls,
    queues,
    setConnectedChannel(id) {
      connectedChannelId = id;
    },
    getQueue(guildId) {
      return queues.getOrCreate(guildId);
    },
    getGuildChannelId() {
      return connectedChannelId;
    },
    async playTrack(vc, track, opts) {
      calls.push({ fn: 'playTrack', vcId: vc.id, track, opts });
      const queue = queues.getOrCreate('g1');
      const res = queue.enqueue(track, { playNow: Boolean(opts?.playNow) });
      return { ...res, queue };
    },
    async playTracks(vc, tracks, opts) {
      calls.push({ fn: 'playTracks', vcId: vc.id, count: tracks.length, opts });
      const queue = queues.getOrCreate('g1');
      const res = queue.enqueueMany(tracks);
      return { ...res, queue };
    },
    togglePause(guildId) {
      const q = queues.getOrCreate(guildId);
      q.markPaused(!q.paused);
      return { ok: true, message: q.paused ? 'Пауза' : 'Продолжить' };
    },
    cycleLoop(guildId) {
      const q = queues.getOrCreate(guildId);
      const mode = q.cycleLoop();
      return { ok: true, loopMode: mode, message: mode };
    },
    setVolume(guildId, v) {
      const q = queues.getOrCreate(guildId);
      const vol = q.setVolume(v);
      return { ok: true, volume: vol, message: `${vol}%` };
    },
    leave(guildId, opts) {
      calls.push({ fn: 'leave', guildId, opts });
      connectedChannelId = null;
      return { ok: true, message: '👋 Бот покинул голосовой канал.' };
    },
  };
}

test('InteractionRouter enforces same-voice-channel guard on buttons and handles updates', async () => {
  const voiceEngine = createFakeVoiceEngine();
  const q = voiceEngine.getQueue('g1');
  q.enqueue({
    videoId: '4NRXx6U8ABQ',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    durationSeconds: 201,
  });

  const router = new InteractionRouter({ voiceEngine, bridge: {} });

  // User in different voice channel -> ephemeral error
  let replyPayload = null;
  await router.handleInteraction({
    isChatInputCommand: () => false,
    isButton: () => true,
    isStringSelectMenu: () => false,
    inGuild: () => true,
    guildId: 'g1',
    customId: 'mm:toggle',
    member: { voice: { channel: { id: 'vc-other' } } },
    deferred: false,
    replied: false,
    async reply(payload) {
      replyPayload = payload;
    },
  });
  assert.equal(replyPayload.flags, MessageFlags.Ephemeral);
  assert.ok(replyPayload.content.includes('том же голосовом канале'));

  // User in same voice channel -> updates embed in place
  let updatePayload = null;
  await router.handleInteraction({
    isChatInputCommand: () => false,
    isButton: () => true,
    isStringSelectMenu: () => false,
    inGuild: () => true,
    guildId: 'g1',
    customId: 'mm:volup',
    member: { voice: { channel: { id: 'vc-1' } } },
    deferred: false,
    replied: false,
    async update(payload) {
      updatePayload = payload;
    },
  });
  assert.equal(q.volume, 115);
  assert.equal(updatePayload.embeds.length, 1);
  assert.equal(updatePayload.components.length, 2);
});

test('InteractionRouter handles /link ephemeral flow and select menu mm:pick:* / mm:playlist:*', async () => {
  const voiceEngine = createFakeVoiceEngine();
  const consumed = [];
  const mockBridge = {
    async consumeLink(payload) {
      consumed.push(payload);
      return { ok: true, username: 'alice_mm' };
    },
  };
  const router = new InteractionRouter({ voiceEngine, bridge: mockBridge });

  // /link command
  let deferredFlags = null;
  let editedReply = null;
  await router.handleInteraction({
    isChatInputCommand: () => true,
    isButton: () => false,
    isStringSelectMenu: () => false,
    inGuild: () => true,
    commandName: 'link',
    guildId: 'g1',
    guild: { name: 'My Guild' },
    user: { id: 'u1', username: 'alice', tag: 'alice#0001' },
    options: { getString: () => 'MM-4K9X2P' },
    deferred: false,
    replied: false,
    async deferReply(opts) {
      this.deferred = true;
      deferredFlags = opts?.flags;
    },
    async editReply(payload) {
      editedReply = payload;
    },
  });
  assert.equal(deferredFlags, MessageFlags.Ephemeral);
  assert.equal(consumed[0].code, 'MM-4K9X2P');
  assert.ok(editedReply.embeds[0].toJSON().description.includes('alice_mm'));

  // Select menu mm:pick:*
  const searchToken = router._storeSearch(
    [{ videoId: 'kJQP7kiw5Fk', title: 'Despacito', artist: 'Luis Fonsi', durationSeconds: 229 }],
    'u1'
  );
  let pickReply = null;
  await router.handleInteraction({
    isChatInputCommand: () => false,
    isButton: () => false,
    isStringSelectMenu: () => true,
    inGuild: () => true,
    guildId: 'g1',
    channelId: 'txt-1',
    customId: `mm:pick:${searchToken}`,
    values: ['0'],
    user: { id: 'u1', username: 'alice' },
    member: { displayName: 'Alice', voice: { channel: { id: 'vc-1', name: 'Music' } } },
    deferred: false,
    replied: false,
    async deferReply() {
      this.deferred = true;
    },
    async editReply(payload) {
      pickReply = payload;
    },
  });
  assert.equal(voiceEngine.calls[0].fn, 'playTrack');
  assert.equal(voiceEngine.calls[0].track.videoId, 'kJQP7kiw5Fk');
  assert.equal(pickReply.embeds.length, 1);

  // Select menu mm:playlist:*
  const plToken = router._storePlaylists(
    [
      {
        id: 'pl-1',
        name: 'Roadtrip',
        tracks: [
          { videoId: 'v1', title: 'One', artist: 'A', durationSeconds: 100 },
          { videoId: 'v2', title: 'Two', artist: 'B', durationSeconds: 120 },
        ],
      },
    ],
    'u1'
  );
  let plReply = null;
  await router.handleInteraction({
    isChatInputCommand: () => false,
    isButton: () => false,
    isStringSelectMenu: () => true,
    inGuild: () => true,
    guildId: 'g1',
    channelId: 'txt-1',
    customId: `mm:playlist:${plToken}`,
    values: ['0'],
    user: { id: 'u1', username: 'alice' },
    member: { displayName: 'Alice', voice: { channel: { id: 'vc-1', name: 'Music' } } },
    deferred: false,
    replied: false,
    async deferReply() {
      this.deferred = true;
    },
    async editReply(payload) {
      plReply = payload;
    },
  });
  assert.equal(voiceEngine.calls[1].fn, 'playTracks');
  assert.equal(voiceEngine.calls[1].count, 2);
  assert.ok(plReply.content.includes('Roadtrip'));

  // Clicking mm:leave clears old broken embed cleanly (embeds: [], components: [])
  let leaveUpdate = null;
  await router.handleInteraction({
    isChatInputCommand: () => false,
    isButton: () => true,
    isStringSelectMenu: () => false,
    inGuild: () => true,
    guildId: 'g1',
    customId: 'mm:leave',
    message: { id: 'card-msg-1' },
    member: { voice: { channel: { id: 'vc-1' } } },
    deferred: false,
    replied: false,
    async update(payload) {
      leaveUpdate = payload;
    },
  });
  assert.equal(leaveUpdate.embeds.length, 0);
  assert.equal(leaveUpdate.components.length, 0);
  assert.ok(leaveUpdate.content.includes('покинул голосовой канал'));
  const leaveCall = voiceEngine.calls.find((c) => c.fn === 'leave');
  assert.equal(leaveCall.opts.ignoreMessageId, 'card-msg-1');
});
