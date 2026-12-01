import 'dart:convert';

import 'package:app_ai_assistant/app_ai_assistant.dart';
import 'package:app_client/app_client.dart' show AppClientFailure;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../account/account_session.dart';
import '../ccy/data/store.dart';
import '../network/service_http_client.dart';
import 'station_vehicles.dart';

enum AssistantTopic { connection, video }

typedef AssistantAccount = ({AccountSession session, String userId});

final class StationAssistant {
  StationAssistant({
    required this.useAccountService,
    required AssistantAccount? Function() readAccount,
  }) : _readAccount = readAccount {
    _endpoint = _configuredEndpoint();
    _http = _AssistantTransport(
      readAccount: _currentAccount,
      customEndpoint: _endpoint != null,
    );
    final client = AgUiClient(
      client: _http,
      endpoint: _endpoint ?? Uri.https('diagnostics.invalid', '/agent'),
      idleTimeout: const Duration(seconds: 130),
    );
    module = AssistantModule(
      client: client,
      pageOptions: (strings) =>
          _options(strings, topic: _topic, readSnapshot: () => _snapshot),
    );
    _tabConversation = AssistantConversation(client);
    _tabWorkspace = AssistantWorkspace(_tabConversation);
  }

  late final AssistantModule module;
  final bool useAccountService;
  final AssistantAccount? Function() _readAccount;
  late final Uri? _endpoint;
  late final http.Client _http;
  late final AssistantConversation _tabConversation;
  late final AssistantWorkspace _tabWorkspace;
  bool _open = false;
  AssistantTopic _topic = AssistantTopic.connection;
  Map<String, Object?>? _snapshot;

  AssistantAccount? _currentAccount() =>
      useAccountService && _endpoint == null ? _readAccount() : null;

  static Uri? _configuredEndpoint() {
    const address = String.fromEnvironment('XY_CAR_ASSISTANT_ENDPOINT');
    final endpoint = Uri.tryParse(address);
    if (endpoint == null ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasFragment) {
      return null;
    }
    final loopback = const {'localhost', '127.0.0.1', '::1'};
    return endpoint.scheme == 'https' ||
            (endpoint.scheme == 'http' && loopback.contains(endpoint.host))
        ? endpoint
        : null;
  }

  Future<void> open(
    BuildContext context, {
    required AssistantTopic topic,
    required StationVehicles vehicles,
    Map<String, Object?>? video,
  }) async {
    if (_open) return;
    _open = true;
    _topic = topic;
    _snapshot = _capture(vehicles, video);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) {
            final page = module.buildPage(context);
            if (!AssistantAppearance.usesDesktopLayout(
              MediaQuery.sizeOf(context),
            )) {
              return page;
            }
            return Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    const Align(
                      alignment: Alignment.topCenter,
                      child: BackButton(),
                    ),
                    Expanded(child: page),
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      _resetRoute();
      _open = false;
    }
  }

  Widget buildTab(StationVehicles vehicles) => AssistantPage(
    conversation: _tabConversation,
    workspace: _tabWorkspace,
    options: (strings) => _options(
      strings,
      topic: AssistantTopic.connection,
      readSnapshot: () => _capture(vehicles, null),
      live: true,
    ),
  );

  void _resetRoute() {
    _snapshot = null;
    module.resetConversation();
  }

  void reset() {
    _resetRoute();
    _tabWorkspace.reset();
  }

  Future<void> close() async {
    _tabWorkspace.dispose();
    try {
      await _tabConversation.close();
    } finally {
      _http.close();
    }
  }

  AssistantPageOptions _options(
    AssistantLocalizations strings, {
    required AssistantTopic topic,
    required Map<String, Object?>? Function() readSnapshot,
    bool live = false,
  }) {
    final text = strings.localized;
    final video = topic == AssistantTopic.video;
    final account = _currentAccount();
    final local = _endpoint == null && account == null;
    return AssistantPageOptions(
      useHostTheme: true,
      title: text('XY-CAR 助手', 'XY-CAR Assistant'),
      heading: local
          ? text('本地诊断', 'Local diagnostics')
          : text('XY-CAR 助手', 'XY-CAR Assistant'),
      subtitle: account != null
          ? text(
              'NAS 默认模型。发送问题时会附上诊断状态。',
              'NAS default model. Sending a question includes the diagnostic status.',
            )
          : live
          ? local
                ? text(
                    '根据当前车辆连接状态提供检查建议。',
                    'Get troubleshooting steps from the current vehicle link status.',
                  )
                : text(
                    '发送问题时会附上当前连接状态。',
                    'Sending a question includes the current link status.',
                  )
          : local
          ? text(
              '根据打开时的地面站状态提供检查建议。',
              'Get troubleshooting steps from the station status at opening.',
            )
          : text(
              '发送问题时会附上打开时的诊断状态。',
              'Sending a question includes the diagnostics captured at opening.',
            ),
      prompts: [
        if (video)
          AssistantPrompt(
            Icons.videocam_outlined,
            text('检查图传', 'Check video'),
            text('请检查当前图传状态。', 'Check the current video playback.'),
          )
        else
          AssistantPrompt(
            Icons.link,
            text('检查车辆连接', 'Check connection'),
            text('请检查当前车辆连接。', 'Check the current vehicle connection.'),
          ),
      ],
      forwardedProps: (_) => {
        'locale': strings.locale.languageCode,
        'topic': topic.name,
        'diagnostics': readSnapshot(),
      },
    );
  }

  Map<String, Object?> _capture(
    StationVehicles vehicles,
    Map<String, Object?>? video,
  ) {
    final now = DateTime.now();
    final link = vehicles.link;
    final checked = vehicles.discoveryCheckedAt;
    final listing = vehicles.discovered;
    final current = listing
        ?.where((vehicle) => vehicle.id == link.connectedVehicleId)
        .firstOrNull;
    final discovery = vehicles.failed
        ? 'unavailable'
        : checked == null || listing == null
        ? 'unknown'
        : now.difference(checked) > StationVehicles.refreshInterval * 2
        ? 'stale'
        : 'ready';
    return {
      'capturedAt': now.toUtc().toIso8601String(),
      'discovery': discovery,
      if (discovery == 'ready') ...{
        'onlineCount': listing!.where((vehicle) => vehicle.online).length,
        'vehicleOnline': current?.online,
        'vehicleLastSeen': current?.lastSeen.toUtc().toIso8601String(),
        'networkMode': current?.networkMode,
      },
      'control': link.link.name,
      if (link.link == Link.connected) ...{
        'route': link.activeRoute?.name,
        'rttMs': link.rttMs,
      },
      if (video != null)
        'video': {'capture': link.captureMode?.label, ...video},
    };
  }
}

