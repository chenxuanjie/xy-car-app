import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../data/store.dart';
import 'module_config.dart';
import 'store_card_runtime.dart';

/// 一个角色对应的配置卡（能力清单 + 布局）。
class ModuleCardConfig {
  const ModuleCardConfig({required this.capabilities, required this.layout});
  final Capabilities capabilities;
  final ModuleLayout layout;
}

/// 角色 → 配置卡 的注册表。
///
/// 生产模块卡按 role 查表：命中就渲染配置卡，未命中继续走原来的手写卡，
/// 这样迁移可以一个角色一个角色来，不会一次性炸掉界面。
class ModuleConfigRegistry {
  ModuleConfigRegistry._();

  static final ModuleConfigRegistry instance = ModuleConfigRegistry._();

  static const String manifestPath = 'assets/config/roles.v2.json';

  final Map<String, ModuleCardConfig> _byRole = {};
  bool _loaded = false;
  bool get loaded => _loaded;
  bool hasRole(String role) => _byRole.containsKey(role);

  ModuleCardConfig? forRole(String role) => _byRole[role];

  /// 幂等；失败时保持空表（全部回退到手写卡）。
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final manifest =
          jsonDecode(await rootBundle.loadString(manifestPath))
              as Map<String, Object?>;
      final roles = manifest['roles'] as Map<String, Object?>? ?? const {};
      for (final entry in roles.entries) {
        final spec = entry.value as Map<String, Object?>? ?? const {};
        final capsPath = spec['capabilities'] as String?;
        final layoutPath = spec['layout'] as String?;
        if (capsPath == null || layoutPath == null) continue;
        final capsJson =
            jsonDecode(await rootBundle.loadString(capsPath))
                as Map<String, Object?>;
        final layoutJson =
            jsonDecode(await rootBundle.loadString(layoutPath))
                as Map<String, Object?>;
        _byRole[entry.key] = ModuleCardConfig(
          capabilities: Capabilities.parse(capsJson),
          layout: parseLayout(layoutJson),
        );
      }
    } catch (_) {
      // 清单缺失或损坏时静默回退，不阻塞模块窗
      _byRole.clear();
    }
  }

  /// 每个 Store 复用一个运行时，避免每次 rebuild 都挂监听。
  final Map<Store, StoreCardRuntime> _runtimes = {};
  StoreCardRuntime runtimeFor(Store store) =>
      _runtimes.putIfAbsent(store, () => StoreCardRuntime(store));

  /// 仅供测试：直接注入一份注册表。
  void debugSet(Map<String, ModuleCardConfig> roles) {
    _byRole
      ..clear()
      ..addAll(roles);
    _loaded = true;
  }
}
