// ============================================================
// ЕДИНЫЙ ПРОВАЙДЕР ЧАТА (WebSocket + Hive + Go Relay)
// ============================================================

import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/models/user.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/services/api_config.dart';

/// Санитизация контента сообщений для защиты от XSS, протокольных инъекций и спецсимволов
String sanitizeMessageContent(String input) {
  var text = input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#x27;');
  // Нейтрализуем опасные схемы URL
  text = text.replaceAllMapped(
    RegExp(r'(javascript|data|vbscript|file):', caseSensitive: false),
    (match) => '${match[1]}_:',
  );
  // Удаляем непечатные управляющие символы кроме переноса строки и табуляции
  text = text.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]'), '');
  // Ограничиваем максимальную длину сообщения (2000 символов)
  if (text.length > 2000) {
    text = text.substring(0, 2000);
  }
  return text;
}

class RegisteredChatUser {
  final String id;
  final String username;
  final String displayName;
  final String avatarUrl;
  final String bio;
  final String email;
  final bool isOnline;

  const RegisteredChatUser({
    required this.id,
    required this.username,
    this.displayName = '',
    this.avatarUrl = '',
    this.bio = '',
    required this.email,
    required this.isOnline,
  });

  String get effectiveName {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    return username;
  }

  factory RegisteredChatUser.fromJson(Map<String, dynamic> json) => RegisteredChatUser(
        id: json['id'] as String? ?? '',
        username: json['username'] as String? ?? 'Пользователь',
        displayName: json['display_name'] as String? ?? '',
        avatarUrl: json['avatar_url'] as String? ?? '',
        bio: json['bio'] as String? ?? '',
        email: json['email'] as String? ?? '',
        isOnline: json['is_online'] as bool? ?? false,
      );

  RegisteredChatUser copyWith({
    String? id,
    String? username,
    String? displayName,
    String? avatarUrl,
    String? bio,
    String? email,
    bool? isOnline,
  }) {
    return RegisteredChatUser(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bio: bio ?? this.bio,
      email: email ?? this.email,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}

class ChatState {
  final Map<String, List<ChatMessage>> messagesByUserId;
  final List<RegisteredChatUser> availableUsers;
  final List<RegisteredChatUser>? searchResults;
  final String searchQuery;
  final bool isConnected;
  final bool isLoadingUsers;
  final bool isSearching;

  const ChatState({
    this.messagesByUserId = const {},
    this.availableUsers = const [],
    this.searchResults,
    this.searchQuery = '',
    this.isConnected = false,
    this.isLoadingUsers = false,
    this.isSearching = false,
  });

  ChatState copyWith({
    Map<String, List<ChatMessage>>? messagesByUserId,
    List<RegisteredChatUser>? availableUsers,
    List<RegisteredChatUser>? searchResults,
    bool clearSearchResults = false,
    String? searchQuery,
    bool? isConnected,
    bool? isLoadingUsers,
    bool? isSearching,
  }) {
    return ChatState(
      messagesByUserId: messagesByUserId ?? this.messagesByUserId,
      availableUsers: availableUsers ?? this.availableUsers,
      searchResults: clearSearchResults ? null : (searchResults ?? this.searchResults),
      searchQuery: searchQuery ?? this.searchQuery,
      isConnected: isConnected ?? this.isConnected,
      isLoadingUsers: isLoadingUsers ?? this.isLoadingUsers,
      isSearching: isSearching ?? this.isSearching,
    );
  }
}

final chatProvider = StateNotifierProvider<ChatNotifier, ChatState>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final notifier = ChatNotifier(baseUrl: baseUrl);
  final myUserId = ref.watch(myUserIdProvider);
  if (myUserId.isNotEmpty) {
    notifier.connect(myUserId);
    notifier.fetchUsers(myUserId);
  }
  return notifier;
});

class ChatNotifier extends StateNotifier<ChatState> {
  final String baseUrl;
  WebSocketChannel? _channel;
  String? _myUserId;
  Timer? _reconnectTimer;
  Timer? _syncTimer;
  Timer? _pingTimer;
  bool _isSyncing = false;

  ChatNotifier({String? baseUrl})
      : baseUrl = baseUrl ?? ApiConfig.resolveBaseUrl(),
        super(const ChatState()) {
    _loadHistoryFromHive();
  }

