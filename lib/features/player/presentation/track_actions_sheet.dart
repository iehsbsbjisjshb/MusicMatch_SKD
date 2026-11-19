import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/track.dart';
import '../../../core/presentation/user_provider.dart';
import '../../../core/services/music_service.dart';
import '../../../core/utils/web_actions.dart';
import '../../chat/domain/chat_rich_payload.dart';
import '../../chat/presentation/chat_provider.dart';
import '../../playlists/presentation/playlists_screen.dart';
import 'liked_tracks_provider.dart';
import 'player_provider.dart';

Map<String, dynamic> trackToChatCardMap(Track track) => {
      'id': track.id,
      'videoId': track.youtubeId ?? track.id,
      'title': track.title,
      'artist': track.artist,
      'thumbnailUrl': track.thumbnailUrl ?? '',
      'duration_seconds': track.duration.inSeconds,
      'source': track.source,
    };

Future<void> downloadTrack(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final videoId = track.youtubeId ?? track.id;
  if (videoId.isEmpty) return;

  final filename = '${track.artist} - ${track.title}.m4a';
  final url = ref
      .read(musicServiceProvider)
      .getDownloadUrl(videoId, title: '${track.artist} - ${track.title}');

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Скачивание: ${track.title}'),
        backgroundColor: const Color(0xFF7C4DFF),
        duration: const Duration(seconds: 2),
      ),
    );
  }
  await triggerFileDownload(url, filename);
}

Future<void> showShareTrackSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final myId = ref.read(myUserIdProvider);
  if (myId.isNotEmpty && ref.read(chatProvider).availableUsers.isEmpty) {
    ref.read(chatProvider.notifier).fetchUsers(myId);
  }

  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF1A1A26),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _ShareTrackSheet(track: track),
  );
}

Future<void> showTrackOptionsSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF1A1A26),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => Consumer(
      builder: (ctx, cRef, _) {
        final isLiked = cRef.watch(
          likedTracksProvider.select((s) => s.isTrackLiked(track)),
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: track.thumbnailUrl != null &&
                            track.thumbnailUrl!.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: track.thumbnailUrl!,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _placeholderCover(),
                          )
                        : _placeholderCover(),
                  ),
                  title: Text(
                    track.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    track.artist,
                    style: const TextStyle(color: Colors.white54),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Divider(color: Colors.white12),
                ListTile(
                  leading: Icon(
                    isLiked ? Icons.favorite : Icons.favorite_border,
                    color: isLiked ? Colors.pinkAccent : Colors.white70,
                  ),
                  title: Text(
                    isLiked ? 'Убрать из любимых' : 'Добавить в любимые',
                    style: const TextStyle(color: Colors.white),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    final likedNow = await cRef
                        .read(likedTracksProvider.notifier)
                        .toggleLike(track);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            likedNow
                                ? 'Добавлено в любимые: ${track.title}'
                                : 'Удалено из любимых',
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.playlist_add,
                    color: Color(0xFF00E5FF),
                  ),
                  title: const Text(
                    'Добавить в плейлист',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    showAddToPlaylistSheet(context, cRef, track);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.send_rounded,
                    color: Color(0xFF00E5FF),
                  ),
                  title: const Text(
                    'Отправить в чат / Поделиться',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    showShareTrackSheet(context, cRef, track);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.download_outlined,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Скачать трек',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    downloadTrack(context, cRef, track);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.queue_music,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Добавить в очередь',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    final added =
                        cRef.read(playerProvider.notifier).addToQueue(track);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            added
                                ? 'Трек добавлен в очередь'
                                : 'Трек уже есть в очереди',
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.copy, color: Colors.white70),
                  title: const Text(
                    'Скопировать название и ссылку',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    final url = cRef
                        .read(musicServiceProvider)
                        .getStreamProxyUrl(track.youtubeId ?? track.id);
                    await Clipboard.setData(
                      ClipboardData(
                        text: '${track.artist} — ${track.title}\n$url',
                      ),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Ссылка на трек скопирована'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _placeholderCover() => Container(
      width: 48,
      height: 48,
      color: const Color(0xFF282838),
      child: const Icon(Icons.music_note, color: Color(0xFF7C4DFF)),
    );

class _ShareTrackSheet extends ConsumerWidget {
  final Track track;

  const _ShareTrackSheet({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatState = ref.watch(chatProvider);
    final users = chatState.availableUsers;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'Поделиться треком',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.06),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: track.thumbnailUrl != null &&
                            track.thumbnailUrl!.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: track.thumbnailUrl!,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _placeholderCover(),
                          )
                        : _placeholderCover(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          track.artist,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, color: Color(0xFF00E5FF)),
                    tooltip: 'Скопировать ссылку',
                    onPressed: () async {
                      final url = ref
                          .read(musicServiceProvider)
                          .getStreamProxyUrl(track.youtubeId ?? track.id);
                      await Clipboard.setData(
                        ClipboardData(
                          text: '${track.artist} — ${track.title}\n$url',
                        ),
                      );
                      if (context.mounted) {
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Ссылка на трек скопирована'),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Отправить в чат',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (chatState.isLoadingUsers && users.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: CircularProgressIndicator(color: Color(0xFF7C4DFF)),
                ),
              )
            else if (users.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Нет доступных диалогов. Откройте раздел Чаты или используйте копирование ссылки выше.',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: users.length,
                  itemBuilder: (_, idx) {
                    final peer = users[idx];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor:
                            const Color(0xFF7C4DFF).withOpacity(0.25),
                        child: Text(
                          peer.username.isNotEmpty
                              ? peer.username[0].toUpperCase()
                              : '?',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(
                        peer.username,
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        peer.isOnline ? 'в сети' : 'не в сети',
                        style: TextStyle(
                          color:
                              peer.isOnline ? Colors.greenAccent : Colors.white38,
                          fontSize: 12,
                        ),
                      ),
                      trailing: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              const Color(0xFF7C4DFF).withOpacity(0.25),
                          foregroundColor: const Color(0xFF00E5FF),
                        ),
                        onPressed: () async {
                          await ref.read(chatProvider.notifier).sendRichMessage(
                                toUserId: peer.id,
                                payload: ChatRichPayload(
                                  kind: 'track',
                                  track: trackToChatCardMap(track),
                                ),
                              );
                          if (context.mounted) {
                            final router = GoRouter.of(context);
                            final messenger = ScaffoldMessenger.of(context);
                            Navigator.pop(context);
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Трек отправлен пользователю ${peer.username}',
                                ),
                                action: SnackBarAction(
                                  label: 'Открыть чат',
                                  onPressed: () => router.push(
                                    '/chat/${peer.id}?name=${Uri.encodeComponent(peer.username)}',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                        child: const Text('Отправить'),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
