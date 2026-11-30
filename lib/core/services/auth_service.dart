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

class EmailVerificationRequiredException implements Exception {
  final String email;
  final String message;

  const EmailVerificationRequiredException({
    required this.email,
    required this.message,
  });

  @override
  String toString() => message;
}

class AuthUser {
  final String userId;
  final String username;
  final String email;
  final String token;
  final String displayName;
  final String avatarUrl;
  final String bio;
  final String bannerUrl;
  final int bannerGrad;
  final bool requiresVerification;

  const AuthUser({
    required this.userId,
    required this.username,
    required this.email,
    required this.token,
    this.displayName = '',
    this.avatarUrl = '',
    this.bio = '',
    this.bannerUrl = '',
    this.bannerGrad = 0,
    this.requiresVerification = false,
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
    String? bannerUrl,
    int? bannerGrad,
  }) {
    return AuthUser(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      email: email ?? this.email,
      token: token ?? this.token,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      bannerGrad: bannerGrad ?? this.bannerGrad,
    );
  }
}

class AuthService {
  final String baseUrl;
  late final Dio _dio;

  AuthService({String? baseUrl}) : baseUrl = baseUrl ?? ApiConfig.resolveBaseUrl() {
    _dio = Dio(BaseOptions(baseUrl: this.baseUrl, connectTimeout: const Duration(seconds: 10)));
  }

