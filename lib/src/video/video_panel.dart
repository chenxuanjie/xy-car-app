import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../app_modules.dart' show isBoardWeb, localized;
import '../ccy/data/store.dart';
import '../network/service_http_client.dart';
import '../station/vehicle_discovery.dart';
import 'video_profile.dart';
import 'video_latency.dart';
import 'video_latency_monitor.dart';

class VehicleVideo extends StatefulWidget {
  const VehicleVideo({
    super.key,
    required this.store,
    required this.routes,
    required this.profile,
    required this.showLatency,
    this.shown = true,
  });

  final Store store;
  final RouteObserver<PageRoute<dynamic>> routes;
  final VideoProfile profile;
  final bool showLatency;
  final bool shown;

  @override
  State<VehicleVideo> createState() => _VehicleVideoState();
}

class _VehicleVideoState extends State<VehicleVideo> with RouteAware {
  int _attempt = 0;
  bool _foreground = true;
  VehicleRouteTarget? _playbackTarget;
  late final AppLifecycleListener _lifecycle;
  PageRoute<dynamic>? _route;
  bool _routeVisible = true;
  bool get _visible => widget.shown && _routeVisible;

  @override
  void initState() {
    super.initState();
    if (widget.shown) _playbackTarget = widget.store.activeTarget;
    widget.store.addListener(_observeTarget);
    _lifecycle = AppLifecycleListener(
      onHide: () => setState(() {
        _foreground = false;
        _playbackTarget = null;
      }),
      onShow: () => setState(() {
        _foreground = true;
        if (_visible) _playbackTarget = widget.store.activeTarget;
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is! PageRoute<dynamic> || identical(route, _route)) return;
    widget.routes.unsubscribe(this);
    _route = route;
    widget.routes.subscribe(this, route);
  }

  @override
  void didPushNext() => setState(() => _routeVisible = false);

  @override
  void didPopNext() => setState(() {
    _routeVisible = true;
    if (_foreground && widget.shown) {
      _playbackTarget = widget.store.activeTarget;
    }
  });

  @override
  void didUpdateWidget(VehicleVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_observeTarget);
      widget.store.addListener(_observeTarget);
      _playbackTarget = null;
    }
    if (_foreground && _visible) {
      _playbackTarget = widget.store.activeTarget;
    }
  }

  void _observeTarget() {
    final target = widget.store.activeTarget;
    if (target == _playbackTarget) return;
    if (_playbackTarget == null && (!_foreground || !_visible)) return;
    setState(() => _playbackTarget = _foreground && _visible ? target : null);
  }

  @override
  void dispose() {
    widget.routes.unsubscribe(this);
    widget.store.removeListener(_observeTarget);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !widget.shown,
    child: IgnorePointer(ignoring: !widget.shown, child: _video(context)),
  );

  Widget _video(BuildContext context) {
    final target = _playbackTarget;
    if (target == null) {
      return widget.shown
          ? _VideoMessage(localized(context, '无信号输入', 'NO SIGNAL'))
          : const SizedBox.shrink();
    }
    final remote = target.route == VehicleRoute.remote;
    final path = '/${widget.profile.path}/whep';
    final Uri? endpoint = remote
        ? null
        : isBoardWeb && target.endpoint.host == Uri.base.host
        ? Uri.base.resolve('/media$path')
        : Uri(
            scheme: 'http',
            host: target.endpoint.host,
            port: 8889,
            path: path,
          );
    return _WhepVideo(
      key: ValueKey((
        target,
        widget.profile.path,
        _attempt,
        widget.showLatency,
      )),
      lanEndpoint: endpoint,
      store: widget.store,
      visible: _visible,
      profile: widget.profile.path,
      showLatency: widget.showLatency,
      readClock: widget.store.requestVideoClock,
      onRetry: () => setState(() => _attempt++),
    );
  }
}

