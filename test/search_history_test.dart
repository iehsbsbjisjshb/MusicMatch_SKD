import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/features/player/presentation/search_history_provider.dart';
import 'package:musicmatch/features/player/presentation/widgets/search_history_section.dart';

void main() {
  test('SearchHistoryNotifier adds, deduplicates, caps, removes, and clears queries', () {
    final notifier = SearchHistoryNotifier(userId: 'u_hist');

    notifier.addQuery('   ');
    expect(notifier.state, isEmpty);

    notifier.addQuery('Daft Punk');
    notifier.addQuery('Phonk');
    notifier.addQuery('daft punk');
    expect(notifier.state, ['daft punk', 'Phonk']);

    for (var i = 0; i < 20; i++) {
      notifier.addQuery('Query $i');
    }
    expect(notifier.state.length, maxSearchHistoryItems);
    expect(notifier.state.first, 'Query 19');

    notifier.removeQuery('query 19');
    expect(notifier.state.contains('Query 19'), isFalse);

    notifier.clearAll();
    expect(notifier.state, isEmpty);
  });

  testWidgets('SearchHistorySection supports selecting, removing single item, and clearing all', (tester) async {
    String? selected;
    String? removed;
    var cleared = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchHistorySection(
            history: const ['Daft Punk', 'Кино'],
            compact: true,
            onSelect: (q) => selected = q,
            onRemove: (q) => removed = q,
            onClearAll: () => cleared = true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Daft Punk'));
    expect(selected, 'Daft Punk');

    await tester.tap(find.byIcon(Icons.close).first);
    expect(removed, 'Daft Punk');

    await tester.tap(find.text('Очистить'));
    expect(cleared, isTrue);
  });

  testWidgets('SearchHistorySection collapses and expands on header tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchHistorySection(
            history: const ['Daft Punk', 'Кино'],
            compact: true,
            initiallyExpanded: false,
            onSelect: (_) {},
            onRemove: (_) {},
            onClearAll: () {},
          ),
        ),
      ),
    );

    expect(find.text('История поиска'), findsOneWidget);
    expect(find.text('Очистить'), findsNothing);

    await tester.tap(find.text('История поиска'));
    await tester.pumpAndSettle();

    expect(find.text('Очистить'), findsOneWidget);
    expect(find.text('Daft Punk'), findsOneWidget);
  });
}
