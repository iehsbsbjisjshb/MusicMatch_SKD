part of '../discover_screen.dart';

// -----------------------------------------------------------
// Редактор анкеты Tinder (Модальный лист Liquid Glass)
// -----------------------------------------------------------
class _TinderProfileEditorSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> initialData;
  final AuthUser? user;

  const _TinderProfileEditorSheet({
    required this.initialData,
    required this.user,
  });

  @override
  ConsumerState<_TinderProfileEditorSheet> createState() => _TinderProfileEditorSheetState();
}

class _TinderProfileEditorSheetState extends ConsumerState<_TinderProfileEditorSheet> {
  late final TextEditingController _displayNameCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _bioCtrl;
  late final TextEditingController _customAvatarCtrl;
  late final TextEditingController _artistsCtrl;

  int _age = 22;
  String _gender = 'Не указан';
  String _targetGender = 'Все';
  String _goal = 'Слушать музыку вместе 🎧';
  String _selectedAvatar = '';
  final Set<String> _selectedGenres = {};
  bool _isActive = true;
  bool _isSaving = false;

  static const _availableGenres = [
    '🔥 Фонк',
    '🎸 Инди-рок',
    '⚡ Электроника',
    '🎤 Хип-хоп',
    '🖤 Пост-панк',
    '🎷 Джаз',
    '✨ K-Pop',
    '🤘 Метал',
    '🌊 Lo-Fi',
    '🎧 Техно',
    '🎹 Классика',
    '🌸 Поп',
    '💿 R&B',
    '🌌 Synthwave',
    '🥁 Drum & Bass',
  ];

  static const _goals = [
    'Слушать музыку вместе 🎧',
    'Ходить на концерты 🎟️',
    'Собрать группу / джемить 🎸',
    'Романтические отношения ❤️',
    'Общение и обмен треками 💬',
  ];

