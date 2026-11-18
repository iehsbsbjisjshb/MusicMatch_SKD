// ============================================================
// ЭКРАН СПИСКА ЧАТОВ И ПОИСКА ПО ЮЗЕРНЕЙМУ (@username)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/user_provider.dart';
import '../providers/chat_provider.dart';

class ChatsListScreen extends ConsumerStatefulWidget {
  const ChatsListScreen({super.key});

  @override
  ConsumerState<ChatsListScreen> createState() => _ChatsListScreenState();
}

class _ChatsListScreenState extends ConsumerState<ChatsListScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final myUserId = ref.watch(myUserIdProvider);
    final isSearching = chatState.searchResults != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Сообщения'),
        actions: [
          IconButton(
            icon: chatState.isLoadingUsers
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                  )
                : const Icon(Icons.refresh, size: 20),
            tooltip: 'Обновить',
            onPressed: () {
              ref.read(chatProvider.notifier).fetchUsers(myUserId);
              if (_searchController.text.isNotEmpty) {
                ref.read(chatProvider.notifier).searchUsers(_searchController.text, myUserId);
              }
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              // Поисковая строка по юзернейму
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                child: SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Поиск пользователя по @юзернейму...',
                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                      prefixIcon: const Icon(Icons.search, size: 16, color: Colors.white54),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              iconSize: 16,
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.clear, color: Colors.white38),
                              onPressed: () {
                                _searchController.clear();
                                ref.read(chatProvider.notifier).clearSearch();
                                setState(() {});
                              },
                            )
                          : null,
                      filled: true,
                      isDense: true,
                      fillColor: Colors.white.withOpacity(0.06),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.2),
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {});
                      ref.read(chatProvider.notifier).searchUsers(val, myUserId);
                    },
                  ),
                ),
              ),

              // E2E баннер со статусом подключения к WebSocket (Liquid Glass)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: (chatState.isConnected ? const Color(0xFF00E5FF) : Colors.orange)
                      .withOpacity(0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (chatState.isConnected ? const Color(0xFF00E5FF) : Colors.orange)
                        .withOpacity(0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      chatState.isConnected ? Icons.lock : Icons.wifi_off,
                      size: 13,
                      color: chatState.isConnected ? const Color(0xFF00E5FF) : Colors.orange,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        chatState.isConnected
                            ? 'Go WebSocket подключен. Сообщения защищены E2E.'
                            : 'Подключение к Go WebSocket серверу...',
                        style: TextStyle(
                          color: chatState.isConnected
                              ? const Color(0xFF00E5FF)
                              : Colors.orange,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Список: либо результаты поиска, либо список диалогов
              Expanded(
                child: isSearching
                    ? _buildSearchResults(chatState)
                    : _buildDefaultChatsList(chatState, myUserId),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResults(ChatState chatState) {
    final results = chatState.searchResults ?? [];
    if (chatState.isSearching) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    if (results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.person_search, size: 44, color: Colors.white24),
            const SizedBox(height: 10),
            Text(
              'Пользователь @${chatState.searchQuery} не найден',
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final user = results[index];
        final hasAvatar = user.avatarUrl.isNotEmpty;
        return ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0xFF7C4DFF),
            backgroundImage: hasAvatar ? NetworkImage(user.avatarUrl) : null,
            child: !hasAvatar
                ? Text(
                    user.effectiveName.isNotEmpty ? user.effectiveName[0].toUpperCase() : '?',
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                  )
                : null,
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  user.effectiveName,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '@${user.username}',
                style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11),
              ),
              const SizedBox(width: 6),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: user.isOnline ? const Color(0xFF00E676) : Colors.grey,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          subtitle: Text(
            user.bio.isNotEmpty ? user.bio : (user.isOnline ? 'В сети' : 'Не в сети'),
            style: TextStyle(
              color: user.bio.isNotEmpty ? Colors.white60 : (user.isOnline ? const Color(0xFF00E676) : Colors.white38),
              fontSize: 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: ElevatedButton(
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(60, 30),
              backgroundColor: const Color(0xFF7C4DFF),
            ),
            onPressed: () => context.push(
              '/chat/${user.id}?name=${Uri.encodeComponent(user.effectiveName)}&username=${Uri.encodeComponent(user.username)}&avatar=${Uri.encodeComponent(user.avatarUrl)}&bio=${Uri.encodeComponent(user.bio)}',
            ),
            child: const Text('Написать', style: TextStyle(fontSize: 11)),
          ),
          onTap: () => context.push(
            '/chat/${user.id}?name=${Uri.encodeComponent(user.effectiveName)}&username=${Uri.encodeComponent(user.username)}&avatar=${Uri.encodeComponent(user.avatarUrl)}&bio=${Uri.encodeComponent(user.bio)}',
          ),
        );
      },
    );
  }

  Widget _buildDefaultChatsList(ChatState chatState, String myUserId) {
    if (chatState.availableUsers.isEmpty && !chatState.isLoadingUsers) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.chat_bubble_outline, size: 44, color: Colors.white24),
            const SizedBox(height: 10),
            const Text(
              'Пока нет других пользователей.\nНайдите друзей через поиск по @юзернейму!',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () => ref.read(chatProvider.notifier).fetchUsers(myUserId),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Обновить'),
            ),
          ],
        ),
      );
    }

    // Автоматическая сортировка: диалоги с последними сообщениями всегда поднимаются наверх
    final sortedUsers = List<RegisteredChatUser>.from(chatState.availableUsers);
    sortedUsers.sort((a, b) {
      final msgsA = chatState.messagesByUserId[a.id] ?? [];
      final msgsB = chatState.messagesByUserId[b.id] ?? [];
      final timeA = msgsA.isNotEmpty ? msgsA.last.timestamp : DateTime.fromMillisecondsSinceEpoch(0);
      final timeB = msgsB.isNotEmpty ? msgsB.last.timestamp : DateTime.fromMillisecondsSinceEpoch(0);
      return timeB.compareTo(timeA);
    });

    return RefreshIndicator(
      onRefresh: () => ref.read(chatProvider.notifier).fetchUsers(myUserId),
      child: ListView.builder(
        itemCount: sortedUsers.length,
        itemBuilder: (context, index) {
          final user = sortedUsers[index];
          final msgs = chatState.messagesByUserId[user.id] ?? [];
          final lastMsg = msgs.isNotEmpty ? msgs.last : null;

          return _RealChatTile(
            user: user,
            lastMessageText: lastMsg?.content,
            lastMessageTime: lastMsg?.timestamp,
            lastMessageFromMe: lastMsg?.senderId == 'me',
          );
        },
      ),
    );
  }
}

