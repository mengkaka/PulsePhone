# PulsePhone Deferred Validation

本文档是 PulsePhone 当前暂缓验证事项的唯一状态台账。它记录尚未观察到产品失败，但由于设备、主机、权限、人工配合、外部凭据或可选交付配置未激活而不能完成的验证。

本文档不替代 PRD、TRD、测试定义或历史证据。PRD/TRD继续定义必须验证什么；本文只说明当前为什么没有执行、何时恢复以及未执行会限制哪些声明。

## 1. 与 Observed Issues 的边界

```text
尚未执行，不能判断通过或失败
  -> DEFERRED_VALIDATION.md

已经复现失败或存在可信失败证据
  -> OBSERVED_ISSUES.md
```

暂缓项条件满足后，不得直接移动成Observed Issue。正确流程为：

```text
deferred -> ready -> verifying
  +-> verified                   # 验证通过，不创建OBS
  `-> convertedToIssue           # 验证失败，创建或关联OBS
```

命中本文件中的精确场景时，Agent可以跳过该次验证并继续其他可执行工作，但必须保持`notTested`事实，不得标记通过、删除合同、扩大`actuallyVerified`或声称相应设备/环境受支持。

## 2. 状态定义

| 状态 | 含义 |
| --- | --- |
| `deferred` | 前提尚不具备，当前不执行。 |
| `ready` | 激活条件已经满足，可以领取验证。 |
| `verifying` | 正在按PRD/TRD执行验证。 |
| `verified` | 验证通过，已记录精确环境、结果和证据。 |
| `convertedToIssue` | 验证失败，已经创建或关联`OBSERVED_ISSUES.md`条目。 |
| `retired` | PRD/TRD经正式变更删除了该要求或支持声明。 |

只有`verified`和`retired`是关闭状态。`deferred`不是通过，`convertedToIssue`必须由对应OBS继续闭环。

## 3. 当前索引

| ID | 暂缓验证 | 范围 | 状态 | 激活条件 |
| --- | --- | --- | --- | --- |
| `DV-001` | Apple notarization与外部分发凭据 | Optional High-Assurance / external distribution | `verified` | 0.2.7 build 1 已通过签名、公证、staple、Gatekeeper、归档、全局安装、`iPad8,1` 正式包验收与 GitHub 下载一致性验证；未来candidate须重新验证 |
| `DV-002` | clean macOS、可搬移安装与无开发环境运行 | Optional High-Assurance | `deferred` | 提供可重置clean macOS 14 arm64主机或VM |
| `DV-003` | 两台并发USB iPhone与错目标安全矩阵 | Optional High-Assurance / target safety extension | `deferred` | 至少两台设备可稳定同时连接并允许执行受控多设备场景 |
| `DV-004` | legacy、iOS 17.x与broad OS exact-build矩阵 | Optional High-Assurance / compatibility extension | `deferred` | 对应设备在执行窗口可用；broad claim具备固定lower/intermediate/upper slots |
| `DV-005` | 依赖许可证、Developer Support source/use与TSS授权审查 | External distribution | `deferred` | authorized owner完成exact material/use-scope审查和attestation |
| `DV-006` | Camera、Microphone、Input Monitoring完整TCC重置矩阵 | Optional High-Assurance | `deferred` | 提供允许重置TCC的账号、主机或VM snapshot |
| `DV-007` | approved source、TSS、online/offline/cache-hit受控网络矩阵 | Optional High-Assurance | `deferred` | 提供受控网络、egress和真实Apple/source访问窗口 |
| `DV-008` | 性能三轮baseline、阈值批准与freeze | Optional High-Assurance | `deferred` | final candidate/scope稳定并由owner批准machine-generated threshold template |
| `DV-009` | durable EvidenceStore、release flow、retention与hold | Optional High-Assurance | `deferred` | owner激活高保障流程并重新确认或提供受控store、容量和保留策略 |
| `DV-010` | 实体USB detach/reconnect、重启与Stream generation连续性 | Extended device validation | `convertedToIssue` | 实体detach/reattach已失败并创建`OBS-016`；由该OBS继续闭环 |
| `DV-011` | rare orientation reachability | Extended GUI validation | `deferred` | 目标App/设备可稳定到达对应方向 |
| `DV-012` | Alpha/Beta/Formal长时运行、重复拔插和最终发布证据 | Optional High-Assurance | `deferred` | owner显式激活完整profile且`DV-001～009`所需前提满足 |
| `DV-013` | 完整实体command、text与IPA oracle矩阵 | Extended device validation | `deferred` | 对应设备、可控前台状态、测试文本和测试IPA在集中窗口可用 |
| `DV-014` | 不同显示器缩放与window chrome/min-width组合 | Extended host display validation | `deferred` | 提供明确的显示器、scale和窗口chrome组合 |
| `DV-015` | OmniParser增强协议、资源与大样本端到端矩阵 | Element external service validation | `deferred` | baseline `/parse/` 由OBS-028实现；owner激活未来版本化协议、资源和大样本验证 |
| `DV-016` | Element批准数据集、Apple private分发与跨主机资源矩阵 | Element release/accuracy validation | `deferred` | owner批准真实数据集和隐私流程，并提供目标macOS主机矩阵、分发决定及受控资源场景 |
| `DV-017` | Go helper 迁移的能力与外部分发闭环 | Python-to-Go P0/P1 package closure | `deferred` | 提供受控签名IPA/profile、legacy/modern设备、personalized资产/TSS窗口、实体reconnect与外部分发环境 |
| `DV-018` | 0.2.4全局生产包在iOS18.7.8的前台覆盖安装与Lock补验 | Exact candidate device acceptance | `deferred` | 00008101-000928EC3E38001E重新出现在USB列表且可运行ENV Probe |
| `DV-019` | 高位ECID设备在正式包上的`device prepare` | Extended device validation | `deferred` | 提供一台`UniqueChipID`高位（无符号值不小于2^63）的iOS 17+ USB设备 |
| `DV-020` | iPad目标兼容矩阵：`iPadOS 14–16` legacy route 与其余未测 iPad 机型 | Target compatibility / device class extension | `deferred` | `iPad8,1`（iPadOS `26.7.3`）modern route 开发包全矩阵及 `0.2.7 (1)` 正式签名公证包验收均已通过；剩余范围需提供 iPadOS 14–16 或其他机型 iPad |
| `DV-021` | Duo 折叠外屏与切屏后 Live 边缘手势 | Extended device validation | `verified` | 2026-12-24，用户确认同一 Live 内展开、折叠、再展开及普通触控均通过 |

## 4. 暂缓项

### DV-001 Apple notarization与外部分发凭据

- 合同引用：PRD交付范围；TRD 08 §35～§36、§42；`OPTIONAL_HIGH_ASSURANCE_VALIDATION.md` §4。
- 历史来源：已封存TODO `EXT-001`、`M3-009`。
- 当前状态：`verified`。2026-10-14 owner明确授权构建并发布0.2.3 build 1；本次使用历史Developer ID证书与已配置的keychain profile完成外部分发验证，没有激活完整Optional High-Assurance profile。
- 精确candidate：source commit `b9edad5f63a376319b54240b658539570d58bbfa`，version `0.2.3`、build `1`，macOS arm64；archive SHA-256 `a8f4c638e57d9a637dc14999b2c8183a8fd17bb423937847a522303dc917242a`。
- 已通过：Developer ID/hardened runtime/secure timestamp签名、Apple notarization Accepted（submission `6a7757ec-c4f2-425c-bcd4-9fd949d1e08e`）、staple及validate、deep/strict codesign与Gatekeeper `Notarized Developer ID`。ZIP解压后的文件hash/mode与签名staging一致，版本与CLI help smoke通过。
- 证据：`build/evidence/release-0.2.3-build1/`中的`release-result.json`、`release-app.log`、`archive-validation.log`、`verification.json`及`release-notes.md`；发布tag `v0.2.3`。
- 声明边界：只关闭上述exact candidate的签名/公证/归档验证，不代表clean host、扩展OS矩阵或最终Formal profile全部通过；未来candidate须重新执行本项验证。
- 通过条件：对exact candidate完成签名、公证、staple、Gatekeeper和byte identity验证并保存允许的证据。

- 0.2.4生产包追加验证：source `d5b0a71d0569d97db8e308c4e334dc10bad5709b`、build 1，archive SHA-256 `da9674a37be642e9b26166ad04d66a7420022127446e677d4ce542cc2f140ac6`，notary submission `5a784db9-85db-4623-a4c4-3292edb3fdba` Accepted；Developer ID/hardened runtime/timestamp、staple、Gatekeeper、ZIP与全局installed的byte/mode identity均通过。证据`build/observations/foreground-install-lock-20261016/`。本轮只构建并本机全局安装，没有创建外部发布tag或上传GitHub Release。

- 2026-12-23 外部分发复验：`v0.2.5` build 1，source `c5302b8840c7f0ea85771e6a12e9948556ac7d87`，macOS arm64，ZIP SHA-256 `7f2f31138eb28896f26298ba7d7d4d8270a0d875db0aeaa097c4bfbd4b1c7926`，Apple submission `309dd430-648e-4aa2-9a3c-abdef91a4a41` Accepted。4 个 Developer ID 签名、时间戳、hardened runtime、staple 和 Gatekeeper 通过；解压与全局安装分别对照签名 staging 的 140 个节点，内容和权限一致。GitHub Latest 的 ZIP 和校验文件下载后与本机逐字节相同。
- 同一源码 `make check` 320.61 s（Swift 主轮 1112 通过、5 跳过），产品入口与性能测试共享一次冷构建，检查前后的正式计数及 staging 抽检文件不变。独立正式候选通过 44 项入口及 Runtime health。全局 0.2.5 (1) 在 Duo iOS 27.3 (24C69) 验证设备信息、外屏 1398×2034 PNG、开发镜像 ready 和 Runtime 停止；不替代 OBS-044～047 的开发包交互验收，不扩大到 iPad、clean host 或完整高保障矩阵。证据：`build/evidence/release-0.2.5-build1/` 内 `check.log`、`before.sha256`、`preflight.json`、`notary.json`、`result.json`、`archive-validation.log`、`installed-validation.log`、`device-smoke.json` 和 `github.json`。

- 2026-12-24 外部分发复验：`v0.2.5-build2`，source `59edef0457466e567b1bb40458210627554c91cc`，macOS arm64，ZIP SHA-256 `24968b427cd630bc0b95c5d1301f22da58b3927171b3193aa38fd48144de8884`。Apple submission `3893b51a-e1f0-46ce-84fe-3b6b3704c9dd` Accepted。4 个 Developer ID 签名、时间戳、hardened runtime、staple 和 Gatekeeper 通过；解压后 140 个节点的内容和权限与签名 staging 一致。已核对 GitHub Latest、远端 tag 指向和附件摘要，回下载 ZIP 及 `.sha256` 与本地逐字节一致，保留原 `v0.2.5`。
- 同一源码 `make build` 与 `make check` 通过（5 项条件性测试跳过）；正式候选与签名归档解压后均通过 44 项入口和 Runtime health。证据：`build/evidence/release-0.2.5-build2/` 下 `check.log`、`preflight.json`、`notary.json`、`result.json`、`archive-validation.log`、`signed-product-matrix.log`、`signed-runtime-health.log`、`github.json`、`download/`。未覆盖本机全局安装；Duo 手势实测见 DV-021，仅针对开发包，不计为正式包真机验证。

- 2026-12-24 外部分发复验：`v0.2.6` build 1，source `014b9c22457b675485962658284a89e4d933d60f`，macOS arm64，ZIP SHA-256 `20af08ae58b4fb3f8a983ffd68beb7125cac170ab507fc8cc6af64ee36edb384`，Apple submission `5305fc89-a7ea-4077-8b87-286380b1ed29` Accepted。4 个 Developer ID 签名、时间戳、hardened runtime、staple、Gatekeeper 通过；解压包和全局安装各 140 个节点的内容与权限均匹配签名 staging。GitHub Latest、远端 tag 指向和附件摘要已核对；回下载 ZIP 及 `.sha256` 与本地逐字节一致。
- 同一源码 `make build`、`make check` 通过（Swift 主轮 1138 通过、10 跳过，另 29 通过）。主轮含测试包 44 项入口。正式候选与签名归档分别验证 37 条 CLI 路由、6 个帮助入口和独立 Runtime health，不重复执行日志清理。签名归档补验主轮跳过的 5 项 SDK 安装测试及 Runtime health；全局安装与归档均通过 Swift Demo 发现设备，安装未终止进程。4 项独占真机测试未运行，双机听音见 OBS-060，非正式包真机控制验证。证据：`build/evidence/release-0.2.6-build1/` 中的 `check.log`、`preflight.json`、`notary.json`、`result.json`、`archive-validation.log`、`signed-sdk.log`、`installed-validation.log`、`github.json`、`download/`。

- 2026-12-26 外部分发复验：`v0.2.7` build 1，source `4b307d443450bb99bf675befdd95303085cf232d`，macOS arm64，ZIP SHA-256 `0b3a306cac5cbcc0b3f38c0b20a2edfe358505f59b9e9a5f22f97e7e83928652`，Apple submission `4296191a-f5b6-4d3d-a91e-3e47098002c6` Accepted。4 个 Developer ID 签名、时间戳、hardened runtime、staple、Gatekeeper 通过；解压包与全局安装 `~/Applications/PulsePhone.app` 各 140 个节点的内容与权限均与 staging 逐字节一致。GitHub Latest（`v0.2.7`）回下载 ZIP 及 `.sha256` 与本地逐字节一致。
- 同一源码 `make build` 与 `make check` 0 失败通过（`check.log` SHA-256 `3b01b2c4f19ff70c1c164e581a5e67660e930a25db4dbf016e187087ac5134aa`）；签名归档补验 5 项 `SDKInstallationTests` 及独立 Runtime health 通过。本机全局安装的 `0.2.7 (1)` 在 `iPad8,1`（iPadOS `26.7.3` build `23H131`）完成无 `--udid` 默认选中冒烟（`version`/`devices`/`device info`/`status`/`device prepare`/`screenshot`/`text cursor`/`live`）以及 owner 正式包 Live 人工验收（点触/边缘手势、Audio Preview、Rotate 及开启系统输入监控后的 Keyboard Capture 全部通过）。证据：`build/evidence/release-0.2.7-build1/` 中的 `build.log`、`check.log`、`package.json`、`result.json`、`notary.json`、`archive-validation.log`、`signed-sdk.log`、`signed-runtime-health.log`、`install.json`、`installed-validation.log`、`ipad-*.json`、`github.json`、`download/`。

### DV-002 clean macOS、可搬移安装与无开发环境运行

- 合同引用：PRD §19；TRD 08 §35、§40～§42；Optional profile §4～§5。
- 历史来源：已封存TODO `EXT-002`、`M3-011`、`M3-015`、`M3-020`。
- 当前原因：开发主机不能替代可重置clean macOS 14 arm64环境。
- 允许跳过：clean install、upgrade、`/Applications`、用户目录、含空格路径、no-Xcode/empty-cache和TCC-reset组合。
- 不得声明：不得把开发机或source-tree测试扩大成clean-machine兼容性。
- 通过条件：exact packaged candidate在clean host上不依赖Homebrew、system Python、开发venv、caller cwd或未声明本机状态完成规定矩阵。

### DV-003 两台并发USB iPhone与错目标安全矩阵

- 合同引用：PRD target safety；TRD 06 target/source binding；TRD 08 `T-001`。
- 历史来源：私有归档仓库中的 `EXT-003` 历史记录与设备盘点。
- 当前原因：历史执行中曾短暂同时观察到两台wired iPhone，但没有形成稳定可重复的两台并发实体oracle；设备曾被枚举不等于多设备场景已经验证。
- 允许跳过：同名、并发、source/control交叉、detach一台后另一台持续工作的实体矩阵。
- 不得声明：不得声称多设备实体安全已验证；模型/进程测试不能替代实体结果。
- 通过条件：至少两台USB iPhone上证明canonical UDID、视频source、Runtime和input始终同目标，错误或歧义时fail closed。

### DV-004 legacy、iOS 17.x与broad OS exact-build矩阵

- 合同引用：PRD兼容范围；TRD 03 Developer Support；TRD 08 `T-004`、`T-005`、`T-021`。
- 历史来源：私有归档仓库中的 `EXT-004`、`M3-019` 历史记录与 2026-07-17 设备快照。
- 当前原因：2026-08-02 已在 iOS 16.3.1 (`20D67`) 上使用 exact approved catalog entry 和
  selected Xcode `DeviceSupport/16.1` 完成 classic prepare ready/alreadyReady、真实 screenshot PNG 与
  DVT launch 正向闭环；`OBS-023` 已关闭。iOS 14.4.2 (`18D70`) 仍没有 exact approved 14.4 DDI，
  因而Developer Support范围只完成 classic route 与 typed unavailable 负向验证；同一exact build已
  完成不依赖DDI的Installation Proxy卸载、缺失错误和恢复安装闭环。iOS 17.x boundary/intermediate
  和完整lower/intermediate/upper range slots仍未提供。iOS 26.5.2 (`23F84`) 已完成modern prepare、
  screenshot、launch及相同卸载/恢复安装对照，但不能替代上述缺失槽位。
- 允许跳过：未提供device/build的physical command、DDI和broad range验证。
- 不得声明：只允许声明实际记录的 exact device/OS build/capability；iOS 16.3.1 的正向结果不得
  外推全部 legacy 范围，iOS 14.4.2 的 typed unavailable 也不能改写成正向通过；iOS 26.5.2 结果
  不得外推整个`iOS 17+`范围。
- 通过条件：按目标claim建立固定lower/intermediate/upper exact-build证据；验证失败时创建对应OBS，设备缺失继续保持`deferred`。

### DV-005 许可证、Developer Support source/use与TSS授权审查

- 合同引用：PRD分发范围；TRD 08 §35.2～§35.3、`T-003`、`T-019`～`T-021`。
- 历史来源：已封存TODO `EXT-005`、`M3-010`、`M3-020`。
- 当前原因：GPL/source availability、approved Developer Support source/use和TSS egress需要authorized owner作精确材料审查，Agent不能自行给出法律授权结论。
- 允许跳过：外部分发legal attestation和依赖材料最终批准。
- 不得声明：不得声称许可证、再分发权、Developer Support来源或TSS使用已经获得法律批准。
- 通过条件：authorized owner对exact component/version/hash/use scope形成可审计决定；真实产品失败另建OBS。

### DV-006 Camera、Microphone、Input Monitoring完整TCC重置矩阵

- 合同引用：PRD live权限降级；TRD 06 GUI/TCC；TRD 08 `T-008`。
- 历史来源：私有归档仓库中的 `EXT-006`、`M3-015` 历史记录与签名/TCC 证据。
- 当前原因：当前开发账号的既有授权可以验证正常路径，但不能替代可重复的deny/revoke/regrant和clean attribution矩阵。
- 允许跳过：当前不可重置TCC状态下的deny、revoke、regrant和迁移组合。
- 不得声明：不得把一次authorized状态扩大成所有TCC生命周期已验证。
- 通过条件：在签名身份稳定的packaged app上分别验证Camera、Microphone、Input Monitoring的notDetermined/denied/authorized/revoked及重启投影。

### DV-007 approved source、TSS与受控网络矩阵

- 合同引用：TRD 03 §14～§17；TRD 08 §35.3、`T-019`～`T-021`。
- 历史来源：已封存TODO `EXT-007`、`M3-020`。
- 当前原因：缺少可重复控制的online、offline、cache-hit、selected-Xcode、TSS和source-egress环境。
- 允许跳过：当前无法机械建立的网络分支与外部服务状态。
- 不得声明：不得把一次成功下载或现有cache扩大成完整online/offline/TSS支持。
- 通过条件：按exact catalog/source/hash和egress allowlist执行成功、失败、offline、cache与完整性矩阵。

### DV-008 性能baseline、阈值批准与freeze

- 合同引用：PRD性能边界；TRD 08 §37、`T-018`。
- 历史来源：已封存TODO `EXT-008`、`M3-012`、`M3-014`～`M3-016`。
- 当前原因：默认交付只要求有界诊断，不预填发布SLA；正式threshold必须基于final candidate/scope和三轮可比baseline，由owner批准。
- 允许跳过：高保障性能阈值、freeze和Formal cohort判定。
- 不得声明：不得把deadline、单次样本或Agent选择的数字称为发布性能SLA。
- 通过条件：tool生成完整scope/rule模板，三轮valid baseline同candidate可比，owner批准阈值并完成freeze验证。

### DV-009 durable EvidenceStore、release flow、retention与hold

- 合同引用：TRD 08 §36～§42；Optional profile §4～§7。
- 历史来源：已封存TODO `EXT-009`、`M3-013`～`M3-017`；历史`PulsePhoneEvidenceStore`尝试。
- 当前原因：历史外部root/binding曾被配置并用于旧M3 attempt，但当前没有激活的新release flow，也没有重新确认其容量、备份、retention owner、长期只读解析和最终hold/publication条件。默认交付不要求继续维护该store。
- 允许跳过：Alpha/Beta/Formal store、selection、WAL、hold、final dist lineage。
- 不得声明：不得把仓库`build/`、临时目录或历史store记录当作当前Formal Release证据。
- 通过条件：新flow从第一条记录起使用同一可解析durable binding，并完成retention、hold、fetch、validation和最终dist byte identity。

### DV-010 实体USB detach/reconnect、重启与Stream generation连续性

- 合同引用：PRD lifecycle/recovery；TRD 04、TRD 06；TRD 08 `T-001`、`T-007`、`T-020`、`T-021`。
- 历史来源：`OBS-007`已完成默认范围的generation/service/cleanup修复；其USB detach/reconnect关闭场景此前保持`notTested`。
- 转换记录：2026-07-27 owner提供实体拔插窗口后，packaged Live在detach/reattach中恢复了新AVFoundation source epoch，但Runtime没有建立新connection epoch或Helper generation；GUI pointer以`geometryUnavailable`失败，CLI swipe以`capabilityUnavailable`失败，旧Helper成为defunct且manifest停留在旧记录。
- 当前归属：已创建High `OBS-016`承接Runtime USB monitor、epoch、Helper lifecycle、GUI/CLI control恢复、自动化和至少三次实体reconnect闭环。本条保持`convertedToIssue`，不再作为允许跳过的未执行验证。
- 剩余边界：设备reboot/remount尚未单独执行；只有`OBS-016`关闭后仍未提供该额外场景时，才可创建更窄的新Deferred Validation，不得用它隐藏已经确认的detach/reattach失败。

### DV-011 rare orientation reachability

- 合同引用：PRD live geometry；TRD 06 §26～§27；TRD 08 `T-006`、`T-014`。
- 历史来源：`OBS-006`已完成默认portrait/landscape/fullscreen/windowed实体闭环；Reachability、不可达upside-down和额外显示器缩放此前保持`notTested`。
- 当前原因：方向是否可达取决于iOS和前台App，当前没有稳定覆盖Reachability或等价App中的全部实际可达/不可达方向。
- 允许跳过：当前目标App不能稳定进入的orientation。
- 不得声明：不得把portrait和两个landscape结果扩大成所有App和所有方向。
- 通过条件：在可控App/设备中验证reachable与unsupported分支、窗口恢复和current geometry输入；失败时重新打开`OBS-006`或创建更精确OBS。

### DV-012 Alpha/Beta/Formal长时与最终发布证据

- 合同引用：TRD 08 §36～§42；`OPTIONAL_HIGH_ASSURANCE_VALIDATION.md`。
- 历史来源：已封存TODO M3 owner-activated branch和历史M3-013 attempts。
- 当前原因：该profile从未被owner重新显式激活；完整流程同时依赖设备、主机、凭据、网络、threshold和durable store。
- 允许跳过：30分钟+5次、2小时+20次、8小时+50次x3以及最终release hold/publication。
- 不得声明：不得把Default Product Delivery称为External Beta、Formal Release或完整高保障验证通过。
- 通过条件：owner明确激活新profile和scope，建立新的执行计划/Goal，并从clean candidate按当前TRD重新运行；不得恢复已封存TODO或拼接历史失败attempt。

### DV-013 完整实体command、text与IPA oracle矩阵

- 合同引用：PRD Product Action矩阵；TRD 06 §25～§27；TRD 08 `T-006` device-command和text/IPA实体cases。
- 历史来源：默认交付已经对当前iPhone闭合核心live、pointer、keyboard和部分toolbar/CLI动作，但没有把全部22-row实体command oracle作为同一current candidate完整运行。
- 当前原因：完整矩阵需要受控设备前台状态、可观察结果、测试文本、测试bundle/IPA和集中人工观察；当前未作为默认交付硬门槛执行。
- 当前精确范围：`OBS-017`已在source `dfe7c8d`的fresh packaged candidate上用受控unsigned IPA完成CLI与GUI的AFC/InstallationProxy committed rejection矩阵；`OBS-024`进一步在source `7bacda5`上使用受控签名IPA，于iOS 14.4.2 (`18D70`)和iOS 26.5.2 (`23F84`)完成`app.install`成功、`app.uninstall`成功、`appNotInstalled`及恢复安装oracle。其余公开command row和其他exact-build组合仍未作为同一current candidate完整执行。
- `launch --env`扩展（2026-10-14）：源码`9fa73a9`已合入`main`，实现CLI→Runtime→DVT/CoreDevice传递，并通过147项相关Swift模块回归（独立SwiftPM harness使用原生产模块、复制的测试与fixture，避开GUI构建）、Go全量测试、7项Python registry测试、generated校验与current合同校验；Runtime executable target可构建。证据在`build/observations/launch-environment-20261014/`。完整`make build`仍被`ProductionSampleBufferDisplay.swift:68`的Swift并发编译错误阻断，`make check`的doctor要求Go 1.26.2而本机为1.26.8。环境变量的packaged/实机生效状态为`notTested`：尚未提供可在App内读取并显示进程environment的受控签名测试App；既有launch正向证据不覆盖本扩展。下一次具备测试App、approved Developer Support和可构建candidate时，分别在legacy和modern设备验证重复覆盖、空值、Unicode/含等号值、已有进程重启及不传`--env`的对照。
- 允许跳过：本条尚未具备前提的未执行command row；已经确认失败的`OBS-004`、`OBS-008`、`OBS-009`、`OBS-010`绝不能借本条跳过。
- 构建前提更新（2026-10-14，源码`d43d309`）：GUI改用支持后台enqueue的sampleBufferRenderer，Go doctor接受稳定版1.26.x，packaging显式使用兼容既有Release参数的native构建引擎。完整`make build`、`make check`（908项Swift零失败）、开发包组装/44项公开入口smoke及包内`launch --help`通过，证据在`build/observations/build-toolchain-20261014/`；此前构建阻塞已解除。此更新仍未提供能显示进程environment的受控签名iPhone测试App，`launch --env`实机生效状态继续为`notTested`。
- 实体验收更新（2026-10-14）：`launch --env`的modern精确场景为`verified`：源码`d43d309`的development 0.2.2 build 5，经全局launcher在boya-iPhone / iOS 26.6 (`23G71`)启动受控签名ENV Probe，直接观察进程environment。A：同名最后覆盖、空值、中文`你好 PulsePhone`、含等号`a=b=c`正确，主机独有变量未继承；B：既有进程2985重启为2986，新值生效且旧变量不残留；C：不传env，进程2987的六个测试变量全为unset。CLI成功envelope不回显变量值，三种非法参数均预先拒绝。证据在`build/observations/local-validation-20261014/acceptance.json`、`env-*-report.png`及对应envelope。legacy精确场景仍`notTested`，DV-013整体矩阵继续`deferred`。
- 同次current candidate的`app.install`签名IPA行失败，精确场景标记`convertedToIssue`并关联`OBS-039`，不得算作安装成功或继续称未测；已授权使用Apple devicectl部署同一测试App以独立验收launch。测试结束PulsePhone卸载成功，`apps`确认bundle不存在，Live关闭且Runtime停止。此结果不替代正式分发candidate或全新Mac验收。
- 安装修复复验（2026-10-14）：`OBS-039`已由源码`e7ef4ac`关闭；development 0.2.2 build 7在boya-iPhone / iOS 26.6 (`23G71`)的`app.install`精确场景现为`verified`。通过全局公开入口在缺staging目录（AFC missing状态8）和已有目录两种状态安装同一授权签名IPA，均确认installed和apps存在；每次卸载及apps缺失通过，staging文件清理、Runtime停止通过。证据在`build/observations/afc-install-fix-20261014/`。保留原失败与convertedToIssue历史，整体DV-013仍为`deferred`，其他设备/正式candidate矩阵不扩大为通过。
- `.app`安装扩展验收（2026-10-14）：合同`8408a06`、实现`e6b5d4f`、冻结CLI/Runtime identity `02b8e04`、平台错误说明`71d7c59`和GUI production提交回归`6e29cca`均已进入main。clean `6e29cca`完整`make check`通过（Go全包、Swift全套、两次独立development打包/44项公开入口、generated/Python registry/current contract校验）；日志在`build/observations/app-install-make-check.log`，完整计数/日志哈希在`build/observations/app-install-20261014/automated-checks.json`。先前headless GUI keyboard/toolbar等待失败保留在日志；退出验收GUIHost后221项GUI模块及完整Gate通过。
- `.app`实体精确范围：源码`71d7c59`的development 0.2.2 build 9（四个production role SHA-256记录于`candidate.json`）经本机全局launcher在boya-iPhone / iOS 26.6 (`23G71`)完成已授权签名ENV Probe的CLI `.app`安装/apps存在/卸载/apps缺失，以及同candidate原IPA回归；GUI原生NSOpenPanel将`.app`作为application package选中并安装，界面明确显示`Installed com.pulsephone.validation.launchenv`，apps存在和卸载缺失通过。设备staging为空、系统临时IPA无残留、原始测试App和新签名fixture内容/元数据不变、Live关闭且Runtime `notRunning`。Simulator fixture在`appPlatform`以`invalidIPA/notCommitted`拒绝，human/JSON均说明需arm64 iPhoneOS。旧手工ENV Probe缺platform metadata被合同预检拒绝；只在测试副本补齐Xcode式平台信息并重签，不改变原产物。证据在`build/observations/app-install-20261014/`的`acceptance.json`、`gui-acceptance.json`、`source-and-temp-cleanup.json`及对应envelopes。
- 用户业务`.app`仅作host验证：production Helper成功生成475657263字节IPA，1295个常规文件、475276137源字节逐文件SHA-256及mode保持一致，源目录快照不变且临时文件删除；未将业务App安装到设备。上述build 9实体拖拽当时未执行（picker/drop自动化通过）；legacy/其他exact-build、正式分发candidate仍`notTested`，本DV整体继续`deferred`。
- 整窗拖放扩展（2026-10-14）：合同`47ea9c0`、实现`c790b56`和README生成器/校验fixture同步`46868e0`已进入main。native Live window统一接收文件拖放，蓝框覆盖content与titlebar/toolbar，按钮不再单独接收；合法App/IPA、非法/多文件、source变化、退出/取消、关闭、单次提交、独立窗口、Runtime不可用和边框hit-test透明/resize的focused 4项通过，GUI整套224项两次独立执行均零失败。首次完整`make check`运行1102项Swift（5项既有实体场景跳过），文档生成源不同步导致一项测试的两次assertion失败，另一项工具栏availability等待超时；文档已修正且该测试补跑通过，工具栏测试在退出验收GUI后单独复跑与整套GUI复跑通过，不据此声称已证明超时根因或首次整套Gate零失败。Go全包、完整Debug build、两次development打包/44项公开入口通过；随后补齐generated、Python registry和current contract校验，均通过。日志为`build/observations/live-window-drop-{focused,gui,make-check,postfix-focused,postfix-contracts,final-gui}.log`。
- 整窗拖放实体精确范围：复用当前Debug编译产物与Go Helper签名组装的预览0.2.2 build 16，source `c790b56`，经全局launcher在boya-iPhone / iOS 26.6 (`23G71`)打开Live。owner协助从Finder拖入受控签名ENV Probe `.app`，在视频、底部控制区、顶部工具栏间移动、拖出清除、重新拖入松开，反馈“目前整体符合预期。”；owner截图确认蓝框覆盖整窗，GUI AX确认`Installed com.pulsephone.validation.launchenv`，`apps`确认存在；随后卸载、apps缺失、Runtime停止及源App文件哈希不变通过。证据在`build/observations/live-window-drop-20261014/preview-acceptance.json`、`owner-hover-border.png`及对应envelope。完整development build 17四个binary与签名验真后已全局安装并重新打开Live，证据为同目录`final-candidate.json`和`final-global-verification.json`；build 17未重复实体拖放，预览证据不扩大为正式分发、实体IPA拖放或fullscreen悬停验收。本DV整体矩阵继续`deferred`。
- 不得声明：不得把部分toolbar/CLI实体成功扩大成所有公开Product Action均已完成实体oracle。
- 通过条件：对exact candidate逐row记录app前置状态、提交结果、实体设备业务结果、cleanup和exact device/OS build；`app.install`成功行必须使用受控签名IPA并记录真实bundle ID及安装结果；真实失败创建或关联OBS。

### DV-014 不同显示器缩放与window chrome/min-width组合

- 合同引用：PRD live窗口与geometry；TRD 06 §27；TRD 08 `T-014`。
- 历史来源：`OBS-002`、`OBS-006`已在当前主显示环境闭合默认画布、toolbar和fullscreen行为，其他显示器缩放组合保留为剩余风险。
- 当前原因：未提供一组冻结的外接显示器、Retina/non-Retina scale、菜单栏/Dock和window chrome组合。
- 允许跳过：未列入当前可用主机环境的精确显示器/scale组合。
- 不得声明：不得把当前主显示器结果扩大成所有显示器和缩放配置。
- 通过条件：先冻结具体组合，再验证initial reservation、minimum width、resize、fullscreen exit和方向变化；失败时重新打开相关OBS或创建更精确OBS。

### DV-015 OmniParser增强协议、资源与大样本端到端矩阵

- 合同引用：PRD §8.9、§15.4；TRD 09 §45、§48。
- 当前原因：当前部署的 `/parse/` baseline 已真实可用，其客户端接入、timeout/disconnect/malformed/cap
  和 packaged 单页成功路径属于 `OBS-028` 的普通实现与关闭条件，不再由 Deferred Validation 跳过。
  服务尚未提供可协商的 versioned detector-only 增强协议和稳定 model/version/preprocess/confidence
  metadata；owner 也尚未激活 100 页批准数据集、MPS memory pressure、CPU fallback、模型 preload、
  资源争用和完整 screenshot egress release Gate。
- 允许跳过：未来增强协议的成功/回退矩阵、MPS/CPU/model preload 资源矩阵，以及至少 100 页
  ground-truth precision/recall/IoU/tap-error/latency Gate。不得跳过 baseline `/parse/` 的实现、自动化、
  当前 endpoint 请求、packaged 单页验证或已观察到的协议/几何失败。
- 不得声明：不得把 baseline 单页成功、mock enhanced protocol、Vision/Apple 成功或历史 benchmark
  扩大成未来增强协议、固定模型版本、跨页面精度、资源稳定性或 release readiness 已验证。
- 通过条件：owner 激活后，服务实现并冻结 exact enhanced probe/request/response 与 model/version/imgsz，
  exact PulsePhone candidate 完成协商成功/回退、MPS/CPU/recovery、至少 100 页精度与延迟，以及隐私、
  NOTICE/SBOM/许可和 cleanup Gate；失败时创建对应 OBS。

### DV-016 Element批准数据集、Apple private分发与跨主机资源矩阵

- 合同引用：PRD §8.9、§15.4；TRD 08 §35～§42；TRD 09 §44～§48。
- 当前原因：当前只有不含真实页面内容的 synthetic fixtures、单一开发主机和单一 iOS 26.5.2
  设备；owner 尚未批准至少 100 页真实页面数据集、对应的截图/OCR 隐私处理与保留流程，也未冻结
  Apple private framework 的目标 macOS 版本、签名/分发决定或可重复的 memory/CPU/GPU/energy
  压力环境。现有 Vision/Apple 真机成功和单页历史样本不能替代泛化准确率或发布评审。
- 允许跳过：未获批准数据上的多语言、主题、Dynamic Type、横竖屏和 App 类型准确率；Apple private
  framework 跨 macOS compatibility、assets-empty、memory pressure、签名与分发 Gate；Vision privacy
  attestation；Live/no-Live、多设备、analyzer 组合的 CPU/GPU/ANE/memory/energy 竞争矩阵；锁屏、权限
  弹框、DRM/secure surface 与隐私遮挡等需要受控页面或人工配合的实体场景。
- 不得声明：不得把 synthetic evaluator、单机 warm timing、当前 App Switcher/输入焦点验证或动态加载
  private framework 的开发包扩大成跨 App 精度、发布 SLA、Apple private 可分发或受限页面支持。
- 通过条件：owner 先批准数据来源、ground truth、隐私/保留流程、目标 host/device scope 和 Apple
  private 分发决定；随后对 exact candidate 完成至少 100 页 precision/recall/IoU/tap-error/correction
  Gate、跨主机 compatibility、受控资源竞争/恢复、特殊页面 side-effect/privacy、NOTICE/SBOM 和 cleanup
  验证。涉及 OmniParser 服务成功路径的子矩阵还必须先满足 `DV-015`；失败时创建对应 OBS。

### DV-017 Go helper 迁移的能力与外部分发闭环

- 状态：`retired`（2026-08-24）。
- 结论：Go Runtime/Helper 已替代产品包中的 Python runtime/helper；iOS 14.4.2、iOS 16.3.1 与 iOS 26.5.2 的
  owner-approved 实体范围和 Dynamic Developer Image Catalog source precedence 已完成验收。迁移差分 corpus 仅作为
  历史证明，不再是当前产品验证入口。
- 边界：签名/notary与 clean host 仍由 `DV-001`/`DV-002` 管理；扩展 OS 矩阵由 `DV-004` 管理；source/license/TSS
  授权由 `DV-005`/`DV-007` 管理；完整签名 IPA oracle 由 `DV-013` 管理。本条不会将这些独立事项扩大为已通过。
- 历史：详细迁移证据、Python baseline 与差分记录保留在私有归档仓库的 Git 历史和 Python baseline/release tags 中。

## 5. Agent 查询与更新规则

1. 开始任何实体、环境或发布验证前，先按ID、合同引用、设备/OS、主机和场景匹配本文件。
2. 只有精确命中`deferred`且激活条件未满足时才能跳过；相邻场景、普通实现工作和已经观察到的失败不能借此跳过。
3. 条件满足时先改为`ready`，随后执行验证。通过后记录日期、commit/candidate、精确环境、结果和证据，改为`verified`。
4. 验证失败时先保存可信证据，再创建或关联OBS并改为`convertedToIssue`。不得把真实失败恢复成`deferred`或`notTested`。
5. PRD/TRD改变要求时同步更新合同引用；只有合同正式删除该义务时才能改为`retired`。
6. 新增暂缓项必须是尚未确认失败的验证场景。复杂但已确认的问题属于`OBSERVED_ISSUES.md`的`deferred`状态。

## 6. 当前结论

Default Product Delivery的上一阶段实施台账已经封存。本文所有当前条目均不自动阻塞普通OBS修复循环，但会限制相应设备、环境、高保障或外部分发声明。主Agent在没有可执行OBS时，应报告仍存的`deferred`范围，不得把它们静默计为产品无风险或验证通过。


### DV-018 0.2.4全局生产包在iOS18.7.8的补充入口验收

- 状态：`deferred`；执行事实：`notTested`，不是通过，也不是已复现的本candidate失败。关联`OBS-041`、`OBS-042`；两OBS保留investigating，原两机关闭条件不删除。
- 精确candidate：source `d5b0a71d0569d97db8e308c4e334dc10bad5709b`，全局生产`0.2.4 (1)`，archive SHA-256 `da9674a37be642e9b26166ad04d66a7420022127446e677d4ce542cc2f140ac6`；Developer ID签名、公证、staple、Gatekeeper及全局安装byte identity已通过。
- 缺失前提：2026-10-17最终验收时，两次全局devices枚举均只返回boya iOS26.6。目标`00008101-000928EC3E38001E` / iOS18.7.8 (`22H352`)不在USB列表。未提交该设备的安装或Lock命令。证据`build/observations/foreground-install-lock-20261016/global-acceptance/devices.stdout.json`及`global-acceptance-connected/summary.json`。
- 已有但不替代的证据：此前同设备独立IsUserInitiated `.app`/IPA前台更新和50ms Power实验通过；本生产包在boya iOS26.6全局CLI的对应三项通过。不得将它们写成本candidate在iOS18上已经验证。
- 恢复条件/步骤：重新连接并解锁该USB iPhone，核对全局version与exact candidate；ENV Probe前台分别执行一次.app和IPA覆盖安装并用apps确认，再从前台执行button lock，确认熄屏、Home唤醒至锁屏页。保存CLI/截图/source/hash后标记verified并按结果关闭或继续对应OBS。

### DV-019 高位ECID设备在正式包上的`device prepare`

- 状态：`deferred`；执行事实：`notTested`，不是通过，也不是已复现的失败。来源`OBS-036`：该条于2026-12-23由owner决定关闭，原关闭标准中的packaged验证没有执行记录。
- 合同引用：TRD 03的personalized Developer Support与mounter；`UniqueChipID`按无符号标识符解析。
- 当前原因：原验证设备（虚拟iPhone `0000FE01-8CBDBFB959DA98F8`）已不存在。
- 当前精确范围：用正式packaged candidate执行`PulsePhone device prepare --udid <高位ECID设备> --json`，不得因`personalization ECID`失败；若出现后续失败，记录新的typed root cause并创建或关联OBS。
- 已有但不替代的证据：源码`a231318`的高位、正常和无效ECID Go回归通过；2026-08-25从源码编译的CoreDevice helper在该设备完成`queryMounted`与`warmGeneration`。不得写成打包版本已验证。
- 恢复条件/步骤：提供一台高位ECID的iOS 17+ USB设备并解锁，核对`version`与exact candidate后执行上述命令，保存envelope、source与hash后标记`verified`。

### DV-020 iPad目标兼容矩阵

- 状态：`deferred`（`iPad8,1` / iPadOS `26.7.3` modern route 核心矩阵已于 2026-12-26 在开发包上实测通过，剩余未覆盖场景继续保持 `deferred`）。
- 合同引用：PRD §6.3、§7.3；TRD 01 §3.1、§7.2；`deviceListResult.v1` 与 `target.v1`。
- 已完成精确范围（2026-12-26，`iPad8,1` / iPad Pro 11-inch / iPadOS `26.7.3` build `23H131`）：
  - **开发包完整矩阵**（`49227fe` → `646b700`，证据位于 `build/observations/dv020-ipad-step{1,2,3,4}/`）：发现与默认目标（含仅连 iPad 省略 `--udid` 及 `iPhone` 优先于 `iPad` 单测）、`device prepare`（5 项能力 `available`）、`developer-image list & check`、`apps`（87 项）、`launch`（含 `--env`）、签名测试包 `DV020Dummy`（`com.mkx.pulsephone.dv020dummy`）的 `.app`/`.ipa` 正向 `install` + `apps` + `uninstall` 及负向拒绝、横/竖屏 `screenshot`（含 Live 共存与工具栏截图）、`element snapshot`、Live 投屏与四方向触控/边缘手势消歧/180° 翻转同步（`OBS-061`～`OBS-064`）、CLI `tap`/`drag`/`swipe`/`rotate`、USB 物理拔插重连、Live 音频预览（48 kHz 2ch Int16 interleaved）、`button home`/`app-switcher`/`lock`/`volume-up`/`volume-down`/`mute`、`Software Keyboard` 切换、连续 `type --text`、`text key`、`text cursor`（含 `OBS-065` 修复复验）、`text input-source next`、`text clear`、`diagnostics`/`trace`/`logs` 与空闲 `stop` 均通过；暴露的 6 项问题（`OBS-061`～`OBS-066`）已全部关闭；
  - **正式签名公证包复验**（`v0.2.7` build 1，`4b307d4`，`~/Applications/PulsePhone.app`，ZIP SHA-256 `0b3a306cac5cbcc0b3f38c0b20a2edfe358505f59b9e9a5f22f97e7e83928652`）：全局 CLI 无 `--udid` 自动选中 `iPad8,1` 冒烟（`version`/`devices`/`device info`/`status`/`device prepare`/`screenshot`/`text cursor`/`live`）通过；owner 确认正式签名包 Live 窗口点触/边缘手势、Audio Preview、Rotate 及开启系统输入监控后的 **Keyboard Capture** 全部通过。
- 剩余未验证边界（`notTested`，继续保留本条为 `deferred`）：
  1. `iPadOS 14–16` legacy route（缺少旧系统 iPad 设备）；
  2. 其他未测 iPad 型号 / 屏幕方向规格；
  3. `performance evidence schema` 与 `ReleaseCandidateInput.configuration.v1.json` 仍固定为 `iPhone`（暂不影响默认交付，仅在启用高保障性能矩阵时扩展）。
- 恢复条件/步骤：获取 iPadOS 14–16 或其他机型 iPad 时补跑 legacy/多机型矩阵，按结果更新精确验证范围，失败则建 OBS。

### DV-021 Duo 折叠外屏与切屏后 Live 边缘手势

- 2026-12-24，`verified`。关联 OBS-049、TRD 06 §27.1.4。USB iPhone Duo，iOS 27.3 (24C69)；main `a7da02e4c0e1980f5366c9b10f3c10f124820262`（含修复 `a167b3f`），`make dev-live` 本地开发包，appContentHash `9543e1edb4c13d9143026e93e19b4c084e50763635335bf2f1812a7961d99ca6`。
- 用户在同一 Live 窗口人工验收并明确反馈“全部通过”：展开内屏和折叠外屏均能从底边上滑返回主屏幕、上滑停顿进入多任务；折叠后再次展开，无需重启 Live，手势仍有效；普通触控正常。
- `liveReady` 与本地包哈希核对一致。可见效果依据用户反馈，本轮未另采集折叠截图；OBS-049 中的截图仅对应此前展开测试。此记录不代表全局安装包或正式发布验收。
