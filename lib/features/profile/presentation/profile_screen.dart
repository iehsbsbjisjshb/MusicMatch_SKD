import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
                      onChanged: (val) => setState(() => _autoPlay = val),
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
                      onChanged: (val) => setState(() => _highQuality = val),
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
                      onChanged: (val) => setState(() => _bgSync = val),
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
                      onChanged: (val) => setState(() => _soundEnabled = val),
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
