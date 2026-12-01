import 'dart:async';

import 'package:flutter/material.dart';

import '../app_modules.dart' show localized;

final class VideoDetection {
  const VideoDetection(this.bounds, this.classId, this.label, this.score);

  final Rect bounds;
  final int classId;
  final String label;
  final double score;
}

final class VideoDetectionFrame {
  const VideoDetectionFrame(this.captureUs, this.objects);

  final int captureUs;
  final List<VideoDetection> objects;

  static VideoDetectionFrame? parse(Map<String, dynamic> payload) {
    final captureUs = payload['capture_us'];
    final objects = payload['objects'];
    if (payload['capture_mode'] != '1080p' ||
        captureUs is! int ||
        captureUs <= 0 ||
        objects is! List ||
        objects.length > 32) {
      return null;
    }
    final detections = <VideoDetection>[];
    for (final object in objects) {
      if (object is! Map) return null;
      final bbox = object['bbox'];
      final classId = object['cls_id'];
      final label = object['cls'];
      final score = object['score'];
      if (bbox is! List ||
          bbox.length != 4 ||
          bbox.any(
            (value) =>
                value is! num || !value.isFinite || value < 0 || value > 1,
          ) ||
          classId is! int ||
          classId < 0 ||
          classId >= 80 ||
          label is! String ||
          label.isEmpty ||
          score is! num ||
          !score.isFinite ||
          score < 0 ||
          score > 1) {
        return null;
      }
      final bounds = Rect.fromLTRB(
        (bbox[0] as num).toDouble(),
        (bbox[1] as num).toDouble(),
        (bbox[2] as num).toDouble(),
        (bbox[3] as num).toDouble(),
      );
      if (bounds.isEmpty) return null;
      detections.add(VideoDetection(bounds, classId, label, score.toDouble()));
    }
    return VideoDetectionFrame(captureUs, detections);
  }
}

class DetectionOverlay extends StatefulWidget {
  const DetectionOverlay({
    super.key,
    required this.frames,
    required this.onlyPeople,
  });

  final Stream<VideoDetectionFrame?> frames;
  final bool onlyPeople;

  @override
  State<DetectionOverlay> createState() => _DetectionOverlayState();
}

class _DetectionOverlayState extends State<DetectionOverlay> {
  static const _expiry = Duration(milliseconds: 600);
  final _objects = ValueNotifier<List<VideoDetection>>(const []);
  StreamSubscription<VideoDetectionFrame?>? _subscription;
  Timer? _deadline;
  int _lastCaptureUs = 0;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(DetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.frames != widget.frames) _subscribe();
  }

  void _subscribe() {
    _subscription?.cancel();
    _clear();
    _subscription = widget.frames.listen((frame) {
      if (frame == null) {
        _clear();
        return;
      }
      if (frame.captureUs <= _lastCaptureUs) return;
      _lastCaptureUs = frame.captureUs;
      _deadline?.cancel();
      _objects.value = frame.objects;
      _deadline = Timer(_expiry, _clear);
    });
  }

  void _clear() {
    _deadline?.cancel();
    _lastCaptureUs = 0;
    _objects.value = const [];
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _deadline?.cancel();
    _objects.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _DetectionPainter(
          _objects,
          widget.onlyPeople,
          Theme.of(context).colorScheme.tertiary,
          Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: Colors.white) ??
              const TextStyle(fontSize: 12, color: Colors.white),
          localized(context, '人', 'person'),
          Directionality.of(context),
        ),
      ),
    ),
  );
}

class _DetectionPainter extends CustomPainter {
  _DetectionPainter(
    this.objects,
    this.onlyPeople,
    this.color,
    this.labelStyle,
    this.personLabel,
    this.direction,
  ) : super(repaint: objects);

  final ValueNotifier<List<VideoDetection>> objects;
  final bool onlyPeople;
  final Color color;
  final TextStyle labelStyle;
  final String personLabel;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 8 || size.height <= 4) return;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final background = Paint()..color = const Color(0xcc000000);
    final labels = <Rect>[];
    for (final object in objects.value) {
      if (onlyPeople && object.classId != 0) continue;
      final bounds = object.bounds;
      final box = Rect.fromLTRB(
        bounds.left * size.width,
        bounds.top * size.height,
        bounds.right * size.width,
        bounds.bottom * size.height,
      );
      canvas.drawRect(box, stroke);
      final label = TextPainter(
        text: TextSpan(
          text:
              '${object.classId == 0 ? personLabel : object.label} ${(object.score * 100).round()}%',
          style: labelStyle,
        ),
        textDirection: direction,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width - 8);
      final width = label.width + 8;
      final height = label.height + 4;
      final left = box.left.clamp(0.0, size.width - width);
      final topLimit = (size.height - height).clamp(0.0, size.height);
      var badge = Rect.fromLTWH(
        left,
        (box.top - height).clamp(0.0, topLimit),
        width,
        height,
      );
      // Try the next row over the box before moving the label inside it.
      if (badge.top >= height && labels.any(badge.overlaps)) {
        badge = badge.translate(0, -height);
      }
      if (labels.any(badge.overlaps)) {
        badge = Rect.fromLTWH(
          left,
          box.top.clamp(0.0, topLimit),
          width,
          height,
        );
      }
      labels.add(badge);
      canvas.drawRect(badge, background);
      label.paint(canvas, badge.topLeft + const Offset(4, 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _DetectionPainter old) =>
      old.objects != objects ||
      old.onlyPeople != onlyPeople ||
      old.color != color ||
      old.labelStyle != labelStyle ||
      old.personLabel != personLabel ||
      old.direction != direction;
}
