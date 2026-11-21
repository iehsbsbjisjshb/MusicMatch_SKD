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
import 'api_config.dart';

class TelegramStatus {
  final bool enabled;
  final bool linked;
  final String botUsername;
  final String tgUsername;
  final String linkedAt;

  const TelegramStatus({
    required this.enabled,
    required this.linked,
    required this.botUsername,
    required this.tgUsername,
    this.linkedAt = '',
  });

  factory TelegramStatus.fromJson(Map<String, dynamic> json) {
    return TelegramStatus(
      enabled: json['enabled'] == true,
      linked: json['linked'] == true,
      botUsername: json['bot_username']?.toString() ?? '',
      tgUsername: json['tg_username']?.toString() ?? '',
      linkedAt: json['linked_at']?.toString() ?? '',
    );
  }
}

class TelegramLinkPayload {
  final String url;
  final String botUsername;
  final String deepLinkToken;

  const TelegramLinkPayload({
    required this.url,
    required this.botUsername,
    this.deepLinkToken = '',
  });
}

class _IdSetNotifier extends StateNotifier<Set<String>> {
  _IdSetNotifier() : super(const {});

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

/// Трек videoId, которые прямо сейчас отправляются в Telegram (защита от повторного клика + спиннер)
final telegramSendingIdsProvider =
    StateNotifierProvider<_IdSetNotifier, Set<String>>((ref) => _IdSetNotifier());

/// Трек videoId, недавно успешно отправленные (зелёная галочка 3 секунды)
final telegramSentIdsProvider =
    StateNotifierProvider<_IdSetNotifier, Set<String>>((ref) => _IdSetNotifier());

final telegramServiceProvider = Provider<TelegramService>((ref) => TelegramService());

final telegramStatusProvider = FutureProvider.autoDispose<TelegramStatus>((ref) async {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final token = Hive.isBoxOpen('user_prefs')
      ? (Hive.box('user_prefs').get('token') as String? ?? '')
      : '';
  if (token.isEmpty) {
    return const TelegramStatus(
      enabled: false,
      linked: false,
      botUsername: '',
      tgUsername: '',
    );
  }
  return ref.read(telegramServiceProvider).fetchStatus(baseUrl, token);
});

class TelegramService {
  String _getToken() {
    if (Hive.isBoxOpen('user_prefs')) {
      return Hive.box('user_prefs').get('token') as String? ?? '';
    }
    return '';
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.isNotEmpty) {
      final decoded = json.decode(data);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return null;
  }

  Future<TelegramStatus> fetchStatus(String baseUrl, String token) async {
    try {
      final resp = await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      ).get(
        '/telegram/status',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final map = _asMap(resp.data);
      if (map != null) {
        return TelegramStatus.fromJson(map);
      }
    } catch (_) {}
    return const TelegramStatus(
      enabled: false,
      linked: false,
      botUsername: '',
      tgUsername: '',
    );
  }

