import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';

/// 空格触发急停。实车运动键由 M01 内的 DriveKeyboard 接收。
class Hotkeys extends StatefulWidget {
  const Hotkeys({super.key, required this.store, required this.child});
  final Store store;
  final Widget child;

  @override
  State<Hotkeys> createState() => _HotkeysState();
}

class _HotkeysState extends State<Hotkeys> {
  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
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
