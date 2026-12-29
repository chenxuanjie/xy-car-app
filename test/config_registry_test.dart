import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/config/config_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('roles.v2.json 能加载，chassis_drive 命中', () async {
    await ModuleConfigRegistry.instance.ensureLoaded();
    expect(ModuleConfigRegistry.instance.loaded, isTrue);
    expect(ModuleConfigRegistry.instance.hasRole('chassis_drive'), isTrue);

    final cfg = ModuleConfigRegistry.instance.forRole('chassis_drive')!;
    expect(cfg.capabilities.id, 'urn:xycar:role:chassis_drive');
    expect(cfg.capabilities.properties['track']?.isVector2, isTrue);
    final bench = cfg.layout.cards.singleWhere((c) => c.id == 'bench');
    expect(bench.controls.where((c) => c.binding == 'track'), hasLength(1));
    expect(cfg.layout.cards.first.controls.length, 4);
    expect(
      cfg.layout.cards.first.controls.map((c) => c.kind).toList(),
      ['readout', 'readout', 'channels', 'action'],
    );
  });

  test('未登记的角色返回 null，生产卡会回退', () async {
    await ModuleConfigRegistry.instance.ensureLoaded();
    expect(ModuleConfigRegistry.instance.forRole('imu'), isNull);
  });
}
