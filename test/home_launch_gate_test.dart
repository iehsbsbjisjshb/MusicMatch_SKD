import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/presentation/home_launch_gate.dart';

void main() {
  test('HomeLaunchGateNotifier waits for both menu readiness and showcase beat',
      () async {
    final notifier = HomeLaunchGateNotifier();
    addTearDown(notifier.dispose);

    expect(notifier.state.gateActive, isTrue);
    expect(notifier.state.menuReportedReady, isFalse);
    expect(notifier.state.revealStarted, isFalse);

    notifier.startVerificationWindow();

    // Menu reports ready before the 700ms showcase beat completes
    notifier.markMenuReady();
    expect(notifier.state.menuReportedReady, isTrue);
    expect(notifier.state.revealStarted, isFalse);

    // After minShowcaseBeat elapses, revealStarted flips true automatically
    await Future<void>.delayed(
      HomeLaunchGateNotifier.minShowcaseBeat +
          const Duration(milliseconds: 80),
    );
    expect(notifier.state.revealStarted, isTrue);

    notifier.markDismissed();
    expect(notifier.state.dismissed, isTrue);

    // Re-arming resets cleanly for a new session
    notifier.armGate();
    expect(notifier.state.menuReportedReady, isFalse);
    expect(notifier.state.revealStarted, isFalse);
    expect(notifier.state.dismissed, isFalse);
  });

  testWidgets(
      'HomeLaunchOverlay renders static sonic orbit animation and exits smoothly on reveal',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var dismissed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              HomeLaunchOverlay(
                revealStarted: false,
                onExitComplete: () => dismissed = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('MusicMatch'), findsOneWidget);
    expect(find.text('Твой музыкальный мир'), findsOneWidget);
    expect(dismissed, isFalse);
    expect(tester.takeException(), isNull);

    // Trigger reveal fade-out transition
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeLaunchOverlay(
            revealStarted: true,
            onExitComplete: () => dismissed = true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));

    expect(dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
