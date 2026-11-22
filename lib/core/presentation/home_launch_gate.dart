import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/auth_service.dart';

class HomeLaunchState {
  /// Whether the post-login verification curtain is active for the current session.
  final bool gateActive;

  /// True once HomeScreen confirms all initial sections settled + post-frame laid out.
  final bool menuReportedReady;

  /// Real section completion ratio reported by HomeScreen (0.0 .. 1.0).
  final double progress;

  /// Number of music sections loaded so far.
  final int loadedSections;

  /// Total number of music sections HomeScreen checks before revealing.
  final int totalSections;

  /// True when both [menuReportedReady] is true AND the short intro beat completed.
  final bool revealStarted;

  /// True once the cross-fade reveal animation has completed and the overlay can unmount.
  final bool dismissed;

  const HomeLaunchState({
    this.gateActive = true,
    this.menuReportedReady = false,
    this.progress = 0.0,
    this.loadedSections = 0,
    this.totalSections = 5,
    this.revealStarted = false,
    this.dismissed = false,
  });

  HomeLaunchState copyWith({
    bool? gateActive,
    bool? menuReportedReady,
    double? progress,
    int? loadedSections,
    int? totalSections,
    bool? revealStarted,
    bool? dismissed,
  }) {
    return HomeLaunchState(
      gateActive: gateActive ?? this.gateActive,
      menuReportedReady: menuReportedReady ?? this.menuReportedReady,
      progress: progress ?? this.progress,
      loadedSections: loadedSections ?? this.loadedSections,
      totalSections: totalSections ?? this.totalSections,
      revealStarted: revealStarted ?? this.revealStarted,
      dismissed: dismissed ?? this.dismissed,
    );
  }
}

class HomeLaunchGateNotifier extends StateNotifier<HomeLaunchState> {
  static const Duration minVerificationBeat = Duration(milliseconds: 550);
  static const Duration maxWaitTimeout = Duration(seconds: 6);

  bool _minBeatElapsed = false;
  Timer? _minBeatTimer;
  Timer? _safetyTimer;

  HomeLaunchGateNotifier() : super(const HomeLaunchState());

  void _cancelTimers() {
    _minBeatTimer?.cancel();
    _minBeatTimer = null;
    _safetyTimer?.cancel();
    _safetyTimer = null;
  }

  /// Arms the verification overlay (called on fresh login/register or logout).
  void armGate() {
    _cancelTimers();
    _minBeatElapsed = false;
    state = const HomeLaunchState();
  }

  /// Called when MainScaffold displays the verification overlay for /home.
  void startVerificationWindow() {
    if (!state.gateActive || state.dismissed || state.revealStarted) return;
    if (_minBeatTimer != null || _safetyTimer != null) return;

    _minBeatElapsed = false;
    _minBeatTimer = Timer(minVerificationBeat, () {
      _minBeatElapsed = true;
      _tryStartReveal();
    });

    // Fallback safety timer in case an external music source stalls on offline networks.
    _safetyTimer = Timer(maxWaitTimeout, () {
      if (!state.menuReportedReady) {
        markMenuReady();
      }
    });
  }

  /// Called by HomeScreen as each initial section completes.
  void reportSectionProgress(int loaded, int total) {
    if (!state.gateActive || state.dismissed) return;
    final safeTotal = total <= 0 ? 1 : total;
    final ratio = (loaded / safeTotal).clamp(0.0, 1.0);
    state = state.copyWith(
      loadedSections: loaded,
      totalSections: safeTotal,
      progress: math.max(state.progress, ratio),
    );
  }

  /// Called by HomeScreen once all feeds have settled and the first layout frame built.
  void markMenuReady() {
    if (!state.gateActive || state.dismissed) return;
    if (!state.menuReportedReady) {
      state = state.copyWith(
        menuReportedReady: true,
        loadedSections: state.totalSections,
        progress: 1.0,
      );
    }
    _tryStartReveal();
  }

  /// Releases the gate immediately when user lands on a non-Home route or deep-link.
  void skipGate() {
    _cancelTimers();
    state = state.copyWith(
      gateActive: false,
      menuReportedReady: true,
      progress: 1.0,
      revealStarted: true,
      dismissed: true,
    );
  }

  void markDismissed() {
    _cancelTimers();
    if (!state.dismissed) {
      state = state.copyWith(dismissed: true, revealStarted: true);
    }
  }

  void _tryStartReveal() {
    if (state.menuReportedReady && _minBeatElapsed && !state.revealStarted) {
      _cancelTimers();
      state = state.copyWith(revealStarted: true);
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }
}

final homeLaunchGateProvider =
    StateNotifierProvider<HomeLaunchGateNotifier, HomeLaunchState>((ref) {
  final notifier = HomeLaunchGateNotifier();
  String? lastUserId = ref.read(authUserProvider)?.userId;

  ref.listen<AuthUser?>(authUserProvider, (prev, next) {
    final nextId = next?.userId;
    if (next == null) {
      lastUserId = null;
      notifier.armGate();
    } else if (lastUserId != nextId) {
      lastUserId = nextId;
      notifier.armGate();
    }
  });

  return notifier;
});

/// Animated launch overlay that verifies HomeScreen readiness and fades away smoothly
/// once the main menu reports that it has finished loading.
class HomeLaunchOverlay extends StatefulWidget {
  final HomeLaunchState launchState;
  final VoidCallback onExitComplete;

