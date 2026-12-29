import 'package:flutter/foundation.dart';

import 'layout_validator.dart';
import 'module_config.dart';

/// 设计器的编辑草稿：纯数据，可单测，不依赖 Flutter 组件。
class LayoutDraft extends ChangeNotifier {
  LayoutDraft({
    required this.capabilities,
    required Map<String, Object?> schemaJson,
    required Map<String, Object?> layoutJson,
    this.cardId = 'main',
    this.readouts,
    this.fixedCount = 0,
    this.runtimeVersion = '1.0.0',
  }) : _schemaJson = schemaJson {
    _title = layoutJson['title'] as String? ?? capabilities.title;
    final layout = parseLayout(layoutJson);
    final card = cardId == 'main'
        ? layout.cards.firstOrNull
        : layout.cards.where((c) => c.id == cardId).firstOrNull;
    if (card != null) _controls.addAll(card.controls);
    _revalidate();
  }

  final String cardId;
  final int fixedCount;
  final Set<String>? readouts;
  final Capabilities capabilities;
  final Map<String, Object?> _schemaJson;
  final String runtimeVersion;

  final List<ModuleControl> _controls = [];
  String _title = '';
  LayoutValidation _validation = const LayoutValidation([]);
  int? _selectedIndex;

  String get title => _title;
  List<ModuleControl> get controls => List.unmodifiable(_controls);
  LayoutValidation get validation => _validation;
  int? get selectedIndex => _selectedIndex;
  ModuleControl? get selected =>
      _selectedIndex == null || _selectedIndex! >= _controls.length
      ? null
      : _controls[_selectedIndex!];

  /// 当前 kind 可绑定的参数（按形状过滤），用于检查器的下拉。
  List<String> bindingsFor(String kind) {
    if (kind == 'readout' && readouts != null) return readouts!.toList();
    return [
      for (final cap in capabilities.properties.values)
        if (_accepts(kind, cap)) cap.id,
    ];
  }

  static bool _accepts(String kind, Capability cap) => switch (kind) {
    'slider' || 'slider_bipolar' => cap.isNumeric,
    'toggle' => cap.isBoolean,
    'segmented' => cap.isEnum,
    'vector2' => cap.isVector2,
    'channels' => cap.isChannels,
    'threshold' => cap.isRangePair,
    'readout' => true,
    _ => false,
  };

  /// 给新控件挑一个没被占用的默认绑定。
  String? _firstFreeBinding(String kind) {
    final used = {for (final c in _controls) c.binding};
    for (final candidate in bindingsFor(kind)) {
      if (!used.contains(candidate)) return candidate;
    }
    return bindingsFor(kind).firstOrNull;
  }

  void add(String kind, {String? bindTo}) {
    if (readouts != null &&
        (kind != 'readout' || !readouts!.contains(bindTo))) {
      return;
    }
    final binding = bindTo ?? _firstFreeBinding(kind);
    _controls.add(
      ModuleControl(
        kind: kind,
        binding: kind == 'action' ? null : binding,
        action: kind == 'action' ? capabilities.actions.keys.firstOrNull : null,
        label: kind == 'action'
            ? capabilities.actions.values.firstOrNull?.title
            : (binding == null
                  ? null
                  : capabilities.properties[binding]?.title),
      ),
    );
    _selectedIndex = _controls.length - 1;
    _revalidate();
    notifyListeners();
  }

  void removeAt(int index) {
    if (index < fixedCount || index >= _controls.length) return;
    if (readouts != null && _controls[index].kind != 'readout') return;
    _controls.removeAt(index);
    if (_selectedIndex != null && _selectedIndex! >= index) {
      _selectedIndex = _controls.isEmpty
          ? null
          : (_selectedIndex! - 1).clamp(0, _controls.length - 1);
    }
    _revalidate();
    notifyListeners();
  }

  void move(int index, int delta) {
    final target = index + delta;
    if (index < 0 || index >= _controls.length) return;
    if (index < fixedCount ||
        target < fixedCount ||
        target >= _controls.length) {
      return;
    }
    final item = _controls.removeAt(index);
    _controls.insert(target, item);
    _selectedIndex = target;
    _revalidate();
    notifyListeners();
  }

  /// 拖动时用对象本身定位，避免列表重排后索引漂移。
  int indexOfControl(ModuleControl control) => _controls.indexOf(control);

  void select(int? index) {
    _selectedIndex = index;
    notifyListeners();
  }

  void updateBinding(String? binding) {
    final index = _selectedIndex;
    if (index == null || index < fixedCount) return;
    if (readouts != null && _controls[index].kind != 'readout') return;
    final control = _controls[index];
    _controls[index] = ModuleControl(
      kind: control.kind,
      binding: binding,
      action: control.action,
      label: binding == null
          ? control.label
          : capabilities.properties[binding]?.title,
    );
    _revalidate();
    notifyListeners();
  }

  void updateAction(String? actionId) {
    final index = _selectedIndex;
    if (index == null || index < fixedCount) return;
    if (readouts != null && _controls[index].kind != 'readout') return;
    final control = _controls[index];
    _controls[index] = ModuleControl(
      kind: control.kind,
      binding: control.binding,
      action: actionId,
      label: actionId == null
          ? control.label
          : capabilities.actions[actionId]?.title,
    );
    _revalidate();
    notifyListeners();
  }

  void updateLabel(String? label) {
    final index = _selectedIndex;
    if (index == null || index < fixedCount) return;
    if (readouts != null && _controls[index].kind != 'readout') return;
    final control = _controls[index];
    _controls[index] = ModuleControl(
      kind: control.kind,
      binding: control.binding,
      action: control.action,
      label: (label == null || label.isEmpty) ? null : label,
    );
    _revalidate();
    notifyListeners();
  }

  void rename(String title) {
    _title = title;
    notifyListeners();
  }

  Map<String, Object?> toJson() => {
    'version': 1,
    'minRuntime': '1.0.0',
    'module': capabilities.id,
    'title': _title,
    'cards': [
      {
        'id': cardId,
        'controls': [
          for (final c in _controls)
            {
              'kind': c.kind,
              if (c.binding != null) 'binding': c.binding,
              if (c.action != null) 'action': c.action,
              if (c.label != null) 'label': c.label,
            },
        ],
      },
    ],
  };

  void _revalidate() {
    _validation = const LayoutValidator().validate(
      layoutJson: toJson(),
      schemaJson: _schemaJson,
      capabilities: capabilities,
      runtimeVersion: runtimeVersion,
    );
  }
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

extension on Iterable<String> {
  String? get firstOrNull => isEmpty ? null : first;
}
