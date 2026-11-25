import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'api_config.dart';

/// Доступные жанры для первичного выбора и настройки рекомендаций.
const preferredGenreOptions = <String>[
  '🔥 Фонк',
  '🎸 Инди-рок',
  '⚡ Электроника',
  '🎤 Хип-хоп',
  '🖤 Пост-панк',
  '🎷 Джаз',
  '✨ K-Pop',
  '🤘 Метал',
  '🌊 Lo-Fi',
  '🎧 Техно',
  '🎹 Классика',
  '🌸 Поп',
  '💿 R&B',
  '🌌 Synthwave',
  '🥁 Drum & Bass',
  '🎵 Русский рэп',
  '🪕 Альтернатива',
];

/// Популярные исполнители для быстрого выбора на экране предпочтений.
const preferredArtistSuggestions = <String>[
  'The Weeknd',
  'Daft Punk',
  'Arctic Monkeys',
  'Miyagi',
  'Billie Eilish',
  'Кино',
  'Kanye West',
  'Radiohead',
  'Dua Lipa',
  'Linkin Park',
  'Pharaoh',
  'Imagine Dragons',
];

/// Удаляет ведущие эмодзи/символы из названия жанра для поисковых запросов.
String stripGenreDecorations(String raw) {
  final trimmed = raw.trim();
  final match = RegExp(r'[\p{L}\p{N}].*$', unicode: true).firstMatch(trimmed);
  return (match?.group(0) ?? trimmed).trim();
}

/// Формирует до 3–4 разнообразных поисковых запросов по жанрам и исполнителям.
List<String> buildClientRecommendationQueries(
  List<String> genres,
  List<String> artists,
) {
  final seen = <String>{};
  final queries = <String>[];

  void addUnique(String q) {
    final trimmed = q.trim();
    if (trimmed.isEmpty || queries.length >= 4) return;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) {
      queries.add(trimmed);
    }
  }

  for (final a in artists.take(2)) {
    addUnique(a);
  }
  for (final g in genres.take(2)) {
    final clean = stripGenreDecorations(g);
    if (clean.isNotEmpty) {
      addUnique('$clean музыка');
    }
  }
  return queries;
}

/// Максимальное количество выбранных жанров и исполнителей (синхронно с бэкендом).
const maxPreferredGenres = 20;
const maxPreferredArtists = 20;

/// Удаляет лишние пробелы и дубликаты (без учёта регистра), ограничивая размер списка.
List<String> sanitizePreferenceList(List<String> items, {int maxCount = 20}) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in items) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) {
      out.add(trimmed);
      if (out.length >= maxCount) break;
    }
  }
  return out;
}

/// Сохранённые музыкальные предпочтения пользователя.
class UserMusicPreferences {
  final List<String> genres;
  final List<String> artists;
  final bool onboarded;
  final bool syncedWithServer;

  const UserMusicPreferences({
    this.genres = const [],
    this.artists = const [],
    this.onboarded = false,
    this.syncedWithServer = true,
  });

  bool get isEmpty => genres.isEmpty && artists.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

/// Указывает роутеру, нужно ли после входа/регистрации показать выбор вкусов.
final needsTasteOnboardingProvider = StateProvider<bool>((ref) => false);

/// Ревизия сохранённых вкусов — инкрементируется при каждом сохранении,
/// чтобы Главная и Профиль мгновенно обновлялись синхронно.
final musicPreferencesRevisionProvider = StateProvider<int>((ref) => 0);

final musicPreferencesServiceProvider = Provider<MusicPreferencesService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return MusicPreferencesService(baseUrl: baseUrl);
});

/// Сервис хранения и синхронизации музыкальных предпочтений пользователя.
class MusicPreferencesService {
  final String baseUrl;
  late final Dio _dio;