final class _AssistantTransport extends http.BaseClient {
  _AssistantTransport({
    required this.readAccount,
    required this.customEndpoint,
  });

  final AssistantAccount? Function() readAccount;
  final bool customEndpoint;
  final _network = createServiceHttpClient();
  final _local = _LocalDiagnosticsClient();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (customEndpoint) return _network.send(request);
    final account = readAccount();
    if (account == null) return _local.send(request);
    try {
      return await account.session.runAssistant(
        request as http.Request,
        expectedUser: account.userId,
        transport: _network,
      );
    } on AppClientFailure catch (error) {
      return http.StreamedResponse(const Stream.empty(), error.status ?? 503);
    }
  }

  @override
  void close() {
    _network.close();
    _local.close();
  }
}

/// The local mode uses the same AG-UI events as a configured model service.
final class _LocalDiagnosticsClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    final input = jsonDecode(body) as Map<String, dynamic>;
    final props = input['forwardedProps'] as Map<String, dynamic>;
    final run = {'threadId': input['threadId'], 'runId': input['runId']};
    final messageId = "${input['runId']}-diagnostic";
    final reply = _diagnose(props);
    final events = [
      {'type': 'RUN_STARTED', ...run},
      {
        'type': 'TEXT_MESSAGE_START',
        'messageId': messageId,
        'role': 'assistant',
      },
      {'type': 'TEXT_MESSAGE_CONTENT', 'messageId': messageId, 'delta': reply},
      {'type': 'TEXT_MESSAGE_END', 'messageId': messageId},
      {'type': 'RUN_FINISHED', ...run},
    ];
    return http.StreamedResponse(
      Stream.fromIterable(
        events.map((event) => utf8.encode('data: ${jsonEncode(event)}\n\n')),
      ),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  }
}

