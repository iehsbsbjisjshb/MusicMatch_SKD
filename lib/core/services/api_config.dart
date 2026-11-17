// ============================================================
// КОНФИГУРАЦИЯ API И БЭКЕНДА (ДЛЯ CLOUDFLARE И ЛОКАЛЬНОГО РЕЖИМА)
// ============================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

final apiConfigProvider = Provider<ApiConfig>((ref) => ApiConfig());

final apiBaseUrlProvider = StateNotifierProvider<ApiUrlNotifier, String>((ref) {
  return ApiUrlNotifier();
});

class ApiUrlNotifier extends StateNotifier<String> {
  ApiUrlNotifier() : super(ApiConfig.resolveBaseUrl());

  Future<void> setUrl(String newUrl) async {
    final clean = ApiConfig.cleanUrl(newUrl);
    if (clean.isNotEmpty) {
      final box = Hive.isBoxOpen('user_prefs')
          ? Hive.box('user_prefs')
          : await Hive.openBox('user_prefs');
      await box.put('api_base_url', clean);
      state = clean;
    }
  }

  Future<void> resetToDefault() async {
    final box = Hive.isBoxOpen('user_prefs')
        ? Hive.box('user_prefs')
        : await Hive.openBox('user_prefs');
    await box.delete('api_base_url');
    final isRemote = kIsWeb &&
        Uri.base.host.isNotEmpty &&
        Uri.base.host != 'localhost' &&
        Uri.base.host != '127.0.0.1';
    state = isRemote ? ApiConfig.defaultRemoteUrl : ApiConfig.defaultUrl;
  }
}

class ApiConfig {
  static const String defaultUrl = 'http://localhost:8000';
  static const String defaultRemoteUrl = 'https://economics-potato-citations-hardware.trycloudflare.com';
  static const String _envUrl = String.fromEnvironment('API_URL', defaultValue: '');

  static String cleanUrl(String url) {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isNotEmpty && !trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    return trimmed;
  }

  static String resolveBaseUrl() {
    // 0. Проверяем query-параметр ?server=https://... в адресе страницы
    if (kIsWeb) {
      final paramServer = Uri.base.queryParameters['server'];
      if (paramServer != null && paramServer.trim().isNotEmpty) {
        final clean = cleanUrl(paramServer);
        if (Hive.isBoxOpen('user_prefs')) {
          Hive.box('user_prefs').put('api_base_url', clean);
        }
        return clean;
      }
    }

    // 1. Проверяем сохраненный пользователем URL
    if (Hive.isBoxOpen('user_prefs')) {
      final saved = Hive.box('user_prefs').get('api_base_url') as String?;
      if (saved != null && saved.trim().isNotEmpty) {
        return cleanUrl(saved);
      }
    }

    // 2. Проверяем аргумент сборки --dart-define=API_URL=...
    if (_envUrl.isNotEmpty) {
      return cleanUrl(_envUrl);
    }

    // 3. Если запущено на удаленном домене (например, Cloudflare Pages), проверяем хост
    if (kIsWeb) {
      final host = Uri.base.host;
      if (host.isNotEmpty && host != 'localhost' && host != '127.0.0.1') {
        // На удаленном домене автоматически используем защищенный HTTPS туннель к бэкенду
        return defaultRemoteUrl;
      }
    }

    return defaultUrl;
  }

  static String toWebSocketUrl(String httpUrl, String path) {
    final clean = cleanUrl(httpUrl);
    String wsBase;
    if (clean.startsWith('https://')) {
      wsBase = 'wss://${clean.substring(8)}';
    } else if (clean.startsWith('http://')) {
      wsBase = 'ws://${clean.substring(7)}';
    } else {
      wsBase = 'wss://$clean';
    }
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return '$wsBase$cleanPath';
  }
}
