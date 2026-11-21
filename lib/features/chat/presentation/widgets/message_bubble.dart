part of '../chat_screen.dart';

// -----------------------------------------------------------
// Пузырь сообщения (MessageBubble)
// -----------------------------------------------------------
class _MessageBubble extends StatefulWidget {
  final ChatMessage message;
  final String peerName;
  final VoidCallback onReply;

  const _MessageBubble({
    required this.message,
    required this.peerName,
    required this.onReply,
  });

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble> {
  bool _hovered = false;

  Future<void> _copyMessage(BuildContext context, ChatRichPayload parsed) async {
    final textToCopy = parsed.text.isNotEmpty
        ? parsed.text
        : ChatRichPayload.previewLabel(widget.message.content);
    await Clipboard.setData(ClipboardData(text: textToCopy));
    if (context.mounted) {
      AppToast.info(context, 'Сообщение скопировано');
    }
  }

  Future<void> _showContextMenuAt(
    BuildContext context,
    Offset globalPos,
    ChatRichPayload parsed,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final size = overlay?.size ?? const Size(800, 600);
    final selected = await showMenu<String>(
      context: context,
      color: const Color(0xFF1A1829),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & size,
      ),
      items: const [
        PopupMenuItem<String>(
          value: 'reply',
          child: Row(
            children: [
              Icon(Icons.reply_rounded, color: Color(0xFF00E5FF), size: 18),
              SizedBox(width: 8),
              Text('Ответить', style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
              SizedBox(width: 8),
              Text('Копировать', style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
      ],
    );

    if (!context.mounted) return;
    if (selected == 'reply') {
      widget.onReply();
    } else if (selected == 'copy') {
      await _copyMessage(context, parsed);
    }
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
              leading: const Icon(Icons.reply_rounded, color: Color(0xFF00E5FF)),
              title: const Text('Ответить', style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                widget.onReply();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded, color: Colors.white70),
              title: const Text('Копировать', style: TextStyle(color: Colors.white)),
              onTap: () async {
                Navigator.pop(ctx);
                await _copyMessage(context, parsed);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _hoverActionBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color color = Colors.white70,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1829).withValues(alpha: 0.9),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMe = widget.message.senderId == 'me';
    final parsed = ChatRichPayload.tryParse(widget.message.content);

    final quickActions = AnimatedOpacity(
      opacity: _hovered ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 140),
      child: IgnorePointer(
        ignoring: !_hovered,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _hoverActionBtn(
                icon: Icons.reply_rounded,
                tooltip: 'Ответить',
                color: const Color(0xFF00E5FF),
                onTap: widget.onReply,
              ),
              const SizedBox(width: 4),
              _hoverActionBtn(
                icon: Icons.copy_rounded,
                tooltip: 'Копировать',
                onTap: () => _copyMessage(context, parsed),
              ),
            ],
          ),
        ),
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (isMe) quickActions,
            Flexible(
              child: GestureDetector(
                onLongPress: () => _showBubbleMenu(context, parsed),
                onSecondaryTapUp: (details) =>
                    _showContextMenuAt(context, details.globalPosition, parsed),
                onHorizontalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0).abs() > 250) {
                    widget.onReply();
                  }
                },
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.78,
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: isMe ? null : Colors.white.withValues(alpha: 0.08),
                    gradient: isMe
                        ? const LinearGradient(
                            colors: [Color(0xFF7C4DFF), Color(0xFF651FFF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    border: Border.all(
                      color: isMe
                          ? const Color(0xFF7C4DFF).withValues(alpha: 0.4)
                          : Colors.white.withValues(alpha: 0.12),
                      width: 1,
                    ),
                    boxShadow: isMe
                        ? [
                            BoxShadow(
                              color: const Color(0xFF7C4DFF).withValues(alpha: 0.25),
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
                          Tooltip(
                            message: 'Ответить',
                            child: InkWell(
                              onTap: widget.onReply,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.reply_rounded,
                                  size: 13,
                                  color: isMe ? Colors.white60 : Colors.white54,
                                ),
                              ),
                            ),
                          ),
                          Tooltip(
                            message: 'Копировать',
                            child: InkWell(
                              onTap: () => _copyMessage(context, parsed),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.copy_rounded,
                                  size: 12,
                                  color: isMe ? Colors.white60 : Colors.white54,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            _formatTime(widget.message.timestamp),
                            style: TextStyle(
                              color: isMe
                                  ? Colors.white.withValues(alpha: 0.6)
                                  : Colors.white38,
                              fontSize: 9,
                            ),
                          ),
                          if (isMe) ...[
                            const SizedBox(width: 3),
                            Icon(
                              widget.message.status == MessageStatus.delivered ||
                                      widget.message.status == MessageStatus.read
                                  ? Icons.done_all
                                  : (widget.message.status == MessageStatus.sending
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
            ),
            if (!isMe) quickActions,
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
