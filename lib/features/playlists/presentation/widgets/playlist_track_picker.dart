part of '../playlists_screen.dart';

class _PlaylistTrackAddPicker extends ConsumerStatefulWidget {
  final String playlistId;

  const _PlaylistTrackAddPicker({required this.playlistId});

  @override
  ConsumerState<_PlaylistTrackAddPicker> createState() =>
      _PlaylistTrackAddPickerState();
}

class _PlaylistTrackAddPickerState
    extends ConsumerState<_PlaylistTrackAddPicker> {
  final _ctrl = TextEditingController();
  List<Track> _results = [];
  bool _loading = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final list = await ref.read(musicServiceProvider).search(trimmed);
      if (mounted) setState(() { _results = list; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final liked = ref.watch(likedTracksProvider).tracks;
    final playlists = ref.watch(playlistsProvider).playlists;
    final currentPl = playlists.where((p) => p.id == widget.playlistId).firstOrNull;
    final existingIds = (currentPl?.tracks ?? []).map((t) => t.id).toSet();
    final shown = _results.isNotEmpty ? _results : liked;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.68,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Добавить треки в плейлист',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Поиск треков по названию или артисту...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search, color: Colors.white54),
                  filled: true,
                  isDense: true,
                  fillColor: Colors.white.withValues(alpha: 0.08),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
              ),
              const SizedBox(height: 10),
              Text(
                _results.isNotEmpty ? 'Результаты поиска' : 'Из любимых треков',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : shown.isEmpty
                        ? const Center(
                            child: Text(
                              'Введите запрос в поиск выше, чтобы найти треки',
                              style: TextStyle(color: Colors.white38),
                            ),
                          )
                        : ListView.builder(
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final track = shown[i];
                              final added = existingIds.contains(track.id);
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: _trackArt(track),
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
                                trailing: IconButton(
                                  icon: Icon(
                                    added ? Icons.check_circle : Icons.add_circle_outline,
                                    color: added
                                        ? const Color(0xFF00E676)
                                        : const Color(0xFF00E5FF),
                                  ),
                                  onPressed: added
                                      ? null
                                      : () => ref
                                          .read(playlistsProvider.notifier)
                                          .addTrack(widget.playlistId, track),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
