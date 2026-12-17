# Changelog

All notable changes to **Mac外区伴侣（MacOverseas）** are documented in this file.

## [Unreleased] - 2026-12-16

### 更新内容
- **主界面顶栏新增「MacGPS 定位」液态玻璃小胶囊与联动弹窗（快捷键 `⌘L`）**：
  - 与「纯净度」「给作者鼓励」统一 29px 胶囊视觉语言排布在顶栏，点击弹出 MacGPS 配套卡片：自动识别本机是否已装 MacGPS 与版本号，已安装时支持一键「打开 MacGPS 自由选点」与「给 MacGPS 点 Star」，未安装时提供「前往 GitHub 下载 MacGPS」或「先用内置一键切美区定位」，并支持一键复制 `chuupiAye/macgps` 项目链接；同时将原「给作者加 Star」顶栏胶囊收短为「给作者鼓励」（点过后显示「感谢鼓励」），优化顶栏留白。
- **新增三段式「GitHub 验网 + 解锁里程碑」有机点 Star 引导（全程免费用爱发电、零强制、防打扰）**：
  1. **首次启动「GitHub 连通性验网 + 顺手点 Star」引导**：应用首次打开时实时探测 `api.github.com/repos/yushu-ing/MacOverseas`（超时自动回退 `HEAD github.com`）展示毫秒级延迟与 Star 数，说明能顺畅访问 GitHub 是解锁外区功能的最低网络门槛；后台并行完成 8 项体检，可一键「打开 GitHub 验网并点 Star」或点「先直接体检，稍后再说」零门槛进入。
  2. **Apple 智能（Siri AI）完美解锁庆祝弹窗**：仅在真实完成从「未就绪 → 已可用」（支持跨 Mac 重启状态持久化）后触发一次，引导用爱发电点 Star 支持持续更新免费黑科技软件。
  3. **全功能大满贯解锁庆祝弹窗**：本机全部外区功能就绪时触发一次；若与 Siri AI 同时达成，仅弹出大满贯弹窗绝不连环打扰；一旦用户点过任意 Star 按钮，所有自动引导永久静默。
- 将应用内与文档中的项目仓库、点 Star 按钮、GitHub Star 数接口及网页指南地址全部更新为正式仓库 `https://github.com/yushu-ing/MacOverseas`（GitHub API：`https://api.github.com/repos/yushu-ing/MacOverseas`，GitHub Pages：`https://yushu-ing.github.io/MacOverseas/`）。

### 修改内容
- `Sources/LaunchpadLogic.swift`：新增 `StarPromptContext`、`GitHubConnectivityStatus`、`StarPromptFlags` 与纯函数状态机 `StarPromptCoordinator`。
- `Sources/main.swift`：新增实时 GitHub 连通性 + Star 数探测（含 `HEAD` 回退）、三段式 Star 引导与庆祝弹窗、跨重启未完成状态追踪，以及「给作者加个 Star」手动入口的实时验网状态与「用爱发电」文案。
- `Sources/CompanionCore.swift`、`docs/index.html`、`README.md`：更新 `projectHomeURL`、`projectStarAPIURL` 与 `webGuideURL` 为 `yushu-ing/MacOverseas`。
- `Tests/LaunchpadTests.swift`：补齐开机验网、Siri AI 解锁、全功能大满贯、跨重启触发、同帧防双弹、已点 Star 永久静默、GitHub 徽章文案与弹窗按钮全套单测。

### 原因与踩坑
- 仓库已正式托管至 `yushu-ing/MacOverseas`，原占位地址 `chuupiAye/mac-overseas` 会导致点击 Star 或拉取 Star 数量 404；保留 `CFBundleIdentifier`（`com.chuupiaye.macoverseas`）与配套 `MacGPS`（`chuupiAye/macgps`）地址不变，避免影响已存用户偏好与辅助功能授权。
- 解锁 Apple 智能与定位后通常需要重启 Mac 才变绿，因此把 `seenAIPending` / `seenAnyPending` 持久化到 `UserDefaults`，且把里程碑消费与弹窗展示解耦（`consumeUnlockMilestone` 仅在真正弹窗时才置位），既能在重启回到软件时精准庆祝，又绝不会在首次已就绪的机器上误弹或静默吞掉提示。

### 验证方式
- 全仓检查确认零残留旧链、0 源码 emoji；`bash build.sh` 0 警告编译通过，15/15 核心与 Swift↔JS 一致性单测及 Launchpad UI（含三段式 Star 状态机与弹窗交互）全部通过，并已更新至 `/Applications/Mac外区伴侣.app` 验签启动。

