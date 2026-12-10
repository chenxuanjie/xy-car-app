import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef WifiProfile = ({String mode, String sta, String ap});
typedef _Passwords = ({String sta, String ap});
typedef _SavedProfile = ({WifiProfile profile, String? passwordVersion});

final class WifiProfiles {
  WifiProfiles(
    this._preferences, {
    FlutterSecureStorage secrets = const FlutterSecureStorage(),
  }) : _secrets = secrets;

  final SharedPreferences _preferences;
  final FlutterSecureStorage _secrets;
  static const canRememberPasswords = !kIsWeb;
  static const _legacyVersion = '';
  static const _emptyPasswords = (sta: '', ap: '');
  static final _random = Random.secure();

  Future<void> _storageQueue = Future<void>.value();
  // SharedPreferences exposes optimistic values while a platform write is pending.
  final _committedOverrides = <String, String?>{};

  String _key(String service, String account, String vehicle) =>
      'station.wifi.${base64UrlEncode(utf8.encode(jsonEncode([service, account, vehicle])))}';

  WifiProfile? read(String service, String account, String vehicle) =>
      _decode(_value(_key(service, account, vehicle)))?.profile;

  String? _value(String key) {
    if (_committedOverrides.containsKey(key)) return _committedOverrides[key];
    final value = _preferences.get(key);
    return value is String ? value : null;
  }

  _SavedProfile? _decode(String? saved) {
    if (saved == null) return null;
    try {
      final data = jsonDecode(saved);
      if (data case {
        'mode': final String mode,
        'sta': final String sta,
        'ap': final String ap,
      } when const {'sta', 'ap', 'sta_ap'}.contains(mode)) {
        final version = data['password_version'];
        return (
          profile: (mode: mode, sta: sta, ap: ap),
          passwordVersion: !data.containsKey('password_version')
              ? _legacyVersion
              : version is String && version.isNotEmpty
              ? version
              : null,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> save(
    String service,
    String account,
    String vehicle,
    WifiProfile profile, {
    required bool rememberPasswords,
    required String staPassword,
    required String apPassword,
  }) => _serialize(() async {
    final key = _key(service, account, vehicle);
    final previousValue = _value(key);
    final previous = _decode(previousValue);
    String? version;
    if (canRememberPasswords && rememberPasswords) {
      final keepSta =
          staPassword.isEmpty && previous?.profile.sta == profile.sta;
      final keepAp = apPassword.isEmpty && previous?.profile.ap == profile.ap;
      final old = keepSta || keepAp
          ? await _readPasswords(key, previous?.passwordVersion)
          : _emptyPasswords;
      final sta = keepSta ? old.sta : staPassword;
      final ap = keepAp ? old.ap : apPassword;
      if (sta.isNotEmpty || ap.isNotEmpty) {
        version = base64UrlEncode(
          List.generate(16, (_) => _random.nextInt(256)),
        );
        try {
          await _secrets.write(
            key: _secretKey(key, version),
            value: jsonEncode({'sta': sta, 'ap': ap}),
          );
        } catch (_) {
          await _deleteSecret(_secretKey(key, version));
          rethrow;
        }
      }
    }

    _committedOverrides[key] = previousValue;
    try {
      if (!await _preferences.setString(
        key,
        jsonEncode({
          'mode': profile.mode,
          'sta': profile.sta,
          'ap': profile.ap,
          'password_version': version,
        }),
      )) {
        throw StateError('wifi_profile_save_failed');
      }
    } catch (_) {
      if (await _restoreMetadata(key, previousValue)) {
        _committedOverrides.remove(key);
        if (version != null) await _deleteSecret(_secretKey(key, version));
      }
      rethrow;
    }
    _committedOverrides.remove(key);

    if (!canRememberPasswords) return;
    final oldVersion = previous?.passwordVersion;
    if (oldVersion == _legacyVersion) {
      await _deleteSecret('$key.sta');
      await _deleteSecret('$key.ap');
    } else if (oldVersion != null) {
      await _deleteSecret(_secretKey(key, oldVersion));
    }
  });

  Future<({String sta, String ap})> passwords(
    String service,
    String account,
    String vehicle, {
    WifiProfile? expectedProfile,
  }) => _serialize(() async {
    if (!canRememberPasswords) return _emptyPasswords;
    final key = _key(service, account, vehicle);
    final saved = _decode(_value(key));
    if (expectedProfile != null && expectedProfile != saved?.profile) {
      throw StateError('wifi_profile_changed');
    }
    return _readPasswords(key, saved?.passwordVersion);
  });

  Future<_Passwords> _readPasswords(String key, String? version) async {
    if (version == null) return _emptyPasswords;
    if (version == _legacyVersion) {
      return (
        sta: await _secrets.read(key: '$key.sta') ?? '',
        ap: await _secrets.read(key: '$key.ap') ?? '',
      );
    }
    final value = await _secrets.read(key: _secretKey(key, version));
    if (value == null) return _emptyPasswords;
    if (jsonDecode(value) case {
      'sta': final String sta,
      'ap': final String ap,
    }) {
      return (sta: sta, ap: ap);
    }
    throw const FormatException('invalid Wi-Fi passwords');
  }

  String _secretKey(String key, String version) => '$key.passwords.$version';

  Future<bool> _restoreMetadata(String key, String? value) async {
    try {
      // A failed write may still leave its value in the preferences cache.
      return value == null
          ? await _preferences.remove(key)
          : await _preferences.setString(key, value);
    } catch (_) {
      // Keep both credential versions when the persisted pointer is uncertain.
      return false;
    }
  }

  Future<void> _deleteSecret(String key) async {
    try {
      await _secrets.delete(key: key);
    } catch (_) {
      // Cleanup cannot change which credentials the committed profile reads.
    }
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _storageQueue.then((_) => action());
    _storageQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}
