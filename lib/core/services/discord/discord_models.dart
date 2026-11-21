part of '../discord_service.dart';

class DiscordVoiceNowPlaying {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int durationSeconds;

  const DiscordVoiceNowPlaying({
    required this.videoId,
    required this.title,
    required this.artist,
    this.thumbnailUrl = '',
    this.durationSeconds = 0,
  });

  factory DiscordVoiceNowPlaying.fromJson(Map<String, dynamic> json) {
    return DiscordVoiceNowPlaying(
      videoId: json['video_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      artist: json['artist']?.toString() ?? '',
      thumbnailUrl: json['thumbnail_url']?.toString() ?? '',
      durationSeconds: _parseInt(json['duration_seconds']),
    );
  }
}

class DiscordVoiceState {
  final bool inVoice;
  final String guildId;
  final String guildName;
  final String channelName;
  final DiscordVoiceNowPlaying? nowPlaying;
  final bool paused;
  final int volume;
  final String loopMode;
  final int queueLength;
  final int positionSeconds;

  const DiscordVoiceState({
    this.inVoice = false,
    this.guildId = '',
    this.guildName = '',
    this.channelName = '',
    this.nowPlaying,
    this.paused = false,
    this.volume = 100,
    this.loopMode = 'off',
    this.queueLength = 0,
    this.positionSeconds = 0,
  });

  const DiscordVoiceState.empty() : this();

  factory DiscordVoiceState.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DiscordVoiceState.empty();
    final rawNowPlaying = json['now_playing'];
    DiscordVoiceNowPlaying? parsedNowPlaying;
    if (rawNowPlaying is Map) {
      parsedNowPlaying = DiscordVoiceNowPlaying.fromJson(
        Map<String, dynamic>.from(rawNowPlaying),
      );
    }
    return DiscordVoiceState(
      inVoice: json['in_voice'] == true,
      guildId: json['guild_id']?.toString() ?? '',
      guildName: json['guild_name']?.toString() ?? '',
      channelName: json['channel_name']?.toString() ?? '',
      nowPlaying: parsedNowPlaying,
      paused: json['paused'] == true,
      volume: _parseInt(json['volume'], fallback: 100),
      loopMode: (json['loop_mode']?.toString().isNotEmpty == true)
          ? json['loop_mode'].toString()
          : 'off',
      queueLength: _parseInt(json['queue_length']),
      positionSeconds: _parseInt(json['position_seconds']),
    );
  }
}

class DiscordStatus {
  final bool configured;
  final bool botOnline;
  final String botUsername;
  final String botId;
  final String inviteUrl;
  final bool linked;
  final String discordUserId;
  final String discordUsername;
  final String guildId;
  final String guildName;
  final String linkedAt;
  final DiscordVoiceState voice;

  const DiscordStatus({
    this.configured = false,
    this.botOnline = false,
    this.botUsername = '',
    this.botId = '',
    this.inviteUrl = '',
    this.linked = false,
    this.discordUserId = '',
    this.discordUsername = '',
    this.guildId = '',
    this.guildName = '',
    this.linkedAt = '',
    this.voice = const DiscordVoiceState.empty(),
  });

  const DiscordStatus.empty() : this();

  factory DiscordStatus.fromJson(Map<String, dynamic> json) {
    final rawVoice = json['voice'];
    final voiceMap =
        rawVoice is Map ? Map<String, dynamic>.from(rawVoice) : null;
    return DiscordStatus(
      configured: json['configured'] == true,
      botOnline: json['bot_online'] == true,
      botUsername: json['bot_username']?.toString() ?? '',
      botId: json['bot_id']?.toString() ?? '',
      inviteUrl: json['invite_url']?.toString() ?? '',
      linked: json['linked'] == true,
      discordUserId: json['discord_user_id']?.toString() ?? '',
      discordUsername: json['discord_username']?.toString() ?? '',
      guildId: json['guild_id']?.toString() ?? '',
      guildName: json['guild_name']?.toString() ?? '',
      linkedAt: json['linked_at']?.toString() ?? '',
      voice: DiscordVoiceState.fromJson(voiceMap),
    );
  }
}

class DiscordLinkPayload {
  final String code;
  final String command;
  final int expiresInSeconds;
  final String botUsername;
  final String inviteUrl;

  const DiscordLinkPayload({
    required this.code,
    required this.command,
    this.expiresInSeconds = 600,
    this.botUsername = '',
    this.inviteUrl = '',
  });

  factory DiscordLinkPayload.fromJson(Map<String, dynamic> json) {
    final code = json['code']?.toString() ?? '';
    final rawCommand = json['command']?.toString() ?? '';
    return DiscordLinkPayload(
      code: code,
      command: rawCommand.isNotEmpty
          ? rawCommand
          : (code.isNotEmpty ? '/link $code' : ''),
      expiresInSeconds: _parseInt(json['expires_in_seconds'], fallback: 600),
      botUsername: json['bot_username']?.toString() ?? '',
      inviteUrl: json['invite_url']?.toString() ?? '',
    );
  }
}
