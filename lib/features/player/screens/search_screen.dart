// ============================================================
// ЭКРАН ПОИСКА (КОМПАКТНЫЙ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/models/track.dart';
import '../../../core/services/music_service.dart';
import '../providers/player_provider.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  List<Track>? _results;
  bool _isLoading = false;
  String? _error;

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) return;
    setState(() { _isLoading = true; _error = null; });

    try {
      final results = await ref.read(musicServiceProvider).search(query);
      setState(() { _results = results; _isLoading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _isLoading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 46,
        title: const Text('Поиск музыки', style: TextStyle(fontSize: 16)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SizedBox(
              height: 42,
              child: SearchBar(
                controller: _controller,
                hintText: 'Трек, исполнитель или альбом...',
                hintStyle: WidgetStateProperty.all(
                  const TextStyle(color: Colors.white38, fontSize: 13),
                ),
                textStyle: WidgetStateProperty.all(
                  const TextStyle(color: Colors.white, fontSize: 13),
                ),
                padding: WidgetStateProperty.all(
                  const EdgeInsets.symmetric(horizontal: 12),
                ),
                elevation: WidgetStateProperty.all(0),
                backgroundColor: WidgetStateProperty.all(Colors.white.withOpacity(0.07)),
                side: WidgetStateProperty.all(
                  BorderSide(color: Colors.white.withOpacity(0.14), width: 1),
                ),
                shape: WidgetStateProperty.all(
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                leading: const Icon(Icons.search, size: 18, color: Colors.white54),
                trailing: [
                  if (_isLoading)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (_controller.text.isNotEmpty)
                    IconButton(
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.clear, color: Colors.white38),
                      onPressed: () {
                        _controller.clear();
                        setState(() => _results = null);
                      },
                    ),
                ],
                onSubmitted: _search,
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
          if (_results != null)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 60),
                itemCount: _results!.length,
                itemBuilder: (context, index) {
                  final track = _results![index];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 1,
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: CachedNetworkImage(
                        imageUrl: track.thumbnailUrl ?? '',
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 40,
                          height: 40,
                          color: const Color(0xFF1E1E2E),
                          child: const Icon(Icons.music_note, color: Colors.white38, size: 18),
                        ),
                      ),
                    ),
                    title: Text(
                      track.title,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Row(
                      children: [
                        if (track.source == 'soundcloud') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF5500).withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFFF5500).withValues(alpha: 0.6), width: 0.8),
                            ),
                            child: const Text(
                              'SoundCloud',
                              style: TextStyle(
                                color: Color(0xFFFF7733),
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ] else if (track.source == 'spotify') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1DB954).withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFF1DB954).withValues(alpha: 0.6), width: 0.8),
                            ),
                            child: const Text(
                              'Spotify',
                              style: TextStyle(
                                color: Color(0xFF1ED760),
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF0000).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFFF3333).withValues(alpha: 0.5), width: 0.8),
                            ),
                            child: const Text(
                              'YouTube',
                              style: TextStyle(
                                color: Color(0xFFFF5555),
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            track.artist,
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    trailing: Text(
                      '${track.duration.inMinutes}:${(track.duration.inSeconds % 60).toString().padLeft(2, '0')}',
                      style: const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .play(track, queue: _results!),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
