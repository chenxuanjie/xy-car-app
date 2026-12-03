import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import '../app_modules.dart' show isBoardWeb, localized;
import '../ccy/data/store.dart';
import '../network/service_http_client.dart';
import '../station/vehicle_discovery.dart';
import 'object_detections.dart';
import 'video_framing.dart';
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
    required this.visionMode,
    required this.onlyPeople,
    required this.zoom,
    required this.fit,
    this.shown = true,
  });

  final Store store;
  final RouteObserver<PageRoute<dynamic>> routes;
  final VideoProfile profile;
  final bool showLatency;
  final VisionMode visionMode;
  final bool onlyPeople;
  final VideoZoom zoom;
  final VideoFit fit;
  final bool shown;

  @override
  VehicleVideoState createState() => VehicleVideoState();
}

class VehicleVideoState extends State<VehicleVideo> with RouteAware {
  int _attempt = 0;
  bool _foreground = true;
  int _selectionRevision = 0;
  VehicleRouteTarget? _playbackTarget;
  late final AppLifecycleListener _lifecycle;
  PageRoute<dynamic>? _route;
  bool _routeVisible = true;
  bool get _visible => widget.shown && _routeVisible;
  Object? _playbackIdentity;
  GlobalKey<_WhepVideoState>? _playbackKey;

  Map<String, Object?> get diagnosticSnapshot {
    final active = widget.store.activeTarget;
    final playback = active != null && active == _playbackTarget
        ? _playbackKey?.currentState?.diagnosticSnapshot
        : null;
    return {
      'resolution': widget.profile.resolution.value,
      'frameRate': widget.profile.frameRate.fps,
      'latencyEnabled': widget.showLatency,
      if (playback == null) 'playback': active == null ? 'noSignal' : 'idle',
      ...?playback,
    };
  }

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground =
        state != AppLifecycleState.hidden && state != AppLifecycleState.paused;
    _selectionRevision = widget.store.vehicleSelectionRevision;
    if (_foreground && widget.shown) {
      _playbackTarget = widget.store.activeTarget;
    }
    widget.store.addListener(_observeTarget);
    _lifecycle = AppLifecycleListener(
      onHide: () => _foreground = false,
      onShow: () => setState(() {
        _foreground = true;
        if (_visible) {
          _playbackTarget = widget.store.activeTarget ?? _playbackTarget;
        }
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
      _playbackTarget = widget.store.activeTarget ?? _playbackTarget;
    }
  });

  @override
  void didUpdateWidget(VehicleVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_observeTarget);
      widget.store.addListener(_observeTarget);
      _selectionRevision = widget.store.vehicleSelectionRevision;
      _playbackTarget = null;
    }
    if (_foreground && _visible) {
      _playbackTarget = widget.store.activeTarget ?? _playbackTarget;
    }
  }

  void _observeTarget() {
    final revision = widget.store.vehicleSelectionRevision;
    final target = widget.store.activeTarget;
    if (revision != _selectionRevision) {
      setState(() {
        _selectionRevision = revision;
        _playbackTarget = _foreground && _visible ? target : null;
      });
    } else if (_foreground &&
        target != null &&
        target != _playbackTarget &&
        (_visible || _playbackTarget != null)) {
      setState(() => _playbackTarget = target);
    }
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
    child: ExcludeFocus(
      excluding: !_visible,
      child: IgnorePointer(ignoring: !widget.shown, child: _video(context)),
    ),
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
    final identity = (
      target,
      _selectionRevision,
      widget.profile.path,
      _attempt,
      widget.showLatency,
    );
    if (identity != _playbackIdentity) {
      _playbackIdentity = identity;
      _playbackKey = GlobalKey<_WhepVideoState>();
    }
    return _WhepVideo(
      key: _playbackKey,
      lanEndpoint: endpoint,
      store: widget.store,
      target: target,
      selectionRevision: _selectionRevision,
      visible: _visible,
      profile: widget.profile.path,
      showLatency: widget.showLatency,
      visionMode: widget.visionMode,
      onlyPeople: widget.onlyPeople,
      zoom: widget.zoom,
      fit: widget.fit,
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
    required this.target,
    required this.selectionRevision,
    required this.visible,
    required this.profile,
    required this.onRetry,
    required this.showLatency,
    required this.visionMode,
    required this.onlyPeople,
    required this.zoom,
    required this.fit,
    required this.readClock,
  });

  final Uri? lanEndpoint;
  final Store store;
  final VehicleRouteTarget target;
  final int selectionRevision;
  final bool visible;
  final String profile;
  final VoidCallback onRetry;
  final bool showLatency;
  final VisionMode visionMode;
  final bool onlyPeople;
  final VideoZoom zoom;
  final VideoFit fit;
  final Future<Map<String, dynamic>> Function() readClock;

  @override
  State<_WhepVideo> createState() => _WhepVideoState();
}

