import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';

/// W/S 仅用于演示。实车运动键由 M01 内的 DriveKeyboard 接收。
class Hotkeys extends StatefulWidget {
  const Hotkeys({super.key, required this.store, required this.child});
  final Store store;
  final Widget child;

  @override
  State<Hotkeys> createState() => _HotkeysState();
}

class _HotkeysState extends State<Hotkeys> {
  static const double kStep = 0.6;

  void _speed(double v) {
    final sel = widget.store.selected;
    widget.store.send(
      'set_speed',
      {if (sel != null) 'module_identity': sel.identity, 'value': v},
      track: false,
      logTx: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (widget.store.isDemo && k == LogicalKeyboardKey.keyW) {
          _speed(kStep);
          return KeyEventResult.handled;
        }
        if (widget.store.isDemo && k == LogicalKeyboardKey.keyS) {
          _speed(-kStep);
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.space) {
          widget.store.eStop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: widget.child,
    );
  }
}
