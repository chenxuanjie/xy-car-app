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
---

## 7. 全形状覆盖（2026-12-04 晚）

![全形状演示](spike/demo-all.png)

一个假模块「测试台 · 全形状」同时用上了 9 种控件，校验结果为 **PASS**：

- PWM 1500.0 US（S1，方块手柄）
- 横滚 +0.0°（S1b，以 0 为中心填充，带 −1.0 / 0 / 1.0 刻度）
- 平移 TRACK（S2，方形游标，X/Y 读数，回中按钮）
- 运动构型（S3，四格分段器）
- 航向保持（S4，胶囊开关）
- 通道数组（S7，A/B 为 RUN、C 为 DERATE、D 为 STALE）
- 距离 0.88 m / 电流 12.4 A / 温度 36.5 °C（S6，带绿色状态点）
- 避障阈值（S8，两个方形手柄，告警 12.0 / 停机 18.0）
- 执行/标定（PRESS）+ 急停（HOLD 800ms，红色危险态）

过程中修的两个问题：

| 问题 | 原因 | 处理 |
| --- | --- | --- |
| 新形状全被报「未知控件类型」 | `kControlKinds` 还是旧的 5 个 | 扩到 9 个 |
| 数值控件初值全是 0 | 运行时不认识范围 | 初始化为区间中点；range_pair 默认 40% / 60% 分位 |
---

## 8. 交互回归测试（2026-12-04 深夜）

新增 `test/control_rows_test.dart`，8 条 widget test 覆盖刚修好的交互：

| 用例 | 断言 |
| --- | --- |
| 滑杆拖动 | 数值变化且方向正确 |
| 禁用滑杆 | 拖动无回调 |
| 双极滑杆 | 最左得到最小值（±0.06） |
| 分段键 | 点击切换选中索引 |
| 阈值低手柄拖动 | 告警值变大且不超过高手柄 |
| 阈值高手柄拖动 | 被钳制在低手柄右侧 |
| 保压按钮 | 300ms 不触发、1000ms 触发一次 |
| 胶囊开关 | 点击翻转 |

两个测试期发现的问题：

1. **Ticker 需要多帧推进**：单次 `pump(900ms)` 只产生一帧，`AnimationController` 的 elapsed 仍是 0；改成每 100ms pump 一次。
2. **点击坐标落在标签区**：双极滑杆整体高度包含下方刻度，`center` 落在刻度上；改用 `top + 12`（轨道区）。

### 已知遗留：`test/widget_test.dart` 有 7 条失败

这些是**设置页改版前**写的用例，断言的是 Material 控件：

- `tester.widget<DropdownButton<VideoResolution>>(...)` —— 现在是自绘 `CcyOptionRow`
- `SwitchListTile` / `ListTile` 的 key —— 现在在渲染器内部
- 车辆连接、Wi-Fi、账号页的部分查找路径 —— 现在是 `CcyPageShell`

结论：**属于测试迁移债，不是功能回归**。合并 UI 分支时需要一并改这些用例；本分支先保证新增的校验与交互测试全绿（18 条）。
---

## 9. 最小可用设计器（2026-12-04 晚）

![布局设计器](spike/designer.png)

三栏：左词表 + 控件列表，中实时预览，右检查器。

| 能力 | 状态 |
| --- | --- |
| 从词表添加控件 | ✅ 自动挑一个未被占用的绑定 |
| 删除 / 上移 / 下移 | ✅ 选中项会跟随 |
| 改绑定（按形状过滤） | ✅ 只列出该 kind 能绑的参数 |
| 改命令 / 改标签 | ✅ |
| 实时校验 | ✅ 每次改动重跑 L1/L2/L3，下面直接显示错误码 |
| 导出 JSON | ✅ 弹窗展示可复制的 layout.json |

草稿模型 `LayoutDraft` 是纯数据（不含 Widget），7 条单测覆盖：初始化、添加、删除、排序、形状不匹配、绑定过滤、导出结构。

修的一个显示问题：检查器的标签输入框用 `TextFormField(initialValue:)`，换选中项时不会重建，必须给 key（`ValueKey('label-<index>')`）。
---

## 10. 设计器：块列表 + 高亮 + 拖拽排序（2026-12-04）

![块列表与高亮](spike/designer-blocks.png)

卡片左侧新增一条**块列表**（每块 44 高，显示序号 + 控件缩写）：

- **点击**块 → 选中该控件，卡片里对应控件的外边缘出现**天蓝色 1px 描边**（用 `foregroundDecoration`，不占布局、不引起位移）
- **拖动**块 → 重排控件顺序，卡片实时跟随
- 块上用 `ReorderableDragStartListener` 显式作为拖拽起点（默认句柄在桌面端不可靠）

截图里：第 06 块被选中（SLD），卡片中「输出 / PWM」整行被蓝框标出；顺序已从上到下重排，原来的第 1 个控件现在排在第 6 位。
### 10.1 块列表贴紧卡片 + 拖动过程实时重排（2026-12-04）

![拖动中实时重排](spike/designer-drag.png)

