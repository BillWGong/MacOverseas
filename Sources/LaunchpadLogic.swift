import Foundation

extension ScenarioID {
    var tileCaption: String {
        switch self {
        case .appleIntelligence: return "Apple 智能"
        case .chatgptExtension: return "ChatGPT 扩展"
        case .appleNews: return "Apple News"
        case .intlMaps: return "国际版地图"
        case .spotlightWeather: return "聚焦与天气"
        case .privateRelay: return "私密代理"
        case .mediaSuite: return "TV+ 与媒体"
        case .devAndSafety: return "安全回退"
        }
    }
}

enum LaunchTileStatus: Equatable {
    case checking
    case available
    case remaining(Int)
    case confirm
    case unsupported
    case recovery

    var label: String {
        switch self {
        case .checking: return "检测中"
        case .available: return "已可用"
        case .remaining(let n): return "差 \(n) 步"
        case .confirm: return "待确认"
        case .unsupported: return "暂不支持"
        case .recovery: return "一键还原"
        }
    }
}

struct LaunchNextAction: Equatable {
    enum Destination: Equatable {
        case builtInLocation(preset: BuiltInLocationPreset, switchRegionToUS: Bool)
        case builtInSwitchRegionToUS
        case builtInResetMapsCache
        case builtInRegionSpoofInstall
        case builtInRegionSpoofRefresh
        case builtInRecoveryGuide
        case copyBootArgsCleanup
        case settings(url: String)
        case networkApp
    }

    let summary: String
    let buttonLabel: String
    let destination: Destination
    let canRefreshPCC: Bool
    let canCopyProxyAI: Bool
}

struct LaunchpadState {
    let snapshot: SystemEnvironmentSnapshot
    let evaluations: [ScenarioID: ScenarioEvaluation]
    var manualConfirmed: Set<String>

    init(snapshot: SystemEnvironmentSnapshot, manualConfirmed: Set<String>) {
        self.snapshot = snapshot
        self.manualConfirmed = manualConfirmed
        let all = ScenarioEvaluator.evaluateAll(snapshot: snapshot, probesLoading: false)
        self.evaluations = Dictionary(uniqueKeysWithValues: all.map { ($0.scenario, $0) })
    }

    func totalSteps(for scenario: ScenarioID) -> Int {
        evaluations[scenario]?.steps.count ?? 0
    }

    func remainingSteps(for scenario: ScenarioID) -> [ScenarioStep] {
        evaluations[scenario]?.steps.filter { !$0.isEffectivelyDone(manualDoneIDs: manualConfirmed) } ?? []
    }

    func completedCount(for scenario: ScenarioID) -> Int {
        totalSteps(for: scenario) - remainingSteps(for: scenario).count
    }

    func status(for scenario: ScenarioID) -> LaunchTileStatus {
        if scenario == .devAndSafety { return .recovery }
        if scenario == .appleIntelligence && (!snapshot.isAppleSilicon || !snapshot.supportsAppleIntelligenceOS) {
            return .unsupported
        }
        if scenario == .chatgptExtension && (!snapshot.isAppleSilicon || !snapshot.supportsChatGPTExtensionOS) {
            return .unsupported
        }
        let todo = remainingSteps(for: scenario)
        if todo.isEmpty { return .available }
        if todo.allSatisfy(\.isManualCheckable) { return .confirm }
        return .remaining(todo.count)
    }

    func unsupportedReason(for scenario: ScenarioID) -> String {
        if !snapshot.isAppleSilicon {
            return "当前为 Intel 芯片 Mac，硬件不支持端侧 Apple 智能（Apple News、国际版地图等仍可在本软件内免 SIP 一键解锁）。"
        }
        let minOS = (scenario == .chatgptExtension) ? "macOS 15.2" : "macOS 15.1"
        return "当前系统为 macOS \(snapshot.osMajorVersion).\(snapshot.osMinorVersion)，低于 \(minOS) 最低门槛。系统本身暂不支持该功能，请勿为它降低系统安全性；建议升级系统后再解锁（Apple News 与国际版地图仍可免 SIP 正常解锁）。"
    }

