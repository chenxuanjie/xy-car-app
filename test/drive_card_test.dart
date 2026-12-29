import 'dart:async';
import 'package:xy_car_app/src/ccy/ui/motion_settings.dart';
import 'package:xy_car_app/src/ccy/ui/rows/scalar.dart';
import 'package:xy_car_app/src/ccy/data/chassis_motion.dart';
import 'package:xy_car_app/src/ccy/ui/rows/vector_pad.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/ccy/config/drive_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:xy_car_app/src/ccy/ui/drive_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/config/config_loader.dart';
import 'package:xy_car_app/src/ccy/config/drive_card_runtime.dart';
import 'package:xy_car_app/src/ccy/config/module_card_view.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/ui/rows/hold.dart';

class _Vehicle extends Store {
  _Vehicle() : super(newTransport: () => throw UnimplementedError());
  String vehicle = 'first';
  @override
  String get connectedVehicleId => vehicle;
  final ops = <String>[];
  final speeds = <int?>[];
  final unexpectedRpm = <int>[];
  final rotations = <int>[];
  final vectors = <(int?, int?)>[];
  var time = 0;
  bool active = false;
  bool latched = false;
  bool wan = false;
  @override
  bool get remoteDrive => wan;
  bool permitted = true;
  Completer<void>? delay, delayedMaintain;
  @override
  Future<Map<String, dynamic>> driveRequest(
    String op,
    int revision,
    int tick,
    String direction, {
    ChassisMotion? motion,
    int? rpm,
  }) async {
    ops.add(op);
    if (op == 'begin' || op == 'maintain') {
      speeds.add(rpm);
    } else if (rpm != null) {
      unexpectedRpm.add(rpm);
    }
    if (direction == 'motion') {
      vectors.add((motion!.x, motion.y));
      rotations.add(motion.yaw);
    }
    if (op == 'maintain' && delayedMaintain != null) {
      await delayedMaintain!.future;
    }
    if (op == 'status' && delay != null) await delay!.future;
    if (op == 'estop') latched = true;
    if (op == 'clear') {
      latched = false;
      permitted = true;
    }
    if (op == 'begin') active = true;
    if (op == 'stop' || op == 'estop') active = false;
    return {
      'revision': 2,
      'ready': true,
      'accepted': true,
      'permitted': permitted && !latched,
      if (latched) 'challenge': 'test',
      'disable_failures': 0,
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
  testWidgets(
    'old runtime ignores late feedback and cannot command a new connection',
    (tester) async {
      final store = _Vehicle()..delay = Completer<void>();
      final old = DriveCardRuntime(store, 2, const ['04', '01', '02', '03']);
      expect(store.ops, ['status']);
      store.disconnect();
      store.delay!.complete();
      await tester.pump(const Duration(milliseconds: 300));
      expect(old.canBegin, isFalse);
      old.emergency(true);
      old.run('drive_hold');
      old.dispose();
      expect(store.ops, ['status']);
      expect(store.driveEmergency, isNull);
      store.dispose();
    },
  );

  for (final recover in [true, false]) {
    testWidgets(
      'WAN idle timeout blocks input until verified, recovery=$recover',
      (tester) async {
        final store = _Vehicle()..wan = true;
        final source = DriveCardRuntime(store, 2, [
          '04',
          '01',
          '02',
          '03',
        ], newTimer: tester.binding.clock.stopwatch);
        await tester.pump();
        store.delay = Completer<void>();
        await tester.pump(const Duration(milliseconds: 85));
        await tester.pump(const Duration(milliseconds: 225));
        expect(source.canBegin, isFalse);
        expect(store.ops, isNot(contains('estop')));
        source.run('drive_hold');
        expect(store.ops, isNot(contains('begin')));
        if (recover) store.delay!.complete();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 225));
        expect(source.canBegin, recover);
        expect(source.latched, !recover);
        expect(store.ops.where((op) => op == 'estop').length, recover ? 0 : 1);
        if (!recover) {
          expect(source.status, contains('状态超时'));
          store.delay!.complete();
        }
        await tester.pump();
        source.dispose();
        store.dispose();
      },
    );
  }
  testWidgets('WAN lost continuation latches and ignores the late response', (
    tester,
  ) async {
    final store = _Vehicle()
      ..wan = true
      ..delayedMaintain = Completer<void>();
    final source = DriveCardRuntime(store, 2, [
      '04',
      '01',
      '02',
      '03',
    ], newTimer: tester.binding.clock.stopwatch);
    await tester.pump();
    source.run('track');
    source.setVector('track', 0, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 85));
    expect(store.ops.last, 'maintain');
    await tester.pump(const Duration(milliseconds: 230));
    expect(store.ops, contains('estop'));
    expect(source.status, contains('急停'));
    expect(store.active, isFalse);
    store.delayedMaintain!.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(source.latched, isTrue);
    expect(source.canBegin, isFalse);
    expect(store.ops.where((op) => op == 'maintain'), hasLength(1));
    source.dispose();
    store.dispose();
  });
  testWidgets('WAN uses local drive modes and releases without rearming', (
    tester,
  ) async {
    final store = _Vehicle()
      ..wan = true
      ..latched = true;
    final source = DriveCardRuntime(store, 2, [
      '04',
      '01',
      '02',
      '03',
    ], newTimer: tester.binding.clock.stopwatch);
    await tester.pump();
    expect(source.available('clear_latch'), isTrue);
    source.run('clear_latch');
    await tester.pump();
    expect(source.available('track'), isTrue);
    source.setRpm(30);
    source.run('drive_hold');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(store.speeds, [30, 30]);
    source.release('drive_hold');
    await tester.pump();
    expect(store.ops.last, 'stop');
    expect(store.latched, isFalse);
    source.setAxisRpm(15, turn: false);
    source.setAxisRpm(6, turn: true);
    for (final input in [MotionSource.keyboard, MotionSource.track]) {
      expect(source.beginMotion(input), isTrue);
      source.updateMotion(input, ChassisMotion(0, 1, -1));
      await tester.pump();
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 85));
      }
      expect(store.ops.last, 'maintain');
      expect(store.vectors.last, (0, 500));
      expect(store.rotations.last, -200);
      source.endMotion(input);
      await tester.pump();
      expect(store.ops.last, 'stop');
    }
    source.emergency(true);
    await tester.pump();
    expect(store.latched, isTrue);
    source.dispose();
    store.dispose();
  });
  testWidgets(
    'real layouts are per vehicle, read-only in preview, and reject unsafe imports',
    (tester) async {
      addTearDown(rootBundle.clear);
      SharedPreferences.setMockInitialValues({});
      final store = _Vehicle()..latched = true;
      final source = DriveCardRuntime(
        store,
        2,
        ['04', '01', '02', '03'],
        newTimer: tester.binding.clock.stopwatch,
        inventoryValues: const {'detected_count': 4},
      );
      addTearDown(store.dispose);
      await tester.pump();
      final capabilities =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/config/chassis.v2.capabilities.json',
                ),
              )
              as Map<String, dynamic>;
      capabilities['wheel_rpm'] = {'min': 1, 'max': 30, 'default': 10};
      capabilities['motion_axes'] = ['x', 'y', 'yaw'];
      capabilities['properties']['detected_count'] = {
        'type': 'integer',
        'title': '扫描电机数',
        'readOnly': true,
      };
      final editor = await DriveLayout.load('first', source, capabilities)
        ..attach();
      addTearDown(editor.dispose);
      expect(editor.fields, contains('detected_count'));
      expect(editor.fields, isNot(contains('v')));
      expect(source.number('detected_count'), 4);
      final unsafe = jsonDecode(jsonEncode(capabilities));
      unsafe['actions']['clear_latch']['hold'] = false;
      await expectLater(
        DriveLayout.load('first', source, unsafe),
        throwsFormatException,
      );
      final draft = editor.draft();
      expect(draft.cardId, 'bench');
      expect(editor.issue(draft.toJson()), isNull);
      draft.removeAt(2);
      draft.move(4, -1);
      expect(draft.controls[2].action, 'stop_now');
      draft.add('readout', bindTo: 'errors');
      draft.updateLabel('总线错误');
      draft.move(6, -1);
      expect(draft.controls[5].binding, 'errors');
      await editor.save(draft.toJson());
      final view = DrivePreview(editor);
      view.run('drive_hold');
      view.run('stop_now');
      view.setText('direction', 'back');
      expect(view.available('drive_hold'), false);
      expect(source.text('direction'), 'forward');
      expect(view.number('errors'), 0);
      expect(view.channels('rpm').first['id'], '04');
      expect(store.ops.every((op) => op == 'status'), true);
      view.dispose();
      final restored = await DriveLayout.load('first', source, capabilities)
        ..attach();
      addTearDown(restored.dispose);
      expect(restored.draft().controls[5].label, '总线错误');
      final raw = jsonEncode(restored.current);
      final legacy = jsonDecode(raw);
      (legacy['cards'][0]['controls'] as List).removeAt(4);
      final storage = await SharedPreferences.getInstance();
      await storage.setString(restored.key, jsonEncode(legacy));
      final migrated = await DriveLayout.load('first', source, capabilities);
      expect(migrated.warning, isNull);
      expect(migrated.draft().controls[4].binding, 'track');
      expect(migrated.draft().controls[5].label, '总线错误');
      expect(storage.getString(restored.key), jsonEncode(legacy));
      migrated.dispose();
      expect(
        () => restored.decode(raw.replaceFirst('stop_now', 'drive_hold')),
        throwsFormatException,
      );
      expect(
        () => restored.decode(raw.replaceFirst('errors', 'v')),
        throwsFormatException,
      );
      expect(() => restored.decode('{"cards":42}'), throwsFormatException);
      expect(
        () => restored.decode(raw.replaceFirst('chassis_drive', 'other')),
        throwsFormatException,
      );
      final wrong = await DriveLayout.load('second', source, capabilities);
      expect(wrong.draft().controls.length, 6);
      wrong.dispose();
      store.vehicle = 'second';
      await expectLater(restored.save(null), throwsStateError);
      store.vehicle = 'first';
      await restored.save(null);
      expect(restored.draft().controls.length, 6);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(restored.key), false);
      await prefs.setString(restored.key, '{bad');
      final invalid = await DriveLayout.load('first', source, capabilities);
      expect(invalid.warning, isNotNull);
      expect(invalid.draft().controls[4].binding, 'track');
      expect(invalid.current, invalid.defaults);
      invalid.dispose();
      source.dispose();
    },
  );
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
  testWidgets('motion limits constrain each input and reset on estop', (
    tester,
  ) async {
    final store = _Vehicle();
    addTearDown(store.dispose);
    final drive = DriveCardRuntime(store, 2, [
      '04',
      '01',
      '02',
      '03',
    ], newTimer: tester.binding.clock.stopwatch);
    await tester.pump();
    drive.setRpm(30);
    expect(drive.linearSpeed, closeTo(0.12252, .00001));
    expect(drive.angularSpeed, closeTo(0.5001, .0001));
    drive.setAxisRpm(15, turn: false);
    drive.setAxisRpm(6, turn: true);
    expect(drive.beginMotion(MotionSource.keyboard), isTrue);
    drive.updateMotion(MotionSource.keyboard, ChassisMotion(0, 1, -1));
    await tester.pump();
    expect(store.vectors.last, (0, 500));
    expect(store.rotations.last, -200);
    drive.linkSpeeds();
    drive.setAxisRpm(30, turn: true);
    expect(drive.turnRpm, 6);
    drive.endMotion(MotionSource.keyboard);
    await tester.pump();
    drive.run('track');
    drive.setVector('track', 1, 1);
    await tester.pump();
    expect(store.vectors.last, (353, 353));
    drive.release('track');
    await tester.pump();
    for (final d in ['forward', 'ccw', 'cw']) {
      drive.setText('direction', d);
      drive.run('drive_hold');
      await tester.pump();
      expect(store.speeds.last, d == 'forward' ? 15 : 6);
      drive.release('drive_hold');
      await tester.pump();
    }
    drive.setRpm(12);
    drive.setRpm(30);
    expect(drive.linearRpm, 12);
    expect(drive.turnRpm, 6);
    drive.emergency(true);
    await tester.pump();
    expect(drive.linked, isTrue);
    expect(drive.rpm, 10);
    drive.dispose();
  });

  testWidgets(
    'compact settings show separate limits and restore without motion',
    (tester) async {
      final store = _Vehicle()..latched = true;
      addTearDown(store.dispose);
      final drive = DriveCardRuntime(store, 2, [
        '04',
        '01',
        '02',
        '03',
      ], newTimer: tester.binding.clock.stopwatch);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 242,
              child: ListenableBuilder(
                listenable: drive,
                builder: (_, _) => MotionSettings(drive),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('运动参数'));
      await tester.pump();
      expect(find.byType(CcySlider), findsNWidgets(3));
      await tester.tap(find.byType(CcySlider).last);
      await tester.pump();
      expect(drive.turnRpm, lessThan(drive.linearRpm));
      await tester.tap(find.text('恢复联动'));
      await tester.pump();
      expect(drive.linked, isTrue);
      expect(store.ops.every((op) => op == 'status'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      drive.dispose();
    },
  );

  testWidgets('RPM is shared, fixed during a press and reset on estop', (
    tester,
  ) async {
    final store = _Vehicle()..latched = true;
    addTearDown(store.dispose);
    final drive = DriveCardRuntime(store, 2, [
      '04',
      '01',
      '02',
      '03',
    ], newTimer: tester.binding.clock.stopwatch);
    await tester.pump();
    expect(drive.rpm, 10);
    drive.setRpm(0);
    expect(drive.rpm, 1);
    drive.setRpm(45);
    expect(drive.rpm, 30);
    expect(store.ops, ['status']);
    drive.emergency(false);
    await tester.pump();
    for (final id in ['drive_hold', 'track']) {
      drive.run(id);
      if (id == 'track') drive.setVector('track', 0, 1);
      await tester.pump();
      expect(store.active, isTrue);
      drive.setRpm(1);
      await tester.pump(const Duration(milliseconds: 85));
      expect(drive.rpm, 30);
      drive.release(id);
      await tester.pump();
    }
    expect(store.speeds, [30, 30, 30, 30]);
    expect(store.unexpectedRpm, isEmpty);
    drive.setRpm(17.2);
    expect(drive.rpm, 17);
    drive.emergency(true);
    await tester.pump();
    expect(drive.rpm, 10);
    drive.dispose();
  });
  testWidgets(
    'keyboard requires focus, combines axes and stops on loss of focus',
    (tester) async {
      final store = _Vehicle();
      addTearDown(store.dispose);
      final drive = DriveCardRuntime(store, 2, [
        '04',
        '01',
        '02',
        '03',
      ], newTimer: tester.binding.clock.stopwatch);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ListenableBuilder(
                listenable: drive,
                builder: (context, _) => DriveKeyboard(drive),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      const w = LogicalKeyboardKey.keyW,
          d = LogicalKeyboardKey.keyD,
          q = LogicalKeyboardKey.keyQ;
      const e = LogicalKeyboardKey.keyE;
      Future<void> poll() async {
        await tester.pump(const Duration(milliseconds: 85));
        await tester.pump();
      }

      await tester.sendKeyEvent(w);
      expect(store.ops, isNot(contains('begin')));
      drive.setRpm(30);
      await tester.tap(find.byType(DriveKeyboard));
      await tester.pump();
      await tester.sendKeyDownEvent(w);
      await poll();
      expect(store.active, isTrue);
      expect(store.speeds.last, 30);
      expect(store.vectors.last, (0, 1000));
      drive.run('track');
      drive.setVector('track', -1, -1);
      drive.release('track');
      expect(store.active, isTrue);
      await tester.sendKeyDownEvent(d);
      await tester.sendKeyDownEvent(q);
      await poll();
      expect(store.vectors.last, (1000, 1000));
      expect(store.rotations.last, 1000);
      await tester.sendKeyDownEvent(e);
      await poll();
      expect(store.rotations.last, 0);
      await tester.sendKeyUpEvent(q);
      await tester.sendKeyUpEvent(w);
      await tester.sendKeyUpEvent(d);
      await poll();
      expect(store.rotations.last, -1000);
      expect(store.vectors.last, (0, 0));
      await tester.sendKeyUpEvent(e);
      await poll();
      expect(store.active, isFalse);
      expect(store.ops.where((op) => op == 'begin'), hasLength(1));
      await tester.sendKeyDownEvent(d);
      await poll();
      expect(store.active, isTrue);
      await tester.tapAt(const Offset(20, 20));
      await poll();
      expect(store.active, isFalse);
      await tester.sendKeyUpEvent(d);
      await tester.tap(find.byType(DriveKeyboard));
      await tester.pump();
      await tester.sendKeyDownEvent(q);
      await poll();
      expect(store.active, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await poll();
      expect(store.active, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.sendKeyUpEvent(q);
      await tester.tap(find.byType(DriveKeyboard));
      await tester.pump();
      await tester.sendKeyDownEvent(w);
      await poll();
      final beforeSpace = store.ops.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(store.ops[beforeSpace], 'estop');
      await poll();
      expect(store.latched, isTrue);
      expect(store.active, isFalse);
      await tester.sendKeyUpEvent(w);
      await tester.pumpWidget(const SizedBox.shrink());
      drive.dispose();
    },
  );
  testWidgets(
    'track uses one continuous press and cancels on exit or loss of focus',
    (tester) async {
      addTearDown(rootBundle.clear);
      final cfg = await const ConfigLoader().load(
        capabilitiesAsset: 'assets/config/chassis.v2.capabilities.json',
        layoutAsset: 'assets/config/chassis.v2.layout.json',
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
              child: SingleChildScrollView(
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
        ),
      );
      await tester.pump();
      final origin = tester.getTopLeft(find.byType(CcyVectorPad));
      final top = origin + const Offset(66, 10);
      await tester.tapAt(top);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 85));
      }
      expect(store.ops, isNot(contains('begin')));
      final press = await tester.startGesture(top);
      for (var i = 0; i < 26; i++) {
        await tester.pump(const Duration(milliseconds: 85));
      }
      expect(store.active, isTrue);
      expect(store.vectors.last, (0, 848));
      await press.moveTo(origin + const Offset(120, 66));
      await tester.pump(const Duration(milliseconds: 85));
      expect(store.vectors.last, (818, 0));
      await press.moveTo(origin + const Offset(140, 66));
      await tester.pump();
      expect(store.active, isFalse);
      expect(runtime.vector('track'), {'x': 0.0, 'y': 0.0});
      await press.moveTo(top);
      await press.up();
      expect(store.ops.where((s) => s == 'begin'), hasLength(1));
      final again = await tester.startGesture(top);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 85));
      }
      expect(store.active, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(store.active, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await again.up();
      await tester.pumpWidget(const SizedBox.shrink());
      runtime.dispose();
    },
  );
  testWidgets(
    'bench layout, hold, pointer exit, stale release and locked gateway',
    (tester) async {
      addTearDown(rootBundle.clear);
      final cfg = await const ConfigLoader().load(
        capabilitiesAsset: 'assets/config/chassis.v2.capabilities.json',
        layoutAsset: 'assets/config/chassis.v2.layout.json',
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
              child: SingleChildScrollView(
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
      expect(runtime.canBegin, isTrue);
      expect(store.ops.where((op) => op == 'begin'), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      runtime.dispose();
    },
  );
}
