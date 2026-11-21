import {
  ActionRowBuilder,
  ButtonBuilder,
  ButtonStyle,
  EmbedBuilder,
  StringSelectMenuBuilder,
} from 'discord.js';
import { config } from './config.js';
import { getEmojiRef, getInlineEmoji } from './iconSync.js';

export const COLOR_BLURPLE = 0x5865f2;
export const COLOR_CYAN = 0x00e5ff;
export const COLOR_AMBER = 0xf59e0b;
export const COLOR_SUCCESS = 0x22c55e;
export const COLOR_ERROR = 0xef4444;

const QUEUE_PAGE_SIZE = 10;

function truncate(text, maxLen) {
  const str = String(text || '');
  if (str.length <= maxLen) return str;
  return `${str.slice(0, Math.max(0, maxLen - 1))}…`;
}

function isHttpUrl(url) {
  return typeof url === 'string' && /^https?:\/\/\S+$/i.test(url.trim());
}

export function formatDuration(seconds) {
  const num = Number(seconds);
  if (!Number.isFinite(num) || num < 0) {
    return '00:00';
  }
  const total = Math.floor(num);
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  const mm = String(minutes).padStart(2, '0');
  const ss = String(secs).padStart(2, '0');
  if (hours > 0) {
    return `${hours}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
}

export function formatLoopMode(loopMode) {
  switch (loopMode) {
    case 'track':
      return 'Трек';
    case 'queue':
      return 'Очередь';
    default:
      return 'Выкл';
  }
}

export function buildProgressBar(posSec, durSec, width = 14) {
  const safeWidth = Math.max(4, Math.floor(Number(width) || 14));
  const safePos = Math.max(0, Math.floor(Number(posSec) || 0));
  const safeDur = Math.max(0, Math.floor(Number(durSec) || 0));

  if (safeDur <= 0) {
    return `●${'─'.repeat(safeWidth - 1)} ${formatDuration(safePos)} / --:--`;
  }

  const clampedPos = Math.min(safePos, safeDur);
  const ratio = clampedPos / safeDur;
  const knobIndex = Math.min(safeWidth - 1, Math.round(ratio * (safeWidth - 1)));
  const filled = '━'.repeat(knobIndex);
  const remaining = '─'.repeat(safeWidth - 1 - knobIndex);
  return `${filled}●${remaining} ${formatDuration(clampedPos)} / ${formatDuration(safeDur)}`;
}

export function buildNowPlayingEmbed(guildQueue, appUrl = config.appPublicUrl, options = {}) {
  const current = guildQueue?.current || null;
  const botAvatarUrl = isHttpUrl(options?.botAvatarUrl) ? options.botAvatarUrl : undefined;
  const musicEmoji = getInlineEmoji('mm_music', '🎵');

  if (!current) {
    const embed = new EmbedBuilder()
      .setColor(COLOR_BLURPLE)
      .setAuthor({
        name: 'MusicMatch Voice',
        iconURL: botAvatarUrl,
        url: isHttpUrl(appUrl) ? appUrl : undefined,
      })
      .setTitle('Сейчас ничего не играет')
      .setDescription(
        `${musicEmoji} Используйте \`/play <название или ссылка>\`, \`/trending\` или запустите трек прямо с сайта MusicMatch.`
      )
      .setFooter({ text: 'MusicMatch • Очередь пуста' });
    if (isHttpUrl(appUrl)) {
      embed.setURL(appUrl);
    }
    return embed;
  }

  const posSec =
    typeof guildQueue.getPositionSeconds === 'function'
      ? guildQueue.getPositionSeconds()
      : Number(guildQueue.positionSeconds || 0);
  const progress = buildProgressBar(posSec, current.durationSeconds);
  const statusEmoji = guildQueue.paused
    ? getInlineEmoji('mm_pause', '⏸️')
    : getInlineEmoji('mm_play', '▶️');
  const nextEmoji = getInlineEmoji('mm_next', '⏭️');
  const volEmoji =
    (guildQueue.volume ?? 100) <= 50
      ? getInlineEmoji('mm_voldown', '🔉')
      : getInlineEmoji('mm_volup', '🔊');
  const loopEmoji =
    guildQueue.loopMode === 'track'
      ? getInlineEmoji('mm_loop_one', '🔂')
      : getInlineEmoji('mm_loop', '🔁');
  const queueEmoji = getInlineEmoji('mm_queue', '📋');

  const nextTrack = guildQueue.queue?.[0] || null;
  const descLines = [
    `${musicEmoji} **${truncate(current.artist || 'Неизвестный исполнитель', 180)}**`,
    '',
    `${statusEmoji} \`${progress}\``,
  ];
  if (nextTrack) {
    descLines.push(
      `${nextEmoji} **Далее:** ${truncate(nextTrack.title || 'Без названия', 65)} — ${truncate(
        nextTrack.artist || 'Неизвестный',
        45
      )}`
    );
  }

  const footerParts = [];
  if (current.requestedBy) {
    footerParts.push(`Запросил: ${truncate(current.requestedBy, 45)}`);
  }
  if (options?.voiceChannelName) {
    footerParts.push(`🔊 ${truncate(options.voiceChannelName, 32)}`);
  }
  footerParts.push('MusicMatch');

  const embed = new EmbedBuilder()
    .setColor(guildQueue.paused ? COLOR_AMBER : COLOR_CYAN)
    .setAuthor({
      name: guildQueue.paused ? 'На паузе — MusicMatch' : 'Сейчас играет — MusicMatch',
      iconURL: botAvatarUrl,
      url: isHttpUrl(appUrl) ? appUrl : undefined,
    })
    .setTitle(truncate(current.title || 'Без названия', 256))
    .setDescription(descLines.join('\n'))
    .addFields(
      { name: 'Громкость', value: `${volEmoji} **${guildQueue.volume ?? 100}%**`, inline: true },
      { name: 'Повтор', value: `${loopEmoji} **${formatLoopMode(guildQueue.loopMode)}**`, inline: true },
      { name: 'Очередь', value: `${queueEmoji} **${guildQueue.queue?.length ?? 0}**`, inline: true }
    )
    .setFooter({ text: footerParts.join(' • ') });

  if (isHttpUrl(appUrl)) {
    embed.setURL(appUrl);
  }
  if (isHttpUrl(current.thumbnailUrl)) {
    embed.setThumbnail(current.thumbnailUrl);
  }

  return embed;
}

