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

`appPath` 必须是真实 `PulsePhone.app` bundle；SDK 会校验 bundle identifier、主 executable、同 bundle 的 `PulsePhoneRuntime` 和 direct helper。缺失、替换、错误 bundle 或不兼容 Runtime 会 fail closed。写操作必须提供明确 canonical UDID，不会自动选择任意手机。

坐标、手势、旋转、文本和 IPA 路径会在 SDK 边界先做与产品一致的 canonical normalization。截图结果还公开 `format`（当前固定为 `png`）、`sha256`、`source` 和可选 `connectionEpoch`。取消只停止调用方等待，不把底层设备操作改写成已取消；若 Runtime 已接受或状态无法确定，SDK 抛出 `cancelled`/`outcomeUnknown`，调用方不得重放未知结果。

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

`PulsePhoneElementSnapshot` 保留 canonical JSON、capture SHA-256、像素尺寸和 snapshot generation；`.png` 请求才会返回 annotation PNG。`prepare(onProgress:)` 使用同一进度投影。截图的 `connectionEpoch` 可能为 `nil`，只有 Runtime 明确提供并通过校验时才填充。

`PulsePhoneDevice` 还投影 Runtime status、stop-if-idle、诊断/trace 记录；这些能力遵循 existing-only、per-device ownership、cleanup 和不重放边界。`PulsePhoneSession` 的连续输入仅接受本 session 的 attachment、connection epoch、geometry revision 和 stream cleanup；它不会监听宿主键盘或申请 TCC。
