import test from 'node:test';
import assert from 'node:assert/strict';
import {
  extractYouTubeVideoId,
  getStreamUrl,
  getTrending,
  isSoundCloudUrl,
  isSpotifyTrackUrl,
  isVKMusicUrl,
  normalizeTrack,
  resolveQueryOrUrl,
  searchTracks,
} from '../src/musicApi.js';

function jsonResponse(body, status = 200) {
  return {
    ok: status >= 200 && status < 300,
    status,
    async json() {
      return body;
    },
  };
}

test('extractYouTubeVideoId parses all YouTube URL variants', () => {
  assert.equal(
    extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42'),
    'dQw4w9WgXcQ'
  );
  assert.equal(
    extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ?si=abc123'),
    'dQw4w9WgXcQ'
  );
  assert.equal(
    extractYouTubeVideoId('https://music.youtube.com/watch?v=4NRXx6U8ABQ'),
    '4NRXx6U8ABQ'
  );
  assert.equal(
    extractYouTubeVideoId('https://www.youtube.com/shorts/kJQP7kiw5Fk'),
    'kJQP7kiw5Fk'
  );
  assert.equal(
    extractYouTubeVideoId('https://www.youtube.com/watch?v=tooShort'),
    null
  );
  assert.equal(extractYouTubeVideoId('not a url'), null);
});

test('Spotify and SoundCloud URL detection', () => {
  assert.equal(
    isSpotifyTrackUrl('https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=123'),
    true
  );
  assert.equal(
    isSpotifyTrackUrl('https://open.spotify.com/intl-ru/track/4cOdK2wGLETKBW3PvgPWqT'),
    true
  );
  assert.equal(isSpotifyTrackUrl('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M'), false);
  assert.equal(isSpotifyTrackUrl('https://example.com/track/123'), false);

  assert.equal(isSoundCloudUrl('https://soundcloud.com/artist/cool-track'), true);
  assert.equal(isSoundCloudUrl('https://m.soundcloud.com/artist/cool-track'), true);
  assert.equal(isSoundCloudUrl('https://example.com/artist/cool-track'), false);

  assert.equal(isVKMusicUrl('https://vk.com/music/playlist/-147845620_5'), true);
  assert.equal(isVKMusicUrl('https://m.vk.ru/music/album/-2000_100'), true);
  assert.equal(isVKMusicUrl('https://vk.com/audio123_456'), true);
  assert.equal(isVKMusicUrl('https://vk.com.evil.com/music/playlist/-1_1'), false);
  assert.equal(isVKMusicUrl('https://vk.com/durov'), false);
});