export function buildPlayerControls(guildQueue) {
  const hasCurrent = Boolean(guildQueue?.current);
  const hasHistory = Boolean(guildQueue?.history?.length);
  const paused = Boolean(guildQueue?.paused);
  const loopMode = guildQueue?.loopMode || 'off';
  const queueLen = guildQueue?.queue?.length ?? 0;

  const loopEmoji =
    loopMode === 'track'
      ? getEmojiRef('mm_loop_one', '🔂')
      : getEmojiRef('mm_loop', '🔁');
  const loopLabel = loopMode === 'track' ? 'Трек' : loopMode === 'queue' ? 'Очередь' : 'Повтор';
  const loopStyle =
    loopMode === 'track'
      ? ButtonStyle.Primary
      : loopMode === 'queue'
      ? ButtonStyle.Success
      : ButtonStyle.Secondary;

  const row1 = new ActionRowBuilder().addComponents(
    new ButtonBuilder()
      .setCustomId('mm:prev')
      .setEmoji(getEmojiRef('mm_prev', '⏮️'))
      .setLabel('Назад')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(!hasHistory),
    new ButtonBuilder()
      .setCustomId('mm:toggle')
      .setEmoji(paused ? getEmojiRef('mm_play', '▶️') : getEmojiRef('mm_pause', '⏸️'))
      .setLabel(paused ? 'Играть' : 'Пауза')
      .setStyle(paused ? ButtonStyle.Success : ButtonStyle.Primary)
      .setDisabled(!hasCurrent),
    new ButtonBuilder()
      .setCustomId('mm:skip')
      .setEmoji(getEmojiRef('mm_next', '⏭️'))
      .setLabel('Дальше')
      .setStyle(ButtonStyle.Primary)
      .setDisabled(!hasCurrent),
    new ButtonBuilder()
      .setCustomId('mm:loop')
      .setEmoji(loopEmoji)
      .setLabel(loopLabel)
      .setStyle(loopStyle),
    new ButtonBuilder()
      .setCustomId('mm:shuffle')
      .setEmoji(getEmojiRef('mm_shuffle', '🔀'))
      .setLabel('Микс')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(queueLen < 2)
  );

  const row2 = new ActionRowBuilder().addComponents(
    new ButtonBuilder()
      .setCustomId('mm:voldown')
      .setEmoji(getEmojiRef('mm_voldown', '🔉'))
      .setLabel('-15%')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:volup')
      .setEmoji(getEmojiRef('mm_volup', '🔊'))
      .setLabel('+15%')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:queue')
      .setEmoji(getEmojiRef('mm_queue', '📋'))
      .setLabel(queueLen > 0 ? `Очередь (${queueLen})` : 'Очередь')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:stop')
      .setEmoji(getEmojiRef('mm_stop', '⏹️'))
      .setLabel('Стоп')
      .setStyle(ButtonStyle.Danger)
      .setDisabled(!hasCurrent && queueLen === 0),
    new ButtonBuilder()
      .setCustomId('mm:leave')
      .setEmoji(getEmojiRef('mm_leave', '🚪'))
      .setLabel('Выйти')
      .setStyle(ButtonStyle.Danger)
  );

  return [row1, row2];
}

