import 'dart:async';
import 'dart:convert';

import 'package:app_ai_assistant/logic.dart';
import 'package:app_ai_assistant_services/app_ai_assistant_services.dart'
    show AssistantSyncChange;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AssistantHistory = ({
  List<AssistantThreadSnapshot> threads,
  String? activeThreadId,
  Map<String, dynamic>? viewState,
});

/// Stores snapshots and pending sync changes together, one key per conversation.
final class AssistantHistoryStore extends ValueNotifier<bool> {
  AssistantHistoryStore(this._preferences) : super(false);

  final SharedPreferences _preferences;
  final _pending = <String, String?>{};
  Future<void>? _writing;
  late String _prefix;
  bool _syncHistory = false;
  Map<String, AssistantThreadSnapshot> _known = {};
  final _legacy = <String>{};
  final _syncChanges = <String, AssistantSyncChange>{};
  String? _activeThreadId;

  Map<String, AssistantSyncChange> get syncChanges => Map.of(_syncChanges);
  Set<String> get pendingThreadIds => _syncChanges.keys.toSet();
  Iterable<AssistantThreadSnapshot> get legacyThreads =>
      _legacy.map((id) => _known[id]!);

  AssistantHistory load({
    required Uri? origin,
    required String? userId,
    required bool syncHistory,
  }) {
    final scope = userId == null
        ? 'guest'
        : sha256
              .convert(utf8.encode(jsonEncode([origin?.origin, userId])))
              .toString();
    _prefix = 'xy_car_app.assistant.v1.$scope.';
    _syncHistory = syncHistory;
    final threadPrefix = '${_prefix}thread.';
    _known = {};
    _legacy.clear();
    _syncChanges.clear();
    for (final key in {..._preferences.getKeys(), ..._pending.keys}) {
      if (!key.startsWith(threadPrefix)) continue;
      final id = key.substring(threadPrefix.length);
      final payload = _read(key);
      if (id.isEmpty || payload == null) continue;
      try {
        final data = jsonDecode(payload);
        final thread = AssistantThreadSnapshot.decode(id, data);
        if (thread != null) _known[id] = thread;
        if (!_syncHistory) continue;
        if (data is Map && data['syncState'] == 'pending') {
          if (thread != null || data['deleted'] == true) {
            _syncChanges[id] = AssistantSyncChange(
              thread,
              deletedMessageIds: switch (data['deletedMessages']) {
                final List ids => ids.whereType<String>().toSet(),
                _ => const {},
              },
            );
          }
        } else if (thread != null &&
            (data is! Map || data['syncState'] == null)) {
          _legacy.add(id);
        }
      } on FormatException {
        // Ignore an unreadable entry without affecting other conversations.
      }
    }
    _activeThreadId = _read('${_prefix}active');
    if (_activeThreadId?.isEmpty ?? false) _activeThreadId = null;
    Map<String, dynamic>? viewState;
    try {
      final data = jsonDecode(_read('${_prefix}view') ?? 'null');
      if (data is Map) viewState = Map<String, dynamic>.from(data);
    } on FormatException {
      /* Leave corrupt transient state behind. */
    }
    return (
      threads: _known.values.toList(),
      activeThreadId: _activeThreadId,
      viewState: viewState,
    );
  }

  String? _read(String key) {
    final value = _pending.containsKey(key)
        ? _pending[key]
        : _preferences.get(key);
    return value is String ? value : null;
  }

  void save(
    Iterable<AssistantThreadSnapshot> threads, {
    required String? activeThreadId,
    Map<String, Object?>? viewState,
    bool fromSync = false,
  }) {
    final next = {
      for (final thread in threads)
        if (thread.messages.isNotEmpty || thread.pendingPrompt != null)
          thread.threadId: thread,
    };
    if (fromSync) {
      for (final entry in _syncChanges.entries) {
        if (entry.value.thread case final thread?) {
          next[entry.key] = thread;
        } else {
          next.remove(entry.key);
        }
      }
    }
    for (final entry in next.entries) {
      if (identical(entry.value, _known[entry.key]) &&
          !(fromSync && _legacy.contains(entry.key))) {
        continue;
      }
      _stageThread(entry.key, entry.value, sync: _syncHistory && !fromSync);
    }
    for (final id in _known.keys) {
      if (!next.containsKey(id)) {
        _stageThread(id, null, sync: _syncHistory && !fromSync);
      }
    }
    if (_activeThreadId != activeThreadId) {
      _pending['${_prefix}active'] = activeThreadId ?? '';
    }
    _known = next;
    _activeThreadId = activeThreadId;
    if (viewState != null) _pending['${_prefix}view'] = jsonEncode(viewState);
    unawaited(retry());
  }

  void confirmSync(Map<String, AssistantSyncChange> committed) {
    for (final entry in committed.entries) {
      if (!_syncChanges.containsKey(entry.key) ||
          !identical(_syncChanges[entry.key], entry.value)) {
        continue;
      }
      _syncChanges.remove(entry.key);
      _stageThread(entry.key, entry.value.thread, sync: false);
    }
    unawaited(retry());
  }

  void _stageThread(
    String id,
    AssistantThreadSnapshot? thread, {
    required bool sync,
  }) {
    _legacy.remove(id);
    final removed = <String>{};
    if (sync) {
      if (thread != null) {
        final current = _messageIds(thread);
        removed
          ..addAll(_syncChanges[id]?.deletedMessageIds ?? const {})
          ..addAll(_messageIds(_known[id]))
          ..removeAll(current);
      }
      _syncChanges[id] = AssistantSyncChange(
        thread,
        deletedMessageIds: removed,
      );
    }
    _pending['${_prefix}thread.$id'] = thread == null && !sync
        ? null
        : jsonEncode({
            ...?thread?.toJson(),
            if (_syncHistory) 'syncState': sync ? 'pending' : 'cached',
            if (removed.isNotEmpty) 'deletedMessages': removed.toList(),
            if (thread == null) 'deleted': true,
          });
  }

  Set<String> _messageIds(AssistantThreadSnapshot? thread) => {
    if (thread != null) ...[
      for (final message in thread.messages) message.id,
      if (thread.pendingPrompt case final prompt?) prompt.id,
      for (final message in thread.pendingReplies) message.id,
      for (final message in thread.pendingAfter) message.id,
    ],
  };

  Future<void> retry() {
    if (_pending.isEmpty) return Future.value();
    return _writing ??= _write().whenComplete(() => _writing = null);
  }

  Future<void> _write() async {
    final failed = <String, String?>{};
    while (true) {
      final batch =
          _pending.entries
              .where(
                (entry) =>
                    !failed.containsKey(entry.key) ||
                    failed[entry.key] != entry.value,
              )
              .toList()
            ..sort(
              (a, b) =>
                  (a.value == null ? 1 : 0).compareTo(b.value == null ? 1 : 0),
            );
      if (batch.isEmpty) break;
      for (final entry in batch) {
        final payload = entry.value;
        if (payload == null && failed.values.any((item) => item != null)) {
          failed[entry.key] = payload;
          continue;
        }
        try {
          final saved = payload == null
              ? await _preferences.remove(entry.key)
              : await _preferences.setString(entry.key, payload);
          if (!saved) throw StateError('Could not save assistant history');
          if (_pending[entry.key] == payload) _pending.remove(entry.key);
        } catch (_) {
          failed[entry.key] = payload;
        }
      }
    }
    value = _pending.isNotEmpty;
  }
}
