import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'layout_validator.dart';
import 'module_config.dart';

/// 一次加载结果：原始 JSON + 解析后的模型 + 校验结论。
class ConfigBundle {
  const ConfigBundle({
    required this.capabilitiesJson,
    required this.layoutJson,
    required this.schemaJson,
    required this.capabilities,
    required this.layout,
    required this.validation,
  });

  final Map<String, Object?> capabilitiesJson;
  final Map<String, Object?> layoutJson;
  final Map<String, Object?> schemaJson;
  final Capabilities capabilities;
  final ModuleLayout layout;
  final LayoutValidation validation;
}

/// 配置文件加载器：只做 IO + 解析 + 调用校验器。
class ConfigLoader {
  const ConfigLoader();

  static const String capabilitiesPath =
      'assets/config/mech_drive.capabilities.json';
  static const String layoutPath = 'assets/config/mech_drive.layout.json';
  static const String schemaPath = 'assets/config/layout.schema.json';
  static const String brokenLayoutPath = 'assets/config/broken.layout.json';

  static const String demoCapabilitiesPath =
      'assets/config/demo_all.capabilities.json';
  static const String demoLayoutPath = 'assets/config/demo_all.layout.json';
  static const String liveCapabilitiesPath =
      'assets/config/live.capabilities.json';
  static const String liveLayoutPath = 'assets/config/live.layout.json';

  Future<ConfigBundle> load({
    String capabilitiesAsset = capabilitiesPath,
    String layoutAsset = layoutPath,
    String runtimeVersion = '1.0.0',
    Map<String, Object?>? deviceCapabilities,
    String? cardId,
  }) async {
    final capabilitiesJson = deviceCapabilities ??
        jsonDecode(await rootBundle.loadString(capabilitiesAsset))
            as Map<String, Object?>;
    final layoutJson =
        jsonDecode(await rootBundle.loadString(layoutAsset))
            as Map<String, Object?>;
    if (cardId != null) {
      final rows = layoutJson['cards'] as List;
      layoutJson['cards'] = [rows.singleWhere((c) => c['id'] == cardId)];
    }
    final schemaJson =
        jsonDecode(await rootBundle.loadString(schemaPath))
            as Map<String, Object?>;

    final capabilities = Capabilities.parse(capabilitiesJson);
    final layout = parseLayout(layoutJson);
    final validation = const LayoutValidator().validate(
      layoutJson: layoutJson,
      schemaJson: schemaJson,
      capabilities: capabilities,
      runtimeVersion: runtimeVersion,
    );

    return ConfigBundle(
      capabilitiesJson: capabilitiesJson,
      layoutJson: layoutJson,
      schemaJson: schemaJson,
      capabilities: capabilities,
      layout: layout,
      validation: validation,
    );
  }
}
