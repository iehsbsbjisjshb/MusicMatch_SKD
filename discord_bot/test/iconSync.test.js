import test from 'node:test';
import assert from 'node:assert/strict';
import {
  BOT_ICON_NAMES,
  getCustomEmoji,
  getEmojiRef,
  getInlineEmoji,
  setCustomEmojis,
  syncBotBrandingAndEmojis,
} from '../src/iconSync.js';

test('iconSync resolves custom emojis and falls back cleanly when unset', () => {
  setCustomEmojis([]);
  assert.equal(getCustomEmoji('mm_play'), null);
  assert.equal(getEmojiRef('mm_play', '▶️'), '▶️');
  assert.equal(getInlineEmoji('mm_play', '▶️'), '▶️');

  setCustomEmojis([{ id: '123456', name: 'mm_play' }]);
  assert.deepEqual(getEmojiRef('mm_play', '▶️'), { id: '123456', name: 'mm_play' });
  assert.equal(getInlineEmoji('mm_play', '▶️'), '<:mm_play:123456>');

  setCustomEmojis([]);
});

test('syncBotBrandingAndEmojis uploads missing PNG icons, sets bot avatar once, and populates registry', async () => {
  const uploaded = [];
  const avatarUpdates = [];
  const usernameUpdates = [];

  const existingMap = new Map([['mm_play', { id: '100', name: 'mm_play' }]]);
  const fakeClient = {
    application: {
      id: '1573323726420836352',
      emojis: {
        async fetch() {
          return existingMap;
        },
        async create({ attachment, name }) {
          assert.ok(Buffer.isBuffer(attachment) && attachment.length > 100);
          const item = { id: String(200 + uploaded.length), name };
          uploaded.push(item);
          return item;
        },
      },
    },
    user: {
      avatar: null,
      username: 'bot1573323726420836352',
      async setAvatar(buf) {
        assert.ok(Buffer.isBuffer(buf) && buf.length > 500);
        avatarUpdates.push(buf.length);
      },
      async setUsername(name) {
        usernameUpdates.push(name);
      },
    },
  };

  try {
    await syncBotBrandingAndEmojis(fakeClient);
    assert.equal(uploaded.length, BOT_ICON_NAMES.length - 1);
    assert.equal(avatarUpdates.length, 1);
    assert.deepEqual(usernameUpdates, ['MusicMatch']);
    assert.deepEqual(getEmojiRef('mm_play', '▶️'), { id: '100', name: 'mm_play' });
    assert.ok(getEmojiRef('mm_pause', '⏸️')?.id);
  } finally {
    setCustomEmojis([]);
  }
});
