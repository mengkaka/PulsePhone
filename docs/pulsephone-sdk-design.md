# PulsePhone SDK：统一设备调用入口

> 2026-12-24 · Owner 确认的需求、设计取舍与分支交付标准。本文解释为什么做、做到哪里；不代表这些能力已经交付。
> **本次只允许在 `codex/pulsephone-sdk` 开发和验收。禁止主动合回 main；禁止解锁、删除、移动或回收 PulsePhone-sdk 工作树。**
> 这是对 [AGENTS.md](../AGENTS.md) 默认合并与清理流程的明确例外。完成后原地保留分支、工作树和锁，交给 owner 审查。不得改写 main 或其他工作树。

## 1. 背景与依据

基线为 PulsePhone-public 的 `main`，提交 `a64f975b61dca94274ccc10dd78f6be11552f8b0`。当前 Swift Package 只交付两个 executable。典型路径是 CLI → ClientCore → IPC → Runtime → Go Helpers；本机查询、截图、识别、Live 等并不都走单一路径。实际边界以代码和产品合同为准。

- [Package.swift](../Package.swift) 中 CLI、GUI、可执行入口均直接依赖部分底层模块。例如 [TapCommand](../Sources/PulsePhoneCLI/TapCommand.swift) 同时构造提交意图、解释终态、渲染 CLI 结果；[入口](../Sources/PulsePhoneExecutable/main.swift) 也承担 Live 启动接线。只包装命令行不能让这些行为真正共享。
- [现有生态设计](pulsephone-ecosystem-architecture.md) 已规划高层 API，不允许上层绕过目标校验、调度或生命周期。这次落实 SDK，不提前建设 MCP 或 Agent。
- 旧探索只读参考：`codex/pulsephone-execution-service-plan`，参考点 `36941bf6722c01b3a62c12d74cc615c05896321d`。按问题查该提交的 `docs/pulsephone-execution-service-migration-{plan,tasks}.md`、`Sources/PulsePhoneExecutionService/`、`Sources/PulsePhonePublicAPI/` 和相关测试。可用 `git show <ref>:<path>`，不要求通读历史台账。
- 旧方案已有共享服务、强类型操作、会话所有权与差异测试，但 SDK 交付和 Live 验收未闭环。借鉴设计、选择性复用经核实的代码和测试，不合并旧分支、不从它继续开发、不照搬其进度或验证框架。旧证据不证明新基线通过，尤其要保留之后的 Duo 修复和增量调试能力。

## 2. 用户诉求与成功标准

第三方 macOS Swift 工程应能像 CLI 一样获取设备、操作手机并取得可编程的结果，不需解析终端输出，也不需要了解 Runtime 如何工作。CLI 是 SDK 的长期生产消费者，而不是另一套平行实现。未来 MCP 负责协议映射，Agent 负责决策与任务组合，两者只消费同一个公共接口。

```text
CLI / GUI 的设备操作 / 外部 Swift 工程 / 未来 MCP 与 Agent
                         ↓
              PulsePhoneSDK（唯一公共入口）
                         ↓
          内部能力编排、ClientCore 与所需本机能力
                         ↓
          现有 IPC、Runtime、Helpers（按能力使用）
```

### 必须满足（Must）

1. 交付可独立引入的 Swift Package Library，运行时复用受支持的已安装 PulsePhone.app。外部进程不得假设自己就是该 App；不得通过运行 CLI、解析 JSON 或复制底层协议来操作设备。
2. CLI、GUI 及产品入口的设备执行路径必须经同一个 SDK。禁止 CLI/GUI 与 SDK 并列直连共享服务。展示或静态定义依赖可以保留，但不得用于绕过公共入口。用包依赖和自动化检查防止回退，覆盖入口接线和间接绕行。
3. 公共接口强类型，提供业务结果、必要的进度和可判别的错误，不公开裸命令、Wire、Helper、调度对象或内部回执。对外使用无需 `@testable`、私有导入或内部路径。保留 CLI 原有可观察行为，包括退出码、输出和错误细节。
4. 保留设备身份、准备、调度、权限、时限、并发、资源所有权及清理语义。区分未受理、确定失败、结果未知和等待结束但底层可能仍执行；不能将取消等待等同于设备操作已取消，不得重放未知结果。禁止为演示放宽身份或目标校验。
5. 不改变 GUI 窗口与视频体验。保留 Duo 活动屏及几何、捕获来源、触摸目标绑定至释放、切屏失效、窗口锚点等行为，参考 OBS-044～048；不能据此扩大 iPad 支持声明。

