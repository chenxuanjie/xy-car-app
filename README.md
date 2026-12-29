# XY-CAR

基于 `app-foundation` 的 Flutter 地面站，支持 Android、Windows 和 Web。设置和账号使用公共 UI。地面站支持车辆自动发现和离线航点编辑。登录后可保存和读取账号下的任务存档。

Android 的「系统通知 → 小车上线」默认开启，系统授权后，应用运行在前台时会提醒新发现或重新上线的小车。首次扫描只记录当前在线状态。关闭开关或将应用切到后台后暂停这项提醒。

## 本地开发

将 `xy_car_app` 和 `app-foundation` 放在同一父目录。开发和构建均直接读取 `../app-foundation` 中实际用到的包，公共包的修改在那一个目录完成。确需本机使用特定版本时，可放入 `third_party/` 并通过本地覆盖文件引用。

```powershell
flutter pub get
flutter run -d chrome
flutter test
```

开发和正式构建均使用 `xy_car_app` 账号服务。Web 通过同源 `/api/` 访问服务，本机使用 `pwsh -NoProfile -File scripts/start_vehicle_web.ps1 -Rebuild` 启动，访问 `http://127.0.0.1:8089/`。板端离线 Web 不提供账号登录。

Web 窗口宽度达到 1280 逻辑像素时，可在「系统设置 → 宽屏主题」选择 CCY。点按顶栏 `LINK` 打开车辆连接弹窗。顶栏显示 WebSocket 往返延迟，尚未收到有效探测回包或断开时显示 `LINK —`。

经典主题从顶栏「车辆连接」或链路状态打开同一个弹窗。打开后立即读取车辆发现列表，每 5 秒刷新。卡片显示车辆 ID、云端在线状态、网络模式、STA IP 和最后活跃时间。选择车辆会先尝试上报的局域网地址，1.5 秒内未收到同一车辆的 RTT 回包时改走云端。点击卡片的云朵按钮可直接走云端。

群晖 Web 用当前站点的同源 HTTP 和 WebSocket 地址。浏览器限制已发现车辆的私网访问时会自动切云端。Android 和 Windows 默认访问 `https://cznas.pp.ua:8090`，可用 `XY_CAR_VEHICLE_ORIGIN` 指定其他车辆服务。连接车端 Wi-Fi 后，在当前地面站点「连接车端热点」即可尝试直连 `ws://192.168.88.1:9090/ws`。Web 直连受浏览器的本地网络访问设置影响。开发时用下方 Compose 验证 Web 的同源发现和转发。

成功连接过的车辆会保存在当前浏览器的设备列表里，离线时也可设置「自动连接」。下次打开地面站时，发现已启用自动连接的车辆在线后会尝试连接。如果同时发现多台，优先尝试最近连接过的车辆。本次访问中主动断开即可停止自动尝试。

在「系统设置 → 视频」选择整车的相机采集模式。默认 1920×1080 / 30 fps，可以观看 1080p 或 720p（缩放）。480p 使用原生 640×480 采集，也可以选择 1632×1232 / 30 fps 或 3264×2464 / 15 fps。切换采集模式需要确认，成功后会自动重连视频。观看分辨率和帧率受当前采集模式限制，默认观看画质为 720p / 25 fps。经典和 CCY 界面共用这些设置。局域网和车端热点从板端 MediaMTX 播放，外网从群晖中继播放。首次进入摄像头时开始播放。切走标签页或将应用退到后台后继续续期并保留现有会话，同一路图传的观看端全部隐藏时，板端降至 1 fps。切回视频后恢复所选帧率。画面已经停滞时，会保留原播放器画面并尝试恢复。应用冻结或网络断开导致隐藏租约连续 2 分钟无法续期时，板端回收租约。

「显示视频延迟」默认关闭，选择保存在本地。开启后，Web 在摄像头图像左上角叠加 OSD，按秒显示采集到浏览器合成器预计显示时刻的端到端延迟。悬停可查看时钟校准的不确定度。测量使用帧内采集时间戳、显示帧 RTP 时间戳及车辆时钟校准，包含公网 SRT 中继之前的耗时。它不是控制连接 RTT，也不包含显示器物理响应时间。

测量要求新版板端编码器与网关，以及支持 `RTCRtpScriptTransform`、`requestVideoFrameCallback` 的安全浏览器上下文（HTTPS 或 localhost）。关闭时不创建测量 Worker、不请求时钟校准。没有时间戳、画面停滞或平台不支持时显示对应状态，不生成替代毫秒数；原生播放器当前没有逐帧编码数据与显示时间接口，开启该选项会显示平台不支持。

CCY 模块窗只显示已连接车辆上报的模块。点击 CCY 底栏的「设置」可切回经典主题。

