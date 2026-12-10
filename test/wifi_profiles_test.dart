import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/station/wifi_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Wi-Fi profiles and remembered passwords belong to one scope', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final profiles = WifiProfiles(preferences);
    const profile = (mode: 'sta_ap', sta: 'router-a', ap: 'car-a');
    const other = (mode: 'ap', sta: '', ap: 'car-b');

    await profiles.save(
      'service',
      'alice',
      'car',
      profile,
      rememberPasswords: true,
      staPassword: 'test-router-pass',
      apPassword: 'test-hotspot-pass',
    );
    await profiles.save(
      'service',
      'bob',
      'car',
      other,
      rememberPasswords: false,
      staPassword: '',
      apPassword: '',
    );

    expect(profiles.read('service', 'alice', 'car'), profile);
    expect(profiles.read('service', 'bob', 'car'), other);
    expect(profiles.read('other-service', 'alice', 'car'), isNull);
    expect(profiles.read('service', 'alice', 'car-2'), isNull);
    expect(await profiles.passwords('service', 'bob', 'car'), (
      sta: '',
      ap: '',
    ));
    if (WifiProfiles.canRememberPasswords) {
      expect(await profiles.passwords('service', 'alice', 'car'), (
        sta: 'test-router-pass',
        ap: 'test-hotspot-pass',
      ));
    }
    expect(
      preferences.getKeys().map(preferences.getString).join(),
      isNot(contains('test-router-pass')),
    );
  });

  const original = (mode: 'sta_ap', sta: 'home', ap: 'car');
  const changed = (mode: 'sta_ap', sta: 'workshop', ap: 'car');
  const oldPasswords = (sta: 'old-router-pass', ap: 'old-hotspot-pass');
  final key =
      'station.wifi.${base64UrlEncode(utf8.encode(jsonEncode(['service', 'alice', 'car'])))}';

  late _Preferences preferences;
  late _SecureStorage secrets;
  late WifiProfiles profiles;
  setUp(() {
    preferences = _Preferences({
      key: jsonEncode({
        'mode': original.mode,
        'sta': original.sta,
        'ap': original.ap,
      }),
    });
    FlutterSecureStorage.setMockInitialValues({
      '$key.sta': oldPasswords.sta,
      '$key.ap': oldPasswords.ap,
    });
    secrets = _SecureStorage();
    profiles = WifiProfiles(preferences, secrets: secrets);
  });

  Future<void> saveChange({bool remember = true}) => profiles.save(
    'service',
    'alice',
    'car',
    changed,
    rememberPasswords: remember,
    staPassword: 'new-router-pass',
    apPassword: '',
  );

  test(
    'a credential write failure keeps the original profile and passwords',
    () async {
      secrets.failWrite = true;
      await expectLater(saveChange(), throwsStateError);
      expect(profiles.read('service', 'alice', 'car'), original);
      expect(await profiles.passwords('service', 'alice', 'car'), oldPasswords);
      expect(await secrets.readAll(), {
        '$key.sta': oldPasswords.sta,
        '$key.ap': oldPasswords.ap,
      });
    },
    skip: !WifiProfiles.canRememberPasswords,
  );

  test(
    'metadata failures keep the old profile and its credentials',
    () async {
      for (final writeReachedDisk in [false, true]) {
        if (writeReachedDisk) {
          preferences.throwAfterWrite = true;
        } else {
          preferences.rejectWrite = true;
        }
        await expectLater(saveChange(), throwsStateError);
        expect(profiles.read('service', 'alice', 'car'), original);
        expect(
          await profiles.passwords('service', 'alice', 'car'),
          oldPasswords,
        );
        final reopened = WifiProfiles(
          _Preferences(preferences.disk),
          secrets: secrets,
        );
        expect(reopened.read('service', 'alice', 'car'), original);
        expect(
          await reopened.passwords('service', 'alice', 'car'),
          oldPasswords,
        );
        expect((await secrets.readAll()).length, 2);
      }
    },
    skip: !WifiProfiles.canRememberPasswords,
  );

  test(
    'saves are serialized and migrate legacy passwords at commit',
    () async {
      final releaseWrite = Completer<void>();
      preferences.beforeWrite = () => releaseWrite.future;
      final first = saveChange();
      await preferences.writeStarted.future;
      expect(profiles.read('service', 'alice', 'car'), original);
      final obsoleteRead = expectLater(
        profiles.passwords(
          'service',
          'alice',
          'car',
          expectedProfile: original,
        ),
        throwsStateError,
      );
      final passwords = profiles.passwords('service', 'alice', 'car');
      final second = saveChange(remember: false);

      releaseWrite.complete();
      await first;
      await obsoleteRead;
      expect(await passwords, (sta: 'new-router-pass', ap: oldPasswords.ap));
      await second;
      expect(profiles.read('service', 'alice', 'car'), changed);
      expect(await profiles.passwords('service', 'alice', 'car'), (
        sta: '',
        ap: '',
      ));
      expect(await secrets.readAll(), isEmpty);
    },
    skip: !WifiProfiles.canRememberPasswords,
  );
}

class _Preferences implements SharedPreferences {
  _Preferences(Map<String, Object> values)
    : disk = Map.of(values),
      _cache = Map.of(values);

  final Map<String, Object> disk;
  final Map<String, Object> _cache;
  final writeStarted = Completer<void>();
  Future<void> Function()? beforeWrite;
  bool rejectWrite = false;
  bool throwAfterWrite = false;

  @override
  Object? get(String key) => _cache[key];

  @override
  Future<bool> setString(String key, String value) async {
    _cache[key] = value;
    if (!writeStarted.isCompleted) writeStarted.complete();
    await beforeWrite?.call();
    if (rejectWrite) {
      rejectWrite = false;
      return false;
    }
    disk[key] = value;
    if (throwAfterWrite) {
      throwAfterWrite = false;
      throw StateError('simulated interrupted write');
    }
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _cache.remove(key);
    disk.remove(key);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SecureStorage extends FlutterSecureStorage {
  bool failWrite = false;

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await super.write(key: key, value: value);
    if (failWrite) throw StateError('simulated credential write failure');
  }
}
