import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_ai_assistant/app_ai_assistant.dart'
    show AssistantAppearance;
import 'package:app_client/app_client.dart';
import 'package:app_core/settings_ui.dart';
import 'package:app_update/app_update.dart';
import 'package:app_update/installer.dart' as native;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/main.dart';
import 'package:xy_car_app/src/account/account_session.dart';
import 'package:xy_car_app/src/app_modules.dart';
import 'package:xy_car_app/src/network/service_config.dart';
import 'package:xy_car_app/src/ccy/ccy_preview.dart';
import 'package:xy_car_app/src/ccy/config/config_designer_page.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/ccy/data/transport.dart';
import 'package:xy_car_app/src/ccy/data/web_socket_transport.dart';
import 'package:xy_car_app/src/ccy/theme/tokens.dart';
import 'package:xy_car_app/src/ccy/ui/ccy_button.dart';
import 'package:xy_car_app/src/ccy/ui/gen_bar.dart';
import 'package:xy_car_app/src/ccy/ui/module_card.dart';
import 'package:xy_car_app/src/ccy/ui/settings_shell.dart';
import 'package:xy_car_app/src/ccy/ui/top_bar.dart';
import 'package:xy_car_app/src/state/station_providers.dart'
    show vehicleStoreProvider;
import 'package:xy_car_app/src/station/station_vehicles.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';
import 'package:xy_car_app/src/station/vehicle_notifications.dart';
import 'package:xy_car_app/src/station/wifi_page.dart';
import 'package:xy_car_app/src/video/object_detections.dart';
import 'package:xy_car_app/src/video/video_framing.dart';
import 'package:xy_car_app/src/video/video_panel.dart';
import 'package:xy_car_app/src/video/video_profile.dart';
import 'package:xy_car_app/src/video/video_settings.dart';
import 'package:xy_car_app/src/video/vision_detection_settings.dart';