## [Unreleased] - 2026-12-15

### 更新内容
- **新增「Apple 智能 / Siri 模型下载防卡 13%（Apple CDN 误走慢速代理检测与优化）」**：
  - **源头治本规则**：`rules.json` 新增顶部直连段 `DOMAIN-SUFFIX,cdn-apple.com,DIRECT`（支持规则级 `policy` 字段），并在 `mihomoFakeIPFilter` 追加 `+.cdn-apple.com`；同步 `Tools/sync-rules.py`、`GeneratedRules.swift`、`docs/rules.generated.js` 与 `docs/engine.js`，4 种客户端生成结果保持 Swift↔JS 逐字节一致；AI 提示词严格区分 `DIRECT` 静态 CDN 与海外代理规则，绝不把 `cdn-apple.com` 误导走代理。
  - **只读探针与下载现场检测**：`NetworkProber` 并行探测 `HEAD https://updates.cdn-apple.com/`，基于 `URLSessionTaskMetrics` 实测 TCP+TLS 握手耗时（规避根目录回源 MISS 干扰）+ 国内/海外 CDN 响应头 + Fake-IP DNS 判定，准确识别误走慢速代理（海外用户或 `< 350ms` 高速线路零误报）；`LocalSystemInspector` 免密码只读检测 `/System/Library/AssetsV2/downloadDir/` 活跃 `UAF_*` 下载及 `/etc/hosts` 临时加速标记（兼容 `# macoverseas-apple-cdn-speedup` 与 `# temp-apple-cdn-speedup`）。
  - **零臃肿 UI 融合 & 安全临时加速引擎**：保持 8 瓷砖启动台不变，将 Apple 模型 CDN 状态融入「网络纯净度」弹窗底部状态条、「Apple 智能」弹窗按需提示条（仅慢速/下载中/临时加速生效时出现）与「安全回退」一键还原；内置 `BuiltInAppleCDNSpeedupRunner`（不改默认网关、最多轮询 4 个主路由国内公网 IPv4 候选并先 `curl --resolve` 实测国内高速边缘才写 `/etc/hosts`、过滤组播/保留段与无尾换行保护、失败自动回滚路由、不杀 `mobileassetd` 防丢模型队列）。
- **新增「网络纯净度体检」功能（Liquid Glass 顶栏实时徽章 + 体检弹窗）**：
  - 并行探测 `my.ippure.com/v1/info`（主源，含 `fraudScore`、`isResidential`、`isBroadcast`、ASN/组织）并自带 `ipinfo.io/json` 自动容灾降级，复用 `chatgpt.com/cdn-cgi/trace` 解析 `loc/colo/warp` 与双出口 IP 一致性。
  - 严格隐私保护：原始完整 IP 仅在内存中完成分流比对后即刻脱敏为 `a.b.*.*` 并丢弃，任何界面展示、复制报告与 AI 提示词均绝不包含完整真实 IP。
  - 综合 6 大维度输出 `0～100` 纯净度评分与 4 档评级（`极纯净 / 较纯净 / 一般 / 偏低高风险`）：纯净度评分（含风险分）、住宅/机房类型、原生/广播属性、多出口一致性（防送中/防香港漂移）、隧道与 IPv6 防泄漏、Apple MITM 与 AI/PCC 连通性。
  - 启动台顶部栏常驻实时「纯净度」胶囊按钮（快捷键 `⌘K`），点击打开 6 格体检面板，支持「重新测速体检」「复制脱敏报告」与「让 AI 帮优化」；同时同步接入 `diagnosticReport` 与网页诊断器 `docs/engine.js`。
