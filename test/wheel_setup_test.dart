import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/ui/wheel_setup_dialog.dart';

class _Vehicle extends Store {
  _Vehicle() : super(newTransport: () => throw UnimplementedError());
  @override
  String get connectedVehicleId => 'robot';
  final ops = <String>[];
  final ports = [
    for (final (i, n) in [4, 2, 1, 3, null, null].indexed)
      {
        'port_id': 'P0${i + 1}',
        'can_id': n,
        'direction': n == null
            ? 0
            : i < 2
            ? 1
            : -1,
      },
  ];
  int count = 0;
  bool stationary = false;
  Map<String, dynamic> get cfg => {
    'ports': ports,
    'detected': [1, 2, 3, 4],
    'speed_mode': [1, 2, 3, 4],
    'conflict': [],
    'state': 'complete',
    'revision': 2,
    'ready': true,
    'mecanum4': true,
  };
  @override
  Future<Map<String, dynamic>> readChassis() async => {...cfg, 'revision': 3};
  @override
  Future<Map<String, dynamic>> wheelSetup(
    String op,
    int revision, {
    String? token,
    String? port,
    List<dynamic>? confirm,
  }) async {
    ops.add(op);
    if (op == 'open') return {'token': 'session'};
    expect(token, 'session');
    if (op == 'start') expect(port, 'P0${count + 1}');
    if (op == 'poll') {
      if (!stationary) count++;
      return {
        'draft': ports.take(count).toList(),
        'samples': 10,
        'deltas': [0, 0, 0, 0],
      };
    }
    if (op == 'apply' || op == 'save') {
      expect(confirm, ports.take(4).toList());
      expect(revision, op == 'apply' ? 2 : 3);
    }
    return {'revision': 3, 'saved': true};
  }
}

void main() {
  testWidgets('escape cancels a stationary capture without a write', (
    tester,
  ) async {
    final store = _Vehicle()..stationary = true;
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => WheelSetupDialog(store: store, config: store.cfg),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始采样 · 左前'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(WheelSetupDialog), findsNothing);
    expect(store.ops, ['open', 'start', 'poll', 'cancel']);
  });
  for (final stationary in [true, false]) {
    testWidgets(
      stationary
          ? 'no motion cannot bind'
          : 'application and persistence require distinct confirmations',
      (tester) async {
        final store = _Vehicle()..stationary = stationary;
        addTearDown(store.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: WheelSetupDialog(store: store, config: store.cfg),
            ),
          ),
        );
        for (final name in ['左前', '左后', '右前', '右后']) {
          await tester.tap(find.text('开始采样 · $name'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 220));
          await tester.pump();
          if (stationary) break;
        }
        expect(store.ops, isNot(contains('apply')));
        if (!stationary) {
          await tester.tap(find.text('确认应用到本次运行'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump();
          expect(store.ops.last, 'apply');
          await tester.tap(find.text('确认保存到下位机'));
          await tester.pump();
          expect(store.ops.last, 'save');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        expect(store.ops.last, stationary ? 'cancel' : 'save');
      },
    );
  }
}
