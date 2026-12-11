import 'package:flutter/material.dart';

import '../ccy/ui/option_row.dart';

export '../ccy/ui/option_row.dart' show CcyChoice;

/// Shares the choices and callback between the classic and CCY settings.
class StationOptionRow<T> extends StatelessWidget {
  const StationOptionRow({
    super.key,
    required this.ccy,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.controlKey,
    this.hint,
    this.disabledMessage,
  });

  final bool ccy;
  final Key? controlKey;
  final String label;
  final T? value;
  final List<CcyChoice<T>> choices;
  final ValueChanged<T>? onChanged;
  final String? hint;
  final String? disabledMessage;

  @override
  Widget build(BuildContext context) {
    Widget withFeedback(Widget control) {
      final reason = disabledMessage;
      return onChanged == null && reason != null && reason.isNotEmpty
          ? Tooltip(message: reason, child: control)
          : control;
    }

    return ccy
        ? withFeedback(
            CcyOptionRow<T>(
              key: controlKey,
              label: label,
              value: value,
              choices: choices,
              onChanged: onChanged,
              hint: hint,
            ),
          )
        : ListTile(
            title: Text(label),
            subtitle: withFeedback(
              DropdownButton<T>(
                key: controlKey,
                isExpanded: true,
                value: value,
                hint: hint == null ? null : Text(hint!),
                items: [
                  for (final choice in choices)
                    DropdownMenuItem(
                      value: choice.value,
                      child: Text(choice.label),
                    ),
                ],
                onChanged: onChanged == null
                    ? null
                    : (value) {
                        if (value != null) onChanged!(value);
                      },
              ),
            ),
          );
  }
}