- **第二轮全仓深度 Bug 修复（8 组）**：
  1. 修复 `AppleTLSMITMInspector` 证书链 MITM 检测形同虚设的严重缺陷（原逻辑把叶证书 CN 混入白名单匹配，因 `*.apple.com` 必含 `apple` 导致永远检不出 Surge/Charles/mitmproxy/wloc 拦截）。
  2. 修复内置定位与恢复引擎（`BuiltInLocationRunner`）吞掉 helper 返回的 `country_error:` / `location_error:` 而误报绿色成功的隐患；`CountryCacheEngine` 改为先验证补丁再写原始备份。
  3. 修复 TUN 代理识别漏检 sing-box / SFM / FlClash 默认 `172.18.0.0/15` 网段，以及透明旁路由 + 本地 HTTP 代理共存时未利用 `pepGccDirect` 导致误报「未开 TUN」的问题。
  4. 修复 Apple 智能第 2 步未校验 `OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH` / `SIRI_LANGUAGE` 导致系统语言与 Siri 语言不一致时漏检；修复原生外版机型含 `amfi_get_out_of_my_way` 时误引导安装国行 `RegionSpoof.kext`；补齐 `evaluateSpotlightWeather` 的 `countrydPresent` 校验；为 `Apple News` 和 `聚焦与天气` 接入已有的免密码一键切美区地区（保中文）按钮。
  5. 修复 `BuiltInLocaleHelper.targetLocale` 误把 `zh_Hans_CN` / `zh_Hant_TW` 截断丢失脚本子标签的问题；`LocalSystemInspector` 改为 `CFPreferencesSynchronize` + `CFPreferencesCopyValue` 实时读取系统语言与地区，避免切换后读到旧缓存。
  6. 修复 `runReadOnlyCommand` 先 `waitUntilExit` 再读 stdout 的管道死锁风险并增加超时保护；修复 `NetworkProber` 超时取消竞态与 `URLSession` delegate 泄漏；代理客户端探测改为优先当前运行客户端、支持 `~/Applications` 与 `Clash Party / ClashX / SFM / Hiddify / v2rayN` 并记录真实路径。
  7. 修复 `showNotice` 固定 54px 高度导致长警告文案被截断、忙碌弹窗仍显示无效 `✕` 按钮、`LaunchActionButton` 长文案溢出胶囊边框、`FloatingPasteHUD` 淡出竞态、`refreshAll` 遗留 `recheckOnReturn`、PCC 冷却在时钟回拨时异常锁死，以及冷启动 Electron AI 自动粘贴等待过短问题。
  8. 修复网页诊断器 `docs/engine.js` 的 `combined=US,CN` 逗号截断正则漏洞，并补齐 `PCC/ChatGPT/IntlMaps/Siri/PrivateRelay` 的 `TIMEOUT/BLOCKED/FAIL` 识别。
- **第一轮实机误报修复（3 组）**：
  - 修复「Apple 智能」第 3 步（海外定位与 `countryd`）在国内 Wi-Fi 环境下反复提示未完成、重启也无法变绿的死循环问题。
  - 修复「国际版地图」网络探针因 Fastly/Varnish 对 `gspe19-ssl.ls.apple.com/` 根目录正常返回 `HTTP 403` 而误报受限的问题（新增 `gspe21-ssl.ls.apple.com` 并行探测与 CDN 响应头识别）。
  - 修复「私密代理」网络探针因直接请求 MASQUE 入口 `mask.icloud.com` 触发 `TLS Alert 40 (handshake_failure)` 导致永远报错的问题（改用标准 HTTPS 端点 `mask-api.icloud.com` 探测）。

### 修改内容
- `Sources/CompanionCore.swift`、`Sources/NetworkProber.swift`、`Sources/BuiltInEngines.swift`、`Sources/LaunchpadLogic.swift`、`Sources/LaunchpadViews.swift`、`Sources/AIHandoff.swift`、`Sources/main.swift`
- `Helper/LocationCore.swift`
- `docs/engine.js`
- `Tests/main.swift`、`Tests/LaunchpadTests.swift`

### 原因与踩坑
- 给 `/private/var/db/com.apple.countryd/countryCodeCache.plist` 加 `uchg` 锁只能防止磁盘缓存被改回 `CN`，无法阻止 `countryd` 每次开机后在内存扫描周边国内 Wi-Fi 802.11d `CN` 广播并经 XPC 写入 `eligibility_inputs.plist`（`OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION = 2`），但苹果 `GREYMATTER` 并不因此拦截（`answer = 4`）。
- macOS 下 `SecTrustCopyCertificateChain` 第 0 项为站点叶证书，对 `*.apple.com` 必然包含 `"apple"`，必须在 `SecTrustEvaluateWithError` 后剔除叶证书、仅校验签发 CA 链。
- `HelperCoordinator` 在部分失败（`country_error:` / `location_error:`）时退出码仍为 0，上层必须显式解析 `|` 分隔状态，绝不可在系统升级前把解锁失败误报为绿色「已恢复」。

### 验证方式
- `bash build.sh`：0 警告编译，13/13 `CompanionCore` 与 Swift↔JS 一致性单测 + Launchpad UI / 内置引擎 / SHA-256 校验测试全部通过，产出 Universal 2（`x86_64` + `arm64`）签名包。
- 本机实测运行探针与评估器，确认所有状态正常并已更新重开 `/Applications/Mac外区伴侣.app`。