系统设置中的 Wi-Fi 页面共用当前车辆连接。在页面中可读实际 STA 和热点状态，编辑个人预设，或下发配置并在车端应用后确认。个人预设按服务地址、账号和车辆保存在本机。Windows 和 Android 可以选择在系统安全存储中记住密码。Web 配网时按次输入密码。

窄屏底栏及宽屏助手入口提供普通 AI 聊天，切换页面后可返回继续同一会话。不附带车辆或图传状态，不提供诊断入口，也不使用本地模拟回答。未登录且没有配置可用服务时，提示登录或配置 AI 服务。

登录正式 XY-CAR 账号后，助手自动通过账号服务的 `POST /v1/apps/xy_car_app/ai/agent` 调用 NAS 默认模型。Web 走同源 `/api/` 流式转发，原生端使用当前账号服务地址。后端沿用桌游助手的 `APP_DATA_BOARD_LOOMEX_API_KEY` 和 Loomex 地址配置。若两个应用使用独立后端容器，在 XY-CAR 后端容器同样配置该变量。启用此功能需要配套更新账号服务和 Web 容器。

聊天主界面直接用 Foundation 的公共组件。宽屏使用桌面输入区，空间足够时停靠会话栏，窄屏用会话抽屉。系统设置跟随已选择的主题。经典主题使用 Foundation 默认设置，宽屏用分类标签，窄屏用账号卡和独立的 AI 服务页。CCY 主题使用切角分组卡片，窗口缩窄后改为单列。聊天中的「AI 服务设置」会定位到对应主题的配置界面。两套设置使用相同的账号、偏好和服务配置。

选择「默认AI服务」并保存即可使用当前账号，无需填写地址或 API Key。初始偏好为低推理强度和标准速度，可用选项由 NAS 的模型目录决定。模型、推理强度和速度按应用、账号服务地址和用户 ID 分开保存在本机，暂不跨设备同步。旧版未标明账号的默认服务偏好不会自动归入当前账号。旧模型下架后，助手会临时使用目录中的默认模型。

供应商下拉还提供 OpenAI、DeepSeek 和自定义 OpenAI 兼容服务。填写 HTTPS 基础地址和 API Key，点击「保存并检测」获取 `/models`，选择模型后再次检测 `/chat/completions`。AI 配置支持粘贴导入和复制导出，默认服务始终省略地址和密钥，自定义服务默认省略密钥。Web 依赖服务方的 CORS 配置，刷新后保留服务和模型等设置，自定义服务需重新填写 API Key。Android 和 Windows 将自定义服务配置保存在系统安全存储。

助手会话登录后复用共用 FastAPI 与 PowerSync 同步，访客历史只保存在本机。首次接入会迁移该账号原先的本地会话；账号、服务 origin 和应用各自隔离。离线时写入本机，恢复网络后由 PowerSync 上传。运行阶段、部分回答、失败重试和上下文摘要随会话保存。草稿、阅读位置与面板展开状态保存在当前设备。退出或切换账号前会等待保存，失败时保留会话。

语音输入使用系统或浏览器识别，需用户授予麦克风权限；回答可朗读并停止。Windows 识别使用 Foundation 中迁入的桌游助手插件，Windows 朗读沿用桌游助手的现有限制。浏览器是否支持识别及可用的朗读语音取决于运行环境。

账号助手使用公共运行接口回查已完成答案、显式取消生成，并在断线后恢复已提交结果。运行 checkpoint 可复用桌游助手的专用 PostgreSQL 数据库，通过 `APP_DATA_AI_CHECKPOINT_DSN` 配置，兼容原 `APP_DATA_BOARD_AGENT_CHECKPOINT_DSN`。健康接口显示 `postgres` 才表示已启用重启恢复；未配置时为 `memory`。公共接入规范见同级 `app_data_service/docs/shared-ai-assistant.md`。

Web 依赖变化后先运行 `dart run app_ai_assistant_services:prepare_web`，再构建。生成的 `web/powersync` 资源需要与锁文件一起更新；CI 用 `--check` 核对。Web 网关及本地预览已配置 `/api/powersync/`、同步上传路由和浏览器隔离标头。启用 NAS 会话同步需要后端迁移到 `0023_xy_car_assistant_sync`，应用新的 PowerSync 同步规则，并更新 Web。该迁移会为已有 XY-CAR 账号补齐个人数据域，无需重新登录。现有账号、凭据、上传网关及默认模型密钥继续使用共用服务的配置。

