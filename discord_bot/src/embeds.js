import {
  ActionRowBuilder,
  ButtonBuilder,
  ButtonStyle,
  EmbedBuilder,
  StringSelectMenuBuilder,
} from 'discord.js';
import { config } from './config.js';

export const COLOR_BLURPLE = 0x5865f2;
export const COLOR_CYAN = 0x00e5ff;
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
      return 'Трек 🔂';
    case 'queue':
      return 'Очередь 🔁';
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

export function buildNowPlayingEmbed(guildQueue, appUrl = config.appPublicUrl) {
  const current = guildQueue?.current || null;
  const embed = new EmbedBuilder().setColor(COLOR_BLURPLE);

  if (!current) {
    embed
      .setTitle('🎵 Сейчас ничего не играет')
      .setDescription(
        'Используйте `/play <название или ссылка>`, `/trending` или запустите трек прямо с сайта MusicMatch.'
      )
      .setFooter({ text: 'MusicMatch Voice Bot • DAVE E2EE' });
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
  const statusLabel = guildQueue.paused
    ? '⏸ На паузе — MusicMatch'
    : '🎵 Сейчас играет — MusicMatch';

  embed
    .setColor(guildQueue.paused ? COLOR_BLURPLE : COLOR_CYAN)
    .setAuthor({
      name: statusLabel,
      url: isHttpUrl(appUrl) ? appUrl : undefined,
    })
    .setTitle(truncate(current.title || 'Без названия', 256))
    .setDescription(
      `**${truncate(current.artist || 'Неизвестный исполнитель', 180)}**\n\`${progress}\``
    )
    .addFields(
      { name: '🔊 Громкость', value: `${guildQueue.volume ?? 100}%`, inline: true },
      { name: '🔁 Повтор', value: formatLoopMode(guildQueue.loopMode), inline: true },
      { name: '📋 В очереди', value: `${guildQueue.queue?.length ?? 0}`, inline: true }
    )
    .setFooter({
      text: current.requestedBy
        ? `Запросил: ${truncate(current.requestedBy, 60)} • MusicMatch Voice`
        : 'MusicMatch Voice Bot • DAVE E2EE',
    });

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

  const loopEmoji = loopMode === 'track' ? '🔂' : '🔁';
  const loopStyle = loopMode === 'off' ? ButtonStyle.Secondary : ButtonStyle.Primary;

  const row1 = new ActionRowBuilder().addComponents(
    new ButtonBuilder()
      .setCustomId('mm:prev')
      .setEmoji('⏮️')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(!hasHistory),
    new ButtonBuilder()
      .setCustomId('mm:toggle')
      .setEmoji('⏯️')
      .setStyle(paused ? ButtonStyle.Success : ButtonStyle.Primary)
      .setDisabled(!hasCurrent),
    new ButtonBuilder()
      .setCustomId('mm:skip')
      .setEmoji('⏭️')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(!hasCurrent),
    new ButtonBuilder()
      .setCustomId('mm:loop')
      .setEmoji(loopEmoji)
      .setStyle(loopStyle),
    new ButtonBuilder()
      .setCustomId('mm:shuffle')
      .setEmoji('🔀')
      .setStyle(ButtonStyle.Secondary)
      .setDisabled(queueLen < 2)
  );

  const row2 = new ActionRowBuilder().addComponents(
    new ButtonBuilder()
      .setCustomId('mm:voldown')
      .setEmoji('🔉')
      .setLabel('-15%')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:volup')
      .setEmoji('🔊')
      .setLabel('+15%')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:queue')
      .setEmoji('📋')
      .setLabel('Очередь')
      .setStyle(ButtonStyle.Secondary),
    new ButtonBuilder()
      .setCustomId('mm:stop')
      .setEmoji('⏹️')
      .setStyle(ButtonStyle.Danger)
      .setDisabled(!hasCurrent && queueLen === 0),
    new ButtonBuilder()
      .setCustomId('mm:leave')
      .setEmoji('🚪')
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
