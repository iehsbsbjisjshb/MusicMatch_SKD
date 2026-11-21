import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Routes } from 'discord.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ASSETS_DIR = path.resolve(__dirname, '..', 'assets');
const ICONS_DIR = path.join(ASSETS_DIR, 'icons');
const BOT_AVATAR_PATH = path.join(ASSETS_DIR, 'bot_avatar.png');

export const BOT_ICON_NAMES = [
  'mm_play',
  'mm_pause',
  'mm_next',
  'mm_prev',
  'mm_stop',
  'mm_loop',
  'mm_loop_one',
  'mm_shuffle',
  'mm_voldown',
  'mm_volup',
  'mm_queue',
  'mm_leave',
  'mm_music',
];

const emojiRegistry = new Map();

export function setCustomEmojis(entries) {
  emojiRegistry.clear();
  if (!entries) return;

  const list = entries instanceof Map ? [...entries.values()] : Array.isArray(entries) ? entries : Object.values(entries);
  for (const item of list) {
    if (item?.name && item?.id) {
      emojiRegistry.set(item.name, { id: String(item.id), name: String(item.name) });
    }
  }
}

export function getCustomEmoji(name) {
  return emojiRegistry.get(name) || null;
}

export function getEmojiRef(name, fallback) {
  const custom = emojiRegistry.get(name);
  return custom ? { id: custom.id, name: custom.name } : fallback;
}

export function getInlineEmoji(name, fallback = '') {
  const custom = emojiRegistry.get(name);
  return custom ? `<:${custom.name}:${custom.id}>` : fallback;
}

async function fetchExistingAppEmojis(client, appId) {
  if (client.application?.emojis?.fetch) {
    const col = await client.application.emojis.fetch();
    return [...col.values()].map((e) => ({ id: e.id, name: e.name }));
  }
  const res = await client.rest.get(Routes.applicationEmojis(appId));
  return Array.isArray(res?.items) ? res.items : [];
}

async function createAppEmoji(client, appId, name, buffer) {
  if (client.application?.emojis?.create) {
    const created = await client.application.emojis.create({ attachment: buffer, name });
    return { id: created.id, name: created.name };
  }
  const dataUri = `data:image/png;base64,${buffer.toString('base64')}`;
  const created = await client.rest.post(Routes.applicationEmojis(appId), {
    body: { name, image: dataUri },
  });
  return { id: created.id, name: created.name };
}

export async function syncApplicationEmojis(client) {
  if (!client?.application?.id) return emojiRegistry;

  const appId = client.application.id;
  const byName = new Map();

  try {
    const existing = await fetchExistingAppEmojis(client, appId);
    for (const e of existing) {
      if (e?.name && e?.id) {
        byName.set(e.name, { id: String(e.id), name: String(e.name) });
      }
    }
  } catch (err) {
    console.warn('[IconSync] Could not fetch application emojis:', err.message);
    return emojiRegistry;
  }

  let createdCount = 0;
  for (const name of BOT_ICON_NAMES) {
    if (byName.has(name)) continue;
    const filePath = path.join(ICONS_DIR, `${name}.png`);
    try {
      const buf = await fs.readFile(filePath);
      const created = await createAppEmoji(client, appId, name, buf);
      if (created?.id) {
        byName.set(name, { id: String(created.id), name: String(created.name || name) });
        createdCount++;
      }
    } catch (err) {
      console.warn(`[IconSync] Failed uploading icon ${name}:`, err.message);
    }
  }

  setCustomEmojis(byName);
  console.log(
    `[IconSync] Application emojis ready: ${byName.size} loaded (${createdCount} uploaded this boot)`
  );
  return emojiRegistry;
}

export async function syncBotProfile(client) {
  if (!client?.user) return;

  if (!client.user.avatar) {
    try {
      const avatarBuf = await fs.readFile(BOT_AVATAR_PATH);
      await client.user.setAvatar(avatarBuf);
      console.log('[IconSync] Updated bot avatar from assets/bot_avatar.png');
    } catch (err) {
      console.warn('[IconSync] Could not update bot avatar:', err.message);
    }
  }

  if (typeof client.user.username === 'string' && /^bot\d+$/i.test(client.user.username)) {
    try {
      await client.user.setUsername('MusicMatch');
      console.log('[IconSync] Updated bot username to MusicMatch');
    } catch (err) {
      console.warn('[IconSync] Could not update bot username:', err.message);
    }
  }
}

export async function syncBotBrandingAndEmojis(client) {
  await syncApplicationEmojis(client);
  await syncBotProfile(client);
}
