// ============================================================
// ПРОВАЙДЕР ИДЕНТИФИКАТОРА ПОЛЬЗОВАТЕЛЯ
// Синхронизирован с авторизацией и Hive
// ============================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../services/auth_service.dart';

/// Возвращает ID текущего авторизованного пользователя
final myUserIdProvider = Provider<String>((ref) {
  final authUser = ref.watch(authUserProvider);
  if (authUser != null && authUser.userId.isNotEmpty) {
    return authUser.userId;
  }
  final box = Hive.box('user_prefs');
  final savedId = box.get('user_id') as String? ?? box.get('my_user_id') as String?;
  if (savedId != null && savedId.isNotEmpty) {
    return savedId;
  }
  final newId = const Uuid().v4();
  box.put('my_user_id', newId);
  return newId;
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
