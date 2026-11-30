part of '../chat_rich_widgets.dart';

Future<void> showPeerProfileSheet(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String fallbackName,
  Map<String, dynamic>? initialProfile,
  VoidCallback? onOpenSafetyNumber,
}) async {
  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF141224),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, scrollController) => _PeerProfileModalBody(
        userId: userId,
        fallbackName: fallbackName,
        initialProfile: initialProfile,
        onOpenSafetyNumber: onOpenSafetyNumber,
        scrollController: scrollController,
      ),
    ),
  );
}

ImageProvider? _resolvePeerImageProvider(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.toLowerCase().startsWith('file:')) return null;
  if (trimmed.startsWith('data:image')) {
    final comma = trimmed.indexOf(',');
    if (comma != -1) {
      try {
        final bytes = base64Decode(trimmed.substring(comma + 1));
        return MemoryImage(bytes);
      } catch (_) {
        return null;
      }
    }
  }
  return CachedNetworkImageProvider(trimmed);
}

const List<List<Color>> _peerBannerGradients = [
  [Color(0xFF6B38FF), Color(0xFF0099CC), Color(0xFF14B866)],
  [Color(0xFF7C4DFF), Color(0xFFFF4D9D), Color(0xFFFF8A65)],
  [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
  [Color(0xFF1DB954), Color(0xFF00C2FF), Color(0xFF191414)],
  [Color(0xFF4A00E0), Color(0xFF8E2DE2), Color(0xFF120C2B)],
];

class _PeerProfileModalBody extends ConsumerStatefulWidget {
  final String userId;
  final String fallbackName;
  final Map<String, dynamic>? initialProfile;
  final VoidCallback? onOpenSafetyNumber;
  final ScrollController scrollController;

  const _PeerProfileModalBody({
    required this.userId,
    required this.fallbackName,
    this.initialProfile,
    this.onOpenSafetyNumber,
    required this.scrollController,
  });

  @override
  ConsumerState<_PeerProfileModalBody> createState() =>
      _PeerProfileModalBodyState();
}

class _PeerProfileModalBodyState extends ConsumerState<_PeerProfileModalBody> {
  Map<String, dynamic>? _profile;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    _load();
  }

  Future<void> _load() async {
    final live =
        await ref.read(chatProvider.notifier).fetchPeerProfile(widget.userId);
    if (!mounted) return;
    setState(() {
      if (live != null && live.isNotEmpty) {
        _profile = live;
      }
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile ?? {};
    final displayName = (p['display_name']?.toString().trim().isNotEmpty == true)
        ? p['display_name'].toString().trim()
        : ((p['username']?.toString().trim().isNotEmpty == true)
            ? p['username'].toString().trim()
            : widget.fallbackName);
    final username = p['username']?.toString() ?? widget.fallbackName;
    final age = int.tryParse(p['age']?.toString() ?? '') ?? 0;
    final city = p['city']?.toString() ?? '';
    final goal = p['goal']?.toString() ?? '';
    final bio = p['bio']?.toString() ?? '';
    final avatarUrl = p['avatar_url']?.toString() ?? '';
    final bannerUrl = p['banner_url']?.toString() ?? '';
    final bannerGrad =
        (int.tryParse(p['banner_grad']?.toString() ?? '') ?? 0)
            .clamp(0, _peerBannerGradients.length - 1);
    final photos = (p['photos'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        [];
    final genres = (p['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final artists =
        (p['artists'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final commonGenres =
        (p['common_genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final commonArtists =
        (p['common_artists'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final matchScore = double.tryParse(p['match_score']?.toString() ?? '') ?? 0;
    final isOnline = p['is_online'] == true;
    final heroPhoto = avatarUrl.isNotEmpty
        ? avatarUrl
        : (photos.isNotEmpty ? photos.first : '');
    final avatarProvider = _resolvePeerImageProvider(heroPhoto);
    final bannerProvider = _resolvePeerImageProvider(bannerUrl);

    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (_loading && _profile == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF7C4DFF)),
              ),
            )
          else ...[
            if (bannerProvider != null || bannerGrad > 0)
              Container(
                height: 96,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: bannerProvider == null
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: _peerBannerGradients[bannerGrad],
                        )
                      : null,
                  image: bannerProvider != null
                      ? DecorationImage(
                          image: bannerProvider,
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
              ),
            Row(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: const Color(0xFF7C4DFF),
                  backgroundImage: avatarProvider,
                  child: avatarProvider == null
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        age > 0 ? '$displayName, $age' : displayName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '@$username',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 13,
                            ),
                          ),
                          if (city.isNotEmpty) ...[
                            const Text(' • ', style: TextStyle(color: Colors.white38)),
                            Flexible(
                              child: Text(
                                city,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isOnline ? Colors.greenAccent : Colors.white30,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isOnline ? 'В сети' : 'Не в сети',
                            style: TextStyle(
                              color: isOnline ? Colors.greenAccent : Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (photos.isNotEmpty) ...[
              const SizedBox(height: 16),
              SizedBox(
                height: 140,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) => ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: CachedNetworkImage(
                      imageUrl: photos[idx],
                      width: 120,
                      height: 140,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Container(
                        width: 120,
                        color: Colors.white10,
                        child: const Icon(Icons.person, color: Colors.white38),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (matchScore > 0 ||
                commonGenres.isNotEmpty ||
                commonArtists.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF7C4DFF).withOpacity(0.22),
                      const Color(0xFF00E5FF).withOpacity(0.14),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF7C4DFF).withOpacity(0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Музыкальная совместимость',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${matchScore.round()}%',
                          style: const TextStyle(
                            color: Color(0xFF00E5FF),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    if (commonGenres.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Общие жанры: ${commonGenres.join(", ")}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                    if (commonArtists.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Общие артисты: ${commonArtists.join(", ")}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (goal.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.flag_outlined,
                        color: Color(0xFF00E5FF), size: 16),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        goal,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (bio.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                'О себе',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                bio,
                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
              ),
            ],
            if (genres.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Любимые жанры',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: genres
                    .map(
                      (g) => Chip(
                        label: Text(g, style: const TextStyle(fontSize: 12)),
                        backgroundColor: const Color(0xFF7C4DFF).withOpacity(0.22),
                        labelStyle: const TextStyle(color: Colors.white),
                        side: BorderSide.none,
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
            ],
            if (artists.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Исполнители',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: artists
                    .map(
                      (a) => Chip(
                        label: Text(a, style: const TextStyle(fontSize: 12)),
                        backgroundColor: Colors.white.withOpacity(0.08),
                        labelStyle: const TextStyle(color: Colors.white),
                        side: BorderSide.none,
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
            ],
            if (widget.onOpenSafetyNumber != null) ...[
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onOpenSafetyNumber!();
                  },
                  icon: const Icon(Icons.verified_user_outlined,
                      color: Color(0xFF03DAC6)),
                  label: const Text(
                    'Проверить ключ шифрования (Safety Number)',
                    style: TextStyle(color: Color(0xFF03DAC6)),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF03DAC6)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
