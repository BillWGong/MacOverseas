# Mac外区伴侣（MacOverseas）

专为中国大陆 Mac 用户打造的 **外区设备功能体检、场景化引导伴侣 App（原生 Liquid Glass）+ 交互式网页指南**。

> 与定位修改工具 **[MacGPS（Mac位置修改）](https://github.com/chuupiAye/macgps)** 清晰分工：
> - **MacGPS** 专注做好系统定位修改、高德/国际地图纠偏、`countryd` 同步与安全还原；
> - **MacOverseas（Mac外区伴侣）** 全程**只读免 sudo**，自动读取你的硬件区码（`CH/A` 国行 vs 外版）、SIP、语言、`countryd` 与 6 路实时网络探针，带你逐项解锁外区功能、生成专属代理规则并一键导出 AI Agent 排障提示词。

## 在线交互式网页指南（GitHub Pages）

- 网页版指南：**https://chuupiaye.github.io/mac-overseas/**（零安装，手机电脑都能看；勾选机型、代理客户端和目标场景即可生成专属路线图、代理规则和 AI 提示词）
- 原生 macOS 伴侣 App（Universal 2：Apple Silicon + Intel，macOS 13+，macOS 26+ 自动启用原生 Liquid Glass）：前往 **[Releases](https://github.com/chuupiAye/mac-overseas/releases)** 下载 `MacOverseas-1.1.0-macOS-Universal.zip`

## 覆盖的 8 大外区解锁场景

| 场景 | 核心卡点 | 需要 MacGPS？ | 需要关 SIP？ |
|---|---|---|---|
| **Siri AI / Apple 智能** | 国行 `CH/A` 需 `enableMacosAI` 伪装 `LL/A` + 海外定位与 `countryd` + 全局英文 + 代理 TUN/PCC 中继 | 推荐（替代 `wloc`） | 仅国行需调 SIP（外版免） |
| **Siri ChatGPT 扩展** | 依赖 Apple 智能前置 + OpenAI 支持地区节点（避开香港/大陆）+ `SiriPreferenceExtension` 走 TUN | 联动 Apple 智能 | 同上 |
| **Apple News & News+** | 海外定位 + 锁定 `countryd` + 系统地区 `US/GB/CA/AU`（可保留中文界面）+ 代理放行 | **核心必需** | **无需关闭 SIP** |
| **国际版苹果地图 & 3D** | 去除高德标，解锁 3D 精细城市、Look Around 街景与全球公交 | **核心必需** | **无需关闭 SIP** |
| **聚焦搜索与国际天气** | 恢复海外 Spotlight 知识建议卡片、Wiki 与国际气象雷达 / AQI | 推荐 | **无需关闭 SIP** |
| **iCloud+ 私密代理** | 非云上贵州外区 Apple ID + 放行 `mask.icloud.com` / `*.apple-dns.net` | 可选辅助 | **无需关闭 SIP** |
| **TV+ / 图书 / 播客 / 音乐** | 「媒体与购买项目」切外区 Apple ID（无需退主 iCloud，注意 90 天关联冷却）+ 媒体分流 | 不需要 | **无需关闭 SIP** |
| **开发调试与安全回退** | CoreLocation 多地区测试、副作用说明（iPhone 镜像 / iOS App）与升级前一键安全还原 | **核心工具** | **无需关闭 SIP** |

## 原生 App 核心特性

1. **全程只读体检，绝不索要管理员密码**：
   - 通过 IOKit 读取 `region-info` 并区分**国行 `CH/A` / 已伪装 `RegionSpoof.kext` / 原生外版**三态；
   - 只读解析 `/private/var/db/eligibilityd/eligibility.plist` 与 `eligibility_inputs.plist`，直接展示 `GREYMATTER`（基础 Apple 智能）与 `AMERICIUM`（新版 LLM Siri 及 `HAS_LINWOOD` 灰度门）、App Store / iCloud 地区与 `countryd` 写入进程；
   - 后台并行运行非阻塞网络探针（`pep/gcc`、`gspe19-ssl`、`guzzoni.apple.com`、`apple-relay`、`chatgpt.com/cdn-cgi/trace`、`mask.icloud.com`），配合双重实测 Apple MITM 拦截与 IPv6 旁路检测。
2. **极简「功能启动台」交互（3 秒看懂、告别臃肿文档墙）**：
   - 首页只保留 **8 个原生大图标瓷砖**：绿色标「已可用」、橙色标「差 N 步」，已完成项不再显示旧配置教程；
   - 点击未完成功能弹出极简二选一：**「✨ 一键交给 AI 全搞定」**（自动跳过已完成项，把剩余待办、国行 `enableMacosAI` 解锁步骤或免 SIP 路线、以及安全红线一键打包发给电脑上的 AI 代办）或 **「我自己来」**（一次只给 1 步大白话与直达按钮）；
   - 支持点击顶部 **「✨ 交给 AI 全搞定」** 合并处理多项待办（如改一次定位同时解锁 Apple News + 国际版地图），支持 `macgps://select` 安全预填联动 **MacGPS**；脱敏体检详情与进阶手动代理规则收在右上角 `⋯` 菜单中按需取用。

## 从源码构建（macOS 13+，需 Xcode Command Line Tools）

```bash
bash build.sh                 # 运行单元测试并编译 Universal 2（arm64 + x86_64）App
bash Tools/package.sh         # 生成 Universal 2 ZIP 与 SHA-256 校验文件
```

## 致谢与开源许可

- 定位、国家码与安全还原引擎：**[chuupiAye/macgps](https://github.com/chuupiAye/macgps)**（MIT License）
- 内置国行 macOS Apple 智能区码解锁组件（`RegionSpoof.kext`、`install.sh`）：**[SkyBlue997/enableMacosAI](https://github.com/SkyBlue997/enableMacosAI)**（Apache License 2.0，完整许可证与声明位于 `Vendor/enableMacosAI/LICENSE` 及 App Bundle 内）

## 许可证

本仓库原创代码采用 [MIT License](LICENSE)；内置第三方组件 `enableMacosAI` 沿用其原始 [Apache-2.0 License](Vendor/enableMacosAI/LICENSE)。