构建时仍可用 `--dart-define=XY_CAR_ASSISTANT_ENDPOINT=https://<服务地址>/<AG-UI 路径>` 选择其他 AG-UI 服务。服务接收 AG-UI POST 请求，响应为 `text/event-stream`。请求包含聊天消息、语言和模型生成选项，不发送诊断快照。Web 跨域访问需要服务端配置 CORS。模型密钥在服务端配置。

车端页面使用自带资源的 Web 构建。在本仓库执行 `flutter build web --release --no-wasm-dry-run --no-web-resources-cdn --dart-define=XY_CAR_BOARD_WEB=true`，将 `build/web` 作为板端 Nginx 的静态根目录。从 `http://<板端局域网 IP>:8089/` 或车端热点 `http://192.168.88.1:8089/` 打开地面站，网页会自动连接板端同源 `/ws`。

Web 界面随包提供 Roboto 和 Noto Sans SC，在车端热点下无需联网下载中英文字体。启动时优先加载小字体 `NotoSansSC-UI.woff2`，它覆盖当前地面站和 Foundation 的界面文案。完整中文字体在后台加载。Roboto 来自 [v2.138](https://github.com/googlefonts/roboto/tree/v2.138)，Noto Sans SC 来自 [Sans2.004](https://github.com/notofonts/noto-cjk/tree/Sans2.004)，许可证随字体一起打包。

验收时使用无字体缓存的 Chromium，只允许访问板端页面和同源 WebSocket，检查经典界面、宽屏 CCY 及系统设置的中英文显示。

## 正式环境

- Android 沿用 `com.xycar.xy_car_app` 和原签名。签名配置及密钥放在 `android/key.properties` 和 `android/keystore/`，由本地 Git 忽略规则保护。
- Windows 可执行文件为 `xy_car_app.exe`，安装器沿用 `xy_car_app` 标识，模板位于 `packaging/windows/`。
- Web 使用同源 `/api/`，网关模板位于 `packaging/docker/`。Docker 发布入口为 `scripts/build_web_docker.ps1`，需要配套 API 工程和 Python 环境。
- 本机继续直接引用 Foundation。发布前在能访问干净依赖的副本运行 `python scripts/ci_foundation_snapshot.py snapshot`，提交 `packaging/ci` 的快照和锁定文件。GitHub Actions 按校验值恢复同级依赖，构建、验证并发布 `linux/amd64` 镜像。
- Web 镜像将 CanvasKit、字体、图片等静态资源、应用代码分成独立镜像层。NAS 首次由 GHCR 拉取完整镜像，后续按摘要复用本机已有层。
- 原生端账号服务可通过 `APP_SERVICE_ORIGIN` 或应用设置指定。发布清单沿用 `xy_car_app`，可通过 `XY_CAR_RELEASE_ORIGIN` 单独设定来源。Android 私有 APK 在启动弹窗或「关于」页检查更新，可下载、校验并打开系统安装器。首次安装如需授权，返回应用后点击「重试安装」。Windows 可检查发布版本，Web 的「关于」页显示当前版本。
- 更新界面、版本检查和原生下载校验使用 Foundation 的 `app_update`。XY-CAR 提供发布源和 Android 安装权限接入。Web 更新页仅显示版本。

许可证为 GPL-3.0-or-later，见 [LICENSE](LICENSE)。

## Web 的 NAS 部署

在群晖现有 XY-CAR 项目中使用 [渠道 Compose](packaging/docker/docker-compose.ghcr.yml)。`xy-car-web` 镜像提供 Flutter 页面和 Nginx 反代，车辆发现由现有 `app_data_service` 提供。先更新包含车辆发现模块的后端镜像，再更新 Web。每次重新应用项目会拉取渠道并在镜像更新时重建容器。

在 DSM 的 `https://cznas.pp.ua:8090` 到 `http://127.0.0.1:8089` 反代规则中启用 WebSocket 自定义标头。Web 容器将同源的 `GET /api/v1/vehicles`、`/api/v1/agent/ws` 和 `/api/v1/client/ws?vehicle_id=...` 去掉 `/api` 前缀后转到 `APP_SERVICE_UPSTREAM`，与账号及任务接口使用同一个后端。后端使用单实例、单 worker，在线表随重启清空，车辆重新报到后恢复。两辆车报到后，从浏览器分别连接并核对车辆 ID 和 RTT。断开网络后，从最后一次心跳起 15 秒内服务端标记离线，页面在下一次成功轮询时更新。

使用公网图传待机时，将 [图传 Compose](packaging/docker/docker-compose.video.yml) 和 [观看会话代理配置](packaging/docker/video-reader-status.conf) 放在同一目录应用。Web 网关通过 `/media/readers/vehicle-<车辆 ID>-<画质路径>` 查询该车、该画质的观看会话，车端将列表与可见性上报比对后决定帧率。

公网视频使用同一 Compose 项目里的 `video-relay` 服务：

```sh
docker compose -f docker-compose.ghcr.yml -f docker-compose.video.yml up -d
```

在部署目录的私有 `.env` 设置 `XY_CAR_SRT_PASSPHRASE`，使用与板端相同的 10–79 位 URL 安全随机口令，板端 SRT 连接使用 `pbkeylen=16`。公网域名默认 `cznas.pp.ua`。路由器和群晖须把 `8890/UDP`（SRT 入站）及 `8189/UDP`、`8189/TCP`（WebRTC 媒体）送到群晖。Web 容器将 `/media/vehicle-<车辆 ID>-<画质路径>/whep` 转发到同网络的 `video-relay:8889`。各车独立发布，可同时使用同一档画质。同一辆车一次发布一档画质。

升级公网图传时，一起更新地面站、车端网关、Web 镜像和观看会话代理配置，并重新创建观看会话代理容器。WHEP 观看入口在推流活跃期间可公开访问，请按你的部署访问范围决定是否对外开放。

XY-CAR Web 的 GHCR 发布固定使用 `ghcr.io/chenxuanjie/xy-car-app:nas`，FastAPI 使用 `ghcr.io/chenxuanjie/app-data-service:nas`。任意分支推送（忽略纯文档/测试）、推送 `web-nas-v*` 标签或手动触发 GitHub Actions，默认均执行 `publish-nas`：先验证 Web 镜像，再推送并核对 `:nas` 摘要；仅需检查时可手动选择 `build`。本机已编好 `build/web`（含未提交改动）也可通过共享 `flutter-app-delivery` 的 `-DockerMode push-local` 直接打包并推送 `:nas`。GHCR 只保留 `:nas` 标签，Git 提交和 Actions 附件中的固定摘要 Compose 可用于追溯与回退。

### Web 容器停止

`xy-car-web` 使用 SIGQUIT，Nginx worker 最多等待 45 秒，Compose 给容器 60 秒。首次替换旧容器也应指定 60 秒停止超时。更新会断开长连接，更新后检查页面和车辆 WebSocket 重连。仅更新 Web 时保留同项目的视频中继和私有配置。


## 局域网底盘配置联调

在现有 Web 布局下，浏览器窗口至少需要 1280 逻辑像素宽。通过车辆连接面板填写 X5 的 IPv4 地址，或在本地联调构建时指定目标。以下命令使用 PowerShell，先将环境变量 XY_HOST 设为车端 IP。

```powershell
flutter build web --release --no-wasm-dry-run --no-web-resources-cdn --dart-define=XY_CAR_CCY_DEFAULT=true --dart-define=XY_CAR_LAN_HOST=$env:XY_HOST
flutter test --dart-define=XY_HOST=$env:XY_HOST test/chassis_lan_test.dart test/chassis_card_test.dart
```

用本机 HTTP 静态服务打开 build/web。CCY_DEFAULT 只决定未保存主题偏好时的初始值。若曾选经典主题，在系统设置的宽屏主题中选择 CCY。提供 XY_CAR_LAN_HOST 后网页将直连该车并展开 MOD，车端同源部署仍使用自身的 /ws。账号使用本地开发服务，底盘配置来自实车。此构建只用于本地联调，发布时省略以上联调参数。

### Windows 多车联调

首次或更新后从仓库根目录运行 `.\scripts\start_vehicle_web.ps1 -Rebuild`，复用此次构建时可省略 `-Rebuild`。需先安装 Flutter、获取项目依赖并准备 Python 3。打开 [本机地面站](http://127.0.0.1:8089/)，首次使用新版请按 Ctrl+F5。保持启动窗口运行。

网页启动时读取一次车辆列表。打开顶部 LINK 后每 5 秒刷新一次。点击车辆名称优先尝试局域网，右侧云朵直接使用 WSS 中继。远程连接可查看模块。启用远程驾驶的车辆需要独立凭证。核对顶栏 WAN 后，在 M01 长按解除急停。方向按钮、WASD/QE、TRACK 和 1–30 RPM 调速与局域网共用同一套控制逻辑。松开会请求停车，超时或断线后须重新确认急停状态。标定和卡片编辑仍需局域网直连。车辆端需向同一服务报到，并使用不同 ID。

本机构建省略 `XY_CAR_LAN_HOST`。列表经本机预览服务代理，`XY_CAR_PREVIEW_RELAY=true` 让回环地址上的网页直接连接车辆中继。不要把此构建部署到公网。

打开 MOD 后自动读取一次，点击“读取配置”重新查询。P01 至 P06 显示最近一次配置快照。配置就绪与驱动器使能、实时在线状态相互独立。读取不触发扫描、绑定或运动。
