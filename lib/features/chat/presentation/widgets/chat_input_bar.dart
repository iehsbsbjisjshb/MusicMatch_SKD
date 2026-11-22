part of '../chat_screen.dart';

// -----------------------------------------------------------
// Поле ввода с кнопкой отправки
// -----------------------------------------------------------
class _ChatInputBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xEE121024),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        8,
        8,
        12,
        MediaQuery.of(context).viewInsets.bottom + 8,
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              Icons.attach_file,
              color: isUploading ? Colors.white30 : const Color(0xFF00E5FF),
              size: 22,
            ),
            tooltip: 'Прикрепить фото, документ, трек или анкету',
            onPressed: (isConnected && !isUploading) ? onAttach : null,
          ),
          Expanded(
            child: TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              enabled: isConnected,
              decoration: InputDecoration(
                hintText: isConnected
                    ? 'Сообщение...'
                    : (isAuthError
                        ? 'Сессия истекла — войдите заново'
                        : 'Подключение к серверу...'),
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
