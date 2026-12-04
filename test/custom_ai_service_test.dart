import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:xy_car_app/src/station/custom_ai_service.dart';

void main() {
  test('custom AI requires an HTTPS base address and a model and key', () {
    for (final address in [
      'http://provider.test/v1',
      'https://user@provider.test/v1',
      'https://provider.test/v1?token=unsafe',
      'https://provider.test/v1/chat/completions/',
    ]) {
      expect(CustomAiService.fromFields(address, 'fixture', 'model'), isNull);
    }
    expect(
      CustomAiService.fromFields('https://provider.test/v1', ' ', 'model'),
      isNull,
    );
    expect(
      CustomAiService.parseBaseUrl(' https://provider.test/v1/ '),
      Uri.https('provider.test', '/v1'),
    );
  });

  test(
    'custom provider uses only the entered credential and streams to AG-UI',
    () async {
      final client = MockClient.streaming((request, body) async {
        expect(request.url, Uri.https('provider.test', '/v1/chat/completions'));
        expect(request.headers['Authorization'], 'Bearer fixture-key');
        expect(request.followRedirects, isFalse);
        expect(request.headers['X-App-ID'], isNull);
        final input = jsonDecode(await body.bytesToString()) as Map;
        expect(input['model'], 'fixture-model');
        expect(input['stream'], isTrue);
        expect(input['reasoning_effort'], 'high');
        expect(input['service_tier'], 'fast');
        final messages = input['messages'] as List;
        expect(messages.last['content'], 'Why is the vehicle offline?');
        expect(messages.first['content'], contains('general AI assistant'));
        expect(jsonEncode(messages), isNot(contains('disconnected')));
        final chunk = jsonEncode({
          'id': 'fixture',
          'model': 'fixture-model',
          'object': 'chat.completion.chunk',
          'created': 1,
          'choices': [
            {
              'index': 0,
              'delta': {'content': 'Check the link.'},
              'finish_reason': 'stop',
            },
          ],
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode('data: $chunk\n\n')),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final transport = CustomAiTransport(client);
      addTearDown(client.close);
      addTearDown(transport.close);
      final run = http.Request('POST', Uri.https('unused.test', '/'))
        ..body = jsonEncode({
          'runId': 'run1',
          'threadId': 'thread1',
          'messages': [
            {'role': 'user', 'content': 'Why is the vehicle offline?'},
          ],
          'forwardedProps': {
            'locale': 'en',
            'diagnostics': {'control': 'disconnected'},
          },
        });
      final custom = CustomAiService.fromDraft((
        provider: 'custom:fixture',
        name: 'Fixture',
        baseUrl: 'https://provider.test/v1',
        apiKey: 'fixture-key',
        model: 'fixture-model',
        effort: 'high',
        tier: 'fast',
      ))!;
      final response = await transport.send(run, custom);
      final events = await response.stream.bytesToString();
      expect(events, contains('Check the link.'));
      expect(events, contains('RUN_FINISHED'));
      expect(events, isNot(contains('fixture-key')));
    },
  );
}
