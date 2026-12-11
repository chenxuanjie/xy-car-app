import 'package:app_ai_assistant/logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xy_car_app/src/station/assistant_history_store.dart';

void main() {
  test(
    'restarts with pending changes and keeps them through a stale projection',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final origin = Uri.https('nas.test');
      AssistantHistoryStore open(String user) =>
          AssistantHistoryStore(preferences)
            ..load(origin: origin, userId: user, syncHistory: true);

      final existing = _thread('existing', ['first', 'old-answer']);
      final edited = _thread('existing', ['first', 'new-answer']);
      final deleted = _thread('deleted', ['remove-me']);
      final newThread = _thread('new', ['offline-question', 'offline-answer']);

      final original = open('alice');
      original.save(
        [existing, deleted],
        activeThreadId: 'existing',
        fromSync: true,
      );
      original.save([edited, newThread], activeThreadId: 'new');
      await original.retry();
      original.dispose();
      await preferences.reload();

      final restarted = open('alice');
      addTearDown(restarted.dispose);
      expect(
        restarted.syncChanges.keys,
        unorderedEquals(['existing', 'deleted', 'new']),
      );
      expect(restarted.syncChanges['existing']!.deletedMessageIds, {
        'old-answer',
      });
      expect(restarted.syncChanges['deleted']!.thread, isNull);
      restarted.save(
        [existing, deleted],
        activeThreadId: 'existing',
        fromSync: true,
      );
      await restarted.retry();
      final restored = restarted.load(
        origin: origin,
        userId: 'alice',
        syncHistory: true,
      );
      expect(
        restored.threads.map((thread) => thread.threadId),
        unorderedEquals(['existing', 'new']),
      );
      expect(
        restored.threads
            .singleWhere((thread) => thread.threadId == 'existing')
            .messages
            .last
            .text,
        'new-answer',
      );

      final pending = restarted.syncChanges;
      final updated = _thread('new', [
        'offline-question',
        'offline-answer',
        'later',
      ]);
      restarted.save([edited, updated], activeThreadId: 'new');
      restarted.confirmSync({'new': pending['new']!});
      expect(restarted.syncChanges['new']!.thread, same(updated));
      restarted.confirmSync(restarted.syncChanges);
      await restarted.retry();
      expect(restarted.pendingThreadIds, isEmpty);

      final bob = open('bob');
      addTearDown(bob.dispose);
      expect(bob.pendingThreadIds, isEmpty);
      final bobHistory = bob.load(
        origin: origin,
        userId: 'bob',
        syncHistory: true,
      );
      expect(bobHistory.threads, isEmpty);
    },
  );

  test(
    'reads old local snapshots for the same account after upgrading',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final origin = Uri.https('nas.test');
      final history = AssistantHistoryStore(preferences);
      addTearDown(history.dispose);
      history.load(origin: origin, userId: 'alice', syncHistory: false);
      history.save([
        _thread('old', ['kept']),
      ], activeThreadId: 'old');
      await history.retry();
      await preferences.reload();

      final saved = history.load(
        origin: origin,
        userId: 'alice',
        syncHistory: true,
      );
      expect(saved.threads.single.messages.single.text, 'kept');
      expect(history.legacyThreads.single.threadId, 'old');
      expect(history.pendingThreadIds, isEmpty);
    },
  );
}

AssistantThreadSnapshot _thread(String id, List<String> messages) =>
    AssistantThreadSnapshot(id, [
      for (final message in messages)
        AssistantMessage(id: message, role: AssistantRole.user, text: message),
    ]);
