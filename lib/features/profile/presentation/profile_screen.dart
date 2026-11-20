import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/presentation/liquid_glass.dart';
import '../../../core/presentation/server_settings_dialog.dart';
import '../../../core/presentation/user_provider.dart';
import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/discord_service.dart';
import '../../../core/services/e2e_service.dart';
import '../../../core/services/telegram_service.dart';
import '../../chat/presentation/chat_provider.dart';

/// Экран профиля и настроек пользователя (без раздела знакомств — он находится в «Знакомства»)
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  // Настройки музыки и плеера
  bool _autoPlay = true;
  bool _highQuality = true;
  bool _prewarmNext = true;
  bool _rememberVolume = true;
  String _defaultSource = 'all';

  // Настройки чата и приватности
  bool _bgSync = true;
  bool _soundEnabled = true;
  bool _sendTyping = true;
  bool _autoLoadImages = true;
  bool _sendOnEnter = true;

  // Настройки интерфейса
  bool _compactLists = false;
  bool _glassBlur = true;

  // Расширенные настройки (для опытных пользователей)
  bool _showAdvanced = false;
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
      _rememberVolume = box.get('pref_remember_volume', defaultValue: true) as bool;
      _defaultSource = box.get('pref_default_source', defaultValue: 'all') as String;

      _bgSync = box.get('pref_bg_sync', defaultValue: true) as bool;
      _soundEnabled = box.get('pref_sound_enabled', defaultValue: true) as bool;
      _sendTyping = box.get('pref_send_typing', defaultValue: true) as bool;
      _autoLoadImages = box.get('pref_autoload_images', defaultValue: true) as bool;
      _sendOnEnter = box.get('pref_send_on_enter', defaultValue: true) as bool;

      _compactLists = box.get('pref_compact_lists', defaultValue: false) as bool;
      _glassBlur = box.get('pref_glass_blur', defaultValue: true) as bool;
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
          _pingResult = 'HTTP ${resp.statusCode} • ${sw.elapsedMilliseconds} мс';
        });
      }
    } catch (e) {
      sw.stop();
      if (mounted) {
        setState(() {
          _pinging = false;
          _pingResult = 'Ошибка соединения (${sw.elapsedMilliseconds} мс)';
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
    if (keysToRemove.isNotEmpty) {
      await box.deleteAll(keysToRemove);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Кэш музыкальной ленты очищен (${keysToRemove.length} записей)'),
        ),
      );
      setState(() {});
    }
  }

  void _clearImageCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Кэш изображений очищен')),
    );
  }

  Future<void> _clearLocalChatCache() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        title: const Text('Очистить локальный кэш чатов?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Локальная история чатов на этом устройстве будет очищена и повторно синхронизирована с сервера.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent),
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
    final myId = ref.read(myUserIdProvider);
    if (myId.isNotEmpty) {
      ref.read(chatProvider.notifier).syncMessages(myId);
    }
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Локальный кэш чатов очищен')),
      );
    }
  }

  Future<void> _resetAllPreferences() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        title: const Text('Сбросить настройки?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Все пользовательские настройки плеера, чата и интерфейса вернутся к значениям по умолчанию. Выход из аккаунта не произойдёт.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сбросить'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (Hive.isBoxOpen('user_prefs')) {
      final box = Hive.box('user_prefs');
      final prefKeys = box.keys.where((k) => k.toString().startsWith('pref_')).toList();
      await box.deleteAll(prefKeys);
    }
    _loadPrefs();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Настройки сброшены по умолчанию')),
      );
    }
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        ),
        title: const Text(
          'Выход из аккаунта',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Вы действительно хотите выйти из своего профиля?',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              ref.read(authServiceProvider).logout();
              ref.read(authUserProvider.notifier).state = null;
              context.go('/login');
            },
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider);
    final baseUrl = ref.watch(apiBaseUrlProvider);
    final chatState = ref.watch(chatProvider);

    final username = user?.username.isNotEmpty == true ? user!.username : 'Музыкант';
    final email = user?.email.isNotEmpty == true ? user!.email : 'user@musicmatch.io';
    final userId = user?.userId ?? '';

    final prefsCount = Hive.isBoxOpen('user_prefs') ? Hive.box('user_prefs').length : 0;
    final chatBoxCount = Hive.isBoxOpen('chat_messages') ? Hive.box('chat_messages').length : 0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Профиль и настройки',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            children: [
              // 1. КАРТОЧКА АККАУНТА
              LiquidGlassContainer(
                borderRadius: 22,
                blur: 20,
                opacity: 0.65,
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 66,
                          height: 66,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C4DFF).withValues(alpha: 0.45),
                                blurRadius: 18,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              username.isNotEmpty ? username[0].toUpperCase() : 'M',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                username,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                email,
                                style: const TextStyle(fontSize: 13, color: Colors.white70),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: chatState.isConnected
                                          ? const Color(0xFF00E676)
                                          : Colors.orangeAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    chatState.isConnected
                                        ? 'В сети (MusicMatch)'
                                        : 'Подключение...',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: chatState.isConnected
                                          ? const Color(0xFF00E676)
                                          : Colors.orangeAccent,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (userId.isNotEmpty) ...[
                      const Divider(color: Colors.white10, height: 24),
                      Row(
                        children: [
                          const Icon(Icons.fingerprint, size: 16, color: Colors.white38),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'ID: $userId',
                              style: const TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: Colors.white38,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy, size: 16, color: Colors.white54),
                            tooltip: 'Скопировать ID',
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: userId));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('ID скопирован в буфер обмена'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 2. МУЗЫКА И ПЛЕЕР
              const _SectionHeader(title: 'Музыка и плеер'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Автовоспроизведение',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Автоматически играть следующий трек в очереди',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _autoPlay,
                      onChanged: (val) {
                        setState(() => _autoPlay = val);
                        _setPref('pref_auto_play', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Высокое качество аудио',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Максимальный битрейт при проксировании потока',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _highQuality,
                      onChanged: (val) {
                        setState(() => _highQuality = val);
                        _setPref('pref_high_quality', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Предзагрузка следующего трека',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Прогревать поток следующего трека для мгновенного старта',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _prewarmNext,
                      onChanged: (val) {
                        setState(() => _prewarmNext = val);
                        _setPref('pref_prewarm_next', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Запоминать уровень громкости',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Сохранять громкость плеера между сессиями',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _rememberVolume,
                      onChanged: (val) {
                        setState(() => _rememberVolume = val);
                        _setPref('pref_remember_volume', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    ListTile(
                      title: const Text(
                        'Источник ленты по умолчанию',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Какая вкладка открывается первой на Главной',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      trailing: DropdownButton<String>(
                        value: _defaultSource,
                        dropdownColor: const Color(0xFF1A182C),
                        underline: const SizedBox.shrink(),
                        style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 13),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('Микс')),
                          DropdownMenuItem(value: 'liked', child: Text('Любимые')),
                          DropdownMenuItem(value: 'spotify', child: Text('Spotify')),
                          DropdownMenuItem(value: 'soundcloud', child: Text('SoundCloud')),
                          DropdownMenuItem(value: 'youtube', child: Text('YouTube')),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() => _defaultSource = val);
                          _setPref('pref_default_source', val);
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 3. ЧАТ И ПРИВАТНОСТЬ
              const _SectionHeader(title: 'Чат, уведомления и приватность'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Автосинхронизация сообщений',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Подгружать новые сообщения в фоне',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _bgSync,
                      onChanged: (val) {
                        setState(() => _bgSync = val);
                        _setPref('pref_bg_sync', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Отправлять статус «печатает...»',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Собеседник видит, когда вы набираете сообщение',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _sendTyping,
                      onChanged: (val) {
                        setState(() => _sendTyping = val);
                        _setPref('pref_send_typing', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Звуки сообщений',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Звуковое уведомление при получении сообщения',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _soundEnabled,
                      onChanged: (val) {
                        setState(() => _soundEnabled = val);
                        _setPref('pref_sound_enabled', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Автозагрузка фото в чате',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Отображать превью изображений автоматически',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _autoLoadImages,
                      onChanged: (val) {
                        setState(() => _autoLoadImages = val);
                        _setPref('pref_autoload_images', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Отправка по клавише Enter',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Удобно на компьютере и в веб-версии',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _sendOnEnter,
                      onChanged: (val) {
                        setState(() => _sendOnEnter = val);
                        _setPref('pref_send_on_enter', val);
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 4. ИНТЕРФЕЙС
              const _SectionHeader(title: 'Интерфейс'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Компактные списки треков',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Умещать больше треков на одном экране',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _compactLists,
                      onChanged: (val) {
                        setState(() => _compactLists = val);
                        _setPref('pref_compact_lists', val);
                      },
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    SwitchListTile(
                      activeThumbColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Эффекты Liquid Glass',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Размытие фона и свечение карточек',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _glassBlur,
                      onChanged: (val) {
                        setState(() => _glassBlur = val);
                        _setPref('pref_glass_blur', val);
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 4.5 ИНТЕГРАЦИИ: TELEGRAM И DISCORD
              const _SectionHeader(title: 'Интеграции (Telegram и Discord)'),
              const SizedBox(height: 10),
              Consumer(
                builder: (context, tRef, _) {
                  final tgAsync = tRef.watch(telegramStatusProvider);
                  return LiquidGlassContainer(
                    borderRadius: 18,
                    blur: 16,
                    opacity: 0.65,
                    border: Border.all(
                      color: const Color(0xFF29B6F6).withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.all(14),
                    child: tgAsync.when(
                      loading: () => const Row(
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Проверка статуса Telegram-бота...',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                      error: (_, __) => const Text(
                        'Не удалось проверить статус Telegram-бота',
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                      data: (tg) {
                        if (!tg.enabled) {
                          return const Text(
                            'Telegram-бот временно недоступен на сервере',
                            style: TextStyle(color: Colors.white54, fontSize: 13),
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF29B6F6).withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.telegram,
                                    color: Color(0xFF29B6F6),
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tg.linked
                                            ? 'Telegram привязан'
                                            : 'Telegram-бот (@${tg.botUsername})',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          if (tg.linked) ...[
                                            Container(
                                              width: 7,
                                              height: 7,
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: const BoxDecoration(
                                                color: Color(0xFF10B981),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ],
                                          Expanded(
                                            child: Text(
                                              tg.linked
                                                  ? (tg.tgUsername.isNotEmpty
                                                      ? '@${tg.tgUsername} • Треки прилетают в личку'
                                                      : 'Подключён • Треки прилетают в личку')
                                                  : 'Привяжите бота, чтобы скачивать треки прямо в Telegram',
                                              style: TextStyle(
                                                color: tg.linked
                                                    ? const Color(0xFF10B981)
                                                    : Colors.white54,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.refresh, color: Colors.white54, size: 19),
                                  tooltip: 'Обновить статус',
                                  onPressed: () => tRef.invalidate(telegramStatusProvider),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (!tg.linked)
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () => tRef
                                      .read(telegramServiceProvider)
                                      .showTelegramLinkDialog(context, tRef),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF29B6F6),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: const Icon(Icons.link, size: 17),
                                  label: const Text(
                                    'Привязать Telegram',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              )
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () => tRef
                                        .read(telegramServiceProvider)
                                        .openBotChat(tRef, botUsernameOverride: tg.botUsername),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF29B6F6),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                    label: const Text('Открыть бота', style: TextStyle(fontSize: 12)),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => tRef
                                        .read(telegramServiceProvider)
                                        .sendTestMessage(context, tRef),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF00E5FF),
                                      side: BorderSide(
                                        color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                                      ),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.notifications_active_outlined, size: 15),
                                    label: const Text('Тест', style: TextStyle(fontSize: 12)),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => tRef
                                        .read(telegramServiceProvider)
                                        .unlinkAccount(context, tRef),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.redAccent,
                                      side: BorderSide(
                                        color: Colors.redAccent.withValues(alpha: 0.45),
                                      ),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text('Отвязать', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // 4.6 DISCORD-БОТ (ГОЛОСОВОЙ КАНАЛ)
              Consumer(
                builder: (context, dRef, _) {
                  final dcAsync = dRef.watch(discordStatusProvider);
                  return LiquidGlassContainer(
                    borderRadius: 18,
                    blur: 16,
                    opacity: 0.65,
                    border: Border.all(
                      color: kDiscordBlurple.withValues(alpha: 0.44),
                    ),
                    shadows: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                      BoxShadow(
                        color: kDiscordBlurple.withValues(alpha: 0.2),
                        blurRadius: 22,
                      ),
                    ],
                    padding: const EdgeInsets.all(14),
                    child: dcAsync.when(
                      loading: () => const Row(
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kDiscordBlurple,
                            ),
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Проверка статуса Discord-бота...',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                      error: (_, __) => Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Не удалось проверить статус Discord-бота',
                              style: TextStyle(color: Colors.white54, fontSize: 13),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.refresh, color: Colors.white54, size: 19),
                            tooltip: 'Обновить статус',
                            onPressed: () => dRef.invalidate(discordStatusProvider),
                          ),
                        ],
                      ),
                      data: (dc) {
                        if (!dc.configured && !dc.botOnline) {
                          return Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: kDiscordBlurple.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.headset_mic_rounded,
                                  color: kDiscordBlurpleLight,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Discord-бот (Голосовой канал)',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'Discord-бот временно недоступен на сервере',
                                      style: TextStyle(color: Colors.white54, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.refresh, color: Colors.white54, size: 19),
                                tooltip: 'Обновить статус',
                                onPressed: () => dRef.invalidate(discordStatusProvider),
                              ),
                            ],
                          );
                        }

                        final statusColor = dc.botOnline
                            ? const Color(0xFF10B981)
                            : Colors.orangeAccent;
                        final statusLabel =
                            dc.botOnline ? 'Бот в сети' : 'Бот подключается...';

                        final linkedLabel = dc.discordUsername.isNotEmpty
                            ? (dc.guildName.isNotEmpty
                                ? '@${dc.discordUsername} • ${dc.guildName}'
                                : '@${dc.discordUsername}')
                            : (dc.guildName.isNotEmpty
                                ? 'Discord привязан • ${dc.guildName}'
                                : 'Аккаунт Discord привязан');

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: kDiscordBlurple.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.headset_mic_rounded,
                                    color: kDiscordBlurpleLight,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        dc.botUsername.isNotEmpty
                                            ? 'Discord-бот (${dc.botUsername})'
                                            : 'Discord-бот (Голосовой канал)',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            margin: const EdgeInsets.only(right: 6),
                                            decoration: BoxDecoration(
                                              color: statusColor,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          Text(
                                            statusLabel,
                                            style: TextStyle(
                                              color: statusColor,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        dc.linked
                                            ? linkedLabel
                                            : 'Привяжите Discord, чтобы включать треки в голосовом канале',
                                        style: TextStyle(
                                          color: dc.linked
                                              ? const Color(0xFF00E5FF)
                                              : Colors.white54,
                                          fontSize: 11.5,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.refresh, color: Colors.white54, size: 19),
                                  tooltip: 'Обновить статус',
                                  onPressed: () => dRef.invalidate(discordStatusProvider),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (!dc.linked)
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () => dRef
                                        .read(discordServiceProvider)
                                        .showDiscordLinkDialog(context, dRef),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kDiscordBlurple,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.link, size: 17),
                                    label: const Text(
                                      'Привязать Discord',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (dc.inviteUrl.isNotEmpty)
                                    OutlinedButton.icon(
                                      onPressed: () => dRef
                                          .read(discordServiceProvider)
                                          .openInviteUrl(dc.inviteUrl),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: kDiscordBlurpleLight,
                                        side: BorderSide(
                                          color: kDiscordBlurple.withValues(alpha: 0.55),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                      ),
                                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                                      label: const Text(
                                        'Пригласить бота',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                ],
                              )
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (dc.inviteUrl.isNotEmpty)
                                    ElevatedButton.icon(
                                      onPressed: () => dRef
                                          .read(discordServiceProvider)
                                          .openInviteUrl(dc.inviteUrl),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: kDiscordBlurple,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                      ),
                                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                                      label: const Text(
                                        'Пригласить на сервер',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed: () => dRef.invalidate(discordStatusProvider),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF00E5FF),
                                      side: BorderSide(
                                        color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.refresh, size: 15),
                                    label: const Text('Обновить', style: TextStyle(fontSize: 12)),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => dRef
                                        .read(discordServiceProvider)
                                        .unlinkAccount(context, dRef),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.redAccent,
                                      side: BorderSide(
                                        color: Colors.redAccent.withValues(alpha: 0.45),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text('Отвязать', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            if (dc.voice.inVoice) ...[
                              const SizedBox(height: 14),
                              _DiscordVoiceMiniController(voice: dc.voice),
                            ],
                          ],
                        );
                      },
                    ),
                  );
                },
              ),

              const SizedBox(height: 22),

              // 5. РАСШИРЕННЫЕ НАСТРОЙКИ (ДЛЯ ОПЫТНЫХ ПОЛЬЗОВАТЕЛЕЙ)
              const _SectionHeader(title: 'Расширенные настройки (Для опытных)'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.65,
                border: Border.all(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                ),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.terminal, color: Color(0xFF00E5FF)),
                      title: const Text(
                        'Расширенные настройки',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Сервер API, WebSocket, E2E-ключи, кэш и диагностика',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                      trailing: Icon(
                        _showAdvanced ? Icons.expand_less : Icons.expand_more,
                        color: const Color(0xFF00E5FF),
                      ),
                      onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                    ),
                    if (_showAdvanced) ...[
                      const Divider(color: Colors.white12, height: 1),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Сервер API и пинг
                            const Text(
                              'Сервер API и сеть',
                              style: TextStyle(
                                color: Color(0xFF00E5FF),
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                baseUrl,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => showServerSettingsDialog(context, ref),
                                  icon: const Icon(Icons.dns_outlined, size: 16),
                                  label: const Text('Сменить сервер API'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _pinging ? null : _testServerPing,
                                  icon: _pinging
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.speed, size: 16),
                                  label: const Text('Тест /health'),
                                ),
                              ],
                            ),
                            if (_pingResult != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Ответ сервера: $_pingResult',
                                style: const TextStyle(
                                  color: Color(0xFF00E676),
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],

                            const Divider(color: Colors.white10, height: 22),

                            // WebSocket и синхронизация
                            const Text(
                              'WebSocket и синхронизация',
                              style: TextStyle(
                                color: Color(0xFF00E5FF),
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Статус WS: ${chatState.isConnected ? "Подключен" : "Отключен"} • Контактов: ${chatState.availableUsers.length}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    final uid = ref.read(myUserIdProvider);
                                    if (uid.isNotEmpty) {
                                      ref.read(chatProvider.notifier).connect(uid);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Переподключение WebSocket...')),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.sync_alt, size: 16),
                                  label: const Text('Переподключить WS'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    final uid = ref.read(myUserIdProvider);
                                    if (uid.isNotEmpty) {
                                      ref.read(chatProvider.notifier).syncMessages(uid);
                                      ref.read(chatProvider.notifier).fetchUsers(uid);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Синхронизация чатов запущена')),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.cloud_sync_outlined, size: 16),
                                  label: const Text('Синхронизировать чаты'),
                                ),
                              ],
                            ),

                            const Divider(color: Colors.white10, height: 22),

                            // Криптография E2E
                            const Text(
                              'E2E Криптография (X25519)',
                              style: TextStyle(
                                color: Color(0xFF00E5FF),
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _myPublicKey.isNotEmpty
                                        ? 'PubKey: $_myPublicKey'
                                        : 'Загрузка ключа...',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.copy, size: 16, color: Colors.white70),
                                  tooltip: 'Скопировать публичный ключ',
                                  onPressed: _myPublicKey.isEmpty
                                      ? null
                                      : () {
                                          Clipboard.setData(ClipboardData(text: _myPublicKey));
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Публичный ключ E2E скопирован')),
                                          );
                                        },
                                ),
                              ],
                            ),

                            const Divider(color: Colors.white10, height: 22),

                            // Хранилище и кэш
                            const Text(
                              'Кэш и локальное хранилище (Hive)',
                              style: TextStyle(
                                color: Color(0xFF00E5FF),
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Записей настроек/кэша: $prefsCount • Диалогов в кэше: $chatBoxCount',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _clearMusicFeedCache,
                                  icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                                  label: const Text('Очистить кэш ленты'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _clearImageCache,
                                  icon: const Icon(Icons.image_not_supported_outlined, size: 16),
                                  label: const Text('Очистить кэш фото'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _clearLocalChatCache,
                                  icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                                  label: const Text('Очистить кэш чатов'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.orangeAccent,
                                    side: const BorderSide(color: Colors.orangeAccent),
                                  ),
                                  onPressed: _resetAllPreferences,
                                  icon: const Icon(Icons.restore, size: 16),
                                  label: const Text('Сбросить настройки'),
                                ),
                              ],
                            ),

                            const Divider(color: Colors.white10, height: 22),

                            // Копировать отчёт диагностики
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  final diag = [
                                    'MusicMatch Diagnostics',
                                    'API Base URL: $baseUrl',
                                    'User ID: $userId',
                                    'WS Connected: ${chatState.isConnected}',
                                    'Hive user_prefs keys: $prefsCount',
                                    'Hive chat_messages keys: $chatBoxCount',
                                    'Public Key: $_myPublicKey',
                                  ].join('\n');
                                  Clipboard.setData(ClipboardData(text: diag));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Диагностика скопирована в буфер')),
                                  );
                                },
                                icon: const Icon(Icons.bug_report_outlined, size: 16),
                                label: const Text('Скопировать диагностический отчёт'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 26),

              // 7. КНОПКА ВЫХОДА
              LiquidGlassContainer(
                borderRadius: 16,
                blur: 14,
                opacity: 0.45,
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4), width: 1.2),
                shadows: [
                  BoxShadow(
                    color: Colors.redAccent.withValues(alpha: 0.15),
                    blurRadius: 18,
                    offset: const Offset(0, 4),
                  ),
                ],
                onTap: () => _showLogoutDialog(context),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.logout, size: 18, color: Colors.redAccent),
                    SizedBox(width: 8),
                    Text(
                      'Выйти из аккаунта',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              const Center(
                child: Text(
                  'MusicMatch v1.1.0 • Музыкальный мессенджер',
                  style: TextStyle(fontSize: 12, color: Colors.white24),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        letterSpacing: 1.2,
        fontWeight: FontWeight.bold,
        color: Colors.white38,
      ),
    );
  }
}

class _DiscordVoiceMiniController extends ConsumerWidget {
  final DiscordVoiceState voice;

  const _DiscordVoiceMiniController({required this.voice});

  String _loopLabel(String mode) {
    switch (mode) {
      case 'track':
        return 'Повтор: трек';
      case 'queue':
        return 'Повтор: очередь';
      default:
        return 'Без повтора';
    }
  }

  String _nextLoopMode(String mode) {
    switch (mode) {
      case 'off':
        return 'track';
      case 'track':
        return 'queue';
      default:
        return 'off';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(discordControlBusyProvider);
    final svc = ref.read(discordServiceProvider);
    final np = voice.nowPlaying;
    final channelLabel = voice.channelName.isNotEmpty
        ? '🔊 ${voice.channelName}'
        : '🔊 Голосовой канал';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            kDiscordBlurple.withValues(alpha: 0.18),
            const Color(0xFF100E22).withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: kDiscordBlurple.withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  voice.guildName.isNotEmpty
                      ? '$channelLabel • ${voice.guildName}'
                      : channelLabel,
                  style: const TextStyle(
                    color: kDiscordBlurpleLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kDiscordBlurpleLight,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: np != null && np.thumbnailUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: np.thumbnailUrl,
                        width: 38,
                        height: 38,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _miniPlaceholder(),
                      )
                    : _miniPlaceholder(),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: np != null && np.title.isNotEmpty
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            np.artist.isNotEmpty
                                ? '${np.title} — ${np.artist}'
                                : np.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            voice.paused ? 'На паузе' : 'Сейчас играет',
                            style: TextStyle(
                              color: voice.paused
                                  ? Colors.orangeAccent
                                  : const Color(0xFF10B981),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      )
                    : const Text(
                        'Очередь пуста',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12.5,
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _DiscordMiniPill(
                icon: Icons.queue_music_rounded,
                label: 'Очередь: ${voice.queueLength}',
              ),
              _DiscordMiniPill(
                icon: Icons.volume_up_rounded,
                label: '${voice.volume}%',
              ),
              _DiscordMiniPill(
                icon: voice.loopMode == 'track'
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                label: _loopLabel(voice.loopMode),
                highlighted: voice.loopMode != 'off',
                onTap: busy
                    ? null
                    : () => svc.sendControlWithUi(
                          context,
                          ref,
                          'loop',
                          value: _nextLoopMode(voice.loopMode),
                        ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.skip_previous_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: 'Предыдущий трек',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'previous'),
                ),
                InkWell(
                  onTap: busy
                      ? null
                      : () => svc.sendControlWithUi(
                            context,
                            ref,
                            voice.paused ? 'resume' : 'pause',
                          ),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: kDiscordBlurple.withValues(alpha: busy ? 0.45 : 0.9),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      voice.paused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.skip_next_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: 'Следующий трек',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'skip'),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.stop_rounded,
                    color: Colors.white70,
                    size: 21,
                  ),
                  tooltip: 'Остановить',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'stop'),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.call_end_rounded,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                  tooltip: 'Выйти из голосового канала',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'leave'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPlaceholder() => Container(
        width: 38,
        height: 38,
        color: kDiscordBlurple.withValues(alpha: 0.22),
        child: const Icon(
          Icons.music_note_rounded,
          color: kDiscordBlurpleLight,
          size: 20,
        ),
      );
}

class _DiscordMiniPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback? onTap;

  const _DiscordMiniPill({
    required this.icon,
    required this.label,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pillColor = highlighted
        ? const Color(0xFF00E5FF)
        : Colors.white70;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (highlighted ? const Color(0xFF00E5FF) : Colors.white)
            .withValues(alpha: highlighted ? 0.14 : 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (highlighted ? const Color(0xFF00E5FF) : Colors.white)
              .withValues(alpha: highlighted ? 0.35 : 0.1),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: pillColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: pillColor,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: content,
    );
  }
}
