import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/services/auth_service.dart';

const maxSearchHistoryItems = 15;

final searchHistoryProvider =
    StateNotifierProvider<SearchHistoryNotifier, List<String>>((ref) {
  final userId = ref.watch(authUserProvider)?.userId ?? '';
  return SearchHistoryNotifier(userId: userId);
});

/// Управляет историей поисковых запросов пользователя с сохранением в Hive.
class SearchHistoryNotifier extends StateNotifier<List<String>> {
  final String userId;

  SearchHistoryNotifier({this.userId = ''}) : super(const []) {
    _load();
  }

  String get _storageKey =>
      userId.isNotEmpty ? 'search_history_$userId' : 'search_history_anon';

  void _load() {
    if (!Hive.isBoxOpen('user_prefs')) return;
    final raw = Hive.box('user_prefs').get(_storageKey);
    if (raw is List) {
      state = raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .take(maxSearchHistoryItems)
          .toList();
    }
  }

  void _persist() {
    if (!Hive.isBoxOpen('user_prefs')) return;
    final box = Hive.box('user_prefs');
    if (state.isEmpty) {
      box.delete(_storageKey);
    } else {
      box.put(_storageKey, state);
    }
  }

  /// Добавляет запрос в начало истории (без дубликатов, с лимитом элементов).
  void addQuery(String rawQuery) {
    final cleaned = rawQuery.trim();
    if (cleaned.isEmpty) return;

    final lower = cleaned.toLowerCase();
    final updated = <String>[
      cleaned,
      ...state.where((item) => item.toLowerCase() != lower),
    ];
    if (updated.length > maxSearchHistoryItems) {
      updated.removeRange(maxSearchHistoryItems, updated.length);
    }
    state = updated;
    _persist();
  }

  /// Удаляет один запрос из истории поиска.
  void removeQuery(String query) {
    final lower = query.trim().toLowerCase();
    final updated = state.where((item) => item.toLowerCase() != lower).toList();
    if (updated.length == state.length) return;
    state = updated;
    _persist();
  }

  /// Полностью очищает историю поиска.
  void clearAll() {
    if (state.isEmpty) return;
    state = const [];
    _persist();
  }
}
