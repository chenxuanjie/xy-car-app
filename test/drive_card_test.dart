import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/config/config_loader.dart';
import 'package:xy_car_app/src/ccy/config/drive_card_runtime.dart';
import 'package:xy_car_app/src/ccy/config/module_card_view.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/ui/rows/hold.dart';

class _Vehicle extends Store {
  _Vehicle() : super(newTransport: () => throw UnimplementedError());
  final ops = <String>[];
  var time = 0;
  bool active = false;
  bool latched = false;
  bool permitted = true;
  Completer<void>? delay;
  @override
  Future<Map<String, dynamic>> driveRequest(
    String op,
    int revision,
    int tick,
    String direction,
  ) async {
    ops.add(op);
    if (op == 'status' && delay != null) await delay!.future;
    if (op == 'estop') latched = true;
    if (op == 'clear') latched = false;
    if (op == 'begin') active = true;
    if (op == 'stop' || op == 'estop') active = false;
    return {
      'revision': 2,
      'ready': true,
      'accepted': true,
      'permitted': permitted,
      'tick': ++time,
      'active': active,
      'mine': active,
      'phase': active ? 'running' : 'disarmed',
      'missing': 0,
      'guard': 5,
      'guard_missing': 0,
      'errors': 0,
      'estop': latched,
      'targets': [0, 0, 0, 0],
      'actual': [0, null, null, null],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('MCU tick rollback invalidates a held session without resuming', (
    tester,
  ) async {
    final store = _Vehicle()..time = 5000;
    addTearDown(store.dispose);
    var reloads = 0;
    final runtime = DriveCardRuntime(
      store,
      2,
      ['04', '01', '02', '03'],
      newTimer: tester.binding.clock.stopwatch,
      onTopologyLost: () => reloads++,
    );
    await tester.pump();
    runtime.run('drive_hold');
    await tester.pump();
    expect(store.active, isTrue);
    store.time = 0;
    await tester.pump(const Duration(milliseconds: 100));
    expect(reloads, 1);
    expect(store.active, isFalse);
    expect(store.ops.last, 'stop');
    expect(runtime.canBegin, isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.ops.where((op) => op == 'begin'), hasLength(1));
    runtime.dispose();
  });
  testWidgets(
    'bench layout, hold, pointer exit, stale release and locked gateway',
    (tester) async {
      final cfg = await const ConfigLoader().load(
        capabilitiesAsset: 'assets/config/chassis.capabilities.json',
        layoutAsset: 'assets/config/chassis.layout.json',
      );
      expect(cfg.validation.issues, isEmpty);
      final store = _Vehicle();
      final runtime = DriveCardRuntime(store, 2, [
        '04',
        '01',
        '02',
        '03',
      ], newTimer: tester.binding.clock.stopwatch);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 304,
              child: ListenableBuilder(
                listenable: runtime,
                builder: (context, _) => ModuleCardView(
                  runtime: runtime,
                  layout: cfg.layout,
                  card: cfg.layout.cards.singleWhere((c) => c.id == 'bench'),
                  capabilities: cfg.capabilities,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(runtime.channels('rpm').first['actual'], '0.0');
      expect(runtime.channels('rpm').last['actual'], '—');
      await tester.tap(find.text('左旋'));
      await tester.pump();
      expect(runtime.text('direction'), 'ccw');
      final center = tester.getCenter(find.byType(CcyHoldAction));
      final gesture = await tester.startGesture(center);
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.ops.contains('begin'), false);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.ops.where((s) => s == 'begin'), hasLength(1));
      expect(store.ops, contains('maintain'));
      await gesture.moveBy(const Offset(0, 70));
      await gesture.up();
      await tester.pump();
      expect(store.ops.last, 'stop');
      store.delay = Completer<void>();
      runtime.run('drive_hold');
      runtime.release('drive_hold');
      store.delay!.complete();
      await tester.pump();
      expect(store.ops.where((s) => s == 'begin'), hasLength(1));
      store.permitted = false;
      await tester.pump(const Duration(milliseconds: 100));
      expect(runtime.available('drive_hold'), false);
      runtime.run('stop_now');
      await tester.pump();
      await tester.pump();
      expect(store.driveLatched, isTrue);
      expect(runtime.available('clear_latch'), isTrue);
      final clear = await tester.startGesture(
        tester.getCenter(find.byType(CcyHoldAction)),
      );
      for (var i = 0; i < 7; ++i) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.ops, isNot(contains('clear')));
      for (var i = 0; i < 3; ++i) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await clear.up();
      await tester.pump();
      expect(store.ops.where((op) => op == 'clear'), hasLength(1));
      expect(store.driveLatched, isFalse);
      expect(runtime.canBegin, isFalse);
      expect(store.ops.where((op) => op == 'begin'), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      runtime.dispose();
    },
  );
}
