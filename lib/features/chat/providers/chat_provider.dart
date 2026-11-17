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

class RegisteredChatUser {
  final String id;
  final String username;
  final String email;
  final bool isOnline;

  const RegisteredChatUser({
    required this.id,
    required this.username,
    required this.email,
    required this.isOnline,
  });

  factory RegisteredChatUser.fromJson(Map<String, dynamic> json) => RegisteredChatUser(
        id: json['id'] as String? ?? '',
        username: json['username'] as String? ?? 'Пользователь',
        email: json['email'] as String? ?? '',
        isOnline: json['is_online'] as bool? ?? false,
      );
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
    if (_myUserId == myUserId && _channel != null && state.isConnected) {
      return;
    }
    _myUserId = myUserId;
    _reconnectTimer?.cancel();
    _channel?.sink.close();

    try {
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      final wsPath = token.isNotEmpty
          ? '/messaging/ws/$myUserId?token=$token'
          : '/messaging/ws/$myUserId';
      final wsUrl = ApiConfig.toWebSocketUrl(baseUrl, wsPath);
      final uri = Uri.parse(wsUrl);
      _channel = WebSocketChannel.connect(uri);
      state = state.copyWith(isConnected: true);

      _channel!.stream.listen(
        (event) {
          try {
            final data = json.decode(event as String) as Map<String, dynamic>;
            final type = data['type'] as String?;

            if (type == 'message') {
              final fromId = data['from'] as String?;
              final content = data['payload'] as String? ?? '';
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

  Future<void> fetchUsers(String myUserId) async {
    state = state.copyWith(isLoadingUsers: true);
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 5),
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
      state = state.copyWith(availableUsers: users, isLoadingUsers: false);
    } catch (_) {
      final bot = const RegisteredChatUser(
        id: 'bot',
        username: 'MusicMatch Бот 🤖',
        email: 'bot@musicmatch.app',
        isOnline: true,
      );
      state = state.copyWith(availableUsers: [bot], isLoadingUsers: false);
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
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 5),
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

    final msgId = DateTime.now().microsecondsSinceEpoch.toString();
    final newMsg = ChatMessage(
      id: msgId,
      senderId: 'me',
      content: trimmed,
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
        'payload': trimmed,
      }));
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _channel?.sink.close();
    super.dispose();
  }
}
