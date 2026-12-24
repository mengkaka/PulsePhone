# TRD 10 - Public SDK

> 本章定义 PulsePhone 公共 Swift SDK 的正式工程合同。它不改变第一阶段设备能力、Runtime Wire 或发布口径；SDK 只是同一产品执行链的唯一公共宿主入口。

## 49. 入口与身份

- 产品提供 `PulsePhoneSDK` Swift library product，支持 macOS 14+ Apple Silicon。
- 外部宿主必须通过 `PulsePhone(appPath:)`（或等价的 `URL` 初始化器）显式指向已安装的 `PulsePhone.app`。SDK 不从调用方可执行文件、PATH、CLI 输出或任意进程猜测产品。
- SDK 解析并 canonicalize 路径，要求真实文件系统对象为 `PulsePhone.app/Contents/MacOS/PulsePhone`，bundle identifier 为 `com.pulsephone.PulsePhone`，且同一 bundle 的 `Contents/Helpers/PulsePhoneRuntime` 为真实、可执行、非符号链接的普通文件。路径替换、缺失资源、错误 bundle 或不兼容版本必须 fail closed。
- Runtime 握手继续使用现有 `runtime.compat.v4`、execution catalog hash、wire range、client build/instance、role 和 canonical UDID。SDK 只能复用与显式 app path 绑定的 Runtime；不得接管无法证明属于该 bundle 或目标 UDID 的 generation。
- `PulsePhone` 可同时被多个外部宿主创建；每个请求仍由现有 per-UDID bootstrap lock、generation identity、scheduler、lifecycle 和 cleanup 合同裁决。SDK 不创建第二套 Runtime 或 queue。

## 50. 公共模型

公共接口只暴露业务模型：`PulsePhone`, `PulsePhoneDevice`, `PulsePhoneDeviceInfo`, `PulsePhoneDeviceStatus`, `PulsePhoneScreenshot`, `PulsePhoneAppInfo`, `PulsePhoneOperationResult`, `PulsePhoneProgress`, `PulsePhoneRotationDirection` 和 `PulsePhoneError`。初始 SDK 预览曾导出 `PulsePhoneSDKError`，当前仍保留其兼容类型别名；正式合同名称为 `PulsePhoneError`。不得暴露 Runtime Wire、Helper、socket、调度对象、私有回执或 `@testable` 依赖。

设备由显式 canonical UDID 绑定。`devices()` 只返回安全发现结果；`device(udid:)` 在执行前重新验证目标身份。写操作不得隐式选择任意手机。

## 51. 结果、超时与取消

- 单次操作返回强类型业务结果；坐标、线性手势、旋转方向、文本和 IPA 路径在 SDK 边界复用既有 schema 做 canonical normalization，非法输入在发出 Runtime 请求前返回稳定错误码；截图返回 PNG bytes、`format`（当前为 `png`）、sha256、source 和 connection epoch 元数据。
- SDK 坐标按 Double 的最短十进制表示展开负指数，仍由原 schema 校验至多 18 位小数；不得舍入超精度输入到屏幕边缘，也不改变 CLI 词法。
- `stopRuntimeIfIdle()` 在确认停止后返回 `stopped/committed`；没有目标需要停止时返回 `alreadyStopped/notCommitted`，均为成功。CLI 仍使用原 stop 输出合同。
- CLI 的发现与执行错误统一按既有 registry 投影：不安全路径为 `unsafeHostPath`，缺失安装组件为 `runtimeFailed`，不兼容为 `incompatibleRuntime`，目标不符为 `protocolViolation`，等待取消为 `interrupted`。不透传 SDK 异常描述。
- 准备和元素快照的进度通过 `prepare(onProgress:)` / `elementSnapshot(format:onProgress:)` 回调投影，不把终端文本作为协议。
- `elementSnapshot` 返回结构化 canonical JSON、capture digest、像素尺寸和 snapshot generation；请求 `format: .png` 时另外返回受 Runtime 校验的 annotation PNG。SDK 不暴露 Wire、FD 或 Runtime response 类型。
- 截图的 `connectionEpoch` 是可选元数据：当前 screenshot artifact 只在 Runtime response 的 acknowledgement 或 artifact 中提供可证明值时填充；无法证明时保持 `nil`，不得从本地时间或请求 ID 推断。
- 取消只表示调用方停止等待；发送前中断可返回 `cancelled`，发出请求后若因取消等待或断连丢失终态，提交类调用返回 `outcomeUnknown`；等待超时保留 `timedOut`。已取得的有效终态按原结果投影，不被 Task 取消覆盖。`cancelled`（含 Runtime 返回的 interrupted）、`timedOut` 和 `outcomeUnknown` 均保守标记 `runtimeMayContinue=true`，不是执行或取消证明，不得自动重放。元素快照中断触发 owned cancellation；已收到的 annotation 不是成功终态。
- 正常连接与 hello 等待可单独中断，不计为业务提交。hello 使用最多 5 秒的握手预算（更短的请求上限优先），确认身份和兼容性后恢复业务等待策略；显式 prepare 等待业务终态不受 hello 上限截断。业务写入开始后若回复帧或 JSON 损坏、无法确认终态，按 `outcomeUnknown` 处理。
- deadline、transport failure、确定失败、目标断连、兼容性失败和 cleanup failure 必须可判别；错误包含稳定 code 和必要安全消息。

