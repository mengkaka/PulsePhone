# PulsePhone SDK

`PulsePhoneSDK` 是 PulsePhone 的公开 Swift library。外部 macOS Swift 工程必须显式绑定一个受支持的、已安装的 `PulsePhone.app`，再通过强类型 API 发现设备和执行操作；不需要启动 CLI、解析 JSON 或复制 Runtime 协议。

## 最小调用

```swift
import PulsePhoneSDK

let phone = try PulsePhone(appPath: "/Applications/PulsePhone.app")
let devices = try await phone.devices()
let device = try await phone.device(udid: targetUDID)
try await device.home()
try await device.tap(x: 0.5, y: 0.5)
let screenshot = try await device.screenshot()
try screenshot.pngData.write(to: outputURL)
```

`appPath` 必须是真实 `PulsePhone.app` bundle；SDK 会校验 bundle identifier、主 executable、同 bundle 的 `PulsePhoneRuntime` 和 direct/core helpers。缺失、替换、错误 bundle 或不兼容 Runtime 会 fail closed。写操作必须提供明确 canonical UDID，不会自动选择任意手机。

坐标、手势、旋转、文本和 IPA 路径会在 SDK 边界先做与产品一致的 canonical normalization。坐标仅接受 [0, 1] 内可用至多 18 位小数表达的值；例如 `1e-6` 会按 `0.000001` 处理，不舍入越界或超精度值。截图结果还公开 `format`（当前固定为 `png`）、`sha256`、`source` 和可选 `connectionEpoch`。取消只停止调用方等待，不把底层设备操作改写成已取消；发送前取消可返回 `cancelled`；提交后因断连、中断或损坏回复未取得终态时返回 `outcomeUnknown`，等待超时保留 `timedOut`。已取得的有效终态按原结果投影。三类错误都保守标记 `runtimeMayContinue=true`，并不证明设备仍在执行，也不允许自动重放。

可运行独立示例和说明位于 `Examples/PulsePhoneSDKDemo/README.md`。它只依赖 `PulsePhoneSDK` product；正式真机验收仍需要 owner 指定的已安装 App、目标 iPhone 和权限条件。

## 元素快照与准备进度

```swift
let snapshot = try await device.elementSnapshot(format: .json) { progress in
    print(progress.phase, progress.fraction ?? 0)
}
let tree = snapshot.jsonData

let annotated = try await device.elementSnapshot(format: .png)
try annotated.annotationPNGData?.write(to: annotationURL)
```

`PulsePhoneElementSnapshot` 保留 canonical JSON、capture SHA-256、像素尺寸和 snapshot generation；`.png` 请求才会返回 annotation PNG。`prepare(onProgress:)` 使用同一进度投影。准备请求在连接和握手等待期间可取消，hello 等待上限为 5 秒；显式准备的业务终态等待不受该上限约束。截图的 `connectionEpoch` 可能为 `nil`，只有 Runtime 明确提供并通过校验时才填充。

## Runtime 与 Live

- `openSession()`、`prepare()` 和 `startRecording(.diagnostics)` / `startRecording(.trace)` 使用 `ensureRunning`，可以按需启动同一安装的 Runtime。开始与停止录制应配对。
- `runtimeStatus()` 和 `stopRecording(_:)` 只访问现有 Runtime（`existingOnly`）。socket 不存在或拒绝连接时，状态返回 `nil`；不要将身份或兼容性失败当成不存在。
- `stopRuntimeIfIdle()` 不启动 Runtime，也不接管不兼容的 generation。已停止时返回 `alreadyStopped`（`commitState=notCommitted`）；实际停止返回 `stopped`（`committed`）。仍忙时不能强停。`session.close()` 只清理自身资源，不负责停止共享 Runtime。

`PulsePhoneSession` 的连续输入仅接受本 session 的 attachment、connection epoch、geometry revision 和 stream cleanup；它不会监听宿主键盘或申请 TCC。每次手势前读取 `state()`。首次或重连后 revision 为 0 时，`withPointer` 会让 Runtime 从设备确认调用方提供的逻辑尺寸和方向，确认不符则拒绝，无需 GUI 预热。
