import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

/// 通道数组（S7）：表头 + 行。
class CcyChannelTable extends StatelessWidget {
  const CcyChannelTable({super.key, required this.rows});

  final List<Map<String, Object?>> rows;

  Color _stateColor(String state) => switch (state) {
    'RUN' => T.ok,
    'DERATE' => T.warn,
    'STALE' => T.text3,
    _ => T.text2,
  };

  @override
  Widget build(BuildContext context) {
    Widget cell(String text, {double flex = 2, Color? color, bool header = false}) =>
        Expanded(
          flex: (flex * 10).round(),
          child: Text(
            text,
            style: header
                ? mono(8.5, T.text3, ls: 1.0)
                : mono(11, color ?? T.text1, ls: 0.4),
            textAlign: TextAlign.left,
          ),
        );

    return Column(
      children: [
        Row(
          children: [
            cell('CH', flex: 1, header: true),
            cell('目标', header: true),
            cell('实际', header: true),
            cell('状态', header: true),
          ],
        ),
        const SizedBox(height: 4),
        for (final row in rows) ...[
          Container(height: 1, color: T.hairSoft),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                cell('${row['id'] ?? ''}', flex: 1),
                cell('${row['target'] ?? '—'}'),
                cell('${row['actual'] ?? '—'}'),
                cell(
                  '${row['state'] ?? 'STALE'}',
                  color: _stateColor('${row['state'] ?? 'STALE'}'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