  Future<TelegramLinkPayload?> createLinkPayload(String baseUrl, String token) async {
    try {
      final resp = await Dio(BaseOptions(baseUrl: baseUrl)).post(
        '/telegram/link',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final map = _asMap(resp.data);
      final url = map?['url']?.toString() ?? '';
      if (url.isEmpty) return null;
      return TelegramLinkPayload(
        url: url,
        botUsername: map?['bot_username']?.toString() ?? '',
        deepLinkToken: map?['deep_link_token']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> linkAccount(BuildContext context, WidgetRef ref) async {
    await showTelegramLinkDialog(context, ref);
  }

  Future<void> showTelegramLinkDialog(
    BuildContext context,
    WidgetRef ref, {
    Track? pendingTrack,
    List<Track>? pendingPlaylistTracks,
    String? pendingPlaylistName,
  }) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для привязки Telegram');
      return;
    }
    final baseUrl = ref.read(apiBaseUrlProvider);

    final linkedNow = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _TelegramLinkDialog(
        service: this,
        baseUrl: baseUrl,
        token: token,
        onLinked: () => ref.invalidate(telegramStatusProvider),
      ),
    );

    if (linkedNow == true && context.mounted) {
      if (pendingTrack != null) {
        await sendTrackToTelegram(context, ref, pendingTrack);
      } else if (pendingPlaylistTracks != null && pendingPlaylistTracks.isNotEmpty) {
        await sendPlaylistToTelegram(
          context,
          ref,
          name: pendingPlaylistName ?? 'Плейлист MusicMatch',
          tracks: pendingPlaylistTracks,
        );
      }
    }
  }

  Future<void> openBotChat(WidgetRef ref, {String? botUsernameOverride}) async {
    var botName = botUsernameOverride ?? '';
    if (botName.isEmpty) {
      final cached = ref.read(telegramStatusProvider).valueOrNull?.botUsername ?? '';
      botName = cached;
    }
    if (botName.isEmpty) {
      botName = 'Tech23123_bot';
    }
    final uri = Uri.parse('https://t.me/$botName');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> unlinkAccount(BuildContext context, WidgetRef ref) async {
    final token = _getToken();
    if (token.isEmpty) return;
    final baseUrl = ref.read(apiBaseUrlProvider);
    try {
      await Dio(BaseOptions(baseUrl: baseUrl)).delete(
        '/telegram/link',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      ref.invalidate(telegramStatusProvider);
      if (context.mounted) {
        AppToast.info(context, 'Telegram отвязан');
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отвязать Telegram');
      }
    }
  }

  Future<void> sendTestMessage(BuildContext context, WidgetRef ref) async {
    final token = _getToken();
    if (token.isEmpty) return;
    final baseUrl = ref.read(apiBaseUrlProvider);
    try {
      await Dio(BaseOptions(baseUrl: baseUrl)).post(
        '/telegram/test',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      if (context.mounted) {
        AppToast.show(
          context,
          'Тестовое уведомление отправлено в Telegram',
          type: AppToastType.success,
          actionLabel: 'Открыть бота',
          onAction: () => openBotChat(ref),
        );
      }
    } on DioException catch (e) {
      if (!context.mounted) return;
      if ((e.response?.statusCode ?? 0) == 400) {
        await showTelegramLinkDialog(context, ref);
      } else {
        AppToast.error(context, 'Не удалось отправить тестовое сообщение');
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Ошибка проверки связи с Telegram');
      }
    }
  }

  Future<void> sendTrackToTelegram(
    BuildContext context,
    WidgetRef ref,
    Track track,
  ) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для отправки в Telegram');
      return;
    }
    final videoId = track.youtubeId ?? track.id;
    if (videoId.isEmpty) return;

    final sendingIds = ref.read(telegramSendingIdsProvider);
    if (sendingIds.contains(videoId)) return;

    final sendingNotifier = ref.read(telegramSendingIdsProvider.notifier);
    final sentNotifier = ref.read(telegramSentIdsProvider.notifier);
    sendingNotifier.add(videoId);
    final baseUrl = ref.read(apiBaseUrlProvider);
    AppToast.info(context, 'Отправка в Telegram: ${track.title}...');

    try {
      await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 60),
        ),
      ).post(
        '/telegram/send-track',
        data: {
          'video_id': videoId,
          'title': track.title,
          'artist': track.artist,
          'thumbnail_url': track.thumbnailUrl ?? '',
          'duration_seconds': track.duration.inSeconds,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      sentNotifier.add(videoId);
      Future.delayed(const Duration(seconds: 3), () {
        sentNotifier.remove(videoId);
      });
      if (context.mounted) {
        AppToast.show(
          context,
          'Трек отправлен в Telegram!',
          type: AppToastType.success,
          actionLabel: 'Открыть бота',
          onAction: () => openBotChat(ref),
        );
      }
    } on DioException catch (e) {
      if (!context.mounted) return;
      final statusCode = e.response?.statusCode ?? 0;
      if (statusCode == 400) {
        await showTelegramLinkDialog(context, ref, pendingTrack: track);
      } else {
        final map = _asMap(e.response?.data);
        final detail = map?['detail']?.toString() ?? 'Ошибка отправки в Telegram';
        AppToast.error(context, detail);
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отправить трек в Telegram');
      }
    } finally {
      sendingNotifier.remove(videoId);
    }
  }

  Future<void> sendPlaylistToTelegram(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    required List<Track> tracks,
  }) async {
    final token = _getToken();
    if (token.isEmpty) {
      AppToast.error(context, 'Войдите в аккаунт для отправки в Telegram');
      return;
    }
    if (tracks.isEmpty) {
      AppToast.info(context, 'Плейлист пуст');
      return;
    }
    final batch = tracks.take(25).toList();
    final baseUrl = ref.read(apiBaseUrlProvider);

    try {
      await Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      ).post(
        '/telegram/send-playlist',
        data: {
          'name': name,
          'tracks': batch
              .map((t) => {
                    'video_id': t.youtubeId ?? t.id,
                    'title': t.title,
                    'artist': t.artist,
                    'thumbnail_url': t.thumbnailUrl ?? '',
                    'duration_seconds': t.duration.inSeconds,
                  })
              .toList(),
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      if (context.mounted) {
        AppToast.show(
          context,
          'Список (${batch.length} трек.) открыт в боте — выберите «Треками» или «ZIP»',
          type: AppToastType.success,
          actionLabel: 'Открыть бота',
          onAction: () => openBotChat(ref),
        );
      }
    } on DioException catch (e) {
      if (!context.mounted) return;
      if ((e.response?.statusCode ?? 0) == 400) {
        await showTelegramLinkDialog(
          context,
          ref,
          pendingPlaylistTracks: batch,
          pendingPlaylistName: name,
        );
      } else {
        final map = _asMap(e.response?.data);
        final detail = map?['detail']?.toString() ?? 'Ошибка отправки плейлиста';
        AppToast.error(context, detail);
      }
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, 'Не удалось отправить плейлист в Telegram');
      }
    }
  }
}