### 推荐方向（Should）与自主空间（May）

推荐 `import PulsePhoneSDK`、Swift Concurrency、显式绑定设备、单次操作无需手工管理连接、持续操作使用作用域会话或显式关闭。以下示例表达体验，不冻结方法签名，不能把示意代码当成已实现合同：

```swift
import PulsePhoneSDK

let phone = try PulsePhone()
let devices = try await phone.devices()
let device = try await phone.device(udid: targetUDID)
try await device.home()
try await device.tap(x: 0.5, y: 0.5)
let screenshot = try await device.screenshot()
try screenshot.pngData.write(to: outputURL)
```

接口命名、是否独立拆分执行模块、并发实现、类型复用、测试注入、迁移顺序由实施者根据真实代码决定。偏离推荐方案时简述依据和取舍即可；不要为臆测的扩展点新增公共抽象。先打通真实调用，再按风险扩大覆盖。

## 3. 能力与职责边界

| 范围 | SDK 负责 | 留在调用方或底层 |
| --- | --- | --- |
| 设备与环境 | 发现、选择、信息、状态、准备与进度、开发者服务、Runtime 管理与必要诊断 | Runtime 继续拥有调度与执行；CLI 处理参数及输出 |
| App、输入 | 列表、启动、安装与卸载、Home/Lock/音量等按键、触摸、手势、旋转、文本与键盘 | GUI 处理视图坐标和本机事件；保留既有目标/输入安全边界 |
| 屏幕、元素 | 截图数据和元信息、元素快照、必要的来源和几何 | 输出路径、格式展示由适配器处理，保持原文件写入安全与失败行为；Agent 负责下一步决策 |
| Live | 可复用的会话、状态订阅、连续输入、取消与清理、必要的捕获协作 | AppKit 窗口、菜单、视频展示、媒体资源和本机授权交互仍由 GUI/原模块承担 |
| 本机维护 | 只提取真正共享的设备能力 | help、版本展示、self install、skill 管理等无需强塞入设备 SDK |

P0 按现有 Command Matrix、CLI、GUI 和可执行入口核对真实范围；示例不是封闭的命令列表。纯展示与设备执行混合时拆分职责，不另设特权设备入口。**不做** MCP Server、自研 Agent、HTTP 服务、其他语言绑定、自带 Runtime 的 SDK、底层全面重写、新设备业务、无关历史 OBS 或 GUI 重设计。

## 4. 分阶段实施与退出条件

| 阶段 | 完成标志 |
| --- | --- |
| P0 合同 | 核实真实调用链、外部进程与 App 身份/路径约束、可复用旧实现和能力清单。先提交正式合同调整，再开始实质产品迁移。 |
| P1 最小完整调用链 | Library + 独立消费者跑通设备列表、信息、Home、Tap、截图及对应 CLI。实测 App 发现、显式路径、缺失或不兼容；验证真实手机，不以 mock 替代。 |
| P2 单次操作 | 按执行机制迁移其余设备、App、按键、触摸、手势和文本能力；每组同步切换真实 CLI，并验证成功与失败兼容。 |
| P3 复杂操作 | 完善截图及输出、元素、准备与进度、长耗时操作、Runtime/诊断、超时与取消。保留现有错误与清理边界。 |
| P4 Live 与 GUI | 会话、持续触控/键盘、订阅与 GUI 设备调用统一走 SDK。验证正常结束、取消、断连/重连、切屏、并发和释放；不重写展示层。 |
| P5 分支验收 | 删除重复路径，落实依赖约束、完整回归、独立消费者、可用真机验收和文档校对。提交分支成果、报告风险和待验项，在原处等 owner 审查，不合并、不删树。 |

P1 先排除真正的 SDK 交付风险：检查宿主不在 PulsePhone.app 内时的 App 定位、版本/身份、资源路径、已有 Runtime 复用、多版本或多调用者冲突。优先复用现有安全检查；不兼容或目标不明确时明确失败，禁止误接管。开发包显式定位与已安装包验证分开记证。共享机制变动后回归受影响的已迁移能力。

## 5. 文档与验证交付

