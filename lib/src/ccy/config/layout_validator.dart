import 'package:json_schema/json_schema.dart';

import 'module_config.dart';

/// 一条校验问题。
class LayoutIssue {
  const LayoutIssue(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class LayoutValidation {
  const LayoutValidation(this.issues, {this.l1Passed = false});
  final List<LayoutIssue> issues;
  final bool l1Passed;

  bool get ok => issues.isEmpty;

  List<String> get codes => issues.map((e) => e.code).toList();
}

/// 布局校验器：纯函数，离线可跑，不依赖网络与设备。
///
/// 三层：
///   L1 结构 —— 用 layout.schema.json 校验（json_schema）
///   L2 绑定 —— 参数存在、形状匹配、不重复、只读不绑可写控件
///   L3 策略 —— 危险命令必须带 hold 或 confirm
class LayoutValidator {
  const LayoutValidator();

  static const String l1Structure = 'L1-structure';
  static const String v1UnknownKind = 'V1-unknown-kind';
  static const String v2UnknownBinding = 'V2-unknown-binding';
  static const String v3MissingSlot = 'V3-missing-slot';
  static const String v4ShapeMismatch = 'V4-shape-mismatch';
  static const String v5DuplicateBinding = 'V5-duplicate-binding';
  static const String v6ReadOnlyWritable = 'V6-readonly-writable';
  static const String v7UnknownAction = 'V7-unknown-action';
  static const String v8DangerUnprotected = 'V8-danger-unprotected';
  static const String v0RuntimeTooOld = 'V0-runtime-too-old';

  /// 运行时版本：低于布局的 minRuntime 时拒绝渲染。
  LayoutValidation validate({
    required Map<String, Object?> layoutJson,
    required Map<String, Object?> schemaJson,
    required Capabilities capabilities,
    String runtimeVersion = '1.0.0',
  }) {
    final issues = <LayoutIssue>[];

    // ---- L1 结构 ----
    var l1Passed = false;
    try {
      final schema = JsonSchema.create(schemaJson);
      final result = schema.validate(layoutJson);
      l1Passed = result.isValid;
      for (final error in result.errors) {
        issues.add(LayoutIssue(l1Structure, '$error'));
      }
    } catch (error) {
      issues.add(LayoutIssue(l1Structure, 'schema 无法解析: $error'));
    }

    // ---- 版本协商 ----
    final minRuntime = layoutJson['minRuntime'];
    if (minRuntime is String && _compareVersion(minRuntime, runtimeVersion) > 0) {
      issues.add(
        LayoutIssue(
          v0RuntimeTooOld,
          '布局要求运行时 >= $minRuntime，当前 $runtimeVersion',
        ),
      );
    }

    final layout = parseLayout(layoutJson);
    if (layout.moduleId != capabilities.id) {
      issues.add(
        LayoutIssue(
          v2UnknownBinding,
          '布局的 module「${layout.moduleId}」与能力清单「${capabilities.id}」不一致',
        ),
      );
    }

    // ---- L2 / L3 ----
    for (final card in layout.cards) {
      final seen = <String>{};
      for (final control in card.controls) {
        if (!kControlKinds.contains(control.kind)) {
          issues.add(LayoutIssue(v1UnknownKind, '未知控件类型「${control.kind}」'));
          continue;
        }

        if (control.kind == 'action') {
          final actionId = control.action;
          if (actionId == null) {
            issues.add(LayoutIssue(v3MissingSlot, 'action 控件缺少 action 槽'));
            continue;
          }
          final action = capabilities.actions[actionId];
          if (action == null) {
            issues.add(LayoutIssue(v7UnknownAction, '命令「$actionId」不在能力清单里'));
            continue;
          }
          if (action.danger && !action.hold && !action.confirm) {
            issues.add(
              LayoutIssue(
                v8DangerUnprotected,
                '危险命令「$actionId」没有 hold 或 confirm 保护',
              ),
            );
          }
          continue;
        }

        final binding = control.binding;
        if (binding == null) {
          issues.add(LayoutIssue(v3MissingSlot, '${control.kind} 控件缺少 binding 槽'));
          continue;
        }
        final capability = capabilities.properties[binding];
        if (capability == null) {
          issues.add(LayoutIssue(v2UnknownBinding, '参数「$binding」不在能力清单里'));
          continue;
        }
        if (!seen.add(binding)) {
          issues.add(LayoutIssue(v5DuplicateBinding, '参数「$binding」在同一张卡里被绑了两次'));
        }

        // 形状
        switch (control.kind) {
          case 'slider':
          case 'slider_bipolar':
            if (!capability.isNumeric) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '滑杆只能绑数值参数，「$binding」是 ${capability.type}',
                ),
              );
            }
          case 'vector2':
            if (!capability.isVector2) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '二维向量只能绑 vector2 参数，「$binding」是 ${capability.type}',
                ),
              );
            }
          case 'channels':
            if (!capability.isChannels) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '通道表只能绑 array 参数，「$binding」是 ${capability.type}',
                ),
              );
            }
          case 'threshold':
            if (!capability.isRangePair) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '阈值对只能绑 range_pair 参数，「$binding」是 ${capability.type}',
                ),
              );
            }
          case 'toggle':
            if (!capability.isBoolean) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '开关只能绑布尔参数，「$binding」是 ${capability.type}',
                ),
              );
            }
          case 'segmented':
            if (!capability.isEnum) {
              issues.add(
                LayoutIssue(
                  v4ShapeMismatch,
                  '分段器只能绑带枚举的字符串参数，「$binding」是 ${capability.type}',
                ),
              );
            }
        }

        // 只读参数不能绑可写控件
        if (capability.readOnly && control.kind != 'readout') {
          issues.add(
            LayoutIssue(v6ReadOnlyWritable, '只读参数「$binding」被绑到了 ${control.kind}'),
          );
        }
      }
    }

    return LayoutValidation(issues, l1Passed: l1Passed);
  }

  /// 只比较 x.y.z 的数字段。
  static int _compareVersion(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }
}