export function buildQueuePaginationRow(page, totalPages) {
  return new ActionRowBuilder().addComponents(
    new ButtonBuilder()
      .setCustomId(`mm:qpage:${Math.max(1, page - 1)}`)
      .setLabel('◀️ Назад')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(page <= 1),
    new ButtonBuilder()
      .setCustomId(`mm:qpage:${Math.min(totalPages, page + 1)}`)
      .setLabel('Вперёд ▶️')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(page >= totalPages)
  );
}

export function buildQueueEmbed(guildQueue, requestedPage = 1) {
  const queue = Array.isArray(guildQueue?.queue) ? guildQueue.queue : [];
  const current = guildQueue?.current || null;
  const totalPages = Math.max(1, Math.ceil(queue.length / QUEUE_PAGE_SIZE));
  const page = Math.max(1, Math.min(totalPages, Math.floor(Number(requestedPage) || 1)));
  const start = (page - 1) * QUEUE_PAGE_SIZE;
  const slice = queue.slice(start, start + QUEUE_PAGE_SIZE);

  const lines = [];
  if (current) {
    const dur = current.durationSeconds > 0 ? formatDuration(current.durationSeconds) : '--:--';
    lines.push(
      `**Сейчас играет:**\n🎶 **${truncate(current.title, 70)}** — ${truncate(current.artist, 45)} \`[${dur}]\``
    );
  } else {
    lines.push('**Сейчас ничего не играет.**');
  }

  if (slice.length > 0) {
    lines.push('\n**Далее в очереди:**');
    slice.forEach((track, i) => {
      const idx = start + i + 1;
      const dur = track.durationSeconds > 0 ? formatDuration(track.durationSeconds) : '--:--';
      lines.push(
        `\`${idx}.\` **${truncate(track.title, 60)}** — ${truncate(track.artist, 40)} \`[${dur}]\``
      );
    });
  } else {
    lines.push('\n*Очередь пуста. Добавьте треки командой `/play`!*');
  }

  const totalQueueSec = queue.reduce(
    (sum, t) => sum + (Number(t?.durationSeconds) > 0 ? Number(t.durationSeconds) : 0),
    0
  );

  const embed = new EmbedBuilder()
    .setColor(COLOR_BLURPLE)
    .setTitle(`📋 Очередь воспроизведения (${queue.length})`)
    .setDescription(lines.join('\n'))
    .setFooter({
      text: `Страница ${page}/${totalPages} • Повтор: ${formatLoopMode(guildQueue?.loopMode)} • Громкость: ${guildQueue?.volume ?? 100}%${
        totalQueueSec > 0 ? ` • Длительность: ${formatDuration(totalQueueSec)}` : ''
      }`,
    });

  const components = totalPages > 1 ? [buildQueuePaginationRow(page, totalPages)] : [];

  return { embed, components, page, totalPages };
}