class _TelegramLinkDialog extends StatefulWidget {
  final TelegramService service;
  final String baseUrl;
  final String token;
  final VoidCallback onLinked;

  const _TelegramLinkDialog({
    required this.service,
    required this.baseUrl,
    required this.token,
    required this.onLinked,
  });

  @override
  State<_TelegramLinkDialog> createState() => _TelegramLinkDialogState();
}

class _TelegramLinkDialogState extends State<_TelegramLinkDialog> {
  TelegramLinkPayload? _payload;
  bool _loading = true;
  bool _linked = false;
  String _tgUsername = '';
  String _error = '';
  Timer? _pollTimer;
  Timer? _timeoutTimer;

  @override
  void initState() {
    super.initState();
    _initLink();
  }

  Future<void> _initLink() async {
    final p = await widget.service.createLinkPayload(widget.baseUrl, widget.token);
    if (!mounted) return;
    if (p == null) {
      setState(() {
        _loading = false;
        _error = 'Telegram-бот временно недоступен на сервере';
      });
      return;
    }
    setState(() {
      _payload = p;
      _loading = false;
    });
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _timeoutTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final st = await widget.service.fetchStatus(widget.baseUrl, widget.token);
      if (!mounted) return;
      if (st.linked) {
        _pollTimer?.cancel();
        _timeoutTimer?.cancel();
        widget.onLinked();
        setState(() {
          _linked = true;
          _tgUsername = st.tgUsername;
        });
        await Future.delayed(const Duration(milliseconds: 850));
        if (mounted) Navigator.of(context).pop(true);
      }
    });
    _timeoutTimer = Timer(const Duration(minutes: 2), () {
      _pollTimer?.cancel();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _timeoutTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final botLabel = _payload?.botUsername.isNotEmpty == true
        ? '@${_payload!.botUsername}'
        : '@Tech23123_bot';

    return Dialog(
      backgroundColor: const Color(0xFF17142B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: const Color(0xFF29B6F6).withValues(alpha: 0.38)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (_linked ? const Color(0xFF10B981) : const Color(0xFF29B6F6))
                      .withValues(alpha: 0.16),
                ),
                child: Icon(
                  _linked ? Icons.check_circle_rounded : Icons.telegram,
                  color: _linked ? const Color(0xFF10B981) : const Color(0xFF29B6F6),
                  size: 32,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _linked ? 'Telegram подключён!' : 'Привязка $botLabel',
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
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              else if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                  ),
                )
              else if (_linked)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _tgUsername.isNotEmpty
                        ? 'Аккаунт @$_tgUsername привязан. Закрываю окно...'
                        : 'Аккаунт успешно привязан!',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF10B981), fontSize: 13),
                  ),
                )
              else ...[
                const Text(
                  '1. Нажмите кнопку ниже и выберите Start в Telegram.\n2. Вернитесь сюда — статус обновится автоматически.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF29B6F6),
                        ),
                      ),
                      SizedBox(width: 9),
                      Text(
                        'Ожидаю нажатия Start в Telegram...',
                        style: TextStyle(color: Color(0xFF29B6F6), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    // Синхронный вызов launchUrl без await до него — чтобы браузер не заблокировал попап
                    onPressed: () {
                      final url = _payload?.url;
                      if (url != null && url.isNotEmpty) {
                        launchUrl(
                          Uri.parse(url),
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF29B6F6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(
                      'Открыть $botLabel',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final url = _payload?.url ?? '';
                          if (url.isEmpty) return;
                          await Clipboard.setData(ClipboardData(text: url));
                          if (context.mounted) {
                            AppToast.success(context, 'Ссылка привязки скопирована');
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.copy, size: 15),
                        label: const Text('Копировать', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
