import 'dart:convert';

import 'package:app_ai_assistant/ai_service.dart';
import 'package:app_ai_assistant_services/app_ai_assistant_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/station/custom_ai_service.dart';

void main() {
  const alice = (origin: 'https://one.invalid', userId: 'alice');
  const bob = (origin: 'https://one.invalid', userId: 'bob');
  const other = (origin: 'https://two.invalid', userId: 'alice');
  const preferred = (
    model: 'vendor/future:1',
    reasoningEffort: AiReasoningEffort.high,
    responseSpeed: AiResponseSpeed.fast,
  );
  test(
    'preferences survive restart and stay isolated by server and user',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await SharedPreferences.getInstance();
      final store = StationAiPreferenceStore(storage);
      final controller = AccountAiPreferenceController(store);
      addTearDown(controller.dispose);
      await controller.activate(alice);
      await controller.save(preferred);
      await controller.activate(bob);
      expect(controller.value, defaultAccountAiPreferences);
      await controller.save((
        model: 'bob-model',
        reasoningEffort: AiReasoningEffort.low,
        responseSpeed: AiResponseSpeed.standard,
      ));
      await controller.activate(other);
      expect(controller.value, defaultAccountAiPreferences);
      await controller.activate(null);
      expect(controller.value, defaultAccountAiPreferences);
      await storage.reload();
      final restored = StationAiPreferenceStore(storage);
      expect(await restored.read(alice), preferred);
      expect((await restored.read(bob))?.model, 'bob-model');
      expect(await restored.read(other), isNull);
      for (final key in storage.getKeys()) {
        final payload = jsonDecode(storage.getString(key)!) as Map;
        expect(payload.containsKey('apiKey'), isFalse);
        expect(payload.containsKey('baseUrl'), isFalse);
      }
    },
  );

  test(
    'legacy unscoped account choice keeps custom presets without reassigning model',
    () async {
      const legacy = {
        'provider': 'builtin:loomex',
        'name': 'Loomex',
        'url': 'https://legacy.invalid',
        'key': 'secret',
        'model': 'from-unknown-account',
        'effort': 'high',
        'tier': 'fast',
      };
      SharedPreferences.setMockInitialValues({
        'xy_car_app.assistant.custom_service': jsonEncode({
          'active': legacy,
          'presets': [
            legacy,
            {...legacy, 'provider': 'custom:demo', 'name': 'Demo'},
          ],
        }),
      });
      final storage = await SharedPreferences.getInstance();
      final prefs = await AiServicePreferences.restore(webStorage: storage);
      expect(prefs.active, defaultAccountAiService);
      expect(prefs.presets.single.name, 'Demo');
      expect(prefs.presets.single.apiKey, isEmpty);
      await prefs.save(webStorage: storage);
      final saved = storage.getString('xy_car_app.assistant.custom_service')!;
      expect(saved, isNot(contains('secret')));
      expect(await StationAiPreferenceStore(storage).read(alice), isNull);
    },
  );

  test('a broken preference has no effect on other accounts', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await SharedPreferences.getInstance();
    final store = StationAiPreferenceStore(storage);
    await store.write(alice, preferred);
    await storage.setString(storage.getKeys().single, '{');
    await store.write(bob, preferred);
    expect(await store.read(alice), isNull);
    expect(await store.read(bob), preferred);
  });
}