    var pendingScenarios: [ScenarioID] {
        ScenarioID.allCases.filter {
            switch status(for: $0) {
            case .remaining, .confirm: return true
            default: return false
            }
        }
    }

    var compactStatusChipText: String {
        let region = snapshot.regionClass.shortBadge
        let exitText = snapshot.probes.pepGcc.map { "出口 \($0)" } ?? "出口待检"
        let betaTag = snapshot.isBetaOS ? " · Beta" : ""
        return "\(region) · \(exitText)\(betaTag)"
    }

    func availableNote(for scenario: ScenarioID) -> String {
        let betaNote = snapshot.isBetaOS ? "（当前为测试版系统，每次 Beta 升级前建议先在「安全回退」还原定位，升级后如区码掉线再点一次刷新即可。）" : ""
        if scenario == .appleIntelligence && snapshot.eligibility.americiumLinwoodBlocked {
            return "基础 Apple 智能已可用（写作工具 / 图乐园 / 照片消除）。新版 LLM Siri 灰度门由苹果服务端逐步开放。\(betaNote)"
        }
        return "各项条件都已满足，直接打开就能用，无需重复配置。\(betaNote)"
    }

    func nextAction(for step: ScenarioStep) -> LaunchNextAction {
        let accountURL = "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings"
        let siriURL = "x-apple.systempreferences:com.apple.Siri-Settings.extension"

        switch step.id {
        case "ai.step1":
            if snapshot.amfiBypassDetected {
                if snapshot.regionClass.isChinaMainland || snapshot.hasRegionSpoofKext {
                    return LaunchNextAction(
                        summary: "检测到启动参数含 amfi_get_out_of_my_way，会拦住云端 Siri；软件内一键清理并安装驱动即可。",
                        buttonLabel: "一键清理并安装解锁",
                        destination: .builtInRegionSpoofInstall,
                        canRefreshPCC: false,
                        canCopyProxyAI: false
                    )
                }
                return LaunchNextAction(
                    summary: "外版机型无需安装 kext！但启动参数含 amfi_get_out_of_my_way 会拦住云端 Siri，复制清理命令在终端移除并重启即可。",
                    buttonLabel: "复制清理 boot-args 命令",
                    destination: .copyBootArgsCleanup,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            if snapshot.hasRegionSpoofKext && snapshot.regionClass.isHardwareRegionReady {
                return LaunchNextAction(
                    summary: "区码伪装扩展已安装，刷新一次 Apple 智能资格缓存即可生效。",
                    buttonLabel: "一键刷新 AI 资格",
                    destination: .builtInRegionSpoofRefresh,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            if snapshot.regionClass.isChinaMainland {
                if snapshot.sip.kextSigningDisabled {
                    return LaunchNextAction(
                        summary: "恢复模式已放行！直接在软件内一键安装内置国行区码解锁（RegionSpoof），无需跳 GitHub 或敲终端。",
                        buttonLabel: "一键安装国行区码解锁",
                        destination: .builtInRegionSpoofInstall,
                        canRefreshPCC: false,
                        canCopyProxyAI: false
                    )
                }
                return LaunchNextAction(
                    summary: "国行可改区码！只需先在开机恢复模式放行 1 次第三方扩展，重启回来即可在本软件内一键安装。",
                    buttonLabel: "查看 3 步恢复模式引导",
                    destination: .builtInRecoveryGuide,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            if case .nativeOverseas = snapshot.regionClass {
                return LaunchNextAction(
                    summary: "你的原生外版设备无需装 kext 或关 SIP；如仍被系统资格缓存误拦，重启一次或在系统设置重新开关 Apple 智能即可刷新。",
                    buttonLabel: "打开 Apple 智能与 Siri 设置",
                    destination: .settings(url: siriURL),
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            return LaunchNextAction(
                summary: "未能自动读取硬件区码，请先核对机型销售区码再决定是否需要国行区码解锁。",
                buttonLabel: "打开 Apple 智能与 Siri 设置",
                destination: .settings(url: siriURL),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "ai.step2":
            if snapshot.eligibility.effectiveAppStoreRegion == "CN" {
                return LaunchNextAction(
                    summary: "在「媒体与购买项目」切到外区 Apple ID（不影响主 iCloud 照片）。",
                    buttonLabel: "打开账户设置",
                    destination: .settings(url: accountURL),
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            return LaunchNextAction(
                summary: "核对系统语言与 Siri 语言一致（基础 Apple 智能已支持中文）。",
                buttonLabel: "打开 Siri 设置",
                destination: .settings(url: siriURL),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "ai.step3":
            return LaunchNextAction(
                summary: "直接在本软件内一键定位到美国并锁定国家码（抵御国内 Wi-Fi 干扰），无需再装别的软件。",
                buttonLabel: "一键切美区海外定位",
                destination: .builtInLocation(preset: .applePark, switchRegionToUS: false),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "gpt.step2":
            return LaunchNextAction(
                summary: "打开系统设置启用「使用 ChatGPT」（如报不可用，临时全局关开一次开关即可）。",
                buttonLabel: "打开 Siri 与 ChatGPT 设置",
                destination: .settings(url: siriURL),
                canRefreshPCC: true,
                canCopyProxyAI: false
            )

        case "news.step1":
            if !snapshot.countrydCombined.contains("CN"),
               !snapshot.countrydCombined.isEmpty,
               !CompanionParsers.newsSupportedRegions.contains(snapshot.systemRegionCode) {
                return LaunchNextAction(
                    summary: "海外定位已就绪！免密码、免关 SIP，点下方一键将系统地区切为美国（仍保留中文界面）。",
                    buttonLabel: "一键切美区地区（保中文）",
                    destination: .builtInSwitchRegionToUS,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            return LaunchNextAction(
                summary: "免关 SIP！直接在本软件内一键定位美区并将系统地区切为 US（保留中文界面），完事重启即可。",
                buttonLabel: "一键切美区定位（保中文）",
                destination: .builtInLocation(preset: .applePark, switchRegionToUS: true),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "maps.step2":
            if snapshot.tileGroupStatus == .chinaAutoNavi && !snapshot.countrydCombined.contains("CN") {
                return LaunchNextAction(
                    summary: "海外定位已就绪，仅残留旧的高德地图缓存；点下方免密码一键清理缓存后重开地图即可。",
                    buttonLabel: "一键重置地图缓存",
                    destination: .builtInResetMapsCache,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            return LaunchNextAction(
                summary: "免关 SIP！直接在本软件内一键定位到旧金山并锁定国家码，重启后去掉高德标解锁 3D 街景。",
                buttonLabel: "一键切旧金山解锁地图",
                destination: .builtInLocation(preset: .sanFrancisco, switchRegionToUS: false),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "spot.step1":
            if !snapshot.countrydCombined.contains("CN"),
               !snapshot.countrydCombined.isEmpty,
               (snapshot.systemRegionCode == "CN" || snapshot.systemRegionCode.isEmpty) {
                return LaunchNextAction(
                    summary: "海外定位已就绪！免密码一键将系统地区切为美国（保留中文界面），即可恢复海外搜索与天气。",
                    buttonLabel: "一键切美区地区（保中文）",
                    destination: .builtInSwitchRegionToUS,
                    canRefreshPCC: false,
                    canCopyProxyAI: false
                )
            }
            return LaunchNextAction(
                summary: "免关 SIP！直接在本软件内一键切到美区定位并同步地区（保留中文），重启恢复海外搜索与天气。",
                buttonLabel: "一键切美区海外定位",
                destination: .builtInLocation(preset: .applePark, switchRegionToUS: true),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "relay.step1":
            return LaunchNextAction(
                summary: "主 iCloud 需为非云上贵州的外区 iCloud+ 账号，并在设置中打开「私密代理」。",
                buttonLabel: "打开 Apple 账户设置",
                destination: .settings(url: accountURL),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        case "media.step1":
            return LaunchNextAction(
                summary: "在「媒体与购买项目」登录外区 Apple ID（无需退主 iCloud，注意勿频繁切 Apple Music 防 90 天限制）。",
                buttonLabel: "打开账户与媒体设置",
                destination: .settings(url: accountURL),
                canRefreshPCC: false,
                canCopyProxyAI: false
            )

        default:
            let appLabel = snapshot.detectedProxyAppName.map { "打开 \($0)" } ?? "打开网络设置"
            let summary: String
            if snapshot.probes.appleMITMDetected && step.id == "ai.step4" {
                summary = "检测到代理正在解密 Apple 连接（旧版 wloc 残留），请先关闭 Apple MITM 再试。"
            } else if snapshot.probes.proxyMode == .systemProxyOnly {
                summary = "打开代理软件的「TUN / 增强模式」并选海外节点（Surge 顺便关掉「设为系统代理」）。"
            } else if step.id == "gpt.step1" {
                summary = "打开代理「TUN 模式」并切到美国 / 日本 / 新加坡节点（OpenAI 不支持香港出口）。"
            } else {
                summary = "确保代理已开「TUN 模式」并选海外节点；规则模式不通可先切「全局」或点下方交给 AI 配好。"
            }
            return LaunchNextAction(
                summary: summary,
                buttonLabel: appLabel,
                destination: .networkApp,
                canRefreshPCC: step.id == "ai.step4",
                canCopyProxyAI: true
            )
        }
    }

    var sanitizedReport: String {
        CompanionPromptGenerator.diagnosticReport(snapshot: snapshot, appVersion: appVersionString)
    }

    var cleanlinessReport: ProxyCleanlinessReport {
        ProxyCleanlinessEvaluator.evaluate(probes: snapshot.probes)
    }

    var sanitizedCleanlinessReport: String {
        CompanionPromptGenerator.proxyCleanlinessReport(snapshot: snapshot, appVersion: appVersionString)
    }

    var cleanlinessAIPrompt: String {
        CompanionPromptGenerator.aiCleanlinessOptimizePrompt(snapshot: snapshot, appVersion: appVersionString)
    }

    var shouldShowAppleCDNNotice: Bool {
        snapshot.probes.appleCDN.status.isSlowProxied
            || snapshot.appleCDNSpeedup.activeUAFDownloadCount > 0
            || snapshot.appleCDNSpeedup.hostsSpeedupActive
    }

    var appleCDNDirectRuleSnippet: String {
        """
        # Mac外区伴侣 · Apple 模型 / 更新 CDN 直连国内满速规则（防 Apple 智能卡 13%）
        # 仅放行静态模型下载 CDN 直连国内，Apple 智能资格 / Siri / PCC / ChatGPT 仍走外区代理
        DOMAIN-SUFFIX,cdn-apple.com,DIRECT

        # 如使用 Clash Verge / Mihomo / OpenClash 且开启 fake-ip，请在 dns.fake-ip-filter 追加：
        # - '+.cdn-apple.com'
        """
    }

    func relatedProxyScenarios(for scenes: [ScenarioID]) -> [ScenarioID] {
        var set = Set(scenes.filter { remainingSteps(for: $0).contains(where: \.relatedProxySection) })
        if set.contains(.chatgptExtension) { set.insert(.appleIntelligence) }
        if set.contains(.appleIntelligence) { set.insert(.intlMaps) }
        return ScenarioID.allCases.filter { set.contains($0) }
    }

    func buildAIHandoff(for target: ScenarioID?) -> String? {
        if let target {
            guard !remainingSteps(for: target).isEmpty else { return nil }
            return CompanionPromptGenerator.aiDoItAllPrompt(
                snapshot: snapshot,
                focusScenario: target,
                manualDoneIDs: manualConfirmed,
                appVersion: appVersionString
            )
        }
        let scenes = pendingScenarios
        guard !scenes.isEmpty else { return nil }
        if scenes.count == 1, let only = scenes.first {
            return CompanionPromptGenerator.aiDoItAllPrompt(
                snapshot: snapshot,
                focusScenario: only,
                manualDoneIDs: manualConfirmed,
                appVersion: appVersionString
            )
        }

        let sceneNames = scenes.map(\.tileCaption).joined(separator: "、")
        let taskBlocks = scenes.map { scene -> String in
            let stepsText = remainingSteps(for: scene).map { step -> String in
                let act = nextAction(for: step)
                let why = step.blockerReason ?? "待确认"
                var line = "  - 第 \(step.number) 步（\(step.title)）：\(why)\n    做法：\(act.summary)"
                switch act.destination {
                case .builtInLocation(let preset, let sw):
                    line += "\n    提示：Mac外区伴侣已内置定位引擎，点「\(act.buttonLabel)」即可完成（\(preset.displayName)\(sw ? " + 切 US 地区保中文" : "")）"
                case .builtInSwitchRegionToUS:
                    line += "\n    提示：海外定位已就绪，在 Mac外区伴侣点「\(act.buttonLabel)」即可免密码切换 AppleLocale 为 US（保留中文界面）"
                case .builtInRegionSpoofInstall, .builtInRecoveryGuide, .builtInRegionSpoofRefresh:
                    line += "\n    提示：Mac外区伴侣已内置 enableMacosAI（Apache-2.0），恢复模式放行后可直接在软件内一键安装"
                case .copyBootArgsCleanup:
                    line += "\n    提示：外版机型无需安装 kext，只需检查 `nvram boot-args` 移除 `amfi_get_out_of_my_way` 后重启"
                case .settings(let url):
                    line += "\n    系统设置：`open \"\(url)\"`"
                case .builtInResetMapsCache, .networkApp:
                    break
                }
                return line
            }.joined(separator: "\n")
            return "- **\(scene.tileCaption)**\n\(stepsText)"
        }.joined(separator: "\n")

        let needsRegionSpoof = scenes.contains { scene in
            remainingSteps(for: scene).contains { $0.id == "ai.step1" } && snapshot.regionClass.isChinaMainland
        }
        let sipPolicy = needsRegionSpoof
            ? "涉及国行 CH/A 解锁 Apple 智能：Mac外区伴侣已内置 `enableMacosAI`（`RegionSpoof.kext`，Apache-2.0）；只需带我在恢复模式放行第三方内核扩展 + `csrutil enable --without kext`，重启回桌面后直接在软件里点「一键安装国行区码解锁」即可（提前告知副作用：无法运行 iOS App，可随时在安全回退一键卸载）。"
            : "本次待办全部属于免 SIP 场景：**全程不要关闭 SIP 或降低系统安全性！**"

        let proxyScopes = relatedProxyScenarios(for: scenes)
        let proxyDomainsNote: String
        if proxyScopes.isEmpty {
            proxyDomainsNote = ""
        } else {
            let active = Set(proxyScopes)
            let matchedSections = SharedRuleCatalog.sections.filter { !$0.scenarios.isDisjoint(with: active) }
            let proxyDomains = matchedSections.flatMap { sec in
                sec.rules.filter { $0.policy == nil }.map { "\($0.type),\($0.value)" }
            }
            let directDomains = matchedSections.flatMap { sec in
                sec.rules.filter { $0.policy == "DIRECT" }.map { "\($0.type),\($0.value),DIRECT" }
            }
            let directClause = directDomains.isEmpty
                ? ""
                : "；同时将静态模型下载 CDN（\(directDomains.joined(separator: "、"))）置顶设为 **DIRECT 直连国内满速**（Mihomo `fake-ip-filter` 追加 `+.cdn-apple.com`），不要把 `cdn-apple.com` 走海外代理以防 Apple 智能下载卡 13%"
            let needsProcs = active.contains(.appleIntelligence) || active.contains(.chatgptExtension)
            proxyDomainsNote = "\n- **代理分流合并一次改完**：自动查找我电脑上运行的 Clash Verge / FlClash / Surge / Shadowrocket 真实配置与真实节点分组名，**先备份原文件**，经我同意后把走海外代理的域名（\(proxyDomains.joined(separator: "、"))\(needsProcs ? " 及 assistantd/Siri/SiriPreferenceExtension 等 AI 进程" : "")）置顶\(directClause)，确认已开启 TUN/增强模式（Surge 只开增强模式、关闭系统代理），彻底关闭旧版 `wloc` 残留的 Apple MITM；Mihomo `fake-ip-filter` 请用 `+.` 前缀。"
        }

        return """
        我想在这台 Mac 上把「**\(sceneNames)**」这 \(scenes.count) 项外区功能一次全部搞定，不想自己折腾术语和配置文件。请你作为运行在我这台 Mac 上的 AI 助手，**合并重复操作（一次定位、一次改代理即可同时解锁多项）**，一步步带我办完！

        ## 1. 待办清单（已完成的请直接跳过，不要重复折腾）
        \(taskBlocks)

        ## 2. 本机实时脱敏现状（不含坐标、IP、密码、本地路径或订阅链接）
        \(sanitizedReport)

        ## 3. 请按零门槛方式帮我完成
        - **先只读核查**：核实 `pep/gcc`、`scutil --proxy`、`countryd` 等真实现状再动手。
        - **SIP 策略**：\(sipPolicy)\(proxyDomainsNote)
        - **人机分工**：能你代劳的先备份并征得我同意再改；必须我本人点的（在软件内点一键按钮、输管理员密码、登录外区 ID、进恢复模式、重启 Mac），每次用 1-2 句大白话告诉我点哪里，等我回复「好了」再做下一步。
        - **安全红线**：严禁删除 `/var/db/mac-location-preferences-probe/` 下的原始备份；遇 Siri/PCC `32001` 限流立刻停手等待冷却；全部搞定后帮我只读验收并提醒我回到「Mac外区伴侣」点刷新确认变绿！
        """
    }

    /// Concise URL-safe prompt preserving every pending blocker and core telemetry for deep-link prefill.
    func buildCompactAIHandoff(for target: ScenarioID?) -> String {
        let scenes: [ScenarioID]
        if let target {
            scenes = [target]
        } else {
            scenes = pendingScenarios
        }
        let names = scenes.map(\.tileCaption).joined(separator: "、")
        let todoLines = scenes.flatMap { scene -> [String] in
            let steps = remainingSteps(for: scene)
            if steps.isEmpty {
                return ["- \(scene.tileCaption)：自动体检全绿，但实际使用异常，请帮忙深查"]
            }
            return steps.map { step in
                let why = step.blockerReason ?? "待确认"
                return "- \(scene.tileCaption) 第\(step.number)步(\(step.title))：\(why)"
            }
        }.joined(separator: "\n")

        let s = snapshot
        let p = s.probes
        let comb = s.countrydCombined.isEmpty ? "none" : s.countrydCombined.joined(separator: ",")
        return """
        帮我在这台 Mac 上搞定「\(names)」（跳过已完成项，改前先备份并征得我同意，严禁删 /var/db/mac-location-preferences-probe/）：
        \(todoLines)

        本机脱敏现状：
        - 机型/区码：\(s.hardwareModel) | \(s.regionClass.shortBadge) | SIP kext放行=\(s.sip.kextSigningDisabled) | RegionSpoof=\(s.hasRegionSpoofKext) | AMFI绕过=\(s.amfiBypassDetected)
        - 网络：\(p.proxyMode.shortLabel) | 客户端=\(s.detectedProxyAppName ?? "未知") | pep/gcc=\(p.pepGcc ?? "fail") | MITM=\(p.appleMITMDetected) | Siri=\(p.siri.reportCode) | PCC=\(p.pccRelay.reportCode) | ChatGPT=\(p.chatgpt.reportCode) | 模型CDN=\(p.appleCDN.status.shortText)
        - 地区/定位：AppleLocale=\(s.localeIdentifier) | countryd=\(comb)(\(s.countrydLocked ? "锁" : "未锁")) | 地图源=\(s.tileGroupStatus.label)
        - 说明：Mac外区伴侣已内置定位引擎与国行 enableMacosAI 解锁；如需改代理请先查真实配置与分组名再置顶规则，每步用大白话告诉我点哪里。
        """
    }
}

// MARK: - Organic Star Guidance & GitHub Network Gate State Machine

enum StarPromptContext: Equatable {
    case onboardingNetworkCheck
    case aiUnlocked
    case allUnlocked
    case manualSupport
}

enum GitHubConnectivityStatus: Equatable {
    case checking
    case reachable(latencyMs: Int, stars: Int?)
    case unreachable(detail: String)

    func badgeText(cachedStars: Int?) -> String {
        let stars = { () -> Int? in
            if case .reachable(_, let s) = self, let s, s > 0 { return s }
            return (cachedStars ?? 0) > 0 ? cachedStars : nil
        }()
        let starSuffix = stars.map { " · \($0) Stars" } ?? ""
        switch self {
        case .checking:
            return "正在检测 GitHub 连通性…"
        case .reachable(let ms, _):
            return "GitHub 连通正常（\(ms)ms）· yushu-ing/MacOverseas\(starSuffix)"
        case .unreachable:
            return "暂无法连上 GitHub · 请先开启海外代理"
        }
    }
}

struct StarPromptFlags: Equatable {
    var hasStarred: Bool
    var seenOnboarding: Bool
    var seenAIPending: Bool
    var seenAnyPending: Bool
    var promptedAIUnlocked: Bool
    var promptedAllUnlocked: Bool

    static let empty = StarPromptFlags(
        hasStarred: false,
        seenOnboarding: false,
        seenAIPending: false,
        seenAnyPending: false,
        promptedAIUnlocked: false,
        promptedAllUnlocked: false
    )
}

enum StarPromptCoordinator {
    static func shouldShowOnboarding(flags: StarPromptFlags) -> Bool {
        !flags.hasStarred && !flags.seenOnboarding
    }

    /// Evaluates one-time unlock celebration Star prompts while persisting cross-reboot pending state.
    /// Guarantees:
    /// 1. Silent forever once user has starred.
    /// 2. Each milestone fires at most once per machine.
    /// 3. Never double-prompts if AI unlock and all-unlocked happen on the same transition.
    /// 4. Only celebrates genuine pending -> available transitions (in-session or across Mac reboot).
    static func evaluateUnlockMilestone(
        previous: LaunchpadState?,
        current: LaunchpadState,
        flags: StarPromptFlags
    ) -> (prompt: StarPromptContext?, updatedFlags: StarPromptFlags) {
        var next = flags
        let aiStatus = current.status(for: .appleIntelligence)
        let aiNowReady = (aiStatus == .available)
        let aiNowPending: Bool
        switch aiStatus {
        case .remaining, .confirm: aiNowPending = true
        default: aiNowPending = false
        }
        let allNowReady = current.pendingScenarios.isEmpty
        let anyNowPending = !allNowReady

        let aiWasPending: Bool = {
            if flags.seenAIPending { return true }
            guard let prev = previous else { return false }
            switch prev.status(for: .appleIntelligence) {
            case .remaining, .confirm: return true
            default: return false
            }
        }()
        let anyWasPending: Bool = {
            if flags.seenAnyPending { return true }
            guard let prev = previous else { return false }
            return !prev.pendingScenarios.isEmpty
        }()

        if aiNowPending { next.seenAIPending = true }
        if anyNowPending { next.seenAnyPending = true }

        guard !flags.hasStarred else { return (nil, next) }

        if allNowReady && anyWasPending && !flags.promptedAllUnlocked {
            next.promptedAllUnlocked = true
            if aiNowReady { next.promptedAIUnlocked = true }
            return (.allUnlocked, next)
        }

        if aiNowReady && aiWasPending && !flags.promptedAIUnlocked {
            next.promptedAIUnlocked = true
            return (.aiUnlocked, next)
        }

        return (nil, next)
    }
}