class _VideoMessage extends StatelessWidget {
  const _VideoMessage(this.text, {this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.videocam_outlined, color: Colors.white54, size: 32),
          const SizedBox(height: 8),
          Text(text, style: const TextStyle(color: Colors.white70)),
          if (onRetry case final retry?)
            TextButton(
              onPressed: retry,
              child: Text(localized(context, '重试', 'Retry')),
            ),
        ],
      ),
    ),
  );
}

class _WhepVideo extends StatefulWidget {
  const _WhepVideo({
    required super.key,
    required this.lanEndpoint,
    required this.store,
    required this.visible,
    required this.profile,
    required this.onRetry,
    required this.showLatency,
    required this.readClock,
  });

  final Uri? lanEndpoint;
  final Store store;
  final bool visible;
  final String profile;
  final VoidCallback onRetry;
  final bool showLatency;
  final Future<Map<String, dynamic>> Function() readClock;

  @override
  State<_WhepVideo> createState() => _WhepVideoState();
}

class _WhepVideoState extends State<_WhepVideo> {
  static const _iceTimeout = Duration(seconds: 3);
  static const _requestTimeout = Duration(seconds: 10);
  static const _firstFrameTimeout = Duration(seconds: 15);
  static const _remoteFrameTimeout = Duration(seconds: 25);
  static const _leaseRenewal = Duration(seconds: 5);
  static const _standbyDelay = Duration(seconds: 2);
  static const _deleteTimeout = Duration(seconds: 2);
  final _renderer = RTCVideoRenderer();
  final _http = createServiceHttpClient();
  RTCPeerConnection? _peer;
  Uri? _resource;
  late final Future<void> _opening;
  Future<void>? _closing;
  Timer? _firstFrameTimer;
  Timer? _renewalTimer;
  Timer? _standbyTimer;
  String? _lease;
  String? _playbackId;
  bool _visible = true;
  String? _relayError;
  bool _initialized = false;
  Size? _videoSize;
  bool _failed = false;
  bool _disposed = false;
  VideoLatencyMonitor? _latencyMonitor;
  VideoLatencyReading _latency = (
    status: VideoLatencyStatus.synchronizing,
    milliseconds: null,
    uncertaintyMs: null,
  );

  bool get _active => !_disposed && !_failed;
  bool get _remote => widget.lanEndpoint == null;
  bool get _hasPicture => _videoSize != null;

  @override
  void initState() {
    super.initState();
    _renderer.addListener(_onVideoSize);
    final frameTimeout = _remote ? _remoteFrameTimeout : _firstFrameTimeout;
    _firstFrameTimer = Timer(frameTimeout, () {
      _fail(TimeoutException('No WHEP video frame', frameTimeout));
    });
    _opening = _connect();
    _syncVisibility();
  }

  @override
  void didUpdateWidget(_WhepVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncVisibility();
  }

  void _syncVisibility() {
    _standbyTimer?.cancel();
    if (widget.visible) {
      _setVisible(true);
    } else {
      _standbyTimer = Timer(_standbyDelay, () => _setVisible(false));
    }
  }

  void _setVisible(bool visible) {
    if (!_active || _visible == visible) return;
    _visible = visible;
    _reportVisibility().ignore();
  }