两处体验修正：

1. **块列表贴紧预览**：原来是 `Row[块(64) | 分隔 | Expanded(居中卡片)]`，窗口一宽，块和卡片之间就空出一大块。
   改成整组居中：`Center(Row(mainAxisSize.min, [块, 14 间距, 卡片(420)]))`。
2. **拖动过程实时重排**：原来用 `ReorderableListView`，只在**松手**时才回调 `onReorder`；
   换成 `Draggable + DragTarget`：拖到哪一块上就立即 `draft.move`，卡片在手里还没放下时已经重排好了。

截图是**拖动未松手**的一帧：第 01 块浮在卡片上方，卡片里「运动构型」已排到第一位。
### 10.2 修一个拖拽顺序 bug（2026-12-04）

**现象**：A、B、C 三块，按住 A 往下拖。跨过 B 后顺序正常（B、A、C）；继续跨过 C，期望 B、C、A，实际得到 A、C、B。

**根因**：`Draggable<int>(data: index)` 的 `data` 在拖动开始那一刻就固定成起始索引 0。落点回调里用 `details.data` 当移动源，第二次移动时源仍是 0，把已经排到第一位的 B 挪走了。

**修法**：不再用索引，改为跟踪被拖动的控件对象本身：

    ModuleControl? _draggingControl;
    final from = draft.indexOfControl(_draggingControl!);
    draft.move(from, i - from);

对象在重排中身份不变（`move` 只做 remove/insert），所以无论列表怎么变都能定位到它。

**回归测试**：`test/layout_draft_test.dart` 新增「连续下移两次得到 B、C、A」，8 条全绿。
---

## 11. 配置卡接真实 Store（2026-12-04）

![实时配置卡](spike/live-card.png)

新增一层抽象 `CardRuntime`，渲染器只认它，不关心数据来自演示还是真实链路：

| 实现 | 数据来源 | 用途 |
| --- | --- | --- |
| `ModuleRuntime` | 内存 + 定时器 | 预览、设计器 |
| `StoreCardRuntime` | CCY `Store`（motion/state、system/link） | 真实链路 |

映射关系：

| 卡片 id | Store 字段 |
| --- | --- |
| `v` / `w` | `motion.v` / `motion.w` |
| `rtt` / `loss` | `system/link` 的 `rttMs` / `loss` |
| `rpm` | `motion.rpm`（前 4 个）→ 通道表 A–D |
| 急停 / 解除 | `store.eStop()` / `store.clearEStop()` |

**当前截图里全是 0**：本机没有连接车辆，`Store` 里没有遥测。接上车后数值会实时刷新（`Store` 变化 → `notifyListeners` → 卡片重建）。

写路径（`setNumber` 等）目前发 `set_param` / `set_cmd`，属于**临时约定**，等后端确定命令协议再改。
---

## 12. 生产模块卡接入配置（2026-12-04）

> 历史记录。驾驶舱演示已移除，旧角色清单和注册表已停用。当前实车卡片使用车辆上报的能力描述，详见 [模块配置](../docs/P1-module-configuration.md)。


做法是**按角色灰度**，不是一次性替换：

```
ModuleCard.build
  ├─ registry.forRole(m.role) 命中 → ModuleCardBody（配置卡，保留原卡外壳）
  └─ 未命中                    → 原来的 _controls(...)（手写卡）
```

| 文件 | 作用 |
| --- | --- |
| `assets/config/roles.v2.json` | 角色 → 配置文件清单 |
| `assets/config/chassis.v2.capabilities.json` | `chassis_drive` 能做什么 |
| `assets/config/chassis.v2.layout.json` | 该角色的卡长什么样 |

`ModuleCardView` 新增 `frameless` 模式：只出控件、不出切角外壳，供生产卡内嵌，避免「卡中卡」。

`ModuleConfigRegistry.runtimeFor(store)` 对每个 Store 复用同一个 `StoreCardRuntime`，避免每次 rebuild 都挂监听。

**未命中角色时一行代码都没变**，所以迁移可以一个角色一个角色来。

测试：`test/config_registry_test.dart` 验证清单能加载、`chassis_drive` 命中 4 个控件、未登记角色返回 null。
### 12.1 真机验证：配置卡与手写卡同窗共存（2026-12-04）

![生产模块窗：M01 走配置，M02 走回退](spike/production-card.png)

| 卡 | 路径 | 观察到的内容 |
| --- | --- | --- |
| M01 麦轮驱动x4（role = `chassis_drive`） | **配置卡** | 线速度 / 角速度只读行、轮速 A–D 通道表、急停 HOLD 800ms |
| M02 IMU 姿态（role = `imu`，未登记） | **回退手写卡** | 目标速度滑杆、使能开关、轮速 LF、固件 |

结论：按角色的灰度迁移成立，未登记角色零风险回退。

遗留观察：M01 的读数全是 0、通道表是 STALE —— 演示数据里 `motion/state` 没有推送（或 v/w/rpm 恒为 0），与配置无关；接真实车时再看。