  static const _presetAvatars = [
    {'name': 'Рокер', 'icon': '🎸', 'url': 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&q=80'},
    {'name': 'Меломан', 'icon': '🎧', 'url': 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&q=80'},
    {'name': 'DJ', 'icon': '🎛️', 'url': 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=500&q=80'},
    {'name': 'Вокал', 'icon': '🎤', 'url': 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&q=80'},
    {'name': 'Неон', 'icon': '✨', 'url': 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&q=80'},
    {'name': 'Кибер', 'icon': '⚡', 'url': 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&q=80'},
  ];

  @override
  void initState() {
    super.initState();
    final d = widget.initialData;
    final initialName = d['display_name']?.toString().isNotEmpty == true
        ? d['display_name'].toString()
        : (widget.user?.displayName.isNotEmpty == true ? widget.user!.displayName : widget.user?.username ?? '');

    _displayNameCtrl = TextEditingController(text: initialName);
    _cityCtrl = TextEditingController(text: d['city']?.toString() ?? '');
    _bioCtrl = TextEditingController(text: d['bio']?.toString() ?? (widget.user?.bio ?? ''));
    _selectedAvatar = d['avatar_url']?.toString().isNotEmpty == true
        ? d['avatar_url'].toString()
        : (widget.user?.avatarUrl ?? '');
    _customAvatarCtrl = TextEditingController(text: _selectedAvatar);

    _age = (d['age'] as num?)?.toInt() ?? 22;
    if (d['gender'] != null && d['gender'].toString().isNotEmpty) {
      _gender = d['gender'].toString();
    }
    if (d['target_gender'] != null && d['target_gender'].toString().isNotEmpty) {
      _targetGender = d['target_gender'].toString();
    }
    if (d['goal'] != null && d['goal'].toString().isNotEmpty) {
      _goal = d['goal'].toString();
    }
    _isActive = d['is_active'] as bool? ?? true;

    final rawGenres = (d['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
    _selectedGenres.addAll(rawGenres);

    final rawArtists = (d['artists'] as List?)?.map((e) => e.toString()).toList() ?? [];
    _artistsCtrl = TextEditingController(text: rawArtists.join(', '));
  }

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _cityCtrl.dispose();
    _bioCtrl.dispose();
    _customAvatarCtrl.dispose();
    _artistsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final baseUrl = ref.read(apiBaseUrlProvider);
    final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
    final token = user?.token ?? '';
    if (token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Для сохранения необходимо войти в аккаунт')),
      );
      return;
    }

    setState(() => _isSaving = true);

    final avatarToSave = _customAvatarCtrl.text.trim().isNotEmpty
        ? _customAvatarCtrl.text.trim()
        : _selectedAvatar;

    final parsedArtists = _artistsCtrl.text
        .split(',')
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList();

    try {
      final resp = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 8))).post(
        '$baseUrl/matching/profile',
        data: {
          'display_name': _displayNameCtrl.text.trim(),
          'age': _age,
          'city': _cityCtrl.text.trim(),
          'gender': _gender,
          'target_gender': _targetGender,
          'goal': _goal,
          'bio': _bioCtrl.text.trim(),
          'avatar_url': avatarToSave,
          'genres': _selectedGenres.toList(),
          'artists': parsedArtists,
          'is_active': _isActive,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (resp.statusCode == 200 && mounted) {
        // Обновляем локальное состояние пользователя в Hive и Riverpod
        if (user != null) {
          final updatedUser = user.copyWith(
            displayName: _displayNameCtrl.text.trim(),
            avatarUrl: avatarToSave,
            bio: _bioCtrl.text.trim(),
          );
          ref.read(authUserProvider.notifier).state = updatedUser;
        }

        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF7C4DFF),
            content: Text('Анкета знакомств успешно сохранена! 🎉'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Ошибка сохранения: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      margin: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF141324),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Полоса захвата модального окна
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),

          // Заголовок
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.favorite, size: 16, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Анкета знакомств',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12),

          // Форма
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                // 1. Аватар и фото
                const Text(
                  '1. Фото / Аватарка анкеты',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),

                // Пресеты аватарок
                SizedBox(
                  height: 72,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _presetAvatars.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final p = _presetAvatars[idx];
                      final isSelected = _selectedAvatar == p['url'];
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedAvatar = p['url']!;
                            _customAvatarCtrl.text = p['url']!;
                          });
                        },
                        child: Container(
                          width: 64,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF00E5FF) : Colors.white12,
                              width: isSelected ? 2 : 1,
                            ),
                            color: isSelected
                                ? const Color(0xFF7C4DFF).withValues(alpha: 0.3)
                                : Colors.white.withValues(alpha: 0.04),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(p['icon']!, style: const TextStyle(fontSize: 22)),
                              const SizedBox(height: 2),
                              Text(
                                p['name']!,
                                style: TextStyle(
                                  color: isSelected ? Colors.white : Colors.white60,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),

                // Своя ссылка на фото
                TextField(
                  controller: _customAvatarCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Или ссылка на своё фото (HTTPS)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    prefixIcon: const Icon(Icons.link, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  onChanged: (val) {
                    setState(() => _selectedAvatar = val.trim());
                  },
                ),

                const SizedBox(height: 18),

                // 2. Имя и Возраст
                const Text(
                  '2. Основная информация',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _displayNameCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Имя в анкете',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          prefixIcon: const Icon(Icons.badge_outlined, color: Colors.white38, size: 18),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Возраст: $_age', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            Slider(
                              value: _age.toDouble(),
                              min: 16,
                              max: 70,
                              divisions: 54,
                              activeColor: const Color(0xFF7C4DFF),
                              onChanged: (val) => setState(() => _age = val.round()),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Город
                TextField(
                  controller: _cityCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Город (напр. Москва, Алматы, Санкт-Петербург)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    prefixIcon: const Icon(Icons.location_on_outlined, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 10),

                // Пол и кого ищу
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _gender,
                        dropdownColor: const Color(0xFF1B1A2C),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Мой пол',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Парень', child: Text('Парень 🙋‍♂️')),
                          DropdownMenuItem(value: 'Девушка', child: Text('Девушка 🙋‍♀️')),
                          DropdownMenuItem(value: 'Не указан', child: Text('Не указан 👤')),
                        ],
                        onChanged: (v) => setState(() => _gender = v ?? _gender),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _targetGender,
                        dropdownColor: const Color(0xFF1B1A2C),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Кого ищу',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Все', child: Text('Всех 👥')),
                          DropdownMenuItem(value: 'Девушку', child: Text('Девушек 👩')),
                          DropdownMenuItem(value: 'Парня', child: Text('Парней 👨')),
                        ],
                        onChanged: (v) => setState(() => _targetGender = v ?? _targetGender),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // 3. Цель знакомства (Tinder Goal)
                const Text(
                  '3. Цель знакомства',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _goals.map((g) {
                    final isSelected = _goal == g;
                    return ChoiceChip(
                      label: Text(g, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.white70)),
                      selected: isSelected,
                      selectedColor: const Color(0xFF7C4DFF).withValues(alpha: 0.5),
                      backgroundColor: Colors.white.withValues(alpha: 0.05),
                      side: BorderSide(color: isSelected ? const Color(0xFF00E5FF) : Colors.white12),
                      onSelected: (val) {
                        if (val) setState(() => _goal = g);
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 18),

                // 4. Музыкальные жанры
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '4. Любимые жанры музыки',
                      style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      '${_selectedGenres.length} выбрано',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _availableGenres.map((genre) {
                    final isSelected = _selectedGenres.contains(genre);
                    return FilterChip(
                      label: Text(genre, style: TextStyle(fontSize: 11, color: isSelected ? Colors.white : Colors.white70)),
                      selected: isSelected,
                      selectedColor: const Color(0xFF7C4DFF).withValues(alpha: 0.6),
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      checkmarkColor: Colors.white,
                      side: BorderSide(color: isSelected ? const Color(0xFF7C4DFF) : Colors.white10),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedGenres.add(genre);
                          } else {
                            _selectedGenres.remove(genre);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 16),

                // Любимые артисты
                TextField(
                  controller: _artistsCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Любимые исполнители (через запятую)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'The Weeknd, Daft Punk, Miyagi, Arctic Monkeys...',
                    hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                    prefixIcon: const Icon(Icons.music_note, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 16),

                // 5. О себе
                const Text(
                  '5. О себе (Bio)',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bioCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Какую музыку слушаешь в 3 часа ночи? На какие концерты хочешь сходить?',
                    hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 14),

                // Переключатель видимости в поиске
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isActive,
                  activeColor: const Color(0xFF7C4DFF),
                  title: const Text('Показывать анкету в поиске', style: TextStyle(color: Colors.white, fontSize: 13)),
                  subtitle: const Text('Если выключить, другие пользователи не увидят вашу анкету', style: TextStyle(color: Colors.white54, fontSize: 11)),
                  onChanged: (val) => setState(() => _isActive = val),
                ),

                const SizedBox(height: 20),

                // Кнопка сохранения
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C4DFF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'Сохранить анкету ✨',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
