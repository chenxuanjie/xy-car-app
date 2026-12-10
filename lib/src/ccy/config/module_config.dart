import 'dart:convert';

import 'card_runtime.dart';

/// 能力清单（capabilities.json）：设备「能做什么」。
class Capabilities {
  const Capabilities({
    required this.id,
    required this.title,
    required this.version,
    required this.properties,
    required this.actions,
  });

  final String id;
  final String title;
  final int version;
  final Map<String, Capability> properties;
  final Map<String, CapabilityAction> actions;

  static Capabilities parse(Map<String, Object?> json) {
    final props = <String, Capability>{};
    final rawProps = json['properties'];
    if (rawProps is Map) {
      rawProps.forEach((key, value) {
        if (value is Map) {
          props['$key'] = Capability.parse('$key', value.cast<String, Object?>());
        }
      });
    }
    final actions = <String, CapabilityAction>{};
    final rawActions = json['actions'];
    if (rawActions is Map) {
      rawActions.forEach((key, value) {
        if (value is Map) {
          actions['$key'] = CapabilityAction.parse('$key', value.cast<String, Object?>());
        }
      });
    }
    return Capabilities(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      properties: props,
      actions: actions,
    );
  }
}

class Capability {
  const Capability({
    required this.id,
    required this.type,
    required this.title,
    this.unit,
    this.minimum,
    this.maximum,
    this.step,
    this.readOnly = false,
    this.enumValues = const [],
    this.enumNames = const [],
  });

  final String id;
  final String type; // number / integer / boolean / string
  final String title;
  final String? unit;
  final double? minimum;
  final double? maximum;
  final double? step;
  final bool readOnly;
  final List<String> enumValues;
  final List<String> enumNames;

  bool get isNumeric => type == 'number' || type == 'integer';
  bool get isBoolean => type == 'boolean';
  bool get isEnum => type == 'string' && enumValues.isNotEmpty;
  bool get isVector2 => type == 'vector2';
  bool get isChannels => type == 'array';
  bool get isRangePair => type == 'range_pair';

  static Capability parse(String id, Map<String, Object?> json) {
    final rawEnum = json['enum'];
    final rawNames = json['enumNames'];
    return Capability(
      id: id,
      type: json['type'] as String? ?? 'string',
      title: json['title'] as String? ?? id,
      unit: json['unit'] as String?,
      minimum: (json['minimum'] as num?)?.toDouble(),
      maximum: (json['maximum'] as num?)?.toDouble(),
      step: (json['multipleOf'] as num?)?.toDouble(),
      readOnly: json['readOnly'] == true,
      enumValues: rawEnum is List ? rawEnum.map((e) => '$e').toList() : const [],
      enumNames: rawNames is List ? rawNames.map((e) => '$e').toList() : const [],
    );
  }
}

class CapabilityAction {
  const CapabilityAction({
    required this.id,
    required this.title,
    this.danger = false,
    this.hold = false,
    this.confirm = false,
  });

  final String id;
  final String title;
  final bool danger;
  final bool hold;
  final bool confirm;

  static CapabilityAction parse(String id, Map<String, Object?> json) => CapabilityAction(
    id: id,
    title: json['title'] as String? ?? id,
    danger: json['danger'] == true,
    hold: json['hold'] == true,
    confirm: json['confirm'] == true,
  );
}

/// 布局定义（layout.json）：卡「长什么样」。
class ModuleLayout {
  const ModuleLayout({
    required this.version,
    required this.moduleId,
    required this.cards,
    this.minRuntime,
    this.title,
  });

  final int version;
  final String moduleId;
  final String? minRuntime;
  final String? title;
  final List<ModuleCard> cards;
}

class ModuleCard {
  const ModuleCard({required this.id, required this.controls});
  final String id;
  final List<ModuleControl> controls;
}

class ModuleControl {
  const ModuleControl({
    required this.kind,
    this.binding,
    this.action,
    this.label,
  });

  final String kind;
  final String? binding;
  final String? action;
  final String? label;
}

const Set<String> kControlKinds = {
  'slider',
  'slider_bipolar',
  'vector2',
  'segmented',
  'toggle',
  'readout',
  'channels',
  'threshold',
  'action',
};