  String _extractDioError(DioException e, {String fallback = 'Ошибка сети'}) {
    final data = e.response?.data;
    if (data is Map && data['detail'] != null) {
      return data['detail'].toString();
    }
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = json.decode(data);
        if (decoded is Map && decoded['detail'] != null) {
          return decoded['detail'].toString();
        }
      } catch (_) {}
    }
    return fallback;
  }

  Future<AuthUser> register({
    required String email,
    required String username,
    required String password,
  }) async {
    try {
      final publicKey = await E2EService().getOrCreatePublicKey();
      final resp = await _dio.post('/auth/register', data: {
        'email': email,
        'username': username,
        'password': password,
        'public_key': publicKey,
      });
      final map = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : <String, dynamic>{};
      if (map['requires_verification'] == true) {
        return AuthUser(
          userId: map['user_id']?.toString() ?? '',
          username: map['username']?.toString() ?? username,
          email: map['email']?.toString() ?? email,
          token: '',
          requiresVerification: true,
        );
      }
      return _save(resp.data);
    } on DioException catch (e) {
      throw Exception(_extractDioError(e, fallback: 'Не удалось зарегистрироваться'));
    }
  }

  Future<AuthUser> verifyEmail({
    required String email,
    required String code,
  }) async {
    try {
      final resp = await _dio.post('/auth/verify-email', data: {
        'email': email,
        'code': code,
      });
      return _save(resp.data);
    } on DioException catch (e) {
      throw Exception(_extractDioError(e, fallback: 'Неверный код подтверждения'));
    }
  }

  Future<void> resendCode({
    required String email,
    String purpose = 'verify_email',
  }) async {
    try {
      await _dio.post('/auth/resend-code', data: {
        'email': email,
        'purpose': purpose,
      });
    } on DioException catch (e) {
      throw Exception(_extractDioError(e, fallback: 'Не удалось отправить код повторно'));
    }
  }

  Future<void> forgotPassword({required String email}) async {
    try {
      await _dio.post('/auth/forgot-password', data: {
        'email': email,
      });
    } on DioException catch (e) {
      throw Exception(_extractDioError(e, fallback: 'Не удалось отправить код восстановления'));
    }
  }

  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      await _dio.post('/auth/reset-password', data: {
        'email': email,
        'code': code,
        'new_password': newPassword,
      });
    } on DioException catch (e) {
      throw Exception(_extractDioError(e, fallback: 'Не удалось сбросить пароль'));
    }
  }

  Future<AuthUser> login({required String email, required String password}) async {
    try {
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
    } on DioException catch (e) {
      final data = e.response?.data;
      if (e.response?.statusCode == 403 &&
          data is Map &&
          data['requires_verification'] == true) {
        throw EmailVerificationRequiredException(
          email: data['email']?.toString() ?? email,
          message: data['detail']?.toString() ?? 'Подтвердите email адрес перед входом',
        );
      }
      throw Exception(_extractDioError(e, fallback: 'Неверный логин или пароль'));
    }
  }

  Future<AuthUser?> refreshMe(String token) async {
    if (token.isEmpty) return null;
    try {
      final resp = await _dio.get(
        '/auth/me',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return _save(resp.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 401 || code == 403) {
        logout();
        throw const SessionExpiredException();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<AuthUser> updateProfile({
    required String token,
    String? displayName,
    String? bio,
    String? avatarUrl,
    String? bannerUrl,
    int? bannerGrad,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (displayName != null) body['display_name'] = displayName;
      if (bio != null) body['bio'] = bio;
      if (avatarUrl != null) body['avatar_url'] = avatarUrl;
      if (bannerUrl != null) body['banner_url'] = bannerUrl;
      if (bannerGrad != null) body['banner_grad'] = bannerGrad;

      final resp = await _dio.post(
        '/auth/me',
        data: body,
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return _save(resp.data);
    } on DioException catch (e) {
      throw Exception(
        _extractDioError(e, fallback: 'Не удалось сохранить профиль на сервере'),
      );
    }
  }

  void logout() {
    final box = Hive.box('user_prefs');
    box.deleteAll([
      'token',
      'user_id',
      'username',
      'email',
      'my_user_id',
      'display_name',
      'avatar_url',
      'bio',
      'banner_url',
      'banner_grad',
      'profile_avatar_b64',
      'profile_banner_b64',
      'profile_banner_grad',
    ]);
    if (Hive.isBoxOpen('chat_messages')) {
      Hive.box('chat_messages').clear();
    }
  }

  static String _sanitizeMediaUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.toLowerCase().startsWith('file:')) return '';
    return trimmed;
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
      avatarUrl: _sanitizeMediaUrl(box.get('avatar_url') as String? ?? ''),
      bio: box.get('bio') as String? ?? '',
      bannerUrl: _sanitizeMediaUrl(box.get('banner_url') as String? ?? ''),
      bannerGrad: (box.get('banner_grad') as int?) ?? 0,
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
    final displayName = data.containsKey('display_name')
        ? (data['display_name']?.toString() ?? '')
        : (box.get('display_name') as String? ?? '');
    final avatarUrl = _sanitizeMediaUrl(
      data.containsKey('avatar_url')
          ? (data['avatar_url']?.toString() ?? '')
          : (box.get('avatar_url') as String? ?? ''),
    );
    final bio = data.containsKey('bio')
        ? (data['bio']?.toString() ?? '')
        : (box.get('bio') as String? ?? '');
    final bannerUrl = _sanitizeMediaUrl(
      data.containsKey('banner_url')
          ? (data['banner_url']?.toString() ?? '')
          : (box.get('banner_url') as String? ?? ''),
    );
    final bannerGrad = data.containsKey('banner_grad')
        ? (int.tryParse(data['banner_grad']?.toString() ?? '') ?? 0)
        : ((box.get('banner_grad') as int?) ?? 0);

    box.put('token', token);
    box.put('user_id', userId);
    box.put('username', username);
    box.put('email', email);
    box.put('display_name', displayName);
    box.put('avatar_url', avatarUrl);
    box.put('bio', bio);
    box.put('banner_url', bannerUrl);
    box.put('banner_grad', bannerGrad);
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
      bannerUrl: bannerUrl,
      bannerGrad: bannerGrad,
    );
  }
}

class SessionExpiredException implements Exception {
  const SessionExpiredException();
}

// Провайдер текущего авторизованного пользователя
final authUserProvider = StateProvider<AuthUser?>((ref) {
  return ref.read(authServiceProvider).getSaved();
});

// Причина принудительного выхода (бан / кик / удаление аккаунта / смена пароля)
final forcedLogoutReasonProvider = StateProvider<String?>((ref) => null);
