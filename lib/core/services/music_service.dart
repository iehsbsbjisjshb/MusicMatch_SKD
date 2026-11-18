// ============================================================
// МУЗЫКАЛЬНЫЙ СЕРВИС
// Взаимодействует с нашим Python-бэкендом (FastAPI)
// который использует ytmusicapi + MusicBrainz
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:just_audio/just_audio.dart';

import '../models/track.dart';
import '../models/playlist.dart';
import 'api_config.dart';
import 'auth_service.dart';

final musicServiceProvider = Provider<MusicService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final authUser = ref.watch(authUserProvider);
  return MusicService(backendUrl: baseUrl, token: authUser?.token);
});

class MusicService {
  final String backendUrl;
  final String? token;
  late final Dio _dio;

  MusicService({String? backendUrl, String? token})
      : backendUrl = backendUrl ?? ApiConfig.resolveBaseUrl(),
        token = (token != null && token.isNotEmpty)
            ? token
            : (Hive.isBoxOpen('user_prefs')
                ? Hive.box('user_prefs').get('token') as String?
                : null) {
    _dio = Dio(BaseOptions(
      baseUrl: this.backendUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      headers: {
        if (this.token != null && this.token!.isNotEmpty) 'Authorization': 'Bearer ${this.token}',
      },
    ));

    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (!options.headers.containsKey('Authorization')) {
          final t = this.token ??
              (Hive.isBoxOpen('user_prefs')
                  ? Hive.box('user_prefs').get('token') as String?
                  : null);
          if (t != null && t.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $t';
          }
        }
        return handler.next(options);
      },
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
  Future<List<Track>> search(String query) async {
    try {
      final response = await _dio.get(
        '/music/search',
        queryParameters: {'q': query, 'limit': 20},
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
  // Скачать трек на устройство
  // -----------------------------------------------------------
  Future<String> downloadTrack(Track track) async {
    final response = await _dio.get(
      '/music/download',
      queryParameters: {'video_id': track.youtubeId},
      options: Options(responseType: ResponseType.bytes),
    );
    final data = _parseMap(response.data);
    return data['file_path']?.toString() ?? '';
  }

  // -----------------------------------------------------------
  // Получить список плейлистов пользователя
  // -----------------------------------------------------------
  Future<List<Playlist>> getPlaylists() async {
    try {
      final response = await _dio.get('/playlists');
      final data = _parseMap(response.data);
      final rawList = data['playlists'] as List? ?? [];
      return rawList
          .map((item) => Playlist.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    } on DioException catch (e) {
      throw MusicException('Ошибка загрузки плейлистов: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Создать новый плейлист
  // -----------------------------------------------------------
  Future<Playlist> createPlaylist(String title, {String? description}) async {
    try {
      final response = await _dio.post(
        '/playlists',
        data: {'title': title, 'description': description ?? ''},
      );
      final data = _parseMap(response.data);
      return Playlist.fromJson(data);
    } on DioException catch (e) {
      throw MusicException('Ошибка создания плейлиста: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Удалить плейлист
  // -----------------------------------------------------------
  Future<void> deletePlaylist(String playlistId) async {
    try {
      await _dio.delete('/playlists/$playlistId');
    } on DioException catch (e) {
      throw MusicException('Ошибка удаления плейлиста: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Получить детальную информацию о плейлисте и треках в нем
  // -----------------------------------------------------------
  Future<PlaylistDetail> getPlaylistDetails(String playlistId) async {
    try {
      final response = await _dio.get('/playlists/$playlistId');
      final data = _parseMap(response.data);
      return PlaylistDetail.fromJson(data);
    } on DioException catch (e) {
      throw MusicException('Ошибка получения содержимого плейлиста: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Добавить трек в плейлист
  // -----------------------------------------------------------
  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    try {
      await _dio.post(
        '/playlists/$playlistId/tracks',
        data: {'track': track.toJson()},
      );
    } on DioException catch (e) {
      throw MusicException('Ошибка добавления трека в плейлист: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Удалить трек из плейлиста
  // -----------------------------------------------------------
  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    try {
      await _dio.delete('/playlists/$playlistId/tracks/$trackId');
    } on DioException catch (e) {
      throw MusicException('Ошибка удаления трека из плейлиста: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Лайкнуть / убрать лайк (синхронизация с «Понравившиеся треки»)
  // -----------------------------------------------------------
  Future<bool> toggleLike(Track track) async {
    try {
      final response = await _dio.post(
        '/music/like',
        data: {'track': track.toJson()},
      );
      final data = _parseMap(response.data);
      return data['is_liked'] as bool? ?? false;
    } on DioException catch (e) {
      throw MusicException('Ошибка обновления лайка: ${e.message}');
    }
  }

  // -----------------------------------------------------------
  // Получить набор понравившихся треков пользователя
  // -----------------------------------------------------------
  Future<Set<String>> getLikedTrackIds() async {
    try {
      final response = await _dio.get('/music/likes');
      final data = _parseMap(response.data);
      final rawList = data['liked_track_ids'] as List? ?? [];
      return rawList.map((e) => e.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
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