  Future<void> _loadHistoryFromHive() async {
    try {
      if (!Hive.isBoxOpen('chat_messages')) {
        await Hive.openBox('chat_messages');
      }
      final box = Hive.box('chat_messages');
      final map = <String, List<ChatMessage>>{};

      for (final key in box.keys) {
        final raw = box.get(key);
        if (raw is List) {
          final msgs = raw.map((item) {
            try {
              if (item is Map) {
                return ChatMessage.fromJson(Map<String, dynamic>.from(item));
              } else if (item is String) {
                return ChatMessage.fromJson(json.decode(item));
              }
            } catch (_) {}
            return null;
          }).whereType<ChatMessage>().toList();

          if (msgs.isNotEmpty) {
            map[key.toString()] = msgs;
          }
        }
      }

      state = state.copyWith(messagesByUserId: map);
    } catch (_) {}
  }

  Future<void> _saveMessagesForUser(String userId, List<ChatMessage> messages) async {
    try {
      if (!Hive.isBoxOpen('chat_messages')) {
        await Hive.openBox('chat_messages');
      }
      final box = Hive.box('chat_messages');
      final serialized = messages.map((m) => json.encode(m.toJson())).toList();
      await box.put(userId, serialized);
    } catch (_) {}
  }

  void connect(String myUserId) {
    _myUserId = myUserId;
    _startTimers(myUserId);

    if (_channel != null && state.isConnected) {
      return;
    }
    _reconnectTimer?.cancel();
    _channel?.sink.close();

    try {
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      // Безопасный WebSocket путь: токен НЕ передается в URL параметрах (защита от утечки через серверные и прокси логи)
      const wsPath = '/messaging/ws';
      final wsUrl = ApiConfig.toWebSocketUrl(baseUrl, wsPath);
      final uri = Uri.parse(wsUrl);
      _channel = WebSocketChannel.connect(uri);
      state = state.copyWith(isConnected: true);

      // Отправляем аутентификационный handshake в первом сообщении
      if (token.isNotEmpty) {
        _channel!.sink.add(json.encode({'type': 'auth', 'token': token}));
      }

      _channel!.stream.listen(
        (event) {
          try {
            final data = json.decode(event as String) as Map<String, dynamic>;
            final type = data['type'] as String?;

            if (type == 'auth_ok') {
              state = state.copyWith(isConnected: true);
              return;
            } else if (type == 'auth_error') {
              state = state.copyWith(isConnected: false);
              return;
            }

            if (type == 'message') {
              final fromId = data['from'] as String?;
              final rawContent = data['payload'] as String? ?? '';
              final content = sanitizeMessageContent(rawContent);
              final id = data['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString();
              final timestampStr = data['timestamp'] as String?;
              final timestamp = DateTime.tryParse(timestampStr ?? '') ?? DateTime.now();

              if (fromId != null && fromId.isNotEmpty) {
                _onMessageReceived(
                  fromId: fromId,
                  message: ChatMessage(
                    id: id,
                    senderId: fromId,
                    content: content,
                    timestamp: timestamp,
                    status: MessageStatus.delivered,
                  ),
                );
              }
            } else if (type == 'ack') {
              final ackId = data['id'] as String?;
              final statusStr = data['status'] as String?;
              if (ackId != null) {
                _onAckReceived(
                  ackId: ackId,
                  status: statusStr == 'delivered'
                      ? MessageStatus.delivered
                      : MessageStatus.sent,
                );
              }
            } else if (type == 'profile_updated') {
              try {
                final rawPayload = data['payload'] as String? ?? '{}';
                final pData = json.decode(rawPayload) as Map<String, dynamic>;
                final targetId = pData['user_id'] as String? ?? data['from'] as String?;
                final newDisplayName = pData['display_name'] as String? ?? '';
                final newAvatarUrl = pData['avatar_url'] as String? ?? '';
                final newBio = pData['bio'] as String? ?? '';
                if (targetId != null && targetId.isNotEmpty) {
                  final updatedAvailable = state.availableUsers.map((u) {
                    if (u.id == targetId) {
                      return u.copyWith(
                        displayName: newDisplayName,
                        avatarUrl: newAvatarUrl,
                        bio: newBio,
                      );
                    }
                    return u;
                  }).toList();
                  final updatedSearch = state.searchResults?.map((u) {
                    if (u.id == targetId) {
                      return u.copyWith(
                        displayName: newDisplayName,
                        avatarUrl: newAvatarUrl,
                        bio: newBio,
                      );
                    }
                    return u;
                  }).toList();
                  state = state.copyWith(
                    availableUsers: updatedAvailable,
                    searchResults: updatedSearch,
                  );
                }
              } catch (_) {}
            }
          } catch (_) {}
        },
        onDone: () {
          state = state.copyWith(isConnected: false);
          _scheduleReconnect();
        },
        onError: (_) {
          state = state.copyWith(isConnected: false);
          _scheduleReconnect();
        },
      );
    } catch (_) {
      state = state.copyWith(isConnected: false);
      _scheduleReconnect();
    }
  }

  void _startTimers(String myUserId) {
    _syncTimer?.cancel();
    _pingTimer?.cancel();

    // 1. Пинг WebSocket каждые 20 сек — предотвращает разрыв соединения по таймауту
    _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (state.isConnected && _channel != null) {
        try {
          _channel!.sink.add(json.encode({'type': 'ping'}));
        } catch (_) {}
      }
    });

