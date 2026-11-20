import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/track.dart';
import '../../../core/presentation/app_toast.dart';
import '../../../core/services/api_config.dart';
import '../../../core/services/discord_service.dart';
import '../../../core/services/e2e_service.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/telegram_service.dart';
import '../../../core/utils/web_actions.dart';
import '../../player/presentation/liked_tracks_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../player/presentation/track_actions_sheet.dart';
import '../../playlists/presentation/playlists_provider.dart';
import '../domain/chat_rich_payload.dart';
import 'chat_provider.dart';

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
    final heroPhoto = photos.isNotEmpty ? photos.first : avatarUrl;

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
            Row(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: const Color(0xFF7C4DFF),
                  backgroundImage: heroPhoto.isNotEmpty
                      ? CachedNetworkImageProvider(heroPhoto)
                      : null,
                  child: heroPhoto.isEmpty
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

class ChatTrackPickerSheet extends ConsumerStatefulWidget {
  final void Function(Track track) onSelectTrack;

  const ChatTrackPickerSheet({super.key, required this.onSelectTrack});

  @override
  ConsumerState<ChatTrackPickerSheet> createState() =>
      _ChatTrackPickerSheetState();
}

class _ChatTrackPickerSheetState extends ConsumerState<ChatTrackPickerSheet> {
  final _searchCtrl = TextEditingController();
  List<Track> _searchResults = [];
  bool _searching = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final list = await ref.read(musicServiceProvider).search(trimmed);
      if (mounted) {
        setState(() {
          _searchResults = list;
          _searching = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTrack = ref.watch(playerProvider).currentTrack;
    final likedTracks = ref.watch(likedTracksProvider).tracks;
    final list = _searchResults.isNotEmpty ? _searchResults : likedTracks;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '🎵 Отправить трек в чат',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Найти любой трек...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search, color: Colors.white54),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, color: Colors.white54),
                          onPressed: () {
                            _searchCtrl.clear();
                            _search('');
                          },
                        )
                      : null,
                  filled: true,
                  isDense: true,
                  fillColor: Colors.white.withOpacity(0.08),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
              ),
              if (currentTrack != null && _searchResults.isEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Сейчас играет',
                  style: TextStyle(
                    color: Color(0xFF00E5FF),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                _pickerTile(currentTrack),
              ],
              const SizedBox(height: 10),
              Text(
                _searchResults.isNotEmpty ? 'Результаты поиска' : 'Любимые треки',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _searching
                    ? const Center(
                        child: CircularProgressIndicator(color: Color(0xFF7C4DFF)),
                      )
                    : list.isEmpty
                        ? const Center(
                            child: Text(
                              'Введите название трека в поиск выше или лайкните трек',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white38, fontSize: 13),
                            ),
                          )
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) => _pickerTile(list[i]),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pickerTile(Track track) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: track.thumbnailUrl!,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _emptyThumb(),
              )
            : _emptyThumb(),
      ),
      title: Text(
        track.title,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        track.artist,
        style: const TextStyle(color: Colors.white54, fontSize: 11),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.send_rounded, color: Color(0xFF00E5FF), size: 18),
      onTap: () {
        Navigator.pop(context);
        widget.onSelectTrack(track);
      },
    );
  }

  Widget _emptyThumb() => Container(
        width: 40,
        height: 40,
        color: Colors.white10,
        child: const Icon(Icons.music_note, color: Color(0xFF7C4DFF), size: 18),
      );
}

class ChatRichContentView extends ConsumerWidget {
  final ChatRichPayload payload;
  final bool isMe;

  const ChatRichContentView({
    super.key,
    required this.payload,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baseUrl = ref.watch(apiBaseUrlProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (payload.replyTo != null) _buildReplyQuote(payload.replyTo!),
        if (payload.kind == 'track' && payload.track != null)
          _buildTrackCard(context, ref, payload.track!)
        else if (payload.kind == 'playlist' && payload.playlist != null)
          _buildPlaylistCard(context, ref, payload.playlist!)
        else if (payload.kind == 'action' && payload.action != null)
          _buildActionCard(context, ref, payload.action!)
        else if (payload.kind == 'profile' && payload.profile != null)
          _buildProfileCard(context, ref, payload.profile!)
        else if (payload.kind == 'image' && payload.attachment != null)
          _buildImageCard(context, baseUrl, payload.attachment!)
        else if (payload.kind == 'file' && payload.attachment != null)
          _buildFileCard(baseUrl, payload.attachment!),
        if (payload.text.isNotEmpty) ...[
          if (payload.kind != 'text') const SizedBox(height: 6),
          Text(
            payload.text,
            style: const TextStyle(color: Colors.white, fontSize: 13.5),
          ),
        ],
      ],
    );
  }

