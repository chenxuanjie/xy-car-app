import 'dart:async';
import 'dart:convert';

import 'package:app_ai_assistant/logic.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AssistantHistory = ({
  List<AssistantThreadSnapshot> threads,
  String? activeThreadId,
  Map<String, dynamic>? viewState,
});

/// Stores conversation snapshots on this device for the account or guest.
/// Individual thread keys let separate tabs save different chats independently.
final class AssistantHistoryStore extends ValueNotifier<bool> {
  AssistantHistoryStore(this._preferences) : super(false);

  final SharedPreferences _preferences;
  final _pending = <String, String?>{};
  Future<void>? _writing;
  late String _prefix;
  Map<String, AssistantThreadSnapshot> _known = {};
  String? _activeThreadId;

  AssistantHistory load({required Uri? origin, required String? userId}) {
    final scope = userId == null
        ? 'guest'
        : sha256
              .convert(utf8.encode(jsonEncode([origin?.origin, userId])))
              .toString();
    _prefix = 'xy_car_app.assistant.v1.$scope.';
    final threadPrefix = '${_prefix}thread.';
    _known = {};
    for (final key in {..._preferences.getKeys(), ..._pending.keys}) {
      if (!key.startsWith(threadPrefix)) continue;
      final id = key.substring(threadPrefix.length);
      if (_decode(id, _read(key)) case final thread?) _known[id] = thread;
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
  }) {
    final next = {for (final thread in threads) thread.threadId: thread};
    for (final entry in next.entries) {
      if (identical(entry.value, _known[entry.key])) continue;
      _pending['${_prefix}thread.${entry.key}'] = jsonEncode(
        entry.value.toJson(),
      );
    }
    for (final id in _known.keys) {
      if (!next.containsKey(id)) _pending['${_prefix}thread.$id'] = null;
    }
    if (_activeThreadId != activeThreadId) {
      _pending['${_prefix}active'] = activeThreadId ?? '';
    }
    _known = next;
    _activeThreadId = activeThreadId;
    if (viewState != null) _pending['${_prefix}view'] = jsonEncode(viewState);
    unawaited(retry());
  }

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

  static AssistantThreadSnapshot? _decode(String id, String? payload) {
    if (id.isEmpty || payload == null) return null;
    try {
      return AssistantThreadSnapshot.decode(id, jsonDecode(payload));
    } on FormatException {
      return null;
    }
  }
}
