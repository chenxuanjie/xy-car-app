import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';

const double _hair = 1;

/// 通用切角按钮：主操作 primary，次要为灰底。
class CcyButton extends StatelessWidget {
  const CcyButton({
    super.key,
    required this.label,
    this.onTap,
    this.primary = false,
    this.icon,
    this.height = 26,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: primary
                ? T.accent.withValues(alpha: enabled ? 0.38 : 0.12)
                : T.raised,
            border: Border.all(
              color: primary && enabled ? T.accentEdge : T.hair,
              width: _hair,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: enabled ? T.text2 : T.text3),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: sans(TS.caption, enabled ? T.text1 : T.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 切角方形开关（与设置页/弹窗一致）。
class CcySwitch extends StatelessWidget {
  const CcySwitch({
    super.key,
    required this.on,
    required this.onChanged,
  });

  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return GestureDetector(
      onTap: enabled ? () => onChanged!(!on) : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Container(
          width: 38,
          height: 18,
          padding: const EdgeInsets.all(2),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: on ? T.accent.withValues(alpha: 0.38) : T.slot,
            border: Border.all(
              color: on && enabled ? T.accentEdge : T.hair,
              width: _hair,
            ),
          ),
          child: Container(
            width: 14,
            height: 12,
            color: on ? T.accent : T.text3,
          ),
        ),
      ),
    );
  }
}

/// 一行「标签 + 开关」。
class CcySwitchRow extends StatelessWidget {
  const CcySwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: sans(TS.caption, onChanged == null ? T.text3 : T.text2),
            ),
          ),
          CcySwitch(on: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
