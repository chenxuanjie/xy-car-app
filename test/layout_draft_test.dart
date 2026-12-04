import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/config/layout_draft.dart';
import 'package:xy_car_app/src/ccy/config/module_config.dart';

Map<String, Object?> _caps() => {
  'id': 'urn:test',
  'title': '测试台',
  'properties': {
    'velocity': {'type': 'number', 'title': '线速度', 'minimum': -1, 'maximum': 1},
    'heading_hold': {'type': 'boolean', 'title': '航向保持'},
    'gait': {
      'type': 'string',
      'title': '构型',
      'enum': ['mecanum', 'diff'],
      'enumNames': ['麦轮', '差速'],
    },
    'speed_actual': {'type': 'number', 'title': '实际速度', 'readOnly': true},
  },
  'actions': {
    'estop': {'title': '急停', 'danger': true, 'hold': true},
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

Map<String, Object?> _layout() => {
  'version': 1,
  'module': 'urn:test',
  'title': '测试台',
  'cards': [
    {
      'id': 'main',
      'controls': [
        {'kind': 'slider', 'binding': 'velocity'},
      ],
    },
  ],
};

LayoutDraft _draft() => LayoutDraft(
  capabilities: Capabilities.parse(_caps()),
  schemaJson: _schema(),
  layoutJson: _layout(),
);

void main() {
  test('从布局初始化：控件与标题被读入', () {
    final draft = _draft();
    expect(draft.controls.length, 1);
    expect(draft.controls.first.kind, 'slider');
    expect(draft.title, '测试台');
  });

  test('add 会挑一个没被占用的绑定并选中新控件', () {
    final draft = _draft();
    draft.add('toggle');
    expect(draft.controls.length, 2);
    expect(draft.controls.last.binding, 'heading_hold');
    expect(draft.selectedIndex, 1);
  });

  test('removeAt 删除后选中项不会越界', () {
    final draft = _draft();
    draft.add('toggle');
    draft.removeAt(1);
    expect(draft.controls.length, 1);
    expect(draft.selectedIndex, lessThanOrEqualTo(0));
  });

  test('move 调整顺序', () {
    final draft = _draft();
    draft.add('toggle');
    draft.move(1, -1);
    expect(draft.controls.first.kind, 'toggle');
    expect(draft.selectedIndex, 0);
  });

  test('绑定形状不匹配时校验失败', () {
    final draft = _draft();
    draft.add('toggle');
    draft.select(1);
    draft.updateBinding('velocity'); // 开关绑数值
    expect(draft.validation.ok, isFalse);
    expect(draft.validation.codes, contains('V4-shape-mismatch'));
  });

  test('bindingsFor 按形状过滤', () {
    final draft = _draft();
    expect(draft.bindingsFor('toggle'), ['heading_hold']);
    expect(draft.bindingsFor('slider'), contains('velocity'));
    expect(draft.bindingsFor('slider'), isNot(contains('heading_hold')));
  });

  test('拖动用对象定位：连续下移两次得到 B、C、A', () {
    final draft = _draft();
    draft.add('toggle'); // B
    draft.add('segmented'); // C
    final a = draft.controls.first;
    expect(a.kind, 'slider');

    // 第一次：A 与 B 互换
    draft.move(draft.indexOfControl(a), 1);
    expect(draft.controls.map((c) => c.kind).toList(), [
      'toggle',
      'slider',
      'segmented',
    ]);

    // 第二次：再用对象定位 A，应该继续下移一位
    draft.move(draft.indexOfControl(a), 1);
    expect(draft.controls.map((c) => c.kind).toList(), [
      'toggle',
      'segmented',
      'slider',
    ]);
  });

  test('导出 JSON 结构正确', () {
    final draft = _draft();
    final json = draft.toJson();
    expect(json['module'], 'urn:test');
    final cards = json['cards']! as List;
    final controls = (cards.first as Map)['controls']! as List;
    expect(controls.length, 1);
    expect((controls.first as Map)['kind'], 'slider');
  });
}