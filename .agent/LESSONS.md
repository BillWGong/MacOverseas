# MacOverseas 错题本与经验档案（LESSONS.md）

记录自动化迭代、PR 审查与人工维护中踩过的坑，防止未来 Agent 重复犯错。

## 升规规则（3-Strikes Promotion Rule）

- 每条教训必须记录：`id`、`category`、`occurrences`（**去重后的不同日期列表 `YYYY-MM-DD`**）、`status`（`watching` | `promoted`）、根因、防线。
- **同一条教训若累计在 ≥ 3 个不同日期出现**，Loop 3 必须创建 Draft PR 将其升级写入仓库根目录 [`AGENTS.md`](../AGENTS.md) 的「已升规永久门禁」章节，并将本文件对应条目标记为 `status: promoted`。
- 本文件位于公开仓库，**严禁写入任何个人隐私、密钥、飞书 ID 或挂人式的贡献者用户名黑名单**（低质量账号黑名单统一维护在本机私有目录 `~/.yushu/macoverseas-loop/blacklist.json`）。

---

## 活跃观察条目（Watching）

### L-001 · 图标生成禁止直接依赖 CoreGraphics 解析带滤镜 SVG
- **category**: `build-assets`
- **status**: `watching`
- **occurrences**: `["2026-12-16"]`（1/3）
- **根因**：包含 `feGaussianBlur` 等复杂滤镜的 SVG 在 CoreGraphics / `NSImage` 下无法可靠还原，容易产出糊图或透明通道异常。
- **防线**：仓库同时保留矢量源文件 `Tools/AppIcon.svg` 与 1024×1024 主栅格 `Tools/AppIcon-1024.png`；`Tools/make-icon.swift` 只从主 PNG 派生 iconset，生成后需用 `iconutil` 解包核验 10 个尺寸透明通道。

### L-002 · 顶栏新增胶囊必须同步检查主窗体最小宽度与老用户窗体尺寸迁移
- **category**: `ui-layout`
- **status**: `watching`
- **occurrences**: `["2026-12-16", "2026-12-18"]`（2/3）
- **根因**：顶栏增加「问题反馈」与「中/日」液态玻璃胶囊后，沿用旧窗口宽度会导致红绿灯与多枚胶囊拥挤或文本截断；仅改默认尺寸还不够，老用户已持久化的 window frame 也会继续截断。
- **防线**：凡改动顶栏控件数量或文案长度，必须核验最小窗体宽度（当前 `700×396`）并在启动迁移逻辑中纠正老用户已存窗体尺寸，同时在 `LaunchpadTests` 覆盖双语全胶囊像素宽度零截断断言。

### L-003 · 发版前后必须核验 README 下载链接、Info.plist 版本与 Release 3 份附件一致性
- **category**: `release-consistency`
- **status**: `watching`
- **occurrences**: `["2026-12-17"]`（1/3）
- **根因**：仓库文档先行指向 `/releases` 或新版本号而未同步执行 `Tools/package.sh` 并上传 Release 附件，会导致用户点击首页下载按钮看到空页面或 404。
- **防线**：发版前必须同步检查 `Info.plist`（`CFBundleShortVersionString`）、`README.md` 顶部按钮直链、3 份附件（`.dmg` / `.zip` / `SHA256.txt`）及 `CHANGELOG.md` 一一对应。

### L-004 · X（Twitter）全站搜索短时间连发会立即触发 HTTP 429 限流
- **category**: `loop-ops`
- **status**: `watching`
- **occurrences**: `["2026-12-17"]`（1/3）
- **根因**：通过 `opencli twitter search` 在同一分钟内连续发起多次 `SearchTimeline` 请求会被 X 会话配额立即 429 限流（冷却 15～30 分钟）。
- **防线**：Loop 2 每轮最多只执行 1 次合并关键词的 `twitter search`，巡检间隔保持 ≥ 90 分钟；同时对 `@xiaoyuboi` 主题帖回复优先走 `twitter tweets` + `twitter thread` 路线，并确保 429 时优雅降级不中断主流程。

### L-005 · macOS 提权证书信任与叶私钥加载严禁走无头 `osascript` 或持久化 `System.keychain` ACL
- **category**: `security-keychain`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：`osascript ... with administrator privileges` 会剥离 Aqua 图形会话，导致 `security add-trusted-cert -d` 触发 `-60008`（无法交互）；同时 `SecPKCS12Import` 若未设 `kSecImportToMemoryOnly`，会将叶私钥写入 `System.keychain` 并把 ACL 绑定到初版 ad-hoc 二进制 CDHash，覆盖升级 Helper 后 TLS 握手在 BoringSSL 报 `-25308`（`CSSMERR_CSP_NO_USER_INTERACTION`）导致登录直接断连。
- **防线**：root 提权仅负责写入 `System.keychain` 证书与 `0644` 公开指纹镜像，Admin 信任授权/移除统一在活跃 Aqua GUI 会话调用 `SecTrustSettingsSetTrustSettings` / `RemoveTrustSettings`；守护进程加载 `leaf.p12` 必须启用 macOS 15+ `kSecImportToMemoryOnly` 并持续在 `Tests/QwenBridgeTests.swift` 校验零钥匙串私钥泄漏。

### L-006 · 透明 HTTP/1.1 TLS 转发须规范剥离逐跳头与重复 `Content-Length` 并兼容非标 5xx 报错
- **category**: `network-relay`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：透明转发原始请求头时未先过滤 `Content-Length` / `Host` 及逐跳头即追加第二份 `Content-Length`，导致阿里 SLB 按 RFC 7230 §3.3.2 拒绝 OAuth `POST` 报 `HTTP 400`；此外上游网关 `302 Location: http://...` 会导向未监听的 80 端口，Cloudflare 瞬时 502 返回 RFC 7807 JSON / HTML 也会污染 Siri 卡片。
- **防线**：所有透传必须经过 `QwenDirectPassthrough.buildUpstreamRequest` 与 `rewriteRedirectLocationToHTTPS`，上游 LLM 调用统一走带耗时预算的瞬时 5xx/断连 1 次重试与 RFC 7807 / HTML 解析器，并通过回环单测锁定回归。

### L-007 · 新增提权/外连子系统或重构 UI 后须同轮同步三语 README 披露与清理废弃 UI 死代码
- **category**: `docs-and-hygiene`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：功能快速迭代（如 `4×2` 首页改版、快捷键 `⌘8→⌘0`、新增 `QwenBridge` 提权与外连端点）后，容易遗留旧版未引用的 UI 类死代码（如 `Sources/GlassUI.swift` 遗留 6 个旧控件类共 424 行）及 `README.md` / `README.ja.md` 权限边界、外部端点披露与旧快捷键漂移。
- **防线**：凡引入新提权路径、外部网络端点或改版 UI/快捷键，合并前须同步核对中/日/英三份 README 的权限边界与隐私披露章节（对齐 `AGENTS.md` §1.4），并在 Loop 3 每日巡检中扫描零引用死代码及时清理。
