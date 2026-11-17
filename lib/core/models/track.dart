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
    );
  }

  /// Парсинг из ответа YouTube Music API (через наш бэкенд)
  factory Track.fromBackendJson(Map<String, dynamic> json) {
    return Track(
      id: json['id'] as String,
      title: json['title'] as String,
      artist: (json['artists'] as List?)
              ?.map((a) => a['name'] as String)
              .join(', ') ??
          json['artist'] as String? ??
          'Unknown',
      album: json['album']?['name'] as String?,
      thumbnailUrl: (json['thumbnails'] as List?)?.last['url'] as String?,
      duration: Duration(
        seconds: int.tryParse(json['duration_seconds']?.toString() ?? '0') ?? 0,
      ),
      youtubeId: json['videoId'] as String?,
      musicBrainzId: json['mbid'] as String?,
      genres: (json['genres'] as List?)?.cast<String>() ?? [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'thumbnailUrl': thumbnailUrl,
        'duration': duration.inSeconds,
        'youtubeId': youtubeId,
        'musicBrainzId': musicBrainzId,
        'genres': genres,
        'isLiked': isLiked,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Track && other.id == id);

  @override
  int get hashCode => id.hashCode;
}