void main() {
  testWidgets(
    'vehicle notifications use a startup baseline, deduplicate and honor settings',
    (tester) async {
      const channel = MethodChannel('xy_car/vehicle_notifications');
      final notified = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isAllowed') return true;
        expect(call.method, 'showOnline');
        expect(call.arguments['title'], '小车上线');
        notified.add(call.arguments['vehicleId'] as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      var vehicles = [_listedVehicle(id: 'already-online')];
      final modules = await start(
        tester,
        const Size(390, 844),
        listedVehicles: () => vehicles,
      );
      final preferences = modules.settings.preferences;
      expect(preferences.values[vehicleOnlineNotificationPreference], 'on');
      expect(notified, isEmpty);

      vehicles = [...vehicles, _listedVehicle(id: 'new-car')];
      await tester.pump(StationVehicles.refreshInterval);
      await tester.pump();
      expect(notified, ['new-car']);
      await tester.pump(StationVehicles.refreshInterval);
      expect(notified, ['new-car']);

      vehicles = [
        _listedVehicle(id: 'already-online'),
        _listedVehicle(id: 'new-car', online: false),
      ];
      await tester.pump(StationVehicles.refreshInterval);
      vehicles = [
        _listedVehicle(id: 'already-online'),
        _listedVehicle(id: 'new-car'),
      ];
      await tester.pump(StationVehicles.refreshInterval);
      await tester.pump();
      expect(notified, ['new-car', 'new-car']);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      vehicles = [...vehicles, _listedVehicle(id: 'background-car')];
      await tester.pump(StationVehicles.refreshInterval);
      expect(notified, ['new-car', 'new-car']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(notified, ['new-car', 'new-car']);

      await tap(tester, find.byTooltip('系统设置'));
      expect(find.text('系统通知'), findsOneWidget);
      final option = find.widgetWithText(SwitchListTile, '小车上线');
      expect(tester.widget<SwitchListTile>(option).value, isTrue);
      await tester.ensureVisible(option);
      await tap(tester, option);
      expect(preferences.values[vehicleOnlineNotificationPreference], 'off');
      vehicles = [...vehicles, _listedVehicle(id: 'muted-car')];
      await tester.pump(StationVehicles.refreshInterval);
      expect(notified, ['new-car', 'new-car']);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
    skip: kIsWeb,
  );

  for (final size in [const Size(390, 844), const Size(1280, 720)]) {
    testWidgets('video latency is Web-only and opt-in at $size', (
      tester,
    ) async {
      final modules = await start(tester, size);
      expect(
        modules.settings.preferences.values[videoLatencyPreference],
        'off',
      );
      await tap(tester, find.byTooltip('系统设置'));
      expect(find.text('视频'), findsOneWidget);
      final control = find.byKey(const ValueKey('video.latency.toggle'));
      if (!kIsWeb) {
        expect(control, findsNothing);
        return;
      }
      await tester.ensureVisible(control);
      expect(tester.widget<SwitchListTile>(control).value, isFalse);
      await tap(tester, control);
      expect(modules.settings.preferences.values[videoLatencyPreference], 'on');
      final storage = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(storage.getString('xy_car_app.settings')!) as Map;
      expect(saved[videoLatencyPreference], 'on');
      await modules.settings.preferences.load();
      expect(modules.settings.preferences.values[videoLatencyPreference], 'on');
      await tap(tester, control);
      expect(
        modules.settings.preferences.values[videoLatencyPreference],
        'off',
      );
    });
  }

  testWidgets('video settings save resolution and frame rate independently', (
    tester,
  ) async {
    final modules = await start(tester, const Size(390, 844));
    await tap(tester, find.byTooltip('系统设置'));
    final resolution = find.byKey(const ValueKey(videoResolutionPreference));
    final frameRate = find.byKey(const ValueKey(videoFrameRatePreference));
    expect(
      tester.widget<DropdownButton<VideoResolution>>(resolution).value,
      VideoResolution.p720,
    );
    expect(
      tester.widget<DropdownButton<VideoFrameRate>>(frameRate).value,
      VideoFrameRate.fps25,
    );

    await tap(tester, resolution);
    expect(find.text('480p'), findsNothing);
    expect(find.text('720p（缩放）'), findsWidgets);
    await tap(tester, find.text('1080p'));
    expect(
      tester.widget<DropdownButton<VideoFrameRate>>(frameRate).value,
      VideoFrameRate.fps25,
    );

    await tap(tester, frameRate);
    expect(find.text('30 fps'), findsOneWidget);
    await tap(tester, find.text('15 fps'));
    expect(
      tester.widget<DropdownButton<VideoResolution>>(resolution).value,
      VideoResolution.p1080,
    );
    expect(
      modules.settings.preferences.values[videoResolutionPreference],
      '1080p',
    );
    expect(modules.settings.preferences.values[videoFrameRatePreference], '15');
    final storage = await SharedPreferences.getInstance();
    final saved = jsonDecode(storage.getString('xy_car_app.settings')!) as Map;
    expect(saved[videoResolutionPreference], '1080p');
    expect(saved[videoFrameRatePreference], '15');
  });

  testWidgets('camera capture switch confirms once and limits 8 MP to 15 fps', (
    tester,
  ) async {
    final transport = _ProbeTransport(autoReply: true)
      ..cameraMode = CameraCaptureMode.fullHd;
    await start(
      tester,
      const Size(390, 844),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle()],
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    await tap(tester, find.byTooltip('系统设置'));
    final selector = find.byKey(const ValueKey('camera.captureMode'));
    final detection = find.byKey(const ValueKey(videoDetectionPreference));
    final detectionClasses = find.byKey(
      const ValueKey(videoDetectionClassesPreference),
    );
    expect(find.text('视觉检测'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(VisionDetectionSettings),
        matching: detection,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(CameraVideoSettings),
        matching: detection,
      ),
      findsNothing,
    );
    await tester.ensureVisible(detection);
    await tap(tester, detection);
    await tap(tester, find.text('目标检测').last);
    await tester.ensureVisible(detectionClasses);
    expect(
      tester.widget<DropdownButton<String>>(detectionClasses).value,
      'all',
    );
    await tap(tester, detectionClasses);
    await tap(tester, find.text('人').last);
    expect(
      tester.widget<DropdownButton<String>>(detectionClasses).value,
      'person',
    );
    await tester.ensureVisible(detection);
    await tap(tester, detection);
    await tap(tester, find.text('人体关键点').last);
    expect(tester.widget<DropdownButton<String>>(detection).value, 'pose');
    expect(
      tester.widget<DropdownButton<String>>(detectionClasses).onChanged,
      isNull,
    );
    final eightMegapixel = CameraCaptureMode.eightMegapixel;
    final vga = CameraCaptureMode.vga;
    await tester.ensureVisible(selector);
    await tap(tester, selector);
    expect(find.text(vga.label), findsOneWidget);
    expect(find.text(CameraCaptureMode.fourThree.label), findsOneWidget);
    await tap(tester, find.text(eightMegapixel.label));
    expect(find.textContaining('中断本车所有观看端'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(transport.cameraSwitches, 0);

    await tap(tester, selector);
    await tap(tester, find.text(eightMegapixel.label));
    await tester.tap(find.text('切换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(transport.cameraSwitches, 1);
    final resolution = tester.widget<DropdownButton<VideoResolution>>(
      find.byKey(const ValueKey(videoResolutionPreference)),
    );
    final frameRate = tester.widget<DropdownButton<VideoFrameRate>>(
      find.byKey(const ValueKey(videoFrameRatePreference)),
    );
    expect(resolution.value, VideoResolution.p3264);
    expect(frameRate.value, VideoFrameRate.fps15);
    expect(frameRate.onChanged, isNull);
    expect(tester.widget<DropdownButton<String>>(detection).onChanged, isNull);
    expect(
      tester.widget<DropdownButton<String>>(detectionClasses).onChanged,
      isNull,
    );

    await tap(tester, selector);
    await tap(tester, find.text(vga.label));
    await tester.tap(find.text('切换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(transport.cameraSwitches, 2);
    expect(find.text('480p'), findsOneWidget);
  });

  testWidgets('previous video profile retains both settings on upgrade', (
    tester,
  ) async {
    final modules = await start(
      tester,
      const Size(390, 844),
      initialSettings: {'station.videoProfile': '480p'},
    );
    expect(
      modules.settings.preferences.values[videoResolutionPreference],
      '480p',
    );
    expect(modules.settings.preferences.values[videoFrameRatePreference], '15');
    final storage = await SharedPreferences.getInstance();
    final saved = jsonDecode(storage.getString('xy_car_app.settings')!) as Map;
    expect(saved[videoResolutionPreference], '480p');
    expect(saved[videoFrameRatePreference], '15');
    expect(saved.containsKey('station.videoProfile'), isFalse);
  });

  testWidgets(
    'desktop keeps the offline station and opens the Foundation settings',
    (tester) async {
      final assistantRequests = <String>[];
      await start(
        tester,
        const Size(1280, 720),
        assistantClient: MockClient((request) async {
          expect(request.url.host, 'provider.invalid');
          expect(request.headers['Authorization'], 'Bearer fixture-key');
          expect(request.followRedirects, isFalse);
          assistantRequests.add(request.url.path);
          return switch (request.url.path) {
            '/v1/models' => http.Response(
              '{"object":"list","data":[{"id":"vendor/new-model:v2","object":"model","created":0,"owned_by":"demo"}]}',
              200,
            ),
            '/v1/chat/completions' => http.Response(
              '{"id":"probe","object":"chat.completion","created":0,"model":"vendor/new-model:v2","choices":[{"index":0,"message":{"role":"assistant","content":"OK"},"finish_reason":"stop"}]}',
              200,
            ),
            _ => throw StateError('Unexpected request'),
          };
        }),
      );
      expect(find.text('状态监控'), findsOneWidget);
      expect(find.text('无信号输入'), findsOneWidget);
      expect(find.text('WAITING FOR GPS FIX...'), findsNothing);
      final camera = find.text('Main Camera');
      final map = find.text('Map View');
      expect(tester.getCenter(camera).dx, lessThan(tester.getCenter(map).dx));
      await tap(tester, map);
      expect(find.text('WAITING FOR GPS FIX...'), findsOneWidget);
      expect(find.text('FRONT CAM / LIVE'), findsNothing);
      await tap(tester, find.text('日志'));
      expect(find.text('系统日志'), findsOneWidget);
      await tap(tester, find.byTooltip('系统设置'));
      expect(find.byType(SettingsFlowPageScaffold), findsOneWidget);
      final stationSection = find.byKey(
        const ValueKey('settings-flow-section-station.general'),
      );
      final videoSection = find.byKey(
        const ValueKey('settings-flow-section-station.video'),
      );
      expect(
        tester.getTopLeft(stationSection).dx,
        tester.getTopLeft(videoSection).dx,
      );
      expect(
        tester.getBottomLeft(stationSection).dy,
        lessThan(tester.getTopLeft(videoSection).dy),
      );
      expect(find.widgetWithText(SettingsNavRow, '设备连接'), findsOneWidget);
      expect(find.text('导入与导出'), findsNothing);
      expect(find.text('关于'), findsNothing);
      if (!kIsWeb) expect(find.text('宽屏主题'), findsNothing);
      expect(find.text('皮肤商店'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('模型'), findsOneWidget);
      expect(find.text('推理强度'), findsOneWidget);
      expect(find.text('服务等级'), findsOneWidget);
      final provider = find.byKey(
        const ValueKey('desktop-settings-ai-provider'),
      );
      final model = find.byKey(const ValueKey('desktop-settings-ai-model'));
      final transfer = find.byTooltip('导入 / 导出');
      expect(find.text('导入 / 导出 AI'), findsOneWidget);
      expect(
        tester.getBottomLeft(transfer).dy,
        lessThan(tester.getTopLeft(provider).dy),
      );
      expect(tester.getTopLeft(provider).dy, tester.getTopLeft(model).dy);
      expect(
        tester.getTopRight(provider).dx,
        lessThan(tester.getTopLeft(model).dx),
      );
      expect(tester.getSize(model).width, tester.getSize(provider).width);
      await tester.ensureVisible(provider);
      await tap(tester, provider);
      expect(find.text('OpenAI'), findsOneWidget);
      expect(find.text('DeepSeek'), findsOneWidget);
      await tap(tester, find.text('自定义'));
      expect(find.text('接口地址'), findsOneWidget);
      expect(find.text('API Key'), findsOneWidget);
      final save = find.text('保存并检测');
      final key = find.byKey(const ValueKey('desktop-settings-ai-api-key'));
      await tester.ensureVisible(save);
      await tap(tester, save);
      expect(find.textContaining('请输入供应商名称'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('desktop-settings-ai-custom-provider')),
        'Fixture',
      );
      final general = find.text('地面站');
      await tester.ensureVisible(general);
      expect(find.text('设备连接'), findsOneWidget);
      await tester.ensureVisible(provider);
      expect(find.text('Fixture'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('desktop-settings-ai-base-url')),
        'https://provider.invalid/v1',
      );
      await tester.enterText(key, 'fixture-key');
      expect(tester.widget<TextField>(key).obscureText, isTrue);
      final revealApiKey = find.byTooltip('显示 API Key');
      await tester.pumpAndSettle();
      await tester.ensureVisible(revealApiKey);
      await tap(tester, revealApiKey);
      expect(tester.widget<TextField>(key).obscureText, isFalse);
      await tester.ensureVisible(save);
      await tap(tester, save);
      expect(find.textContaining('获取 1 个模型'), findsOneWidget);
      expect(assistantRequests, ['/v1/models']);
      await tester.ensureVisible(model);
      await tap(tester, model);
      await tap(tester, find.text('vendor/new-model:v2'));
      final effort = find.byKey(
        const ValueKey('desktop-settings-ai-reasoning'),
      );
      await tester.ensureVisible(effort);
      await tap(tester, effort);
      await tap(tester, find.text('最高').last);
      expect(find.text('最高'), findsOneWidget);
      await tester.ensureVisible(save);
      await tap(tester, save);
      expect(find.textContaining('Chat Completions 探测通过'), findsOneWidget);
      expect(assistantRequests, [
        '/v1/models',
        '/v1/models',
        '/v1/chat/completions',
      ]);
      await tester.ensureVisible(transfer);
      await tap(tester, transfer);
      await tap(tester, find.text('复制配置'));
      final exported = find.byType(SelectableText);
      final code = tester.widget<SelectableText>(exported).data!;
      expect(code, startsWith('BGA1:'));
      await tap(tester, find.text('可读文本'));
      expect(
        tester.widget<SelectableText>(exported).data,
        contains('vendor/new-model:v2'),
      );
      expect(
        tester.widget<SelectableText>(exported).data,
        isNot(contains('fixture-key')),
      );
      await tap(tester, find.byType(BackButton));
      await tester.ensureVisible(provider);
      await tap(tester, provider);
      await tap(tester, find.text('默认AI服务').last);
      await tester.ensureVisible(save);
      await tap(tester, save);
      expect(find.textContaining('已恢复默认服务'), findsOneWidget);
      await tester.ensureVisible(transfer);
      await tap(tester, transfer);
      await tap(tester, find.text('粘贴导入'));
      await tester.enterText(find.byType(TextField), code);
      await tap(tester, find.text('填入设置'));
      expect(tester.widget<TextField>(key).controller!.text, isEmpty);
      expect(find.text('vendor/new-model:v2'), findsOneWidget);
      final devices = find.text('设备连接');
      await tester.ensureVisible(devices);
      await tap(tester, devices);
      expect(find.text('暂无车辆报到'), findsOneWidget);
      expect(find.text('从账号读取'), findsNothing);
      expect(find.text('保存到账号'), findsNothing);
      await tap(tester, find.text('关闭'));
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.byTooltip('AI 助手'));
      expect(
        find.byKey(const ValueKey('desktop-composer-box')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('assistant-history-sidebar')),
        findsOneWidget,
      );
    },
  );

  testWidgets('settings preserve the module configuration developer entry', (
    tester,
  ) async {
    const enabled = bool.fromEnvironment('CCY_CONFIG_SPIKE');
    await start(tester, const Size(1440, 900));
    await tap(tester, find.byTooltip('系统设置'));
    final developer = find.text('开发');
    expect(developer, enabled ? findsOneWidget : findsNothing);
    if (!enabled) return;
    final designer = find.text('布局设计器');
    await tester.ensureVisible(designer);
    await tester.tap(designer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ConfigDesignerPage), findsOneWidget);
  });

  testWidgets('discovery updates the network and online status from polling', (
    tester,
  ) async {
    var vehicles = [
      {'vehicle_id': 'broken', 'status': 'online'},
      _listedVehicle(),
      _listedVehicle(id: 'other', online: false),
    ];
    var failed = false;
    var queries = 0;
    await start(
      tester,
      const Size(1024, 760),
      initialSettings: const {vehicleOnlineNotificationPreference: 'off'},
      listedVehicles: () {
        queries++;
        if (failed) throw StateError('Directory unavailable');
        return vehicles;
      },
    );

    await openVehicleDialog(tester);
    expect(find.text('持续搜索车辆'), findsOneWidget);
    expect(find.text('每 5 秒自动更新'), findsOneWidget);
    expect(find.text('car'), findsOneWidget);
    expect(find.text('other'), findsOneWidget);
    expect(find.text('broken'), findsNothing);
    expect(find.text('搜索暂时中断'), findsNothing);
    expect(find.textContaining('云端在线'), findsOneWidget);
    expect(find.textContaining('云端离线'), findsOneWidget);
    expect(find.textContaining('192.168.1.20'), findsNWidgets(2));

    vehicles = [_listedVehicle(online: false, lanIp: '192.168.1.41')];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.textContaining('云端离线'), findsOneWidget);
    expect(find.textContaining('192.168.1.41'), findsOneWidget);
    expect(find.text('other'), findsNothing);

    final lastValidVehicles = vehicles;
    vehicles = [
      {'vehicle_id': 'broken', 'status': 'online'},
    ];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('搜索暂时中断'), findsOneWidget);
    expect(find.text('car'), findsOneWidget);
    expect(find.text('broken'), findsNothing);

    vehicles = lastValidVehicles;
    failed = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('搜索暂时中断'), findsOneWidget);
    expect(find.text('等待自动重试'), findsOneWidget);
    failed = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('持续搜索车辆'), findsOneWidget);

    await tap(tester, find.text('关闭'));
    final queriesAfterClosing = queries;
    await tester.pump(const Duration(seconds: 5));
    expect(queries, queriesAfterClosing);
  });

  testWidgets(
    'a wrong-car LAN pong falls through to the selected cloud route',
    (tester) async {
      final lan = Uri.parse('ws://192.168.1.20:9090/ws');
      final remote = Uri.parse(
        'wss://gateway.example.test/api/v1/client/ws?vehicle_id=car',
      );
      final wrongLan = _ProbeTransport();
      final reachableRemote = _ProbeTransport();
      final restoredLan = _ProbeTransport();
      final transports = [wrongLan, reachableRemote, restoredLan];
      final store = Store(newTransport: () => transports.removeAt(0));
      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car',
          routes: [
            (route: VehicleRoute.lan, endpoint: lan),
            (route: VehicleRoute.remote, endpoint: remote),
          ],
        ),
      );
      expect(wrongLan.endpoint, lan);
      wrongLan.reply(vehicleId: 'other');
      await tester.pump();
      expect(wrongLan.closeCount, 1);
      expect(reachableRemote.endpoint, remote);
      expect(store.rttMs, isNull);

      reachableRemote.reply();
      await tester.pump();
      expect(store.activeRoute, VehicleRoute.remote);
      expect(store.connectedVehicleId, 'car');

      reachableRemote.drop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(restoredLan.endpoint, lan);
      restoredLan.reply();
      await tester.pump();
      expect(store.activeRoute, VehicleRoute.lan);
      store.dispose();
    },
  );

  testWidgets('rejects malformed telemetry and clears live data on car switch', (
    tester,
  ) async {
    final first = _ProbeTransport();
    final second = _ProbeTransport();
    final transports = [first, second];
    final store = Store(newTransport: () => transports.removeAt(0));
    final directory = VehicleDirectory(
      Uri.parse('https://gateway.example.test'),
    );
    try {
      await store.connectVehicle(
        directory.select(DiscoveredVehicle.fromJson(_listedVehicle(id: 'a'))),
      );
      first.reply(vehicleId: 'a');
      await tester.pump();

      first.reportFrame('{"type":"telemetry","seq":1e999}');
      first.reportFrame(
        '{"type":"telemetry","topic":"motion/state","payload":{"v":1e999}}',
      );
      expect(store.dataStale, isTrue);
      expect(store.lastTelemetryAt, isNull);

      first.reportFrame(
        '{"type":"telemetry","topic":"motion/state","seq":1,"payload":{"v":0.8}}',
      );
      first.reportFrame(
        '{"type":"telemetry","topic":"modules","seq":1,"payload":{"modules":'
        '[{"module_identity":"old-module","features":["move"]}]}}',
      );
      first.reportFrame(
        '{"type":"event","payload":{"severity":"warn","code":"old-alert"}}',
      );
      expect(store.motion.v, 0.8);
      expect(store.modules.single.features, ['move']);
      expect(store.alerts.single.code, 'old-alert');
      final lastMotion = store.lastMotionAt;
      final lastModules = store.lastModulesAt;
      final lastTelemetry = store.lastTelemetryAt;

      first.reportFrame(
        '{"type":"telemetry","topic":"motion/state","seq":2,"payload":{"v":"fast"}}',
      );
      first.reportFrame(
        '{"type":"telemetry","topic":"modules","seq":2,"payload":{"modules":'
        '[{"features":[42]}]}}',
      );
      first.reportFrame('{"type":"event","payload":{"message":42}}');
      expect(store.lastMotionAt, same(lastMotion));
      expect(store.lastModulesAt, same(lastModules));
      expect(store.lastTelemetryAt, same(lastTelemetry));
      expect(store.motion.v, 0.8);
      expect(store.modules.single.identity, 'old-module');
      expect(store.alerts.single.code, 'old-alert');

      await store.connectVehicle(
        directory.select(DiscoveredVehicle.fromJson(_listedVehicle(id: 'b'))),
      );
      expect(store.dataStale, isTrue);
      expect(store.lastMotionAt, isNull);
      expect(store.lastModulesAt, isNull);
      expect(store.lastTelemetryAt, isNull);
      expect(store.selectedId, isNull);
      expect(store.motion.v, 0);
      expect(store.modules, isEmpty);
      expect(store.alerts, isEmpty);
      expect(store.logs.singleWhere((log) => log.dir == 'EVT').vehicleId, 'a');

      second.reply(vehicleId: 'b');
      await tester.pump();
      second.reportFrame(
        '{"type":"telemetry","topic":"motion/state","vehicle_id":"a",'
        '"payload":{"v":0.8}}',
      );
      expect(store.motion.v, 0);
      second.reportFrame(
        '{"type":"telemetry","topic":"motion/state","vehicle_id":"b",'
        '"payload":{"v":0.3}}',
      );
      expect(store.motion.v, 0.3);
      expect(store.dataStale, isFalse);
      expect(tester.takeException(), isNull);
    } finally {
      store.dispose();
    }
  });

  testWidgets('switching cars cancels the previous LAN deadline', (
    tester,
  ) async {
    final first = _ProbeTransport();
    final second = _ProbeTransport();
    final transports = [first, second];
    final store = Store(newTransport: () => transports.removeAt(0));
    final directory = VehicleDirectory(
      Uri.parse('https://gateway.example.test'),
    );
    await store.connectVehicle(
      directory.select(DiscoveredVehicle.fromJson(_listedVehicle())),
    );
    await tester.pump(const Duration(milliseconds: 1499));
    await store.connectVehicle(
      directory.select(
        DiscoveredVehicle.fromJson(_listedVehicle(id: 'other')),
        remoteOnly: true,
      ),
    );
    second.reply(vehicleId: 'other');
    await tester.pump(const Duration(milliseconds: 1));
    expect(first.closeCount, 1);
    expect(store.connectedVehicleId, 'other');
    expect(store.activeRoute, VehicleRoute.remote);
    expect(store.rttMs, isNotNull);
    store.dispose();
    directory.close();
  });

  for (final initialIp in ['192.168.1.42', null]) {
    testWidgets('reconnect refreshes LAN from $initialIp', (tester) async {
      final first = _ProbeTransport(autoReply: true);
      final second = _ProbeTransport(autoReply: true);
      final transports = [first, second];
      var listed = [_listedVehicle(lanIp: initialIp)];
      var queries = 0;
      await start(
        tester,
        const Size(1024, 760),
        newVehicleTransport: () => transports.removeAt(0),
        initialSettings: const {vehicleOnlineNotificationPreference: 'off'},
        listedVehicles: () {
          queries++;
          return listed;
        },
      );
      await openVehicleDialog(tester);
      await tap(tester, find.text('car'));
      if (initialIp == null) {
        expect(first.endpoint?.queryParameters['vehicle_id'], 'car');
      } else {
        expect(first.endpoint, vehicleSocket(initialIp));
      }
      final queriesBeforeLoss = queries;
      listed = [
        {'vehicle_id': 'broken', 'status': 'online'},
        _listedVehicle(id: 'other', lanIp: '192.168.1.68'),
        _listedVehicle(lanIp: '192.168.1.67'),
      ];

      first.drop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();

      expect(queries, queriesBeforeLoss + 1);
      expect(second.endpoint, vehicleSocket('192.168.1.67'));
      expect(find.textContaining(RegExp(r'^局域网 · \d+ ms$')), findsOneWidget);
    });
  }

  testWidgets('a slow discovery query does not block a known LAN route', (
    tester,
  ) async {
    final first = _ProbeTransport(autoReply: true);
    final second = _ProbeTransport(autoReply: true);
    final transports = [first, second];
    final refresh = Completer<VehicleRouteTarget?>();
    final lan = (
      route: VehicleRoute.lan,
      endpoint: vehicleSocket('192.168.1.42'),
    );
    final store = Store(newTransport: () => transports.removeAt(0));
    await store.connectVehicle(
      VehicleSelection(
        vehicleId: 'car',
        routes: [lan],
        refreshLan: () => refresh.future,
      ),
    );
    first.drop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    expect(store.link, Link.connecting);
    expect(second.openCount, 0);

    await tester.pump(const Duration(milliseconds: 1500));
    expect(store.activeTarget, lan);
    expect(second.endpoint, lan.endpoint);

    refresh.complete((
      route: VehicleRoute.lan,
      endpoint: vehicleSocket('192.168.1.67'),
    ));
    await tester.pump();
    expect(store.activeTarget, lan);
    expect(second.openCount, 1);
    store.dispose();
  });

  for (final switchVehicle in [false, true]) {
    testWidgets('ignores late LAN discovery after switch=$switchVehicle', (
      tester,
    ) async {
      final first = _ProbeTransport(autoReply: true);
      final replacement = _ProbeTransport();
      final transports = [first, replacement];
      final refresh = Completer<VehicleRouteTarget?>();
      final store = Store(newTransport: () => transports.removeAt(0));
      await store.connectVehicle(
        VehicleSelection(
          vehicleId: 'car',
          routes: [
            (route: VehicleRoute.lan, endpoint: vehicleSocket('192.168.1.42')),
          ],
          refreshLan: () => refresh.future,
        ),
      );
      first.drop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(store.link, Link.connecting);

      final otherLan = vehicleSocket('192.168.1.50');
      if (switchVehicle) {
        await store.connectVehicle(
          VehicleSelection(
            vehicleId: 'other',
            routes: [(route: VehicleRoute.lan, endpoint: otherLan)],
          ),
        );
        replacement.reply(vehicleId: 'other');
      } else {
        store.disconnect();
      }
      refresh.complete((
        route: VehicleRoute.lan,
        endpoint: vehicleSocket('192.168.1.67'),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(store.connectedVehicleId, switchVehicle ? 'other' : null);
      expect(replacement.endpoint, switchVehicle ? otherLan : null);
      expect(replacement.openCount, switchVehicle ? 1 : 0);
      store.dispose();
    });
  }

  testWidgets('cloud-only reconnect skips LAN discovery', (tester) async {
    final first = _ProbeTransport(autoReply: true);
    final second = _ProbeTransport(autoReply: true);
    final transports = [first, second];
    final store = Store(newTransport: () => transports.removeAt(0));
    var queries = 0;
    final directory = VehicleDirectory(
      Uri.parse('https://gateway.example.test'),
      client: MockClient((_) async {
        queries++;
        return http.Response('{"vehicles":[]}', 200);
      }),
    );
    await store.connectVehicle(
      directory.select(
        DiscoveredVehicle.fromJson(_listedVehicle()),
        remoteOnly: true,
      ),
    );
    first.drop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));

    expect(queries, 0);
    expect(second.endpoint, directory.remoteSocket('car'));
    expect(store.activeRoute, VehicleRoute.remote);
    store.dispose();
    directory.close();
  });

  testWidgets('waypoints can be added and cleared locally', (tester) async {
    await start(tester, const Size(1280, 720));
    await tap(tester, find.text('Map View'));
    await tap(tester, find.text('添加航点'));
    await tester.tapAt(const Offset(600, 300));
    await tester.pumpAndSettle();
    expect(find.text('1 航点数'), findsOneWidget);
    await tap(tester, find.byTooltip('清除航点'));
    expect(find.text('0 航点数'), findsOneWidget);
  });

  testWidgets('compact AI settings keep custom fields out of default service', (
    tester,
  ) async {
    const size = Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await start(tester, size);
    await tap(tester, find.byTooltip('系统设置'));
    final row = find.widgetWithText(SettingsNavRow, 'AI 服务');
    await tester.ensureVisible(row);
    await tap(tester, row);
    final provider = find.byKey(const ValueKey('desktop-settings-ai-provider'));
    final key = find.byKey(const ValueKey('desktop-settings-ai-api-key'));
    final account = find.text('打开账号设置');
    expect(account, findsOneWidget);
    await tester.ensureVisible(provider);
    await tap(tester, provider);
    await tap(tester, find.text('OpenAI').last);
    expect(account, findsNothing);
    await tester.ensureVisible(key);
    await tester.enterText(key, 'fixture-key');
    await tester.ensureVisible(provider);
    await tap(tester, provider);
    await tap(tester, find.text('默认AI服务').last);
    expect(key, findsNothing);
    expect(find.text('接口地址'), findsNothing);
    expect(find.text('fixture-key'), findsNothing);
    expect(account, findsOneWidget);
  });

  testWidgets('mobile switches among map, camera, assistant and logs', (
    tester,
  ) async {
    const phoneSize = Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phoneSize;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await start(tester, phoneSize);
    expect(find.text('车辆连接'), findsOneWidget);
    expect(find.text('WAITING FOR GPS FIX...'), findsOneWidget);
    await tap(tester, find.byTooltip('系统设置'));
    expect(find.byType(SettingsMobileScaffold), findsOneWidget);
    expect(find.byType(SettingsAccountHeroCard), findsOneWidget);
    await tap(tester, find.text('立即登录'));
    expect(find.byKey(const ValueKey('identity.username')), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    expect(find.text('皮肤商店'), findsNothing);
    expect(find.text('供应商'), findsNothing);
    final aiService = find.widgetWithText(SettingsNavRow, 'AI 服务');
    await tester.ensureVisible(aiService);
    await tap(tester, aiService);
    expect(find.byType(SettingsSubPageScaffold), findsOneWidget);
    expect(find.text('保存并检测').hitTestable(), findsOneWidget);
    final provider = find.byKey(const ValueKey('desktop-settings-ai-provider'));
    final model = find.byKey(const ValueKey('desktop-settings-ai-model'));
    await tester.ensureVisible(provider);
    expect(provider.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(provider).dx, tester.getTopLeft(model).dx);
    expect(
      tester.getTopLeft(model).dy,
      greaterThan(tester.getTopLeft(provider).dy),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('接口地址'), findsNothing);
    expect(find.text('API Key'), findsNothing);
    expect(find.text('默认AI服务'), findsOneWidget);
    expect(find.text('供应商'), findsOneWidget);
    expect(find.text('模型'), findsOneWidget);
    await tap(tester, provider);
    final option = find.text('OpenAI');
    expect(option.hitTestable(), findsOneWidget);
    final optionRow = find.ancestor(
      of: option,
      matching: find.byType(DropdownMenuItem<String>),
    );
    expect(tester.getSize(optionRow).height, greaterThanOrEqualTo(44));
    expect(tester.getBottomRight(option).dx, lessThan(phoneSize.width));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(option, findsNothing);
    await tap(tester, find.byType(BackButton));
    expect(find.byType(SettingsMobileScaffold), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('视频'));
    expect(find.text('无信号输入'), findsOneWidget);
    expect(find.byTooltip('诊断画面'), findsNothing);
    expect(find.text('数据'), findsNothing);
    await tap(tester, find.text('AI 助手'));
    expect(
      find.byKey(const ValueKey('assistant-composer-box')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('assistant-history-sidebar')),
      findsNothing,
    );
    final input = tester.element(find.byKey(const ValueKey('assistant-draft')));
    expect(Theme.of(input).colorScheme.primary, const Color(0xff22d3ee));
    expect(find.text('有什么想问的？'), findsOneWidget);
    expect(find.text('排查连接'), findsOneWidget);
    expect(find.text('车辆连接'), findsNothing);
    expect(find.text('检查车辆连接'), findsNothing);
    await tap(tester, find.byKey(const ValueKey('assistant-context-button')));
    await tap(tester, find.text('管理 AI 服务'));
    expect(find.byType(SettingsSubPageScaffold), findsOneWidget);
    expect(provider.hitTestable(), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    expect(find.text('有什么想问的？'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('assistant-draft')), '你好');
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('发送'));
    final reply = find.byTooltip('复制消息');
    expect(reply, findsNothing);
    await tap(tester, find.text('日志'));
    expect(find.text('暂无日志'), findsOneWidget);
    await tap(tester, find.text('AI 助手'));
    expect(reply, findsNothing);
  });

  testWidgets('assistant follows the station palette at both widths', (
    tester,
  ) async {
    const wide = Size(1440, 900);
    const narrow = Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = wide;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final modules = await start(tester, wide);
    final preferences = modules.settings.preferences;
    final draft = find.byKey(const ValueKey('assistant-draft'));
    final wideComposer = find.byKey(const ValueKey('desktop-composer-box'));
    final narrowComposer = find.byKey(const ValueKey('assistant-composer-box'));
    final sidebar = find.byKey(const ValueKey('assistant-history-sidebar'));

    void expectPalette(Color background, Color accent) {
      final context = tester.element(draft);
      expect(AssistantAppearance.of(context).background, background);
      expect(Theme.of(context).scaffoldBackgroundColor, background);
      expect(Theme.of(context).colorScheme.primary, accent);
    }

    await tap(tester, find.byTooltip('AI 助手'));
    const classicBackground = Color(0xff020617);
    const classicAccent = Color(0xff22d3ee);
    expectPalette(classicBackground, classicAccent);
    final desktopLayout = (
      tester.getRect(wideComposer),
      tester.getRect(sidebar),
    );

    await preferences.update(wideWebThemePreference, 'ccy');
    await tester.pumpAndSettle();
    expectPalette(T.bg, T.accent);
    expect((
      tester.getRect(wideComposer),
      tester.getRect(sidebar),
    ), desktopLayout);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    if (kIsWeb) {
      expect(find.byType(CcyPreview), findsOneWidget);
      await tap(tester, find.byTooltip('AI 助手'));
      expectPalette(T.bg, T.accent);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = narrow;
    await tester.binding.setSurfaceSize(narrow);
    await tester.pumpAndSettle();
    await tap(tester, find.text('AI 助手'));
    expectPalette(T.bg, T.accent);
    expect(sidebar, findsNothing);
    final compactLayout = tester.getRect(narrowComposer);

    await preferences.update(wideWebThemePreference, 'classic');
    await tester.pumpAndSettle();
    expectPalette(classicBackground, classicAccent);
    expect(tester.getRect(narrowComposer), compactLayout);
  }, skip: !kIsWeb);

  testWidgets(
    'driver prompt expires and closes without retrying the connection',
    (tester) async {
      final transport = _ProbeTransport();
      await start(
        tester,
        const Size(1024, 760),
        newVehicleTransport: () => transport,
        listedVehicles: () => [_listedVehicle(lanIp: null)],
      );
      await openVehicleDialog(tester);
      await tap(tester, find.text('car'));
      transport._frames.add(
        jsonEncode({
          'v': 1,
          'type': 'driver.challenge',
          'id': transport._probeId,
          'vehicle_id': 'car',
          'payload': {'nonce': 'a' * 64},
        }),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 59));
      expect(find.text('远程驾驶授权'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('远程驾驶授权'), findsNothing);
      expect(find.textContaining('驾驶凭证输入超时'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
      expect(transport.closeCount, 1);
      expect(transport.openCount, 1);
    },
  );

  testWidgets('desktop connects and disconnects a discovered vehicle', (
    tester,
  ) async {
    final transport = _ProbeTransport();
    await start(
      tester,
      const Size(1024, 760),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle()],
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    expect(transport.endpoint, Uri.parse('ws://192.168.1.20:9090/ws'));
    expect(find.text('连接中'), findsOneWidget);

    transport.reply();
    await tester.pump();
    expect(find.textContaining(RegExp(r'^局域网 · \d+ ms$')), findsOneWidget);

    await disconnectVehicle(tester);
    expect(transport.closeCount, 1);
    expect(find.textContaining(RegExp(r'^局域网 · \d+ ms$')), findsNothing);
  });

  for (final size in [const Size(320, 720), const Size(1024, 760)]) {
    testWidgets(
      'shows live device temperature in the classic layout at $size',
      (tester) async {
        final transport = _ProbeTransport(autoReply: true);
        await start(
          tester,
          size,
          newVehicleTransport: () => transport,
          listedVehicles: () => [_listedVehicle()],
        );
        await openVehicleDialog(tester);
        await tap(tester, find.text('car'));
        expect(find.textContaining('设备温度'), findsOneWidget);

        transport.reportTemperature(47.5);
        await tester.pump();
        expect(find.textContaining('47.5 °C'), findsOneWidget);

        transport.reportTemperature(83.1, vehicleId: 'other');
        await tester.pump();
        expect(find.textContaining('83.1 °C'), findsNothing);

        await tester.pump(const Duration(seconds: 15));
        expect(find.textContaining('47.5 °C'), findsNothing);
        transport.reportTemperature(48.2);
        await tester.pump();
        expect(find.textContaining('48.2 °C'), findsOneWidget);
        if (size.width < 960) {
          await tap(tester, find.textContaining('局域网 ·'));
          await tap(tester, find.text('断开连接'));
          await tap(tester, find.text('关闭'));
        } else {
          await disconnectVehicle(tester);
        }
        expect(find.textContaining('48.2 °C'), findsNothing);
      },
    );
  }

  testWidgets('CCY shows device temperature in the status bar', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final transport = _ProbeTransport(autoReply: true);
    final store = Store(newTransport: () => transport);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (_, _) => TopBar(
              store: store,
              onThemeSettings: () {},
              onVehicleSettings: () {},
              openInfo: true,
              openMods: true,
              openGen: true,
              onToggle: (_) {},
              mode: 'play',
              onMode: (_) {},
            ),
          ),
        ),
      ),
    );
    await store.connectVehicle(
      VehicleSelection(
        vehicleId: 'car',
        routes: [
          (
            route: VehicleRoute.lan,
            endpoint: Uri.parse('ws://192.168.1.20:9090/ws'),
          ),
        ],
      ),
    );
    transport.reportTemperature(47.5);
    await tester.pump();
    expect(find.text('Device temperature 47.5 °C'), findsOneWidget);
    transport.reportTemperature(null);
    await tester.pump();
    expect(find.text('Device temperature —'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('remembers a connected vehicle when discovery forgets it', (
    tester,
  ) async {
    var listed = [_listedVehicle()];
    await start(
      tester,
      const Size(1024, 760),
      newVehicleTransport: () => _ProbeTransport(autoReply: true),
      listedVehicles: () => listed,
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    await disconnectVehicle(tester);
    listed = [];
    await openVehicleDialog(tester);
    expect(find.text('car'), findsOneWidget);
    expect(find.textContaining('离线 · 最后连接'), findsOneWidget);
    final toggle = find.byKey(const ValueKey('auto-connect-car'));
    expect(tester.widget<CcySwitch>(toggle).on, isFalse);
    await tap(tester, toggle);
    expect(tester.widget<CcySwitch>(toggle).on, isTrue);
    final saved = SavedVehicles(await SharedPreferences.getInstance());
    expect(saved.vehicles['car']?.autoConnect, isTrue);
  });

  testWidgets('startup waits for an opted-in vehicle and honors disconnect', (
    tester,
  ) async {
    var listed = [
      _listedVehicle(id: 'manual'),
      _listedVehicle(online: false, lanIp: null),
    ];
    final transport = _ProbeTransport(autoReply: true);
    await start(
      tester,
      const Size(1024, 760),
      newVehicleTransport: () => transport,
      initialVehicleHistory: jsonEncode({
        'manual': {'last_connected_ms': 1732180000000, 'auto_connect': false},
        'car': {'last_connected_ms': 1732180000000, 'auto_connect': true},
      }),
      listedVehicles: () => listed,
    );
    expect(transport.openCount, 0);
    listed = [_listedVehicle(lanIp: '192.168.1.41')];
    await tester.pump(StationVehicles.refreshInterval);
    await tester.pumpAndSettle();
    expect(transport.endpoint, Uri.parse('ws://192.168.1.41:9090/ws'));
    expect(transport.openCount, 1);
    await disconnectVehicle(tester);
    await tester.pump(StationVehicles.refreshInterval * 2);
    expect(transport.openCount, 1);
  });

  for (final (kind, history) in [
    ('invalid JSON', '{'),
    ('non-object JSON', '[]'),
    ('non-string value', 42),
  ]) {
    testWidgets('manual discovery works with $kind in saved vehicles', (
      tester,
    ) async {
      final transport = _ProbeTransport(autoReply: true);
      await start(
        tester,
        const Size(1024, 760),
        newVehicleTransport: () => transport,
        initialVehicleHistory: history,
        listedVehicles: () => [_listedVehicle()],
      );
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.get(SavedVehicles.storageKey), history);
      expect(transport.openCount, 0);

      await openVehicleDialog(tester);
      await tap(tester, find.text('car'));

      expect(transport.openCount, 1);
      expect(jsonDecode(preferences.getString(SavedVehicles.storageKey)!), {
        'car': {'last_connected_ms': isA<int>(), 'auto_connect': false},
      });
    });
  }

  testWidgets('startup recovers valid vehicles from mixed saved history', (
    tester,
  ) async {
    const lastConnected = 1732180000000;
    final history = jsonEncode({
      'car': {'last_connected_ms': lastConnected, 'auto_connect': true},
      'bad-flag': {
        'last_connected_ms': lastConnected + 1,
        'auto_connect': 'true',
      },
      'missing-flag': {'last_connected_ms': lastConnected},
      'bad-time': {'last_connected_ms': 8640000000000001, 'auto_connect': true},
      'missing-time': {'auto_connect': true},
      'bad-record': [],
    });
    final transport = _ProbeTransport(autoReply: true);
    var listed = <Map<String, Object?>>[];
    final modules = await start(
      tester,
      const Size(1024, 760),
      newVehicleTransport: () => transport,
      initialVehicleHistory: history,
      listedVehicles: () => listed,
    );
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.get(SavedVehicles.storageKey), history);
    expect(modules.savedVehicles.vehicles.keys.toSet(), {
      'car',
      'bad-flag',
      'missing-flag',
    });
    expect(modules.savedVehicles.vehicles['bad-flag']?.autoConnect, isFalse);
    expect(
      modules.savedVehicles.vehicles['missing-flag']?.autoConnect,
      isFalse,
    );
    expect(transport.openCount, 0);

    listed = [
      _listedVehicle(id: 'bad-flag', lanIp: '192.168.1.42'),
      _listedVehicle(lanIp: '192.168.1.41'),
    ];
    await tester.pump(StationVehicles.refreshInterval);
    await tester.pumpAndSettle();

    expect(transport.openCount, 1);
    expect(transport.endpoint, Uri.parse('ws://192.168.1.41:9090/ws'));
    expect(jsonDecode(preferences.getString(SavedVehicles.storageKey)!), {
      'car': {'last_connected_ms': isA<int>(), 'auto_connect': true},
      'bad-flag': {
        'last_connected_ms': lastConnected + 1,
        'auto_connect': false,
      },
      'missing-flag': {
        'last_connected_ms': lastConnected,
        'auto_connect': false,
      },
    });
  });

  for (final size in [const Size(1024, 760), const Size(320, 640)]) {
    testWidgets('camera keeps its lease across fit and view changes at $size', (
      tester,
    ) async {
      final transport = _ProbeTransport(autoReply: true);
      final modules = await start(
        tester,
        size,
        newVehicleTransport: () => transport,
        listedVehicles: () => [_listedVehicle(lanIp: null)],
      );
      await openVehicleDialog(tester);
      await tap(tester, find.text('car'));
      final mobile = size.width < 960;
      final camera = find.text(mobile ? '视频' : 'Main Camera');
      if (mobile) {
        expect(transport.videoStarts, 0);
        await tap(tester, camera);
      }
      expect(transport.videoStarts, 1);
      expect(find.text('正在连接视频…'), findsOneWidget);
      final fit = find.byKey(const ValueKey('video.fit'));
      expect(
        modules.settings.preferences.values[videoFitPreference],
        'contain',
      );
      await tap(tester, fit);
      expect(modules.settings.preferences.values[videoFitPreference], 'cover');
      final preferences = await SharedPreferences.getInstance();
      expect(
        jsonDecode(
          preferences.getString('xy_car_app.settings')!,
        )[videoFitPreference],
        'cover',
      );
      expect(transport.videoStarts, 1);
      expect(transport.videoStops, 0);
      if (!mobile) {
        final video = find.byType(VehicleVideo);
        final player = tester.state(video);
        final normalSize = tester.getSize(video);
        final enter = find.byTooltip('全屏查看相机');
        final exit = find.byTooltip('退出全屏');

        await tester.tapAt(tester.getCenter(video));
        await tester.pumpAndSettle();
        expect(exit, findsOneWidget);
        expect(tester.getSize(video), size);
        expect(tester.state(video), same(player));
        expect(find.byTooltip('系统设置'), findsNothing);
        expect(fit, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.getSize(video), normalSize);
        await tap(tester, enter);
        await tap(tester, exit);
        expect(tester.getSize(video), normalSize);
        expect(tester.state(video), same(player));
        expect(transport.videoStarts, 1);
        expect(transport.videoStops, 0);
      }
      await tap(tester, find.text(mobile ? 'AI 助手' : 'Map View'));
      expect(fit, findsNothing);
      expect(transport.videoStops, 0);
      await tap(tester, camera);
      expect(tester.widget<IconButton>(fit).isSelected, isTrue);
      expect(transport.videoStarts, 1);
    });
  }

  testWidgets('CCY keeps one video lease across monitor and play switches', (
    tester,
  ) async {
    const size = Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    await tester.binding.setSurfaceSize(size);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final transport = _ProbeTransport(autoReply: true);
    final store = Store(newTransport: () => transport);
    final zoom = VideoZoom();
    addTearDown(zoom.dispose);
    final routes = RouteObserver<PageRoute<dynamic>>();
    await store.connectVehicle(
      VehicleSelection(
        vehicleId: 'car',
        routes: [
          (
            route: VehicleRoute.remote,
            endpoint: Uri.parse('wss://example.test/api/v1/client/ws'),
          ),
        ],
      ),
    );
    const videoKey = ValueKey('video');
    const actionsKey = ValueKey('video actions');
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [routes],
        home: CcyPreview(
          store: store,
          video: VehicleVideo(
            key: videoKey,
            store: store,
            routes: routes,
            profile: const VideoProfile(
              resolution: VideoResolution.p720,
              frameRate: VideoFrameRate.fps25,
            ),
            showLatency: false,
            visionMode: VisionMode.none,
            onlyPeople: false,
            zoom: zoom,
            fit: VideoFit.contain,
          ),
          videoActions: const SizedBox.square(key: actionsKey, dimension: 24),
          onStationSettings: () {},
          onThemeSettings: () {},
          onVehicleSettings: () {},
        ),
      ),
    );
    final actions = find.byKey(actionsKey);
    final bottomToolbar = find.ancestor(
      of: actions,
      matching: find.byType(GenBar),
    );
    final player = find.byKey(videoKey);
    final mountedPlayer = tester.element(player);
    final playBounds = tester.getRect(player);
    expect(transport.videoStarts, 1);
    expect(bottomToolbar, findsOneWidget);
    for (var round = 0; round < 2; round++) {
      await tester.tap(find.text('监控'));
      await tester.pump();
      expect(tester.element(player), same(mountedPlayer));
      expect(tester.getRect(player).width, lessThan(playBounds.width));
      expect(bottomToolbar, findsOneWidget);
      expect(
        tester.getTopLeft(actions).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(player).dy),
      );

      await tester.tap(find.text('游戏'));
      await tester.pump();
      expect(tester.element(player), same(mountedPlayer));
      expect(tester.getRect(player), playBounds);
      expect(transport.videoStarts, 1);
      expect(transport.videoStops, 0);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
    await tester.pump();
  });

  for (final stream in [
    'vehicle-other-car-cam_720p_25',
    'vehicle-car-cam_480p_25',
    'cam_720p_25',
  ]) {
    testWidgets('rejects remote video for $stream before opening a player', (
      tester,
    ) async {
      final transport = _ProbeTransport(
        autoReply: true,
        whepUrl: 'https://example.test/media/$stream/whep',
      );
      await start(
        tester,
        const Size(390, 844),
        newVehicleTransport: () => transport,
        listedVehicles: () => [_listedVehicle(lanIp: null)],
      );
      await openVehicleDialog(tester);
      await tap(tester, find.text('car'));
      await tap(tester, find.text('视频'));

      expect(find.text('公网图传地址与所选车辆或画质不匹配'), findsOneWidget);
      expect(transport.videoStarts, 1);
      expect(transport.videoStops, 1);
    });
  }

  testWidgets('closing video releases a late native texture exactly once', (
    tester,
  ) async {
    const channel = MethodChannel('FlutterWebRTC.Method');
    const textureId = 19;
    const textureEvents = MethodChannel('FlutterWebRTC/Texture19');
    final messenger = tester.binding.defaultBinaryMessenger;
    final rendererReady = Completer<Map<String, Object>>();
    final disposedTextures = <int>[];
    var createCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'initialize':
          return null;
        case 'createVideoRenderer':
          createCalls++;
          return rendererReady.future;
        case 'videoRendererDispose':
          disposedTextures.add(call.arguments['textureId'] as int);
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });
    messenger.setMockMethodCallHandler(textureEvents, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(textureEvents, null);
    });

    final transport = _ProbeTransport(
      autoReply: true,
      whepUrl: 'https://example.test/media/vehicle-car-cam_720p_25/whep',
    );
    await start(
      tester,
      const Size(390, 844),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle(lanIp: null)],
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    await tap(tester, find.text('视频'));
    expect(createCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(transport.videoStops, 1);
    expect(disposedTextures, isEmpty);

    rendererReady.complete({'textureId': textureId});
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(disposedTextures, [textureId]);
  }, skip: kIsWeb);

  testWidgets('hidden video renews the same lease beyond 20 seconds', (
    tester,
  ) async {
    const channel = MethodChannel('FlutterWebRTC.Method');
    final messenger = tester.binding.defaultBinaryMessenger;
    final rendererReady = Completer<Map<String, Object>>();
    messenger.setMockMethodCallHandler(channel, (call) {
      if (call.method == 'initialize') return Future.value();
      expect(call.method, 'createVideoRenderer');
      return rendererReady.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final transport = _ProbeTransport(
      autoReply: true,
      whepUrl: 'https://example.test/media/vehicle-car-cam_720p_25/whep',
    );
    await start(
      tester,
      const Size(390, 844),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle(lanIp: null)],
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    await tap(tester, find.text('视频'));
    final lease = transport.videoLeaseRequests.single['lease'];

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 100));
    expect(transport.videoStarts, 1);
    expect(transport.videoStops, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    for (var renewal = 0; renewal < 5; renewal++) {
      await tester.pump(const Duration(seconds: 5));
    }
    expect(transport.videoLeaseRequests.skip(1), hasLength(6));
    for (final request in transport.videoLeaseRequests.skip(1)) {
      expect(request['lease'], lease);
      expect(request['visible'], isFalse);
    }
    expect(transport.videoStops, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(transport.videoLeaseRequests.last['lease'], lease);
    expect(transport.videoLeaseRequests.last['visible'], isTrue);
    expect(transport.videoStops, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await tester.pump();
    expect(transport.videoStops, 1);
    final requestsAfterDetach = transport.videoStarts;
    await tester.pump(const Duration(seconds: 25));
    expect(transport.videoStarts, requestsAfterDetach);
    expect(transport.videoStops, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    rendererReady.completeError(PlatformException(code: 'closed'));
    await tester.pump();
  });

  testWidgets('mobile falls back to the cloud on a failed LAN connection', (
    tester,
  ) async {
    final local = _ProbeTransport(
      openError: StateError('Local access blocked'),
    );
    final remote = _ProbeTransport();
    final transports = [local, remote];
    final modules = await start(
      tester,
      const Size(390, 844),
      newVehicleTransport: () => transports.removeAt(0),
      listedVehicles: () => [_listedVehicle()],
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    expect(local.endpoint, Uri.parse('ws://192.168.1.20:9090/ws'));
    expect(remote.endpoint, modules.vehicleDirectory.remoteSocket('car'));
    expect(remote.endpoint!.path, '/api/v1/client/ws');
    expect(remote.endpoint!.queryParameters, {'vehicle_id': 'car'});
    if (kIsWeb) expect(remote.endpoint!.authority, Uri.base.authority);
    expect(modules.identity.isVerified, isFalse);

    remote.reply();
    await tester.pump();
    expect(find.textContaining(RegExp(r'^外网 · \d+ ms$')), findsOneWidget);
  });

  testWidgets('hotspot connects to the fixed address in the current station', (
    tester,
  ) async {
    final transport = _ProbeTransport();
    await start(
      tester,
      const Size(390, 844),
      newVehicleTransport: () => transport,
    );
    await openVehicleDialog(tester);
    await tap(tester, find.text('连接车端热点'));
    expect(transport.endpoint, Uri.parse('ws://192.168.88.1:9090/ws'));
    expect(find.byType(AlertDialog), findsNothing);

    transport.reply();
    await tester.pump();
    expect(find.textContaining(RegExp(r'^热点 · \d+ ms$')), findsOneWidget);
  });

  testWidgets('Wi-Fi shows the vehicle snapshot for each connection', (
    tester,
  ) async {
    final first = _ProbeTransport(autoReply: true);
    final second = _ProbeTransport();
    var transport = first;
    await start(
      tester,
      const Size(1280, 720),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle()],
    );
    await tap(tester, find.byTooltip('系统设置'));
    await tap(tester, find.text('Wi-Fi'));
    expect(find.text('车辆未连接'), findsOneWidget);
    expect(find.text('STA · 未连接'), findsNothing);
    expect(find.textContaining('车辆配置模式'), findsNothing);

    await tap(tester, find.text('查找车辆'));
    await tap(tester, find.text('car'));
    await tester.pump();
    expect(first.wifiRequests, 1);
    expect(find.text('正在读取 Wi-Fi 状态'), findsOneWidget);

    first.replyWifi(error: 'wifi_service_unavailable');
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi 状态暂不可用'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(first.wifiRequests, 2);
    for (final invalid in <Map<String, Object?>>[
      {'vehicle_id': 'car', 'sta': 'offline'},
      {'vehicle_id': 'other-car'},
      {
        'vehicle_id': 'car',
        'sta': {
          'ipv4': {'ip': 42},
        },
      },
      {
        'vehicle_id': 'car',
        'operation': {'phase': 42},
      },
    ]) {
      first.replyWifi(status: invalid);
      await tester.pumpAndSettle();
      expect(find.text('车端状态报文无效'), findsOneWidget);
      expect(find.textContaining('车辆配置模式'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    }
    first.replyWifi(
      status: {
        'vehicle_id': 'car',
        'mode': 'sta_ap',
        'sta': {
          'connected': true,
          'ssid': 'router',
          'ip': '192.168.1.20',
          'ipv4': {'dhcp': true, 'dhcp_timeout': 30},
        },
        'ap': {'connected': false},
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('车辆配置模式 · STA + AP'), findsOneWidget);
    expect(find.text('STA · 已连接 · router · 192.168.1.20'), findsOneWidget);
    expect(find.text('AP · 未开启'), findsOneWidget);
    expect(find.textContaining('App 当前连接 · 局域网'), findsOneWidget);
    expect(find.text('网络配置'), findsOneWidget);

    transport = second;
    first.drop();
    await tester.pump();
    expect(find.text('车辆未连接'), findsOneWidget);
    expect(find.textContaining('车辆配置模式'), findsNothing);
    await tap(tester, find.text('查找车辆'));
    await tap(tester, find.text('car'));
    expect(find.text('网络配置'), findsNothing);
    second.reply();
    await tester.pump();
    expect(second.wifiRequests, 1);
    expect(find.text('正在读取 Wi-Fi 状态'), findsOneWidget);
    second.replyWifi(
      status: {
        'vehicle_id': 'car',
        'mode': 'ap',
        'sta': {'connected': false},
        'ap': {'connected': true, 'ssid': 'car', 'ip': '192.168.88.1'},
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('车辆配置模式 · 仅 AP'), findsOneWidget);
    expect(find.text('AP · 已开启 · car · 192.168.88.1'), findsOneWidget);
  });

  testWidgets(
    'saves WLAN IPv4 over the relay with STA offline and shows the DHCP address',
    (tester) async {
      final transport = _ProbeTransport(autoReply: true);
      await start(
        tester,
        const Size(390, 844),
        newVehicleTransport: () => transport,
        listedVehicles: () => [_listedVehicle(lanIp: null)],
      );
      await tap(tester, find.byTooltip('系统设置'));
      await tap(tester, find.text('Wi-Fi'));
      await tap(tester, find.text('查找车辆'));
      await tap(tester, find.text('car'));
      transport.reply();
      await tester.pump();

      const dhcp = {'dhcp': true, 'dhcp_timeout': 16};
      Map<String, Object?> status(
        Map<String, Object?> config, {
        String? ip,
      }) => {
        'vehicle_id': 'car',
        'mode': 'ap',
        'sta': {'connected': ip != null, 'ip': ip, 'ipv4': config},
        'ap': {'connected': true, 'ssid': 'car-hotspot', 'ip': '192.168.88.1'},
      };
      transport.replyWifi(status: status(dhcp));
      await tester.pumpAndSettle();
      expect(find.textContaining('App 当前连接 · 云端中继'), findsOneWidget);
      expect(find.text('动态IP超时时间 (秒)'), findsOneWidget);
      expect(find.text('未获取到 IP'), findsOneWidget);

      await tap(tester, find.text('动态IP'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'IP'),
        '192.168.66.202',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '子网掩码'),
        '255.255.255.0',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, '网关'),
        '192.168.66.1',
      );
      final save = find.widgetWithText(FilledButton, '保存');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      const manual = {
        'dhcp': false,
        'dhcp_timeout': 16,
        'ip': '192.168.66.202',
        'netmask': '255.255.255.0',
        'gateway': '192.168.66.1',
      };
      expect(transport.wifiIpv4Payload, manual);
      transport.replyWifi(status: {'ipv4': manual}, command: 'save_sta_ipv4');
      await tester.pump();
      transport.replyWifi(status: status(manual));
      await tester.pumpAndSettle();
      expect(find.text('网络配置已保存'), findsOneWidget);
      expect(find.text('确认并保留'), findsNothing);

      await tester.ensureVisible(find.text('动态IP'));
      await tap(tester, find.text('动态IP'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      expect(transport.wifiIpv4Payload, dhcp);
      transport.replyWifi(status: {'ipv4': dhcp}, command: 'save_sta_ipv4');
      await tester.pump();
      transport.replyWifi(status: status(dhcp, ip: '192.168.66.17'));
      await tester.pumpAndSettle();
      expect(find.text('192.168.66.17'), findsOneWidget);
    },
  );

  testWidgets('enabling the hotspot sends only AP credentials over the LAN', (
    tester,
  ) async {
    final transport = _ProbeTransport(autoReply: true);
    await start(
      tester,
      const Size(1280, 720),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle()],
    );
    await tap(tester, find.byTooltip('系统设置'));
    await tap(tester, find.text('Wi-Fi'));
    const endpoint = 'ws://192.168.1.20:9090/ws';
    await tap(tester, find.text('查找车辆'));
    await tap(tester, find.text('car'));
    transport.reply();
    await tester.pump();
    const sta = {'connected': true, 'ssid': 'router', 'ip': '192.168.1.20'};
    transport.replyWifi(
      status: {
        'vehicle_id': 'car',
        'mode': 'sta',
        'sta': sta,
        'ap': {'connected': false},
      },
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('App 当前连接 · 局域网'), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      endpoint,
    );
    expect(find.text('STA · 已连接 · router · 192.168.1.20'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.enterText(find.byType(TextFormField).at(0), 'car-hotspot');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'test-hotspot-pass',
    );
    await tester.tap(find.text('开启热点'));
    await tester.pump();
    expect(transport.wifiApplyPayload, {
      'ap': {'ssid': 'car-hotspot', 'password': 'test-hotspot-pass'},
    });
    transport.replyWifi(
      status: {'operation_id': 'hotspot-1'},
      command: 'apply',
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    const awaitingConfirmation = {
      'vehicle_id': 'car',
      'mode': 'sta_ap',
      'sta': sta,
      'ap': {'connected': true, 'ssid': 'car-hotspot', 'ip': '192.168.88.1'},
      'operation': {'id': 'hotspot-1', 'phase': 'confirm'},
    };
    transport.replyWifi(status: awaitingConfirmation);
    await tester.pumpAndSettle();
    expect(find.text('确认并保留'), findsOneWidget);
    expect(find.text('STA · 已连接 · router · 192.168.1.20'), findsOneWidget);
    expect(find.text('AP · 已开启 · car-hotspot · 192.168.88.1'), findsOneWidget);
    expect(transport.closeCount, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Wi-Fi'));
    transport.replyWifi(status: awaitingConfirmation);
    await tester.pumpAndSettle();
    expect(find.text('等待确认'), findsOneWidget);
    await tester.tap(find.text('确认并保留'));
    await tester.pump();
    expect(transport.wifiConfirmPayload, {'operation_id': 'hotspot-1'});
    transport.replyWifi(command: 'confirm');
    await tester.pump();
    transport.replyWifi(
      status: {
        ...awaitingConfirmation,
        'operation': {'id': 'hotspot-1', 'phase': 'applied'},
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('车辆已保存网络配置'), findsOneWidget);
    expect(find.text('确认并保留'), findsNothing);
    expect(transport.closeCount, 0);
  });

  testWidgets(
    'late Wi-Fi apply reply stays scoped to its car and local routes',
    (tester) async {
      final lan = _ProbeTransport(autoReply: true);
      final remote = _ProbeTransport(autoReply: true);
      final other = _ProbeTransport();
      final hotspot = _ProbeTransport(autoReply: true);
      final transports = [lan, remote, other, hotspot];
      await start(
        tester,
        const Size(1280, 760),
        newVehicleTransport: () => transports.removeAt(0),
      );
      await tap(tester, find.byTooltip('系统设置'));
      await tap(tester, find.text('Wi-Fi'));
      final store = ProviderScope.containerOf(
        tester.element(find.byType(WifiPage)),
        listen: false,
      ).read(vehicleStoreProvider);
      VehicleSelection selection(VehicleRoute route, String? vehicleId) =>
          VehicleSelection(
            vehicleId: vehicleId,
            routes: [
              (
                route: route,
                endpoint: Uri.parse('ws://gateway.example.test/ws'),
              ),
            ],
          );
      await store.connectVehicle(selection(VehicleRoute.lan, 'car'));
      const ready = {
        'vehicle_id': 'car',
        'mode': 'sta_ap',
        'ap': {'connected': true, 'profile_ssid': 'car-hotspot'},
      };
      const awaitingConfirmation = {
        ...ready,
        'operation': {'id': 'hotspot-2', 'phase': 'confirm'},
      };
      lan.replyWifi(status: ready);
      await tester.pumpAndSettle();

      await tester.tap(find.text('更新热点'));
      await tester.pump();
      expect(lan.wifiApplyPayload, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      lan.replyWifi(command: 'apply', status: {'operation_id': 'hotspot-2'});
      await tester.pump();
      expect(store.pendingWifiConfirmation(null), 'hotspot-2');
      expect(store.pendingWifiConfirmation('different-account'), isNull);

      await tap(tester, find.text('Wi-Fi'));
      lan.replyWifi(status: awaitingConfirmation);
      await tester.pumpAndSettle();
      expect(find.text('确认并保留'), findsOneWidget);

      await store.connectVehicle(selection(VehicleRoute.remote, 'car'));
      remote.replyWifi(status: awaitingConfirmation);
      await tester.pumpAndSettle();
      expect(find.text('等待确认'), findsOneWidget);
      expect(find.text('请通过车辆局域网或热点确认配置'), findsOneWidget);
      expect(find.text('确认并保留'), findsNothing);
      await expectLater(
        store.confirmWifiConfiguration('hotspot-2', accountId: null),
        throwsA(
          isA<GatewayRequestException>().having(
            (error) => error.code,
            'code',
            'local_wifi_required',
          ),
        ),
      );
      expect(remote.wifiConfirmPayload, isNull);

      await store.connectVehicle(selection(VehicleRoute.lan, 'other-car'));
      other.reply(vehicleId: 'other-car');
      await tester.pump();
      other.replyWifi(
        status: {...awaitingConfirmation, 'vehicle_id': 'other-car'},
      );
      await tester.pumpAndSettle();
      expect(find.text('等待确认'), findsOneWidget);
      expect(find.text('确认并保留'), findsNothing);

      await store.connectVehicle(selection(VehicleRoute.hotspot, null));
      hotspot.replyWifi(status: awaitingConfirmation);
      await tester.pumpAndSettle();
      expect(find.text('确认并保留'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      hotspot.replyWifi(
        status: {
          ...ready,
          'operation': {'id': 'hotspot-2', 'phase': 'rolled_back'},
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('已恢复原配置'), findsOneWidget);
      expect(find.text('确认并保留'), findsNothing);
      expect(store.pendingWifiConfirmation(null), isNull);
    },
  );

  testWidgets('the account page uses the existing scoped station protocol', (
    tester,
  ) async {
    final modules = await start(tester, const Size(1440, 900));
    expect(
      modules.gateway.session.origin,
      Uri.parse(kIsWeb ? Uri.base.origin : xyCarServiceOrigin),
    );
    final claims = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'sub': 'fixture-user',
          'app_id': 'xy_car_app',
          'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
        }),
      ),
    );
    final missions = <String, Object?>{};
    var authenticated = false;
    modules.gateway.selectSession(
      AccountSession(
        ServiceSession(
          AppJsonClient(
            Uri.https('station-test.invalid'),
            applicationId: 'xy_car_app',
            client: MockClient((request) async {
              final path = request.url.path;
              expect(path, startsWith('/v1/apps/xy_car_app/'));
              http.Response reply(Object body) => http.Response(
                jsonEncode(body),
                200,
                headers: {'content-type': 'application/json'},
              );
              switch (path.split('/').last) {
                case 'bootstrap':
                  return reply({
                    'csrf_token': 'fixture',
                    'authenticated': authenticated,
                  });
                case 'login':
                  final payload = jsonDecode(request.body);
                  expect(payload['account'], 'fixture-user');
                  expect(payload['password'], 'fixture-password');
                  authenticated = true;
                  continue verified;
                verified:
                case 'restore':
                  expect(authenticated, isTrue);
                  return reply({
                    'user_id': 'fixture-user',
                    'display_name': 'Fixture User',
                    'app_id': 'xy_car_app',
                    'access_token': 'fixture.$claims.fixture',
                  });
                case 'logout':
                  authenticated = false;
                  return reply({});
                case 'missions':
                  expect(authenticated, isTrue);
                  return reply({'names': missions.keys.toList(), 'next': null});
                case 'mission':
                  expect(authenticated, isTrue);
                  if (request.method == 'POST') {
                    final body = jsonDecode(request.body);
                    missions[body['name'] as String] = body;
                    return reply({'mission': body});
                  }
                  return reply({
                    'mission': missions[request.url.queryParameters['name']],
                  });
              }
              throw StateError('Unexpected request: $path');
            }),
          ),
          browser: true,
        ),
        nativeStore: null,
        preferences: SharedPreferences.getInstance,
      ),
    );
    await tap(tester, find.byTooltip('系统设置'));
    final account = find.text('账号');
    await tester.ensureVisible(account);
    await tap(tester, account);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('identity.rememberPassword')),
          )
          .value,
      isFalse,
    );
    await tester.enterText(
      find.byKey(const ValueKey('identity.username')),
      'fixture-user',
    );
    await tester.enterText(
      find.byKey(const ValueKey('identity.password')),
      'fixture-password',
    );
    await tap(tester, find.byKey(const ValueKey('identity.submit')));
    expect(find.text('Fixture User'), findsOneWidget);
    expect(find.text('验证码'), findsNothing);
    expect(modules.identity.isVerified, isTrue);

    await tap(tester, find.byType(BackButton));
    await tap(tester, find.byType(BackButton));

    await tap(tester, find.text('Map View'));
    await tap(tester, find.text('添加航点'));
    await tester.tapAt(const Offset(700, 360));
    await tester.pumpAndSettle();
    final archive = find.text('任务存档');
    await tester.ensureVisible(archive);
    await tap(tester, archive);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '路线一',
    );
    await tap(tester, find.text('保存当前航点'));
    expect((await modules.data.listMissions()).names, ['路线一']);
    expect((await modules.data.readMission('路线一')).waypoints, hasLength(1));
    await tap(tester, find.byTooltip('清除航点'));
    await tap(tester, archive);
    await tap(tester, find.widgetWithText(ListTile, '路线一'));
    expect(find.text('1 航点数'), findsOneWidget);

    await modules.identity.restore();
    expect(modules.identity.isVerified, isTrue);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('系统设置'));
    await tester.ensureVisible(account);
    await tap(tester, account);
    await tap(tester, find.text('退出登录'));
    expect(modules.identity.isVerified, isFalse);
    expect(await modules.savedLogins.accounts(), ['fixture-user']);
    expect(await modules.savedLogins.passwordFor('fixture-user'), isNull);
    await expectLater(modules.data.listMissions(), throwsException);
  });

  testWidgets('mission save stays open until a delayed response is shown', (
    tester,
  ) async {
    final modules = await start(tester, const Size(1440, 900));
    final origin = Uri.https('mission-test.invalid');
    final claims = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'sub': 'mission-test-user',
          'app_id': 'xy_car_app',
          'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
        }),
      ),
    );
    var saves = 0;
    var response = Completer<http.Response>();
    final account = AccountSession(
      ServiceSession(
        AppJsonClient(
          origin,
          applicationId: 'xy_car_app',
          client: MockClient((request) async {
            final resource = request.url.path.split('/').last;
            switch (resource) {
              case 'bootstrap':
                return http.Response(
                  '{"csrf_token":"fixture","authenticated":true}',
                  200,
                );
              case 'restore':
                return http.Response(
                  jsonEncode({
                    'app_id': 'xy_car_app',
                    'user_id': 'mission-test-user',
                    'access_token': 'fixture.$claims.fixture',
                  }),
                  200,
                );
              case 'missions':
                return http.Response(
                  '{"names":["old-account-route"],"next":null}',
                  200,
                );
              case 'logout':
                return http.Response('{}', 200);
              case 'mission':
                expect(request.method, 'POST');
                expect(jsonDecode(request.body), {
                  'name': '延迟存档',
                  'waypoints': [isA<Map>()],
                });
                saves++;
                return response.future;
            }
            throw StateError('Unexpected request: ${request.url}');
          }),
        ),
        browser: true,
      ),
      nativeStore: null,
      preferences: SharedPreferences.getInstance,
    );
    modules.gateway.selectSession(account);
    await modules.identity.restore();
    await tester.pumpAndSettle();
    expect(modules.identity.isVerified, isTrue);

    await tap(tester, find.text('Map View'));
    await tap(tester, find.text('添加航点'));
    await tester.tapAt(const Offset(700, 360));
    await tester.pumpAndSettle();
    final archive = find.text('任务存档');
    final dialog = find.byType(AlertDialog);
    await tester.ensureVisible(archive);
    await tap(tester, archive);
    final name = find.descendant(of: dialog, matching: find.byType(TextField));
    await tester.enterText(name, '延迟存档');
    final save = find.widgetWithText(FilledButton, '保存当前航点');
    final close = find.widgetWithText(TextButton, '关闭');
    await tester.tap(save);
    await tester.pump();
    expect(saves, 1);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(tester.widget<TextButton>(close).onPressed, isNull);
    expect(
      find.descendant(
        of: dialog,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );

    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(dialog, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(dialog, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(dialog, findsOneWidget);
    expect(saves, 1);

    response.complete(http.Response('{"detail":"unavailable"}', 503));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    expect(find.text('账号存档暂不可用，请重试'), findsOneWidget);
    expect(tester.widget<TextField>(name).controller!.text, '延迟存档');
    expect(tester.widget<TextButton>(close).onPressed, isNotNull);

    response = Completer<http.Response>();
    await tester.tap(save);
    await tester.pump();
    expect(saves, 2);
    response.complete(
      http.Response(
        '{"mission":{"name":"延迟存档","waypoints":[{"x":0.2,"y":0.4}]}}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.text('任务已保存'), findsOneWidget);
    expect(find.text('1 航点数'), findsOneWidget);
    await tap(tester, archive);
    expect(tester.widget<TextField>(name).controller!.text, '延迟存档');
    expect(find.text('old-account-route'), findsOneWidget);
    await modules.identity.signOut();
    await tester.pumpAndSettle();
    expect(find.text('账号已变化'), findsOneWidget);
    expect(find.text('old-account-route'), findsNothing);
    expect(name, findsNothing);
    expect(save, findsNothing);
    await tap(tester, close);
  });

  testWidgets(
    'startup uses the Foundation update dialog and hands off the verified APK',
    (tester) async {
      final release = _ApkReleaseFixture();
      final installer = await _mockApkInstaller(tester, release);
      await start(
        tester,
        const Size(390, 844),
        updateClient: release.client(),
        apkInstaller: installer,
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('发现新版本 1.2.0 (8)'), findsOneWidget);
      expect(find.text('稍后'), findsOneWidget);
      expect(find.text('跳过该版本'), findsOneWidget);
      await _runApkAction(tester, '下载并安装', installer.finished.future);
      expect(installer.handoffs, 1);
      expect(find.byType(AlertDialog), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
    skip: kIsWeb,
  );

  testWidgets(
    'skipping startup persists and manual updates reject a corrupt APK',
    (tester) async {
      final release = _ApkReleaseFixture()..corrupt = true;
      final installer = await _mockApkInstaller(tester, release);
      final modules = await start(
        tester,
        const Size(390, 844),
        updateClient: release.client(),
        apkInstaller: installer,
      );
      await tap(tester, find.text('跳过该版本'));
      final storage = await SharedPreferences.getInstance();
      expect(
        storage.getString(
          'app_update.skipped.["xy_car_app","stable","android","arm64"]',
        ),
        '["1.2.0",8]',
      );
      final home = tester.element(find.byTooltip('系统设置'));
      unawaited(modules.checkStartupUpdate(home));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      await tap(tester, find.byTooltip('系统设置'));
      await tester.ensureVisible(find.text('软件更新'));
      await tap(tester, find.text('软件更新'));
      expect(find.text('关于'), findsOneWidget);
      await tap(tester, find.text('检查更新'));
      expect(find.text('发现新版本 1.2.0'), findsOneWidget);
      await _runApkAction(
        tester,
        '下载并安装',
        modules.updateSource!.transfers
            .firstWhere(
              (transfer) =>
                  transfer?.failure ==
                  native.RemoteUpdateFailureCode.checksumMismatch,
            )
            .then((_) {}),
      );
      expect(find.text('安装包校验失败，请重新下载。'), findsOneWidget);
      expect(installer.handoffs, 0);

      release.corrupt = false;
      installer.permissionGranted = false;
      await _runApkAction(
        tester,
        '重试更新',
        modules.updateSource!.transfers
            .firstWhere(
              (transfer) =>
                  transfer?.failure ==
                  native.RemoteUpdateFailureCode.installPermissionRequired,
            )
            .then((_) {}),
      );
      expect(find.text('请在 Android 设置中允许 XY-CAR 安装未知应用，然后重试。'), findsOneWidget);
      expect(installer.handoffs, 0);

      installer.permissionGranted = true;
      await _runApkAction(tester, '重试安装', installer.finished.future);
      expect(find.text('已启动安装程序'), findsOneWidget);
      expect(installer.handoffs, 1);
      expect(release.downloads, 2);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
    skip: kIsWeb,
  );

  testWidgets('wide Web opens the default update page in version-only mode', (
    tester,
  ) async {
    await start(tester, const Size(1440, 900));
    await tap(tester, find.byTooltip('系统设置'));
    expect(find.text('关于'), findsNothing);
    expect(find.text('查看版本'), findsOneWidget);

    final update = find.text('软件更新');
    await tester.ensureVisible(update);
    await tap(tester, update);
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('当前版本'), findsOneWidget);
    expect(find.text('1.0.1 (2)'), findsOneWidget);
    final check = find.widgetWithText(ListTile, '检查更新');
    final tile = tester.widget<ListTile>(check);
    expect(tile.enabled, isFalse);
    expect(tile.onTap, isNull);
    expect(find.text('当前平台不支持检查更新'), findsOneWidget);
    await tap(tester, check);
    final page = tester.widget<UpdatePage>(find.byType(UpdatePage));
    expect(page.viewModel.status, UpdateCheckStatus.idle);
    expect(find.text('前往更新'), findsNothing);
  }, skip: !kIsWeb);

  testWidgets(
    'CCY disconnected view keeps vehicle access without simulated modules',
    (tester) async {
      const wide = Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = wide;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final modules = await start(tester, wide);
      await modules.settings.preferences.update(wideWebThemePreference, 'ccy');
      await tester.pumpAndSettle();
      await tap(tester, find.text('监控'));
      expect(find.text('暂无模块数据'), findsOneWidget);
      expect(find.byType(ModuleCard), findsNothing);
      expect(find.text('查看演示模块'), findsNothing);
      expect(find.text('退出演示'), findsNothing);
      await tap(tester, find.byTooltip('车辆连接'));
      expect(find.text('连接车端热点'), findsOneWidget);
      await tap(tester, find.text('关闭'));
    },
    skip: !kIsWeb,
  );

  testWidgets('CCY theme switches only on wide Web and keeps its preference', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final transport = _ProbeTransport();
    final modules = await start(
      tester,
      const Size(1440, 900),
      newVehicleTransport: () => transport,
      listedVehicles: () => [_listedVehicle()],
    );
    expect(find.text('TELOPS'), findsNothing);
    await openVehicleDialog(tester);
    await tap(tester, find.text('car'));
    expect(transport.endpoint, Uri.parse('ws://192.168.1.20:9090/ws'));
    transport.reply();
    await tester.pump();
    await tap(tester, find.byTooltip('系统设置'));
    expect(find.byType(SettingsFlowPageScaffold), findsOneWidget);
    expect(find.text('宽屏主题'), findsOneWidget);
    await tester.tap(find.text('CCY'));
    await tester.pumpAndSettle();
    final flow = find.byType(SettingsFlowPageScaffold);
    expect(flow, findsOneWidget);
    expect(Theme.of(tester.element(flow)).colorScheme.surface, T.panel);
    final stationSection = find.byKey(
      const ValueKey('settings-flow-section-station.general'),
    );
    final videoSection = find.byKey(
      const ValueKey('settings-flow-section-station.video'),
    );
    expect(
      tester.getTopLeft(stationSection).dx,
      tester.getTopLeft(videoSection).dx,
    );
    expect(
      tester.getBottomLeft(stationSection).dy,
      lessThan(tester.getTopLeft(videoSection).dy),
    );
    expect(modules.settings.preferences.values[wideWebThemePreference], 'ccy');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('TELOPS'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^LAN \d+ ms$')), findsOneWidget);
    await tap(tester, find.byTooltip('车辆连接'));
    expect(find.text('连接车端热点'), findsOneWidget);
    await tap(tester, find.text('关闭'));

    await tester.tap(find.text('监控'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('mon-mods')), findsOneWidget);
    expect(find.text('模块 / MODULES'), findsOneWidget);
    expect(find.text('正在读取车体模块'), findsOneWidget);
    expect(find.text('查看演示模块'), findsNothing);
    expect(find.textContaining(RegExp(r'^LAN \d+ ms$')), findsOneWidget);
    expect(transport.openCount, 1);
    expect(transport.closeCount, 0);

    tester.view.physicalSize = const Size(390, 844);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pump();
    expect(find.text('TELOPS'), findsNothing);
    expect(find.byTooltip('系统设置'), findsOneWidget);
    await tap(tester, find.byTooltip('系统设置'));
    expect(find.byType(CcySettingsPage), findsOneWidget);
    final stationGroup = find.byKey(const ValueKey('station.general'));
    final videoGroup = find.byKey(const ValueKey('station.video'));
    expect(
      tester.getTopLeft(stationGroup).dx,
      tester.getTopLeft(videoGroup).dx,
    );
    expect(
      tester.getTopLeft(stationGroup).dy,
      lessThan(tester.getTopLeft(videoGroup).dy),
    );
    expect(find.text('宽屏主题'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(modules.settings.preferences.values[wideWebThemePreference], 'ccy');

    tester.view.physicalSize = const Size(1440, 900);
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('TELOPS'), findsOneWidget);
    await tap(tester, find.text('设置'));
    expect(flow, findsOneWidget);
    expect(find.text('宽屏主题'), findsOneWidget);
    await tap(tester, find.text('经典'));
    expect(flow, findsOneWidget);
    await tap(tester, find.byType(BackButton));
    expect(find.text('TELOPS'), findsNothing);
    expect(
      modules.settings.preferences.values[wideWebThemePreference],
      'classic',
    );
    expect(transport.openCount, 1);
    expect(transport.closeCount, 0);
    expect(find.textContaining(RegExp(r'^(局域网|外网) · \d+ ms$')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);
}

Future<StationModules> start(
  WidgetTester tester,
  Size size, {
  Transport Function() newVehicleTransport = WebSocketTransport.new,
  Map<String, String> initialSettings = const {},
  Object? initialVehicleHistory,
  List<Map<String, Object?>> Function()? listedVehicles,
  http.Client? updateClient,
  http.Client? assistantClient,
  native.UpdateInstaller? apkInstaller,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  SharedPreferences.setMockInitialValues({
    if (initialSettings.isNotEmpty)
      'xy_car_app.settings': jsonEncode(initialSettings),
    SavedVehicles.storageKey: ?initialVehicleHistory,
  });
  FlutterSecureStorage.setMockInitialValues({});
  final modules = (await tester.runAsync(() async {
    final modules = await StationModules.start(
      updateClient: updateClient,
      assistantClient: assistantClient,
      apkInstaller: apkInstaller,
      vehicleDiscoveryClient: MockClient((request) async {
        expect(request.url.path, '/api/v1/vehicles');
        return http.Response(
          jsonEncode({'vehicles': listedVehicles?.call() ?? []}),
          200,
        );
      }),
      package: PackageInfo(
        appName: 'XY-CAR',
        packageName: 'xy_car_app',
        version: '1.0.1',
        buildNumber: '2',
      ),
    );
    if (kIsWeb) {
      await modules.gateway.clearLocalSession();
    } else {
      // Keep the platform vault and real HTTP outside the widget test clock.
      modules.gateway.selectSession(
        AccountSession(
          ServiceSession(
            AppJsonClient(
              modules.gateway.session.origin,
              applicationId: 'xy_car_app',
              client: MockClient(
                (request) async => throw StateError(
                  'Unexpected account request: ${request.url.path}',
                ),
              ),
            ),
            browser: false,
          ),
          nativeStore: null,
          preferences: SharedPreferences.getInstance,
        ),
      );
    }
    return modules;
  }))!;
  await tester.pumpWidget(
    XYCarApp(modules: modules, newVehicleTransport: newVehicleTransport),
  );
  await tester.pumpAndSettle();
  return modules;
}

final class _ApkReleaseFixture {
  final bytes = utf8.encode('XY-CAR APK verification fixture');
  late final digest = sha256.convert(bytes).toString();
  bool corrupt = false;
  int downloads = 0;

  http.Client client() => MockClient((request) async {
    const basePath = '/v1/apps/xy_car_app/releases';
    if (request.url.path == '$basePath/manifest') {
      expect(request.url.queryParameters['platform'], 'android');
      expect(request.url.queryParameters['channel'], 'stable');
      return http.Response(
        jsonEncode({
          'schemaVersion': 1,
          'appId': 'xy_car_app',
          'channel': 'stable',
          'versionName': '1.2.0',
          'buildNumber': 8,
          'releaseNotes': {
            'zh': ['更新测试。'],
          },
          'artifacts': [
            {
              'platform': 'android',
              'architecture': 'any',
              'path': '$digest.apk',
              'size': bytes.length,
              'sha256': digest,
              'mimeType': 'application/vnd.android.package-archive',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    expect(request.url.path, '$basePath/artifacts/$digest.apk');
    downloads++;
    final payload = List<int>.of(bytes);
    if (corrupt) payload[0] ^= 1;
    return http.Response.bytes(payload, 200);
  });
}

final class _ApkInstallerProbe implements native.UpdateInstaller {
  _ApkInstallerProbe(this.release);

  final _ApkReleaseFixture release;
  final finished = Completer<void>.sync();
  int handoffs = 0;
  bool permissionGranted = true;

  @override
  Future<native.UpdateInstallResult> install(
    native.DownloadedUpdateArtifact artifact,
  ) async {
    expect(await File(artifact.filePath).readAsBytes(), release.bytes);
    expect(artifact.sha256, release.digest);
    if (!permissionGranted) {
      return const native.UpdateInstallResult(
        status: native.UpdateInstallStatus.permissionRequired,
        message: 'test installation permission',
      );
    }
    handoffs++;
    finished.complete();
    return const native.UpdateInstallResult(
      status: native.UpdateInstallStatus.launched,
      message: 'test handoff',
    );
  }
}

Future<_ApkInstallerProbe> _mockApkInstaller(
  WidgetTester tester,
  _ApkReleaseFixture release,
) async {
  final directory = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('xy-car-update-test-'),
  ))!;
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(pathProvider, (call) async {
    expect(call.method, 'getApplicationSupportDirectory');
    return directory.path;
  });
  addTearDown(() async {
    messenger.setMockMethodCallHandler(pathProvider, null);
    await directory.delete(recursive: true);
  });
  return _ApkInstallerProbe(release);
}

Future<void> _runApkAction(
  WidgetTester tester,
  String label,
  Future<void> result,
) async {
  final button = tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, label),
  );
  await tester.runAsync(() async {
    button.onPressed!();
    await result.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
  });
  await tester.pumpAndSettle();
}

Map<String, Object?> _listedVehicle({
  String id = 'car',
  String? lanIp = '192.168.1.20',
  bool online = true,
}) => {
  'vehicle_id': id,
  'lan_ip': lanIp,
  'status': online ? 'online' : 'offline',
  'network_mode': 'sta_ap',
  'last_seen': 1732180000,
};

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openVehicleDialog(WidgetTester tester) =>
    tap(tester, find.text('车辆连接'));

Future<void> disconnectVehicle(WidgetTester tester) async {
  await openVehicleDialog(tester);
  await tap(tester, find.text('断开连接'));
  await tap(tester, find.text('关闭'));
}

class _ProbeTransport implements Transport {
  _ProbeTransport({this.openError, this.autoReply = false, this.whepUrl});

  final Object? openError;
  final bool autoReply;
  final String? whepUrl;
  final _frames = StreamController<String>(sync: true);
  Uri? endpoint;
  int openCount = 0;
  int closeCount = 0;
  int videoStarts = 0;
  int videoStops = 0;
  final videoLeaseRequests = <Map<String, dynamic>>[];
  CameraCaptureMode? cameraMode;
  int cameraSwitches = 0;
  int wifiRequests = 0;
  Object? wifiApplyPayload;
  Object? wifiConfirmPayload;
  Object? wifiIpv4Payload;
  late String _probeId;
  final _wifiRequestIds = <String, String>{};

  @override
  Future<void> open(Uri uri) async {
    endpoint = uri;
    openCount++;
    if (openError case final error?) throw error;
  }

  @override
  Stream<String> get stream => _frames.stream;

  @override
  void send(String data) {
    final probe = jsonDecode(data) as Map<String, dynamic>;
    expectSync(probe['v'], 1);
    if (probe['type'] == 'video.start') {
      videoStarts++;
      videoLeaseRequests.add(probe['payload'] as Map<String, dynamic>);
      if (whepUrl case final url?) {
        _frames.add(
          jsonEncode({
            'v': 1,
            'type': 'video.status',
            'id': probe['id'],
            'ok': true,
            'payload': {'whep_url': url},
          }),
        );
      }
      return;
    }
    if (probe['type'] == 'video.stop') {
      videoStops++;
      return;
    }
    if (probe['type'] == 'camera.mode.get' ||
        probe['type'] == 'camera.mode.set') {
      if (probe['type'] == 'camera.mode.set') {
        cameraSwitches++;
        cameraMode = CameraCaptureMode.fromId(
          (probe['payload'] as Map)['mode'],
        );
      }
      _frames.add(
        jsonEncode({
          'v': 1,
          'type': 'camera.mode.result',
          'id': probe['id'],
          'ok': cameraMode != null,
          'payload': {'mode': cameraMode?.id, 'phase': 'ready'},
        }),
      );
      return;
    }
    if (probe['type'] == 'drive.request' || probe['type'] == 'chassis.get') {
      expectSync(probe['vehicle_id'], isNotEmpty);
      _frames.add(
        jsonEncode({
          'v': 1,
          'type': probe['type'] == 'drive.request'
              ? 'drive.result'
              : 'chassis.result',
          'id': probe['id'],
          'ok': false,
          'error': 'mcu_unavailable',
        }),
      );
      return;
    }
    if (probe['type'] == 'wifi.request') {
      final command = probe['cmd'] as String;
      _wifiRequestIds[command] = probe['id'] as String;
      if (command == 'get') {
        wifiRequests++;
      } else if (command == 'save_sta_ipv4') {
        wifiIpv4Payload = probe['payload'];
      } else if (command == 'confirm') {
        wifiConfirmPayload = probe['payload'];
      } else {
        expectSync(probe['cmd'], 'apply');
        wifiApplyPayload = probe['payload'];
      }
      return;
    }
    expectSync(probe['type'], 'ping');
    _probeId = probe['id'] as String;
    if (autoReply) reply();
  }

  void reply({String vehicleId = 'car'}) {
    _frames.add(
      jsonEncode({
        'v': 1,
        'type': 'pong',
        'id': _probeId,
        'vehicle_id': vehicleId,
      }),
    );
  }

  void reportTemperature(double? value, {String vehicleId = 'car'}) {
    _frames.add(
      jsonEncode({
        'v': 1,
        'type': 'device.status',
        'vehicle_id': vehicleId,
        'payload': {'temperature_c': value},
      }),
    );
  }

  void reportFrame(String frame) => _frames.add(frame);

  void replyWifi({
    Map<String, Object?>? status,
    String? error,
    String command = 'get',
  }) {
    final id = _wifiRequestIds.remove(command);
    expectSync(
      id,
      isNotNull,
      reason: 'Expected pending Wi-Fi request: $command',
    );
    _frames.add(
      jsonEncode({
        'v': 1,
        'type': 'wifi.result',
        'id': id,
        'ok': error == null,
        'payload': ?status,
        'error': ?error,
      }),
    );
  }

  void drop() => _frames.close().ignore();

  @override
  Future<void> close() async {
    closeCount++;
    await _frames.close();
  }
}
