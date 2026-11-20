import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/track.dart';
import '../presentation/app_toast.dart';
import '../presentation/liquid_glass.dart';
import 'api_config.dart';

const Color kDiscordBlurple = Color(0xFF5865F2);
const Color kDiscordBlurpleLight = Color(0xFF7983F5);

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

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

class _DiscordIdSetNotifier extends StateNotifier<Set<String>> {
  _DiscordIdSetNotifier() : super(const {});

  void add(String id) {
    if (state.contains(id)) return;
    state = {...state, id};
  }

  void remove(String id) {
    if (!state.contains(id)) return;
    final next = Set<String>.from(state)..remove(id);
    state = next;
  }
}

/// Трек videoId (или playlist:<name>), которые прямо сейчас отправляются в Discord
final discordSendingIdsProvider =
    StateNotifierProvider<_DiscordIdSetNotifier, Set<String>>(
  (ref) => _DiscordIdSetNotifier(),
);

/// Трек videoId (или playlist:<name>), недавно успешно отправленные (зелёная галочка 3 сек)
final discordSentIdsProvider =
    StateNotifierProvider<_DiscordIdSetNotifier, Set<String>>(
  (ref) => _DiscordIdSetNotifier(),
);

/// Индикатор выполняющейся команды управления голосовым плеером
final discordControlBusyProvider = StateProvider<bool>((ref) => false);

final discordServiceProvider = Provider<DiscordService>((ref) => DiscordService());

final discordStatusProvider =
    FutureProvider.autoDispose<DiscordStatus>((ref) async {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final token = Hive.isBoxOpen('user_prefs')
      ? (Hive.box('user_prefs').get('token') as String? ?? '')
      : '';
  if (token.isEmpty) {
    return const DiscordStatus.empty();
  }
  return ref.read(discordServiceProvider).fetchStatus(baseUrl, token);
});

class DiscordService {
  static String trackKey(Track track) {
    final yt = track.youtubeId;
    if (yt != null && yt.isNotEmpty) return yt;
    return track.id;
  }

  static String playlistKey(String playlistName) => 'playlist:$playlistName';

  String _getToken() {
    if (Hive.isBoxOpen('user_prefs')) {
      return Hive.box('user_prefs').get('token') as String? ?? '';
    }
    return '';
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = json.decode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  String _extractDioError(DioException e, String fallback) {
    final map = _asMap(e.response?.data);
    final serverError = map?['error']?.toString().trim() ?? '';
    if (serverError.isNotEmpty) return serverError;
    final detail = map?['detail']?.toString().trim() ?? '';
    if (detail.isNotEmpty) return detail;

    final statusCode = e.response?.statusCode ?? 0;
    if (statusCode == 503) {
      return 'Discord-бот сейчас не в сети. Попробуйте через пару секунд.';
    }
    if (statusCode == 504 ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return 'Discord-бот не ответил вовремя. Проверьте, что вы в голосовом канале.';
    }
    return fallback;
  }

  void _safeInvalidateStatus(WidgetRef ref) {
    try {
      ref.invalidate(discordStatusProvider);
    } catch (_) {}
  }

  Future<DiscordStatus> fetchStatus(String baseUrl, String token) async {
    try {
      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      ).get(
        '/discord/status',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final map = _asMap(resp.data);
      if (map != null) {
        return DiscordStatus.fromJson(map);
      }
    } catch (_) {}
    return const DiscordStatus.empty();
  }

  Future<DiscordLinkPayload?> createLinkCode(String baseUrl, String token) async {
    try {
      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      ).post(
        '/discord/link',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final map = _asMap(resp.data);
      if (map == null) return null;
      final payload = DiscordLinkPayload.fromJson(map);
      if (payload.code.isEmpty) return null;
      return payload;
    } catch (_) {
      return null;
    }
  }

  Future<void> openInviteUrl(String inviteUrl) async {
    final trimmed = inviteUrl.trim();
    if (trimmed.isEmpty) return;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<bool> showDiscordLinkDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для привязки Discord');
      return false;
    }
    final baseUrl = ref.read(apiBaseUrlProvider);

    final linkedNow = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _DiscordLinkDialog(
        service: this,
        baseUrl: baseUrl,
        token: token,
        onLinked: () => _safeInvalidateStatus(ref),
      ),
    );