    // 2. Фоновая автосинхронизация сообщений и статусов каждые 3.5 секунды
    _syncTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
      if (_myUserId != null && _myUserId!.isNotEmpty) {
        fetchUsers(_myUserId!, isBackground: true);
        syncMessages(_myUserId!);
      }
    });
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (_myUserId != null && _myUserId!.isNotEmpty) {
        connect(_myUserId!);
      }
    });
  }

  void _onMessageReceived({required String fromId, required ChatMessage message}) {
    final currentList = state.messagesByUserId[fromId] ?? [];
    // Избегаем дубликатов по ID
    if (currentList.any((m) => m.id == message.id)) return;

    final updatedList = [...currentList, message];
    final updatedMap = Map<String, List<ChatMessage>>.from(state.messagesByUserId);
    updatedMap[fromId] = updatedList;

    state = state.copyWith(messagesByUserId: updatedMap);
    _saveMessagesForUser(fromId, updatedList);

    // Если отправителя еще нет в контактах, сразу запрашиваем список пользователей
    if (_myUserId != null && !state.availableUsers.any((u) => u.id == fromId)) {
      fetchUsers(_myUserId!, isBackground: true);
    }
  }

  void _onAckReceived({required String ackId, required MessageStatus status}) {
    final updatedMap = Map<String, List<ChatMessage>>.from(state.messagesByUserId);
    bool changed = false;

    for (final entry in updatedMap.entries) {
      final list = entry.value;
      final idx = list.indexWhere((m) => m.id == ackId);
      if (idx != -1) {
        final existing = list[idx];
        final updatedList = List<ChatMessage>.from(list);
        updatedList[idx] = ChatMessage(
          id: existing.id,
          senderId: existing.senderId,
          content: existing.content,
          timestamp: existing.timestamp,
          status: status,
        );
        updatedMap[entry.key] = updatedList;
        changed = true;
        _saveMessagesForUser(entry.key, updatedList);
        break;
      }
    }

    if (changed) {
      state = state.copyWith(messagesByUserId: updatedMap);
    }
  }

  Future<void> fetchUsers(String myUserId, {bool isBackground = false}) async {
    if (!isBackground) {
      state = state.copyWith(isLoadingUsers: true);
    }
    try {
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 4),
          headers: token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ),
      );
      final resp = await dio.get('/chat/users', queryParameters: {'me': myUserId});
      dynamic raw = resp.data;
      if (raw is String && raw.isNotEmpty) {
        try { raw = json.decode(raw); } catch (_) {}
      }
      final list = (raw is List ? raw : [])
          .map((u) => RegisteredChatUser.fromJson(Map<String, dynamic>.from(u as Map)))
          .toList();

      final bot = const RegisteredChatUser(
        id: 'bot',
        username: 'MusicMatch Бот 🤖',
        email: 'bot@musicmatch.app',
        isOnline: true,
      );

      final users = [bot, ...list.where((u) => u.id != 'bot')];

      // Добавляем пользователей, с которыми уже есть история сообщений
      final knownUserIds = users.map((u) => u.id).toSet();
      for (final peerId in state.messagesByUserId.keys) {
        if (!knownUserIds.contains(peerId) && peerId != 'me') {
          users.add(RegisteredChatUser(
            id: peerId,
            username: peerId.length > 8 ? '@${peerId.substring(0, 8)}...' : '@$peerId',
            email: '',
            isOnline: false,
          ));
        }
      }

      state = state.copyWith(availableUsers: users, isLoadingUsers: false);
    } catch (_) {
      if (!isBackground) {
        final bot = const RegisteredChatUser(
          id: 'bot',
          username: 'MusicMatch Бот 🤖',
          email: 'bot@musicmatch.app',
          isOnline: true,
        );
        state = state.copyWith(availableUsers: [bot], isLoadingUsers: false);
      }
    }
  }

  /// Автосинхронизация сообщений с бэкенда (вытягивает новые сообщения без участия пользователя)
  Future<void> syncMessages(String myUserId) async {
    if (_isSyncing) return;
    _isSyncing = true;
    try {
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 4),
          headers: token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ),
      );
      final resp = await dio.get('/chat/sync', queryParameters: {'me': myUserId});
      dynamic raw = resp.data;
      if (raw is String && raw.isNotEmpty) {
        try { raw = json.decode(raw); } catch (_) {}
      }
      if (raw is List) {
        final updatedMap = Map<String, List<ChatMessage>>.from(state.messagesByUserId);
        bool hasChanges = false;

        for (final item in raw) {
          if (item is! Map) continue;
          final msgId = item['id']?.toString() ?? '';
          final senderId = item['sender_id']?.toString() ?? '';
          final toId = item['to_id']?.toString() ?? '';
          final rawPayload = item['payload']?.toString() ?? '';
          final payload = sanitizeMessageContent(rawPayload);
          final timestampStr = item['timestamp']?.toString();
          final timestamp = DateTime.tryParse(timestampStr ?? '') ?? DateTime.now();
          final statusStr = item['status']?.toString();

          if (msgId.isEmpty || payload.isEmpty) continue;

          final isFromMe = senderId == myUserId;
          final peerId = isFromMe ? toId : senderId;
          if (peerId.isEmpty) continue;

          final currentList = updatedMap[peerId] ?? [];
          final existingIdx = currentList.indexWhere((m) => m.id == msgId);

          if (existingIdx == -1) {
            // Новое входящее или отправленное сообщение
            final newMsg = ChatMessage(
              id: msgId,
              senderId: isFromMe ? 'me' : senderId,
              content: payload,
              timestamp: timestamp,
              status: statusStr == 'delivered' ? MessageStatus.delivered : MessageStatus.sent,
            );
            final newList = [...currentList, newMsg];
            newList.sort((a, b) => a.timestamp.compareTo(b.timestamp));
            updatedMap[peerId] = newList;
            _saveMessagesForUser(peerId, newList);
            hasChanges = true;
          }
        }

        if (hasChanges) {
          state = state.copyWith(messagesByUserId: updatedMap);
        }
      }
    } catch (_) {
      // Игнорируем временные сетевые сбои
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> searchUsers(String query, String myUserId) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(clearSearchResults: true, searchQuery: '', isSearching: false);
      return;
    }

    state = state.copyWith(searchQuery: trimmed, isSearching: true);
    try {
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 5),
          headers: token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ),
      );
      final resp = await dio.get('/chat/users', queryParameters: {
        'me': myUserId,
        'q': trimmed,
      });
      dynamic raw = resp.data;
      if (raw is String && raw.isNotEmpty) {
        try { raw = json.decode(raw); } catch (_) {}
      }
      final list = (raw is List ? raw : [])
          .map((u) => RegisteredChatUser.fromJson(Map<String, dynamic>.from(u as Map)))
          .toList();

      state = state.copyWith(searchResults: list, isSearching: false);
    } catch (_) {
      state = state.copyWith(searchResults: [], isSearching: false);
    }
  }

  void clearSearch() {
    state = state.copyWith(clearSearchResults: true, searchQuery: '', isSearching: false);
  }

  Future<void> sendMessage({required String toUserId, required String text}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final sanitized = sanitizeMessageContent(trimmed);
    if (sanitized.isEmpty) return;

    final msgId = DateTime.now().microsecondsSinceEpoch.toString();
    final newMsg = ChatMessage(
      id: msgId,
      senderId: 'me',
      content: sanitized,
      timestamp: DateTime.now(),
      status: state.isConnected ? MessageStatus.sent : MessageStatus.sending,
    );

    final currentList = state.messagesByUserId[toUserId] ?? [];
    final updatedList = [...currentList, newMsg];
    final updatedMap = Map<String, List<ChatMessage>>.from(state.messagesByUserId);
    updatedMap[toUserId] = updatedList;
    state = state.copyWith(messagesByUserId: updatedMap);

    await _saveMessagesForUser(toUserId, updatedList);

    if (state.isConnected && _channel != null) {
      _channel!.sink.add(json.encode({
        'type': 'message',
        'id': msgId,
        'to': toUserId,
        'payload': sanitized,
      }));
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _syncTimer?.cancel();
    _pingTimer?.cancel();
    _channel?.sink.close();
    super.dispose();
  }
}
