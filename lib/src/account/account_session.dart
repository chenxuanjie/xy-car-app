import 'dart:async';
import 'dart:convert';

import 'package:app_client/app_client.dart';
import 'package:app_ai_assistant_services/app_ai_assistant_services.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../network/service_config.dart';
import '../network/service_http_client.dart';

const accountOriginPreference = 'xy_car_app.account.service_origin';
const _storageTimeout = Duration(seconds: 5);

typedef AccountIdentity = ({String id, String? displayName});

final class AccountSession {
  AccountSession(
    this._session, {
    required this.nativeStore,
    required this.preferences,
  });

  factory AccountSession.connect(Uri origin) {
    final scope = base64Url.encode(utf8.encode(origin.origin));
    return AccountSession(
      ServiceSession(
        AppJsonClient(
          origin,
          applicationId: xyCarAppId,
          client: createServiceHttpClient(),
          baseUri: origin.resolve(kIsWeb ? '/api/' : '/'),
          requestTimeout: const Duration(seconds: 35),
        ),
        browser: kIsWeb,
      ),
      nativeStore: kIsWeb
          ? null
          : NativeSessionStore(key: 'xy_car_app.session.$scope'),
      preferences: SharedPreferences.getInstance,
    );
  }

  final ServiceSession _session;
  final RefreshSessionStore? nativeStore;
  final Future<SharedPreferences> Function() preferences;
  AuthorizedService? _authorized;
  String? _requestUser;
  bool _disposed = false;

  Uri get origin => _session.client.origin;
  Uri? get syncProxyEndpoint => _session.client.baseUri.path == '/api/'
      ? _session.client.baseUri.resolve('powersync/')
      : null;

  String get _signedOutKey =>
      'xy_car_app.signed_out.${_session.client.origin.origin}';
  String get _identityHintKey => 'xy_car_app.last_verified.${origin.origin}';

  String? cachedBrowserUserId(SharedPreferences store) =>
      _session.browser && store.getBool(_signedOutKey) != true
      ? store.getString(_identityHintKey)
      : null;

  Future<void> _rememberBrowserUser(SharedPreferences store, String? id) async {
    try {
      if (id != null) {
        await store.setString(_identityHintKey, id).timeout(_storageTimeout);
      } else if (store.containsKey(_identityHintKey)) {
        await store.remove(_identityHintKey).timeout(_storageTimeout);
      }
    } catch (_) {
      // A local display hint does not determine whether a session is valid.
    }
  }

  Future<SharedPreferences> _markBrowserSignedOut(bool value) async {
    final store = await preferences().timeout(_storageTimeout);
    if (!await store.setBool(_signedOutKey, value).timeout(_storageTimeout)) {
      throw const AppClientFailure('无法保存本地会话状态', code: 'storage');
    }
    if (value) await _rememberBrowserUser(store, null);
    return store;
  }

  Future<AccountIdentity?> restore() async {
    final token = await nativeStore?.read();
    final store = _session.browser
        ? await preferences().timeout(_storageTimeout)
        : null;
    if (store != null) {
      if (store.getBool(_signedOutKey) == true) return null;
    } else if (token == null) {
      return null;
    }
    try {
      final result = await _session.refresh(token);
      final account = _authorize(result, token);
      if (store != null) await _rememberBrowserUser(store, account.id);
      return account;
    } on AppClientFailure catch (error) {
      if (store != null && (error.status == 401 || error.status == 403)) {
        await _rememberBrowserUser(store, null);
      }
      if (error.status != 401) rethrow;
      _authorized = null;
      await nativeStore?.delete();
      return null;
    }
  }

  Future<AccountIdentity> signIn(
    String account,
    String password,
    String otp,
  ) async {
    final result = await _session.login(account, password, otp);
    final identity = _identity(result);
    final token = result['refresh_token'];
    if (!_session.browser && (token is! String || token.isEmpty)) {
      throw const AppClientFailure('登录服务未返回会话凭据', code: 'invalid_response');
    }
    SharedPreferences? browserStore;
    try {
      if (_session.browser) {
        browserStore = await _markBrowserSignedOut(false);
      } else {
        await nativeStore!.write(token as String);
      }
    } catch (_) {
      // A session that could not be saved must not leave an active login behind.
      await _revoke(token is String ? token : null);
      rethrow;
    }
    _authorize(result, token is String ? token : null, identity: identity);
    if (browserStore != null) {
      await _rememberBrowserUser(browserStore, identity.id);
    }
    return identity;
  }

