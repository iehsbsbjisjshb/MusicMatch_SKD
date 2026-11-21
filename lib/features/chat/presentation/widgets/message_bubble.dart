part of '../chat_screen.dart';

// -----------------------------------------------------------
// Пузырь сообщения (MessageBubble)
// -----------------------------------------------------------
class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final String peerName;
  final VoidCallback onReply;

  const _MessageBubble({
    required this.message,
    required this.peerName,
    required this.onReply,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.senderId == 'me';
    final parsed = ChatRichPayload.tryParse(message.content);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showBubbleMenu(context, parsed),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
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
              ChatRichContentView(payload: parsed, isMe: isMe),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: onReply,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.reply,
                        size: 12,
                        color: isMe ? Colors.white60 : Colors.white38,
                      ),
                    ),
                  ),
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
      ),
    );
  }

  void _showBubbleMenu(BuildContext context, ChatRichPayload parsed) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1829),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.reply, color: Color(0xFF00E5FF)),
              title: const Text('Ответить', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                onReply();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy, color: Colors.white70),
              title: const Text('Копировать', style: TextStyle(color: Colors.white)),
              onTap: () async {
                Navigator.pop(ctx);
                final textToCopy = parsed.text.isNotEmpty
                    ? parsed.text
                    : ChatRichPayload.previewLabel(message.content);
                await Clipboard.setData(ClipboardData(text: textToCopy));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Скопировано'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                }
              },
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