  MusicPreferencesService({String? baseUrl})
      : baseUrl = baseUrl ?? ApiConfig.resolveBaseUrl() {
    _dio = Dio(
      BaseOptions(
        baseUrl: this.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
  }

  String _genresKey(String userId) => 'preferred_genres_$userId';
  String _artistsKey(String userId) => 'preferred_artists_$userId';
  String _onboardedKey(String userId) => 'taste_onboarded_$userId';

  UserMusicPreferences loadLocal(String userId) {
    if (userId.isEmpty || !Hive.isBoxOpen('user_prefs')) {
      return const UserMusicPreferences();
    }
    final box = Hive.box('user_prefs');
    final genres = (box.get(_genresKey(userId)) as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final artists = (box.get(_artistsKey(userId)) as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final onboarded = box.get(_onboardedKey(userId), defaultValue: false) as bool;
    return UserMusicPreferences(
      genres: genres,
      artists: artists,
      onboarded: onboarded || genres.isNotEmpty || artists.isNotEmpty,
    );
  }

  void saveLocal(String userId, UserMusicPreferences prefs) {
    if (userId.isEmpty || !Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    box.put(_genresKey(userId), prefs.genres);
    box.put(_artistsKey(userId), prefs.artists);
    box.put(_onboardedKey(userId), prefs.onboarded);
  }

  /// Загружает предпочтения с сервера (с fallback на /matching/profile и Hive).
  Future<UserMusicPreferences> fetchPreferences({
    required String userId,
    required String token,
  }) async {
    final local = loadLocal(userId);
    if (userId.isEmpty || token.isEmpty) return local;

    try {
      final resp = await _dio.get(
        '/music/preferences',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : <String, dynamic>{};
      final genres = sanitizePreferenceList(
        (data['genres'] as List?)?.map((e) => e.toString()).toList() ??
            const <String>[],
        maxCount: maxPreferredGenres,
      );
      final artists = sanitizePreferenceList(
        (data['artists'] as List?)?.map((e) => e.toString()).toList() ??
            const <String>[],
        maxCount: maxPreferredArtists,
      );
      final hasPrefs = genres.isNotEmpty || artists.isNotEmpty;
      final merged = UserMusicPreferences(
        genres: hasPrefs ? genres : (local.isNotEmpty ? local.genres : const []),
        artists:
            hasPrefs ? artists : (local.isNotEmpty ? local.artists : const []),
        onboarded: local.onboarded || hasPrefs,
        syncedWithServer: true,
      );
      if (hasPrefs) {
        saveLocal(userId, merged);
      }
      return merged;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return _fetchFromMatchingProfileFallback(userId, token, local);
      }
      return local;
    } catch (_) {
      return local;
    }
  }

  Future<UserMusicPreferences> _fetchFromMatchingProfileFallback(
    String userId,
    String token,
    UserMusicPreferences local,
  ) async {
    try {
      final resp = await _dio.get(
        '/matching/profile',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final data = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : <String, dynamic>{};
      final genres = (data['genres'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
      final artists = (data['artists'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
      final hasPrefs = genres.isNotEmpty || artists.isNotEmpty;
      final merged = UserMusicPreferences(
        genres: hasPrefs ? genres : local.genres,
        artists: hasPrefs ? artists : local.artists,
        onboarded: local.onboarded || hasPrefs,
      );
      if (hasPrefs) saveLocal(userId, merged);
      return merged;
    } catch (_) {
      return local;
    }
  }

  /// Проверяет, нужно ли показать экран выбора вкусов после входа.
  Future<bool> needsOnboarding({
    required String userId,
    required String token,
  }) async {
    final local = loadLocal(userId);
    if (local.onboarded || local.isNotEmpty) return false;
    final remote = await fetchPreferences(userId: userId, token: token);
    return !remote.onboarded && remote.isEmpty;
  }

  /// Сохраняет выбранные жанры и исполнителей локально и на сервере.
  Future<UserMusicPreferences> savePreferences({
    required String userId,
    required String token,
    required List<String> genres,
    required List<String> artists,
  }) async {
    final cleanGenres = sanitizePreferenceList(
      genres,
      maxCount: maxPreferredGenres,
    );
    final cleanArtists = sanitizePreferenceList(
      artists,
      maxCount: maxPreferredArtists,
    );

    var synced = token.isEmpty;
    if (token.isNotEmpty) {
      try {
        final resp = await _dio.post(
          '/music/preferences',
          data: {'genres': cleanGenres, 'artists': cleanArtists},
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
        synced = (resp.statusCode ?? 0) >= 200 && (resp.statusCode ?? 0) < 300;
      } on DioException catch (e) {
        if (e.response?.statusCode == 404 &&
            (cleanArtists.isNotEmpty || cleanGenres.isNotEmpty)) {
          synced = await _saveViaMatchingFallback(
            token,
            cleanGenres,
            cleanArtists,
          );
        } else {
          synced = false;
        }
      } catch (_) {
        synced = false;
      }
    }

    final prefs = UserMusicPreferences(
      genres: cleanGenres,
      artists: cleanArtists,
      onboarded: true,
      syncedWithServer: synced,
    );
    saveLocal(userId, prefs);
    return prefs;
  }

  Future<bool> _saveViaMatchingFallback(
    String token,
    List<String> genres,
    List<String> artists,
  ) async {
    try {
      final list = artists.isNotEmpty ? artists.take(5).toList() : <String>[''];
      for (var i = 0; i < list.length; i++) {
        await _dio.post(
          '/matching/listen',
          data: {
            'artist': list[i],
            if (i == 0 && genres.isNotEmpty) 'genres': genres,
          },
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void markSkipped(String userId) {
    final current = loadLocal(userId);
    saveLocal(
      userId,
      UserMusicPreferences(
        genres: current.genres,
        artists: current.artists,
        onboarded: true,
      ),
    );
  }
}