class _WhepSession {
  final renderer = RTCVideoRenderer();
  final http.Client httpClient = createServiceHttpClient();
  RTCPeerConnection? peer;
  Uri? resource;
  Future<void>? opening;
  VideoLatencyMonitor? latencyMonitor;
  VideoLatencyReading? latency;
  Size? picture;
  Object? error;
  bool initialized = false;
  bool closed = false;
  bool keyframeRequested = false;
}

class _WhepVideoState extends State<_WhepVideo> {
  static const _iceTimeout = Duration(seconds: 3);
  static const _requestTimeout = Duration(seconds: 10);
  static const _fastReadinessRetries = 15;
  static const _fastReadinessDelay = Duration(milliseconds: 200);
  static const _readinessBackoff = [
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(milliseconds: 1500),
    Duration(seconds: 2),
    Duration(seconds: 3),
  ];
  static const _firstFrameTimeout = Duration(seconds: 15);
  static const _remoteFrameTimeout = Duration(seconds: 25);
  static const _leaseRenewal = Duration(seconds: 5);
  static const _standbyDelay = Duration(seconds: 2);
  static const _deleteTimeout = Duration(seconds: 2);
  static const _resumeCheckDelay = Duration(milliseconds: 300);
  static const _standbyFrameInterval = Duration(milliseconds: 1100);
  static const _statsTimeout = Duration(milliseconds: 250);
  static const _reconnectHintDelay = Duration(seconds: 1);

  late final AppLifecycleListener _lifecycle;
  _WhepSession? _session;
  _WhepSession? _previousPicture;
  _WhepSession? _resumeCheckSession;
  final _retiringSessions = <_WhepSession>{};
  Timer? _firstFrameTimer;
  Timer? _renewalTimer;
  Timer? _standbyTimer;
  Timer? _reconnectHintTimer;
  int _lifecycleRevision = 0;
  String? _lease;
  String? _playbackId;
  Object? _error;
  bool _foreground = true;
  bool _visible = true;
  bool _reconnectHint = false;
  bool _disposed = false;
  bool _waitingForLink = false;
  bool _wasLinkReady = false;

  bool get _remote => widget.lanEndpoint == null;
  bool get _linkReady =>
      widget.store.vehicleSelectionRevision == widget.selectionRevision &&
      widget.store.activeTarget == widget.target;

  Map<String, Object?> get diagnosticSnapshot {
    final session = _session;
    final latency = _previousPicture == null ? session?.latency : null;
    final error = _error;
    final playback = switch ((error, _reconnectHint, session?.picture)) {
      (final Object _, _, _) => 'failed',
      (_, true, _) => 'reconnecting',
      (_, _, null) => 'waitingForFrame',
      _ => 'playing',
    };
    final errorCode = switch (error) {
      GatewayRequestException(code: final code) => switch (code) {
        'video_relay_unconfigured' ||
        'video_profile_busy' ||
        'video_route_mismatch' => code,
        _ => 'connectionFailed',
      },
      TimeoutException() => 'timeout',
      _ => 'connectionFailed',
    };
    return {
      'playback': playback,
      if (error != null) 'error': errorCode,
      if (latency != null) 'latencyStatus': latency.status.name,
      if (playback == 'playing' &&
          latency?.status == VideoLatencyStatus.ready) ...{
        'latencyMs': latency?.milliseconds?.round(),
        'clockUncertaintyMs': latency?.uncertaintyMs?.ceil(),
      },
    };
  }

  bool _isCurrent(_WhepSession session) =>
      !_disposed && !session.closed && identical(_session, session);

