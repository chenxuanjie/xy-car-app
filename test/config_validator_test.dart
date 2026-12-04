import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/config/layout_validator.dart';
import 'package:xy_car_app/src/ccy/config/module_config.dart';

Map<String, Object?> _capabilities() => {
  'id': 'urn:xycar:module:test',
  'title': '测试模块',
  'version': 1,
  'properties': {
    'velocity': {
      'type': 'number',
      'title': '线速度',
      'minimum': -1.0,
      'maximum': 1.0,
      'multipleOf': 0.05,
    },
    'heading_hold': {'type': 'boolean', 'title': '航向保持'},
    'gait': {
      'type': 'string',
      'title': '构型',
      'enum': ['mecanum', 'diff'],
      'enumNames': ['麦轮', '差速'],
    },
    'speed_actual': {
      'type': 'number',
      'title': '实际速度',
      'readOnly': true,
    },
  },
  'actions': {
    'estop': {'title': '急停', 'danger': true, 'hold': true},
    'risky': {'title': '无保护危险命令', 'danger': true},
    'calibrate': {'title': '校准', 'confirm': true},
  },
};

Map<String, Object?> _schema() => {
  'type': 'object',
  'required': ['version', 'module', 'cards'],
  'properties': {
    'version': {'type': 'integer'},
    'module': {'type': 'string'},
    'minRuntime': {'type': 'string'},
    'title': {'type': 'string'},
    'cards': {'type': 'array'},
  },
};

Map<String, Object?> _layout(List<Map<String, Object?>> controls) => {
  'version': 1,
  'module': 'urn:xycar:module:test',
  'title': '测试卡',
  'cards': [
    {'id': 'main', 'controls': controls},
  ],
};

LayoutValidation _validate(
  List<Map<String, Object?>> controls, {
  Map<String, Object?>? layout,
  String runtimeVersion = '1.0.0',
}) {
  final raw = layout ?? _layout(controls);
  return const LayoutValidator().validate(
    layoutJson: raw,
    schemaJson: _schema(),
    capabilities: Capabilities.parse(_capabilities()),
    runtimeVersion: runtimeVersion,
  );
}

void main() {
  test('正常布局通过全部三层', () {
    final result = _validate([
      {'kind': 'slider', 'binding': 'velocity', 'label': '线速度'},
      {'kind': 'segmented', 'binding': 'gait'},
      {'kind': 'toggle', 'binding': 'heading_hold'},
      {'kind': 'readout', 'binding': 'speed_actual'},
      {'kind': 'action', 'action': 'estop'},
    ]);
    expect(result.ok, isTrue);
    expect(result.l1Passed, isTrue);
  });

  test('V1 未知控件类型', () {
    final result = _validate([
      {'kind': 'joystick', 'binding': 'velocity'},
    ]);
    expect(result.codes, contains(LayoutValidator.v1UnknownKind));
  });

  test('V2 绑定不在能力清单里', () {
    final result = _validate([
      {'kind': 'slider', 'binding': 'no_such_param'},
    ]);
    expect(result.codes, contains(LayoutValidator.v2UnknownBinding));
  });

  test('V4 形状不匹配：开关绑数值参数', () {
    final result = _validate([
      {'kind': 'toggle', 'binding': 'velocity'},
    ]);
    expect(result.codes, contains(LayoutValidator.v4ShapeMismatch));
  });

  test('V5 同一参数被绑两次', () {
    final result = _validate([
      {'kind': 'slider', 'binding': 'velocity'},
      {'kind': 'slider', 'binding': 'velocity'},
    ]);
    expect(result.codes, contains(LayoutValidator.v5DuplicateBinding));
  });

  test('V6 只读参数被绑到可写控件', () {
    final result = _validate([
      {'kind': 'slider', 'binding': 'speed_actual'},
    ]);
    expect(result.codes, contains(LayoutValidator.v6ReadOnlyWritable));
  });

  test('V7 命令不存在', () {
    final result = _validate([
      {'kind': 'action', 'action': 'launch_missile'},
    ]);
    expect(result.codes, contains(LayoutValidator.v7UnknownAction));
  });

  test('V8 危险命令没有 hold / confirm', () {
    final result = _validate([
      {'kind': 'action', 'action': 'risky'},
    ]);
    expect(result.codes, contains(LayoutValidator.v8DangerUnprotected));
  });

  test('L1 结构错误会被报出', () {
    final result = _validate(
      const [],
      layout: {'version': 1, 'module': 'urn:xycar:module:test'},
    );
    expect(result.l1Passed, isFalse);
    expect(result.codes, contains(LayoutValidator.l1Structure));
  });

  test('V0 运行时版本过低会被拒绝', () {
    final result = _validate(
      [
        {'kind': 'slider', 'binding': 'velocity'},
      ],
      layout: {
        'version': 1,
        'minRuntime': '2.0.0',
        'module': 'urn:xycar:module:test',
        'cards': [
          {
            'id': 'main',
            'controls': [
              {'kind': 'slider', 'binding': 'velocity'},
            ],
          },
        ],
      },
      runtimeVersion: '1.0.0',
    );
    expect(result.codes, contains(LayoutValidator.v0RuntimeTooOld));
  });
}