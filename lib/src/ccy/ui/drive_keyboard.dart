import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/drive_card_runtime.dart';
import '../data/chassis_motion.dart';
import '../theme/tokens.dart';

/// Only a deliberate click on this field captures drive keys.
class DriveKeyboard extends StatefulWidget {
  const DriveKeyboard(this.runtime, {super.key});
  final DriveCardRuntime runtime;
  @override
  State<DriveKeyboard> createState() => _DriveKeyboardState();
}

class _DriveKeyboardState extends State<DriveKeyboard>
    with WidgetsBindingObserver {
  static const source = MotionSource.keyboard;
  static final bindings = {
    PhysicalKeyboardKey.keyW: 'W',
    PhysicalKeyboardKey.keyS: 'S',
    PhysicalKeyboardKey.keyA: 'A',
    PhysicalKeyboardKey.keyD: 'D',
    PhysicalKeyboardKey.keyQ: 'Q',
    PhysicalKeyboardKey.keyE: 'E',
  };
  final focus = FocusNode(skipTraversal: true);
  final pressed = <String>{};
  DriveCardRuntime get drive => widget.runtime;
  bool focused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _leave() {
    pressed.clear();
    drive.endMotion(source);
    if (focus.hasFocus) focus.unfocus();
  }

  @override
  void didUpdateWidget(DriveKeyboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != drive) oldWidget.runtime.endMotion(source);
    if (oldWidget.runtime != drive ||
        !drive.fresh ||
        drive.latched ||
        !drive.permitted ||
        (pressed.isNotEmpty && !drive.owns(source))) {
      _leave();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _leave();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    drive.endMotion(source);
    focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    const handled = KeyEventResult.handled;
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (event.physicalKey == PhysicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        drive.emergency(true);
        _leave();
      }
      return handled;
    }
    final key = bindings[event.physicalKey];
    final keyboard = HardwareKeyboard.instance;
    if (event.synthesized ||
        key == null ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      _leave();
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent) return handled;
    if (event is KeyDownEvent) {
      if (pressed.isEmpty && !drive.beginMotion(source)) return handled;
      pressed.add(key);
    } else if (!pressed.remove(key)) {
      return handled;
    }
    if (pressed.isEmpty) {
      drive.endMotion(source);
    } else {
      double axis(String plus, String minus) =>
          (pressed.contains(plus) ? 1.0 : 0.0) -
          (pressed.contains(minus) ? 1.0 : 0.0);
      drive.updateMotion(
        source,
        ChassisMotion(axis('D', 'A'), axis('W', 'S'), axis('Q', 'E')),
      );
    }
    setState(() {});
    return handled;
  }

  @override
  Widget build(BuildContext context) {
    final ready = drive.canBegin && drive.available('track');
    final color = focused
        ? T.accent
        : ready
        ? T.text1
        : T.text3;
    final keys = pressed.isEmpty ? '键盘控制' : pressed.join(' + ');
    return TapRegion(
      onTapOutside: (_) => _leave(),
      child: Focus(
        focusNode: focus,
        onFocusChange: (value) {
          if (!value) _leave();
          if (mounted) setState(() => focused = value);
        },
        onKeyEvent: _key,
        child: GestureDetector(
          onTap: focused
              ? _leave
              : ready
              ? focus.requestFocus
              : null,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(color: focused ? T.accent : T.hair),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  focused ? '$keys  ·  空格急停' : '点击启用键盘控制',
                  style: sans(11, color),
                ),
                const SizedBox(height: 4),
                Text('WASD 平移   Q / E 左旋、右旋', style: sans(10, T.text2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