  @override
  void initState() {
    super.initState();
    _wasLinkReady = _linkReady;
    widget.store.addListener(_onLinkChanged);
    _lifecycle = AppLifecycleListener(
      onHide: _onBackground,
      onShow: _onForeground,
      onDetach: _onDetach,
    );
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _onBackground();
    } else {
      _openSession();
      _syncVisibility();
    }
  }

  @override
  void didUpdateWidget(_WhepVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncVisibility();
  }

  void _onBackground() {
    if (!_foreground) return;
    _foreground = false;
    if (widget.visionMode != VisionMode.none && mounted) setState(() {});
    _visible = false;
    final revision = ++_lifecycleRevision;
    _resumeCheckSession = null;
    _firstFrameTimer?.cancel();
    _waitingForLink = false;
    _standbyTimer?.cancel();
    _reconnectHintTimer?.cancel();
    _renewLease(revision).ignore();
  }

  void _onDetach() {
    _foreground = false;
    ++_lifecycleRevision;
    _clearPlayback();
    if (mounted) setState(() {});
  }

  void _onForeground() {
    if (_foreground) return;
    _foreground = true;
    if (widget.visionMode != VisionMode.none && mounted) setState(() {});
    final revision = ++_lifecycleRevision;
    final wasInStandby = !_visible;
    _visible = widget.visible;
    final session = _session;
    _syncVisibility();
    if (session == null || !_isCurrent(session) || session.error != null) {
      return;
    }
    _renewLease(revision).ignore();
    if (session.picture == null) {
      _armFirstFrameTimeout(session);
      if (_previousPicture != null) _armReconnectHint(session);
    } else {
      _resumeCheckSession = session;
      if (widget.visible) {
        _checkFrames(session, revision, wasInStandby).ignore();
      }
    }
  }

  void _onLinkChanged() {
    final ready = _linkReady;
    if (widget.visionMode != VisionMode.none &&
        ready != _wasLinkReady &&
        mounted) {
      setState(() {});
    }
    final restored = ready && !_wasLinkReady;
    _wasLinkReady = ready;
    if (!restored) return;
    if (_waitingForLink && _foreground && widget.visible) {
      _openSession();
    } else if (_lease != null) {
      _renewLease(_lifecycleRevision).ignore();
    }
  }

  Future<int?> _decodedFrames(RTCPeerConnection peer) async {
    final reports = await peer.getStats().timeout(_statsTimeout);
    for (final report in reports) {
      final values = report.values;
      if (report.type != 'inbound-rtp' ||
          (values['kind'] ?? values['mediaType']) != 'video') {
        continue;
      }
      if (values['framesDecoded'] case final num count) return count.toInt();
    }
    return null;
  }

  Future<void> _checkFrames(
    _WhepSession session,
    int revision,
    bool wasInStandby,
  ) async {
    final peer = session.peer;
    if (peer == null) return;
    bool? flowing;
    try {
      final first = await _decodedFrames(peer);
      await Future<void>.delayed(
        wasInStandby ? _standbyFrameInterval : _resumeCheckDelay,
      );
      if (!_isCurrent(session) || revision != _lifecycleRevision) return;
      final second = await _decodedFrames(peer);
      if (first != null && second != null) flowing = second > first;
    } catch (error) {
      debugPrint('Video resume check: $error');
    }
    if (!_isCurrent(session) ||
        revision != _lifecycleRevision ||
        !identical(_resumeCheckSession, session)) {
      return;
    }
    _resumeCheckSession = null;
    if (flowing == true) return;
    final state = peer.connectionState;
    if (flowing == false ||
        state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
        state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
        state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
      _reconnect();
    }
  }

  void _reconnect() {
    final old = _session;
    if (old == null || !_foreground) return;
    _firstFrameTimer?.cancel();
    _resumeCheckSession = null;
    if (old.picture != null) {
      _closeSession(_previousPicture);
      _previousPicture = old;
    } else {
      _closeSession(old);
    }
    _session = null;
    _openSession();
  }

  void _openSession() {
    if (_disposed || !_foreground || _session != null) return;
    if (_remote && !_linkReady) {
      if (_waitingForLink) return;
      _waitingForLink = true;
      _firstFrameTimer = Timer(_remoteFrameTimeout, () {
        _clearPlayback();
        setState(() => _error = const GatewayRequestException('not_connected'));
      });
      if (_previousPicture != null) {
        _reconnectHintTimer?.cancel();
        _reconnectHintTimer = Timer(_reconnectHintDelay, () {
          if (mounted && _waitingForLink && _foreground) {
            setState(() => _reconnectHint = true);
          }
        });
      }
      return;
    }

    _waitingForLink = false;
    final session = _WhepSession();
    setState(() => _session = session);
    session.renderer.addListener(() => _onVideoSize(session));
    _armFirstFrameTimeout(session);
    if (_previousPicture != null) _armReconnectHint(session);
    session.opening = _connect(session);
  }

  void _armReconnectHint(_WhepSession session) {
    _reconnectHintTimer?.cancel();
    _reconnectHintTimer = Timer(_reconnectHintDelay, () {
      if (_isCurrent(session) && _foreground && _previousPicture != null) {
        setState(() => _reconnectHint = true);
      }
    });
  }

  void _armFirstFrameTimeout(_WhepSession session) {
    final timeout = _remote ? _remoteFrameTimeout : _firstFrameTimeout;
    _firstFrameTimer?.cancel();
    _firstFrameTimer = Timer(timeout, () {
      _fail(session, TimeoutException('No WHEP video frame', timeout));
    });
  }

  void _syncVisibility() {
    _standbyTimer?.cancel();
    if (!_foreground) return;
    if (widget.visible) {
      final wasInStandby = !_visible;
      _setVisible(true);
      if (_session?.error != null) {
        _reconnect();
        return;
      }
      if (_session == null && _error == null) _openSession();
      if (_resumeCheckSession case final session?) {
        _checkFrames(session, _lifecycleRevision, wasInStandby).ignore();
      }
    } else {
      _standbyTimer = Timer(_standbyDelay, () => _setVisible(false));
    }
  }

  void _setVisible(bool visible) {
    if (_disposed || !_foreground || _visible == visible) return;
    _visible = visible;
    if (_linkReady && _lease != null && _playbackId != null) {
      _requestLease().ignore();
    }
  }

  Future<void> _connect(_WhepSession session) async {
    final renderer = session.renderer;
    try {
      final endpoint = await _endpoint(session);
      if (!_isCurrent(session)) return;
      await renderer.initialize();
      if (!_isCurrent(session)) return;
      setState(() => session.initialized = true);

      final peer = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        'iceServers': <Map<String, Object>>[],
      });
      session.peer = peer;
      if (!_isCurrent(session)) return;
      peer.onTrack = (event) {
        if (_isCurrent(session) &&
            event.track.kind == 'video' &&
            event.streams.isNotEmpty) {
          renderer.srcObject = event.streams.first;
        }
      };
      peer.onConnectionState = (state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _requestFirstKeyframe(session);
        } else if (state ==
            RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          if (_foreground && identical(_resumeCheckSession, session)) {
            _reconnect();
          } else {
            _fail(session, StateError('WHEP media connection failed'));
          }
        }
      };
      final transceiver = await peer.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      if (!_isCurrent(session)) return;
      if (widget.showLatency) {
        final monitor = VideoLatencyMonitor(
          readClock: widget.readClock,
          onReading: (reading) {
            if (_isCurrent(session) && _foreground) {
              setState(() => session.latency = reading);
            }
          },
        );
        session.latencyMonitor = monitor;
        await monitor.attach(transceiver.receiver);
        if (!_isCurrent(session)) return;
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
      if (!_isCurrent(session)) return;
      final offer = (await peer.getLocalDescription())?.sdp;
      if (offer == null || offer.isEmpty) {
        throw StateError('WHEP offer is empty');
      }
      for (var attempt = 0; _isCurrent(session); attempt++) {
        final response = await session.httpClient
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
          if (_remote && !resource.path.startsWith('${endpoint.path}/')) {
            throw const GatewayRequestException('video_route_mismatch');
          }
          session.resource = resource;
          if (_isCurrent(session)) {
            await peer.setRemoteDescription(
              RTCSessionDescription(response.body, 'answer'),
            );
            if (_isCurrent(session)) _trackPlayback(response.headers['id']);
          }
          return;
        }
        if (!_remote ||
            (response.statusCode != 404 && response.statusCode != 503) ||
            attempt == _fastReadinessRetries + _readinessBackoff.length) {
          throw StateError('WHEP failed with HTTP ${response.statusCode}');
        }
        await Future<void>.delayed(
          attempt < _fastReadinessRetries
              ? _fastReadinessDelay
              : _readinessBackoff[attempt - _fastReadinessRetries],
        );
      }
    } catch (error) {
      _fail(session, error);
    }
  }

  void _requestFirstKeyframe(_WhepSession session) {
    if (!_isCurrent(session) ||
        !_linkReady ||
        !_foreground ||
        !widget.visible ||
        session.picture != null ||
        session.keyframeRequested) {
      return;
    }
    session.keyframeRequested = true;
    // The periodic IDR still arrives if this one-shot request fails.
    widget.store.requestVideoKeyframe(widget.profile).ignore();
  }

  Future<Uri> _endpoint(_WhepSession session) async {
    if (widget.lanEndpoint case final endpoint?) return endpoint;
    final vehicleId = widget.store.connectedVehicleId;
    if (vehicleId == null) {
      throw const GatewayRequestException('not_connected');
    }
    _lease ??= widget.store.newVideoLease();
    final status = await _requestLease();
    final url = status['whep_url'];
    final endpoint = url is String ? Uri.tryParse(url) : null;
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        !endpoint.path.endsWith('/vehicle-$vehicleId-${widget.profile}/whep')) {
      throw const GatewayRequestException('video_route_mismatch');
    }
    if (_isCurrent(session)) {
      _scheduleLeaseRenewal(_lifecycleRevision);
    }
    return endpoint;
  }

  void _trackPlayback(String? playbackId) {
    if (playbackId == null || playbackId.isEmpty) return;
    _playbackId = playbackId;
    _lease ??= widget.store.newVideoLease();
    _renewLease(_lifecycleRevision).ignore();
  }

  Future<Map<String, dynamic>> _requestLease() => widget.store.requestVideo(
    _lease!,
    profile: widget.profile,
    playbackId: _playbackId,
    visible: _visible,
    local: !_remote,
  );

  Future<void> _renewLease(int revision) async {
    if (_disposed || revision != _lifecycleRevision) return;
    _renewalTimer?.cancel();
    if (_lease == null || _session?.error != null) return;
    final lease = _lease;
    if (_linkReady) {
      try {
        await _requestLease();
      } on GatewayRequestException catch (error) {
        if (!_disposed &&
            _foreground &&
            revision == _lifecycleRevision &&
            _remote &&
            lease == _lease &&
            error.code != 'not_connected' &&
            error.code != 'request_timeout' &&
            _session != null) {
          _fail(_session!, error);
        }
      }
    }
    if (!_disposed &&
        revision == _lifecycleRevision &&
        lease == _lease &&
        _session?.error == null) {
      _scheduleLeaseRenewal(revision);
    }
  }

  void _scheduleLeaseRenewal(int revision) {
    _renewalTimer?.cancel();
    _renewalTimer = Timer(_leaseRenewal, () => _renewLease(revision).ignore());
  }

  void _onVideoSize(_WhepSession session) {
    final renderer = session.renderer;
    if (!_isCurrent(session) ||
        renderer.videoWidth < 1 ||
        renderer.videoHeight < 1) {
      return;
    }
    final picture = Size(
      renderer.videoWidth.toDouble(),
      renderer.videoHeight.toDouble(),
    );
    if (session.picture == picture) return;
    _firstFrameTimer?.cancel();
    _reconnectHintTimer?.cancel();
    final previous = _previousPicture;
    setState(() {
      session.picture = picture;
      _reconnectHint = false;
      _previousPicture = null;
    });
    if (previous != null) {
      // Keep the old texture alive until the replacement is built on top.
      _retiringSessions.add(previous);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_retiringSessions.remove(previous)) _closeSession(previous);
      });
    }
  }

  void _fail(_WhepSession session, Object error) {
    if (!_isCurrent(session)) return;
    debugPrint('Video playback: $error');
    session.error = error;
    if (!_foreground) {
      _renewalTimer?.cancel();
      return;
    }
    _clearPlayback();
    setState(() => _error = error);
  }

  void _clearPlayback() {
    _renewalTimer?.cancel();
    _standbyTimer?.cancel();
    _firstFrameTimer?.cancel();
    _reconnectHintTimer?.cancel();
    _waitingForLink = false;
    _reconnectHint = false;
    final lease = _lease;
    _lease = null;
    _playbackId = null;
    _resumeCheckSession = null;
    if (lease != null && _linkReady) widget.store.requestVideo(lease).ignore();
    _closeSession(_session);
    _closeSession(_previousPicture);
    for (final session in _retiringSessions) {
      _closeSession(session);
    }
    _retiringSessions.clear();
    _session = null;
    _previousPicture = null;
  }

  void _closeSession(_WhepSession? session) {
    if (session == null || session.closed) return;
    session.closed = true;
    session.latencyMonitor?.dispose();
    _release(session).ignore();
  }

  Future<void> _release(_WhepSession session) async {
    try {
      // Opening can still return a native texture after the session is closed.
      try {
        await session.opening;
      } finally {
        await session.peer?.dispose();
      }
    } catch (error) {
      debugPrint('Close WHEP peer connection: $error');
    }
    try {
      await session.renderer.dispose();
    } catch (error) {
      debugPrint('Dispose WHEP renderer: $error');
    }
    try {
      if (session.resource case final resource?) {
        await session.httpClient.delete(resource).timeout(_deleteTimeout);
      }
    } catch (error) {
      debugPrint('Close WHEP session: $error');
    } finally {
      session.httpClient.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.store.removeListener(_onLinkChanged);
    _lifecycle.dispose();
    _clearPlayback();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      final message = switch (error is GatewayRequestException
          ? error.code
          : null) {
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
        'video_route_mismatch' => localized(
          context,
          '公网图传地址与所选车辆或画质不匹配',
          'Remote video address does not match the selected vehicle or profile',
        ),
        _ => localized(context, '视频连接失败', 'Video connection failed'),
      };
      return _VideoMessage(message, onRetry: widget.onRetry);
    }
    final session = _session;
    final previous = _previousPicture;
    final picture = previous?.picture ?? session?.picture;
    final latency = previous == null ? session?.latency : null;
    return ColoredBox(
      color: Colors.black,
      child: VideoViewport(
        zoom: widget.zoom,
        fit: widget.fit,
        videoSize: picture,
        picture: Stack(
          fit: StackFit.expand,
          children: [
            if (session != null) _videoView(session),
            if (previous != null) _videoView(previous),
            if (widget.visionMode != VisionMode.none &&
                widget.visible &&
                _foreground &&
                _linkReady &&
                !_reconnectHint &&
                previous == null &&
                session?.picture != null)
              DetectionOverlay(
                key: ObjectKey(session),
                frames: widget.visionMode == VisionMode.pose
                    ? widget.store.poseFrames
                    : widget.store.detectionFrames,
                onlyPeople: widget.onlyPeople,
              ),
          ],
        ),
        overlays: (visibleFrame) => [
          if (widget.showLatency && visibleFrame != null && !_reconnectHint)
            _VideoOsd(
              frame: visibleFrame,
              child: Tooltip(
                message: latency?.status != VideoLatencyStatus.ready
                    ? localized(
                        context,
                        '暂无有效的画面延迟读数',
                        'No current video latency reading',
                      )
                    : localized(
                        context,
                        '摄像头采集到画面呈现的延迟估算（校时误差约 ±${latency!.uncertaintyMs!.ceil()} ms）',
                        'Estimated camera-to-display latency (clock uncertainty ±${latency.uncertaintyMs!.ceil()} ms)',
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
                      latency?.status == VideoLatencyStatus.ready
                          ? '${latency!.milliseconds!.round()} ms'
                          : '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
          if (_reconnectHint && visibleFrame != null)
            _VideoOsd(
              frame: visibleFrame,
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
                    localized(context, '视频重连中…', 'Reconnecting video…'),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          if (picture == null)
            Center(
              child: Text(localized(context, '正在连接视频…', 'Connecting video…')),
            ),
        ],
      ),
    );
  }

  Widget _videoView(_WhepSession session) => ColoredBox(
    key: ObjectKey(session),
    color: Colors.black,
    child: session.initialized && session.renderer.srcObject != null
        ? session.latencyMonitor?.videoView(session.renderer) ??
              RTCVideoView(session.renderer)
        : const SizedBox.expand(),
  );
}

class _VideoOsd extends StatelessWidget {
  const _VideoOsd({required this.frame, required this.child});

  static const _inset = 10.0;
  static const _toolbarClearance = 64.0;

  final Rect frame;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Clear the toolbar where it overlays the video viewport.
    final topInset = math.max(_inset, _toolbarClearance - frame.top);
    return Positioned.fromRect(
      rect: frame,
      child: ClipRect(
        child: Padding(
          padding: EdgeInsets.fromLTRB(_inset, topInset, _inset, 0),
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
  }
}
