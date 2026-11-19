// ============================================================
// ПРОВАЙДЕР ИДЕНТИФИКАТОРА ПОЛЬЗОВАТЕЛЯ
// Синхронизирован с авторизацией и Hive
// ============================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../services/auth_service.dart';

/// Возвращает ID текущего авторизованного пользователя
final myUserIdProvider = Provider<String>((ref) {
  final authUser = ref.watch(authUserProvider);
  if (authUser != null && authUser.userId.isNotEmpty) {
    return authUser.userId;
  }
  final box = Hive.box('user_prefs');
  final token = box.get('token') as String?;
  if (token == null || token.isEmpty) {
    return '';
  }
  final savedId = box.get('user_id') as String? ?? box.get('my_user_id') as String?;
  return savedId ?? '';
});

/// Отображаемое имя пользователя
final myUserNameProvider = Provider<String>((ref) {
  final authUser = ref.watch(authUserProvider);
  if (authUser != null && authUser.username.isNotEmpty) {
    return authUser.username;
  }
  final box = Hive.box('user_prefs');
  return box.get('username') as String? ??
      box.get('my_display_name', defaultValue: 'Я') as String;
});
