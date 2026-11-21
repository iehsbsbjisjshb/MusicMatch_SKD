part of '../chat_rich_widgets.dart';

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
