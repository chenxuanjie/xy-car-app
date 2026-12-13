# Riverpod 架构规范（XY-CAR 试点 / 多 App 统一参考）

本文档记录 `xy_car_app` 接入 `flutter_riverpod` 3.x 的工程约定与实测踩坑，作为后续向 `app-foundation` 及其他业务 App 推广时的统一参考。

## 1. 选型与唯一方言

- **依赖**：仅使用纯 `flutter_riverpod: 3.3.0`（与当前 Flutter 3.41.9 / Dart 3.11.5 兼容的最新 3.x 版本）。
- **不引入**：`riverpod_generator` / `build_runner`、`hooks_riverpod`，**禁止**导入 `package:flutter_riverpod/legacy.dart`。
- **允许的 Provider 类型**：
  - `Provider` / `Provider.family`：只读依赖注入、派生值、生命周期托管（配合 `ref.onDispose`）。
  - `NotifierProvider` / `AsyncNotifierProvider`：可变同步/异步业务状态，以及对外桥接原生 `Stream` / `ChangeNotifier`。
  - `StreamProvider` / `FutureProvider`：仅用于真正无同步初值的只读异步源。
- **根容器配置**：统一在应用根部包裹 `ProviderScope(retry: noProviderRetry, overrides: [...])`，显式关闭 Riverpod 3 默认的全局指数退避重试，避免隐藏定时器干扰测试或同步 Provider；需要自动重试的网络异步 Provider 再单独配置 `retry`。
- **类型导入提示（Riverpod 3）**：需要声明 `List<Override>` 时，从 `package:flutter_riverpod/misc.dart` 导入 `Override`。

## 2. 分层与边界红线

| 归属 | 怎么处理 | 示例（本仓） |
| --- | --- | --- |
| **`../app-foundation` 共享包** | 保持零 Riverpod 依赖；在业务仓 `lib/src/state/foundation_providers.dart` 做薄桥接 | `stationModulesProvider`、`preferencesValuesProvider`、`accountSnapshotProvider` |
| **跨模块业务状态与派生值** | 用 `NotifierProvider` / `Provider` 声明，状态类保持不可变且实现值相等（或使用 Dart Record） | `stationMissionProvider`、`localeProvider`、`videoConfigProvider` |
| **高频连接/协议引擎** | 保留内部可变传输/重连/RPC 逻辑，仅由 `Provider` 托管生命周期，并通过切片 `Notifier` 对外暴露去重后的低频字段 | `vehicleStoreProvider` + `vehicleLinkStatusProvider` / `deviceTemperatureProvider` / `cameraCaptureModeProvider` |
| **帧率级媒体流与局部 UI 状态** | **不进 Riverpod**：留在 `Stream`/`ValueNotifier`/`CustomPaint` 或 `StatefulWidget` | `detectionFrames`/`poseFrames`、`VehicleVideoState`（WebRTC + `RouteAware`）、浮窗拖拽坐标、`TextEditingController` |

## 3. 已验证的关键模式（给 AI 参考）

### 3.1 桥接 `app-foundation` 的同步初值对象（避免首帧闪烁）
`SettingsPreferences` 和 `IdentityController` 在首帧已有同步值，不要直接用 `StreamProvider`（首帧会进 `AsyncLoading`）。改用 `Notifier` 在 `build()` 里订阅并在 `ref.onDispose` 解绑，加 `disposed` 保护防止卸载竞态：

- 偏好设置参考：`lib/src/state/foundation_providers.dart` 中的 `PreferencesValuesNotifier` + `preferenceProvider(key)` 细粒度 `.select`。
- 身份控制器参考：`AccountSnapshotNotifier`，以不可变 Record 暴露 `phase`、`verifiedUserId`、`historyUserId`，并在 `IdentityStatus.restoring` 期间保持已确认身份字段不变，避免瞬态恢复误清下游状态。

### 3.2 `Notifier` 响应上游依赖变化：用 `ref.watch` + `listenSelf`，禁止在 `ref.listen` 里写 `state =`
在 Riverpod 3 中，如果 `Notifier.build()` 里对一个惰性派生 `Provider` 使用 `ref.listen(...)` 并在回调里赋值 `state = ...`，当该派生 Provider 在某个 Widget `build()` 期间被触发 flush 时，会抛出 `Tried to modify a provider while the widget tree was building`。