String _diagnose(Map<String, dynamic> props) {
  String text(String zh, String en) => props['locale'] == 'zh' ? zh : en;
  final snapshot = props['diagnostics'] as Map<String, dynamic>?;
  if (snapshot == null) {
    return text(
      '当前没有诊断快照。请返回地面站，重新打开诊断。',
      'No diagnostic snapshot is available. Return to the station and reopen diagnostics.',
    );
  }
  final discovery = switch (snapshot['discovery']) {
    'ready' => text(
      '云端报告 ${snapshot['onlineCount']} 台车辆在线。',
      'Cloud discovery reports ${snapshot['onlineCount']} online vehicle(s).',
    ),
    'unavailable' => text('无法读取云端发现列表。', 'Cloud discovery is unavailable.'),
    'stale' => text('云端发现记录已过期。', 'Cloud discovery results are stale.'),
    _ => text('暂无云端发现结果。', 'No cloud discovery result is available.'),
  };
  final route = switch (snapshot['route']) {
    'lan' => text('局域网', 'LAN'),
    'remote' => text('云端', 'cloud'),
    'hotspot' => text('车端热点', 'vehicle hotspot'),
    _ => text('未知路径', 'unknown route'),
  };
  final control = switch (snapshot['control']) {
    'connected' => text('已通过$route连接。', 'Connected via $route.'),
    'connecting' => text('正在建立连接。', 'Connection is in progress.'),
    _ => text('当前未连接。', 'Disconnected.'),
  };
  final rtt = snapshot['rttMs'];
  final reply = [
    '**${text('车辆发现', 'Vehicle discovery')}** · $discovery',
    '**${text('控制链路', 'Control link')}** · $control${rtt == null ? '' : ' RTT $rtt ms.'}',
  ];
  final video = snapshot['video'] as Map<String, dynamic>?;
  if (props['topic'] == 'video') {
    final playback = switch (video?['playback']) {
      'playing' => text('已接收画面。', 'Video frames are arriving.'),
      'failed' => text('视频连接失败。', 'Video connection failed.'),
      'reconnecting' => text('正在重连。', 'Video is reconnecting.'),
      'waitingForFrame' => text('正在等待视频帧。', 'Waiting for video frames.'),
      'noSignal' => text('无信号输入。', 'No video signal.'),
      _ => text('暂无播放状态。', 'No playback status is available.'),
    };
    final latency = video?['latencyMs'];
    final uncertainty = video?['clockUncertaintyMs'];
    reply.add('**${text('图传', 'Video')}** · $playback');
    if (video?['resolution'] case final String resolution) {
      final profile = "$resolution / ${video?['frameRate']} fps";
      reply.add(text('观看画质 $profile。', 'Viewing profile $profile.'));
    }
    if (latency != null) {
      reply.add(
        text(
          '画面延迟约 $latency ms${uncertainty == null ? '' : '（校时误差 ±$uncertainty ms）'}。',
          'Video latency is about $latency ms${uncertainty == null ? '' : ' (clock uncertainty ±$uncertainty ms)'}.',
        ),
      );
    }
  }
  final next = switch ((
    snapshot['control'],
    video?['playback'],
    video?['error'],
  )) {
    ('connecting', _, _) => text(
      '等车辆连接完成，再重新打开诊断查看 RTT。',
      'Wait for the vehicle connection, then reopen diagnostics to check RTT.',
    ),
    ('connected', 'playing', _) => text(
      '若画面卡顿，先在视频设置里降低观看分辨率，再对比画面。',
      'If playback stutters, lower the viewing resolution in Video settings and compare.',
    ),
    ('connected', _, 'video_profile_busy') => text(
      '核对其他观看端正在使用的画质，再以相同画质重试。',
      'Check the profile used by other viewers and retry with that profile.',
    ),
    ('connected', _, 'video_relay_unconfigured' || 'video_route_mismatch') =>
      text(
        '核对该车的公网图传配置，或在同一局域网连接后重试。',
        'Check the vehicle relay configuration, or reconnect over the LAN and retry.',
      ),
    ('connected', 'failed', _) => text(
      '先在摄像头面板点「重试」，再核对车辆当前连接方式对应的图传路径。',
      'Retry from the camera panel, then check the video path for the active vehicle route.',
    ),
    ('connected', 'waitingForFrame' || 'reconnecting', _) => text(
      '回到摄像头面板等待首帧。若仍无画面，核对车端相机和当前连接方式。',
      'Return to the camera panel and wait for a frame. If none arrives, check the camera and vehicle route.',
    ),
    ('connected', _, _) => text(
      '若需要检查图传，请打开摄像头面板的「诊断画面」。',
      'Open Diagnose video in the camera panel for a playback check.',
    ),
    _ => text(
      '在「车辆连接」里先选车并确认收到 RTT 回包。直连热点时，先确认设备已加入车端 Wi-Fi。',
      'Select a vehicle in Vehicle link and check for an RTT response. For hotspot access, join the vehicle Wi-Fi first.',
    ),
  };
  return [...reply, '**${text('下一步', 'Next step')}** · $next'].join('\n\n');
}
