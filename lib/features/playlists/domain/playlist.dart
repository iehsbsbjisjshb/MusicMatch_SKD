import 'package:flutter/material.dart';

import '../../../core/domain/track.dart';

class Playlist {
  final String id;
  final String name;
  final String description;
  final String coverColor;
  final List<Track> tracks;
  final String createdAt;
  final String updatedAt;

  const Playlist({
    required this.id,
    required this.name,
    this.description = '',
    this.coverColor = '#7C4DFF',
    this.tracks = const [],
    this.createdAt = '',
    this.updatedAt = '',
  });

  int get trackCount => tracks.length;

  Duration get totalDuration => tracks.fold(
        Duration.zero,
        (acc, t) => acc + t.duration,
      );

  Color get colorValue {
    final hex = coverColor.replaceAll('#', '').trim();
    if (hex.length == 6) {
      final parsed = int.tryParse('FF$hex', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return const Color(0xFF7C4DFF);
  }

  Playlist copyWith({
    String? id,
    String? name,
    String? description,
    String? coverColor,
    List<Track>? tracks,
    String? createdAt,
    String? updatedAt,
  }) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      coverColor: coverColor ?? this.coverColor,
      tracks: tracks ?? this.tracks,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final rawTracks = (json['tracks'] as List?) ?? [];
    return Playlist(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Без названия',
      description: json['description']?.toString() ?? '',
      coverColor: json['cover_color']?.toString() ?? '#7C4DFF',
      tracks: rawTracks
          .whereType<Map>()
          .map((m) => Track.fromBackendJson(Map<String, dynamic>.from(m)))
          .toList(),
      createdAt: json['created_at']?.toString() ?? '',
      updatedAt: json['updated_at']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'cover_color': coverColor,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}
