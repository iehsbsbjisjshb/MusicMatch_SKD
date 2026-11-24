// ============================================================
// ГЛОБАЛЬНЫЕ ГОРЯЧИЕ КЛАВИШИ ПЛЕЕРА (Desktop / Web)
// Space — пауза/пуск, ←/→ — перемотка ±5с, M — mute
// Автоматически игнорируются при фокусе в текстовом поле.
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'player_provider.dart';

class PlayerKeyboardHandler extends ConsumerStatefulWidget {
  final Widget child;

  const PlayerKeyboardHandler({super.key, required this.child});

  @override
  ConsumerState<PlayerKeyboardHandler> createState() =>
      _PlayerKeyboardHandlerState();
}

class _PlayerKeyboardHandlerState extends ConsumerState<PlayerKeyboardHandler> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _isTypingInTextField() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (event is! KeyDownEvent) return false;
    if (_isTypingInTextField()) return false;

    // Не перехватываем сочетания с Ctrl/Alt/Meta (например, копирование/вкладка)
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return false;
    }

    final playerState = ref.read(playerProvider);
    if (!playerState.hasTrack) return false;

    final notifier = ref.read(playerProvider.notifier);
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.space) {
      notifier.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      notifier.seekBy(const Duration(seconds: 5));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      notifier.seekBy(const Duration(seconds: -5));
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      notifier.toggleMute();
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