- **P0**：更新 [PRD](pulsephone-prd.md)、[生态架构](pulsephone-ecosystem-architecture.md)、[TRD 入口](pulsephone-trd.md) 和受影响章节。`09` 已用于元素能力，建议新增 `pulsephone-trd/10-public-sdk.md`。写清公共接口、身份兼容、并发、超时/取消、资源所有权、依赖和验收合同。区分目标与实际交付状态。检查 Makefile 中对 products/targets 的现有限制，更新约束而不是禁用检查。
- **P1 起**：提供 `Examples/PulsePhoneSDKDemo/Package.swift` 及可运行示例，它是独立 Swift Package，不是主包内部 target。仅依赖公开产品；再将消费者置于仓库外以独立构建目录验证，不依赖未跟踪文件或主包缓存。示例明确目标设备，写操作须主动指定，不自动操作任意手机。
- **P5**：交付 `docs/sdk/README.md`、示例说明与必要的 README 链接；核验调用示例和合同。将本文精简为背景与取舍，长期技术事实归入正式 PRD/TRD，不并行维护两套规范。
- 使用仓库增量流程：`umask 022`，按影响范围运行 `make quick SWIFT_FILTER=...` 等定向测试；需要真实 App 时 `make dev`，需要 Live 时仅对确认目标执行 `make dev-live UDID=...`。共享身份、协议、并发和清理改动需扩大回归。复用既有测试，补关键兼容差异和负例，不新建庞大回放平台或第二套 registry。
- 最终在**本 feature 工作树**的 clean commit 上执行 `make build`、`make check` 和必要的产品入口及真机验证。记录精确提交、环境、采用的 App、测试结果、证据位置与限制。不得将分支结果描述成 main 集成结果或正式发布证据。
- 设备操作前重新核对设备和本机进程，遵守设备技能、隐私与授权要求。只执行已明确目标、非破坏性的测试；敏感、不可逆、真实数据变更、系统授权或必须的物理操作先找 owner。截图按仓库规则私密保存，禁止提交设备标识或敏感日志。缺设备时推进其余工作，显式保留 `notTested`，必要验收未做不能宣布全部交付。

## 6. 连续开发与恢复协议

1. 仅在本工作树维护一份未跟踪的 `docs/TEMP_SDK_MIGRATION_TODO.md`，禁止提交。写当前状态而非开发日记：前 15 行含阶段、最近提交、未提交变动、阻塞与唯一下一动作。其后为阶段表、能力组覆盖（SDK/CLI/GUI/测试）、仍有效决策、未决问题、验证摘要及恢复入口。建议总计 ≤250 行，保留必要风险与证据，日志留在构建目录。
2. 开始阶段、完成能力组、形成重要决策或提交、遇到阻塞、完成关键验证、主动压缩或交接前更新。连续开发约 30–45 分钟没有其他检查点时补一条当前状态；替换过时内容，不追加流水账。独立可用阶段及时提交，禁止把实验日志当合同。
3. 恢复时先读 AGENTS、检查工作树路径/分支、`git status --short`、`git log -5 --oneline`、相关产物和测试、非 resolved OBS 及相关 DV；再读本文边界、临时进度和当前正式合同。核对实际差异后从唯一下一动作继续。冲突以 owner 最新明确指示、真实代码和有效证据为准。临时文件缺失时按提交与差异重建；不重复全项目审计或无效重跑。
4. 临时文件只在开发期间使用。若 clean 验证需要，可临时移到本树已忽略的 `.pulsephone-local/`，验后未完成则恢复。最终交付前按 AGENTS 删除临时 todo，保留正式文档、提交、证据和最终交接摘要。删除临时文件不等于删除工作树。
5. 确认的新产品缺陷按 [OBS](OBSERVED_ISSUES.md) 处理，未能激活的验证按 [DV](DEFERRED_VALIDATION.md) 处理；不要把失败归为未测。缺少人工条件只暂停相关项，独立继续其余可做工作。需变更 Must、引入重要依赖、改变分发或破坏兼容性时先询问 owner。

**停止边界**：只交付本地 feature 分支。不得自行合入 main、更新 main 引用、解锁或删除本工作树、清理其他工作树、推送、发版、改正式版本号、正式打包/签名/公证、覆盖全局安装或激活可选高保障。最终报告提交、通过/失败/未测、复验方法和剩余风险；不因时间估计而缩减范围或虚报完成。