## 52. 元素、进度与 Live 投影

- `PulsePhoneDevice.elementSnapshot(format:)` 是元素能力的公共入口；`json` 只返回结构化树，`png` 同时返回 annotation PNG。调用方可通过 `onProgress` 接收 preparation phase/fraction/group 的安全投影。
- `PulsePhoneDevice.prepare(onProgress:)` 复用现有 Runtime preparation contract，不启动第二套准备服务。
- `state()` 返回的 `geometryRevision=0` 只表示本 epoch 尚无几何，不是可发送帧的依据。首次 `withPointer` 由 Runtime 核对设备方向和逻辑尺寸，仅在同 epoch 仍为 0 时同步；SDK 以确认的非零 revision 发帧。后续手势重新读取状态；非零 revision 不匹配不得发送。无需声明 GUI capture-ready。
- `PulsePhoneSession` 是当前 Live 的最小公共生命周期投影：显式 `attach`、attachment-scoped state、强类型操作、连续 pointer/keyboard input、`close`；设备目标和 Runtime generation 仍由内部 session 所有权裁决。GUI/CLI 适配层不得从外部 SDK 使用 Wire 或 helper。

## 53. CLI、GUI 与外部消费者

CLI、GUI 和未来 MCP/Agent 只能通过 `PulsePhoneSDK` 的设备执行 facade 进入产品能力。参数解析、CLI 文本/JSON、AppKit 窗口、视频捕获、权限交互仍属于各自适配器；它们不得直接构造 Runtime 请求、启动 Runtime 或调用 Helper。
- GUI 的连续视频/交互渲染需要产品内部 SPI 的高频会话协议。该适配只允许使用 SDK 的 `PulsePhoneSession` 和受限的包内接口，禁止向调用方交付底层会话、通用 request 或 Client 实例，不能由外部 `import PulsePhoneSDK` 消费者使用；它不是第二套执行路径，也不得在 CLI/GUI 中绕过 bridge 自行构造 RuntimeClient、Wire 或 Helper。

SDK 运行时复用已安装 app bundle；开发包路径定位与 packaged app 验证分开记录。SDK 本身不实现 MCP、HTTP 服务、其他语言绑定、自带 Runtime 或新的设备业务。

## 54. 验收

- 仓库外 Swift Package consumer 能仅依赖 `PulsePhoneSDK` 构建，并在显式 app path 下请求设备列表、设备信息、Home、Tap 和 screenshot。
- 缺失/伪造 app、错误 bundle ID、缺失或替换 Runtime helper、目标不存在和 incompatible Runtime 均有稳定 fail-closed 负例。
- CLI/GUI 的同名生产路径与 SDK 使用相同 target safety、Runtime compatibility、timeout/cancellation、generation ownership 和 cleanup 语义。
- 真机证据必须明确 app 路径、SDK commit、consumer commit、目标 UDID、环境和结果；组件/mock 不能替代生产证据。


### 执行边界验收

- 外部 Swift、同步 CLI 和 GUI 共享 `PulsePhoneDevice`、`PulsePhoneSession` 的操作实现。产品包内允许为保持 CLI 兼容读取完整终态、传入关联 ID、已有进度与信号回调，或传入 GUI 专属捕获和交互参数；不允许选择 Wire operation、activation、超时或提交任意请求体。命令白名单、schema、目标、请求构造和生命周期在 SDK 内决定。GUIHost 窗口启动 IPC 不等于设备 IPC。
- 既有展示、文件写入、状态 DTO、命令目录与参数错误投影允许保留静态依赖；测试专用 transport 仅可注入假响应。结构检查需从产品入口沿包依赖检查绕行，行为测试应覆盖生产 dispatcher → SDK → 注入边界，不以单测模型或 bridge 的存在作为迁移证据。


## 55. 当前迁移实现约束

- CLI/GUI 可保留参数、文本、AppKit、视频、原子文件和静态目录依赖，但所有设备发现、status、prepare、单次 action、截图、元素、stop、诊断/trace 和 Live stream 均必须从 `PulsePhoneSDK` facade 进入。
- `PulsePhoneSDK` 内部在显式 bundle 绑定时校验主程序、Runtime、direct/core helpers、代码签名、contract catalog 和文件身份；每次连接在握手前校验 selected bundle 的文件身份，并在发送 hello 前通过 `LOCAL_PEERPID`/`proc_pidpath` 证明 Runtime peer 是同 bundle helper。
- GUI 的高频输入仍是包内适配：公共 session 提供 attachment、状态事件、强类型操作和受 geometry/ownership 约束的输入，生产 GUI 才能写本地 screenshot audit；外部消费者不能构造任意 operation/body。
