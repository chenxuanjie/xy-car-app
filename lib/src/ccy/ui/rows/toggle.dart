import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 布尔（S4）：胶囊轨道 + 圆形滑块。
class CcyPillSwitch extends StatelessWidget {
  const CcyPillSwitch({
    super.key,
    required this.on,
    required this.onChanged,
    this.enabled = true,
  });

  final bool on;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final interactive = enabled && onChanged != null;
    return GestureDetector(
      onTap: interactive ? () => onChanged!(!on) : null,
      child: MouseRegion(
        cursor:
            interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          width: 38,
          height: 21,
          decoration: BoxDecoration(
            color: on ? T.accent : T.grid,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: interactive ? Colors.transparent : T.hair,
              width: 1,
            ),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 15,
              height: 15,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: on ? T.text1 : T.text2,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
