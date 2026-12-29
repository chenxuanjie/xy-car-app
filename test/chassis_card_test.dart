import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';
import 'package:flutter/material.dart';
import 'package:xy_car_app/src/ccy/data/models.dart';
import 'package:xy_car_app/src/ccy/ui/mods_window.dart';
import 'package:xy_car_app/src/ccy/ui/module_nav.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/ui/chassis_card.dart';

import 'package:xy_car_app/src/ccy/config/drive_layout.dart';

import 'fake_drive_vehicle.dart';

class _Store extends Store {
  @override
  VehicleRoute? get activeRoute => remote ? VehicleRoute.remote : null;
  bool remote = false;
  int reads = 0;
  @override
  Map<String, dynamic>? chassisSnapshot;
  @override
  final List<ModuleVm> modules = [];
  _Store([Map<String, dynamic>? caps])
    : super(newTransport: () => throw UnimplementedError()) {
    modules.add(
      ModuleVm.fromJson({
        'module_identity': 'stm32:can1:chassis',
        'module_role': 'chassis_drive',
        'model': '麦轮驱动x4',
        'capabilities': caps,
        'features': ['move'],
        'runtime': {'transport': 'CAN'},
      }),
    );
  }
  String? vehicle = 'test';
  bool unavailable = false;
  bool scanning = false;

  @override
  String? get connectedVehicleId => vehicle;

  void drop() {
    vehicle = null;
    notifyListeners();
  }

  @override
  Future<Map<String, dynamic>> readChassis() async {
    reads++;
    if (unavailable) throw const GatewayRequestException('mcu_timeout');
    return {
      'revision': 2,
      'mecanum4': true,
      'ready': !scanning,
      'pending': scanning
          ? true
          : remote
          ? false
          : null,
      'ports': [
        for (final (i, id) in [4, 2, 1, 3, null, null].indexed)
          {
            'port_id': 'P0${i + 1}',
            'can_id': id,
            'direction': id == null
                ? 0
                : i < 2
                ? 1
                : -1,
          },
      ],
    };
  }
}

class _LiveVehicle extends FakeDriveVehicle {
  _LiveVehicle(this.inventory);
  final _Store inventory;
  @override
  List<ModuleVm> get modules => inventory.modules;
  @override
  Future<Map<String, dynamic>> readChassis() async => {
    ...await inventory.readChassis(),
    'pending': false,
  };
}

