import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 枚举（S3）：每个选项独立成键，键间留 4px，右上角切角。
class CcySegmentedRow extends StatelessWidget {
  const CcySegmentedRow({
    super.key,
    required this.label,
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: mono(8.5, T.text3, ls: 1.0)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i != 0) const SizedBox(width: 4),
              Expanded(
                child: _CutKey(
                  label: options[i],
                  selected: i == selectedIndex,
                  enabled: enabled,
                  onTap: enabled && onChanged != null
                      ? () => onChanged!(i)
                      : null,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 右上角切角的按键。
class _CutKey extends StatelessWidget {
  const _CutKey({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fill = selected ? (enabled ? T.accent : T.text3) : Colors.transparent;
    final stroke = selected ? (enabled ? T.accent : T.text3) : T.hair;
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: CustomPaint(
          painter: _CutKeyPainter(fill: fill, stroke: stroke),
          child: ClipPath(
            clipper: const _CutTopRight(7),
            child: SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  label,
                  style: sans(
                    11,
                    selected ? T.text1 : (enabled ? T.text2 : T.text3),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CutTopRight extends CustomClipper<Path> {
  const _CutTopRight(this.cut);
  final double cut;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - cut, 0)
    ..lineTo(size.width, cut)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(covariant _CutTopRight oldDelegate) =>
      oldDelegate.cut != cut;
}

class _CutKeyPainter extends CustomPainter {
  const _CutKeyPainter({required this.fill, required this.stroke});
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    const cut = 7.0;
    Path path(double inset) {
      final l = inset, t = inset;
      final r = size.width - inset, b = size.height - inset;
      final c = cut - inset * 0.2929;
      return Path()
        ..moveTo(l, t)
        ..lineTo(r - c, t)
        ..lineTo(r, t + c)
        ..lineTo(r, b)
        ..lineTo(l, b)
        ..close();
    }

    if (fill.a > 0) {
      canvas.drawPath(path(0), Paint()..color = fill);
    }
    canvas.drawPath(
      path(0.5),
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _CutKeyPainter old) =>
      old.fill != fill || old.stroke != stroke;
}
