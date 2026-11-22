import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/presentation/home_launch_gate.dart';

void main() {
  test('HomeLaunchGateNotifier waits for both menu readiness and min intro beat',
      () async {
    final notifier = HomeLaunchGateNotifier();
    addTearDown(notifier.dispose);

    expect(notifier.state.gateActive, isTrue);
    expect(notifier.state.menuReportedReady, isFalse);
    expect(notifier.state.revealStarted, isFalse);

    notifier.startVerificationWindow();
    notifier.reportSectionProgress(3, 5);
    expect(notifier.state.loadedSections, 3);
    expect(notifier.state.progress, closeTo(0.6, 0.001));
    expect(notifier.state.revealStarted, isFalse);

    // Menu reports ready before the 550ms intro beat completes
    notifier.markMenuReady();
    expect(notifier.state.menuReportedReady, isTrue);
    expect(notifier.state.progress, 1.0);
    expect(notifier.state.revealStarted, isFalse);

    // After minVerificationBeat elapses, revealStarted flips true automatically
    await Future<void>.delayed(
      HomeLaunchGateNotifier.minVerificationBeat +
          const Duration(milliseconds: 60),
    );
    expect(notifier.state.revealStarted, isTrue);

    notifier.markDismissed();
    expect(notifier.state.dismissed, isTrue);

    // Re-arming for a new session resets state cleanly
    notifier.armGate();
    expect(notifier.state.menuReportedReady, isFalse);
    expect(notifier.state.revealStarted, isFalse);
    expect(notifier.state.dismissed, isFalse);
  });

  testWidgets(
      'HomeLaunchOverlay displays progress updates and exits smoothly on reveal',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var dismissed = false;
    var currentState = const HomeLaunchState();

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Stack(
                children: [
                  HomeLaunchOverlay(
                    launchState: currentState,
                    onExitComplete: () => dismissed = true,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Подключаем музыкальные потоки...'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Progress update
    currentState = const HomeLaunchState(
      loadedSections: 3,
      totalSections: 5,
      progress: 0.6,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeLaunchOverlay(
            launchState: currentState,
            onExitComplete: () => dismissed = true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('Проверяем разделы меню (3/5)...'), findsOneWidget);

    // Menu ready + revealStarted triggers fade-out exit callback
    currentState = const HomeLaunchState(
      menuReportedReady: true,
      loadedSections: 5,
      totalSections: 5,
      progress: 1.0,
      revealStarted: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeLaunchOverlay(
            launchState: currentState,
            onExitComplete: () => dismissed = true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('Меню готово ✓'), findsOneWidget);

    // Finish the 480ms exit animation
    await tester.pump(const Duration(milliseconds: 350));
    expect(dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
