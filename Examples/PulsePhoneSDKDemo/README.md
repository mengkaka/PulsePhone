# PulsePhoneSDKDemo

独立 Swift package，仅依赖根包公开的 `PulsePhoneSDK` product。运行前显式提供受支持的 `PulsePhone.app` 路径；第二个参数才是明确的 canonical UDID。示例默认只做非破坏性 `device.info`、`status`、`home`、`tap`、截图和元素快照演示，不自动选择设备；请在已授权的测试设备上运行。

```sh
swift run --package-path Examples/PulsePhoneSDKDemo PulsePhoneSDKDemo \
  /Applications/PulsePhone.app <canonical-udid>
```

需要准备能力时，由调用方明确请求 `device.prepare()`；SDK 不把取消等待改写成设备操作已取消，也不自动重放未知结果。生产 GUI 的持续输入仍使用 `PulsePhoneSession` 的 attached geometry/ownership API，外部调用方不得使用底层 Runtime、Wire 或 Helper。
