import 'package:flutter/material.dart';

/// Отображает историю поисковых запросов с возможностью повторного поиска,
/// удаления отдельного запроса и полной очистки истории.
class SearchHistorySection extends StatelessWidget {
  final List<String> history;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onRemove;
  final VoidCallback onClearAll;
  final bool compact;

  const SearchHistorySection({
    super.key,
    required this.history,
    required this.onSelect,
    required this.onRemove,
    required this.onClearAll,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) return const SizedBox.shrink();

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.history, size: 14, color: Colors.white54),
                  SizedBox(width: 5),
                  Text(
                    'История поиска',
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: onClearAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.delete_outline, size: 13, color: Colors.white54),
                label: const Text(
                  'Очистить',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: history.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = history[index];
                return InputChip(
                  label: Text(
                    item,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  avatar: const Icon(Icons.history, size: 14, color: Color(0xFF00E5FF)),
                  backgroundColor: Colors.white.withValues(alpha: 0.07),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  deleteIcon: const Icon(Icons.close, size: 14, color: Colors.white60),
                  deleteButtonTooltipMessage: 'Удалить из истории',
                  onPressed: () => onSelect(item),
                  onDeleted: () => onRemove(item),
                );
              },
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.history, size: 16, color: Color(0xFF00E5FF)),
                  SizedBox(width: 6),
                  Text(
                    'История поиска',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: onClearAll,
                icon: const Icon(Icons.delete_outline, size: 15, color: Colors.white60),
                label: const Text(
                  'Очистить всё',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: history.length,
            itemBuilder: (context, index) {
              final item = history[index];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.history, size: 18, color: Colors.white54),
                title: Text(
                  item,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close, size: 17, color: Colors.white54),
                  tooltip: 'Удалить из истории',
                  onPressed: () => onRemove(item),
                ),
                onTap: () => onSelect(item),
              );
            },
          ),
        ),
      ],
    );
  }
}