正确做法（见 `lib/src/state/station_providers.dart` 的 `StationMissionNotifier`）：
- 在 `build()` 内 `ref.watch(verifiedAccountIdProvider)` 并注册 `listenSelf((_, next) => _previous = next)`；
- 依赖变化重跑 `build()` 时，根据 `_previous` 直接 **`return` 新状态**。

### 3.3 `Notifier` 类不要标 `final`
数据模型（如 `StationMissionState`、`VideoProfile`）可以标 `final class`，但 `Notifier` 子类保持普通 `class`，以便测试通过 `provider.overrideWith(FakeNotifier.new)` 子类化覆写。

### 3.4 释放顺序保证
将 `ProviderScope` 放在持有 `StationModules` 生命周期的根 `StatefulWidget` 内部（见 `lib/main.dart` 的 `XYCarApp`）。Flutter 按深度逆序卸载 Element，可保证 `ProviderScope` 先执行全部 `ref.onDispose`（解绑 `IdentityController` / `Store` 监听），再由外层 `dispose()` 调用 `modules.close()`。

### 3.5 嵌套作用域覆写必须声明 `dependencies`（如预览 / 演示切换）
当子树需要用嵌套 `ProviderScope(overrides: [scopedProvider.overrideWithValue(...)])` 临时切换数据源（如 `lib/src/state/ccy_providers.dart` 的 `CcyStoreScope` 在实车与演示 `Store` 间切换）时：
- 所有读取该作用域 Provider 的下游切片 Provider **必须**显式声明 `dependencies: [ccyStoreProvider]`，否则 Riverpod 会在根容器求值，导致覆写不生效；
- 切换并销毁旧数据源对象时，将旧对象的 `dispose()` 延迟到 `addPostFrameCallback`（并在宿主 `dispose()` 兜底），确保旧 `ProviderScope` 卸载并完成 `removeListener` 后再销毁底层 `ChangeNotifier`；
- 对高频刷新的可变集合切片（如 `alerts`、`logs`、`modules`），在通知前先做 `listEquals` 短路判断，未变化时直接跳过拷贝，避免 20 Hz 遥测下的无谓对象分配。

### 3.6 异步列表 + 提交页范式（`AsyncNotifierProvider.autoDispose` + `ref.mounted`）
对于弹窗/二级页的异步列表、分页、读取和提交（见 `lib/src/state/mission_archive_providers.dart` 的 `MissionArchiveNotifier`）：
- 用 `AsyncNotifierProvider.autoDispose`（Riverpod 3 已将 `AutoDisposeAsyncNotifier` 统一为 `AsyncNotifier`），页面关闭后自动清理，再次打开时重新拉取；
- 首屏拉取写在 `Future<T> build()`；分页加载和提交失败时将错误写入状态对象的 `actionError` 字段而非把整个 `state` 覆写为 `AsyncError`，以保留已加载列表供用户重试；
- 每个 `await` 之后先判断 `if (!ref.mounted) return;`，防止弹窗关闭触发 `autoDispose` 后回写状态；
- 重表单页（如 `lib/src/station/wifi_page.dart`）保留 `TextEditingController` 和 `FormState` 在 `ConsumerState` 内，仅将账号/连接等跨模块依赖改为 `ref.listen` / 切片 `Consumer`。

## 4. 目录与测试约定

- `lib/src/state/foundation_providers.dart`：根 `Modules` 注入 + `app-foundation` 桥接（各业务 App 结构保持一致）。
- `lib/src/state/<domain>_providers.dart`：业务域 Provider 与状态模型（如 `station_providers.dart`、`ccy_providers.dart`、`mission_archive_providers.dart`）。
- 单元测试统一使用 Riverpod 3 内置的 `ProviderContainer.test(retry: noProviderRetry, overrides: [...])`（自动释放，无需手写 `addTearDown(container.dispose)`），见 `test/station_providers_test.dart`、`test/ccy_providers_test.dart`、`test/mission_archive_providers_test.dart`。
- 单页/单组件测试通过 `ProviderScope(overrides: [...])` 只覆写所需切片 Provider，不必构造完整 `StationModules`。
- 增删依赖后（尤其是 Web 交付工程）记得执行 `dart run app_ai_assistant_services:prepare_web` 并用 `--check` 校验。
