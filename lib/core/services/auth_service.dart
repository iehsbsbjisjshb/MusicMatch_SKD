// ============================================================
// СЕРВИС АВТОРИЗАЦИИ — взаимодействие с /auth API
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'api_config.dart';
import 'e2e_service.dart';

final authServiceProvider = Provider<AuthService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return AuthService(baseUrl: baseUrl);
});

class AuthUser {
  final String userId;
  final String username;
  final String email;
  final String token;
  final String displayName;
  final String avatarUrl;
  final String bio;

  const AuthUser({
    required this.userId,
    required this.username,
    required this.email,
    required this.token,
    this.displayName = '',
    this.avatarUrl = '',
    this.bio = '',
  });

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;

  AuthUser copyWith({
    String? userId,
    String? username,
    String? email,
    String? token,
    String? displayName,
    String? avatarUrl,
    String? bio,
  }) {
    return AuthUser(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      email: email ?? this.email,
      token: token ?? this.token,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
    );
  }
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
    final publicKey = await E2EService().getOrCreatePublicKey();
    final resp = await _dio.post('/auth/register', data: {
      'email': email,
      'username': username,
      'password': password,
      'public_key': publicKey,
    });
    return _save(resp.data);
  }

  Future<AuthUser> login({required String email, required String password}) async {
    final resp = await _dio.post('/auth/login', data: {
      'email': email,
      'password': password,
    });
    final user = _save(resp.data);
    try {
      final rawMap = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : <String, dynamic>{};
      final serverPubKey = rawMap['public_key']?.toString().trim() ?? '';
      // Загружаем локальный публичный ключ на сервер только если у аккаунта ещё нет ключа,
      // чтобы вход с другого устройства не перезаписал ключ владельца аккаунта
      if (serverPubKey.isEmpty) {
        final publicKey = await E2EService().getOrCreatePublicKey();
        if (user.token.isNotEmpty && publicKey.isNotEmpty) {
          await _dio.post(
            '/auth/public-key',
            data: {'public_key': publicKey},
            options: Options(headers: {'Authorization': 'Bearer ${user.token}'}),
          );
        }
      }
    } catch (_) {}
    return user;
  }

  void logout() {
    final box = Hive.box('user_prefs');
    box.deleteAll(['token', 'user_id', 'username', 'email', 'my_user_id']);
    if (Hive.isBoxOpen('chat_messages')) {
      Hive.box('chat_messages').clear();
    }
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
      displayName: box.get('display_name') as String? ?? '',
      avatarUrl: box.get('avatar_url') as String? ?? '',
      bio: box.get('bio') as String? ?? '',
    );
  }

  AuthUser _save(dynamic rawData) {
    Map<String, dynamic> data;
    if (rawData is Map) {
      data = Map<String, dynamic>.from(rawData);
    } else if (rawData is String && rawData.isNotEmpty) {
      try {
        final decoded = json.decode(rawData);
        data = decoded is Map ? Map<String, dynamic>.from(decoded) : {};
      } catch (_) {
        data = {};
      }
    } else {
      data = {};
    }

    final box = Hive.box('user_prefs');
    final token = data['access_token']?.toString() ?? box.get('token') as String? ?? '';
    final userId = data['user_id']?.toString() ?? box.get('user_id') as String? ?? '';
    final username = data['username']?.toString() ?? box.get('username') as String? ?? '';
    final email = data['email']?.toString() ?? box.get('email') as String? ?? '';
    final displayName = data['display_name']?.toString() ?? box.get('display_name') as String? ?? '';
    final avatarUrl = data['avatar_url']?.toString() ?? box.get('avatar_url') as String? ?? '';
    final bio = data['bio']?.toString() ?? box.get('bio') as String? ?? '';

    box.put('token', token);
    box.put('user_id', userId);
    box.put('username', username);
    box.put('email', email);
    box.put('display_name', displayName);
    box.put('avatar_url', avatarUrl);
    box.put('bio', bio);
    // Сохраняем user_id как my_user_id для WebSocket чата
    box.put('my_user_id', userId);
    return AuthUser(
      token: token,
      userId: userId,
      username: username,
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      bio: bio,
    );
  }
}

// Провайдер текущего авторизованного пользователя
final authUserProvider = StateProvider<AuthUser?>((ref) {
  return ref.read(authServiceProvider).getSaved();
});

// Причина принудительного выхода (бан / кик / удаление аккаунта / смена пароля)
final forcedLogoutReasonProvider = StateProvider<String?>((ref) => null);
