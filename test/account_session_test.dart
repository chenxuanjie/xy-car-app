import 'dart:convert';

import 'package:app_client/app_client.dart';
import 'package:app_identity/logic.dart';
import 'package:xy_car_app/src/account/identity_gateway.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/account/account_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final origin = Uri.parse('https://xy-car.test');

  test(
    'offline board never accepts credentials or restores a preview user',
    () async {
      SharedPreferences.setMockInitialValues({
        'xy_car_app.preview.browser': true,
      });
      final gateway = StationIdentityGateway(
        null,
        await SharedPreferences.getInstance(),
      );
      addTearDown(gateway.dispose);
      expect(gateway.cachedUser, isNull);
      expect(await gateway.verifyCurrentUser(), isNull);
      await expectLater(
        gateway.signIn(account: 'fixture', password: 'fixture'),
        throwsA(isA<IdentityFailure>()),
      );
      await gateway.clearLocalSession();
    },
  );

  for (final browser in [true, false]) {
    test(
      'assistant uses the verified account API with browser=$browser',
      () async {
        SharedPreferences.setMockInitialValues({});
        final claims = base64Url
            .encode(
              utf8.encode(
                jsonEncode({
                  'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
                  'sub': 'alice',
                  'app_id': 'xy_car_app',
                }),
              ),
            )
            .replaceAll('=', '');
        final token = 'fixture.$claims.fixture';
        final session = AccountSession(
          ServiceSession(
            AppJsonClient(
              origin,
              baseUri: origin.resolve(browser ? '/api/' : '/'),
              applicationId: 'xy_car_app',
              client: MockClient((request) async {
                if (request.url.path.endsWith('/bootstrap')) {
                  return http.Response('{"csrf_token":"fixture"}', 200);
                }
                return http.Response(
                  jsonEncode({
                    'app_id': 'xy_car_app',
                    'user_id': 'alice',
                    'access_token': token,
                  }),
                  200,
                );
              }),
            ),
            browser: browser,
          ),
          nativeStore: browser
              ? null
              : (_MemorySession()..value = 'native-fixture'),
          preferences: SharedPreferences.getInstance,
        );
        addTearDown(session.dispose);
        final endpoint = origin.resolve(
          '${browser ? '/api' : ''}/v1/apps/xy_car_app/ai/agent',
        );
        var forwarded = 0;
        final transport = MockClient.streaming((request, body) async {
          forwarded++;
          expect(request.url, endpoint);
          expect(request.followRedirects, isFalse);
          expect(request.headers['Authorization'], 'Bearer $token');
          expect(request.headers['X-App-ID'], 'xy_car_app');
          final payload = jsonDecode(await body.bytesToString()) as Map;
          expect(payload['messages'], hasLength(21));
          expect((payload['messages'] as List).first['content'], '0');
          expect((payload['messages'] as List).last['content'], '20');
          return http.StreamedResponse(
            Stream.value(utf8.encode('data: {"type":"RUN_FINISHED"}\n\n')),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });
        addTearDown(transport.close);
        final run = http.Request('POST', Uri.https('unused.test', '/'))
          ..body = jsonEncode({
            'messages': [
              for (var index = 0; index <= 20; index++) {'content': '$index'},
            ],
          });
        await expectLater(
          session.runAssistant(run, expectedUser: 'bob', transport: transport),
          throwsA(isA<AppClientFailure>()),
        );
        expect(forwarded, 0);
        final response = await session.runAssistant(
          run,
          expectedUser: 'alice',
          transport: transport,
        );
        expect(await response.stream.bytesToString(), contains('RUN_FINISHED'));
        expect(forwarded, 1);
      },
    );
  }

  test(
    'station requests attach the scoped access token and pin the account',
    () async {
      SharedPreferences.setMockInitialValues({});
      var user = 'alice';
      var stationCalls = 0;
      final api = AppJsonClient(
        origin,
        baseUri: origin.resolve('/api/'),
        applicationId: 'xy_car_app',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/bootstrap')) {
            return http.Response(
              '{"csrf_token":"fixture","authenticated":true}',
              200,
            );
          }
          final claims = base64Url
              .encode(
                utf8.encode(
                  jsonEncode({
                    'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300,
                    'sub': user,
                    'app_id': 'xy_car_app',
                  }),
                ),
              )
              .replaceAll('=', '');
          final access = 'fixture.$claims.fixture';
          if (request.url.path.endsWith('/restore')) {
            return http.Response(
              jsonEncode({
                'app_id': 'xy_car_app',
                'user_id': user,
                'access_token': access,
              }),
              200,
            );
          }
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/apps/xy_car_app/station/mission');
          expect(request.url.queryParameters['name'], '测试 & A');
          expect(request.headers['Authorization'], 'Bearer $access');
          stationCalls++;
          return http.Response('{"detail":"session_rejected"}', 401);
        }),
      );
      final account = AccountSession(
        ServiceSession(api, browser: true),
        nativeStore: null,
        preferences: SharedPreferences.getInstance,
      );
      addTearDown(account.dispose);
      final path = Uri(
        path: '/v1/station/mission',
        queryParameters: {'name': '测试 & A'},
      ).toString();
      await expectLater(
        account.request(path),
        throwsA(isA<AppClientFailure>()),
      );
      user = 'bob';
      await expectLater(
        account.request(path),
        throwsA(isA<AppClientFailure>()),
      );
      expect(stationCalls, 1);
    },
  );

  test('native session stores only the scoped refresh credential', () async {
    final store = _MemorySession();
    final requests = <String>[];
    final api = AppJsonClient(
      origin,
      applicationId: 'xy_car_app',
      client: MockClient((request) async {
        requests.add(request.url.path);
        final data = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/login')) {
          expect(data['account'], 'sample');
          expect(data['otp'], '123456');
          return http.Response(
            '{"app_id":"xy_car_app","user_id":"99","display_name":"Fixture","refresh_token":"opaque"}',
            200,
          );
        }
        expect(data, {'refresh_token': 'opaque'});
        return http.Response('{"app_id":"xy_car_app","user_id":"99"}', 200);
      }),
    );
    final account = AccountSession(
      ServiceSession(api, browser: false),
      nativeStore: store,
      preferences: SharedPreferences.getInstance,
    );
    addTearDown(account.dispose);

    expect(await account.restore(), isNull);
    expect(
      (await account.signIn('sample', 'fixture', '123456')).displayName,
      'Fixture',
    );
    expect(store.value, 'opaque');
    expect((await account.restore())?.id, '99');
    expect(await account.signOut(), isTrue);
    expect(store.value, isNull);
    expect(requests, [
      '/v1/apps/xy_car_app/auth/login',
      '/v1/apps/xy_car_app/auth/refresh',
      '/v1/apps/xy_car_app/auth/logout',
    ]);
  });

  test(
    'Web uses CSRF and remembers a local logout during a service outage',
    () async {
      SharedPreferences.setMockInitialValues({});
      final requests = <String>[];
      final api = AppJsonClient(
        origin,
        baseUri: origin.resolve('/api/'),
        applicationId: 'xy_car_app',
        client: MockClient((request) async {
          requests.add(request.url.path);
          if (request.url.path.endsWith('/bootstrap')) {
            return http.Response(
              '{"csrf_token":"csrf-fixture","authenticated":false}',
              200,
            );
          }
          expect(request.headers['X-CSRF-Token'], 'csrf-fixture');
          if (request.url.path.endsWith('/logout')) {
            return http.Response('{"detail":"unavailable"}', 503);
          }
          return http.Response('{"app_id":"xy_car_app","user_id":"99"}', 200);
        }),
      );
      final account = AccountSession(
        ServiceSession(api, browser: true),
        nativeStore: null,
        preferences: SharedPreferences.getInstance,
      );
      addTearDown(account.dispose);

      expect((await account.signIn('sample', 'fixture', '')).id, '99');
      expect(await account.signOut(), isFalse);
      expect(await account.restore(), isNull);
      expect(requests, [
        '/api/v1/apps/xy_car_app/auth/browser/bootstrap',
        '/api/v1/apps/xy_car_app/auth/browser/login',
        '/api/v1/apps/xy_car_app/auth/browser/logout',
      ]);
    },
  );
}

class _MemorySession implements RefreshSessionStore {
  String? value;

  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> delete() async => value = null;
}
