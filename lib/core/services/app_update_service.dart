// ============================================================
// СЕРВИС ЦЕНТРА ОБНОВЛЕНИЙ (Android APK / GitHub Releases)
// Проверяет GET /app/version на Go-бэкенде и сравнивает SemVer.
// ============================================================

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_config.dart';

/// Текущая версия сборки (обновляйте при выпуске нового релиза).
const String kAppVersion = '1.1.1';

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return AppUpdateService(baseUrl: baseUrl);
});

class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String minVersion;
  final String changelog;
  final String downloadUrl;
  final String releasePageUrl;
  final String publishedAt;
  final String source;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.minVersion,
    required this.changelog,
    required this.downloadUrl,
    required this.releasePageUrl,
    required this.publishedAt,
    required this.source,
  });

  bool get hasUpdate => isNewerVersion(latestVersion, currentVersion);

  bool get isMandatory =>
      minVersion.isNotEmpty && isNewerVersion(minVersion, currentVersion);
}

/// Сравнивает две SemVer-строки (например "1.2.0" и "1.1.9").
/// Возвращает > 0, если [a] новее [b].
int compareSemver(String a, String b) {
  List<int> parse(String raw) {
    final cleaned = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split(RegExp(r'[+-]'))
        .first;
    final parts = cleaned.split('.');
    return List.generate(3, (i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].trim()) ?? 0;
    });
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

bool isNewerVersion(String candidate, String current) =>
    compareSemver(candidate, current) > 0;

class AppUpdateService {
  final String baseUrl;
  late final Dio _dio;

  AppUpdateService({required this.baseUrl}) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
  }

  /// Постоянная точка скачивания последнего APK.
  String get permanentDownloadUrl => '$baseUrl/app/download/latest';

  Future<AppUpdateInfo> checkForUpdate({
    String currentVersion = kAppVersion,
  }) async {
    final response = await _dio.get('/app/version');
    Map<String, dynamic> data;
    if (response.data is Map) {
      data = Map<String, dynamic>.from(response.data as Map);
    } else if (response.data is String && (response.data as String).isNotEmpty) {
      data = Map<String, dynamic>.from(json.decode(response.data as String));
    } else {
      data = {};
    }

    final latest = (data['latest_version'] as String?)?.trim() ?? currentVersion;
    final minVer = (data['min_version'] as String?)?.trim() ?? '';
    final changelog = (data['changelog'] as String?)?.trim() ?? '';
    final dlUrl = (data['download_url'] as String?)?.trim() ?? '';
    final pageUrl = (data['release_page_url'] as String?)?.trim() ?? '';
    final publishedAt = (data['published_at'] as String?)?.trim() ?? '';
    final source = (data['source'] as String?)?.trim() ?? 'default';

    return AppUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: latest.isEmpty ? currentVersion : latest,
      minVersion: minVer,
      changelog: changelog,
      downloadUrl: dlUrl.isNotEmpty ? dlUrl : permanentDownloadUrl,
      releasePageUrl: pageUrl.isNotEmpty ? pageUrl : permanentDownloadUrl,
      publishedAt: publishedAt,
      source: source,
    );
  }

  Future<bool> openDownload(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// Показывает диалог обновления приложения (используется из Центра обновлений и при старте на телефоне).
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateService service,
  AppUpdateInfo info,
) async {
  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: !info.isMandatory,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF171529),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.system_update_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Обновление v${info.latestVersion}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'У вас установлена v${info.currentVersion}',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11.5,
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (info.changelog.isNotEmpty) ...[
            const Text(
              'Что нового:',
              style: TextStyle(
                color: Color(0xFF00E5FF),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Text(
                  info.changelog,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ] else
            const Text(
              'Доступна новая сборка MusicMatch с улучшениями и исправлениями.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
        ],
      ),
      actions: [
        if (!info.isMandatory)
          TextButton(
            onPressed: () {
              if (Hive.isBoxOpen('user_prefs')) {
                Hive.box('user_prefs')
                    .put('dismissed_update_version', info.latestVersion);
              }
              Navigator.of(ctx).pop();
            },
            child: const Text(
              'Позже',
              style: TextStyle(color: Colors.white54),
            ),
          ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF7C4DFF),
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(kIsWeb ? 'Скачать APK' : 'Скачать и установить'),
          onPressed: () async {
            await service.openDownload(info.downloadUrl);
            if (ctx.mounted && !info.isMandatory) {
              Navigator.of(ctx).pop();
            }
          },
        ),
      ],
    ),
  );
}

bool _startupUpdateCheckStarted = false;

/// Автоматическая фоновая проверка обновлений при запуске на телефоне (1 раз за сессию).
/// На Web не запускается (там свежая версия всегда приходит с Cloudflare Workers).
Future<void> checkAndPromptStartupUpdate(
  BuildContext context,
  WidgetRef ref,
) async {
  if (kIsWeb || _startupUpdateCheckStarted) return;
  _startupUpdateCheckStarted = true;

  try {
    final service = ref.read(appUpdateServiceProvider);
    final info = await service.checkForUpdate();
    if (!info.hasUpdate) return;

    if (!info.isMandatory && Hive.isBoxOpen('user_prefs')) {
      final dismissed =
          Hive.box('user_prefs').get('dismissed_update_version') as String?;
      if (dismissed == info.latestVersion) return;
    }

    if (!context.mounted) return;
    await showAppUpdateDialog(context, service, info);
  } catch (_) {
    // Тихо игнорируем сетевые ошибки при фоновой проверке
  }
}
