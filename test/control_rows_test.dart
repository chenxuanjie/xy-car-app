import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/ccy/ui/control_rows.dart';

Widget _wrap(Widget child, {double width = 320}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(width: width, child: child),
    ),
  ),
);

void main() {
  testWidgets('滑杆拖动会改变数值', (tester) async {
    double? changed;
    await tester.pumpWidget(
      _wrap(
        CcySlider(
          value: 0,
          min: -1,
          max: 1,
          onChanged: (v) => changed = v,
        ),
      ),
    );
    final rect = tester.getRect(find.byType(CcySlider));
    await tester.dragFrom(rect.center, const Offset(60, 0));
    await tester.pump();
    expect(changed, isNotNull);
    expect(changed!, greaterThan(0));
  });

  testWidgets('禁用滑杆不响应拖动', (tester) async {
    double? changed;
    await tester.pumpWidget(
      _wrap(
        CcySlider(
          value: 0,
          min: -1,
          max: 1,
          enabled: false,
          onChanged: (v) => changed = v,
        ),
      ),
    );
    final rect = tester.getRect(find.byType(CcySlider));
    await tester.dragFrom(rect.center, const Offset(60, 0));
    await tester.pump();
    expect(changed, isNull);
  });

  testWidgets('双极滑杆以 0 为中心：拖到最左得到最小值', (tester) async {
    double? changed;
    await tester.pumpWidget(
      _wrap(
        CcyBipolarSlider(
          value: 0,
          min: -1,
          max: 1,
          onChanged: (v) => changed = v,
        ),
      ),
    );
    final rect = tester.getRect(find.byType(CcyBipolarSlider));
    // 控件上部 26px 是轨道，下部是刻度标签
    await tester.tapAt(Offset(rect.left + 1, rect.top + 12));
    await tester.pump();
    expect(changed, isNotNull);
    expect(changed!, closeTo(-1, 0.06));
  });

  testWidgets('分段键点击切换选中项', (tester) async {
    var index = 0;
    await tester.pumpWidget(
      _wrap(
        CcySegmentedRow(
          label: '构型',
          options: const ['麦轮', '差速', '轮腿'],
          selectedIndex: index,
          onChanged: (i) => index = i,
        ),
      ),
    );
    await tester.tap(find.text('差速'));
    await tester.pump();
    expect(index, 1);
  });

  testWidgets('阈值对：拖低手柄使告警值变大，且不超过高手柄', (tester) async {
    var low = 2.0;
    var high = 8.0;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (context, setState) => CcyThresholdBar(
            low: low,
            high: high,
            min: 0,
            max: 10,
            onChanged: (l, h) => setState(() {
              low = l;
              high = h;
            }),
          ),
        ),
        width: 400,
      ),
    );
    final rect = tester.getRect(find.byType(CcyThresholdBar));
    final lowX = rect.left + rect.width * 0.2;
    await tester.dragFrom(Offset(lowX, rect.top + 10), const Offset(80, 0));
    await tester.pump();
    expect(low, greaterThan(2.0));
    expect(low, lessThan(high));
    expect(high, 8.0);
  });

  testWidgets('阈值对：高手柄被钳制在低手柄右侧', (tester) async {
    var low = 2.0;
    var high = 8.0;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (context, setState) => CcyThresholdBar(
            low: low,
            high: high,
            min: 0,
            max: 10,
            onChanged: (l, h) => setState(() {
              low = l;
              high = h;
            }),
          ),
        ),
        width: 400,
      ),
    );
    final rect = tester.getRect(find.byType(CcyThresholdBar));
    final highX = rect.left + rect.width * 0.8;
    await tester.dragFrom(Offset(highX, rect.top + 10), const Offset(-300, 0));
    await tester.pump();
    expect(high, greaterThan(low));
  });

  testWidgets('保压按钮按住 800ms 才触发', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      _wrap(
        CcyHoldAction(
          label: '急停',
          holdMs: 800,
          onPressed: () => pressed++,
        ),
      ),
    );
    final center = tester.getCenter(find.byType(CcyHoldAction));
    // Ticker 需要多帧推进：单次 pump 只会产生一帧
    Future<void> hold(int ms) async {
      final gesture = await tester.startGesture(center);
      for (var elapsed = 0; elapsed < ms; elapsed += 100) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await gesture.up();
      await tester.pump();
    }

    await hold(300);
    expect(pressed, 0, reason: '未按满不应触发');

    await hold(1000);
    expect(pressed, 1);
  });

  testWidgets('胶囊开关点击翻转', (tester) async {
    var on = false;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (context, setState) => CcyPillSwitch(
            on: on,
            onChanged: (v) => setState(() => on = v),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(CcyPillSwitch));
    await tester.pump(const Duration(milliseconds: 200));
    expect(on, isTrue);
  });
}
