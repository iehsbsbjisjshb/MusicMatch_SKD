import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/presentation/liquid_glass.dart';

/// Экран профиля и настроек пользователя
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _autoPlay = true;
  bool _highQuality = true;
  bool _bgSync = true;
  bool _soundEnabled = true;

  int _age = 22;
  String _city = '';
  String _bio = '';
  List<String> _genres = ['Инди-рок', 'Электроника'];
  List<String> _artists = [];
  bool _savingProfile = false;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    Future.microtask(_loadMatchingProfile);
  }

  void _loadPrefs() {
    if (!Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    setState(() {
      _autoPlay = box.get('pref_auto_play', defaultValue: true) as bool;
      _highQuality = box.get('pref_high_quality', defaultValue: true) as bool;
      _bgSync = box.get('pref_bg_sync', defaultValue: true) as bool;
      _soundEnabled = box.get('pref_sound_enabled', defaultValue: true) as bool;
    });
  }

  void _setPref(String key, bool val) {
    if (Hive.isBoxOpen('user_prefs')) {
      Hive.box('user_prefs').put(key, val);
    }
  }

  String _formatAge(int age) {
    final mod100 = age % 100;
    if (mod100 >= 11 && mod100 <= 14) return '$age лет';
    return switch (age % 10) {
      1 => '$age год',
      2 || 3 || 4 => '$age года',
      _ => '$age лет',
    };
  }

  Future<void> _loadMatchingProfile() async {
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      if (token == null || token.isEmpty) return;

      final resp = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 5))).get(
        '$baseUrl/matching/profile',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      if (resp.statusCode == 200 && resp.data is Map && mounted) {
        final data = Map<String, dynamic>.from(resp.data as Map);
        setState(() {
          _age = (data['age'] as num?)?.toInt() ?? 22;
          _city = data['city']?.toString() ?? '';
          _bio = data['bio']?.toString() ?? '';
          _genres = (data['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
          _artists = (data['artists'] as List?)?.map((e) => e.toString()).toList() ?? [];
        });
      }
    } catch (_) {}
  }

  Future<void> _showEditProfileDialog() async {
    final ageCtrl = TextEditingController(text: _age.toString());
    final cityCtrl = TextEditingController(text: _city);
    final bioCtrl = TextEditingController(text: _bio);
    final genresCtrl = TextEditingController(text: _genres.join(', '));
    final artistsCtrl = TextEditingController(text: _artists.join(', '));

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        ),
        title: const Text('Анкета для знакомств', style: TextStyle(color: Colors.white, fontSize: 17)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 320, maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ageCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Возраст',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: cityCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Город',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: bioCtrl,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'О себе',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: genresCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Любимые жанры (через запятую)',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: artistsCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Исполнители (через запятую)',
                    labelStyle: TextStyle(color: Colors.white60, fontSize: 13),
                    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: _savingProfile
                ? null
                : () async {
                    final parsedAge = int.tryParse(ageCtrl.text.trim()) ?? 22;
                    final parsedGenres = genresCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();
                    final parsedArtists = artistsCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();

                    setState(() => _savingProfile = true);
                    try {
                      final baseUrl = ref.read(apiBaseUrlProvider);
                      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
                      final token = user?.token ?? '';
                      await Dio().post(
                        '$baseUrl/matching/profile',
                        data: {
                          'age': parsedAge,
                          'city': cityCtrl.text.trim(),
                          'bio': bioCtrl.text.trim(),
                          'genres': parsedGenres,
                          'artists': parsedArtists,
                        },
                        options: Options(headers: {'Authorization': 'Bearer $token'}),
                      );
                      if (mounted) {
                        setState(() {
                          _age = parsedAge;
                          _city = cityCtrl.text.trim();
                          _bio = bioCtrl.text.trim();
                          _genres = parsedGenres;
                          _artists = parsedArtists;
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Анкета сохранена на сервере')),
                        );
                      }
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Не удалось сохранить анкету')),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _savingProfile = false);
                    }
                  },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withOpacity(0.15)),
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

    final username = user?.username.isNotEmpty == true ? user!.username : 'Музыкант';
    final email = user?.email.isNotEmpty == true ? user!.email : 'user@musicmatch.io';
    final userId = user?.userId ?? '';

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
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            children: [
              // 1. КАРТОЧКА ПРОФИЛЯ (LIQUID GLASS)
              LiquidGlassContainer(
                borderRadius: 22,
                blur: 20,
                opacity: 0.65,
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        // Аватар со светящимся градиентом
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C4DFF).withOpacity(0.45),
                                blurRadius: 18,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              username.isNotEmpty ? username[0].toUpperCase() : 'M',
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 18),

                        // Имя и email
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
                              const SizedBox(height: 4),
                              Text(
                                email,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.white70,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              // Бейдж онлайн-статуса
                              Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF00E676),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'В сети (MusicMatch)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF00E676),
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
                      const Divider(color: Colors.white10, height: 28),
                      // UUID блок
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

              // 1.5 РАЗДЕЛ: АНКЕТА ДЛЯ ЗНАКОМСТВ
              _SectionHeader(title: 'Музыкальный профиль (Знакомства)'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${_formatAge(_age)}${_city.isNotEmpty ? ' • $_city' : ''}',
                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        TextButton.icon(
                          onPressed: _showEditProfileDialog,
                          icon: const Icon(Icons.edit, size: 16, color: Color(0xFF00E5FF)),
                          label: const Text('Изменить', style: TextStyle(color: Color(0xFF00E5FF), fontSize: 12)),
                        ),
                      ],
                    ),
                    if (_bio.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(_bio, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Жанры: ${_genres.isNotEmpty ? _genres.join(', ') : 'не указаны'}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Исполнители: ${_artists.isNotEmpty ? _artists.take(5).join(', ') : 'пополняются из плеера'}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 2. РАЗДЕЛ: НАСТРОЙКИ МУЗЫКИ И ВОСПРОИЗВЕДЕНИЯ (LIQUID GLASS)
              _SectionHeader(title: 'Музыка и плеер'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeColor: const Color(0xFF00E5FF),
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
                      activeColor: const Color(0xFF00E5FF),
                      title: const Text(
                        'Высокое качество аудио',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Прямой аудиопоток с максимальным битрейтом',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _highQuality,
                      onChanged: (val) {
                        setState(() => _highQuality = val);
                        _setPref('pref_high_quality', val);
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 3. РАЗДЕЛ: ЧАТ И УВЕДОМЛЕНИЯ (LIQUID GLASS)
              _SectionHeader(title: 'Чат и синхронизация'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Автосинхронизация сообщений',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Обновлять входящие сообщения без нажатия кнопки',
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
                      activeColor: const Color(0xFF7C4DFF),
                      title: const Text(
                        'Звуки сообщений',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                      subtitle: const Text(
                        'Проигрывать звук при получении нового сообщения',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      value: _soundEnabled,
                      onChanged: (val) {
                        setState(() => _soundEnabled = val);
                        _setPref('pref_sound_enabled', val);
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              // 4. РАЗДЕЛ: БЕЗОПАСНОСТЬ (LIQUID GLASS)
              _SectionHeader(title: 'Безопасность и защита данных'),
              const SizedBox(height: 10),
              LiquidGlassContainer(
                borderRadius: 18,
                blur: 16,
                opacity: 0.6,
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _SecurityRow(
                      icon: Icons.shield_outlined,
                      title: 'Аутентификация',
                      status: 'JWT Bearer (24 ч)',
                      color: const Color(0xFF00E676),
                    ),
                    const SizedBox(height: 12),
                    _SecurityRow(
                      icon: Icons.lock_outline,
                      title: 'Шифрование туннеля',
                      status: 'Cloudflare TLS 1.3',
                      color: const Color(0xFF00E676),
                    ),
                    const SizedBox(height: 12),
                    _SecurityRow(
                      icon: Icons.vpn_key_outlined,
                      title: 'WebSocket Handshake',
                      status: 'Защищённый in-band',
                      color: const Color(0xFF00E676),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // 5. КНОПКА ВЫХОДА (LIQUID GLASS)
              LiquidGlassContainer(
                borderRadius: 16,
                blur: 14,
                opacity: 0.45,
                border: Border.all(color: Colors.redAccent.withOpacity(0.4), width: 1.2),
                shadows: [
                  BoxShadow(
                    color: Colors.redAccent.withOpacity(0.15),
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

              const SizedBox(height: 24),

              // 6. ФУТЕР
              const Center(
                child: Text(
                  'MusicMatch v1.0.0 • Музыкальный мессенджер',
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

class _SecurityRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String status;
  final Color color;

  const _SecurityRow({
    required this.icon,
    required this.title,
    required this.status,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            status,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