    return linkedNow == true;
  }

  Future<void> unlinkAccount(BuildContext context, WidgetRef ref) async {
    final token = _getToken();
    if (token.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        ),
        title: const Text(
          'Отвязать Discord?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Вы сможете снова привязать аккаунт Discord в любой момент командой /link.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Отвязать'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    final baseUrl = ref.read(apiBaseUrlProvider);
    try {
      await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      ).delete(
        '/discord/link',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      _safeInvalidateStatus(ref);
      if (context.mounted) {
        AppToast.info(context, 'Discord отвязан');
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отвязать Discord');
      }
    }
  }

  Future<void> playTrackWithUi(
    BuildContext context,
    WidgetRef ref,
    Track track, {
    bool playNow = false,
  }) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для воспроизведения в Discord');
      return;
    }

    final videoId = trackKey(track);
    if (videoId.isEmpty) return;

    if (ref.read(discordSendingIdsProvider).contains(videoId)) return;

    final sendingNotifier = ref.read(discordSendingIdsProvider.notifier);
    final sentNotifier = ref.read(discordSentIdsProvider.notifier);
    final baseUrl = ref.read(apiBaseUrlProvider);

    sendingNotifier.add(videoId);
    try {
      final status = await fetchStatus(baseUrl, token);
      if (!status.linked) {
        sendingNotifier.remove(videoId);
        if (!context.mounted) return;
        final linkedNow = await showDiscordLinkDialog(context, ref);
        if (!linkedNow || !context.mounted) return;
        sendingNotifier.add(videoId);
      }

      if (context.mounted) {
        AppToast.info(context, 'Включаем в Discord: ${track.title}...');
      }

      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 12),
        ),
      ).post(
        '/discord/play',
        data: {
          'video_id': videoId,
          'title': track.title,
          'artist': track.artist,
          'thumbnail_url': track.thumbnailUrl ?? '',
          'duration_seconds': track.duration.inSeconds,
          'source': track.source.isNotEmpty ? track.source : 'youtube',
          'play_now': playNow,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final map = _asMap(resp.data);
      final message = map?['message']?.toString().trim();

      sentNotifier.add(videoId);
      Future.delayed(const Duration(seconds: 3), () {
        sentNotifier.remove(videoId);
      });

      Future.delayed(const Duration(milliseconds: 450), () {
        _safeInvalidateStatus(ref);
      });

      if (context.mounted) {
        AppToast.success(
          context,
          (message != null && message.isNotEmpty)
              ? message
              : 'Добавлено в Discord: ${track.title}',
        );
      }
    } on DioException catch (e) {
      if (!context.mounted) return;
      final errorMsg = _extractDioError(
        e,
        'Не удалось включить трек в Discord. Проверьте голосовой канал.',
      );
      AppToast.error(context, errorMsg);
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отправить трек в Discord');
      }
    } finally {
      sendingNotifier.remove(videoId);
    }
  }

  Future<void> playPlaylistWithUi(
    BuildContext context,
    WidgetRef ref,
    String playlistName,
    List<Track> tracks,
  ) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для воспроизведения в Discord');
      return;
    }
    if (tracks.isEmpty) {
      AppToast.info(context, 'Плейлист пуст');
      return;
    }

    final key = playlistKey(playlistName);
    if (ref.read(discordSendingIdsProvider).contains(key)) return;

    final sendingNotifier = ref.read(discordSendingIdsProvider.notifier);
    final sentNotifier = ref.read(discordSentIdsProvider.notifier);
    final baseUrl = ref.read(apiBaseUrlProvider);

    sendingNotifier.add(key);
    try {
      final status = await fetchStatus(baseUrl, token);
      if (!status.linked) {
        sendingNotifier.remove(key);
        if (!context.mounted) return;
        final linkedNow = await showDiscordLinkDialog(context, ref);
        if (!linkedNow || !context.mounted) return;
        sendingNotifier.add(key);
      }

      final batch = tracks.take(25).toList();
      if (context.mounted) {
        AppToast.info(
          context,
          'Отправляем плейлист «$playlistName» (${batch.length}) в Discord...',
        );
      }

      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 12),
        ),
      ).post(
        '/discord/play-playlist',
        data: {
          'name': playlistName,
          'tracks': batch
              .map(
                (t) => {
                  'video_id': trackKey(t),
                  'title': t.title,
                  'artist': t.artist,
                  'thumbnail_url': t.thumbnailUrl ?? '',
                  'duration_seconds': t.duration.inSeconds,
                  'source': t.source.isNotEmpty ? t.source : 'youtube',
                },
              )
              .toList(),
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final map = _asMap(resp.data);
      final message = map?['message']?.toString().trim();
      final queued = _parseInt(map?['queued'], fallback: batch.length);

      sentNotifier.add(key);
      Future.delayed(const Duration(seconds: 3), () {
        sentNotifier.remove(key);
      });

      Future.delayed(const Duration(milliseconds: 450), () {
        _safeInvalidateStatus(ref);
      });

      if (context.mounted) {
        AppToast.success(
          context,
          (message != null && message.isNotEmpty)
              ? message
              : 'Добавлено в Discord: $queued трек(ов) из «$playlistName»',
        );
      }
    } on DioException catch (e) {
      if (!context.mounted) return;
      final errorMsg = _extractDioError(
        e,
        'Не удалось включить плейлист в Discord. Проверьте голосовой канал.',
      );
      AppToast.error(context, errorMsg);
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отправить плейлист в Discord');
      }
    } finally {
      sendingNotifier.remove(key);
    }
  }

  Future<void> sendControlWithUi(
    BuildContext context,
    WidgetRef ref,
    String action, {
    String value = '',
  }) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для управления Discord-ботом');
      return;
    }
    if (ref.read(discordControlBusyProvider)) return;

    final busyNotifier = ref.read(discordControlBusyProvider.notifier);
    busyNotifier.state = true;
    final baseUrl = ref.read(apiBaseUrlProvider);

    try {
      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 12),
        ),
      ).post(
        '/discord/control',
        data: {
          'action': action,
          'value': value,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final map = _asMap(resp.data);
      final message = map?['message']?.toString().trim();

      if (context.mounted) {
        AppToast.success(
          context,
          (message != null && message.isNotEmpty)
              ? message
              : _defaultControlFeedback(action),
        );
      }

      await Future.delayed(const Duration(milliseconds: 400));
      _safeInvalidateStatus(ref);
    } on DioException catch (e) {
      if (context.mounted) {
        final errorMsg = _extractDioError(
          e,
          'Не удалось выполнить команду Discord-бота',
        );
        AppToast.error(context, errorMsg);
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Ошибка управления Discord-ботом');
      }
    } finally {
      busyNotifier.state = false;
    }
  }

  String _defaultControlFeedback(String action) {
    switch (action) {
      case 'pause':
        return 'Воспроизведение в Discord на паузе';
      case 'resume':
        return 'Воспроизведение в Discord продолжено';
      case 'skip':
        return 'Трек пропущен';
      case 'previous':
        return 'Предыдущий трек';
      case 'stop':
        return 'Воспроизведение остановлено';
      case 'leave':
        return 'Бот вышел из голосового канала';
      case 'shuffle':
        return 'Очередь перемешана';
      case 'loop':
        return 'Режим повтора обновлён';
      case 'volume':
        return 'Громкость обновлена';
      default:
        return 'Команда отправлена в Discord';
    }
  }
}

