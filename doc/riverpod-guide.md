# Riverpod 架构规范（XY-CAR 落地索引）

跨应用约定见同级仓库的 [Riverpod 模板](../../app-foundation/templates/riverpod/README.md) 和 [可运行示例](../../app-foundation/examples/riverpod_starter/README.md)。以下记录地面站的实现选择和验证方法。

## 依赖和生命周期

地面站在应用层使用 `flutter_riverpod: 3.3.0`，采用手写 Provider。Foundation 公共包提供独立的服务接口。版本和代码生成方式属于项目约定。

[XYCarApp](../lib/main.dart) 在内部创建 `ProviderScope`，通过覆盖注入模块和传输工厂。卸载时先解绑 Provider 监听，再由外层关闭模块。根作用域使用 `noProviderRetry`，避免自动重试干扰通信引擎的重连和弹窗的手动重试。新增网络读取可根据幂等性和超时预算单独配置重试。

## 状态归属

| 场景 | 入口和处理方式 |
| --- | --- |
| 设置和身份 | [foundation_providers.dart](../lib/src/state/foundation_providers.dart) 同步读取偏好初值，再监听变化。按键订阅。恢复身份期间保留上次确认的账号 ID。 |
| 实车连接 | [station_providers.dart](../lib/src/state/station_providers.dart) 托管 Store 和车辆目录。WebSocket、RPC 和重连由 Store 处理。 |
| 实车与演示切换 | [ccy_providers.dart](../lib/src/state/ccy_providers.dart) 通过 CcyStoreScope 覆盖数据源。新增 CCY 切片时声明 dependencies，复用 StoreSliceNotifier 的监听与释放流程。 |
| Wi-Fi | [wifi_page.dart](../lib/src/station/wifi_page.dart) 通过 vehicleStoreProvider 发送命令，监听同一来源的连接和选车状态。表单、输入控制器和轮询跟随页面生命周期。 |
| 视频 | 原始检测帧和姿态帧保留在媒体流中。播放组件管理 WebRTC 和路由可见性，Provider 提供设置、缩放和拍摄模式。 |

[Store](../lib/src/ccy/data/store.dart) 对外发布只读的日志、告警和模块列表。更新时替换快照，日志在变更后首次读取时复制。无关通知通过引用比较跳过列表遍历。修改集合写入路径时要同步更新快照。

## 账号和任务存档

`StationMissionNotifier` 通过 `ref.watch` 和 `listenSelf` 保留本地航点，身份切换后清除账号任务并递增代次。依赖可能在组件构建时重新计算，此时直接从 `build` 返回新状态，避免监听回调同步写入引起重入。`ref.listen` 仍适用于通知等副作用。

[任务存档](../lib/src/state/mission_archive_providers.dart) 按打开时的账号代次创建 autoDispose 实例。切换账号后要求重新打开弹窗。开始操作和处理异步响应时同时检查实例存活和代次。丢弃迟到响应无法撤销服务端已完成的写入。

## 验证

- [基础状态测试](../test/station_providers_test.dart) 覆盖偏好、账号恢复和视频缩放。需要跨库继承来替换测试实现的 Notifier 保持可继承，其他类型按扩展需求选择修饰符。
- [CCY 测试](../test/ccy_providers_test.dart) 检查高频更新、只读快照复用和实时源切换。通知次数不能代表实际帧率。
- [存档测试](../test/mission_archive_providers_test.dart) 和 [页面测试](../test/widget_test.dart) 覆盖分页、迟到响应、退出账号和慢保存。
- 增删依赖后运行 `dart run app_ai_assistant_services:prepare_web`，再加 `--check` 校验 Web 资源。
