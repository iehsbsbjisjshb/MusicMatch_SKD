// ============================================================
// МУЗЫКАЛЬНЫЙ СЕРВИС
// Взаимодействует с нашим Python-бэкендом (FastAPI)
// который использует ytmusicapi + MusicBrainz
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../domain/track.dart';
import 'api_config.dart';

final musicServiceProvider = Provider<MusicService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return MusicService(backendUrl: baseUrl);
});

class MusicService {
  final String backendUrl;
  late final Dio _dio;

  MusicService({String? backendUrl}) : backendUrl = backendUrl ?? ApiConfig.resolveBaseUrl() {
    _dio = Dio(BaseOptions(
      baseUrl: this.backendUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ));
  }

  Map<String, dynamic> _parseMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = json.decode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return {};
  }

  // -----------------------------------------------------------
  // Поиск треков через YouTube Music (без ключей!)
  // Бэкенд использует ytmusicapi — анонимный доступ
  // -----------------------------------------------------------
  Future<List<Track>> search(
    String query, {
    String source = 'all',
    int? minDurationSeconds,
    int? maxDurationSeconds,
    String sort = 'relevance',
  }) async {
    try {
      final params = <String, dynamic>{
        'q': query,
        'limit': 25,
        if (source != 'all') 'source': source,
        if (minDurationSeconds != null && minDurationSeconds > 0) 'min_dur': minDurationSeconds,
        if (maxDurationSeconds != null && maxDurationSeconds > 0) 'max_dur': maxDurationSeconds,
        if (sort != 'relevance') 'sort': sort,
      };
      final response = await _dio.get(
        '/music/search',
        queryParameters: params,
      );
      final data = _parseMap(response.data);
      final results = (data['results'] as List?) ?? [];
      return results.map((r) => Track.fromBackendJson(r)).toList();
    } on DioException catch (e) {
      throw MusicException('Ошибка поиска: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Получение URL для стриминга трека (прокси через наш сервер — без CORS!)
  // -----------------------------------------------------------
  Future<String> getStreamUrl(String youtubeId) async {
    final response = await _dio.get(
      '/music/stream-url',
      queryParameters: {'video_id': youtubeId},
    );
    final data = _parseMap(response.data);
    return data['url']?.toString() ?? '';
  }

  // -----------------------------------------------------------
  // Прокси-URL для прямого воспроизведения (решает CORS в браузере!)
  // Используй этот метод вместо getStreamUrl для just_audio
  // -----------------------------------------------------------
  String getStreamProxyUrl(String youtubeId) {
    return '$backendUrl/music/stream/$youtubeId';
  }

  // -----------------------------------------------------------
  // Предварительный прогрев потока трека на бэкенде (для мгновенного старта)
  // -----------------------------------------------------------
  void prewarm(String youtubeId) {
    if (youtubeId.trim().isEmpty) return;
    _dio.get('/music/prewarm', queryParameters: {'video_id': youtubeId}).catchError((_) {
      // Игнорируем сетевые ошибки фонового прогрева
      return Response(requestOptions: RequestOptions(path: ''));
    });
  }

  // -----------------------------------------------------------
  // Рекомендации на главной странице (с фильтром по стримингу)
  // -----------------------------------------------------------
  Future<List<Track>> getRecommendations({String? source}) async {
    final response = await _dio.get(
      '/music/recommendations',
      queryParameters: source != null && source.isNotEmpty && source != 'all' ? {'source': source} : null,
    );
    final data = _parseMap(response.data);
    final results = (data['tracks'] as List?) ?? [];
    return results.map((r) => Track.fromBackendJson(r)).toList();
  }

  // -----------------------------------------------------------
  // Трендовые треки (с фильтром по стримингу)
  // -----------------------------------------------------------
  Future<List<Track>> getTrending({String? source}) async {
    final response = await _dio.get(
      '/music/trending',
      queryParameters: source != null && source.isNotEmpty && source != 'all' ? {'source': source} : null,
    );
    final data = _parseMap(response.data);
    final results = (data['tracks'] as List?) ?? [];
    return results.map((r) => Track.fromBackendJson(r)).toList();
  }

  // -----------------------------------------------------------
  // Вирусные треки SoundCloud (фонк, ремиксы, андеграунд)
  // -----------------------------------------------------------
  Future<List<Track>> getSoundCloudViral() async {
    final response = await _dio.get('/music/soundcloud-viral');
    final data = _parseMap(response.data);
    final results = (data['tracks'] as List?) ?? [];
    return results.map((r) => Track.fromBackendJson(r)).toList();
  }

  // -----------------------------------------------------------
  // Метаданные из MusicBrainz — без регистрации!
  // Лимит: 1 запрос/сек
  // -----------------------------------------------------------
  Future<Map<String, dynamic>?> getMusicBrainzMetadata({
    required String artist,
    required String title,
  }) async {
    try {
      final response = await _dio.get(
        '/music/metadata',
        queryParameters: {'artist': artist, 'title': title},
      );
      final data = _parseMap(response.data);
      return data.isNotEmpty ? data : null;
    } catch (_) {
      return null; // Метаданные опциональны
    }
  }

  // -----------------------------------------------------------
  // Автоматическое обновление музыкального профиля для знакомств
  // -----------------------------------------------------------
  void reportListen({
    required String artist,
    List<String> genres = const [],
    required String token,
  }) {
    if (token.isEmpty || artist.trim().isEmpty) return;
    _dio
        .post(
          '/matching/listen',
          data: {'artist': artist, 'genres': genres},
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        )
        .catchError((_) => Response(requestOptions: RequestOptions(path: '')));
  }
}

// Источник аудио для just_audio
class StreamUrlAudioSource extends StreamAudioSource {
  final String trackId;
  final MusicService _musicService;
  String? _cachedUrl;

  StreamUrlAudioSource(this.trackId, this._musicService);

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    _cachedUrl ??= await _musicService.getStreamUrl(trackId);

    final response = await Dio().get<ResponseBody>(
      _cachedUrl!,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          if (start != null) 'Range': 'bytes=$start-${end ?? ''}',
        },
      ),
    );

    return StreamAudioResponse(
      sourceLength: null,
      contentLength: null,
      offset: start ?? 0,
      stream: response.data!.stream,
      contentType: 'audio/mpeg',
    );
  }
}

class MusicException implements Exception {
  final String message;
  const MusicException(this.message);

  @override
  String toString() => 'MusicException: $message';
}