class _RealChatTile extends StatelessWidget {
  final RegisteredChatUser user;
  final String? lastMessageText;
  final DateTime? lastMessageTime;
  final bool lastMessageFromMe;

  const _RealChatTile({
    required this.user,
    this.lastMessageText,
    this.lastMessageTime,
    this.lastMessageFromMe = false,
  });

  @override
  Widget build(BuildContext context) {
    final isBot = user.id == 'bot';
    final hasAvatar = !isBot && user.avatarUrl.isNotEmpty;

    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Stack(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: isBot ? const Color(0xFF03DAC6) : const Color(0xFF7C4DFF),
            backgroundImage: hasAvatar ? NetworkImage(user.avatarUrl) : null,
            child: isBot
                ? const Icon(Icons.smart_toy_outlined, color: Colors.black, size: 20)
                : (!hasAvatar
                    ? Text(
                        user.effectiveName.isNotEmpty ? user.effectiveName[0].toUpperCase() : '?',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: user.isOnline ? const Color(0xFF00E676) : Colors.grey.shade600,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF0A0A0F), width: 1.5),
              ),
            ),
          ),
        ],
      ),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    isBot ? user.username : user.effectiveName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!isBot && user.displayName.isNotEmpty && user.displayName != user.username) ...[
                  const SizedBox(width: 6),
                  Text(
                    '@${user.username}',
                    style: const TextStyle(
                      color: Color(0xFF00E5FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (lastMessageTime != null)
            Text(
              _formatTime(lastMessageTime!),
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 11,
              ),
            ),
        ],
      ),
      subtitle: Row(
        children: [
          if (lastMessageFromMe)
            const Text(
              'Вы: ',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          Expanded(
            child: Text(
              lastMessageText ??
                  (isBot
                      ? 'Напишите боту для проверки чата'
                      : (user.bio.isNotEmpty ? user.bio : 'Нажмите, чтобы начать диалог')),
              style: TextStyle(
                color: lastMessageText != null ? Colors.white70 : Colors.white38,
                fontSize: 12,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      onTap: () => context.push(
        '/chat/${user.id}?name=${Uri.encodeComponent(user.effectiveName)}&username=${Uri.encodeComponent(user.username)}&avatar=${Uri.encodeComponent(user.avatarUrl)}&bio=${Uri.encodeComponent(user.bio)}',
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'только что';
    if (diff.inMinutes < 60) return '${diff.inMinutes} мин';
    if (diff.inHours < 24) return '${diff.inHours} ч';
    return '${dt.day}.${dt.month}';
  }
}