void main() {
  tearDown(rootBundle.clear);
  testWidgets(
    'collapse, navigation and background stop input without rearming',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final caps =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/config/chassis.v2.capabilities.json',
                ),
              )
              as Map<String, dynamic>;
      caps['wheel_rpm'] = {'min': 1, 'max': 30, 'default': 10};
      caps['motion_axes'] = ['x', 'y', 'yaw'];
      final inventory = _Store(caps);
      addTearDown(inventory.dispose);
      final store = _LiveVehicle(inventory);
      addTearDown(store.dispose);
      Widget app(bool expanded) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChassisCard(store: store, expanded: expanded),
          ),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      final runtime = DriveLayout.of(store)!.source;
      for (final cause in ['collapse', 'navigation', 'background']) {
        runtime.run('drive_hold');
        await tester.pump();
        expect(store.active, isTrue, reason: cause);
        switch (cause) {
          case 'collapse':
            await tester.pumpWidget(app(false));
            await tester.pumpWidget(app(true));
          case 'navigation':
            final nav = tester.state<NavigatorState>(find.byType(Navigator));
            nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
            await tester.pumpAndSettle();
            nav.pop();
          case 'background':
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
        }
        await tester.pumpAndSettle();
        expect(store.active, isFalse, reason: cause);
      }
      expect(store.ops.where((op) => op == 'stop'), hasLength(3));
      expect(store.ops.where((op) => op == 'begin'), hasLength(3));
      expect(inventory.reads, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'WAN card expands with bindings and preview without drive access',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final caps =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/config/chassis.v2.capabilities.json',
                ),
              )
              as Map<String, dynamic>;
      caps['wheel_rpm'] = {'min': 1, 'max': 30, 'default': 10};
      caps['motion_axes'] = ['x', 'y', 'yaw'];
      final store = _Store(caps)..remote = true;
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModsWindow(store: store, onOpenDemo: () {}, height: 550),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('P06'), findsOneWidget);
      expect(find.textContaining('ID 04'), findsOneWidget);
      expect(find.textContaining('驾驶控件预览'), findsOneWidget);
      expect(find.text('转轮标定'), findsNothing);
      expect(store.driveEmergency, isNull);
      await tester.tap(find.byIcon(Icons.expand_less).last);
      await tester.pumpAndSettle();
      expect(find.text('P01'), findsNothing);
      await tester.tap(find.byIcon(Icons.expand_more).last);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('P01'), findsOneWidget);
      expect(store.reads, 1);
      await tester.tap(find.text('读取配置'));
      await tester.pumpAndSettle();
      expect(store.reads, 2);
      expect(store.driveEmergency, isNull);
    },
  );

  testWidgets(
    'LAN card reuses fresh discovery but manual refresh always reads',
    (tester) async {
      final store = _Store();
      addTearDown(store.dispose);
      store.chassisSnapshot = await store.readChassis();
      store.lastModulesAt = DateTime.now();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChassisCard(store: store)),
        ),
      );
      await tester.pump();
      expect(find.text('P01'), findsOneWidget);
      expect(store.reads, 1);
      await tester.tap(find.text('读取配置'));
      await tester.pump();
      expect(store.reads, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('live chassis uses module navigation without demo inventory', (
    tester,
  ) async {
    final store = _Store();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModsWindow(store: store, onOpenDemo: () {}, height: 550),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ModuleNav), findsOneWidget);
    expect(find.text('M01'), findsNWidgets(2));
    await tester.tap(find.text('麦轮驱动x4'));
    await tester.pumpAndSettle();
    expect(find.text('P01'), findsNothing);
    final nav = find.descendant(
      of: find.byType(ModuleNav),
      matching: find.text('M01'),
    );
    await tester.tapAt(tester.getCenter(nav));
    await tester.pumpAndSettle();
    expect(find.text('P01'), findsOneWidget);
  });
  testWidgets('retry only reads after an unavailable MCU and a pending scan', (
    tester,
  ) async {
    final store = _Store()..unavailable = true;
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChassisCard(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('下位机未响应'), findsOneWidget);
    store.unavailable = false;
    store.scanning = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.textContaining('正在扫描'), findsOneWidget);
    store.scanning = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.textContaining('配置就绪'), findsOneWidget);
    store.drop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('P01'), findsNothing);
  });
  testWidgets(
    'reported sensor renders read-only values without a phantom drive',
    (tester) async {
      final store = _Store();
      addTearDown(store.dispose);
      store.modules
        ..clear()
        ..add(
          ModuleVm.fromJson({
            'module_identity': 'sensor:1',
            'module_role': 'test_sensor',
            'capabilities': {
              'title': '测试传感器',
              'properties': {
                'temp': {'title': '板温', 'type': 'number', 'readOnly': true},
                'command': {'title': '不允许控制', 'type': 'integer'},
              },
            },
            'values': {'temp': 26.5, 'command': 1},
          }),
        );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModsWindow(store: store, onOpenDemo: () {}, height: 550),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('测试传感器'), findsOneWidget);
      expect(find.text('板温'), findsOneWidget);
      expect(find.text('不允许控制'), findsNothing);
      expect(find.byType(ChassisCard), findsNothing);
    },
  );

  testWidgets('show six ports, discard stale values and recover on refresh', (
    tester,
  ) async {
    final store = _Store();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 270, child: ChassisCard(store: store)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ID 04   正向'), findsOneWidget);
    expect(find.text('ID 03   反向'), findsOneWidget);
    expect(find.text('未绑定'), findsNWidgets(2));
    store.unavailable = true;
    await tester.tap(find.text('读取配置'));
    await tester.pumpAndSettle();
    expect(find.textContaining('下位机未响应'), findsOneWidget);
    expect(find.text('P01'), findsNothing);
    store.unavailable = false;
    await tester.tap(find.text('读取配置'));
    await tester.pumpAndSettle();
    expect(find.text('P01'), findsOneWidget);
    store.drop();
    await tester.pump();
    expect(find.text('P01'), findsNothing);
  });
}