  Future<bool> signOut() async {
    _forgetAuthorization();
    final token = await nativeStore?.read();
    await _clearStoredSession();
    return _revoke(token);
  }

  void cancelRequests() => _session.client.cancelRequests();

  Future<void> clearLocalSession() async {
    _forgetAuthorization();
    await _clearStoredSession();
  }

  void _forgetAuthorization() {
    _authorized = null;
    _requestUser = null;
    cancelRequests();
  }

  Future<void> _clearStoredSession() async {
    if (_session.browser) {
      await _markBrowserSignedOut(true);
    } else {
      await nativeStore!.delete();
    }
  }

  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    String? expectedUser,
  }) async {
    final authorized = await _authorization(expectedUser);
    return authorized.request(path, body: body, get: body == null);
  }

  AssistantAccountTransport assistantTransport({
    required String expectedUser,
    required http.Client transport,
    Uri? sourceEndpoint,
  }) {
    final appId = _session.client.applicationId ?? xyCarAppId;
    return AssistantAccountTransport(
      endpoint: _session.client.baseUri.resolve('v1/apps/$appId/ai/agent'),
      sourceEndpoint: sourceEndpoint,
      applicationId: appId,
      authorize: () => _authorization(expectedUser),
      client: transport,
      ownsClient: false,
    );
  }

  AssistantRemoteRuns assistantRuns({
    required String expectedUser,
    required http.Client transport,
  }) {
    final client = assistantTransport(
      expectedUser: expectedUser,
      transport: transport,
    );
    return AssistantRemoteRuns(client: client, endpoint: client.endpoint);
  }

  Future<http.StreamedResponse> runAssistant(
    http.Request input, {
    required String expectedUser,
    required http.Client transport,
  }) => assistantTransport(
    expectedUser: expectedUser,
    transport: transport,
    sourceEndpoint: input.url,
  ).send(input);

  Future<AuthorizedService> _authorization(String? expectedUser) async {
    if (_authorized == null || _authorized!.needsLogin) await restore();
    final authorized = _authorized;
    if (authorized == null || authorized.needsLogin) {
      throw const AppClientFailure('请先登录账号', status: 401);
    }
    if ((expectedUser != null && expectedUser != authorized.userId) ||
        (_requestUser != null && _requestUser != authorized.userId)) {
      throw const AppClientFailure('账号状态已变化，请重新登录', status: 401);
    }
    _requestUser = authorized.userId;
    return authorized;
  }

  AccountIdentity _authorize(
    Map<String, dynamic> result,
    String? refresh, {
    AccountIdentity? identity,
  }) {
    if (_disposed) {
      throw const AppClientFailure('账号状态已变化', code: 'cancelled');
    }
    final account = identity ?? _identity(result);
    final access = result['access_token'];
    late final AuthorizedService authorized;
    authorized = AuthorizedService(
      session: _session,
      userId: account.id,
      isCurrent: () => !_disposed && identical(_authorized, authorized),
      accessToken: access is String ? access : null,
      refreshToken: refresh,
    );
    _authorized = authorized;
    return account;
  }

  Future<bool> _revoke(String? token) async {
    try {
      await _session.logout(token);
      return true;
    } on AppClientFailure catch (error) {
      return error.status == 401;
    }
  }

  AccountIdentity _identity(Map<String, dynamic> value) {
    final id = value['user_id'];
    final name = value['display_name'];
    if (id is! String || id.isEmpty) {
      throw const AppClientFailure('登录服务未返回账号身份', code: 'invalid_response');
    }
    return (
      id: id,
      displayName: name is String && name.isNotEmpty ? name : null,
    );
  }

  void dispose() {
    _disposed = true;
    _authorized = null;
    _session.client.close();
  }
}
