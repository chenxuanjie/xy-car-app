import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:dart_webrtc/dart_webrtc.dart' show MediaStreamWeb;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:web/web.dart' as web;

import 'video_latency.dart';

@JS('RTCRtpScriptTransform')
extension type _ScriptTransform._(JSObject _) implements JSObject {
  external factory _ScriptTransform(web.Worker worker);
}

class VideoLatencyMonitor {
  VideoLatencyMonitor({required this.readClock, required this.onReading});

  final Future<Map<String, dynamic>> Function() readClock;
  final ValueChanged<VideoLatencyReading> onReading;
  final _stamps = <int, int>{};
  web.Worker? _worker;
  web.HTMLVideoElement? _element;
  Timer? _ticker, _clockTimer;
  int? _callback, _displayedRtp, _displayedUs;
  VideoClockSample? _clock;
  int _clockUpdatedUs = 0;
  bool _disposed = false, _synchronizing = false, _supported = false;

  int _nowUs() =>
      ((web.window.performance.timeOrigin + web.window.performance.now()) *
              1000)
          .round();

  void _status(VideoLatencyStatus status) =>
      onReading((status: status, milliseconds: null, uncertaintyMs: null));

  Future<void> attach(RTCRtpReceiver receiver) async {
    _supported =
        globalContext.hasProperty('RTCRtpScriptTransform'.toJS).toDart &&
        web.HTMLVideoElement()
            .hasProperty('requestVideoFrameCallback'.toJS)
            .toDart;
    if (!_supported) {
      _status(VideoLatencyStatus.unsupported);
      return;
    }
    // Load as a same-origin module so the browser exposes the encoded transform event.
    final workerUrl = ui_web.assetManager.getAssetUrl(
      'assets/video/video_capture_worker.js',
    );
    final worker = web.Worker(
      workerUrl.toJS,
      web.WorkerOptions(type: 'module'),
    );
    _worker = worker;
    worker.onmessage = ((web.MessageEvent event) {
      if (_disposed) return;
      final message = event.data.dartify()! as Map;
      if (message['failed'] == true) {
        _supported = false;
        _status(VideoLatencyStatus.unsupported);
        return;
      }
      _stamps[(message['rtp'] as num).toInt()] = (message['captureUs'] as num)
          .toInt();
      if (_stamps.length > 256) _stamps.remove(_stamps.keys.first);
    }).toJS;
    worker.onerror = ((web.Event event) {
      if (_disposed) return;
      _supported = false;
      _status(VideoLatencyStatus.unsupported);
    }).toJS;
    // dart_webrtc exposes the browser receiver through this public bridge getter.
    final JSObject browserReceiver = (receiver as dynamic).jsRtpReceiver;
    browserReceiver.setProperty('transform'.toJS, _ScriptTransform(worker));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _publish());
    _clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_synchronize());
    });
    unawaited(_synchronize());
  }

  Future<void> _synchronize() async {
    if (_disposed || _synchronizing) return;
    _synchronizing = true;
    VideoClockSample? best;
    try {
      for (var i = 0; i < 5 && !_disposed; i++) {
        final sent = _nowUs();
        final result = await readClock();
        final received = _nowUs();
        if (_disposed) return;
        final sample = VideoClockSample(
          localSentUs: sent,
          boardReceivedUs: (result['received_us'] as num).toInt(),
          boardSentUs: (result['sent_us'] as num).toInt(),
          localReceivedUs: received,
        );
        if (sample.valid &&
            (best == null || sample.networkUs < best.networkUs)) {
          best = sample;
        }
      }
      if (!_disposed && best != null) {
        _clock = best;
        _clockUpdatedUs = _nowUs();
      }
    } catch (error) {
      debugPrint('Video clock synchronization: $error');
    } finally {
      _synchronizing = false;
    }
  }

  Widget videoView(RTCVideoRenderer renderer) => HtmlElementView.fromTagName(
    key: ValueKey(renderer.textureId),
    tagName: 'video',
    onElementCreated: (element) {
      if (_disposed) return;
      final video = element as web.HTMLVideoElement;
      _element = video;
      video
        ..autoplay = true
        ..muted = true
        ..playsInline = true
        ..srcObject = (renderer.srcObject! as MediaStreamWeb).jsStream;
      video.style
        ..width = '100%'
        ..height = '100%'
        ..objectFit = 'contain'
        ..pointerEvents = 'none';
      if (_supported) _nextFrame();
    },
  );

  void _nextFrame() {
    if (_disposed || !_supported) return;
    _callback = _element!.requestVideoFrameCallback(
      ((double now, JSObject metadata) {
        if (_disposed) return;
        final rtp = metadata.getProperty<JSNumber?>('rtpTimestamp'.toJS);
        if (rtp != null) {
          _displayedRtp = rtp.toDartInt;
          final display = metadata
              .getProperty<JSNumber>('expectedDisplayTime'.toJS)
              .toDartDouble;
          _displayedUs = ((web.window.performance.timeOrigin + display) * 1000)
              .round();
        }
        _nextFrame();
      }).toJS,
    );
  }

  void _publish() {
    if (_disposed || !_supported) return;
    final clock = _clock;
    if (clock == null || _nowUs() - _clockUpdatedUs > 30000000) {
      _status(VideoLatencyStatus.synchronizing);
      return;
    }
    final displayed = _displayedUs;
    if (displayed == null || _nowUs() - displayed > 2000000) {
      _status(VideoLatencyStatus.stalled);
      return;
    }
    final captured = _stamps[_displayedRtp];
    final latency = captured == null
        ? null
        : clock.latencyMs(captured, displayed);
    if (latency == null) {
      _status(VideoLatencyStatus.noTimestamp);
      return;
    }
    onReading((
      status: VideoLatencyStatus.ready,
      milliseconds: latency,
      uncertaintyMs: clock.uncertaintyMs,
    ));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ticker?.cancel();
    _clockTimer?.cancel();
    if (_callback case final id?) _element?.cancelVideoFrameCallback(id);
    _worker?.terminate();
    _element?.srcObject = null;
    _stamps.clear();
  }
}
