// ============================================================
// СЕРВИС АВТОРИЗАЦИИ — взаимодействие с /auth API
// ============================================================

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'api_config.dart';

final authServiceProvider = Provider<AuthService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return AuthService(baseUrl: baseUrl);
});

class AuthUser {
  final String userId;
  final String username;
  final String email;
  final String token;

  const AuthUser({
    required this.userId,
    required this.username,
    required this.email,
    required this.token,
  });
}

class AuthService {
  final String baseUrl;
  late final Dio _dio;

  AuthService({String? baseUrl}) : baseUrl = baseUrl ?? ApiConfig.resolveBaseUrl() {
    _dio = Dio(BaseOptions(baseUrl: this.baseUrl, connectTimeout: const Duration(seconds: 10)));
  }

  Future<AuthUser> register({
    required String email,
    required String username,
    required String password,
  }) async {
    final resp = await _dio.post('/auth/register', data: {
      'email': email,
      'username': username,
      'password': password,
    });
    return _save(resp.data);
  }

  Future<AuthUser> login({required String email, required String password}) async {
    final resp = await _dio.post('/auth/login', data: {
      'email': email,
      'password': password,
    });
    return _save(resp.data);
  }

  void logout() {
    final box = Hive.box('user_prefs');
    box.deleteAll(['token', 'user_id', 'username', 'email']);
  }

  AuthUser? getSaved() {
    final box = Hive.box('user_prefs');
    final token = box.get('token') as String?;
    if (token == null) return null;
    return AuthUser(
      token: token,
      userId: box.get('user_id') as String? ?? '',
      username: box.get('username') as String? ?? '',
      email: box.get('email') as String? ?? '',
    );
  }

  AuthUser _save(Map data) {
    final box = Hive.box('user_prefs');
    box.put('token', data['access_token']);
    box.put('user_id', data['user_id']);
    box.put('username', data['username']);
    box.put('email', data['email']);
    // Сохраняем user_id как my_user_id для WebSocket чата
    box.put('my_user_id', data['user_id']);
    return AuthUser(
      token: data['access_token'] as String,
      userId: data['user_id'] as String,
      username: data['username'] as String,
      email: data['email'] as String,
    );
  }
}

// Провайдер текущего авторизованного пользователя
final authUserProvider = StateProvider<AuthUser?>((ref) {
  return ref.read(authServiceProvider).getSaved();
});
