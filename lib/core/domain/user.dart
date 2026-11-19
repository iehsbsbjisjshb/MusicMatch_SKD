// ============================================================
// МОДЕЛЬ ПОЛЬЗОВАТЕЛЯ
// ============================================================

import 'track.dart';

class UserProfile {
  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String? bio;
  final int age;
  final String? gender;
  final String? city;
  final String? goal;
  final List<String> favoriteGenres;
  final List<String> favoriteArtists;
  final List<String> photos;
  final List<Track> recentTracks;
  final String? publicKey; // Публичный ключ для E2E шифрования
  final double? matchScore; // Схожесть музыкальных вкусов (0.0 - 1.0)
  final bool hasProfile;

  const UserProfile({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.bio,
    this.age = 18,
    this.gender,
    this.city,
    this.goal,
    this.favoriteGenres = const [],
    this.favoriteArtists = const [],
    this.photos = const [],
    this.recentTracks = const [],
    this.publicKey,
    this.matchScore,
    this.hasProfile = true,
  });

  String get effectiveName =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : username;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      displayName: json['display_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      bio: json['bio'] as String?,
      age: json['age'] as int? ?? 18,
      gender: json['gender'] as String?,
      city: json['city'] as String?,
      goal: json['goal'] as String?,
      favoriteGenres: (json['favorite_genres'] as List?)?.cast<String>() ??
          (json['genres'] as List?)?.cast<String>() ??
          [],
      favoriteArtists: (json['artists'] as List?)?.cast<String>() ?? [],
      photos: (json['photos'] as List?)?.cast<String>() ?? [],
      publicKey: json['public_key'] as String?,
      matchScore: (json['match_score'] as num?)?.toDouble(),
      hasProfile: json['has_profile'] as bool? ?? true,
    );
  }
}

// ============================================================
// МОДЕЛЬ СОВПАДЕНИЯ (MATCH)
// ============================================================

class MatchProfile {
  final UserProfile user;
  final List<String> commonGenres; // Общие жанры
  final List<String> commonArtists; // Общие исполнители
  final double score; // Процент совпадения

  const MatchProfile({
    required this.user,
    required this.commonGenres,
    required this.commonArtists,
    required this.score,
  });

  factory MatchProfile.fromJson(Map<String, dynamic> json) {
    return MatchProfile(
      user: UserProfile.fromJson(json['user'] as Map<String, dynamic>),
      commonGenres: (json['common_genres'] as List?)?.cast<String>() ?? [],
      commonArtists: (json['common_artists'] as List?)?.cast<String>() ?? [],
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
    );
  }

  String get scorePercent => '${(score * 100).round()}%';
}

// ============================================================
// МОДЕЛЬ ЧАТА
// ============================================================

class ChatMessage {
  final String id;
  final String senderId;
  final String content; // Уже РАСШИФРОВАННЫЙ текст
  final DateTime timestamp;
  final MessageStatus status;

  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.content,
    required this.timestamp,
    this.status = MessageStatus.sent,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'senderId': senderId,
    'content': content,
    'timestamp': timestamp.toIso8601String(),
    'status': status.name,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String? ?? '',
    senderId: json['senderId'] as String? ?? '',
    content: json['content'] as String? ?? '',
    timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ?? DateTime.now(),
    status: MessageStatus.values.firstWhere(
      (e) => e.name == json['status'],
      orElse: () => MessageStatus.delivered,
    ),
  );
}

enum MessageStatus { sending, sent, delivered, read, failed }

class ChatConversation {
  final String id;
  final UserProfile otherUser;
  final ChatMessage? lastMessage;
  final int unreadCount;
  final bool isE2EEnabled;

  const ChatConversation({
    required this.id,
    required this.otherUser,
    this.lastMessage,
    this.unreadCount = 0,
    this.isE2EEnabled = true,
  });
}