  Widget _buildReplyQuote(ChatReplyRef reply) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.22),
        borderRadius: BorderRadius.circular(8),
        border: const Border(
          left: BorderSide(color: Color(0xFF00E5FF), width: 2.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reply.senderName.isNotEmpty)
            Text(
              reply.senderName,
              style: const TextStyle(
                color: Color(0xFF00E5FF),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          Text(
            reply.preview,
            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildTrackCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> trackMap,
  ) {
    final track = Track.fromBackendJson(trackMap);
    final playerState = ref.watch(playerProvider);
    final isCurrent = playerState.currentTrack?.id == track.id;
    final isPlaying = isCurrent && playerState.isPlaying;
    final isLiked =
        ref.watch(likedTracksProvider.select((s) => s.isTrackLiked(track)));

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.24),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: track.thumbnailUrl!,
                    width: 46,
                    height: 46,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => _trackPlaceholder(),
                  )
                : _trackPlaceholder(),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  track.artist,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            iconSize: 20,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            icon: Icon(
              isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
              color: const Color(0xFF00E5FF),
              size: 28,
            ),
            onPressed: () {
              if (isCurrent) {
                ref.read(playerProvider.notifier).togglePlayPause();
              } else {
                ref.read(playerProvider.notifier).play(track);
              }
            },
          ),
          IconButton(
            iconSize: 18,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              isLiked ? Icons.favorite : Icons.favorite_border,
              color: isLiked ? Colors.pinkAccent : Colors.white70,
            ),
            onPressed: () =>
                ref.read(likedTracksProvider.notifier).toggleLike(track),
          ),
          IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.download_outlined, color: Colors.white70),
            onPressed: () => downloadTrack(context, ref, track),
          ),
        ],
      ),
    );
  }

  Widget _trackPlaceholder() => Container(
        width: 46,
        height: 46,
        color: const Color(0xFF282838),
        child: const Icon(Icons.music_note, color: Color(0xFF7C4DFF)),
      );

  Widget _buildProfileCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> profileMap,
  ) {
    final uid = profileMap['user_id']?.toString() ?? '';
    final displayName =
        (profileMap['display_name']?.toString().trim().isNotEmpty == true)
            ? profileMap['display_name'].toString().trim()
            : (profileMap['username']?.toString() ?? 'Пользователь');
    final age = int.tryParse(profileMap['age']?.toString() ?? '') ?? 0;
    final city = profileMap['city']?.toString() ?? '';
    final goal = profileMap['goal']?.toString() ?? '';
    final genres =
        (profileMap['genres'] as List?)?.take(3).map((e) => e.toString()).join(', ') ??
            '';
    final avatar = profileMap['avatar_url']?.toString() ?? '';

    return InkWell(
      onTap: () {
        if (uid.isNotEmpty) {
          showPeerProfileSheet(
            context,
            ref,
            userId: uid,
            fallbackName: displayName,
            initialProfile: profileMap,
          );
        }
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.24),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF00E5FF).withOpacity(0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: const Color(0xFF7C4DFF),
                  backgroundImage: avatar.isNotEmpty
                      ? CachedNetworkImageProvider(avatar)
                      : null,
                  child: avatar.isEmpty
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : '?',
                          style: const TextStyle(color: Colors.white),
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Анкета знакомств',
                        style: TextStyle(
                          color: Color(0xFF00E5FF),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        age > 0 ? '$displayName, $age' : displayName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (city.isNotEmpty)
                        Text(
                          city,
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 11),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (goal.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '🎯 $goal',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (genres.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '🎧 $genres',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'Открыть анкету →',
              style: TextStyle(
                color: Color(0xFF00E5FF),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageCard(
    BuildContext context,
    String baseUrl,
    Map<String, dynamic> attachment,
  ) {
    final fullUrl =
        ChatRichPayload.resolveUrl(baseUrl, attachment['url']?.toString() ?? '');
    final name = attachment['name']?.toString() ?? 'image.jpg';
    final isE2E = attachment['e2e'] == true;
    final e2eKey = attachment['e2e_key']?.toString() ?? '';

    if (fullUrl.isEmpty) {
      return const Text('📷 Изображение недоступно',
          style: TextStyle(color: Colors.white54));
    }

    if (isE2E && e2eKey.isNotEmpty) {
      return _EncryptedChatImage(
        fullUrl: fullUrl,
        keyBase64: e2eKey,
        filename: name,
      );
    }

    return GestureDetector(
      onTap: () => showDialog(
        context: context,
        builder: (dCtx) => Dialog(
          backgroundColor: Colors.black87,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: [
              InteractiveViewer(
                child: CachedNetworkImage(
                  imageUrl: fullUrl,
                  fit: BoxFit.contain,
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.download, color: Colors.white),
                      onPressed: () {
                        final sep = fullUrl.contains('?') ? '&' : '?';
                        triggerFileDownload('${fullUrl}${sep}download=1', name);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(dCtx),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: CachedNetworkImage(
          imageUrl: fullUrl,
          width: 220,
          height: 180,
          fit: BoxFit.cover,
          placeholder: (_, __) => Container(
            width: 220,
            height: 140,
            color: Colors.white10,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          errorWidget: (_, __, ___) => Container(
            width: 220,
            height: 80,
            color: Colors.white10,
            child: const Center(
              child: Icon(Icons.broken_image, color: Colors.white38),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFileCard(String baseUrl, Map<String, dynamic> attachment) {
    final fullUrl =
        ChatRichPayload.resolveUrl(baseUrl, attachment['url']?.toString() ?? '');
    final name = attachment['name']?.toString() ?? 'document';
    final size = int.tryParse(attachment['size']?.toString() ?? '0') ?? 0;
    final isE2E = attachment['e2e'] == true;
    final e2eKey = attachment['e2e_key']?.toString() ?? '';

    return Builder(
      builder: (context) => InkWell(
        onTap: () async {
          if (fullUrl.isEmpty) return;
          if (isE2E && e2eKey.isNotEmpty) {
            try {
              AppToast.info(context, 'Расшифровка файла...');
              final bytes = await _fetchAndDecryptAttachment(fullUrl, e2eKey);
              await triggerBytesDownload(bytes, name);
            } catch (_) {
              if (context.mounted) {
                AppToast.error(context, 'Не удалось расшифровать файл');
              }
            }
            return;
          }
          final sep = fullUrl.contains('?') ? '&' : '?';
          triggerFileDownload('${fullUrl}${sep}download=1', name);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.24),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withOpacity(0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF00E5FF).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.insert_drive_file_outlined,
                  color: Color(0xFF00E5FF),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isE2E) ...[
                          const Icon(
                            Icons.lock_outline,
                            size: 11,
                            color: Color(0xFF10B981),
                          ),
                          const SizedBox(width: 3),
                        ],
                        if (size > 0)
                          Text(
                            ChatRichPayload.formatBytes(size),
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.download_outlined, color: Color(0xFF00E5FF), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Color _parseHexColor(String? raw) {
    final cleaned = (raw ?? '').replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return const Color(0xFF7C4DFF);
  }

  Widget _buildPlaylistCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> playlistMap,
  ) {
    final name = playlistMap['name']?.toString() ?? 'Подборка MusicMatch';
    final description = playlistMap['description']?.toString() ?? '';
    final accent = _parseHexColor(playlistMap['cover_color']?.toString());
    final rawTracks = (playlistMap['tracks'] is List) ? (playlistMap['tracks'] as List) : const [];
    final tracks = rawTracks
        .whereType<Map>()
        .map((m) => Track.fromBackendJson(Map<String, dynamic>.from(m)))
        .toList();
    final trackCount = (playlistMap['track_count'] as int?) ?? tracks.length;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.24),
            Colors.black.withValues(alpha: 0.35),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.queue_music_rounded, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '$trackCount треков • Сохранено в Плейлисты',
                      style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (tracks.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...tracks.take(4).map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        const Icon(Icons.music_note, size: 12, color: Colors.white54),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '${t.artist} — ${t.title}',
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            if (tracks.length > 4)
              Text(
                '+ ещё ${tracks.length - 4}',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (tracks.isNotEmpty)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    ref.read(playerProvider.notifier).play(tracks.first, queue: tracks);
                    AppToast.info(context, 'Запускаем «$name»');
                  },
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('Включить', style: TextStyle(fontSize: 11.5)),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  ref.read(playlistsProvider.notifier).refresh();
                  context.go('/playlists');
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: const Text('Открыть', style: TextStyle(fontSize: 11.5)),
              ),
              if (tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Включить в Discord',
                  padding: const EdgeInsets.all(5),
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.headset_mic_rounded, size: 18, color: Color(0xFF5865F2)),
                  onPressed: () => ref
                      .read(discordServiceProvider)
                      .playPlaylistWithUi(context, ref, name, tracks),
                ),
              if (tracks.isNotEmpty)
                IconButton(
                  tooltip: 'Отправить в Telegram',
                  padding: const EdgeInsets.all(5),
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.send_rounded, size: 17, color: Color(0xFF29B6F6)),
                  onPressed: () => ref
                      .read(telegramServiceProvider)
                      .sendPlaylistToTelegram(context, ref, name: name, tracks: tracks),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> actionMap,
  ) {
    final type = actionMap['type']?.toString() ?? '';
    final label = actionMap['label']?.toString() ?? 'Действие выполнено';
    final route = actionMap['route']?.toString() ?? '';
    final command = actionMap['command']?.toString() ?? '';
    final trackMap = actionMap['track'] is Map
        ? Map<String, dynamic>.from(actionMap['track'] as Map)
        : null;

    IconData icon = Icons.bolt_rounded;
    Color accent = const Color(0xFF00E5FF);
    if (type == 'telegram_sent') {
      icon = Icons.send_rounded;
      accent = const Color(0xFF29B6F6);
    } else if (type == 'discord_queued') {
      icon = Icons.headset_mic_rounded;
      accent = const Color(0xFF5865F2);
    } else if (type == 'play_track') {
      icon = Icons.play_circle_fill_rounded;
    } else if (type == 'open_tab') {
      icon = Icons.open_in_new_rounded;
      accent = const Color(0xFF7C4DFF);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (type == 'open_tab' && route.isNotEmpty) {
          if (route == '/playlists') {
            ref.read(playlistsProvider.notifier).refresh();
          }
          context.go(route);
        } else if (type == 'play_track' && trackMap != null) {
          final track = Track.fromBackendJson(trackMap);
          ref.read(playerProvider.notifier).play(track, queue: [track]);
        } else if (type == 'player_control' && command.isNotEmpty) {
          final notifier = ref.read(playerProvider.notifier);
          final player = ref.read(playerProvider);
          if ((command == 'pause' || command == 'resume') && player.hasTrack) {
            notifier.togglePlayPause();
          } else if (command == 'next') {
            notifier.skipNext();
          } else if (command == 'prev') {
            notifier.skipPrevious();
          } else if (command == 'shuffle' && player.queue.isNotEmpty) {
            notifier.playShuffled(player.queue);
          }
        } else if ((type == 'telegram_sent' || type == 'discord_queued') && trackMap != null) {
          final track = Track.fromBackendJson(trackMap);
          ref.read(playerProvider.notifier).play(track, queue: [track]);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: accent, size: 16),
          ],
        ),
      ),
    );
  }
}

final Map<String, Uint8List> _decryptedAttachmentCache = {};
final E2EService _attachmentE2E = E2EService();

Future<Uint8List> _fetchAndDecryptAttachment(
  String fullUrl,
  String keyBase64,
) async {
  final cacheKey = '$fullUrl|$keyBase64';
  final cached = _decryptedAttachmentCache[cacheKey];
  if (cached != null) return cached;

  final resp = await Dio().get<List<int>>(
    fullUrl,
    options: Options(responseType: ResponseType.bytes),
  );
  final raw = resp.data;
  if (raw == null || raw.isEmpty) {
    throw Exception('Пустой ответ сервера');
  }
  final plain = await _attachmentE2E.decryptFileBytes(
    Uint8List.fromList(raw),
    keyBase64: keyBase64,
  );
  if (_decryptedAttachmentCache.length >= 40) {
    _decryptedAttachmentCache.remove(_decryptedAttachmentCache.keys.first);
  }
  _decryptedAttachmentCache[cacheKey] = plain;
  return plain;
}

class _EncryptedChatImage extends StatefulWidget {
  final String fullUrl;
  final String keyBase64;
  final String filename;

  const _EncryptedChatImage({
    required this.fullUrl,
    required this.keyBase64,
    required this.filename,
  });

  @override
  State<_EncryptedChatImage> createState() => _EncryptedChatImageState();
}

class _EncryptedChatImageState extends State<_EncryptedChatImage> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetchAndDecryptAttachment(widget.fullUrl, widget.keyBase64);
  }

  @override
  void didUpdateWidget(covariant _EncryptedChatImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fullUrl != widget.fullUrl ||
        oldWidget.keyBase64 != widget.keyBase64) {
      _future = _fetchAndDecryptAttachment(widget.fullUrl, widget.keyBase64);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasData) {
          final bytes = snap.data!;
          return GestureDetector(
            onTap: () => showDialog(
              context: context,
              builder: (dCtx) => Dialog(
                backgroundColor: Colors.black87,
                insetPadding: const EdgeInsets.all(12),
                child: Stack(
                  children: [
                    InteractiveViewer(
                      child: Image.memory(bytes, fit: BoxFit.contain),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.download, color: Colors.white),
                            onPressed: () =>
                                triggerBytesDownload(bytes, widget.filename),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(dCtx),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  Image.memory(
                    bytes,
                    width: 220,
                    height: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 220,
                      height: 80,
                      color: Colors.white10,
                      child: const Center(
                        child: Icon(Icons.broken_image, color: Colors.white38),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(
                        Icons.lock_outline,
                        size: 12,
                        color: Color(0xFF10B981),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (snap.hasError) {
          return Container(
            width: 220,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Center(
              child: Icon(Icons.broken_image, color: Colors.white38),
            ),
          );
        }
        return Container(
          width: 220,
          height: 140,
          decoration: BoxDecoration(
            color: Colors.white10,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }
}
