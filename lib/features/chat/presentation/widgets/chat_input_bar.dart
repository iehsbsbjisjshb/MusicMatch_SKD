part of '../chat_screen.dart';

// -----------------------------------------------------------
// Поле ввода в стиле Telegram с вложениями и панелью эмодзи
// -----------------------------------------------------------
class _ChatInputBar extends StatefulWidget {
  final TextEditingController controller;
  final bool isConnected;
  final bool isAuthError;
  final bool isUploading;
  final VoidCallback onAttach;
  final VoidCallback onSend;

  const _ChatInputBar({
    required this.controller,
    required this.isConnected,
    this.isAuthError = false,
    required this.isUploading,
    required this.onAttach,
    required this.onSend,
  });

  @override
  State<_ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<_ChatInputBar> {
  bool _showEmojiPanel = false;

  static const List<String> _emojis = [
    '😀', '😂', '🥹', '😍', '🥰', '😎', '🤔', '😭',
    '🔥', '❤️', '💔', '👍', '👎', '🤝', '🙏', '👏',
    '🎵', '🎶', '🎧', '🎤', '🎸', '🎹', '✨', '💯',
    '👀', '💀', '🚀', '🎉', '⚡', '🌙', '☕', '😈',
  ];

  void _insertEmoji(String emoji) {
    final text = widget.controller.text;
    final sel = widget.controller.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, emoji);
    widget.controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141824),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_showEmojiPanel)
            Container(
              height: 132,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF10141F),
                border: Border(
                  bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
                ),
              ),
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 42,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: _emojis.length,
                itemBuilder: (context, index) {
                  final emoji = _emojis[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _insertEmoji(emoji),
                    child: Center(
                      child: Text(emoji, style: const TextStyle(fontSize: 21)),
                    ),
                  );
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  icon: Transform.rotate(
                    angle: 0.5,
                    child: Icon(
                      Icons.attach_file,
                      color: widget.isUploading
                          ? Colors.white30
                          : const Color(0xFF7D8B99),
                      size: 22,
                    ),
                  ),
                  tooltip: 'Прикрепить фото, документ, трек или анкету',
                  onPressed:
                      (widget.isConnected && !widget.isUploading) ? widget.onAttach : null,
                ),
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    cursorColor: const Color(0xFF00E5FF),
                    enabled: widget.isConnected,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => widget.onSend(),
                    decoration: InputDecoration(
                      hintText: widget.isConnected
                          ? 'Сообщение...'
                          : (widget.isAuthError
                              ? 'Сессия истекла — войдите заново'
                              : 'Подключение к серверу...'),
                      hintStyle: const TextStyle(
                        color: Color(0xFF6C7883),
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    _showEmojiPanel
                        ? Icons.keyboard_alt_outlined
                        : Icons.sentiment_satisfied_outlined,
                    color: _showEmojiPanel
                        ? const Color(0xFF00E5FF)
                        : const Color(0xFF7D8B99),
                    size: 22,
                  ),
                  tooltip: 'Эмодзи',
                  onPressed: widget.isConnected
                      ? () => setState(() => _showEmojiPanel = !_showEmojiPanel)
                      : null,
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (context, value, _) {
                    final hasText = value.text.trim().isNotEmpty;
                    return IconButton(
                      icon: Icon(
                        Icons.send_rounded,
                        color: (widget.isConnected && hasText)
                            ? const Color(0xFF00E5FF)
                            : const Color(0xFF6C7883),
                        size: 22,
                      ),
                      tooltip: 'Отправить',
                      onPressed: (widget.isConnected && hasText)
                          ? () {
                              if (_showEmojiPanel) {
                                setState(() => _showEmojiPanel = false);
                              }
                              widget.onSend();
                            }
                          : null,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