class _DiscordLinkDialog extends StatefulWidget {
  final DiscordService service;
  final String baseUrl;
  final String token;
  final VoidCallback onLinked;

  const _DiscordLinkDialog({
    required this.service,
    required this.baseUrl,
    required this.token,
    required this.onLinked,
  });

  @override
  State<_DiscordLinkDialog> createState() => _DiscordLinkDialogState();
}

class _DiscordLinkDialogState extends State<_DiscordLinkDialog> {
  DiscordLinkPayload? _payload;
  bool _loading = true;
  bool _linked = false;
  bool _copied = false;
  bool _pollInFlight = false;
  String _discordUsername = '';
  String _error = '';
  int _remainingSeconds = 0;

  Timer? _pollTimer;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _initLink();
  }

  Future<void> _initLink() async {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    if (mounted) {
      setState(() {
        _loading = true;
        _error = '';
        _copied = false;
      });
    }

    final payload =
        await widget.service.createLinkCode(widget.baseUrl, widget.token);
    if (!mounted) return;
    if (payload == null) {
      setState(() {
        _loading = false;
        _error = 'Discord-бот временно недоступен на сервере';
      });
      return;
    }

    setState(() {
      _payload = payload;
      _remainingSeconds =
          payload.expiresInSeconds > 0 ? payload.expiresInSeconds : 600;
      _loading = false;
    });
    _startTimers();
  }

  void _startTimers() {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_remainingSeconds <= 1) {
        timer.cancel();
        _pollTimer?.cancel();
        setState(() => _remainingSeconds = 0);
      } else {
        setState(() => _remainingSeconds -= 1);
      }
    });

    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) async {
      if (_pollInFlight || _linked || !mounted) return;
      _pollInFlight = true;
      try {
        final st =
            await widget.service.fetchStatus(widget.baseUrl, widget.token);
        if (!mounted) return;
        if (st.linked) {
          _pollTimer?.cancel();
          _countdownTimer?.cancel();
          widget.onLinked();
          setState(() {
            _linked = true;
            _discordUsername = st.discordUsername;
          });
          AppToast.success(
            context,
            st.discordUsername.isNotEmpty
                ? 'Discord @${st.discordUsername} успешно привязан!'
                : 'Discord успешно привязан!',
          );
          await Future.delayed(const Duration(milliseconds: 750));
          if (mounted) Navigator.of(context).pop(true);
        }
      } finally {
        _pollInFlight = false;
      }
    });
  }

  String _formatCountdown(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final botLabel = _payload?.botUsername.isNotEmpty == true
        ? _payload!.botUsername
        : 'MusicMatch Bot';
    final inviteUrl = _payload?.inviteUrl ?? '';
    final command = _payload?.command ?? '';
    final isExpired = !_loading && !_linked && _error.isEmpty && _remainingSeconds <= 0;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 410),
        child: LiquidGlassContainer(
          borderRadius: 22,
          blur: 22,
          opacity: 0.86,
          tintColor: const Color(0xFF15132B),
          border: Border.all(
            color: (_linked ? const Color(0xFF10B981) : kDiscordBlurple)
                .withValues(alpha: 0.5),
            width: 1.2,
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: (_linked ? const Color(0xFF10B981) : kDiscordBlurple)
                  .withValues(alpha: 0.22),
              blurRadius: 24,
            ),
          ],
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: (_linked ? const Color(0xFF10B981) : kDiscordBlurple)
                        .withValues(alpha: 0.18),
                    border: Border.all(
                      color:
                          (_linked ? const Color(0xFF10B981) : kDiscordBlurple)
                              .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Icon(
                    _linked
                        ? Icons.check_circle_rounded
                        : Icons.headset_mic_rounded,
                    color: _linked ? const Color(0xFF10B981) : kDiscordBlurpleLight,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _linked ? 'Discord подключён!' : 'Привязка Discord ($botLabel)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: kDiscordBlurple,
                    ),
                  )
                else if (_error.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _error,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: Colors.redAccent, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _initLink,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kDiscordBlurpleLight,
                          side: BorderSide(
                            color: kDiscordBlurple.withValues(alpha: 0.5),
                          ),
                        ),
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Повторить'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text(
                          'Закрыть',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ],
                  ),
                ] else if (_linked)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _discordUsername.isNotEmpty
                          ? 'Аккаунт @$_discordUsername привязан. Закрываю окно...'
                          : 'Аккаунт успешно привязан!',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  )
                else ...[
                  // ШАГ 1: Пригласить бота
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Шаг 1. Добавьте бота на свой сервер',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Если бот уже есть на вашем сервере, переходите сразу к шагу 2.',
                          style: TextStyle(color: Colors.white54, fontSize: 11.5),
                        ),
                        if (inviteUrl.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              // Синхронный вызов launchUrl без await до него — чтобы браузер не заблокировал вкладку
                              onPressed: () {
                                widget.service.openInviteUrl(inviteUrl);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kDiscordBlurple,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.open_in_new_rounded, size: 17),
                              label: const Text(
                                'Пригласить бота на сервер',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // ШАГ 2: Команда /link с кнопкой копирования и таймером
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: kDiscordBlurple.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'Шаг 2. Отправьте команду в Discord',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (isExpired
                                        ? Colors.redAccent
                                        : kDiscordBlurple)
                                    .withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isExpired
                                    ? 'Истёк'
                                    : _formatCountdown(_remainingSeconds),
                                style: TextStyle(
                                  color: isExpired
                                      ? Colors.redAccent
                                      : kDiscordBlurpleLight,
                                  fontSize: 11.5,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.38),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  command,
                                  style: const TextStyle(
                                    color: Color(0xFF00E5FF),
                                    fontFamily: 'monospace',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: isExpired
                                    ? _initLink
                                    : () async {
                                        if (command.isEmpty) return;
                                        await Clipboard.setData(
                                          ClipboardData(text: command),
                                        );
                                        if (!mounted || !context.mounted) return;
                                        setState(() => _copied = true);
                                        AppToast.success(
                                          context,
                                          'Команда $command скопирована',
                                        );
                                        Future.delayed(
                                          const Duration(seconds: 2),
                                          () {
                                            if (mounted) {
                                              setState(() => _copied = false);
                                            }
                                          },
                                        );
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isExpired
                                      ? Colors.orangeAccent
                                      : (_copied
                                          ? const Color(0xFF10B981)
                                          : kDiscordBlurple),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                ),
                                icon: Icon(
                                  isExpired
                                      ? Icons.refresh
                                      : (_copied
                                          ? Icons.check_rounded
                                          : Icons.copy_rounded),
                                  size: 14,
                                ),
                                label: Text(
                                  isExpired
                                      ? 'Обновить'
                                      : (_copied ? 'Готово' : 'Копировать'),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // ШАГ 3: Ожидание автоматического подтверждения
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: kDiscordBlurple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: kDiscordBlurple.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isExpired)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kDiscordBlurpleLight,
                            ),
                          )
                        else
                          const Icon(
                            Icons.timer_off_outlined,
                            size: 15,
                            color: Colors.orangeAccent,
                          ),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Text(
                            isExpired
                                ? 'Срок кода истёк — нажмите «Обновить»'
                                : 'Ожидаю команду /link в Discord...',
                            style: TextStyle(
                              color: isExpired
                                  ? Colors.orangeAccent
                                  : kDiscordBlurpleLight,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text(
                          'Отмена',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
