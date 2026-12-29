import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import 'config_loader.dart';
import 'drive_card_runtime.dart';
import 'layout_draft.dart';
import 'layout_validator.dart';
import 'module_config.dart';

/// Local to one station and vehicle. Controls never come from a saved command
/// definition: every load must match the trusted direction and action rows.
class DriveLayout extends ChangeNotifier {
  DriveLayout._(this.vehicle, this.bundle, this.source, this._prefs) {
    final card = (bundle.layoutJson['cards'] as List).singleWhere(
      (c) => c['id'] == 'bench',
    );
    defaults = {
      ...bundle.layoutJson,
      'cards': [card],
    };
    current = defaults;
    try {
      final saved = _prefs?.getString(key);
      if (saved != null) current = decode(saved);
    } catch (_) {
      warning = '本机布局不兼容，已使用默认布局';
    }
  }

  void attach() => _active[source.store] = this;

  static final _active = Expando<DriveLayout>();
  static DriveLayout? of(Store store) => _active[store];
  late final fields = {
    for (final property in bundle.capabilities.properties.values)
      if (property.isNumeric &&
          source.canRead(property.id) &&
          (bundle.capabilitiesJson['properties']
                  as Map)[property.id]['readOnly'] ==
              true)
        property.id,
  };
  static const fixedCount = 5;

  static Future<DriveLayout> load(
    String vehicle,
    DriveCardRuntime source,
    Map<String, Object?> description,
  ) async {
    final bundle = await const ConfigLoader().load(
      deviceCapabilities: description,
      cardId: 'bench',
      layoutAsset: 'assets/config/chassis.v2.layout.json',
    );
    final caps = bundle.capabilities;
    final speed = description['wheel_rpm'];
    // The vehicle describes available controls. Physical action semantics stay local.
    if (!bundle.validation.ok ||
        caps.id != 'urn:xycar:role:chassis_drive' ||
        description['version'] != 1 ||
        speed is! Map ||
        speed['min'] != DriveCardRuntime.minRpm ||
        speed['max'] != DriveCardRuntime.maxRpm ||
        speed['default'] != DriveCardRuntime.defaultRpm ||
        description['motion_axes'] is! List ||
        !listEquals(description['motion_axes'] as List, const [
          'x',
          'y',
          'yaw',
        ]) ||
        caps.properties['track']?.isVector2 != true ||
        caps.properties['rpm']?.isChannels != true ||
        !listEquals(caps.properties['direction']?.enumValues, const [
          'forward',
          'back',
          'left',
          'right',
          'ccw',
          'cw',
        ]) ||
        !listEquals(caps.properties['direction']?.enumNames, const [
          '前',
          '后',
          '左',
          '右',
          '左旋',
          '右旋',
        ]) ||
        caps.actions['drive_hold']?.hold != true ||
        caps.actions['clear_latch']?.hold != true ||
        caps.actions['stop_now']?.hold != false) {
      throw const FormatException('麦轮能力不匹配');
    }
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Keep the deployed controls usable if local storage is unavailable.
    }
    return DriveLayout._(vehicle, bundle, source, prefs);
  }

  final String vehicle;
  final DriveCardRuntime source;
  final ConfigBundle bundle;
  final SharedPreferences? _prefs;
  String? warning;
  String get key =>
      'ccy.layout.v1.${Uri.encodeComponent(vehicle)}.chassis_drive.bench';
  late final Map<String, Object?> defaults;
  late Map<String, Object?> current;
  bool get attached =>
      of(source.store) == this &&
      source.sessionActive &&
      source.store.connectedVehicleId == vehicle;
  bool get editable => attached && source.canEditLayout;

  LayoutDraft draft([Map<String, Object?>? json]) => LayoutDraft(
    capabilities: bundle.capabilities,
    schemaJson: bundle.schemaJson,
    layoutJson: json ?? current,
    cardId: 'bench',
    fixedCount: fixedCount,
    readouts: fields,
  );

  String? issue(Map<String, Object?> json) {
    final validation = const LayoutValidator().validate(
      layoutJson: json,
      schemaJson: bundle.schemaJson,
      capabilities: bundle.capabilities,
    );
    if (!validation.ok) return validation.issues.first.message;
    final layout = parseLayout(json);
    if (layout.cards.length != 1 ||
        layout.cards.single.id != 'bench' ||
        layout.version != 1 ||
        layout.title != bundle.layout.title) {
      return '请选择麦轮驱动的 bench 布局';
    }
    final controls = layout.cards.single.controls;
    final trusted = parseLayout(defaults).cards.single.controls;
    bool same(ModuleControl a, ModuleControl b) =>
        a.kind == b.kind &&
        a.action == b.action &&
        a.binding == b.binding &&
        a.label == b.label;
    if (controls.length < trusted.length ||
        !List.generate(
          fixedCount,
          (i) => same(controls[i], trusted[i]),
        ).every((v) => v) ||
        controls.where((c) => same(c, trusted.last)).length != 1) {
      return '方向、运行、急停、解除、平移及轮速表必须保留';
    }
    for (final c in controls.skip(fixedCount)) {
      if (same(c, trusted.last)) continue;
      if (c.kind != 'readout' ||
          !fields.contains(c.binding) ||
          c.action != null) {
        return '仅支持当前麦轮的只读数据';
      }
      if ((c.label?.runes.length ?? 0) > 14 ||
          (c.label?.contains(RegExp(r'[\r\n]')) ?? false)) {
        return '读数标签限单行 14 字';
      }
    }
    return null;
  }

  Map<String, Object?> decode(String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      // Carry existing user readouts forward from the four-control layout.
      final cards = json['cards'] as List;
      final rows = cards.single['controls'] as List;
      if (rows.length >= 5 && !rows.any((r) => r['binding'] == 'track')) {
        rows.insert(4, {'kind': 'vector2', 'binding': 'track'});
      }
      final error = issue(json);
      if (error != null) throw FormatException(error);
      return json;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('布局格式错误');
    }
  }

  Future<void> save(Map<String, Object?>? next) async {
    if (!editable) throw StateError('请确认车辆在线、已急停且四轮停止');
    final prefs = _prefs;
    if (prefs == null) throw StateError('本机存储不可用');
    final value = next == null ? defaults : decode(jsonEncode(next));
    final success = next == null
        ? await prefs.remove(key)
        : await prefs.setString(key, jsonEncode(value));
    if (!success) throw StateError('本机存储写入失败');
    if (!attached) throw StateError('已保存到原车辆，连接已变化，请重新打开布局');
    current = value;
    warning = null;
    notifyListeners();
  }

  @override
  void dispose() {
    if (of(source.store) == this) _active[source.store] = null;
    super.dispose();
  }
}

/// Reads an existing subscription. No Store actions or extra polling.
class DrivePreview extends ModuleRuntime {
  DrivePreview(this.editor) : super(editor.bundle.capabilities);
  final DriveLayout editor;
  @override
  double number(String id) => editor.source.number(id);
  @override
  String text(String id) => editor.source.text(id);
  @override
  bool visible(String id) => editor.source.visible(id);
  @override
  bool available(String id) => false;
  @override
  bool holdVector(String id) => id == 'track';
  @override
  void run(String actionId) {}
  @override
  List<Map<String, Object?>> channels(String id) => editor.source.channels(id);
}