  Future<void> _connect() async {
    try {
      final endpoint = await _endpoint();
      if (!_active) return;
      await _renderer.initialize();
      if (!_active) return;
      setState(() => _initialized = true);

      final peer = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        'iceServers': <Map<String, Object>>[],
      });
      _peer = peer;
      if (!_active) return;
      peer.onTrack = (event) {
        if (_active &&
            event.track.kind == 'video' &&
            event.streams.isNotEmpty) {
          _renderer.srcObject = event.streams.first;
        }
      };
      peer.onConnectionState = (state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _fail(StateError('WHEP media connection failed'));
        }
      };
      final transceiver = await peer.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      if (widget.showLatency && _active) {
        _latencyMonitor = VideoLatencyMonitor(
          readClock: widget.readClock,
          onReading: (reading) {
            if (_active) setState(() => _latency = reading);
          },
        );
        await _latencyMonitor!.attach(transceiver.receiver);
        if (!_active) return;
      }
      final gathered = Completer<void>();
      const complete = RTCIceGatheringState.RTCIceGatheringStateComplete;
      peer.onIceGatheringState = (state) {
        if (state == complete && !gathered.isCompleted) gathered.complete();
      };
      await peer.setLocalDescription(await peer.createOffer());
      if (await peer.getIceGatheringState() != complete) {
        await gathered.future.timeout(_iceTimeout);
      }
      peer.onIceGatheringState = null;
      if (!_active) return;
      final offer = (await peer.getLocalDescription())?.sdp;
      if (offer == null || offer.isEmpty) {
        throw StateError('WHEP offer is empty');
      }
      const readinessDelays = [500, 1000, 1500, 2000, 3000, 3000];
      for (var attempt = 0; _active; attempt++) {
        final response = await _http
            .post(
              endpoint,
              headers: const {'Content-Type': 'application/sdp'},
              body: offer,
            )
            .timeout(_requestTimeout);
        final location = response.headers['location'];
        if (response.statusCode == 201 && location != null) {
          final resource = endpoint.resolve(location);
          if (resource.origin != endpoint.origin) {
            throw StateError('Invalid WHEP session origin');
          }
          _resource = resource;
          if (_active) {
            _trackPlayback(response.headers['id']);
            await peer.setRemoteDescription(
              RTCSessionDescription(response.body, 'answer'),
            );
          }
          return;
        }
        if (!_remote ||
            (response.statusCode != 404 && response.statusCode != 503) ||
            attempt == readinessDelays.length) {
          throw StateError('WHEP failed with HTTP ${response.statusCode}');
        }
        await Future<void>.delayed(
          Duration(milliseconds: readinessDelays[attempt]),
        );
      }
    } catch (error) {
      _fail(error);
    }
  }

  Future<Uri> _endpoint() async {
    if (widget.lanEndpoint case final endpoint?) return endpoint;
    final lease = widget.store.newVideoLease();
    _lease = lease;
    final status = await widget.store.requestVideo(
      lease,
      profile: widget.profile,
    );
    final url = status['whep_url'];
    final endpoint = url is String ? Uri.tryParse(url) : null;
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty) {
      throw StateError('Invalid public WHEP endpoint');
    }
    if (_active) _scheduleRenewal();
    return endpoint;
  }

  void _trackPlayback(String? playbackId) {
    if (playbackId == null || playbackId.isEmpty) return;
    _playbackId = playbackId;
    _lease ??= widget.store.newVideoLease();
    if (!_remote) _scheduleRenewal();
    _reportVisibility().ignore();
  }

  Future<void> _reportVisibility() async {
    final lease = _lease;
    final playbackId = _playbackId;
    if (!_active || lease == null || playbackId == null) return;
    await widget.store.requestVideo(
      lease,
      profile: widget.profile,
      playbackId: playbackId,
      visible: _visible,
      local: !_remote,
    );
  }

  void _scheduleRenewal() {
    _renewalTimer = Timer(_leaseRenewal, () async {
      if (!_active) return;
      try {
        if (_remote && _playbackId == null) {
          await widget.store.requestVideo(_lease!, profile: widget.profile);
        } else {
          await _reportVisibility();
        }
        if (_active) _scheduleRenewal();
      } catch (error) {
        if (_remote) {
          _fail(error);
        } else if (_active) {
          _scheduleRenewal();
        }
      }
    });
  }

  void _stopRelay() {
    _renewalTimer?.cancel();
    _standbyTimer?.cancel();
    final lease = _lease;
    _lease = null;
    if (lease != null) widget.store.requestVideo(lease).ignore();
  }

  void _onVideoSize() {
    if (!_active || _renderer.videoWidth < 1 || _renderer.videoHeight < 1) {
      return;
    }
    final videoSize = Size(
      _renderer.videoWidth.toDouble(),
      _renderer.videoHeight.toDouble(),
    );
    if (_videoSize == videoSize) return;
    _firstFrameTimer?.cancel();
    setState(() => _videoSize = videoSize);
  }

  void _fail(Object error) {
    if (!_active) return;
    debugPrint('Video playback: $error');
    _firstFrameTimer?.cancel();
    _latencyMonitor?.dispose();
    if (error is GatewayRequestException) _relayError = error.code;
    setState(() => _failed = true);
    _stopRelay();
    _scheduleClose();
  }

  void _scheduleClose() {
    _closing ??= _opening.then((_) => _release());
    unawaited(_closing!);
  }

  Future<void> _release() async {
    try {
      if (_resource case final resource?) {
        await _http.delete(resource).timeout(_deleteTimeout);
      }
    } catch (error) {
      debugPrint('Close WHEP resource: $error');
    } finally {
      _http.close();
      try {
        await _peer?.dispose();
      } finally {
        await _renderer.dispose();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _latencyMonitor?.dispose();
    _firstFrameTimer?.cancel();
    _stopRelay();
    _scheduleClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      final message = switch (_relayError) {
        'video_relay_unconfigured' => localized(
          context,
          '车辆尚未配置公网图传',
          'Vehicle video relay is not configured',
        ),
        'video_profile_busy' => localized(
          context,
          '其他观看端正在使用不同画质',
          'Another viewer is using a different profile',
        ),
        _ => localized(context, '视频连接失败', 'Video connection failed'),
      };
      return _VideoMessage(message, onRetry: widget.onRetry);
    }
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_initialized && _renderer.srcObject != null)
            _latencyMonitor?.videoView(_renderer) ?? RTCVideoView(_renderer),
          if (widget.showLatency && _videoSize != null)
            _VideoOsd(
              videoSize: _videoSize!,
              child: Tooltip(
                message: _latency.uncertaintyMs == null
                    ? localized(
                        context,
                        '摄像头采集到页面显示',
                        'Camera capture to display',
                      )
                    : localized(
                        context,
                        '摄像头采集到页面显示；时钟误差约 ±${_latency.uncertaintyMs!.ceil()} ms',
                        'Capture to display; clock uncertainty ±${_latency.uncertaintyMs!.ceil()} ms',
                      ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      switch (_latency.status) {
                        VideoLatencyStatus.ready => localized(
                          context,
                          '画面延迟 ${_latency.milliseconds!.round()} ms',
                          'Video latency ${_latency.milliseconds!.round()} ms',
                        ),
                        VideoLatencyStatus.synchronizing => localized(
                          context,
                          '延迟：校准中',
                          'Latency: synchronizing',
                        ),
                        VideoLatencyStatus.stalled => localized(
                          context,
                          '延迟：画面停滞',
                          'Latency: stalled',
                        ),
                        VideoLatencyStatus.unsupported => localized(
                          context,
                          '延迟：当前平台不支持',
                          'Latency: unsupported',
                        ),
                        VideoLatencyStatus.noTimestamp => localized(
                          context,
                          '延迟：不可用',
                          'Latency: unavailable',
                        ),
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
          if (!_hasPicture)
            Center(
              child: Text(localized(context, '正在连接视频…', 'Connecting video…')),
            ),
        ],
      ),
    );
  }
}

class _VideoOsd extends StatelessWidget {
  const _VideoOsd({required this.videoSize, required this.child});

  static const _inset = 10.0;
  static const _toolbarClearance = 64.0;

  final Size videoSize;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = Offset.zero & constraints.biggest;
      final fitted = applyBoxFit(BoxFit.contain, videoSize, viewport.size);
      final frame = Alignment.center.inscribe(fitted.destination, viewport);
      // The station toolbar overlays the viewport. Anchor to the picture and clear
      // the toolbar only when the picture extends underneath it.
      final topInset = math.max(_inset, _toolbarClearance - frame.top);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: frame,
            child: ClipRect(
              child: Padding(
                padding: EdgeInsets.fromLTRB(_inset, topInset, _inset, 0),
                child: Align(alignment: Alignment.topLeft, child: child),
              ),
            ),
          ),
        ],
      );
    },
  );
}