test('normalizeTrack handles Go models.Track and snake_case bridge payloads', () => {
  const fromGo = normalizeTrack(
    {
      id: '4NRXx6U8ABQ',
      videoId: '4NRXx6U8ABQ',
      title: 'Blinding Lights',
      artists: [{ name: 'The Weeknd' }, { name: 'Max Martin' }],
      thumbnails: [
        { url: 'https://img/small.jpg', width: 60, height: 60 },
        { url: 'https://img/large.jpg', width: 544, height: 544 },
      ],
      duration_seconds: 201,
      source: 'youtube',
    },
    'Alice'
  );

  assert.deepEqual(fromGo, {
    videoId: '4NRXx6U8ABQ',
    title: 'Blinding Lights',
    artist: 'The Weeknd, Max Martin',
    thumbnailUrl: 'https://img/large.jpg',
    durationSeconds: 201,
    source: 'youtube',
    requestedBy: 'Alice',
  });

  const fromBridge = normalizeTrack({
    video_id: 'dQw4w9WgXcQ',
    title: 'Never Gonna Give You Up',
    artist: 'Rick Astley',
    duration_seconds: 213,
  });

  assert.equal(fromBridge.videoId, 'dQw4w9WgXcQ');
  assert.equal(fromBridge.thumbnailUrl, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
  assert.equal(fromBridge.durationSeconds, 213);
});

test('getStreamUrl encodes videoId and optional title', () => {
  assert.equal(
    getStreamUrl('4NRXx6U8ABQ', '', 'https://api.example.com/'),
    'https://api.example.com/music/stream/4NRXx6U8ABQ'
  );
  assert.equal(
    getStreamUrl('sc:12345', 'Test Song', 'https://api.example.com'),
    'https://api.example.com/music/stream/sc%3A12345?title=Test%20Song'
  );
});

test('resolveQueryOrUrl handles YouTube, Spotify, SoundCloud, and plain queries', async () => {
  const calls = [];
  const mockFetch = async (url) => {
    calls.push(url);
    if (url.startsWith('https://www.youtube.com/oembed')) {
      return jsonResponse({
        title: 'Bohemian Rhapsody',
        author_name: 'Queen Official',
        thumbnail_url: 'https://i.ytimg.com/vi/fJ9rUzIMcZQ/hqdefault.jpg',
      });
    }
    if (url.startsWith('https://open.spotify.com/oembed')) {
      return jsonResponse({
        title: 'Starboy',
        author_name: 'The Weeknd',
        thumbnail_url: 'https://i.scdn.co/image/starboy',
      });
    }
    if (url.startsWith('https://soundcloud.com/oembed')) {
      return jsonResponse({
        title: 'Midnight City by M83',
        author_name: 'M83',
        thumbnail_url: 'https://i1.sndcdn.com/artworks-m83.jpg',
      });
    }
    if (url.includes('/music/search')) {
      const q = new URL(url).searchParams.get('q');
      return jsonResponse({
        query: q,
        results: [
          {
            videoId: 'search12345',
            title: `Match for ${q}`,
            artist: 'Found Artist',
            duration_seconds: 195,
            source: 'youtube',
          },
        ],
      });
    }
    if (url.includes('/music/trending')) {
      return jsonResponse({
        source: 'all',
        tracks: [
          {
            videoId: 'trend123456',
            title: 'Top Hit',
            artist: 'Popular',
            duration_seconds: 180,
            source: 'youtube',
          },
        ],
      });
    }
    if (url.includes('/music/vk/resolve')) {
      return jsonResponse({
        title: 'VK Топ-Чарт',
        source: 'vk',
        tracks: [
          {
            videoId: 'vk123456789',
            title: 'VK Song 1',
            artist: 'VK Artist 1',
            duration_seconds: 190,
            source: 'vk',
          },
          {
            videoId: 'vk987654321',
            title: 'VK Song 2',
            artist: 'VK Artist 2',
            duration_seconds: 210,
            source: 'vk',
          },
        ],
      });
    }
    throw new Error(`Unexpected URL: ${url}`);
  };

  const opts = { apiUrl: 'https://mock.api', fetchImpl: mockFetch, requestedBy: 'Bob' };

  // 1. YouTube direct resolve via oEmbed
  const ytTracks = await resolveQueryOrUrl('https://youtu.be/fJ9rUzIMcZQ', opts);
  assert.equal(ytTracks.length, 1);
  assert.equal(ytTracks[0].videoId, 'fJ9rUzIMcZQ');
  assert.equal(ytTracks[0].title, 'Bohemian Rhapsody');
  assert.equal(ytTracks[0].artist, 'Queen Official');
  assert.equal(ytTracks[0].requestedBy, 'Bob');

  // 2. Spotify oEmbed -> MusicMatch search
  const spTracks = await resolveQueryOrUrl('https://open.spotify.com/track/7MXVkk9YMctZqd1Srtv4MB', opts);
  assert.equal(spTracks.length, 1);
  assert.equal(spTracks[0].title, 'Match for Starboy The Weeknd');

  // 3. SoundCloud oEmbed -> MusicMatch search (dedupes "by M83")
  const scTracks = await resolveQueryOrUrl('https://soundcloud.com/m83/midnight-city', opts);
  assert.equal(scTracks.length, 1);
  assert.equal(scTracks[0].title, 'Match for M83 Midnight City');

  // 4. Plain query -> MusicMatch search
  const plain = await resolveQueryOrUrl('Daft Punk Instant Crush', opts);
  assert.equal(plain.length, 1);
  assert.equal(plain[0].title, 'Match for Daft Punk Instant Crush');

  // 5. searchTracks & getTrending
  const searched = await searchTracks('Lo-Fi', 3, opts);
  assert.equal(searched.length, 1);
  const trending = await getTrending('all', 5, opts);
  assert.equal(trending.length, 1);
  assert.equal(trending[0].videoId, 'trend123456');
  assert.ok(calls.some((u) => u.includes('/music/trending?source=all&limit=5')));

  // 6. VK Music playlist URL resolve
  const vkTracks = await resolveQueryOrUrl('https://vk.com/music/playlist/-147845620_5', opts);
  assert.equal(vkTracks.length, 2);
  assert.equal(vkTracks.playlistTitle, 'VK Топ-Чарт');
  assert.equal(vkTracks[0].source, 'vk');
  assert.ok(calls.some((u) => u.includes('/music/vk/resolve?url=')));
});
