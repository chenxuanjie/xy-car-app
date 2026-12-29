import 'dart:async';
import 'dart:convert';

import 'package:app_ai_assistant/app_ai_assistant.dart';
import 'package:app_client/app_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/account/account_session.dart';
import 'package:xy_car_app/src/ccy/data/store.dart';
import 'package:xy_car_app/src/station/station_assistant.dart';
import 'package:xy_car_app/src/station/station_vehicles.dart';
import 'package:xy_car_app/src/station/vehicle_discovery.dart';

void main() {
  for (final size in [const Size(420, 820), const Size(1280, 720)]) {
    testWidgets(
      'assistant submits the selected NAS model and restores history at ${size.width}px',
      (tester) async {
        final wide = size.width >= 980;
        final supportsOptions = wide;
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final preferences = (await tester.runAsync(() {
          SharedPreferences.setMockInitialValues({});
          return SharedPreferences.getInstance();
        }))!;
        final origin = Uri.https('account.test');
        final claims = base64Url.encode(
          utf8.encode(
            jsonEncode({
              'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
              'sub': 'alice',
              'app_id': 'xy_car_app',
            }),
          ),
        );
        final token = 'fixture.$claims.fixture';
        const base = '/api/v1/apps/xy_car_app';
        final requestPaths = <String>[];
        final session = AccountSession(
          ServiceSession(
            AppJsonClient(
              origin,
              baseUri: origin.resolve('/api/'),
              applicationId: 'xy_car_app',
              client: MockClient((request) async {
                requestPaths.add(request.url.path);
                return switch (request.url.path) {
                  '$base/auth/browser/bootstrap' => http.Response(
                    '{"csrf_token":"fixture"}',
                    200,
                  ),
                  '$base/auth/browser/restore' => http.Response(
                    jsonEncode({
                      'app_id': 'xy_car_app',
                      'user_id': 'alice',
                      'access_token': token,
                    }),
                    200,
                  ),
                  '$base/ai/agent/models' => http.Response(
                    jsonEncode({
                      'default_model': 'gpt-6.1-sol',
                      'data': [
                        {'id': 'gpt-6-sol'},
                      ],
                      if (supportsOptions)
                        'generation_options': {
                          'efforts': ['automatic', 'low', 'high'],
                          'tiers': ['default', 'fast'],
                        },
                    }),
                    200,
                  ),
                  _ => throw StateError(
                    'Unexpected API path: ${request.url.path}',
                  ),
                };
              }),
            ),
            browser: true,
          ),
          nativeStore: null,
          preferences: SharedPreferences.getInstance,
        );
        addTearDown(session.dispose);
        final store = Store(newTransport: () => throw StateError('No vehicle'));
        final directory = VehicleDirectory(
          origin,
          client: MockClient((_) async => http.Response('[]', 200)),
        );
        final vehicles = StationVehicles(
          directory: directory,
          link: store,
          saved: SavedVehicles(preferences),
          autoConnectOnStartup: false,
        );
        addTearDown(vehicles.dispose);
        addTearDown(store.dispose);
        addTearDown(directory.close);

        String? sentModel;
        Map? lastRun;
        String? currentUser;
        var settingsRequested = false;
        StationAssistant createAssistant() => StationAssistant(
          useAccountService: true,
          historyPreferences: preferences,
          readAccount: () => currentUser == null
              ? null
              : (session: session, userId: currentUser),
          transport: MockClient.streaming((request, body) async {
            if (request.method == 'GET') {
              expect(request.url.path, startsWith('$base/ai/agent/'));
              return http.StreamedResponse(const Stream.empty(), 404);
            }
            expect(request.url.path, '$base/ai/agent');
            expect(request.headers['Authorization'], 'Bearer $token');
            final run = jsonDecode(await body.bytesToString()) as Map;
            lastRun = run;
            sentModel = (run['forwardedProps'] as Map)['model'] as String?;
            final scope = {'runId': run['runId'], 'threadId': run['threadId']};
            final replyId = '${run['runId']}-reply';
            final events = [
              {'type': 'RUN_STARTED', ...scope},
              {
                'type': 'TEXT_MESSAGE_START',
                'messageId': replyId,
                'role': 'assistant',
              },
              {
                'type': 'TEXT_MESSAGE_CONTENT',
                'messageId': replyId,
                'delta': '连接诊断结果',
              },
              {'type': 'TEXT_MESSAGE_END', 'messageId': replyId},
              {'type': 'RUN_FINISHED', ...scope},
            ];
            return http.StreamedResponse(
              Stream.fromIterable(
                events.map(
                  (event) => utf8.encode('data: ${jsonEncode(event)}\n\n'),
                ),
              ),
              200,
              headers: {'content-type': 'text/event-stream'},
            );
          }),
        );
        final assistant = createAssistant();
        addTearDown(assistant.close);
        final hostTheme = ThemeData.dark();
        late BuildContext routeContext;
        Future<void> showAssistant(StationAssistant instance) =>
            tester.pumpWidget(
              MaterialApp(
                theme: hostTheme,
                locale: const Locale('zh'),
                supportedLocales: const [Locale('zh'), Locale('en')],
                localizationsDelegates: const [
                  ...GlobalMaterialLocalizations.delegates,
                  AssistantLocalizations.delegate,
                ],
                home: Builder(
                  builder: (context) {
                    routeContext = context;
                    return instance.buildTab(
                      onConfigureModels: (_) => settingsRequested = true,
                    );
                  },
                ),
              ),
            );
        await showAssistant(assistant);
        if (wide) {
          unawaited(
            assistant.open(
              routeContext,
              onConfigureModels: (_) => settingsRequested = true,
            ),
          );
          await tester.pumpAndSettle();
        } else {
          await tester.runAsync(assistant.loadModels);
        }
        const modelsPath = '$base/ai/agent/models';
        expect(requestPaths, isNot(contains(modelsPath)));

        final modelPicker = find.byKey(
          const ValueKey('desktop-model-selector'),
        );
        final draft = find.byKey(const ValueKey('assistant-draft'));
        if (!wide) {
          await tester.tap(draft);
          await tester.pumpAndSettle();
        }
        await tester.tap(modelPicker);
        await tester.pumpAndSettle();
        expect(find.text('暂无可用模型'), findsOneWidget);
        final restoredAccount = await tester.runAsync(session.restore);
        expect(restoredAccount?.id, 'alice');
        currentUser = 'alice';
        assistant.reset();
        await tester.pumpAndSettle();
        expect(requestPaths.where((path) => path == modelsPath), hasLength(1));
        expect(
          find.byKey(const ValueKey('assistant-model-gpt-6.1-sol')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        if (wide) {
          Navigator.of(routeContext).pop();
          await tester.pumpAndSettle();
        }

        AssistantWorkspace workspace() =>
            tester.widget<AssistantPage>(find.byType(AssistantPage)).workspace!;
        final page = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(
          page.backgroundColor,
          wide ? const Color(0xFF101110) : const Color(0xFF14120F),
        );
        expect(find.text('排查连接'), findsOneWidget);
        expect(find.text('理解日志'), findsOneWidget);
        expect(find.text('使用步骤'), findsOneWidget);
        expect(find.text('会话已保存在本机，正在等待 NAS 同步。'), findsNothing);
        expect(
          find.byKey(const ValueKey('assistant-account-sync-status')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('assistant-context-button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('问法与上下文'), findsOneWidget);
        expect(find.text('使用默认回答设置'), findsNothing);
        await tester.tapAt(const Offset(8, 110));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('assistant-context-menu')),
          findsNothing,
        );

        final sidebar = find.byKey(const ValueKey('assistant-history-sidebar'));
        final composer = find.byKey(
          ValueKey(wide ? 'desktop-composer-box' : 'assistant-composer-box'),
        );
        final history = find.byKey(
          const ValueKey('assistant-conversations-trigger'),
        );
        final historySearch = find.byKey(
          const ValueKey('assistant-history-search'),
        );
        expect(composer, findsOneWidget);
        expect(sidebar, wide ? findsOneWidget : findsNothing);
        if (!wide) {
          await tester.tap(history);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('assistant-conversation-drawer')),
            findsOneWidget,
          );
        }
        expect(historySearch, findsNothing);
        if (wide) {
          final filter = find.byKey(
            const ValueKey('desktop-conversation-search-toggle'),
          );
          await tester.tap(filter);
          await tester.pumpAndSettle();
          expect(historySearch, findsOneWidget);
          await tester.tap(filter);
          await tester.pumpAndSettle();
        }
        if (!wide) {
          await tester.tap(find.byTooltip('收起会话列表'));
          await tester.pumpAndSettle();
        }
        await tester.enterText(draft, '检查连接');
        await tester.pumpAndSettle();
        await tester.tap(modelPicker);
        await tester.pumpAndSettle();
        expect(find.text('NAS 默认模型'), findsNothing);
        expect(find.text('模型与推理'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('assistant-model-gpt-6.1-sol')),
          findsOneWidget,
        );
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(find.text('推理强度'), findsOneWidget);
        expect(find.text('服务等级'), findsOneWidget);
        expect(find.text('自动'), findsNothing);
        expect(find.text('低'), findsOneWidget);
        expect(find.text('标准'), findsOneWidget);
        final low = find.byKey(const ValueKey('assistant-setting-推理强度-low'));
        final standard = find.byKey(
          const ValueKey('assistant-setting-服务等级-default'),
        );
        expect(
          tester.widget<InkWell>(low).onTap,
          supportsOptions ? isNotNull : isNull,
        );
        expect(
          tester.widget<ChoiceChip>(standard).onSelected,
          supportsOptions ? isNotNull : isNull,
        );
        await tester.tap(find.byTooltip('管理 AI 服务'));
        await tester.pumpAndSettle();
        expect(settingsRequested, isTrue);
        await tester.tap(modelPicker);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('assistant-model-gpt-6-sol')),
        );
        await tester.pumpAndSettle();
        if (supportsOptions) {
          await tester.tap(find.text('高').last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('快速').last);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('发送'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(sentModel, 'gpt-6-sol');
        final props = lastRun!['forwardedProps'] as Map;
        expect(props.containsKey('diagnostics'), isFalse);
        expect(props.containsKey('topic'), isFalse);
        expect(props['effort'], supportsOptions ? 'high' : null);
        expect(props['tier'], supportsOptions ? 'fast' : null);
        final thread = workspace().current.state.threadId;
        final state = workspace().current.state;
        expect(
          state.phase,
          AssistantPhase.ready,
          reason:
              '${state.failure}: ${state.messages.map((message) => message.text).toList()}',
        );
        final saved = workspace().current.savedThread!;
        expect(saved.messages.map((message) => message.text), [
          '检查连接',
          '连接诊断结果',
        ]);

        unawaited(assistant.open(routeContext));
        await tester.pumpAndSettle();
        expect(composer, findsOneWidget);
        expect(sidebar, wide ? findsOneWidget : findsNothing);
        expect(workspace().current.state.threadId, thread);
        Navigator.of(routeContext).pop();
        await tester.pumpAndSettle();
        expect(workspace().current.state.threadId, thread);

        currentUser = 'bob';
        assistant.reset();
        await tester.pumpAndSettle();
        expect(workspace().history, isEmpty);
        // Bob has no matching session. His catalog must not expose Alice's model.
        expect(assistant.settingsSummary(routeContext), '默认AI服务');
        currentUser = null;
        assistant.reset();
        await tester.pumpAndSettle();
        expect(workspace().history, isEmpty);
        expect(assistant.settingsSummary(routeContext), '默认AI服务');
        currentUser = 'alice';
        assistant.reset();
        await tester.pumpAndSettle();
        expect(assistant.settingsSummary(routeContext), '默认AI服务 · gpt-6-sol');
        expect(workspace().current.state.threadId, thread);
        expect(
          workspace().current.state.messages.last.timestamp,
          saved.messages.last.timestamp,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(assistant.close);
        await tester.runAsync(preferences.reload);
        final restarted = createAssistant();
        addTearDown(restarted.close);
        await showAssistant(restarted);
        expect(workspace().current.state.threadId, thread);
        await tester.enterText(draft, '继续诊断');
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('发送'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(lastRun!['threadId'], thread);
        expect(sentModel, 'gpt-6-sol');

        expect(
          (lastRun!['messages'] as List).map((message) => message['content']),
          ['检查连接', '连接诊断结果', '继续诊断'],
        );
        final restoredWorkspace = workspace();
        restoredWorkspace.create();
        expect(restoredWorkspace.current.state.messages, isEmpty);
        restoredWorkspace.delete(restoredWorkspace.history.single);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(restarted.close);
        await tester.runAsync(preferences.reload);
        final afterDelete = createAssistant();
        addTearDown(afterDelete.close);
        await showAssistant(afterDelete);
        expect(workspace().history, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(afterDelete.close);
      },
      variant: const TargetPlatformVariant({TargetPlatform.windows}),
    );
  }
}
