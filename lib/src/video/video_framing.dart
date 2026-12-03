import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_modules.dart' show localized;

enum VideoFit { contain, cover }

class VideoZoom extends ChangeNotifier {
  static const minScale = 1.0;
  static const maxScale = 4.0;
  static const _center = Offset(0.5, 0.5);

  double _scale = minScale;
  Offset _centerInSource = _center;

  bool get isZoomed => _scale > minScale;

  void reset() => _update(minScale, _center);

  Rect frame(Size video, Size viewport, VideoFit fit) =>
      _frame(video, viewport, fit, _scale, _centerInSource);

  void adjust({
    required Size video,
    required Size viewport,
    required VideoFit fit,
    required Offset anchor,
    required double factor,
    Offset pan = Offset.zero,
  }) {
    final nextScale = (_scale * factor).clamp(minScale, maxScale);
    if (nextScale == minScale) {
      reset();
      return;
    }
    final previous = frame(video, viewport, fit);
    final nextSize = previous.size * (nextScale / _scale);
    final viewportCenter = viewport.center(Offset.zero);
    final sourcePoint = Offset(
      (anchor.dx - previous.left) / previous.width,
      (anchor.dy - previous.top) / previous.height,
    );
    final adjustment = viewportCenter - anchor - pan;
    final next = _frame(
      video,
      viewport,
      fit,
      nextScale,
      sourcePoint +
          Offset(
            adjustment.dx / nextSize.width,
            adjustment.dy / nextSize.height,
          ),
    );
    _update(
      nextScale,
      Offset(
        (viewportCenter.dx - next.left) / next.width,
        (viewportCenter.dy - next.top) / next.height,
      ),
    );
  }

  Rect _frame(
    Size video,
    Size viewport,
    VideoFit fit,
    double scale,
    Offset center,
  ) {
    final widthRatio = viewport.width / video.width;
    final heightRatio = viewport.height / video.height;
    final base = fit == VideoFit.cover
        ? math.max(widthRatio, heightRatio)
        : math.min(widthRatio, heightRatio);
    final size = video * (base * scale);
    double origin(double available, double extent, double focus) {
      if (extent <= available) return (available - extent) / 2;
      return (available / 2 - focus * extent).clamp(available - extent, 0.0);
    }

    return Rect.fromLTWH(
      origin(viewport.width, size.width, center.dx),
      origin(viewport.height, size.height, center.dy),
      size.width,
      size.height,
    );
  }

  void _update(double scale, Offset center) {
    if (_scale == scale && _centerInSource == center) return;
    _scale = scale;
    _centerInSource = center;
    notifyListeners();
  }
}

class VideoViewport extends StatefulWidget {
  const VideoViewport({
    super.key,
    required this.zoom,
    required this.fit,
    required this.videoSize,
    required this.picture,
    required this.overlays,
  });

  final VideoZoom zoom;
  final VideoFit fit;
  final Size? videoSize;
  final Widget picture;
  final List<Widget> Function(Rect? visibleFrame) overlays;

  @override
  State<VideoViewport> createState() => _VideoViewportState();
}

class _VideoViewportState extends State<VideoViewport> {
  static const _wheelSensitivity = 200.0;
  static const _keyboardZoomStep = 1.25;
  double _gestureScale = 1;
  Offset _gestureFocalPoint = Offset.zero;
  bool _showFocus = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.biggest;
      final video = widget.videoSize;
      final canZoom = video != null && !video.isEmpty && !viewport.isEmpty;

      void zoomAtCenter(double factor) {
        widget.zoom.adjust(
          video: video!,
          viewport: viewport,
          fit: widget.fit,
          anchor: viewport.center(Offset.zero),
          factor: factor,
        );
      }