export function buildSearchSelectComponents(tracks, searchToken) {
  const safeTracks = Array.isArray(tracks) ? tracks.slice(0, 10) : [];
  if (safeTracks.length === 0) {
    return [];
  }

  const options = safeTracks.map((track, idx) => {
    const dur = track.durationSeconds > 0 ? formatDuration(track.durationSeconds) : '--:--';
    return {
      label: truncate(`${idx + 1}. ${track.title || 'Без названия'}`, 100),
      description: truncate(`${track.artist || 'Неизвестный исполнитель'} • ${dur}`, 100),
      value: String(idx),
    };
  });

  const menu = new StringSelectMenuBuilder()
    .setCustomId(`mm:pick:${searchToken}`)
    .setPlaceholder('Выберите трек для воспроизведения...')
    .addOptions(options);

  return [new ActionRowBuilder().addComponents(menu)];
}

export function buildPlaylistSelectComponents(playlists, token) {
  const safePlaylists = Array.isArray(playlists) ? playlists.slice(0, 25) : [];
  if (safePlaylists.length === 0) {
    return [];
  }

  const options = safePlaylists.map((pl, idx) => {
    const trackCount = Array.isArray(pl?.tracks) ? pl.tracks.length : 0;
    return {
      label: truncate(pl?.name || `Плейлист #${idx + 1}`, 100),
      description: truncate(`Треков: ${trackCount}`, 100),
      value: String(idx),
    };
  });

  const menu = new StringSelectMenuBuilder()
    .setCustomId(`mm:playlist:${token}`)
    .setPlaceholder('Выберите плейлист MusicMatch...')
    .addOptions(options);

  return [new ActionRowBuilder().addComponents(menu)];
}

export function buildHelpEmbed(appUrl = config.appPublicUrl) {
  const embed = new EmbedBuilder()
    .setColor(COLOR_CYAN)
    .setTitle('🎧 MusicMatch Discord Voice Bot — Справка')
    .setDescription(
      'Воспроизведение музыки из MusicMatch, YouTube, Spotify и SoundCloud прямо в голосовом канале Discord с поддержкой DAVE E2EE.'
    )
    .addFields(
      {
        name: '🎵 Воспроизведение и поиск',
        value: [
          '`/play <запрос или ссылка>` — включить трек или добавить в очередь',
          '`/search <запрос>` — выбрать трек из результатов поиска',
          '`/trending [источник]` — топ треков MusicMatch',
          '`/nowplaying` — показать текущий трек и пульт управления',
          '`/queue [страница]` — посмотреть очередь',
        ].join('\n'),
      },
      {
        name: '🎛 Управление плеером',
        value: [
          '`/skip` • `/previous` — следующий / предыдущий трек',
          '`/pause` • `/resume` • `/stop` — пауза / продолжить / стоп',
          '`/volume <0-200>` — громкость воспроизведения',
          '`/loop <off|track|queue>` — режим повтора',
          '`/shuffle` • `/remove <номер>` • `/clear` — управление очередью',
        ].join('\n'),
      },
      {
        name: '🔊 Голосовой канал и аккаунт MusicMatch',
        value: [
          '`/join` • `/leave` — подключить / отключить бота',
          '`/link <код>` • `/unlink` — привязать / отвязать аккаунт MusicMatch',
          '`/likes` — включить любимые треки из MusicMatch',
          '`/playlist` — выбрать и включить ваш плейлист MusicMatch',
          '`/help` — показать эту справку',
        ].join('\n'),
      }
    )
    .setFooter({ text: 'MusicMatch • Управляйте ботом прямо из веб-приложения!' });

  if (isHttpUrl(appUrl)) {
    embed.setURL(appUrl);
  }

  return embed;
}
