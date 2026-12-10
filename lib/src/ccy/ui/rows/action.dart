import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 瞬时触发（S5）：整行按钮；destructive 用红描边 + 红字。
class CcyActionButton extends StatelessWidget {
  const CcyActionButton({
    super.key,
    required this.label,
    this.hint,
    this.danger = false,
    this.onTap,
  });

  final String label;
  final String? hint;
  final bool danger;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = danger ? T.danger : T.text1;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: danger ? const Color(0x1ADE5B5B) : T.raised,
            border: Border.all(
              color: danger ? T.danger : T.hair,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: mono(11, enabled ? color : T.text3, ls: 0.6),
                ),
              ),
              if (hint != null)
                Text(
                  hint!,
                  style: mono(8.5, danger ? T.danger : T.text3, ls: 1.2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
