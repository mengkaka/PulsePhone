# PulsePhoneSDKDemo

独立 Swift Package，仅依赖根包的 `PulsePhoneSDK` product。显式传入受支持的 `PulsePhone.app` 绝对路径，默认只列出设备数量；再给 canonical UDID 时读取该设备的系统信息，不打印设备名称或标识。不会自动选择目标。

```sh
swift run --package-path Examples/PulsePhoneSDKDemo PulsePhoneSDKDemo \
  /Applications/PulsePhone.app "$UDID"
```

仅在已授权测试机上追加以下**一个**选项；两者都会发送一次 Home：

- `--home`：调用 `device.home()`。
- `--cold-live-home`：仅用于独占的冷启动验证。先确认没有 GUI owner、目标 Runtime 或其他并发宿主。示例用 `runtimeStatus()` 检查，已有 Runtime 时拒绝执行。随后 `openSession()` → `attach()` → `perform(.home)` → `close()`；正常关闭后另行请求 `stopRuntimeIfIdle()` 并复查 Runtime 不存在。会话关闭本身不等于停止 Runtime。

示例不做自动准备或重试；若中断或报错，先核对 `runtimeMayContinue`、目标状态和资源清理情况，不要重放未知结果。更多 API 见 [SDK 说明](../../docs/sdk/README.md)。
