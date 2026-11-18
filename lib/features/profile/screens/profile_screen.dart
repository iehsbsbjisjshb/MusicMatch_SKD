import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/widgets/liquid_glass.dart';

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

  Widget _avatarFallback(String name) {
    return Container(
      width: 72,
      height: 72,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'M',
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  void _openEditProfileSheet(BuildContext context, AuthUser user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditProfileSheet(
        initialUser: user,
        onSaved: (updatedUser) {
          ref.read(authUserProvider.notifier).state = updatedUser;
        },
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

    final displayName = user?.effectiveName ?? 'Музыкант';
    final username = user?.username.isNotEmpty == true ? user!.username : 'user';
    final email = user?.email.isNotEmpty == true ? user!.email : 'user@musicmatch.io';
    final userId = user?.userId ?? '';
    final avatarUrl = user?.avatarUrl ?? '';
    final bio = user?.bio ?? '';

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
                        // Аватарка с кнопкой быстрой смены
                        GestureDetector(
                          onTap: () {
                            if (user != null) _openEditProfileSheet(context, user);
                          },
                          child: Stack(
                            children: [
                              Container(
                                width: 72,
                                height: 72,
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
                                      blurRadius: 16,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: avatarUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: avatarUrl,
                                          fit: BoxFit.cover,
                                          width: 72,
                                          height: 72,
                                          errorWidget: (_, __, ___) => _avatarFallback(displayName),
                                        )
                                      : _avatarFallback(displayName),
                                ),
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: const Color(0xFF141226), width: 2),
                                  ),
                                  child: const Icon(
                                    Icons.photo_camera,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 18),

                        // Имя, никнейм и статус
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Отображаемое имя
                              Text(
                                displayName,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              // Уникальный никнейм (отдельно от отображаемого имени)
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF7C4DFF).withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFF7C4DFF).withOpacity(0.4),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      '@$username',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFBB86FC),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    '• Никнейм',
                                    style: TextStyle(fontSize: 11, color: Colors.white38),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                email,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white54,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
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
                                      fontSize: 11,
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

                    // Описание профиля (Bio)
                    if (bio.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withOpacity(0.08)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.format_quote_rounded,
                              size: 16,
                              color: Color(0xFF00E5FF),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                bio,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () {
                          if (user != null) _openEditProfileSheet(context, user);
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.03),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF00E5FF).withOpacity(0.2),
                              style: BorderStyle.solid,
                              width: 0.8,
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add, size: 14, color: Color(0xFF00E5FF)),
                              SizedBox(width: 6),
                              Text(
                                'Добавить описание профиля (о себе, вкусах...)',
                                style: TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    // Кнопка редактирования профиля
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: const Color(0xFF7C4DFF).withOpacity(0.5),
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          backgroundColor: const Color(0xFF7C4DFF).withOpacity(0.12),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 16, color: Color(0xFF00E5FF)),
                        label: const Text(
                          'Редактировать профиль',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () {
                          if (user != null) _openEditProfileSheet(context, user);
                        },
                      ),
                    ),

                    if (userId.isNotEmpty) ...[
                      const Divider(color: Colors.white10, height: 26),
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

// ============================================================
// МОДАЛЬНОЕ ОКНО РЕДАКТИРОВАНИЯ ПРОФИЛЯ
// ============================================================
class _EditProfileSheet extends ConsumerStatefulWidget {
  final AuthUser initialUser;
  final ValueChanged<AuthUser> onSaved;

  const _EditProfileSheet({
    required this.initialUser,
    required this.onSaved,
  });

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  late final TextEditingController _displayNameController;
  late final TextEditingController _avatarUrlController;
  late final TextEditingController _bioController;
  bool _isLoading = false;
  String? _error;

  static const _presetAvatars = [
    (
      'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=240&h=240&fit=crop',
      'Гитара',
    ),
    (
      'https://images.unsplash.com/photo-1511379938547-c1f69419868d?w=240&h=240&fit=crop',
      'Наушники',
    ),
    (
      'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=240&h=240&fit=crop',
      'DJ Винил',
    ),
    (
      'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=240&h=240&fit=crop',
      'Концерт',
    ),
    (
      'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=240&h=240&fit=crop',
      'Неон',
    ),
    (
      'https://images.unsplash.com/photo-1534447677768-be436bb09401?w=240&h=240&fit=crop',
      'Космос',
    ),
    (
      'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=240&h=240&fit=crop',
      'Вокал',
    ),
    (
      'https://images.unsplash.com/photo-1465847899084-d164df4dedc6?w=240&h=240&fit=crop',
      'Синтез',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _displayNameController = TextEditingController(text: widget.initialUser.displayName);
    _avatarUrlController = TextEditingController(text: widget.initialUser.avatarUrl);
    _bioController = TextEditingController(text: widget.initialUser.bio);

    _avatarUrlController.addListener(() {
      setState(() {});
    });
    _displayNameController.addListener(() {
      setState(() {});
    });
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    _avatarUrlController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final displayName = _displayNameController.text.trim();
    final avatarUrl = _avatarUrlController.text.trim();
    final bio = _bioController.text.trim();

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final updated = await ref.read(authServiceProvider).updateProfile(
            displayName: displayName.isNotEmpty ? displayName : widget.initialUser.username,
            avatarUrl: avatarUrl,
            bio: bio,
          );

      widget.onSaved(updated);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Профиль успешно обновлен!'),
            backgroundColor: Color(0xFF1E1A34),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Ошибка сохранения: $e';
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentAvatar = _avatarUrlController.text.trim();
    final currentDisplayName = _displayNameController.text.trim().isNotEmpty
        ? _displayNameController.text.trim()
        : widget.initialUser.username;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF141226),
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white12, width: 1.2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Полоса перетаскивания (handle)
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Заголовок
              const Row(
                children: [
                  Icon(Icons.tune, color: Color(0xFF00E5FF), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Настройки профиля',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Измените отображаемое имя, выберите аватарку и расскажите о себе',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 18),

              // Живое превью аватара и имени
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7C4DFF).withOpacity(0.4),
                            blurRadius: 16,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: currentAvatar.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: currentAvatar,
                                fit: BoxFit.cover,
                                width: 80,
                                height: 80,
                                errorWidget: (_, __, ___) => _previewFallback(currentDisplayName),
                              )
                            : _previewFallback(currentDisplayName),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      currentDisplayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '@${widget.initialUser.username}',
                      style: const TextStyle(color: Color(0xFFBB86FC), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 1. АВАТАРКА: ПРЕСЕТЫ
              const Text(
                'ВЫБЕРИТЕ МУЗЫКАЛЬНУЮ АВАТАРКУ',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.bold,
                  color: Colors.white38,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 76,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _presetAvatars.length + 1,
                  itemBuilder: (context, idx) {
                    if (idx == 0) {
                      // Кнопка "Сбросить на градиент"
                      final isSelected = currentAvatar.isEmpty;
                      return GestureDetector(
                        onTap: () {
                          _avatarUrlController.clear();
                        },
                        child: Container(
                          width: 60,
                          margin: const EdgeInsets.only(right: 10),
                          child: Column(
                            children: [
                              Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                                  ),
                                  border: Border.all(
                                    color: isSelected ? Colors.white : Colors.transparent,
                                    width: 2.2,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    currentDisplayName.isNotEmpty ? currentDisplayName[0].toUpperCase() : 'M',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Буква',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: isSelected ? const Color(0xFF00E5FF) : Colors.white54,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final preset = _presetAvatars[idx - 1];
                    final isSelected = currentAvatar == preset.$1;

                    return GestureDetector(
                      onTap: () {
                        _avatarUrlController.text = preset.$1;
                      },
                      child: Container(
                        width: 60,
                        margin: const EdgeInsets.only(right: 10),
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(25),
                                  child: CachedNetworkImage(
                                    imageUrl: preset.$1,
                                    width: 50,
                                    height: 50,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                if (isSelected)
                                  Container(
                                    width: 50,
                                    height: 50,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(color: const Color(0xFF00E5FF), width: 2.5),
                                      color: Colors.black.withOpacity(0.35),
                                    ),
                                    child: const Center(
                                      child: Icon(Icons.check, color: Color(0xFF00E5FF), size: 20),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              preset.$2,
                              style: TextStyle(
                                fontSize: 10,
                                color: isSelected ? const Color(0xFF00E5FF) : Colors.white54,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),

              // Поле для произвольного URL аватарки
              TextField(
                controller: _avatarUrlController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Или ссылка на аватарку (URL)',
                  labelStyle: const TextStyle(color: Colors.white60, fontSize: 12),
                  hintText: 'https://example.com/avatar.jpg',
                  hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.05),
                  prefixIcon: const Icon(Icons.link, size: 18, color: Colors.white38),
                  suffixIcon: currentAvatar.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16, color: Colors.white38),
                          onPressed: () => _avatarUrlController.clear(),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),

              const SizedBox(height: 18),

              // 2. ОТОБРАЖАЕМОЕ ИМЯ (НЕ НИКНЕЙМ)
              TextField(
                controller: _displayNameController,
                maxLength: 50,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Отображаемое имя',
                  labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
                  hintText: 'Например: Глеб или Alex Melody',
                  hintStyle: const TextStyle(color: Colors.white24, fontSize: 13),
                  helperText: 'Уникальный никнейм @${widget.initialUser.username} меняется отдельно',
                  helperStyle: const TextStyle(color: Color(0xFFBB86FC), fontSize: 11),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.05),
                  prefixIcon: const Icon(Icons.badge_outlined, size: 20, color: Color(0xFF00E5FF)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.2),
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // 3. ОПИСАНИЕ ПРОФИЛЯ (BIO)
              TextField(
                controller: _bioController,
                maxLength: 300,
                maxLines: 3,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Описание профиля / О себе',
                  labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
                  hintText: 'Расскажите о любимых жанрах, треках или оставьте музыкальную цитату...',
                  hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.05),
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(bottom: 34),
                    child: Icon(Icons.notes_rounded, size: 20, color: Color(0xFF7C4DFF)),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF7C4DFF), width: 1.2),
                  ),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],

              const SizedBox(height: 16),

              // КНОПКИ ДЕЙСТВИЯ
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white60,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Отмена'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C4DFF),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 4,
                      ),
                      onPressed: _isLoading ? null : _save,
                      child: _isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text(
                              'Сохранить изменения',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewFallback(String name) {
    return Container(
      width: 80,
      height: 80,
      color: const Color(0xFF262047),
      child: Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'M',
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
