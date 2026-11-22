import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/presentation/app_toast.dart';
import '../../../../core/presentation/server_settings_dialog.dart';
import '../../../../core/services/api_config.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/services/e2e_service.dart';
import '../../../../core/services/music_preferences_service.dart';
import '../../../chat/presentation/chat_provider.dart';

/// Отдельная страница «Настройки», открываемая по шестерёнке из Профиля.
class ProfileSettingsPage extends ConsumerStatefulWidget {
  const ProfileSettingsPage({super.key});

  @override
  ConsumerState<ProfileSettingsPage> createState() =>
      _ProfileSettingsPageState();
}

class _ProfileSettingsPageState extends ConsumerState<ProfileSettingsPage> {
  bool _autoPlay = true;
  bool _highQuality = true;
  bool _prewarmNext = true;
  bool _rememberVolume = true;
  String _defaultSource = 'all';

  bool _bgSync = true;
  bool _soundEnabled = true;
  bool _sendTyping = true;
  bool _autoLoadImages = true;
  bool _sendOnEnter = true;
  bool _compactLists = false;

  bool _showAboutDetails = false;
  bool _pinging = false;
  String? _pingResult;
  String _myPublicKey = '';

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _loadPublicKey();
  }

  void _loadPrefs() {
    if (!Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    setState(() {
      _autoPlay = box.get('pref_auto_play', defaultValue: true) as bool;
      _highQuality = box.get('pref_high_quality', defaultValue: true) as bool;
      _prewarmNext = box.get('pref_prewarm_next', defaultValue: true) as bool;
      _rememberVolume =
          box.get('pref_remember_volume', defaultValue: true) as bool;
      _defaultSource =
          box.get('pref_default_source', defaultValue: 'all') as String;

      _bgSync = box.get('pref_bg_sync', defaultValue: true) as bool;
      _soundEnabled =
          box.get('pref_sound_enabled', defaultValue: true) as bool;
      _sendTyping = box.get('pref_send_typing', defaultValue: true) as bool;
      _autoLoadImages =
          box.get('pref_autoload_images', defaultValue: true) as bool;
      _sendOnEnter =
          box.get('pref_send_on_enter', defaultValue: true) as bool;
      _compactLists =
          box.get('pref_compact_lists', defaultValue: false) as bool;
    });
  }

  Future<void> _loadPublicKey() async {
    try {
      final key = await E2EService().getOrCreatePublicKey();
      if (mounted) setState(() => _myPublicKey = key);
    } catch (_) {}
  }

  void _setPref(String key, dynamic val) {
    if (Hive.isBoxOpen('user_prefs')) {
      Hive.box('user_prefs').put(key, val);
    }
  }

  Future<void> _testServerPing() async {
    setState(() {
      _pinging = true;
      _pingResult = null;
    });
    final baseUrl = ref.read(apiBaseUrlProvider);
    final sw = Stopwatch()..start();
    try {
      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 6)),
      ).get('$baseUrl/health');
      sw.stop();
      if (mounted) {
        setState(() {
          _pinging = false;
          _pingResult =
              'HTTP ${resp.statusCode} • ${sw.elapsedMilliseconds} мс';
        });
      }
    } catch (_) {
      sw.stop();
      if (mounted) {
        setState(() {
          _pinging = false;
          _pingResult = 'Нет ответа (${sw.elapsedMilliseconds} мс)';
        });
      }
    }
  }

  Future<void> _clearMusicFeedCache() async {
    if (!Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    final keysToRemove = box.keys
        .where((k) =>
            k.toString().startsWith('feed_') ||
            k.toString().startsWith('trending_') ||
            k.toString().startsWith('rec_'))
        .toList();
    for (final k in keysToRemove) {
      await box.delete(k);
    }
    if (mounted) {
      AppToast.show(context, 'Кэш ленты очищен (${keysToRemove.length})');
    }
  }

  Future<void> _clearImageCache() async {
    await CachedNetworkImage.evictFromCache('');
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    if (mounted) {
      AppToast.show(context, 'Кэш изображений очищен');
    }
  }

  Future<void> _clearLocalChatHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141726),
        title: const Text(
          'Очистить локальный кэш чатов?',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: const Text(
          'Удалит сохранённые на этом устройстве сообщения. Аккаунт не пострадает.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (Hive.isBoxOpen('chat_messages')) {
      await Hive.box('chat_messages').clear();
    }
    if (mounted) {
      AppToast.show(context, 'Локальный кэш чатов очищен');
    }
  }

  Future<void> _resetAllPreferences() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141726),
        title: const Text(
          'Сбросить настройки?',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: const Text(
          'Все переключатели плеера и чата вернутся к значениям по умолчанию.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style:
                ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сбросить'),
          ),
        ],
      ),
    );
    if (confirm != true || !Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    final prefKeys =
        box.keys.where((k) => k.toString().startsWith('pref_')).toList();
    for (final k in prefKeys) {
      await box.delete(k);
    }
    _loadPrefs();
    if (mounted) {
      AppToast.show(context, 'Настройки сброшены');
    }
  }

  Future<void> _confirmLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141726),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Выйти из аккаунта?',
          style: TextStyle(color: Colors.white, fontSize: 17),
        ),
        content: const Text(
          'Вы сможете снова войти в любое время.',
          style: TextStyle(color: Colors.white60, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    ref.read(authServiceProvider).logout();
    ref.read(needsTasteOnboardingProvider.notifier).state = false;
    ref.read(authUserProvider.notifier).state = null;
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider);
    final baseUrl = ref.watch(apiBaseUrlProvider);
    final chatState = ref.watch(chatProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF070811),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Настройки',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              const _SettingsGroupTitle('Музыка и плеер'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  _SettingsSwitch(
                    icon: Icons.queue_music_rounded,
                    title: 'Автовоспроизведение',
                    subtitle: 'Продолжать подборку после окончания трека',
                    value: _autoPlay,
                    onChanged: (v) {
                      setState(() => _autoPlay = v);
                      _setPref('pref_auto_play', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.high_quality_rounded,
                    title: 'Высокое качество звука',
                    subtitle: 'Выбирать максимальный битрейт потока',
                    value: _highQuality,
                    onChanged: (v) {
                      setState(() => _highQuality = v);
                      _setPref('pref_high_quality', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.bolt_rounded,
                    title: 'Предзагрузка следующего трека',
                    subtitle: 'Мгновенное переключение без пауз',
                    value: _prewarmNext,
                    onChanged: (v) {
                      setState(() => _prewarmNext = v);
                      _setPref('pref_prewarm_next', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.volume_up_rounded,
                    title: 'Запоминать громкость',
                    subtitle: 'Сохранять уровень звука между сессиями',
                    value: _rememberVolume,
                    onChanged: (v) {
                      setState(() => _rememberVolume = v);
                      _setPref('pref_remember_volume', v);
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.explore_outlined,
                      color: Color(0xFF00E5FF),
                      size: 20,
                    ),
                    title: const Text(
                      'Источник на главной',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    trailing: DropdownButton<String>(
                      value: _defaultSource,
                      dropdownColor: const Color(0xFF141726),
                      underline: const SizedBox.shrink(),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('Микс')),
                        DropdownMenuItem(
                            value: 'liked', child: Text('Любимые')),
                        DropdownMenuItem(value: 'vk', child: Text('VK Музыка')),
                        DropdownMenuItem(
                            value: 'spotify', child: Text('Spotify')),
                        DropdownMenuItem(
                            value: 'soundcloud', child: Text('SoundCloud')),
                        DropdownMenuItem(
                            value: 'youtube', child: Text('YouTube')),
                        DropdownMenuItem(value: 'anime', child: Text('Аниме')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _defaultSource = v);
                        _setPref('pref_default_source', v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const _SettingsGroupTitle('Чат и интерфейс'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  _SettingsSwitch(
                    icon: Icons.notifications_none_rounded,
                    title: 'Фоновые уведомления',
                    subtitle: 'Поддерживать соединение для новых сообщений',
                    value: _bgSync,
                    onChanged: (v) {
                      setState(() => _bgSync = v);
                      _setPref('pref_bg_sync', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.music_note_outlined,
                    title: 'Звуки интерфейса',
                    subtitle: 'Мягкий отклик при сообщениях',
                    value: _soundEnabled,
                    onChanged: (v) {
                      setState(() => _soundEnabled = v);
                      _setPref('pref_sound_enabled', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.more_horiz_rounded,
                    title: 'Статус «печатает...»',
                    subtitle: 'Показывать собеседнику набор сообщения',
                    value: _sendTyping,
                    onChanged: (v) {
                      setState(() => _sendTyping = v);
                      _setPref('pref_send_typing', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.image_outlined,
                    title: 'Автозагрузка картинок',
                    subtitle: 'Показывать обложки и фото в чате сразу',
                    value: _autoLoadImages,
                    onChanged: (v) {
                      setState(() => _autoLoadImages = v);
                      _setPref('pref_autoload_images', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.keyboard_return_rounded,
                    title: 'Отправка по Enter',
                    subtitle: 'Enter отправляет сообщение',
                    value: _sendOnEnter,
                    onChanged: (v) {
                      setState(() => _sendOnEnter = v);
                      _setPref('pref_send_on_enter', v);
                    },
                  ),
                  _SettingsSwitch(
                    icon: Icons.view_headline_rounded,
                    title: 'Компактные списки',
                    subtitle: 'Уменьшенные отступы в списках треков',
                    value: _compactLists,
                    onChanged: (v) {
                      setState(() => _compactLists = v);
                      _setPref('pref_compact_lists', v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const _SettingsGroupTitle('Данные и кэш'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.cleaning_services_outlined,
                      color: Colors.white70,
                      size: 20,
                    ),
                    title: const Text(
                      'Очистить кэш ленты',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: _clearMusicFeedCache,
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.image_not_supported_outlined,
                      color: Colors.white70,
                      size: 20,
                    ),
                    title: const Text(
                      'Очистить кэш обложек',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: _clearImageCache,
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.delete_sweep_outlined,
                      color: Colors.white70,
                      size: 20,
                    ),
                    title: const Text(
                      'Очистить локальный кэш чата',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: _clearLocalChatHistory,
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.restore_rounded,
                      color: Colors.orangeAccent,
                      size: 20,
                    ),
                    title: const Text(
                      'Сбросить настройки',
                      style: TextStyle(color: Colors.orangeAccent, fontSize: 14),
                    ),
                    onTap: _resetAllPreferences,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.info_outline_rounded,
                      color: Colors.white.withValues(alpha: 0.5),
                      size: 20,
                    ),
                    title: Text(
                      'О приложении',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 14,
                      ),
                    ),
                    subtitle: const Text(
                      'MusicMatch v1.1.0',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                    trailing: Icon(
                      _showAboutDetails
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: Colors.white38,
                    ),
                    onTap: () =>
                        setState(() => _showAboutDetails = !_showAboutDetails),
                  ),
                  if (_showAboutDetails)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(color: Colors.white10),
                          const SizedBox(height: 6),
                          Text(
                            'Сервер: $baseUrl',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11.5,
                            ),
                          ),
                          if (user != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'ID: ${user.userId}',
                              style: const TextStyle(
                                color: Colors.white38,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _pinging ? null : _testServerPing,
                                icon: const Icon(Icons.speed_rounded, size: 15),
                                label: Text(
                                  _pingResult ?? 'Проверить пинг',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    showServerSettingsDialog(context, ref),
                                icon: const Icon(Icons.dns_outlined, size: 15),
                                label: const Text(
                                  'Адрес API',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                              if (_myPublicKey.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: _myPublicKey),
                                    );
                                    AppToast.show(context, 'Ключ скопирован');
                                  },
                                  icon:
                                      const Icon(Icons.key_outlined, size: 15),
                                  label: const Text(
                                    'Ключ чата',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Статус соединения: ${chatState.isConnected ? 'подключено' : 'ожидание'}',
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _confirmLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF6B8B),
                    side: BorderSide(
                      color: const Color(0xFFFF6B8B).withValues(alpha: 0.40),
                    ),
                    backgroundColor:
                        const Color(0xFFFF4D6D).withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text(
                    'Выйти из аккаунта',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsGroupTitle extends StatelessWidget {
  final String title;

  const _SettingsGroupTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.45),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF131626), Color(0xFF0E101C)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(
                height: 1,
                indent: 52,
                color: Colors.white.withValues(alpha: 0.06),
              ),
          ],
        ],
      ),
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      secondary: Icon(icon, color: const Color(0xFF00E5FF), size: 20),
      title: Text(
        title,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.52),
          fontSize: 12,
        ),
      ),
      value: value,
      activeTrackColor: const Color(0xFF7C4DFF),
      onChanged: onChanged,
    );
  }
}
