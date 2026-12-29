import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/type.dart';
import 'px.dart';

/// S6 只读遥测行
class TelemetryRow extends StatelessWidget {
  const TelemetryRow({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.color = T.text1,
    this.dot,
    this.stale = false,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;
  final Color? dot;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final vc = stale ? T.text3 : color;
    return Container(
      height: 30,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: T.hairSoft, width: hairline()),
        ),
      ),
      child: Row(
        children: [
          if (dot != null) ...[
            Container(width: 5, height: 5, color: stale ? T.text3 : dot),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              label,
              style: sans(11.5, stale ? T.text3 : T.text2, ls: 0.2),
            ),
          ),
          Text(value, style: mono(TS.value, vc, ls: 0.2)),
          if (unit.isNotEmpty) ...[
            const SizedBox(width: 3),
            Text(unit, style: mono(8, T.text3, ls: 0.8)),
          ],
        ],
      ),
    );
  }
}
