import test from 'node:test';
import assert from 'node:assert/strict';
import { Readable } from 'node:stream';
import * as davey from '@snazzah/davey';
import * as voice from '@discordjs/voice';
import sodium from 'libsodium-wrappers';
import OpusScript from 'opusscript';
import prism from 'prism-media';
import { VoiceEngine } from '../src/voiceEngine.js';

test('@snazzah/davey and @discordjs/voice load cleanly with DAVE E2EE + Opus + Sodium', async () => {
  assert.ok(davey.DAVESession, 'DAVESession should be exported by @snazzah/davey');
  assert.ok(
    typeof davey.DAVE_PROTOCOL_VERSION === 'number' && davey.DAVE_PROTOCOL_VERSION >= 1,
    'DAVE_PROTOCOL_VERSION should be a positive number'
  );

  await sodium.ready;
  assert.equal(typeof sodium.crypto_aead_xchacha20poly1305_ietf_encrypt, 'function');

  assert.equal(typeof OpusScript, 'function');
  assert.ok(prism.opus);

  const report = voice.generateDependencyReport();
  assert.ok(report.includes('@discordjs/voice:'), 'report includes @discordjs/voice');
  assert.ok(report.includes('@snazzah/davey:'), 'report includes @snazzah/davey');
  assert.ok(report.includes('opusscript:'), 'report includes opusscript');
  assert.ok(report.includes('libsodium-wrappers:'), 'report includes libsodium-wrappers');

  // Verify StreamType.Raw + inlineVolume pipeline builds cleanly
  const resource = voice.createAudioResource(Readable.from([Buffer.alloc(3840)]), {
    inputType: voice.StreamType.Raw,
    inlineVolume: true,
  });
  assert.ok(resource.volume);
  resource.volume.setVolume(1.25);
  assert.equal(resource.volume.volume, 1.25);
});

test('VoiceEngine.getVoiceSessionsByDiscordUser maps non-bot users with exact Go contract fields', () => {
  const engine = new VoiceEngine();
  const queue = engine.getQueue('guild-1');
  queue.enqueue({
    videoId: '4NRXx6U8ABQ',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    thumbnailUrl: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
    durationSeconds: 201,
    source: 'youtube',
  });
  queue.setVolume(110);
  queue.setLoop('queue');

  // Inject an active mock session
  engine.sessions.set('guild-1', {
    guildId: 'guild-1',
    channelId: 'vc-1',
    connection: { state: { status: voice.VoiceConnectionStatus.Ready } },
  });

  const members = new Map([
    ['human-1', { id: 'human-1', user: { bot: false } }],
    ['bot-self', { id: 'bot-self', user: { bot: true } }],
  ]);
  const channel = { id: 'vc-1', name: 'Lounge', members };
  const guild = {
    id: 'guild-1',
    name: 'Test Guild',
    channels: { cache: new Map([['vc-1', channel]]) },
  };
  const mockClient = {
    guilds: { cache: new Map([['guild-1', guild]]) },
  };

  const sessions = engine.getVoiceSessionsByDiscordUser(mockClient);
  assert.deepEqual(Object.keys(sessions), ['human-1']);
  assert.deepEqual(sessions['human-1'], {
    in_voice: true,
    guild_id: 'guild-1',
    guild_name: 'Test Guild',
    channel_name: 'Lounge',
    now_playing: {
      video_id: '4NRXx6U8ABQ',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      thumbnail_url: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
      duration_seconds: 201,
    },
    paused: false,
    volume: 110,
    loop_mode: 'queue',
    queue_length: 0,
    position_seconds: 0,
  });
});
