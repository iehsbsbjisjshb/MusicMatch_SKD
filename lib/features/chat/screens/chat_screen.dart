// ============================================================
// ЭКРАН ЧАТА — РАБОЧИЙ E2E ЧАТ НА GO WEBSOCKET
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';

import '../../../core/models/user.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/services/e2e_service.dart';
import '../../../core/services/api_config.dart';
import '../providers/chat_provider.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final String userId;
  final String userName;
  final String? userHandle;
  final String? avatarUrl;
  final String? bio;

  const ChatScreen({
    super.key,
    required this.userId,
    required this.userName,
    this.userHandle,
    this.avatarUrl,
    this.bio,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  int _lastMsgCount = 0;
  late String _displayName;
  String? _avatarUrl;
  String? _userHandle;
  String? _bio;

  @override
  void initState() {
    super.initState();
    _displayName = widget.userName;
    _avatarUrl = widget.avatarUrl;
    _userHandle = widget.userHandle;
    _bio = widget.bio;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final myUserId = ref.read(myUserIdProvider);
      if (myUserId.isNotEmpty) {
        ref.read(chatProvider.notifier).syncMessages(myUserId);
      }
      _fetchPeerProfile();
    });
  }

  Future<void> _fetchPeerProfile() async {
    if (widget.userId == 'bot') return;
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 4),
        ),
      );
      final resp = await dio.get('/profile', queryParameters: {'user_id': widget.userId});
      if (resp.data is Map && mounted) {
        final data = resp.data as Map;
        setState(() {
          if (data['display_name'] != null && (data['display_name'] as String).isNotEmpty) {
            _displayName = data['display_name'] as String;
          }
          if (data['avatar_url'] != null) {
            _avatarUrl = data['avatar_url'] as String;
          }
          if (data['username'] != null) {
            _userHandle = data['username'] as String;
          }
          if (data['bio'] != null) {
            _bio = data['bio'] as String;
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();
    await ref.read(chatProvider.notifier).sendMessage(
          toUserId: widget.userId,
          text: text,
        );
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final messages = chatState.messagesByUserId[widget.userId] ?? [];
    final isBot = widget.userId == 'bot';

    // Авто-прокрутка вниз при новых сообщениях
    if (messages.length != _lastMsgCount) {
      _lastMsgCount = messages.length;
      _scrollToBottom();
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () => _showUserProfileModal(context),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: isBot ? const Color(0xFF03DAC6) : const Color(0xFF7C4DFF),
                  backgroundImage: (!isBot && _avatarUrl != null && _avatarUrl!.isNotEmpty)
                      ? NetworkImage(_avatarUrl!)
                      : null,
                  child: isBot
                      ? const Icon(Icons.smart_toy_outlined, color: Colors.black, size: 18)
                      : ((_avatarUrl == null || _avatarUrl!.isEmpty)
                          ? Text(
                              _displayName.isNotEmpty ? _displayName[0].toUpperCase() : '?',
                              style: const TextStyle(color: Colors.white, fontSize: 14),
                            )
                          : null),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayName,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    Row(
                      children: [
                        if (_userHandle != null && _userHandle!.isNotEmpty && _userHandle != _displayName) ...[
                          Text(
                            '@$_userHandle • ',
                            style: const TextStyle(fontSize: 10, color: Color(0xFF00E5FF)),
                          ),
                        ],
                        Icon(
                          chatState.isConnected ? Icons.lock : Icons.lock_open,
                          size: 9,
                          color: chatState.isConnected ? const Color(0xFF03DAC6) : Colors.orange,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          chatState.isConnected ? 'E2E зашифровано' : 'Нет соединения',
                          style: TextStyle(
                            fontSize: 10,
                            color: chatState.isConnected ? const Color(0xFF03DAC6) : Colors.orange,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.verified_user_outlined, size: 20),
            tooltip: 'Код безопасности (Safety Number)',
            onPressed: () => _showSafetyNumberModal(context),
          ),
          IconButton(
            icon: const Icon(Icons.music_note_outlined, size: 20),
            tooltip: 'Поделиться треком',
            onPressed: () => _shareTrack(context),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              // Информационный баннер E2E / статус соединения
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                color: const Color(0xFF12121A),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      chatState.isConnected ? Icons.lock_outline : Icons.wifi_off,
                      size: 11,
                      color: chatState.isConnected ? Colors.white38 : Colors.orange,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        chatState.isConnected
                            ? (isBot
                                ? 'Тестовый чат с ботом через Go WebSocket relay'
                                : 'Сообщения передаются в реальном времени через Go сервер')
                            : 'Соединение потеряно — переподключение...',
                        style: TextStyle(
                          color: chatState.isConnected ? Colors.white38 : Colors.orange,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    if (!chatState.isConnected) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          final myId = ref.read(myUserIdProvider);
                          ref.read(chatProvider.notifier).connect(myId);
                        },
                        child: const Text(
                          'Повторить',
                          style: TextStyle(
                            color: Color(0xFF7C4DFF),
                            fontSize: 10,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Список сообщений
              Expanded(
                child: messages.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isBot ? Icons.smart_toy_outlined : Icons.chat_bubble_outline,
                              size: 40,
                              color: Colors.white24,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isBot
                                  ? 'Напиши «Привет», чтобы проверить чат!'
                                  : 'Начни разговор с ${widget.userName}!',
                              style: const TextStyle(color: Colors.white38, fontSize: 13),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        itemCount: messages.length,
                        itemBuilder: (context, index) => _MessageBubble(message: messages[index]),
                      ),
              ),

              // Поле ввода
              _ChatInputBar(
                controller: _messageController,
                isConnected: chatState.isConnected,
                onSend: _sendMessage,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _shareTrack(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '🎵 Поделиться треком',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Вы можете отправлять названия и ссылки на треки прямо в сообщении!',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Понятно'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showUserProfileModal(BuildContext context) {
    final isBot = widget.userId == 'bot';
    final hasAvatar = !isBot && _avatarUrl != null && _avatarUrl!.isNotEmpty;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161626),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Аватарка
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF00E5FF), Color(0xFF7C4DFF)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withOpacity(0.3),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: CircleAvatar(
                  radius: 42,
                  backgroundColor: const Color(0xFF1E1E2E),
                  backgroundImage: hasAvatar ? NetworkImage(_avatarUrl!) : null,
                  child: !hasAvatar
                      ? (isBot
                          ? const Icon(Icons.smart_toy_outlined, color: Color(0xFF00E5FF), size: 40)
                          : Text(
                              _displayName.isNotEmpty ? _displayName[0].toUpperCase() : '?',
                              style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
                            ))
                      : null,
                ),
              ),
              const SizedBox(height: 12),

              // Отображаемое имя
              Text(
                _displayName,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),

              // Никнейм @handle
              if (_userHandle != null && _userHandle!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '@$_userHandle • Никнейм',
                    style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),

              // Описание профиля / Bio
              if (_bio != null && _bio!.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('“ ', style: TextStyle(color: Color(0xFF00E5FF), fontSize: 16, fontWeight: FontWeight.bold)),
                      Expanded(
                        child: Text(
                          _bio!,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),

              // Кнопка кода безопасности E2E
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF03DAC6),
                  side: const BorderSide(color: Color(0xFF03DAC6), width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                icon: const Icon(Icons.verified_user_outlined, size: 16),
                label: const Text('Проверить Safety Number (E2E)'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _showSafetyNumberModal(context);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  void _showSafetyNumberModal(BuildContext context) async {
    final myUserId = ref.read(myUserIdProvider);
    final e2eService = ref.read(e2eServiceProvider);
    final safetyNumber = await e2eService.computeSafetyNumber(myUserId, widget.userId);

    if (!context.mounted) return;

    final parts = safetyNumber.split(' ');
    final topHalf = parts.length >= 3 ? parts.sublist(0, 3).join('   ') : safetyNumber;
    final bottomHalf = parts.length >= 6 ? parts.sublist(3, 6).join('   ') : '';

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161622),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Индикатор свайпа
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Иконка щита E2E
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF03DAC6).withValues(alpha: 0.15),
                ),
                child: const Icon(
                  Icons.verified_user_rounded,
                  color: Color(0xFF03DAC6),
                  size: 28,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Код безопасности (Safety Number)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Сравните этот код с кодом на устройстве ${widget.userName}, чтобы подтвердить сквозное шифрование сообщений.',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              // Карточка с кодом (детерминированный SHA-256 отпечаток)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D0D14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF7C4DFF).withValues(alpha: 0.3)),
                ),
                child: Column(
                  children: [
                    Text(
                      topHalf,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        letterSpacing: 2,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF03DAC6),
                      ),
                    ),
                    if (bottomHalf.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        bottomHalf,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 16,
                          letterSpacing: 2,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF03DAC6),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Кнопка копирования
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: safetyNumber));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Код безопасности скопирован'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Скопировать код'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7C4DFF),
                    side: const BorderSide(color: Color(0xFF7C4DFF)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Технические детали шифрования
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.lock_clock, size: 16, color: Colors.white38),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Протокол: X25519 (ECDH) + AES-GCM 256-bit. Сервер видит только зашифрованные пакеты (Zero Knowledge).',
                        style: TextStyle(fontSize: 10, color: Colors.white38),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Пузырь сообщения (MessageBubble)
// -----------------------------------------------------------
class _MessageBubble extends StatelessWidget {
  final ChatMessage message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final isMe = message.senderId == 'me';

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.72,
        ),
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: isMe ? null : Colors.white.withOpacity(0.08),
          gradient: isMe
              ? const LinearGradient(
                  colors: [Color(0xFF7C4DFF), Color(0xFF651FFF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          border: Border.all(
            color: isMe
                ? const Color(0xFF7C4DFF).withOpacity(0.4)
                : Colors.white.withOpacity(0.12),
            width: 1,
          ),
          boxShadow: isMe
              ? [
                  BoxShadow(
                    color: const Color(0xFF7C4DFF).withOpacity(0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMe ? 16 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              message.content,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _formatTime(message.timestamp),
                  style: TextStyle(
                    color: isMe ? Colors.white.withValues(alpha: 0.6) : Colors.white38,
                    fontSize: 9,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 3),
                  Icon(
                    message.status == MessageStatus.delivered ||
                            message.status == MessageStatus.read
                        ? Icons.done_all
                        : (message.status == MessageStatus.sending
                            ? Icons.access_time
                            : Icons.done),
                    size: 11,
                    color: Colors.white60,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

// -----------------------------------------------------------
// Поле ввода с кнопкой отправки
// -----------------------------------------------------------
class _ChatInputBar extends StatelessWidget {
  final TextEditingController controller;
  final bool isConnected;
  final VoidCallback onSend;

  const _ChatInputBar({
    required this.controller,
    required this.isConnected,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xEE121024),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        MediaQuery.of(context).viewInsets.bottom + 8,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              enabled: isConnected,
              decoration: InputDecoration(
                hintText: isConnected ? 'Сообщение...' : 'Подключение к серверу...',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                filled: true,
                isDense: true,
                fillColor: Colors.white.withOpacity(0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.2),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              maxLines: null,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: isConnected ? onSend : null,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isConnected
                      ? [const Color(0xFF7C4DFF), const Color(0xFF00E5FF)]
                      : [Colors.grey.shade700, Colors.grey.shade800],
                ),
                boxShadow: isConnected
                    ? [
                        BoxShadow(
                          color: const Color(0xFF7C4DFF).withOpacity(0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 2),
                        )
                      ]
                    : null,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.send, color: Colors.white, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}
