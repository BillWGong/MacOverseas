# Mac外区伴侣（MacOverseas）

专为中国大陆 Mac 用户打造的 **一站式外区生态体检与解锁启动台（原生 Liquid Glass）+ 交互式网页指南**。

> 与定位自由选点工具 **[MacGPS（Mac位置修改）](https://github.com/chuupiAye/macgps)** 互补互通：
> - **Mac外区伴侣（MacOverseas）**：开机只读体检免密码，一眼看清国行 `CH/A` / 外版硬件区码、macOS 版本门槛、`eligibilityd`、代理纯净度与 Apple 模型下载 CDN；并已内置**一键海外定位/国家码锁定**与**国行 `enableMacosAI` 区码解锁**（仅在主动点击执行修改时向系统请求管理员授权，原配置自动备份、随时一键回退）。
> - **MacGPS（Mac位置修改）**：需要自由在地图选点、大陆/港澳台多边形 GCJ-02 纠偏或解析高德/Apple/Google 分享链接时，在顶栏点 **「MacGPS 定位」** 胶囊随时联动，两者共用 `/var/db/mac-location-preferences-probe/` 同一份安全还原备份。

## 下载与首次打开（macOS 15+ Gatekeeper 放行必读）

- **原生伴侣 App（Universal 2：Apple Silicon + Intel，macOS 13+，macOS 26+ 自动启用原生 Liquid Glass）**：前往 **[Releases](https://github.com/yushu-ing/MacOverseas/releases/latest)** 下载 `MacOverseas-1.1.0-macOS-Universal.zip` 与 `MacOverseas-1.1.0-SHA256.txt`。
- **在线交互式网页指南（GitHub Pages）**：**https://yushu-ing.github.io/MacOverseas/**（零安装，手机电脑都能看；勾选机型、代理客户端和目标场景即可生成专属路线图、代理规则和报告诊断）。

### 首次打开提示「已损坏」或「无法验证开发者」怎么办？

本项目完全免费开源，目前发布包采用 Ad-hoc 签名（尚未购买 Apple 开发者公证证书）。从浏览器下载后 macOS 会附加隔离属性，**macOS 15 起仅靠右键打开已无法绕过**，按以下任一方式放行即可：

1. **方式一（终端一行，最快）**：将解压后的 `Mac外区伴侣.app` 拖入「应用程序」文件夹，在终端执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/Mac外区伴侣.app
   ```
2. **方式二（系统设置）**：先双击打开一次（点「完成」），随后前往 **「系统设置 → 隐私与安全性」** 拉到最底部，点击 **「仍要打开」** 并验证密码。
3. **完整性核验（推荐）**：下载后可用 SHA-256 与 Release 页校验文件比对：
   ```bash
   shasum -a 256 MacOverseas-1.1.0-macOS-Universal.zip
   ```
4. **关于「自动 ⌘V 粘贴」权限**：因 Ad-hoc 签名按二进制哈希记录辅助功能授权，每次覆盖升级新版本后，若开启了桌面 AI 自动粘贴，请在「隐私与安全性 → 辅助功能」重新取消并勾选一次 `Mac外区伴侣`。

## 覆盖的 8 大外区解锁场景

| 场景 | 系统门槛 | 核心做法 | 需要关 SIP？ |
|---|---|---|---|
| **Siri AI / Apple 智能** | Apple Silicon + **macOS 15.1+**（中文界面需 **15.4+**） | 国行 `CH/A` 用内置 `enableMacosAI` 伪装 `LL/A` + 内置一键海外定位 + 外区 ID + 代理 TUN/PCC | 仅国行需调 SIP（外版免） |
| **Siri ChatGPT 扩展** | Apple Silicon + **macOS 15.2+** | 依赖 Apple 智能前置 + OpenAI 支持地区节点（避开香港/大陆）+ 进程走 TUN | 同上 |
| **Apple News & News+** | macOS 13+ | 软件内置一键切美区定位与地区（保留中文界面）+ 代理放行 | **无需关闭 SIP** |
| **国际版苹果地图 & 3D** | macOS 13+ | 软件内置一键切旧金山解锁国际服、3D 建筑、街景与海外公交，去掉高德标 | **无需关闭 SIP** |
| **聚焦搜索与国际天气** | macOS 13+ | 切换系统地区与 `countryd` 至海外 + 代理放行 `*.smoot.apple.com` | **无需关闭 SIP** |
| **iCloud+ 私密代理** | macOS 13+ | 非云上贵州外区 iCloud+ 主账户 + 放行 `mask.icloud.com` / `*.apple-dns.net` | **无需关闭 SIP** |
| **TV+ / 图书 / 播客 / 音乐** | macOS 13+ | 「媒体与购买项目」切外区 Apple ID（无需退主 iCloud，注意 90 天关联冷却） | **无需关闭 SIP** |
| **安全回退与系统升级准备** | macOS 13+ | 升级 macOS / Beta 前一键恢复定位与国家码、清理地图缓存、卸载国行区码扩展 | **无需关闭 SIP** |

## 核心功能亮点

1. **只读体检 + 实时网络纯净度 + Apple 模型下载防卡 13%**：
   - 自动识别芯片架构（兼容 Rosetta）、macOS 版本与 Beta 测试版、硬件区码三态（国行 `CH/A` / 已伪装 `RegionSpoof.kext` / 原生外版）、`eligibilityd`（`GREYMATTER` 与 `AMERICIUM / HAS_LINWOOD`）、`countryd` 锁与旧版 `wloc` 的 `gs-loc.apple.com` HTTPS MITM 拦截。
   - 顶栏常驻 **「纯净度」** 胶囊（`⌘K`），综合 6 大维度给出 `0～100` 评分（住宅/机房、原生/广播、多出口一致性、IPv6 TUN 防泄漏、MITM 与 AI 连通性），并检测 `updates.cdn-apple.com` 是否误走慢速海外代理导致模型下载卡 13%，一键复制 `DOMAIN-SUFFIX,cdn-apple.com,DIRECT` 永久治本规则。
2. **极简「功能启动台」与多 AI 接管**：
   - 首页 8 个原生大图标瓷砖，已完成项自动折叠、只聚焦下一步。
   - 点击 **「交给 AI 全搞定」**（`⇧⌘P`）一键打包脱敏现状与待办，支持本机去重识别反重力（Antigravity）、ChatGPT、Claude、T3 Code、Cursor、DeepSeek、Kimi、MiniMax、豆包、腾讯元宝、通义千问、智谱清言及任意自定义应用，并支持原生深链填入或可选「自动 ⌘V 粘贴」（绝不自动发送）。
3. **内置高安全边界执行引擎（编译期 SHA-256 指纹锁死）**：
   - 内置定位与 `enableMacosAI` 组件在编译期固化全部文件的 SHA-256 指纹，提权前后双重校验并拒绝符号链接与额外文件；国行开机加载脚本加固安装至 root 专属 `/Library/Application Support/MacOverseas/` 目录，杜绝 `/usr/local/bin` 可写提权风险。

## 权限边界、风险声明与网络隐私披露

### 1. 哪些操作会申请管理员权限、改什么位置？

- **日常打开与全部体检**：纯只读，**无需管理员密码**。
- **仅当你主动点击执行并确认以下操作时**，系统密码框会明确提示「Mac外区伴侣需要管理员权限」：
  - **一键切海外定位 / 一键恢复**：修改 `/var/db/locationd` 定位配置与 `/private/var/db/com.apple.countryd/countryCodeCache.plist`（原配置自动备份至 `/var/db/mac-location-preferences-probe/`，请勿手动删除）。
  - **国行区码解锁安装 / 刷新 / 卸载**：写入或移除 `/Library/Extensions/RegionSpoof.kext`、`/Library/Application Support/MacOverseas/region-kext-load.sh` 与 `/Library/LaunchDaemons/com.local.regionkext.plist`。
  - **旧版 Apple CDN 临时 hosts 还原**：仅清理 `/etc/hosts` 中历史遗留的加速标记行（v1.1.0 不再主动写入 `/etc/hosts`）。

### 2. 风险与副作用声明

- 国行 `CH/A` 解锁 Apple 智能需在恢复模式勾选「降低安全性 → 允许第三方内核扩展」并执行 `csrutil enable --without kext`，启用后 **Mac 将无法运行 iPhone / iPad 版 iOS App**；如需恢复最高安全性，请在「安全回退」一键卸载扩展后，回到恢复模式「启动安全性实用工具」切回「完整安全性」并执行 `csrutil enable`。
- 仅解锁 Apple News、国际版地图、聚焦与天气、TV+ / 媒体等场景 **全程无需关闭 SIP，零上述副作用**。
- 跨区使用在线服务可能受 Apple 服务条款、地区政策或服务端风控调整影响；修改系统底层配置或升级 macOS / Beta 前建议先做好 **时间机器（Time Machine）备份**。本软件仅供个人学习与跨地区开发测试参考。

### 3. 网络请求与隐私说明

- 应用不含任何统计埋点或广告 SDK，不收集、不上传个人身份信息。
- 体检期间会向以下外部端点发起必要只读请求：`api.github.com` / `github.com`（连通性与 Star 数检查）、Apple 公开探针域名（`ls.apple.com`、`guzzoni.apple.com`、`gs-loc.apple.com`、`apple-relay.*`、`mask-api.icloud.com`、`updates.cdn-apple.com`）、`chatgpt.com/cdn-cgi/trace`，以及 `my.ippure.com`（不可达时自动降级 `ipinfo.io`）用于评估出口纯净度。
- 完整公网 IP 仅在内存中完成分流比对后即刻脱敏为 `a.b.*.*` 并丢弃，界面展示、脱敏报告与 AI 提示词均不包含完整真实 IP、经纬度坐标、密码或订阅链接（出口为 `CN` 时进一步隐藏 ASN 与城市信息）。
- 使用「交给 AI 全搞定」时，脱敏指令会写入本机仅当前用户可读文件 `~/Library/Caches/MacOverseas/ai-handoff-latest.md`（权限 `0600`）；若你主动点击网页版 AI（如 ChatGPT / Claude / Grok / Perplexity），脱敏指令会经由 URL 参数传给对应网页。

## 从源码构建（macOS 13+，需 Xcode Command Line Tools）

```bash
bash build.sh                 # 运行全量单元测试并编译 Universal 2（arm64 + x86_64）App
bash Tools/package.sh         # 生成 Universal 2 ZIP 与 SHA-256 校验文件
```

## 致谢与开源许可

- 定位、国家码与安全还原引擎：**[chuupiAye/macgps](https://github.com/chuupiAye/macgps)**（MIT License）
- 内置国行 macOS Apple 智能区码解锁组件（`RegionSpoof.kext`、`install.sh`）：**[SkyBlue997/enableMacosAI](https://github.com/SkyBlue997/enableMacosAI)**（Apache License 2.0，完整许可证与修改声明位于 `Vendor/enableMacosAI/LICENSE`、`Vendor/enableMacosAI/NOTICE.txt` 及 App Bundle 内）

## 许可证

本仓库原创代码采用 [MIT License](LICENSE)；内置第三方组件 `enableMacosAI` 沿用其原始 [Apache-2.0 License](Vendor/enableMacosAI/LICENSE)。
