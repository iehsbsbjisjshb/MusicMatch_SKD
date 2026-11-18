// ============================================================
// МОДЕЛЬ ТРЕКА
// Содержит данные из YouTube Music + MusicBrainz метаданные
// ============================================================

class Track {
  final String id;
  final String title;
  final String artist;
  final String? album;
  final String? thumbnailUrl;
  final Duration duration;
  final String? youtubeId; // ID видео на YouTube для стриминга
  final String? musicBrainzId; // MBID для получения доп. метаданных
  final List<String> genres;
  final bool isLiked;
  final String source; // 'youtube' или 'soundcloud'

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album,
    this.thumbnailUrl,
    required this.duration,
    this.youtubeId,
    this.musicBrainzId,
    this.genres = const [],
    this.isLiked = false,
    this.source = 'youtube',
  });

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? thumbnailUrl,
    Duration? duration,
    String? youtubeId,
    String? musicBrainzId,
    List<String>? genres,
    bool? isLiked,
    String? source,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
      youtubeId: youtubeId ?? this.youtubeId,
      musicBrainzId: musicBrainzId ?? this.musicBrainzId,
      genres: genres ?? this.genres,
      isLiked: isLiked ?? this.isLiked,
      source: source ?? this.source,
    );
  }

  /// Парсинг из ответа YouTube Music API / SoundCloud / Playlists (через наш бэкенд)
  factory Track.fromBackendJson(Map<String, dynamic> json) {
    // В плейлистах track_id содержит реальный аудио ID (напр. YouTube ID или SoundCloud urn),
    // а json['id'] может быть UUID записи в таблице playlist_tracks.
    final trackIdCandidate = (json['track_id'] as String?)?.trim();
    final videoIdCandidate = (json['videoId'] as String?)?.trim() ?? (json['youtube_id'] as String?)?.trim();
    final idCandidate = (json['id'] as String?)?.trim();

    String rawId;
    if (trackIdCandidate != null && trackIdCandidate.isNotEmpty) {
      rawId = trackIdCandidate;
    } else if (videoIdCandidate != null && videoIdCandidate.isNotEmpty) {
      rawId = videoIdCandidate;
    } else {
      rawId = idCandidate ?? '';
    }

    final youtubeId = (videoIdCandidate != null && videoIdCandidate.isNotEmpty)
        ? videoIdCandidate
        : rawId;

    final rawSource = json['source'] as String?;
    final source = rawSource ?? (rawId.startsWith('sc_') ? 'soundcloud' : 'youtube');

    final title = (json['title'] ?? json['track_title']) as String? ?? 'Unknown Track';
    final artist = (json['artists'] as List?)
            ?.map((a) => a['name'] as String)
            .join(', ') ??
        json['artist'] as String? ??
        'Unknown Artist';

    final album = json['album'] is Map
        ? json['album']['name'] as String?
        : json['album'] as String?;

    final thumb = (json['thumbnails'] as List?)?.last['url'] as String? ??
        json['thumbnailUrl'] as String? ??
        json['thumbnail_url'] as String?;

    final isLiked = json['is_liked'] as bool? ?? json['isLiked'] as bool? ?? false;

    return Track(
      id: rawId,
      title: title,
      artist: artist,
      album: album,
      thumbnailUrl: thumb,
      duration: Duration(
        seconds: int.tryParse(json['duration_seconds']?.toString() ?? json['duration']?.toString() ?? '0') ?? 0,
      ),
      youtubeId: youtubeId,
      musicBrainzId: json['mbid'] as String?,
      genres: (json['genres'] as List?)?.cast<String>() ?? [],
      isLiked: isLiked,
      source: source,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'videoId': (youtubeId != null && youtubeId!.isNotEmpty) ? youtubeId : id,
        'youtube_id': (youtubeId != null && youtubeId!.isNotEmpty) ? youtubeId : id,
        'title': title,
        'artist': artist,
        'album': album,
        'thumbnailUrl': thumbnailUrl,
        'thumbnail_url': thumbnailUrl,
        'duration': duration.inSeconds,
        'duration_seconds': duration.inSeconds,
        'youtubeId': (youtubeId != null && youtubeId!.isNotEmpty) ? youtubeId : id,
        'musicBrainzId': musicBrainzId,
        'genres': genres,
        'isLiked': isLiked,
        'source': source,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Track && other.id == id);

  @override
  int get hashCode => id.hashCode;
}
