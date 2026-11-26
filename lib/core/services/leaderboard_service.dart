import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_config.dart';

class LeaderboardEntry {
  final int rank;
  final String userId;
  final String username;
  final String displayName;
  final String avatarUrl;
  final int bannerGrad;
  final int listeningSeconds;
  final String topGenre;
  final bool isMe;

  const LeaderboardEntry({
    required this.rank,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.bannerGrad,
    required this.listeningSeconds,
    required this.topGenre,
    required this.isMe,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> json) {
    return LeaderboardEntry(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      userId: (json['user_id'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      displayName: (json['display_name'] as String?) ?? '',
      avatarUrl: (json['avatar_url'] as String?) ?? '',
      bannerGrad: (json['banner_grad'] as num?)?.toInt() ?? 0,
      listeningSeconds: (json['listening_seconds'] as num?)?.toInt() ?? 0,
      topGenre: (json['top_genre'] as String?) ?? '',
      isMe: json['is_me'] == true,
    );
  }

  String get visibleName => displayName.trim().isNotEmpty ? displayName.trim() : username;

  static String formatListeningTime(int totalSeconds) {
    if (totalSeconds <= 0) return '0 мин';
    final totalMinutes = totalSeconds ~/ 60;
    if (totalMinutes < 1) return '< 1 мин';
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours == 0) return '$mins мин';
    if (mins == 0) return '$hours ч';
    return '$hours ч $mins мин';
  }
}

class LeaderboardData {
  final String period;
  final List<LeaderboardEntry> entries;
  final LeaderboardEntry? me;
  final int nextRankGapSeconds;
  final int totalListeners;

  const LeaderboardData({
    required this.period,
    required this.entries,
    required this.me,
    required this.nextRankGapSeconds,
    required this.totalListeners,
  });
}

final leaderboardServiceProvider = Provider<LeaderboardService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return LeaderboardService(baseUrl: baseUrl);
});

class LeaderboardService {
  final Dio _dio;

  LeaderboardService({String? baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? ApiConfig.resolveBaseUrl(),
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );

  Future<void> reportListeningTime({
    required int seconds,
    required String token,
  }) async {
    if (seconds <= 0 || token.isEmpty) return;
    try {
      await _dio.post(
        '/music/listening-time',
        data: {'seconds': seconds},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
    } catch (_) {
      // Тихо игнорируем сетевые сбои при фоновом учёте времени
    }
  }

  Future<LeaderboardData> fetchLeaderboard({
    String period = 'all',
    String? token,
    int limit = 50,
  }) async {
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final resp = await _dio.get(
      '/music/leaderboard',
      queryParameters: {'period': period, 'limit': limit},
      options: Options(headers: headers),
    );
    final data = resp.data as Map<String, dynamic>;
    final rawEntries = (data['entries'] as List<dynamic>? ?? const []);
    final entries = rawEntries
        .whereType<Map<String, dynamic>>()
        .map(LeaderboardEntry.fromJson)
        .toList();
    final meRaw = data['me'];
    final me = meRaw is Map<String, dynamic>
        ? LeaderboardEntry.fromJson(meRaw)
        : null;
    return LeaderboardData(
      period: (data['period'] as String?) ?? period,
      entries: entries,
      me: me,
      nextRankGapSeconds: (data['next_rank_gap_seconds'] as num?)?.toInt() ?? 0,
      totalListeners: (data['total_listeners'] as num?)?.toInt() ?? entries.length,
    );
  }
}