      return CallbackShortcuts(
        bindings: {
          if (canZoom) ...{
            const SingleActivator(LogicalKeyboardKey.equal): () =>
                zoomAtCenter(_keyboardZoomStep),
            const SingleActivator(LogicalKeyboardKey.equal, shift: true): () =>
                zoomAtCenter(_keyboardZoomStep),
            const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
                zoomAtCenter(_keyboardZoomStep),
            const SingleActivator(LogicalKeyboardKey.minus): () =>
                zoomAtCenter(1 / _keyboardZoomStep),
            const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
                zoomAtCenter(1 / _keyboardZoomStep),
          },
        },
        child: FocusableActionDetector(
          enabled: canZoom,
          onShowFocusHighlight: (show) {
            if (mounted) setState(() => _showFocus = show);
          },
          child: Listener(
            onPointerSignal: !canZoom
                ? null
                : (event) {
                    if (event is! PointerScrollEvent ||
                        event.scrollDelta.dy == 0) {
                      return;
                    }
                    GestureBinding.instance.pointerSignalResolver.register(
                      event,
                      (_) {
                        widget.zoom.adjust(
                          video: video,
                          viewport: viewport,
                          fit: widget.fit,
                          anchor: event.localPosition,
                          factor: math.exp(
                            -event.scrollDelta.dy / _wheelSensitivity,
                          ),
                        );
                      },
                    );
                  },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: !canZoom
                  ? null
                  : (details) {
                      _gestureScale = 1;
                      _gestureFocalPoint = details.localFocalPoint;
                    },
              onScaleUpdate: !canZoom
                  ? null
                  : (details) {
                      if (details.scale <= 0) return;
                      widget.zoom.adjust(
                        video: video,
                        viewport: viewport,
                        fit: widget.fit,
                        anchor: _gestureFocalPoint,
                        factor: details.scale / _gestureScale,
                        pan: details.localFocalPoint - _gestureFocalPoint,
                      );
                      _gestureScale = details.scale;
                      _gestureFocalPoint = details.localFocalPoint;
                    },
              child: ListenableBuilder(
                listenable: widget.zoom,
                child: IgnorePointer(child: widget.picture),
                builder: (context, picture) {
                  final bounds = Offset.zero & viewport;
                  final frame = canZoom
                      ? widget.zoom.frame(video, viewport, widget.fit)
                      : bounds;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fromRect(rect: frame, child: picture!),
                      ...widget.overlays(
                        canZoom ? frame.intersect(bounds) : null,
                      ),
                      if (_showFocus)
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: Theme.of(context).colorScheme.primary,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}

class VideoToolbarActions extends StatelessWidget {
  const VideoToolbarActions({
    super.key,
    required this.zoom,
    required this.fit,
    required this.onToggleFit,
    this.onDiagnose,
    this.dense = false,
  });

  final VideoZoom zoom;
  final VideoFit fit;
  final VoidCallback onToggleFit;
  final VoidCallback? onDiagnose;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final fill = fit == VideoFit.cover;
    final extent = dense ? 32.0 : 44.0;
    final style = IconButton.styleFrom(
      minimumSize: Size.square(extent),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onDiagnose case final diagnose?)
          IconButton(
            style: style,
            tooltip: localized(context, '诊断画面', 'Diagnose video'),
            icon: const Icon(Icons.support_agent_outlined, size: 20),
            onPressed: diagnose,
          ),
        IconButton(
          key: const ValueKey('video.fit'),
          style: style,
          tooltip: fill
              ? localized(context, '完整显示', 'Show full frame')
              : localized(context, '铺满画面', 'Fill video area'),
          icon: Icon(
            fill ? Icons.fit_screen : Icons.fit_screen_outlined,
            size: 20,
          ),
          isSelected: fill,
          onPressed: onToggleFit,
        ),
        ListenableBuilder(
          listenable: zoom,
          builder: (context, _) => IconButton(
            key: const ValueKey('video.zoom.reset'),
            style: style,
            tooltip: localized(context, '恢复 1×', 'Reset to 1×'),
            icon: const Text('1×'),
            onPressed: zoom.isZoomed ? zoom.reset : null,
          ),
        ),
      ],
    );
  }
}