  const HomeLaunchOverlay({
    super.key,
    required this.launchState,
    required this.onExitComplete,
  });

  @override
  State<HomeLaunchOverlay> createState() => _HomeLaunchOverlayState();
}

class _HomeLaunchOverlayState extends State<HomeLaunchOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final AnimationController _exitCtrl;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _exitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _exitCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onExitComplete();
      }
    });

    if (widget.launchState.revealStarted) {
      _triggerExit();
    }
  }

  @override
  void didUpdateWidget(covariant HomeLaunchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.launchState.revealStarted && !_exiting) {
      _triggerExit();
    }
  }

  void _triggerExit() {
    if (_exiting) return;
    _exiting = true;
    _exitCtrl.forward();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _exitCtrl.dispose();
    super.dispose();
  }

  String _statusLabel(HomeLaunchState s) {
    if (s.menuReportedReady || s.revealStarted) {
      return 'Меню готово ✓';
    }
    if (s.loadedSections == 0) {
      return 'Подключаем музыкальные потоки...';
    }
    return 'Проверяем разделы меню (${s.loadedSections}/${s.totalSections})...';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.launchState;
    final exitAnim = CurvedAnimation(
      parent: _exitCtrl,
      curve: Curves.easeInOutCubic,
    );

    return IgnorePointer(
      ignoring: _exiting || s.revealStarted,
      child: AnimatedBuilder(
        animation: exitAnim,
        builder: (context, child) {
          final opacity = (1.0 - exitAnim.value).clamp(0.0, 1.0);
          final scale = 1.0 + 0.04 * exitAnim.value;
          return Opacity(
            opacity: opacity,
            child: Transform.scale(scale: scale, child: child),
          );
        },
        child: Container(
          color: const Color(0xFF070811),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (_, __) {
                        return _AudioScannerOrb(
                          t: _pulseCtrl.value,
                          ready: s.menuReportedReady,
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'MusicMatch',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Row(
                        key: ValueKey(_statusLabel(s)),
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: s.menuReportedReady
                                  ? const Color(0xFF1ED760)
                                  : const Color(0xFF00E5FF),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _statusLabel(s),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: s.menuReportedReady
                                    ? const Color(0xFF1ED760)
                                    : Colors.white.withValues(alpha: 0.78),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 5,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                begin: 0.12,
                                end: s.progress.clamp(0.12, 1.0),
                              ),
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                              builder: (_, value, __) {
                                return FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: value,
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Color(0xFF7C4DFF),
                                          Color(0xFF00E5FF),
                                          Color(0xFF1ED760),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AudioScannerOrb extends StatelessWidget {
  final double t;
  final bool ready;

  const _AudioScannerOrb({required this.t, required this.ready});

  @override
  Widget build(BuildContext context) {
    final ringScale = 1.0 + 0.14 * math.sin(t * math.pi * 2);
    final accent = ready ? const Color(0xFF1ED760) : const Color(0xFF00E5FF);

    return SizedBox(
      width: 112,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.scale(
            scale: ringScale,
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: accent.withValues(alpha: 0.28),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.22),
                    blurRadius: 28,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
          ),
          Transform.rotate(
            angle: t * math.pi * 2,
            child: CustomPaint(
              size: const Size(86, 86),
              painter: _ArcScannerPainter(accent: accent),
            ),
          ),
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF7C4DFF),
                  Color(0xFF00C2FF),
                  Color(0xFF1ED760),
                ],
              ),
            ),
            child: ready
                ? const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 32,
                  )
                : _EqualizerBars(t: t),
          ),
        ],
      ),
    );
  }
}

class _EqualizerBars extends StatelessWidget {
  final double t;

  const _EqualizerBars({required this.t});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List.generate(4, (i) {
        final phase = t * math.pi * 2 + i * 1.1;
        final h = 10.0 + 14.0 * (0.5 + 0.5 * math.sin(phase));
        return Container(
          width: 4,
          height: h,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
          ),
        );
      }),
    );
  }
}

class _ArcScannerPainter extends CustomPainter {
  final Color accent;

  const _ArcScannerPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [
          accent.withValues(alpha: 0.0),
          accent.withValues(alpha: 0.9),
          const Color(0xFF7C4DFF),
        ],
      ).createShader(rect);

    canvas.drawArc(
      rect.deflate(2),
      0,
      math.pi * 1.45,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ArcScannerPainter oldDelegate) =>
      oldDelegate.accent != accent;
}
