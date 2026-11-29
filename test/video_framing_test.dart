import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/video/video_framing.dart';

void main() {
  const source = Size(160, 90);
  const viewport = Size(200, 200);

  test('video fit keeps the source aspect ratio and centers the crop', () {
    final zoom = VideoZoom();
    addTearDown(zoom.dispose);

    expect(
      zoom.frame(source, viewport, VideoFit.contain),
      const Rect.fromLTWH(0, 43.75, 200, 112.5),
    );
    final cover = zoom.frame(source, viewport, VideoFit.cover);
    expect(cover.width / cover.height, closeTo(16 / 9, 1e-9));
    expect(cover.center, const Offset(100, 100));
    expect(cover.intersect(Offset.zero & viewport), Offset.zero & viewport);
  });

  test(
    'zoom preserves the anchor, clamps drag and resets to the full frame',
    () {
      final zoom = VideoZoom();
      addTearDown(zoom.dispose);
      const fit = VideoFit.contain;
      const anchor = Offset(150, 100);

      void adjust(double factor, {Offset pan = Offset.zero}) => zoom.adjust(
        video: source,
        viewport: viewport,
        fit: fit,
        anchor: anchor,
        factor: factor,
        pan: pan,
      );

      adjust(2);
      expect(
        zoom.frame(source, viewport, fit),
        const Rect.fromLTWH(-150, -12.5, 400, 225),
      );
      adjust(500, pan: const Offset(10000, -10000));
      expect(
        zoom.frame(source, viewport, fit),
        const Rect.fromLTWH(0, -250, 800, 450),
      );
      adjust(0.001);
      expect(zoom.isZoomed, isFalse);
      expect(
        zoom.frame(source, viewport, fit),
        const Rect.fromLTWH(0, 43.75, 200, 112.5),
      );
    },
  );

  testWidgets(
    'wheel and pinch zoom the picture while leaving the overlay in place',
    (tester) async {
      final zoom = VideoZoom();
      addTearDown(zoom.dispose);
      const pictureKey = ValueKey('picture');
      const overlayKey = ValueKey('overlay');
      const viewportKey = ValueKey('viewport');
      const fit = VideoFit.contain;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: viewport,
              child: VideoViewport(
                key: viewportKey,
                zoom: zoom,
                fit: fit,
                videoSize: source,
                picture: const ColoredBox(key: pictureKey, color: Colors.blue),
                overlays: (_) => const [
                  Positioned(
                    top: 8,
                    left: 8,
                    child: SizedBox.square(key: overlayKey, dimension: 20),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byKey(viewportKey));
      final overlay = tester.getRect(find.byKey(overlayKey));
      final picture = tester.element(find.byKey(pictureKey));
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      expect(zoom.isZoomed, isTrue);
      expect(tester.getSize(find.byKey(pictureKey)).width, greaterThan(200));
      expect(tester.element(find.byKey(pictureKey)), same(picture));
      expect(tester.getRect(find.byKey(overlayKey)), overlay);

      zoom.reset();
      final left = await tester.startGesture(center - const Offset(20, 0));
      final right = await tester.startGesture(center + const Offset(20, 0));
      await left.moveBy(const Offset(-25, 0));
      await right.moveBy(const Offset(25, 0));
      await right.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(zoom.isZoomed, isTrue);
      expect(tester.element(find.byKey(pictureKey)), same(picture));
      await left.up();
      await right.up();

      zoom.reset();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(zoom.isZoomed, isTrue);
    },
  );
}