/// 把原始的 JSON 解成强类型模型（不做校验，校验在 layout_validator 里）。
ModuleLayout parseLayout(Map<String, Object?> json) {
  final cards = <ModuleCard>[];
  final rawCards = json['cards'];
  if (rawCards is List) {
    for (final rawCard in rawCards) {
      if (rawCard is! Map) continue;
      final controls = <ModuleControl>[];
      final rawControls = rawCard['controls'];
      if (rawControls is List) {
        for (final raw in rawControls) {
          if (raw is! Map) continue;
          controls.add(
            ModuleControl(
              kind: raw['kind'] as String? ?? '',
              binding: raw['binding'] as String?,
              action: raw['action'] as String?,
              label: raw['label'] as String?,
            ),
          );
        }
      }
      cards.add(
        ModuleCard(id: rawCard['id'] as String? ?? '', controls: controls),
      );
    }
  }
  return ModuleLayout(
    version: (json['version'] as num?)?.toInt() ?? 0,
    moduleId: json['module'] as String? ?? '',
    minRuntime: json['minRuntime'] as String?,
    title: json['title'] as String?,
    cards: cards,
  );
}

/// 极小的演示运行时：真实项目里由 StoreCardRuntime 替代。
class ModuleRuntime extends CardRuntime {
  ModuleRuntime(this.capabilities) {
    for (final entry in capabilities.properties.entries) {
      values[entry.key] = switch (entry.value.type) {
        'boolean' => false,
        'number' || 'integer' =>
          ((entry.value.minimum ?? 0) + (entry.value.maximum ?? 0)) / 2,
        'vector2' => <String, double>{'x': 0, 'y': 0},
        'array' => <Map<String, Object?>>[],
        'range_pair' => () {
          final lo = entry.value.minimum ?? 0;
          final hi = entry.value.maximum ?? 1;
          return <String, double>{
            'low': lo + (hi - lo) * 0.4,
            'high': lo + (hi - lo) * 0.6,
          };
        }(),
        _ => entry.value.enumValues.isEmpty ? '' : entry.value.enumValues.first,
      };
    }
  }

  final Capabilities capabilities;
  final Map<String, Object?> values = {};
  String? lastAction;

  @override
  double number(String id) => (values[id] as num?)?.toDouble() ?? 0;
  @override
  bool flag(String id) => values[id] == true;
  @override
  String text(String id) => '${values[id] ?? ''}';

  @override
  void setNumber(String id, double value) {
    values[id] = value;
    notifyListeners();
  }

  @override
  void setFlag(String id, bool value) {
    values[id] = value;
    notifyListeners();
  }

  @override
  void setText(String id, String value) {
    values[id] = value;
    notifyListeners();
  }

  @override
  Map<String, double> vector(String id) =>
      (values[id] as Map?)?.cast<String, double>() ?? {'x': 0.0, 'y': 0.0};

  @override
  List<Map<String, Object?>> channels(String id) =>
      (values[id] as List?)?.cast<Map<String, Object?>>() ?? const [];

  @override
  Map<String, double> pair(String id) =>
      (values[id] as Map?)?.cast<String, double>() ?? {'low': 0.0, 'high': 1.0};

  @override
  void setVector(String id, double x, double y) {
    values[id] = {'x': x, 'y': y};
    notifyListeners();
  }

  @override
  void setPair(String id, double low, double high) {
    values[id] = {'low': low, 'high': high};
    notifyListeners();
  }

  @override
  void run(String actionId) {
    lastAction = actionId;
    notifyListeners();
  }

  /// 演示用：由外部定时器推进只读遥测与通道表。
  void updateTelemetry({
    required double speed,
    required double battery,
    List<Map<String, Object?>>? channelRows,
    Map<String, double>? extras,
  }) {
    if (values.containsKey('speed_actual')) values['speed_actual'] = speed;
    if (values.containsKey('battery')) values['battery'] = battery;
    if (channelRows != null && values.containsKey('channels')) {
      values['channels'] = channelRows;
    }
    extras?.forEach((key, value) {
      if (values.containsKey(key)) values[key] = value;
    });
    notifyListeners();
  }
}

String prettyJson(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(value);