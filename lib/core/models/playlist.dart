// ============================================================
// МОДЕЛЬ ПЛЕЙЛИСТА
// ============================================================

import 'track.dart';

class Playlist {
  final String id;
  final String userId;
  final String title;
  final String? description;
  final bool isSystem;
  final int trackCount;
  final List<String> previewThumbnails;
  final String? createdAt;

  const Playlist({
    required this.id,
    required this.userId,
    required this.title,
    this.description,
    this.isSystem = false,
    this.trackCount = 0,
    this.previewThumbnails = const [],
    this.createdAt,
  });

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final rawThumbs = json['preview_thumbnails'] as List?;
    final thumbs = rawThumbs != null
        ? rawThumbs.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    return Playlist(
      id: json['id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      title: json['title'] as String? ?? 'Без названия',
      description: json['description'] as String?,
      isSystem: json['is_system'] as bool? ?? false,
      trackCount: (json['track_count'] as num?)?.toInt() ?? 0,
      previewThumbnails: thumbs,
      createdAt: json['created_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'title': title,
        'description': description,
        'is_system': isSystem,
        'track_count': trackCount,
        'preview_thumbnails': previewThumbnails,
        'created_at': createdAt,
      };

  Playlist copyWith({
    String? id,
    String? userId,
    String? title,
    String? description,
    bool? isSystem,
    int? trackCount,
    List<String>? previewThumbnails,
    String? createdAt,
  }) {
    return Playlist(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      description: description ?? this.description,
      isSystem: isSystem ?? this.isSystem,
      trackCount: trackCount ?? this.trackCount,
      previewThumbnails: previewThumbnails ?? this.previewThumbnails,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class PlaylistDetail {
  final Playlist playlist;
  final List<Track> tracks;

  const PlaylistDetail({
    required this.playlist,
    required this.tracks,
  });

  factory PlaylistDetail.fromJson(Map<String, dynamic> json) {
    final playlist = Playlist.fromJson(json);
    final rawTracks = json['tracks'] as List? ?? [];
    final tracks = rawTracks
        .map((t) => Track.fromBackendJson(Map<String, dynamic>.from(t as Map)))
        .toList();

    return PlaylistDetail(
      playlist: playlist,
      tracks: tracks,
    );
  }
}
