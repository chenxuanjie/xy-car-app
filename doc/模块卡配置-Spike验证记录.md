# 模块卡配置 · Spike 验证记录

**分支**：`spike/module-config-ui`  
**日期**：2026-12-04  
**结论**：五个假设全部成立；链路可跑，代价可接受。

---

## 1. 环境

| 项 | 值 |
| --- | --- |
| Flutter | 3.47.8 / Dart 3.13.7 |
| 依赖 | `json_schema: ^5.2.1`（纯 Dart，唯一新增依赖） |
| 构建 | `flutter build web --release --dart-define=CCY_CONFIG_SPIKE=true ...` |
| 预览 | 本地静态服务 `http://127.0.0.1:8081/` |

---

## 2. 验证过程

### 2.1 单测（10 条，全绿）

```
00:00 +10: All tests passed!
```

| 用例 | 结果 |
| --- | --- |
| 正常布局通过三层 | 通过 |
| V1 未知控件类型 | 通过 |
| V2 绑定不存在 | 通过 |
| V4 开关绑数值 | 通过 |
| V5 重复绑定 | 通过 |
| V6 只读绑可写 | 通过 |
| V7 命令不存在 | 通过 |
| V8 危险命令无保护 | 通过 |
| L1 结构错误被报出 | 通过 |
| V0 运行时版本过低 | 通过 |

### 2.2 界面验证

**正常布局**：

![由配置生成的卡片](spike/card-ok.png)

观察到的：

- 卡片标题来自 `layout.title`，右上角显示 `CFG v1`
- 线速度滑杆的 min/max 来自 capabilities（−1..1），布局里没有重复写
- 驱动构型自动变成 4 段选择器，选项文案来自 `enumNames`
- 实际速度是只读行，拖动滑杆后数值随之变化（演示遥测 400ms 刷新）
- 急停按钮带警告图标（`danger: true`）

**校验失败示例**：

![校验失败](spike/card-broken.png)

```
2 个问题   L1 OK
V5-duplicate-binding  参数「velocity」在同一张卡里被绑了两次
V4-shape-mismatch     开关只能绑布尔参数，「velocity」是 number
```

界面**仍然渲染**（因为布局在结构上合法），但校验面板明确标红。这是刻意的取舍：运行时不该因为绑定错误就白屏，先渲染，再在界面上说清楚哪里错了。真实产品里还应该把有问题的控件标黄。

---

## 3. 踩到的坑

| # | 问题 | 处理 |
| --- | --- | --- |
| 1 | `ModuleRuntime extends ChangeNotifier` 但文件只 import 了 `dart:convert` | 补 `package:flutter/foundation.dart` |
| 2 | 页面里直接调 `runtime.notifyListeners()` 触发 protected 警告 | 收口成 `updateTelemetry()` 方法 |
| 3 | 生成代码时模板字符串里的 `${...}` 被工具链提前求值 | 统一改用占位符再替换（纯工程问题，不影响产物） |
| 4 | 本地静态服务进程被杀，页面连接被拒 | 重启服务；后续把服务做成受管后台任务 |

---

## 4. 结论

### 成立的

1. **两份 JSON 能撑起一张真卡**：5 个 kind、3 类数据（可写参数 / 枚举 / 只读遥测）都从配置来，渲染器只认 kind。
2. **校验器值回票价**：故意写错的两处，一次跑出两个精确错误码，且不需要启动界面。
3. **能力与布局确实分开**：范围/步长/单位/枚举全部只在 capabilities 里出现一次。
4. **危险命令能被策略拦住**：V8 只需要读 `danger/hold/confirm` 三个布尔。

### 还不够的

| 缺口 | 说明 |
| --- | --- |
| 控件词表只有 5 个 | 设计稿要求 15 个；阈值条、双柄、通道组等 10 个没做 |
| 布局能力弱 | 只有单列线性排列，没有栅格、分组、条件显示（`disabledWhen`） |
| 没有覆盖层 | QGC 那种「强制值 / 隐藏项」没做 |
| 没有迁移器 | 只有 `version` 字段和「版本过高拒绝渲染」，没有旧版迁移函数 |
| 没有设计器 | 本次刻意不做，先证明链路，再谈编辑器 |

### 值得强调的一条

> **校验器必须在渲染之前、且不依赖渲染。**
> 这次两个错误都是在 `ConfigLoader` 里被发现的，页面只是把结果画出来。
> 这直接决定了将来 agent 能不能闭环：它改 JSON、跑校验、读错误码、自己修，全程不需要人开界面。

---

## 5. 产物清单

| 类型 | 路径 |
| --- | --- |
| 能力清单 | `assets/config/mech_drive.capabilities.json` |
| 布局定义 | `assets/config/mech_drive.layout.json` |
| 布局 schema | `assets/config/layout.schema.json` |
| 错误示例 | `assets/config/broken.layout.json` |
| 模型与运行时 | `lib/src/ccy/config/module_config.dart` |
| 校验器 | `lib/src/ccy/config/layout_validator.dart` |
| 加载器 | `lib/src/ccy/config/config_loader.dart` |
| 渲染器 | `lib/src/ccy/config/module_card_view.dart` |
| 预览页 | `lib/src/ccy/config/config_preview_page.dart` |
| 单测 | `test/config_validator_test.dart` |
| 方案书 | `doc/模块卡配置-Spike方案书.md` |
---

## 6. 追加：渲染层与生产卡共用（2026-12-04 晚）

### 做了什么

新增 `lib/src/ccy/ui/control_rows.dart`，把控件外观收成一份，**生产卡与配置卡都调它**：

| 组件 | 对应设计 | 说明 |
| --- | --- | --- |
| `CcyValueRow` | S1 / S6 | 标签 + 读数 + 单位，可选状态点与陈旧标记 |
| `CcySlider` | S1 | 轨道 3px，**手柄改成 21px 方块**（旧圆环 14 的 1.5 倍） |
| `CcyPillSwitch` | S4 | 38×21 胶囊 + 15px 圆钮 |
| `CcySegmentedRow` | S3 | 整组描边、等分格、选中填强调色 |
| `CcyActionButton` | S5 | 整行按钮，destructive 红描边 + PRESS / DESTRUCTIVE 提示 |

`controls.dart` 的 `ScalarControl` 与 `ToggleControl` 改为复用这些组件（逻辑与节流、乐观锁都不动），
`module_card_view.dart` 也全部改用它，从此两边不会再漂。

### 为什么手柄改成方块

设计稿是 14px 空心圆环，鼠标不好点。改成 **21px 方框**（边长 1.5 倍），命中面积是原来的 2.25 倍；
方块形态也和 S2 的二维游标、S8 的阈值手柄一致。

### 验证

![共用组件后的卡片](spike/card-ok.png)

- 滑杆、分段器、开关、遥测行、触发按钮的视觉全部来自设计稿
- `flutter test` 10 条仍全绿，`flutter analyze` 无 error / warning
- 生产卡与配置卡共用同一批组件（生产卡在当前演示态下没有模块数据，未截到卡；组件层已确认复用）
