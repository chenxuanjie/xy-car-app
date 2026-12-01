import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/video/object_detections.dart';

void main() {
  final payload = <String, dynamic>{
    'capture_mode': '1080p',
    'capture_us': 1,
    'objects': [
      {
        'cls_id': 0,
        'cls': 'person',
        'score': 0.9,
        'bbox': [0.1, 0.2, 0.3, 0.8],
      },
      {
        'cls_id': 5,
        'cls': 'bus',
        'score': 0.8,
        'bbox': [0.5, 0.2, 0.9, 0.8],
      },
    ],
  };

  test('accepts detection reports for the full HD capture mode', () {
    expect(VideoDetectionFrame.parse(payload)?.objects.length, 2);
    expect(
      VideoDetectionFrame.parse({...payload, 'capture_mode': '480p'}),
      isNull,
    );
  });

  testWidgets(
    'draws only visible COCO joints and edges with two visible ends',
    (tester) async {
      final keypoints = List<List<double>?>.filled(17, null);
      keypoints[0] = [0.5, 0.2, 0.9];
      keypoints[1] = [0.4, 0.25, 0.8];
      keypoints[2] = [0.6, 0.25, 0.4];
      final payload = <String, dynamic>{
        'capture_mode': '1080p',
        'capture_us': 2,
        'people': [
          {
            'bbox': [0.3, 0.1, 0.7, 0.9],
            'score': 0.85,
            'keypoints': keypoints,
          },
        ],
      };
      expect(VideoDetectionFrame.parse(payload), isNull);
      final frame = VideoDetectionFrame.parse(payload, pose: true);
      expect(frame?.objects.single.keypoints.length, 17);
      final frames = StreamController<VideoDetectionFrame?>();
      addTearDown(frames.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 100,
              child: DetectionOverlay(frames: frames.stream, onlyPeople: false),
            ),
          ),
        ),
      );
      frames.add(frame);
      await tester.pump();
      final drawing = find.descendant(
        of: find.byType(DetectionOverlay),
        matching: find.byType(CustomPaint),
      );
      expect(drawing, paintsExactlyCountTimes(#drawCircle, 2));
      expect(drawing, paintsExactlyCountTimes(#drawLine, 1));
      frames.add(null);
      await tester.pump();
      expect(drawing, paintsNothing);
    },
  );

  testWidgets('filters boxes locally and clears them after 600 ms', (
    tester,
  ) async {
    final frames = StreamController<VideoDetectionFrame?>();
    addTearDown(frames.close);
    const person = Rect.fromLTRB(20, 20, 60, 80);
    const bus = Rect.fromLTRB(100, 20, 180, 80);

    Future<void> show({required bool onlyPeople}) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            height: 100,
            child: DetectionOverlay(
              frames: frames.stream,
              onlyPeople: onlyPeople,
            ),
          ),
        ),
      ),
    );

    Finder drawing() => find.descendant(
      of: find.byType(DetectionOverlay),
      matching: find.byType(CustomPaint),
    );

    await show(onlyPeople: false);
    frames.add(VideoDetectionFrame.parse(payload));
    await tester.pump();
    expect(
      drawing(),
      paints
        ..rect(rect: person, style: PaintingStyle.stroke)
        ..rect(style: PaintingStyle.fill)
        ..rect(rect: bus, style: PaintingStyle.stroke),
    );
    expect(drawing(), paintsExactlyCountTimes(#drawRect, 4));

    await show(onlyPeople: true);
    expect(drawing(), paints..rect(rect: person, style: PaintingStyle.stroke));
    expect(drawing(), paintsExactlyCountTimes(#drawRect, 2));

    await tester.pump(const Duration(milliseconds: 600));
    expect(drawing(), paintsNothing);
  });
}
