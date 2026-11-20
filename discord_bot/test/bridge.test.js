import http from 'node:http';
import test from 'node:test';
import assert from 'node:assert/strict';
import { MusicMatchBridge } from '../src/bridge.js';
import { createHealthServer } from '../src/index.js';

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      try {
        const raw = Buffer.concat(chunks).toString('utf8');
        resolve(raw ? JSON.parse(raw) : {});
      } catch (err) {
        reject(err);
      }
    });
    req.on('error', reject);
  });
}

test('MusicMatchBridge heartbeat, consume-link, unlink, likes, playlists, and command poll+ACK', async () => {
  const SECRET = 'test-internal-secret-value';
  const recorded = {
    heartbeats: [],
    consumeLinks: [],
    unlinks: [],
    acks: [],
  };
  let pendingCommands = [
    {
      id: 'cmd-play-1',
      type: 'play',
      discord_user_id: 'user-42',
      track: {
        video_id: '4NRXx6U8ABQ',
        title: 'Blinding Lights',
        artist: 'The Weeknd',
        thumbnail_url: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
        duration_seconds: 201,
        source: 'youtube',
      },
      play_now: false,
    },
    {
      id: 'cmd-novc-2',
      type: 'play',
      discord_user_id: 'user-offline',
      track: { video_id: 'abc12345678', title: 'Test', artist: 'Artist' },
      play_now: false,
    },
    {
      id: 'cmd-ctrl-3',
      type: 'control',
      discord_user_id: 'user-42',
      action: 'volume',
      value: '85',
    },
    {
      id: 'cmd-ctrl-empty-vol',
      type: 'control',
      discord_user_id: 'user-42',
      action: 'volume',
      value: '',
    },
    {
      id: 'cmd-pl-4',
      type: 'play_playlist',
      discord_user_id: 'user-42',
      playlist_name: 'Workout Mix',
      tracks: [
        { video_id: 'trackA00001', title: 'Song A', artist: 'Artist A', duration_seconds: 180 },
        { video_id: 'trackB00002', title: 'Song B', artist: 'Artist B', duration_seconds: 210 },
      ],
    },
  ];

  const server = http.createServer(async (req, res) => {
    const send = (status, data) => {
      const body = JSON.stringify(data);
      res.writeHead(status, { 'Content-Type': 'application/json' });
      res.end(body);
    };

    if (req.headers['x-discord-bot-secret'] !== SECRET) {
      return send(401, { error: 'unauthorized' });
    }

    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'POST' && url.pathname === '/discord/internal/heartbeat') {
      recorded.heartbeats.push(await readJsonBody(req));
      return send(200, { ok: true });
    }
    if (req.method === 'POST' && url.pathname === '/discord/internal/consume-link') {
      recorded.consumeLinks.push(await readJsonBody(req));
      return send(200, { ok: true, username: 'musiclover' });
    }
    if (req.method === 'POST' && url.pathname === '/discord/internal/unlink') {
      recorded.unlinks.push(await readJsonBody(req));
      return send(200, { ok: true });
    }
    if (req.method === 'GET' && url.pathname === '/discord/internal/commands') {
      const drained = pendingCommands;
      pendingCommands = [];
      return send(200, { commands: drained });
    }
    if (req.method === 'POST' && url.pathname === '/discord/internal/commands/ack') {
      recorded.acks.push(await readJsonBody(req));
      return send(200, { ok: true });
    }
    if (req.method === 'GET' && url.pathname === '/discord/internal/user-likes') {
      return send(200, {
        linked: true,
        username: 'musiclover',
        tracks: [{ videoId: '4NRXx6U8ABQ', title: 'Blinding Lights', artist: 'The Weeknd', duration_seconds: 201 }],
      });
    }
    if (req.method === 'GET' && url.pathname === '/discord/internal/user-playlists') {
      return send(200, {
        linked: true,
        username: 'musiclover',
        playlists: [
          {
            id: 'pl-1',
            name: 'Chill Vibes',
            tracks: [{ videoId: 'kJQP7kiw5Fk', title: 'Despacito', artist: 'Luis Fonsi' }],
          },
        ],
      });
    }
    return send(404, { error: 'not found' });
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    // Mock Discord client & voice engine
    const voiceChannel = { id: 'vc-100', name: 'Музыкальная' };
    const member = { id: 'user-42', displayName: 'Alex', user: { username: 'alex', bot: false } };
    const guild = {
      id: 'guild-99',
      name: 'MusicMatch Server',
      voiceStates: {
        cache: new Map([['user-42', { channel: voiceChannel, member }]]),
      },
      channels: { cache: new Map() },
    };
    const mockClient = {
      user: { id: '1234567890', tag: 'MusicMatch#0001', username: 'MusicMatch' },
      guilds: { cache: new Map([[guild.id, guild]]) },
    };

    const played = [];
    const playedPlaylists = [];
    let volumeSet = null;
    const mockVoiceEngine = {
      getGuildChannelId(gid) {
        return gid === 'guild-99' ? 'vc-100' : null;
      },
      async playTrack(vc, track, opts) {
        played.push({ vcId: vc.id, track, opts });
        return { startedImmediately: true, position: 0, track };
      },
      async playTracks(vc, tracks) {
        playedPlaylists.push({ vcId: vc.id, tracks });
        return { startedImmediately: false, added: tracks.length };
      },
      async _sendNowPlayingToTextChannel() {},
      setVolume(gid, vol) {
        if (!Number.isFinite(vol)) {
          return { ok: false, message: 'Укажите громкость числом от 0 до 200.' };
        }
        volumeSet = { gid, vol };
        return { ok: true, volume: vol, message: `Громкость установлена на ${vol}%.` };
      },
      getVoiceSessionsByDiscordUser() {
        return {
          'user-42': {
            in_voice: true,
            guild_id: 'guild-99',
            guild_name: 'MusicMatch Server',
            channel_name: 'Музыкальная',
            now_playing: {
              video_id: '4NRXx6U8ABQ',
              title: 'Blinding Lights',
              artist: 'The Weeknd',
              thumbnail_url: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg',
              duration_seconds: 201,
            },
            paused: false,
            volume: 100,
            loop_mode: 'off',
            queue_length: 0,
            position_seconds: 12,
          },
        };
      },
    };

    // Wrong secret should fail with 401
    const badBridge = new MusicMatchBridge({
      apiUrl: baseUrl,
      internalSecret: 'wrong-secret',
      client: mockClient,
      voiceEngine: mockVoiceEngine,
    });
    await assert.rejects(() => badBridge.sendHeartbeat(), (err) => err.status === 401);

    // Valid secret roundtrip
    const bridge = new MusicMatchBridge({
      apiUrl: baseUrl,
      internalSecret: SECRET,
      client: mockClient,
      voiceEngine: mockVoiceEngine,
    });

    const hbRes = await bridge.sendHeartbeat();
    assert.equal(hbRes.ok, true);
    assert.equal(recorded.heartbeats.length, 1);
    assert.equal(recorded.heartbeats[0].bot_id, '1234567890');
    assert.equal(recorded.heartbeats[0].guild_count, 1);
    assert.ok(recorded.heartbeats[0].invite_url.includes('client_id=1234567890'));
    assert.equal(recorded.heartbeats[0].voice_sessions['user-42'].in_voice, true);
    assert.equal(recorded.heartbeats[0].voice_sessions['user-42'].now_playing.video_id, '4NRXx6U8ABQ');

    const linkRes = await bridge.consumeLink({
      code: 'MM-4K9X2P',
      discordUserId: 'user-42',
      discordUsername: 'alex',
      guildId: 'guild-99',
      guildName: 'MusicMatch Server',
    });
    assert.equal(linkRes.ok, true);
    assert.equal(linkRes.username, 'musiclover');
    assert.equal(recorded.consumeLinks[0].code, 'MM-4K9X2P');

    const unlinkRes = await bridge.unlinkUser('user-42');
    assert.equal(unlinkRes.ok, true);
    assert.equal(recorded.unlinks[0].discord_user_id, 'user-42');

    const likes = await bridge.getUserLikes('user-42');
    assert.equal(likes.linked, true);
    assert.equal(likes.tracks[0].videoId, '4NRXx6U8ABQ');

    const playlists = await bridge.getUserPlaylists('user-42');
    assert.equal(playlists.playlists[0].name, 'Chill Vibes');
    assert.equal(playlists.playlists[0].tracks[0].videoId, 'kJQP7kiw5Fk');

    // Poll commands & execute + ACK
    const commands = await bridge.pollCommands();
    assert.equal(commands.length, 5);
    for (const cmd of commands) {
      await bridge.executeRemoteCommand(cmd);
    }

    assert.equal(played.length, 1);
    assert.equal(played[0].track.videoId, '4NRXx6U8ABQ');
    assert.equal(playedPlaylists.length, 1);
    assert.equal(playedPlaylists[0].tracks.length, 2);
    assert.deepEqual(volumeSet, { gid: 'guild-99', vol: 85 });

    assert.equal(recorded.acks.length, 5);
    assert.equal(recorded.acks[0].id, 'cmd-play-1');
    assert.equal(recorded.acks[0].ok, true);
    assert.equal(recorded.acks[1].id, 'cmd-novc-2');
    assert.equal(recorded.acks[1].ok, false);
    assert.ok(recorded.acks[1].message.includes('голосовой канал'));
    assert.equal(recorded.acks[2].id, 'cmd-ctrl-3');
    assert.equal(recorded.acks[2].ok, true);
    assert.equal(recorded.acks[3].id, 'cmd-ctrl-empty-vol');
    assert.equal(recorded.acks[3].ok, false);
    assert.equal(recorded.acks[4].id, 'cmd-pl-4');
    assert.equal(recorded.acks[4].ok, true);
    assert.ok(recorded.acks[4].message.includes('Workout Mix'));
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('createHealthServer serves /health JSON and 404 on other routes', async () => {
  const srv = createHealthServer(() => ({
    status: 'ok',
    discord_ready: false,
    bot_id: '',
    bot_username: '',
    guilds: 0,
    active_players: 0,
  }));
  await new Promise((resolve) => srv.listen(0, '127.0.0.1', resolve));
  const { port } = srv.address();

  try {
    const okRes = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(okRes.status, 200);
    const data = await okRes.json();
    assert.deepEqual(data, {
      status: 'ok',
      discord_ready: false,
      bot_id: '',
      bot_username: '',
      guilds: 0,
      active_players: 0,
    });

    const missing = await fetch(`http://127.0.0.1:${port}/unknown`);
    assert.equal(missing.status, 404);
  } finally {
    await new Promise((resolve) => srv.close(resolve));
  }
});
