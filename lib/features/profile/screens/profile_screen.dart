import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/services/api_config.dart';
import '../../../core/widgets/server_settings_dialog.dart';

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
        backgroundColor: const Color(0xFF1E1E2E),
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
    final serverUrl = ref.watch(apiBaseUrlProvider);

    final username = user?.username.isNotEmpty == true ? user!.username : 'Музыкант';
    final email = user?.email.isNotEmpty == true ? user!.email : 'user@musicmatch.io';
    final userId = user?.userId ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161622),
        elevation: 0,
        title: const Text(
          'Профиль и настройки',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        actions: [
          IconButton(
            tooltip: 'Настройки сервера',
            icon: const Icon(Icons.dns_outlined, color: Color(0xFF7C4DFF)),
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => const ServerSettingsDialog(),
              );
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            children: [
              // 1. КАРТОЧКА ПРОФИЛЯ
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF221E36), Color(0xFF171724)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF7C4DFF).withOpacity(0.25)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF7C4DFF).withOpacity(0.12),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        // Аватар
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
                                color: const Color(0xFF7C4DFF).withOpacity(0.4),
                                blurRadius: 16,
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

              const SizedBox(height: 24),

              // 2. РАЗДЕЛ: СЕРВЕР И ПОДКЛЮЧЕНИЕ
              _SectionHeader(title: 'Подключение к бэкенду'),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF161622),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.06)),
                ),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF261D42),
                    child: Icon(Icons.cloud_done, color: Color(0xFF7C4DFF)),
                  ),
                  title: const Text(
                    'Активный сервер',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: Text(
                    serverUrl,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.white38),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (_) => const ServerSettingsDialog(),
                    );
                  },
                ),
              ),

              const SizedBox(height: 24),

              // 3. РАЗДЕЛ: НАСТРОЙКИ МУЗЫКИ И ВОСПРОИЗВЕДЕНИЯ
              _SectionHeader(title: 'Музыка и плеер'),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF161622),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.06)),
                ),
                child: Column(
                  children: [
                    SwitchListTile(
                      activeColor: const Color(0xFF7C4DFF),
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
                      activeColor: const Color(0xFF7C4DFF),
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

              const SizedBox(height: 24),

              // 4. РАЗДЕЛ: ЧАТ И УВЕДОМЛЕНИЯ
              _SectionHeader(title: 'Чат и синхронизация'),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF161622),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.06)),
                ),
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

              const SizedBox(height: 24),

              // 5. РАЗДЕЛ: БЕЗОПАСНОСТЬ
              _SectionHeader(title: 'Безопасность и защита данных'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF161622),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.06)),
                ),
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

              const SizedBox(height: 32),

              // 6. КНОПКА ВЫХОДА
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent, width: 1.2),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.logout, size: 20),
                label: const Text(
                  'Выйти из аккаунта',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                onPressed: () => _showLogoutDialog(context),
              ),

              const SizedBox(height: 24),

              // 7. ФУТЕР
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
