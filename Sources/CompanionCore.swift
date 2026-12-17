import Darwin
import Foundation
import IOKit
import Security
import SystemConfiguration

// MARK: - Core Enums & Models

enum DeviceRegionClass: Equatable {
    case chinaMainland(code: String)
    case spoofedByKext(code: String)
    case nativeOverseas(code: String)
    case unknown

    var displayLabel: String {
        switch self {
        case .chinaMainland(let code): return "国行机型（\(code)）"
        case .spoofedByKext(let code): return "已通过 kext 伪装（\(code)）"
        case .nativeOverseas(let code): return "原生外版（\(code)）"
        case .unknown: return "未能读取销售区码"
        }
    }

    var shortBadge: String {
        switch self {
        case .chinaMainland(let code): return "国行 \(code)"
        case .spoofedByKext(let code): return "已伪装 \(code)"
        case .nativeOverseas(let code): return "外版 \(code)"
        case .unknown: return "未知区码"
        }
    }

    var isChinaMainland: Bool {
        if case .chinaMainland = self { return true }
        return false
    }

    var isHardwareRegionReady: Bool {
        switch self {
        case .spoofedByKext, .nativeOverseas: return true
        case .chinaMainland, .unknown: return false
        }
    }
}

struct SIPStatusInfo: Equatable {
    let rawSummary: String
    let isEnabled: Bool
    let isCustom: Bool
    let kextSigningDisabled: Bool
}

enum ProxyModeKind: Equatable {
    case systemProxyOnly
    case tunActive
    case tunAndSystemProxy
    case directOrRouter

    var label: String {
        switch self {
        case .systemProxyOnly: return "仅系统 HTTP/SOCKS 代理（未开 TUN）"
        case .tunActive: return "已开启 TUN / 增强模式"
        case .tunAndSystemProxy: return "已开 TUN + 系统代理双开"
        case .directOrRouter: return "直连或旁路由透明网关"
        }
    }

    var shortLabel: String {
        switch self {
        case .systemProxyOnly: return "仅系统代理"
        case .tunActive: return "TUN 正常"
        case .tunAndSystemProxy: return "TUN + 系统代理双开"
        case .directOrRouter: return "直连 / 旁路由"
        }
    }
}

enum ActiveTileGroupStatus: Equatable {
    case missing
    case chinaAutoNavi
    case international
    case unknown(sizeBytes: Int)

    var label: String {
        switch self {
        case .missing: return "未生成瓦片配置"
        case .chinaAutoNavi: return "高德国内服"
        case .international: return "国际服正常"
        case .unknown(let sz): return "已生成（\(sz)B）"
        }
    }
}

enum ProxyClientKind: String, CaseIterable, Equatable {
    case clashYAML = "clash_yaml"
    case clashScript = "clash_script"
    case surgeSGModule = "surge_sgmodule"
    case routerTransparent = "router"

    var shortName: String {
        switch self {
        case .clashYAML: return "Clash 系列"
        case .clashScript: return "Clash 脚本(进阶)"
        case .surgeSGModule: return "Surge / 小火箭"
        case .routerTransparent: return "软路由 / 旁路由"
        }
    }

    var fullName: String {
        switch self {
        case .clashYAML: return "Clash Verge / FlClash / Mihomo"
        case .clashScript: return "Clash Verge Rev（自动脚本，适合进阶用户）"
        case .surgeSGModule: return "Surge Mac / Shadowrocket"
        case .routerTransparent: return "软路由 / 旁路由透明网关"
        }
    }

    var whereToUseHint: String {
        switch self {
        case .clashYAML:
            return "不会用可直接点「让 AI 帮我改好」，或先切「全局模式」+ 开「TUN 模式」。手动改：打开 Clash Verge Rev / Mihomo Party → 订阅 → 编辑「全局扩展覆写配置」→ 务必把代码里的 PROXY 改成你订阅里真实存在的分组名（如「节点选择」），否则配置会加载失败；FlClash / ClashX 请仅复制规则行，sing-box / Hiddify / v2rayN 请直接让 AI 帮你改。"
        case .clashScript:
            return "进阶用法（仅限 Clash Verge Rev）：左侧「订阅」→ 编辑「全局扩展脚本」→ 把 PROXY 替换为真实海外分组名后粘贴保存；看不懂代码请直接点「让 AI 帮我改好」。"
        case .surgeSGModule:
            return "Surge 用户请先点顶部菜单栏图标 → 只勾选「增强模式」、取消勾选「设为系统代理」。下方规则可直接另存为独立 .sgmodule 模块启用；若手动粘贴到已有配置，请只复制 [Rule] 下面各行（不要出现两个 [Rule] 标题）。"
        case .routerTransparent:
            return "通用规则清单：请将下面规则放到 OpenClash / PassWall / sing-box / Hiddify 规则最前面，并把 PROXY 替换为你的真实海外节点分组名，确认放行 UDP 443；不会改可直接点「让 AI 帮我改好」。"
        }
    }
}

enum ProbeOutcome: Equatable {
    case pending
    case ok(detail: String)
    case blocked(detail: String)
    case timeout
    case failed(detail: String)

    var isOK: Bool {
        if case .ok = self { return true }
        return false
    }

    var isFailure: Bool {
        switch self {
        case .blocked, .timeout, .failed: return true
        case .pending, .ok: return false
        }
    }

    var shortText: String {
        switch self {
        case .pending: return "检测中"
        case .ok(let d): return d.isEmpty ? "连通" : d
        case .blocked(let d): return d.isEmpty ? "地区受限" : d
        case .timeout: return "超时"
        case .failed(let d): return d.isEmpty ? "失败" : d
        }
    }

    var reportCode: String {
        switch self {
        case .pending: return "pending"
        case .ok(let d): return d.isEmpty ? "OK" : "OK(\(d))"
        case .blocked(let d): return d.isEmpty ? "BLOCKED" : "BLOCKED(\(d))"
        case .timeout: return "TIMEOUT"
        case .failed(let d): return d.isEmpty ? "FAIL" : "FAIL(\(d))"
        }
    }
}

struct MacGPSInstallInfo: Equatable {
    let path: String
    let version: String?
    let supportsDeepLink: Bool
    let syncCountryEnabled: Bool?
    let lastOperationAction: String?

    var displayLabel: String {
        if let v = version, !v.isEmpty {
            return "已安装 v\(v)"
        }
        return "已安装"
    }
}

struct EligibilityDomainInfo: Equatable {
    let domain: String
    let answer: Int // 4 = eligible, 2 = ineligible, 1 = unknown
    let status: [String: Int] // 3 = ok, 2 = failing/blocking, 1 = unset
    let eligibleSiriLanguage: String?
    let linwoodAvailability: Int?

    var isEligible: Bool { answer == 4 }

    var failingInputs: [String] {
        status.filter { $0.value == 2 }.map(\.key).sorted()
    }
}

struct EligibilitySnapshot: Equatable {
    let greymatter: EligibilityDomainInfo?
    let americium: EligibilityDomainInfo?
    let foundationModels: EligibilityDomainInfo?
    let siriWithAppIntents: EligibilityDomainInfo?
    let personalQA: EligibilityDomainInfo?
    let countryLocationCodes: [String]
    let countryLocationSetter: String?
    let iCloudCountryCode: String?
    let appStoreCountryCode: String?
    let billingCountryCode: String?
    let deviceLocaleInput: String?
    let linwoodAvailabilityInput: Int?

    static let empty = EligibilitySnapshot(
        greymatter: nil,
        americium: nil,
        foundationModels: nil,
        siriWithAppIntents: nil,
        personalQA: nil,
        countryLocationCodes: [],
        countryLocationSetter: nil,
        iCloudCountryCode: nil,
        appStoreCountryCode: nil,
        billingCountryCode: nil,
        deviceLocaleInput: nil,
        linwoodAvailabilityInput: nil
    )

    var hasAnyData: Bool {
        greymatter != nil || americium != nil || iCloudCountryCode != nil || appStoreCountryCode != nil || !countryLocationCodes.isEmpty
    }

    var effectiveLinwoodAvailability: Int? {
        americium?.linwoodAvailability ?? linwoodAvailabilityInput
    }

    var greymatterAcceptsCurrentLanguage: Bool {
        guard let gm = greymatter else { return false }
        if gm.status["OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH"] == 2 { return false }
        return gm.status["OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE"] == 3
            && gm.status["OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE"] == 3
    }

    var isGreymatterLanguageMismatch: Bool {
        guard let gm = greymatter, !gm.isEligible else { return false }
        return gm.status["OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH"] == 2
    }

    var isGreymatterSiriLanguageBlocked: Bool {
        guard let gm = greymatter, !gm.isEligible else { return false }
        return gm.status["OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE"] == 2
    }

    var americiumLanguageBlocked: Bool {
        guard let am = americium else { return false }
        return am.status["OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE"] == 2
            || am.status["OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE"] == 2
    }

    var americiumLinwoodBlocked: Bool {
        if let am = americium, am.status["OS_ELIGIBILITY_INPUT_HAS_LINWOOD"] == 2 { return true }
        if let avail = effectiveLinwoodAvailability, avail == 0 { return true }
        return false
    }

    var isDeviceRegionBlockedByEligibility: Bool {
        let domains = [greymatter, americium, foundationModels, siriWithAppIntents, personalQA].compactMap { $0 }
        return domains.contains { $0.status["OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE"] == 2 }
    }

    /// True when `eligibilityd` records `CN` / status=2 for `OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION`.
    /// Note: On macOS in China, `countryd` still scans physical Wi-Fi 802.11d beacons (`CN`) in memory after
    /// reboot and writes `CN` into `eligibility_inputs.plist` even when `countryCodeCache.plist` is `US` and
    /// locked (`uchg`). Apple's `GREYMATTER` domain still evaluates `answer == 4` (eligible) once hardware
    /// region and billing region pass, matching `enableMacosAI/install.sh` which ignores `COUNTRY_LOCATION`.
    var isCountryLocationBlockedByEligibility: Bool {
        if let gm = greymatter, gm.status["OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION"] == 2 { return true }
        if let am = americium, am.status["OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION"] == 2 { return true }
        return countryLocationCodes.contains("CN")
    }

    /// True only when `COUNTRY_LOCATION` is actually blocking Apple Intelligence core (`GREYMATTER` not eligible).
    var isGreymatterCountryLocationBlocking: Bool {
        if let gm = greymatter, gm.isEligible { return false }
        return isCountryLocationBlockedByEligibility
    }

    var effectiveAppStoreRegion: String? {
        let code = (appStoreCountryCode ?? billingCountryCode)?.uppercased()
        return (code?.isEmpty == false) ? code : nil
    }

    var effectiveICloudRegion: String? {
        let code = iCloudCountryCode?.uppercased()
        return (code?.isEmpty == false) ? code : nil
    }
}

enum ScenarioID: String, CaseIterable, Equatable {
    case appleIntelligence = "apple_intelligence"
    case chatgptExtension = "chatgpt_extension"
    case appleNews = "apple_news"
    case intlMaps = "intl_maps"
    case spotlightWeather = "spotlight_weather"
    case privateRelay = "private_relay"
    case mediaSuite = "media_suite"
    case devAndSafety = "dev_and_safety"

    var title: String {
        switch self {
        case .appleIntelligence: return "Siri AI / Apple 智能"
        case .chatgptExtension: return "Siri ChatGPT 扩展"
        case .appleNews: return "Apple News & News+"
        case .intlMaps: return "国际版苹果地图 & 3D"
        case .spotlightWeather: return "聚焦搜索与国际天气"
        case .privateRelay: return "iCloud+ 私密代理"
        case .mediaSuite: return "TV+ / 图书 / 播客 / 音乐"
        case .devAndSafety: return "开发调试与安全回退"
        }
    }

    var subtitle: String {
        switch self {
        case .appleIntelligence: return "写作工具、图乐园、照片消除扩图与新版 Siri"
        case .chatgptExtension: return "让 Siri 转交 OpenAI 处理联网查询与深度写作"
        case .appleNews: return "美/英/加/澳区新闻聚合，可保留中文系统界面"
        case .intlMaps: return "去除高德标志，解锁 3D 城市、街景与海外公交"
        case .spotlightWeather: return "海外 Spotlight 知识卡片与国际气象雷达"
        case .privateRelay: return "外区 iCloud+ 启用 Safari 双跳隐私中继"
        case .mediaSuite: return "Apple TV+、外区图书商店、播客榜单与 Apple Music"
        case .devAndSafety: return "CoreLocation 调试、兼容性与系统升级前一键还原"
        }
    }

    var sfSymbol: String {
        switch self {
        case .appleIntelligence: return "sparkles"
        case .chatgptExtension: return "bubble.left.and.text.bubble.right.fill"
        case .appleNews: return "newspaper.fill"
        case .intlMaps: return "map.fill"
        case .spotlightWeather: return "cloud.sun.fill"
        case .privateRelay: return "shield.lefthalf.filled"
        case .mediaSuite: return "play.tv.fill"
        case .devAndSafety: return "wrench.and.screwdriver.fill"
        }
    }

    var sipRequirementLabel: String {
        switch self {
        case .appleIntelligence, .chatgptExtension: return "仅国行 CH/A 需调 SIP"
        case .appleNews, .intlMaps, .spotlightWeather, .privateRelay, .mediaSuite, .devAndSafety:
            return "无需关闭 SIP"
        }
    }

    var needsProxyRules: Bool {
        self != .devAndSafety
    }
}

enum CheckItemStatus: Equatable {
    case pass
    case warning
    case fail
    case pending
    case info
}

struct ScenarioCheckItem: Equatable {
    let title: String
    let value: String
    let status: CheckItemStatus
    let hint: String?
}

enum StepAction: Equatable {
    case openMacGPS(preset: String?, label: String)
    case openURL(label: String, urlString: String)
    case openSystemSettings(label: String, urlString: String)
    case copyCommand(label: String, command: String, toast: String)
    case revealProxyRules(label: String, scenarios: [ScenarioID])
    case copyProxyRules(label: String, scenarios: [ScenarioID])
    case refreshPCCDaemons
    case copyAIProxyFix(label: String, scenario: ScenarioID)
    case copyAIPrompt(label: String, scenario: ScenarioID)
    case recheckNow(label: String)
}

struct ScenarioStep: Equatable {
    let id: String
    let number: Int
    let title: String
    let doneSummary: String
    let blockerReason: String?
    let instructions: [String]
    let statusChecks: [ScenarioCheckItem]
    let completed: Bool? // true = auto-verified done; false = incomplete; nil = manual confirmation
    let primaryAction: StepAction?
    let secondaryActions: [StepAction]
    let relatedProxySection: Bool

    var isManualCheckable: Bool { completed == nil }

    func isEffectivelyDone(manualDoneIDs: Set<String>) -> Bool {
        if let completed { return completed }
        return manualDoneIDs.contains(id)
    }
}

enum ScenarioReadiness: Equatable {
    case ready
    case needsSteps(remaining: Int)
    case infoOnly

    var badgeText: String {
        switch self {
        case .ready: return "已就绪"
        case .needsSteps(let n): return "差 \(n) 步"
        case .infoOnly: return "指南"
        }
    }
}

struct ScenarioEvaluation: Equatable {
    let scenario: ScenarioID
    let readiness: ScenarioReadiness
    let summary: String
    let checks: [ScenarioCheckItem]
    let steps: [ScenarioStep]
    let pitfalls: [String]

    func nextIncompleteStep(manualDoneIDs: Set<String>) -> ScenarioStep? {
        steps.first { !$0.isEffectivelyDone(manualDoneIDs: manualDoneIDs) }
    }

    func remainingStepCount(manualDoneIDs: Set<String>) -> Int {
        steps.filter { !$0.isEffectivelyDone(manualDoneIDs: manualDoneIDs) }.count
    }

    func effectiveReadiness(manualDoneIDs: Set<String>) -> ScenarioReadiness {
        if readiness == .infoOnly { return .infoOnly }
        let rem = remainingStepCount(manualDoneIDs: manualDoneIDs)
        return rem == 0 ? .ready : .needsSteps(remaining: rem)
    }
}

// MARK: - Apple Model CDN Probe & Local Speedup State

enum AppleCDNRouteStatus: Equatable {
    case pending
    case fastDirect(edgeLabel: String, handshakeMs: Int)
    case slowProxied(edgeLabel: String, handshakeMs: Int, fakeIP: Bool)
    case failed(detail: String)

    var isSlowProxied: Bool {
        if case .slowProxied = self { return true }
        return false
    }

    var isFast: Bool {
        if case .fastDirect = self { return true }
        return false
    }

    var shortText: String {
        switch self {
        case .pending: return "检测中"
        case .fastDirect(let edge, let ms): return ms > 0 ? "\(edge) · \(ms)ms" : edge
        case .slowProxied(let edge, let ms, _): return "误走慢速代理（\(edge) · \(ms)ms）"
        case .failed(let detail): return detail.isEmpty ? "检测失败" : detail
        }
    }

    var reportCode: String {
        switch self {
        case .pending: return "pending"
        case .fastDirect(let edge, let ms): return "fast_direct(\(edge),\(ms)ms)"
        case .slowProxied(let edge, let ms, let fakeIP): return "slow_proxied(\(edge),\(ms)ms,fakeIP=\(fakeIP))"
        case .failed(let detail): return "FAIL(\(detail))"
        }
    }
}

struct AppleCDNProbeSnapshot: Equatable {
    let status: AppleCDNRouteStatus
    let handshakeMs: Int?
    let totalMs: Int?
    let edgeHint: String?
    let fakeIPDetected: Bool

    static let empty = AppleCDNProbeSnapshot(
        status: .pending,
        handshakeMs: nil,
        totalMs: nil,
        edgeHint: nil,
        fakeIPDetected: false
    )
}

struct AppleCDNSpeedupState: Equatable {
    let activeUAFDownloadCount: Int
    let hostsSpeedupActive: Bool
    let hostsSpeedupMarkers: [String]

    static let empty = AppleCDNSpeedupState(
        activeUAFDownloadCount: 0,
        hostsSpeedupActive: false,
        hostsSpeedupMarkers: []
    )
}

enum AppleCDNSpeedupHostsHelper {
    static let appMarker = "# macoverseas-apple-cdn-speedup"
    static let legacyTempMarker = "# temp-apple-cdn-speedup"
    static let recognizedMarkers = [appMarker, legacyTempMarker]

    static func inspectHostsContent(_ content: String) -> (active: Bool, markers: [String], ips: [String]) {
        var foundMarkers: [String] = []
        var ips: [String] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let matched = recognizedMarkers.first(where: { line.contains($0) }) else { continue }
            if !foundMarkers.contains(matched) { foundMarkers.append(matched) }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let firstToken = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).first {
                let ip = String(firstToken)
                if isIPv4(ip) && !ips.contains(ip) {
                    ips.append(ip)
                }
            }
        }
        return (!foundMarkers.isEmpty, foundMarkers, ips)
    }

    static func stripMarkedLines(from content: String) -> String {
        let hadTrailingNewline = content.hasSuffix("\n")
        let kept = content
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map(String.init)
            .filter { line in !recognizedMarkers.contains(where: { line.contains($0) }) }
        var out = kept.joined(separator: "\n")
        if hadTrailingNewline && !out.hasSuffix("\n") {
            out.append("\n")
        }
        return out
    }

    static func isIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }
}

// MARK: - Proxy Cleanliness / Purity Models & Live Snapshot

enum ProxyCleanlinessGrade: Equatable {
    case pending
    case excellent   // 80..100
    case good        // 60..79
    case fair        // 40..59
    case poor        // 0..39
    case unavailable

    var label: String {
        switch self {
        case .pending: return "检测中"
        case .excellent: return "极纯净"
        case .good: return "较纯净"
        case .fair: return "一般"
        case .poor: return "偏低 / 高风险"
        case .unavailable: return "检测失败"
        }
    }

    var shortLabel: String {
        switch self {
        case .pending: return "检测中"
        case .excellent: return "极纯净"
        case .good: return "较纯净"
        case .fair: return "一般"
        case .poor: return "高风险"
        case .unavailable: return "待重测"
        }
    }

    var symbolName: String {
        switch self {
        case .pending: return "ellipsis.circle"
        case .excellent: return "checkmark.shield.fill"
        case .good: return "checkmark.shield"
        case .fair: return "exclamationmark.shield.fill"
        case .poor: return "xmark.shield.fill"
        case .unavailable: return "shield.slash"
        }
    }
}

struct ProxyCleanlinessSnapshot: Equatable {
    let status: ProbeOutcome
    let sourceName: String?
    /// Masked exit IP only (e.g. "45.78.*.*"). Raw full IP is NEVER retained so reports cannot leak it.
    let maskedIP: String?
    let countryCode: String?
    let regionName: String?
    let cityName: String?
    let asn: Int?
    let organization: String?
    /// Risk / fraud score 0..100 from IPPure (lower is cleaner); nil if fallback source was used.
    let fraudScore: Int?
    let isResidential: Bool?
    let isBroadcast: Bool?
    let cloudflareLoc: String?
    let cloudflareColo: String?
    let cloudflareWarp: String?
    let splitExitIPDetected: Bool

    static let empty = ProxyCleanlinessSnapshot(
        status: .pending,
        sourceName: nil,
        maskedIP: nil,
        countryCode: nil,
        regionName: nil,
        cityName: nil,
        asn: nil,
        organization: nil,
        fraudScore: nil,
        isResidential: nil,
        isBroadcast: nil,
        cloudflareLoc: nil,
        cloudflareColo: nil,
        cloudflareWarp: nil,
        splitExitIPDetected: false
    )

    var ipTypeLabel: String {
        guard let isResidential else { return "未知" }
        return isResidential ? "住宅宽带 IP" : "机房 / 商业 IP"
    }

    var ipOriginLabel: String {
        guard let isBroadcast else { return "未知" }
        return isBroadcast ? "广播 IP" : "原生 IP"
    }

    var locationSummary: String {
        let parts = [countryCode, cityName ?? regionName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? "未知地区" : parts.joined(separator: " · ")
    }

    var asnSummary: String {
        let asnText = asn.map { "AS\($0)" }
        let orgText = (organization?.isEmpty == false) ? organization : nil
        return [asnText, orgText].compactMap { $0 }.joined(separator: " ")
    }
}

struct ProxyCleanlinessMetric: Equatable {
    let title: String
    let value: String
    let status: CheckItemStatus
}

struct ProxyCleanlinessReport: Equatable {
    let grade: ProxyCleanlinessGrade
    let purityScore: Int?
    let headline: String
    let subtitle: String
    let advice: String
    let metrics: [ProxyCleanlinessMetric]
    let topbarLabel: String
    let issues: [String]
}

enum ProxyCleanlinessEvaluator {
    static func evaluate(probes: NetworkProbeSnapshot) -> ProxyCleanlinessReport {
        let c = probes.cleanliness
        if case .pending = c.status {
            return ProxyCleanlinessReport(
                grade: .pending,
                purityScore: nil,
                headline: "正在检测网络纯净度…",
                subtitle: "并行探测 IP 纯净度、住宅/原生属性、多出口一致性与防泄漏状态",
                advice: "请稍等 2～3 秒，检测完成后将展示完整评分与优化建议。",
                metrics: [],
                topbarLabel: "网络体检中…",
                issues: []
            )
        }

        let hasAnyExitSignal = c.countryCode != nil || probes.pepGcc != nil || c.cloudflareLoc != nil
        if !c.status.isOK && !hasAnyExitSignal {
            return ProxyCleanlinessReport(
                grade: .unavailable,
                purityScore: nil,
                headline: "未能完成网络纯净度检测",
                subtitle: "IP 纯净度探针\(c.status.shortText)，请确认当前网络与代理节点连通",
                advice: "请检查代理软件是否已连接可用海外节点，然后点击下方「重新体检」。",
                metrics: [
                    ProxyCleanlinessMetric(title: "纯净度接口", value: c.status.shortText, status: .fail),
                    ProxyCleanlinessMetric(title: "Apple 出口", value: probes.pepGcc ?? "不可达", status: .fail),
                    ProxyCleanlinessMetric(title: "代理接管", value: probes.proxyMode.shortLabel, status: probes.isDaemonTrafficRouted ? .pass : .fail),
                    ProxyCleanlinessMetric(title: "Apple MITM", value: probes.appleMITMDetected ? "检出拦截" : "无拦截", status: probes.appleMITMDetected ? .fail : .pass),
                ],
                topbarLabel: "网络待体检",
                issues: ["纯净度接口不可达（\(c.status.shortText)）"]
            )
        }

        // 1. Base score from IPPure fraudScore (0..100 -> purity 100..0), or conservative fallback estimate.
        var score: Int
        if let fraud = c.fraudScore {
            score = max(0, min(100, 100 - fraud))
        } else {
            let cc = (c.countryCode ?? probes.pepGcc ?? c.cloudflareLoc ?? "").uppercased()
            if cc == "CN" { score = 15 }
            else if CompanionParsers.openAIUnsupportedLocations.contains(cc) { score = 50 }
            else { score = 75 }
        }

        var issues: [String] = []
        var caps: [Int] = []

        // 2. Exit consistency & "送中" (CN) / OpenAI unsupported check
        let observedCountries = [c.countryCode, probes.pepGcc, c.cloudflareLoc]
            .compactMap { $0?.uppercased() }
            .filter { !$0.isEmpty }
        let uniqueCountries = Set(observedCountries)
        let hasChinaExit = uniqueCountries.contains("CN")
        let hasUnsupportedAIExit = uniqueCountries.contains(where: { CompanionParsers.openAIUnsupportedLocations.contains($0) })
        let countriesDiffer = uniqueCountries.count > 1

        if hasChinaExit {
            score -= 40
            caps.append(35)
            issues.append("检测到出口为 CN（疑似送中或规则漏分流）")
        } else if hasUnsupportedAIExit || !probes.chatgpt.isOK {
            if case .blocked = probes.chatgpt {
                score -= 15
                issues.append("OpenAI / ChatGPT 出口受限（\(probes.chatgpt.shortText)）")
            } else if hasUnsupportedAIExit {
                score -= 12
                issues.append("节点位于 OpenAI 不支持地区（\(uniqueCountries.sorted().joined(separator: "/"))）")
            }
        }

        if countriesDiffer && !hasChinaExit {
            let penalty = hasUnsupportedAIExit ? 10 : 5
            score -= penalty
            issues.append("多平台出口地区不一致（IP=\(c.countryCode ?? "?") / Apple=\(probes.pepGcc ?? "?") / CF=\(c.cloudflareLoc ?? "?")）")
        }

        // 3. Local security & leak signals
        if probes.appleMITMDetected {
            score -= 35
            caps.append(35)
            issues.append("检测到 Apple 域名 HTTPS MITM 解密拦截（会破坏 PCC/Siri）")
        }
        if !probes.isDaemonTrafficRouted {
            score -= 15
            if probes.proxyMode == .directOrRouter {
                issues.append("当前未检测到海外代理或旁路由接管，系统后台直连国内（请开启代理 TUN / 增强模式）")
            } else {
                issues.append("仅开系统代理未开 TUN，系统后台流量可能直连国内")
            }
        }
        if probes.ipv6BypassRisk {
            score -= 10
            issues.append("检测到物理网卡存在公网 IPv6 但 TUN 未接管，存在 IPv6 泄漏风险")
        }
        let warpOn = (c.cloudflareWarp?.lowercased() == "on" || c.cloudflareWarp?.lowercased() == "plus")
        if warpOn {
            score -= 5
            issues.append("出口套用 Cloudflare WARP（共享出口易触发额外人机验证）")
        }

        for cap in caps {
            score = min(score, cap)
        }
        score = max(0, min(100, score))

        let grade: ProxyCleanlinessGrade
        switch score {
        case 80...100: grade = .excellent
        case 60...79: grade = .good
        case 40...59: grade = .fair
        default: grade = .poor
        }

        // 4. Build 6 compact scannable metrics
        let scoreDetail: String = {
            if let fraud = c.fraudScore {
                return "\(score)/100（风险分 \(fraud)）"
            }
            return "\(score)/100（基础估分）"
        }()
        let scoreStatus: CheckItemStatus = score >= 60 ? .pass : (score >= 40 ? .warning : .fail)

        let ipTypeStatus: CheckItemStatus = (c.isResidential == true) ? .pass : (c.isResidential == false ? .info : .info)
        let ipOriginStatus: CheckItemStatus = (c.isBroadcast == false) ? .pass : .info

        let exitValue: String
        let exitStatus: CheckItemStatus
        if hasChinaExit {
            exitValue = "疑似送中（\(uniqueCountries.sorted().joined(separator: "/"))）"
            exitStatus = .fail
        } else if countriesDiffer {
            let p1 = c.countryCode.map { "IP:\($0)" }
            let p2 = probes.pepGcc.map { "Apple:\($0)" }
            let p3 = c.cloudflareLoc.map { "AI:\($0)" }
            exitValue = [p1, p2, p3].compactMap { $0 }.joined(separator: " ")
            exitStatus = .warning
        } else if let only = uniqueCountries.first {
            exitValue = c.splitExitIPDetected ? "同国分流（\(only)）" : "完全一致（\(only)）"
            exitStatus = CompanionParsers.openAIUnsupportedLocations.contains(only) ? .warning : .pass
        } else {
            exitValue = "未知"
            exitStatus = .info
        }

        let tunnelValue: String
        let tunnelStatus: CheckItemStatus
        if !probes.isDaemonTrafficRouted {
            tunnelValue = probes.proxyMode == .directOrRouter ? "直连国内（未开代理）" : "仅系统代理（未开 TUN）"
            tunnelStatus = .fail
        } else if probes.ipv6BypassRisk {
            tunnelValue = "IPv6 旁路泄漏风险"
            tunnelStatus = .warning
        } else if warpOn {
            tunnelValue = "已接管 · 套用 WARP"
            tunnelStatus = .warning
        } else {
            tunnelValue = "\(probes.proxyMode.shortLabel) · 无泄漏"
            tunnelStatus = .pass
        }

        let aiSecValue: String
        let aiSecStatus: CheckItemStatus
        if probes.appleMITMDetected {
            aiSecValue = "检出 Apple MITM 拦截"
            aiSecStatus = .fail
        } else if !probes.chatgpt.isOK {
            aiSecValue = "无 MITM · ChatGPT \(probes.chatgpt.shortText)"
            aiSecStatus = .warning
        } else if !probes.pccRelay.isOK || !probes.siri.isOK {
            aiSecValue = "无 MITM · Siri/PCC 异常"
            aiSecStatus = .warning
        } else {
            aiSecValue = "无 MITM · AI/PCC 连通"
            aiSecStatus = .pass
        }

        let metrics: [ProxyCleanlinessMetric] = [
            ProxyCleanlinessMetric(title: "纯净度评分", value: scoreDetail, status: scoreStatus),
            ProxyCleanlinessMetric(title: "IP 类型", value: c.ipTypeLabel, status: ipTypeStatus),
            ProxyCleanlinessMetric(title: "原生 / 广播", value: c.ipOriginLabel, status: ipOriginStatus),
            ProxyCleanlinessMetric(title: "多出口一致性", value: exitValue, status: exitStatus),
            ProxyCleanlinessMetric(title: "隧道与防泄漏", value: tunnelValue, status: tunnelStatus),
            ProxyCleanlinessMetric(title: "加密与 AI 连通", value: aiSecValue, status: aiSecStatus),
        ]

        // 5. Subtitle & plain-Chinese actionable advice (redact real home city/ISP/ASN on CN direct exit)
        let subtitle: String
        if c.countryCode == "CN" {
            subtitle = "CN（国内直连，已自动隐藏城市、运营商与 IP）"
        } else {
            var subParts: [String] = [c.locationSummary]
            if !c.asnSummary.isEmpty { subParts.append(c.asnSummary) }
            if let masked = c.maskedIP { subParts.append(masked) }
            subtitle = subParts.joined(separator: " · ")
        }

        let advice: String
        if probes.appleMITMDetected {
            advice = "优先关闭代理里旧版 wloc 残留的 Apple HTTPS MITM 解密，否则 Siri / PCC 必然报错。"
        } else if hasChinaExit {
            advice = "当前出口被识别为中国大陆（CN），请把节点切换到美国 / 日本 / 新加坡，并检查规则是否把 Apple 或测速域名误设为直连。"
        } else if !probes.isDaemonTrafficRouted {
            advice = probes.proxyMode == .directOrRouter
                ? "当前未检测到海外代理或旁路由，请开启代理软件的 TUN / 增强模式并切换到美/日/新节点。"
                : "当前仅开启 HTTP 系统代理，地图后台与 Siri/PCC 会绕过代理直连国内；请开启代理软件的 TUN / 增强模式。"
        } else if score < 40 {
            advice = "当前节点风险分偏高（共享/滥用 IP 或地区受限），易导致 ChatGPT 报不可用或频繁人机验证，建议换低风险美/日/新节点。"
        } else if score < 60 {
            advice = "节点基本可用但纯净度一般（\(issues.first ?? "共享机房风控略高")）；如遇 AI 服务报错或频繁弹窗验证，建议切换更干净的节点。"
        } else if c.isResidential == false || c.isBroadcast == true {
            advice = "当前节点干净可用，Apple 智能 / ChatGPT / News 均可稳定运行；属机房或广播 IP，若少数网站弹验证可改选原生住宅节点。"
        } else {
            advice = "当前节点非常干净（低风险原生/住宅质量且出口一致、无泄漏），可放心稳定使用全套外区与 AI 服务。"
        }

        let topbarLabel = "纯净度 \(score) · \(grade.shortLabel)"
        return ProxyCleanlinessReport(
            grade: grade,
            purityScore: score,
            headline: "\(grade.label) · \(score) 分",
            subtitle: subtitle,
            advice: advice,
            metrics: metrics,
            topbarLabel: topbarLabel,
            issues: issues
        )
    }
}

struct NetworkProbeSnapshot: Equatable {
    let pepGcc: String?
    let pepGccDirect: String? // Only probed when proxyMode == .systemProxyOnly
    let mapsTile: ProbeOutcome
    let siri: ProbeOutcome
    let pccRelay: ProbeOutcome
    let chatgpt: ProbeOutcome
    let privateRelay: ProbeOutcome
    let fakeIPDetected: Bool
    let ipv6BypassRisk: Bool
    let customTrustedCACount: Int
    let appleMITMDetected: Bool
    let appleTLSIssuer: String?
    let proxyMode: ProxyModeKind
    let cleanliness: ProxyCleanlinessSnapshot
    let appleCDN: AppleCDNProbeSnapshot

    init(
        pepGcc: String?,
        pepGccDirect: String?,
        mapsTile: ProbeOutcome,
        siri: ProbeOutcome,
        pccRelay: ProbeOutcome,
        chatgpt: ProbeOutcome,
        privateRelay: ProbeOutcome,
        fakeIPDetected: Bool,
        ipv6BypassRisk: Bool,
        customTrustedCACount: Int,
        appleMITMDetected: Bool,
        appleTLSIssuer: String?,
        proxyMode: ProxyModeKind,
        cleanliness: ProxyCleanlinessSnapshot = .empty,
        appleCDN: AppleCDNProbeSnapshot = .empty
    ) {
        self.pepGcc = pepGcc
        self.pepGccDirect = pepGccDirect
        self.mapsTile = mapsTile
        self.siri = siri
        self.pccRelay = pccRelay
        self.chatgpt = chatgpt
        self.privateRelay = privateRelay
        self.fakeIPDetected = fakeIPDetected
        self.ipv6BypassRisk = ipv6BypassRisk
        self.customTrustedCACount = customTrustedCACount
        self.appleMITMDetected = appleMITMDetected
        self.appleTLSIssuer = appleTLSIssuer
        self.proxyMode = proxyMode
        self.cleanliness = cleanliness
        self.appleCDN = appleCDN
    }

    // Convenience accessors
    var mapsTileReachable: Bool? { outcomeBool(mapsTile) }
    var siriReachable: Bool? { outcomeBool(siri) }
    var pccRelayReachable: Bool? { outcomeBool(pccRelay) }
    var chatgptReachable: Bool? { outcomeBool(chatgpt) }
    var privateRelayReachable: Bool? { outcomeBool(privateRelay) }

    /// True when system daemons (geod / Siri / PCC / News) are routed outside CN:
    /// - TUN / Enhanced mode routes system daemons directly;
    /// - System-proxy-only passes only when a direct (non-HTTP-proxy) pep/gcc probe exits overseas (e.g. transparent router);
    /// - Direct / router mode passes ONLY when pep/gcc or Cloudflare trace confirms an overseas exit (never on bare CN direct).
    var isDaemonTrafficRouted: Bool {
        switch proxyMode {
        case .tunActive, .tunAndSystemProxy:
            return true
        case .systemProxyOnly:
            if let direct = pepGccDirect, !direct.isEmpty, direct != "CN" { return true }
            return false
        case .directOrRouter:
            if pepGcc == "CN" { return false }
            if let pep = pepGcc, !pep.isEmpty { return true }
            if let cf = cleanliness.cloudflareLoc, !cf.isEmpty, cf != "CN" { return true }
            return false
        }
    }

    private func outcomeBool(_ o: ProbeOutcome) -> Bool? {
        switch o {
        case .pending: return nil
        case .ok: return true
        case .blocked, .timeout, .failed: return false
        }
    }

    static let empty = NetworkProbeSnapshot(
        pepGcc: nil,
        pepGccDirect: nil,
        mapsTile: .pending,
        siri: .pending,
        pccRelay: .pending,
        chatgpt: .pending,
        privateRelay: .pending,
        fakeIPDetected: false,
        ipv6BypassRisk: false,
        customTrustedCACount: 0,
        appleMITMDetected: false,
        appleTLSIssuer: nil,
        proxyMode: .directOrRouter
    )
}

struct SystemEnvironmentSnapshot: Equatable {
    let hardwareModel: String
    let architecture: String
    let isAppleSilicon: Bool
    let osVersionString: String
    let osMajorVersion: Int
    let osMinorVersion: Int
    let osBuildVersion: String
    let isBetaOS: Bool
    let regionClass: DeviceRegionClass
    let sip: SIPStatusInfo
    let hasRegionSpoofKext: Bool
    let amfiBypassDetected: Bool
    let macGPS: MacGPSInstallInfo?
    let detectedProxyClient: ProxyClientKind?
    let detectedProxyAppName: String?
    let detectedProxyAppPath: String?
    let primaryLanguage: String
    let localeIdentifier: String
    let systemRegionCode: String
    let countrydPresent: Bool
    let countrydLocked: Bool
    let countrydCombined: [String]
    let countrydWiFi: [String]
    let countrydGeoIP: [String]
    let geoServicesCountryCode: String?
    let tileGroupStatus: ActiveTileGroupStatus
    let eligibility: EligibilitySnapshot
    let probes: NetworkProbeSnapshot
    let appleCDNSpeedup: AppleCDNSpeedupState

    var supportsAppleIntelligenceOS: Bool {
        osMajorVersion > 15 || (osMajorVersion == 15 && osMinorVersion >= 1)
    }

    var supportsChatGPTExtensionOS: Bool {
        osMajorVersion > 15 || (osMajorVersion == 15 && osMinorVersion >= 2)
    }

    var supportsChineseAppleIntelligenceOS: Bool {
        osMajorVersion > 15 || (osMajorVersion == 15 && osMinorVersion >= 4)
    }

    init(
        hardwareModel: String,
        architecture: String,
        isAppleSilicon: Bool,
        osVersionString: String,
        osMajorVersion: Int? = nil,
        osMinorVersion: Int? = nil,
        osBuildVersion: String? = nil,
        isBetaOS: Bool? = nil,
        regionClass: DeviceRegionClass,
        sip: SIPStatusInfo,
        hasRegionSpoofKext: Bool,
        amfiBypassDetected: Bool,
        macGPS: MacGPSInstallInfo?,
        detectedProxyClient: ProxyClientKind?,
        detectedProxyAppName: String?,
        detectedProxyAppPath: String?,
        primaryLanguage: String,
        localeIdentifier: String,
        systemRegionCode: String,
        countrydPresent: Bool,
        countrydLocked: Bool,
        countrydCombined: [String],
        countrydWiFi: [String],
        countrydGeoIP: [String],
        geoServicesCountryCode: String?,
        tileGroupStatus: ActiveTileGroupStatus,
        eligibility: EligibilitySnapshot,
        probes: NetworkProbeSnapshot,
        appleCDNSpeedup: AppleCDNSpeedupState = .empty
    ) {
        let parsedVer = CompanionParsers.parseOSVersion(from: osVersionString)
        let resolvedBuild = osBuildVersion ?? parsedVer.build
        self.hardwareModel = hardwareModel
        self.architecture = architecture
        self.isAppleSilicon = isAppleSilicon
        self.osVersionString = osVersionString
        self.osMajorVersion = osMajorVersion ?? parsedVer.major
        self.osMinorVersion = osMinorVersion ?? parsedVer.minor
        self.osBuildVersion = resolvedBuild
        self.isBetaOS = isBetaOS ?? CompanionParsers.isBetaOS(buildVersion: resolvedBuild, versionString: osVersionString, seedEnrolled: false)
        self.regionClass = regionClass
        self.sip = sip
        self.hasRegionSpoofKext = hasRegionSpoofKext
        self.amfiBypassDetected = amfiBypassDetected
        self.macGPS = macGPS
        self.detectedProxyClient = detectedProxyClient
        self.detectedProxyAppName = detectedProxyAppName
        self.detectedProxyAppPath = detectedProxyAppPath
        self.primaryLanguage = primaryLanguage
        self.localeIdentifier = localeIdentifier
        self.systemRegionCode = systemRegionCode
        self.countrydPresent = countrydPresent
        self.countrydLocked = countrydLocked
        self.countrydCombined = countrydCombined
        self.countrydWiFi = countrydWiFi
        self.countrydGeoIP = countrydGeoIP
        self.geoServicesCountryCode = geoServicesCountryCode
        self.tileGroupStatus = tileGroupStatus
        self.eligibility = eligibility
        self.probes = probes
        self.appleCDNSpeedup = appleCDNSpeedup
    }

    var macGPSInstalledPath: String? { macGPS?.path }
}

enum CompanionParsers {
    static let newsSupportedRegions: Set<String> = ["US", "GB", "CA", "AU"]
    static let openAIUnsupportedLocations: Set<String> = ["CN", "HK", "MO", "RU", "BY", "KP", "IR", "SY", "CU"]

    static func parseOSVersion(from versionString: String) -> (major: Int, minor: Int, build: String) {
        var major = 15
        var minor = 4
        if let m = versionString.range(of: #"\b(\d+)\.(\d+)"#, options: .regularExpression) {
            let parts = versionString[m].split(separator: ".")
            if parts.count >= 2, let maj = Int(parts[0]), let min = Int(parts[1]) {
                major = maj
                minor = min
            }
        }
        var build = ""
        if let bm = versionString.range(of: #"Build\s+([0-9A-Za-z]+)"#, options: .regularExpression) {
            build = versionString[bm].replacingOccurrences(of: "Build", with: "").trimmingCharacters(in: .whitespaces)
        }
        return (major, minor, build)
    }

    /// Detects macOS Developer / Public Beta builds using Apple's seed build pattern (e.g. 27A5260k, 26A5316e),
    /// explicit "beta" labels, or active SeedEnrollment.
    static func isBetaOS(buildVersion: String, versionString: String, seedEnrolled: Bool) -> Bool {
        if versionString.localizedCaseInsensitiveContains("beta") { return true }
        let trimmed = buildVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^\d+[A-Z]5\d{2,}[a-z]$"#, options: .regularExpression) != nil {
            return true
        }
        return seedEnrolled
    }

    /// Detects explicit AMFI bypass boot-args while ignoring explicit "=0" disable values,
    /// and catches the equivalent "amfi=0x80" flag.
    static func hasAMFIBypassBootArg(_ rawBootArgs: String) -> Bool {
        if rawBootArgs.range(of: #"(^|\s)amfi_get_out_of_my_way(=0x[0-9a-fA-F]*[1-9a-fA-F][0-9a-fA-F]*|=[1-9][0-9]*)?(\s|$)"#, options: .regularExpression) != nil {
            return true
        }
        if rawBootArgs.range(of: #"(^|\s)amfi=0x80(\s|$)"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }

    static func classifyRegionInfo(_ rawCode: String?, hasRegionSpoofKext: Bool = false) -> DeviceRegionClass {
        let cleaned = (rawCode ?? "")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if cleaned == "CH/A" || cleaned == "CH" || cleaned.hasPrefix("CH/") {
            return .chinaMainland(code: cleaned)
        }
        if hasRegionSpoofKext {
            return .spoofedByKext(code: cleaned.isEmpty ? "LL/A" : cleaned)
        }
        guard !cleaned.isEmpty else { return .unknown }
        return .nativeOverseas(code: cleaned)
    }

    static func parseCSRUtilOutput(_ output: String) -> SIPStatusInfo {
        let lower = output.lowercased()
        let firstLine = output
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        let isCustom = lower.contains("custom configuration")
        let isDisabled = lower.contains("status: disabled")
        let isEnabled = lower.contains("status: enabled")
        let kextDisabled = isDisabled || lower.contains("kext signing: disabled")
        return SIPStatusInfo(
            rawSummary: firstLine,
            isEnabled: isEnabled,
            isCustom: isCustom,
            kextSigningDisabled: kextDisabled
        )
    }

    static func classifyProxyMode(
        httpEnabled: Bool,
        httpsEnabled: Bool,
        socksEnabled: Bool,
        pacEnabled: Bool,
        activeIPv4UtunCount: Int
    ) -> ProxyModeKind {
        let hasSystemProxy = httpEnabled || httpsEnabled || socksEnabled || pacEnabled
        if activeIPv4UtunCount > 0 {
            return hasSystemProxy ? .tunAndSystemProxy : .tunActive
        }
        if hasSystemProxy { return .systemProxyOnly }
        return .directOrRouter
    }

    static func isFakeIPv4(_ address: String) -> Bool {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 4,
              let a = Int(parts[0]), let b = Int(parts[1]),
              let c = Int(parts[2]), let d = Int(parts[3]),
              (0...255).contains(c), (0...255).contains(d) else { return false }
        return a == 198 && (b == 18 || b == 19)
    }

    /// Recognizes IPv4 addresses commonly assigned to local proxy TUN utun interfaces:
    /// - 198.18.0.0/15 (Clash Verge / Mihomo / Surge / Stash / Shadowrocket)
    /// - 172.18.0.0/15 (sing-box / SFM / FlClash / Hiddify default 172.19.0.1/30)
    static func isLikelyProxyTUNIPv4(_ address: String) -> Bool {
        if isFakeIPv4(address) { return true }
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 4,
              let a = Int(parts[0]), let b = Int(parts[1]),
              let c = Int(parts[2]), let d = Int(parts[3]),
              (0...255).contains(c), (0...255).contains(d) else { return false }
        return a == 172 && (b == 18 || b == 19)
    }

    /// Inspects a TLS certificate chain for `.apple.com` / `.icloud.com` hosts.
    /// IMPORTANT: Drops `summaries[0]` (the leaf cert, whose CN always contains `.apple.com` even when forged by MITM!)
    /// and inspects ONLY issuer/root CA entries.
    static func inspectAppleTLSChain(summaries: [String], trusted: Bool) -> (detected: Bool, issuer: String?) {
        guard !summaries.isEmpty else { return (false, nil) }
        let issuers = Array(summaries.dropFirst())
        let issuerSummary = issuers.first ?? summaries.first ?? ""
        let knownGenuineCAs = [
            "apple", "digicert", "entrust", "globalsign", "sectigo",
            "usertrust", "aaa certificate", "comodo", "geotrust",
            "baltimore", "isrg", "let's encrypt", "cloudflare", "fastly",
        ]
        if issuers.isEmpty {
            // Self-signed leaf with no issuer chain on an Apple domain: only flag as MITM if system trusted it.
            return (trusted, issuerSummary.isEmpty ? "自签名证书" : issuerSummary)
        }
        let issuerLower = issuers.joined(separator: " | ").lowercased()
        let looksGenuine = knownGenuineCAs.contains { issuerLower.contains($0) }
        if !looksGenuine {
            return (true, issuerSummary.isEmpty ? "非 Apple 根证书" : issuerSummary)
        }
        return (false, issuerSummary)
    }

    static func extractRegionCode(from localeIdentifier: String) -> String {
        let loc = Locale(identifier: localeIdentifier)
        if #available(macOS 13.0, *) {
            return loc.region?.identifier.uppercased() ?? ""
        } else {
            return (loc.regionCode ?? "").uppercased()
        }
    }

    /// Host-first ActiveTileGroup.pbd classification (fixes P0-1):
    /// Real macOS international ActiveTileGroup.pbd contains 40+ gspe*-ssl.ls.apple.com hosts AND a residual
    /// revgeo "autonavi" attribution string. Explicit -cn-ssl hosts take precedence, then intl hosts, then autonavi fallback.
    static func inspectActiveTileGroup(data: Data?) -> ActiveTileGroupStatus {
        guard let data, !data.isEmpty else { return .missing }
        let hasCNHost = data.range(of: Data("gspe19-cn-ssl".utf8)) != nil
            || data.range(of: Data("gspe21-cn-ssl".utf8)) != nil
            || data.range(of: Data("gspe35-cn-ssl".utf8)) != nil
        if hasCNHost { return .chinaAutoNavi }
        let hasIntlHost = data.range(of: Data("gspe19-ssl.ls.apple.com".utf8)) != nil
            || data.range(of: Data("gspe21-ssl.ls.apple.com".utf8)) != nil
            || data.range(of: Data("gspe35-ssl.ls.apple.com".utf8)) != nil
            || data.range(of: Data("gspe79-ssl.ls.apple.com".utf8)) != nil
        if hasIntlHost { return .international }
        if data.range(of: Data("autonavi".utf8)) != nil { return .chinaAutoNavi }
        return .unknown(sizeBytes: data.count)
    }

    static func maskIPAddress(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let v4 = trimmed.split(separator: ".")
        if v4.count == 4, v4.allSatisfy({ Int($0).map { (0...255).contains($0) } ?? false }) {
            return "\(v4[0]).\(v4[1]).*.*"
        }
        if trimmed.contains(":") {
            let v6 = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            if v6.count >= 3 {
                return "\(v6[0]):\(v6[1]):*:*"
            }
        }
        return nil
    }

    static func parseCloudflareTrace(_ body: String) -> (loc: String?, colo: String?, warp: String?, ip: String?) {
        var loc: String?
        var colo: String?
        var warp: String?
        var ip: String?
        for rawLine in body.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("loc=") {
                let code = String(line.dropFirst(4)).uppercased()
                if code.count == 2 && code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) {
                    loc = code
                }
            } else if line.hasPrefix("colo=") {
                let val = String(line.dropFirst(5)).uppercased()
                if !val.isEmpty { colo = val }
            } else if line.hasPrefix("warp=") {
                let val = String(line.dropFirst(5)).lowercased()
                if !val.isEmpty { warp = val }
            } else if line.hasPrefix("ip=") {
                let val = String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty { ip = val }
            }
        }
        return (loc, colo, warp, ip)
    }

    static func parseCloudflareTraceLocation(_ body: String) -> String? {
        parseCloudflareTrace(body).loc
    }

    static func parseIPPureJSON(_ data: Data) -> (
        rawIP: String?,
        countryCode: String?,
        region: String?,
        city: String?,
        asn: Int?,
        org: String?,
        fraudScore: Int?,
        isResidential: Bool?,
        isBroadcast: Bool?
    )? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rawIP = (obj["ip"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ccRaw = (obj["countryCode"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cc = (ccRaw?.count == 2) ? ccRaw : nil
        let region = (obj["region"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = (obj["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let asn = (obj["asn"] as? Int) ?? (obj["asn"] as? String).flatMap(Int.init)
        let org = (obj["asOrganization"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fraudScore: Int? = {
            if let i = obj["fraudScore"] as? Int { return max(0, min(100, i)) }
            if let d = obj["fraudScore"] as? Double { return max(0, min(100, Int(d.rounded()))) }
            return nil
        }()
        let isResidential = obj["isResidential"] as? Bool
        let isBroadcast = obj["isBroadcast"] as? Bool
        guard rawIP != nil || cc != nil || fraudScore != nil else { return nil }
        return (rawIP, cc, region, city, asn, org, fraudScore, isResidential, isBroadcast)
    }

    static func parseIPInfoJSON(_ data: Data) -> (
        rawIP: String?,
        countryCode: String?,
        region: String?,
        city: String?,
        asn: Int?,
        org: String?
    )? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rawIP = (obj["ip"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ccRaw = (obj["country"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cc = (ccRaw?.count == 2) ? ccRaw : nil
        let region = (obj["region"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = (obj["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var asn: Int?
        var org: String?
        if let rawOrg = (obj["org"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !rawOrg.isEmpty {
            if rawOrg.uppercased().hasPrefix("AS") {
                let parts = rawOrg.split(separator: " ", maxSplits: 1).map(String.init)
                asn = Int(parts[0].dropFirst(2))
                org = parts.count > 1 ? parts[1] : rawOrg
            } else {
                org = rawOrg
            }
        }
        guard rawIP != nil || cc != nil else { return nil }
        return (rawIP, cc, region, city, asn, org)
    }

    /// Classifies `HEAD https://updates.cdn-apple.com/` into domestic fast direct vs slow overseas proxy.
    /// Uses TCP+TLS handshake latency (preferred over total HTTP RTT, because bare "/" often triggers a
    /// cache MISS back to S3 origin even on a fast 45-100ms domestic KS-CLOUD / Kunlun edge) plus CDN headers.
    static func classifyAppleCDNProbe(
        statusCode: Int?,
        headers: [String: String],
        handshakeMs: Int?,
        totalMs: Int?,
        fakeIP: Bool,
        errorDetail: String? = nil
    ) -> AppleCDNProbeSnapshot {
        guard statusCode != nil else {
            return AppleCDNProbeSnapshot(
                status: .failed(detail: errorDetail ?? "连接失败"),
                handshakeMs: handshakeMs,
                totalMs: totalMs,
                edgeHint: nil,
                fakeIPDetected: fakeIP
            )
        }

        let lowered = Dictionary(
            headers.map { ($0.key.lowercased(), $0.value.lowercased()) },
            uniquingKeysWith: { first, _ in first }
        )
        let allHeaderBlob = lowered.map { "\($0.key):\($0.value)" }.joined(separator: " | ")
        let effectiveMs = handshakeMs ?? totalMs ?? 0

        // 1. Domestic China CDN signatures take top priority (immune to bare "/" S3 origin MISS RTT!)
        let domesticMatch: String? = {
            if allHeaderBlob.contains("ks-cloud") || lowered["x-ksc-request-id"] != nil {
                return "金山云国内 CDN"
            }
            if allHeaderBlob.contains("kunlun") || allHeaderBlob.contains("alikunlun") || allHeaderBlob.contains("alicdn") || lowered["eagleid"] != nil || allHeaderBlob.contains("x-swift-") {
                return "阿里昆仑国内 CDN"
            }
            if allHeaderBlob.contains("qtlcdn") || allHeaderBlob.contains("chinanetcenter") || allHeaderBlob.contains("wswebpic") || allHeaderBlob.contains("wscdns") || allHeaderBlob.contains("lxdns") {
                return "网宿国内 CDN"
            }
            if allHeaderBlob.contains("cdngslb") || allHeaderBlob.contains("myqcloud") {
                return "国内高速 CDN"
            }
            if ["cnsha", "cnbjs", "cncan", "cnszx", "cnpvg"].contains(where: { allHeaderBlob.contains($0) }) {
                return "Apple 国内边缘"
            }
            return nil
        }()
        if let domesticEdge = domesticMatch {
            return AppleCDNProbeSnapshot(
                status: .fastDirect(edgeLabel: domesticEdge, handshakeMs: effectiveMs),
                handshakeMs: handshakeMs,
                totalMs: totalMs,
                edgeHint: domesticEdge,
                fakeIPDetected: fakeIP
            )
        }

        // 2. Overseas Apple edge / slow proxy signatures (e.g. uslax1-edge-fx-*.ts.apple.com)
        let overseasPrefixes: [(prefix: String, label: String)] = [
            ("uslax", "美国洛杉矶边缘"),
            ("ussjc", "美国圣何塞边缘"),
            ("usmsc", "美国边缘"),
            ("usnyc", "美国纽约边缘"),
            ("usord", "美国芝加哥边缘"),
            ("usdfw", "美国达拉斯边缘"),
            ("ussea", "美国西雅图边缘"),
            ("usmia", "美国迈阿密边缘"),
            ("usatl", "美国亚特兰大边缘"),
            ("uswas", "美国华盛顿边缘"),
            ("eulon", "英国伦敦边缘"),
            ("eufra", "德国法兰克福边缘"),
            ("euams", "荷兰阿姆斯特丹边缘"),
            ("eupar", "法国巴黎边缘"),
            ("jpnrt", "日本东京边缘"),
            ("jposa", "日本大阪边缘"),
            ("sgsin", "新加坡边缘"),
        ]
        let overseasEdge = overseasPrefixes.first(where: { allHeaderBlob.contains($0.prefix) })?.label
        let isSlow = effectiveMs >= 350

        // Never false-positive if user is physically overseas or on an ultra-fast <350ms line
        // or a slow direct broadband line without overseas-edge / Fake-IP evidence!
        if (overseasEdge != nil && isSlow) || (fakeIP && isSlow) {
            let edge = overseasEdge ?? "Fake-IP 代理节点"
            return AppleCDNProbeSnapshot(
                status: .slowProxied(edgeLabel: edge, handshakeMs: effectiveMs, fakeIP: fakeIP),
                handshakeMs: handshakeMs,
                totalMs: totalMs,
                edgeHint: edge,
                fakeIPDetected: fakeIP
            )
        }

        let fastEdge = overseasEdge ?? "高速直连 CDN"
        return AppleCDNProbeSnapshot(
            status: .fastDirect(edgeLabel: fastEdge, handshakeMs: effectiveMs),
            handshakeMs: handshakeMs,
            totalMs: totalMs,
            edgeHint: fastEdge,
            fakeIPDetected: fakeIP
        )
    }

    static func classifyMapsTileResponse(statusCode: Int, headers: [String: String]) -> ProbeOutcome {
        if statusCode == 403 {
            let lowered = Dictionary(
                headers.map { ($0.key.lowercased(), $0.value.lowercased()) },
                uniquingKeysWith: { first, _ in first }
            )
            let server = lowered["server"] ?? ""
            let via = lowered["via"] ?? ""
            let xcdn = lowered["x-cdn"] ?? ""
            let isAppleOrFastlyCDN = server.contains("varnish")
                || server.contains("apple")
                || !xcdn.isEmpty
                || via.contains("varnish")
                || via.contains("apple")
            // gspe19-ssl.ls.apple.com on Fastly/Varnish normally returns HTTP 403 for bare root "/".
            if isAppleOrFastlyCDN {
                return .ok(detail: "连通")
            }
            return .blocked(detail: "HTTP 403")
        }
        return .ok(detail: "连通")
    }

    static func classifyChatGPTTrace(statusCode: Int, body: String) -> ProbeOutcome {
        if statusCode == 403 {
            return .blocked(detail: "HTTP 403（地区/风控受限）")
        }
        if let loc = parseCloudflareTraceLocation(body) {
            if openAIUnsupportedLocations.contains(loc) {
                return .blocked(detail: "出口 \(loc)（OpenAI 不支持）")
            }
            return .ok(detail: "出口 \(loc)")
        }
        if (200...299).contains(statusCode) {
            return .ok(detail: "可达")
        }
        return .failed(detail: "HTTP \(statusCode)")
    }

    private static func extractUID(_ value: Any?) -> Int? {
        guard let value else { return nil }
        if let dict = value as? [String: Any], let n = dict["CF$UID"] as? Int { return n }
        let s = String(describing: value)
        guard let range = s.range(of: #"value\s*=\s*(\d+)"#, options: .regularExpression) else { return nil }
        return Int(s[range].filter { $0.isASCII && $0.isNumber })
    }

    static func parseCountrydData(_ data: Data) -> (combined: [String], wifi: [String], geoIP: [String])? {
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = obj as? [String: Any],
              let objects = root["$objects"] as? [Any],
              let top = root["$top"] as? [String: Any],
              let rootIdx = extractUID(top["root"]),
              rootIdx >= 0, rootIdx < objects.count,
              let topDict = objects[rootIdx] as? [String: Any] else { return nil }
        func readList(_ key: String) -> [String] {
            guard let arrIdx = extractUID(topDict[key]), arrIdx > 0, arrIdx < objects.count,
                  let arrDict = objects[arrIdx] as? [String: Any],
                  let nsObjs = arrDict["NS.objects"] as? [Any] else { return [] }
            return nsObjs.compactMap { elem -> String? in
                guard let estIdx = extractUID(elem), estIdx > 0, estIdx < objects.count,
                      let est = objects[estIdx] as? [String: Any],
                      let ccIdx = extractUID(est["CountryCode"]), ccIdx > 0, ccIdx < objects.count,
                      let cc = objects[ccIdx] as? String else { return nil }
                return cc
            }
        }
        return (
            combined: readList("CombinedEstimate"),
            wifi: readList("LocalCountryEstimatesWiFiAPs"),
            geoIP: readList("LocalCountryEstimatesGeoIP")
        )
    }

    static func parseGeoServicesDirectStore(_ data: Data) -> String? {
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = obj as? [String: Any],
              let sourced = root["DeviceCountryCodeSourced"] as? [String: Any],
              let cc = sourced["cc"] as? String else { return nil }
        return cc
    }

    /// Parses /private/var/db/eligibilityd/eligibility.plist and eligibility_inputs.plist purely via PropertyListSerialization (zero sudo, zero private ObjC classes).
    static func parseEligibility(eligibilityData: Data?, inputsData: Data?) -> EligibilitySnapshot {
        var domains: [String: EligibilityDomainInfo] = [:]
        if let eligibilityData,
           let obj = try? PropertyListSerialization.propertyList(from: eligibilityData, options: [], format: nil),
           let root = obj as? [String: Any] {
            for (domainKey, rawVal) in root {
                guard let dict = rawVal as? [String: Any],
                      let answer = dict["os_eligibility_answer_t"] as? Int else { continue }
                let status = dict["status"] as? [String: Int] ?? [:]
                let ctx = dict["context"] as? [String: Any]
                let siriLang = ctx?["OS_ELIGIBILITY_CONTEXT_ELIGIBLE_SIRI_LANGUAGE"] as? String
                let linwood = ctx?["OS_ELIGIBILITY_CONTEXT_LINWOOD_AVAILABILITY"] as? Int
                domains[domainKey] = EligibilityDomainInfo(
                    domain: domainKey,
                    answer: answer,
                    status: status,
                    eligibleSiriLanguage: siriLang,
                    linwoodAvailability: linwood
                )
            }
        }

        var locationCodes: [String] = []
        var locationSetter: String?
        var iCloudCC: String?
        var appStoreCC: String?
        var billingCC: String?
        var deviceLocale: String?
        var linwoodInput: Int?

        if let inputsData,
           let obj = try? PropertyListSerialization.propertyList(from: inputsData, options: [], format: nil),
           let root = obj as? [String: Any],
           let objects = root["$objects"] as? [Any],
           let top = root["$top"] as? [String: Any],
           let rootIdx = extractUID(top["root"]),
           rootIdx >= 0, rootIdx < objects.count,
           let rootDict = objects[rootIdx] as? [String: Any],
           let nsKeys = rootDict["NS.keys"] as? [Any],
           let nsVals = rootDict["NS.objects"] as? [Any],
           nsKeys.count == nsVals.count {

            func resolve(_ raw: Any?) -> Any? {
                guard let raw else { return nil }
                if let idx = extractUID(raw), idx >= 0, idx < objects.count {
                    let v = objects[idx]
                    if let s = v as? String, s == "$null" { return nil }
                    return v
                }
                if let s = raw as? String, s == "$null" { return nil }
                return raw
            }

            func resolveString(_ raw: Any?) -> String? {
                resolve(raw) as? String
            }

            func resolveStringArray(_ raw: Any?) -> [String] {
                guard let arrDict = resolve(raw) as? [String: Any],
                      let elems = arrDict["NS.objects"] as? [Any] else { return [] }
                return elems.compactMap { resolveString($0) }
            }

            for i in 0..<nsKeys.count {
                guard let key = resolveString(nsKeys[i]),
                      let valDict = resolve(nsVals[i]) as? [String: Any] else { continue }
                switch key {
                case "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION":
                    locationCodes = resolveStringArray(valDict["countryCodes"])
                    // Note Apple's literal typo "settingProccessName" in eligibilityd!
                    locationSetter = resolveString(valDict["settingProccessName"])
                        ?? resolveString(valDict["settingProcessName"])
                case "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING":
                    iCloudCC = resolveString(valDict["iCloudCountryCode"])
                    appStoreCC = resolveString(valDict["appStoreCountryCode"])
                    billingCC = resolveString(valDict["countryCode"])
                case "OS_ELIGIBILITY_INPUT_DEVICE_LOCALE":
                    deviceLocale = resolveString(valDict["deviceLocale"])
                case "OS_ELIGIBILITY_INPUT_HAS_LINWOOD":
                    linwoodInput = valDict["linwoodAvailability"] as? Int
                default:
                    break
                }
            }
        }

        return EligibilitySnapshot(
            greymatter: domains["OS_ELIGIBILITY_DOMAIN_GREYMATTER"],
            americium: domains["OS_ELIGIBILITY_DOMAIN_AMERICIUM"],
            foundationModels: domains["OS_ELIGIBILITY_DOMAIN_FOUNDATION_MODELS"],
            siriWithAppIntents: domains["OS_ELIGIBILITY_DOMAIN_SIRI_WITH_APP_INTENTS"],
            personalQA: domains["OS_ELIGIBILITY_DOMAIN_PERSONAL_QA"],
            countryLocationCodes: locationCodes,
            countryLocationSetter: locationSetter,
            iCloudCountryCode: iCloudCC,
            appStoreCountryCode: appStoreCC,
            billingCountryCode: billingCC,
            deviceLocaleInput: deviceLocale,
            linwoodAvailabilityInput: linwoodInput
        )
    }

    static func classifyEligibilitySummary(_ el: EligibilitySnapshot) -> String {
        guard el.hasAnyData else { return "未能读取 eligibilityd（旧版 macOS 或尚未生成）" }
        var parts: [String] = []
        if let gm = el.greymatter {
            let blockers = gm.failingInputs.map(humanizeEligibilityInput)
            if gm.isEligible {
                parts.append("Apple 智能核心(GREYMATTER): 已符合资格")
            } else {
                parts.append("Apple 智能核心(GREYMATTER): 拦截项=\(blockers.isEmpty ? "answer=\(gm.answer)" : blockers.joined(separator: " / "))")
            }
        }
        if let am = el.americium {
            let blockers = am.failingInputs.map(humanizeEligibilityInput)
            if am.isEligible {
                parts.append("新版 Siri(AMERICIUM): 已符合资格")
            } else {
                parts.append("新版 Siri(AMERICIUM): 拦截项=\(blockers.isEmpty ? "answer=\(am.answer)" : blockers.joined(separator: " / "))")
            }
        }
        return parts.joined(separator: "；")
    }

    static func humanizeEligibilityInput(_ raw: String) -> String {
        switch raw {
        case "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": return "国行硬件区码"
        case "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": return "定位地区(CN)"
        case "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": return "账号账单区"
        case "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": return "系统语言"
        case "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": return "Siri 语言"
        case "OS_ELIGIBILITY_INPUT_HAS_LINWOOD": return "Apple 新 Siri 灰度门(Linwood=0)"
        case "OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH": return "系统与 Siri 语言不一致"
        default: return raw.replacingOccurrences(of: "OS_ELIGIBILITY_INPUT_", with: "")
        }
    }
}

// MARK: - Read-Only Local Environment Reader (Zero sudo)

enum LocalSystemInspector {
    static let macGPSBundleID = "local.movepin.desktop"
    static let macGPSHomeURL = "https://github.com/chuupiAye/macgps"
    static let macGPSReleaseURL = "https://github.com/chuupiAye/macgps/releases"
    static let enableMacosAIURL = "https://github.com/SkyBlue997/enableMacosAI"
    static let projectHomeURL = "https://github.com/yushu-ing/MacOverseas"
    static let projectIssuesURL = "https://github.com/yushu-ing/MacOverseas/issues"
    static let projectNewIssueURL = "https://github.com/yushu-ing/MacOverseas/issues/new"
    static let projectStarAPIURL = "https://api.github.com/repos/yushu-ing/MacOverseas"
    static let webGuideURL = "https://yushu-ing.github.io/MacOverseas/"
    static let feedbackQQChannelName = "小宇黑科技"
    static let feedbackQQChannelID = "XiaoyuBoi001"
    static let feedbackXProfileURL = "https://x.com/xiaoyuboi"
    static let feedbackXHandle = "@xiaoyuboi"

    static func readSnapshot(probes: NetworkProbeSnapshot) -> SystemEnvironmentSnapshot {
        let model = readIOPlatformString(key: "model") ?? "Mac"
        let regionInfo = readIOPlatformString(key: "region-info")
        let hasSpoofKext = FileManager.default.fileExists(atPath: "/Library/Extensions/RegionSpoof.kext")
        let regionClass = CompanionParsers.classifyRegionInfo(regionInfo, hasRegionSpoofKext: hasSpoofKext)

        let isArm64 = detectAppleSiliconHardware()
        let arch = isArm64 ? "Apple Silicon (arm64)" : "Intel (x86_64)"

        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osStr = ProcessInfo.processInfo.operatingSystemVersionString
        let buildVer = readSystemBuildVersion() ?? CompanionParsers.parseOSVersion(from: osStr).build
        let seedEnrolled = readSeedEnrolled()
        let isBeta = CompanionParsers.isBetaOS(buildVersion: buildVer, versionString: osStr, seedEnrolled: seedEnrolled)

        let sipOutput = runReadOnlyCommand("/usr/bin/csrutil", args: ["status"]) ?? ""
        let sip = CompanionParsers.parseCSRUtilOutput(sipOutput)

        let bootArgs = runReadOnlyCommand("/usr/sbin/nvram", args: ["boot-args"]) ?? ""
        let amfiBypass = CompanionParsers.hasAMFIBypassBootArg(bootArgs)

        let macGPSInfo = findMacGPSInstallInfo()
        let detectedProxy = detectInstalledProxyClient()

        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let cfLocale = CFPreferencesCopyValue("AppleLocale" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
        let cfLangs = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let globalLocale = (cfLocale?.isEmpty == false ? cfLocale : nil) ?? (globalDomain?["AppleLocale"] as? String)
        let localeID = (globalLocale?.isEmpty == false ? globalLocale! : Locale.current.identifier)
        let regionCode = CompanionParsers.extractRegionCode(from: localeID)
        let primaryLang = cfLangs?.first ?? (globalDomain?["AppleLanguages"] as? [String])?.first ?? Locale.preferredLanguages.first ?? ""

        let countrydPath = "/private/var/db/com.apple.countryd/countryCodeCache.plist"
        var st = stat()
        let present = lstat(countrydPath, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG
        let locked = present && (st.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE)) != 0
        var combined: [String] = []
        var wifi: [String] = []
        var geoIP: [String] = []
        if present, let data = try? Data(contentsOf: URL(fileURLWithPath: countrydPath)),
           let parsed = CompanionParsers.parseCountrydData(data) {
            combined = parsed.combined
            wifi = parsed.wifi
            geoIP = parsed.geoIP
        }

        let geoBase = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Caches/GeoServices")
        let geoCC = (try? Data(contentsOf: URL(fileURLWithPath: (geoBase as NSString).appendingPathComponent("DirectReadConfigStore.plist"))))
            .flatMap(CompanionParsers.parseGeoServicesDirectStore)
        let tileStatus = CompanionParsers.inspectActiveTileGroup(
            data: try? Data(contentsOf: URL(fileURLWithPath: (geoBase as NSString).appendingPathComponent("ActiveTileGroup.pbd")))
        )

        let eligData = (try? Data(contentsOf: URL(fileURLWithPath: "/private/var/db/eligibilityd/eligibility.plist")))
            ?? (try? Data(contentsOf: URL(fileURLWithPath: "/private/var/db/os_eligibility/eligibility.plist")))
        let inputsData = (try? Data(contentsOf: URL(fileURLWithPath: "/private/var/db/eligibilityd/eligibility_inputs.plist")))
            ?? (try? Data(contentsOf: URL(fileURLWithPath: "/private/var/db/os_eligibility/eligibility_inputs.plist")))
        let eligibility = CompanionParsers.parseEligibility(eligibilityData: eligData, inputsData: inputsData)
        let cdnSpeedup = readAppleCDNSpeedupState()

        return SystemEnvironmentSnapshot(
            hardwareModel: model,
            architecture: arch,
            isAppleSilicon: isArm64,
            osVersionString: osStr,
            osMajorVersion: osVer.majorVersion,
            osMinorVersion: osVer.minorVersion,
            osBuildVersion: buildVer,
            isBetaOS: isBeta,
            regionClass: regionClass,
            sip: sip,
            hasRegionSpoofKext: hasSpoofKext,
            amfiBypassDetected: amfiBypass,
            macGPS: macGPSInfo,
            detectedProxyClient: detectedProxy?.kind,
            detectedProxyAppName: detectedProxy?.appName,
            detectedProxyAppPath: detectedProxy?.appPath,
            primaryLanguage: primaryLang,
            localeIdentifier: localeID,
            systemRegionCode: regionCode,
            countrydPresent: present,
            countrydLocked: locked,
            countrydCombined: combined,
            countrydWiFi: wifi,
            countrydGeoIP: geoIP,
            geoServicesCountryCode: geoCC,
            tileGroupStatus: tileStatus,
            eligibility: eligibility,
            probes: probes,
            appleCDNSpeedup: cdnSpeedup
        )
    }

    static func readAppleCDNSpeedupState() -> AppleCDNSpeedupState {
        let dlDir = "/System/Library/AssetsV2/downloadDir"
        let activeCount: Int = {
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dlDir) else { return 0 }
            return entries.filter { $0.hasPrefix("com_apple_MobileAsset_UAF_") }.count
        }()
        let hostsText = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? ""
        let parsed = AppleCDNSpeedupHostsHelper.inspectHostsContent(hostsText)
        return AppleCDNSpeedupState(
            activeUAFDownloadCount: activeCount,
            hostsSpeedupActive: parsed.active,
            hostsSpeedupMarkers: parsed.markers
        )
    }

    static func findMacGPSInstallInfo() -> MacGPSInstallInfo? {
        var candidates: [URL] = []
        // Prefer standard Applications paths first, then LaunchServices registered copies
        let fixedPaths = [
            "/Applications/Mac位置修改.app",
            "/Applications/MacGPS.app",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications/Mac位置修改.app"),
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications/MacGPS.app"),
        ]
        for p in fixedPaths where FileManager.default.fileExists(atPath: p) {
            candidates.append(URL(fileURLWithPath: p))
        }
        if let lsURLs = LSCopyApplicationURLsForBundleIdentifier(macGPSBundleID as CFString, nil)?.takeRetainedValue() as? [URL] {
            for u in lsURLs where FileManager.default.fileExists(atPath: u.path) {
                if !candidates.contains(where: { $0.standardizedFileURL.path == u.standardizedFileURL.path }) {
                    candidates.append(u)
                }
            }
        }
        guard !candidates.isEmpty else { return nil }

        // Pick the highest build number / version (preferring copies in /Applications when equal)
        struct Scored {
            let url: URL
            let version: String?
            let buildNum: Int
            let supportsDeepLink: Bool
            let inApps: Bool
        }
        let scored: [Scored] = candidates.compactMap { url in
            let infoURL = url.appendingPathComponent("Contents/Info.plist")
            guard let data = try? Data(contentsOf: infoURL),
                  let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
                return Scored(url: url, version: nil, buildNum: 0, supportsDeepLink: false, inApps: url.path.hasPrefix("/Applications/"))
            }
            let ver = dict["CFBundleShortVersionString"] as? String
            let build = Int((dict["CFBundleVersion"] as? String) ?? "0") ?? 0
            let urlTypes = dict["CFBundleURLTypes"] as? [[String: Any]] ?? []
            let hasScheme = urlTypes.contains { entry in
                let schemes = entry["CFBundleURLSchemes"] as? [String] ?? []
                return schemes.contains { $0.lowercased() == "macgps" }
            }
            return Scored(url: url, version: ver, buildNum: build, supportsDeepLink: hasScheme, inApps: url.path.hasPrefix("/Applications/"))
        }
        guard let best = scored.sorted(by: { a, b in
            if a.buildNum != b.buildNum { return a.buildNum > b.buildNum }
            if a.supportsDeepLink != b.supportsDeepLink { return a.supportsDeepLink }
            return a.inApps && !b.inApps
        }).first else { return nil }

        // Read MacGPS CFPreferences safely (never touches ~/Library/Containers to avoid TCC prompts)
        let syncVal = CFPreferencesCopyAppValue("syncCountryCodeBetaV2" as CFString, macGPSBundleID as CFString) as? Bool
        let lastOpDict = CFPreferencesCopyAppValue("lastOperation" as CFString, macGPSBundleID as CFString) as? [String: Any]
        let lastAction = lastOpDict?["action"] as? String

        return MacGPSInstallInfo(
            path: best.url.path,
            version: best.version,
            supportsDeepLink: best.supportsDeepLink,
            syncCountryEnabled: syncVal,
            lastOperationAction: lastAction
        )
    }

    static func detectInstalledProxyClient() -> (kind: ProxyClientKind, appName: String, appPath: String)? {
        let homeApps = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        let candidates: [(bundleName: String, procHints: [String], kind: ProxyClientKind, displayName: String)] = [
            ("Clash Verge.app", ["clash-verge", "Clash Verge"], .clashYAML, "Clash Verge"),
            ("FlClash.app", ["FlClash"], .clashYAML, "FlClash"),
            ("Clash Party.app", ["Clash Party", "Mihomo Party"], .clashYAML, "Clash Party"),
            ("Mihomo Party.app", ["Mihomo Party"], .clashYAML, "Mihomo Party"),
            ("ClashX Pro.app", ["ClashX Pro"], .clashYAML, "ClashX Pro"),
            ("ClashX.app", ["ClashX"], .clashYAML, "ClashX"),
            ("Surge.app", ["Surge"], .surgeSGModule, "Surge"),
            ("Stash.app", ["Stash"], .surgeSGModule, "Stash"),
            ("Shadowrocket.app", ["Shadowrocket"], .surgeSGModule, "Shadowrocket"),
            ("SFM.app", ["SFM", "sing-box"], .routerTransparent, "sing-box (SFM)"),
            ("Hiddify.app", ["Hiddify"], .routerTransparent, "Hiddify"),
            ("v2rayN.app", ["v2rayN"], .routerTransparent, "v2rayN"),
        ]

        var installed: [(kind: ProxyClientKind, appName: String, appPath: String, procHints: [String])] = []
        let fm = FileManager.default
        for item in candidates {
            for base in ["/Applications", homeApps] {
                let fullPath = (base as NSString).appendingPathComponent(item.bundleName)
                if fm.fileExists(atPath: fullPath) {
                    installed.append((item.kind, item.displayName, fullPath, item.procHints))
                    break
                }
            }
        }
        guard !installed.isEmpty else { return nil }

        // Prefer a currently running proxy client when multiple are installed.
        if installed.count > 1, let psOut = runReadOnlyCommand("/bin/ps", args: ["-ax", "-o", "comm="]) {
            let lowerPS = psOut.lowercased()
            for item in installed {
                if item.procHints.contains(where: { lowerPS.contains($0.lowercased()) }) {
                    return (item.kind, item.appName, item.appPath)
                }
            }
        }
        let first = installed[0]
        return (first.kind, first.appName, first.appPath)
    }

    static func countCustomTrustedCAs() -> Int {
        var total = 0
        for domain in [SecTrustSettingsDomain.user, SecTrustSettingsDomain.admin] {
            var certsRef: CFArray?
            if SecTrustSettingsCopyCertificates(domain, &certsRef) == errSecSuccess,
               let certs = certsRef as? [SecCertificate] {
                total += certs.count
            }
        }
        return total
    }

    static func detectIPv6BypassRisk(proxyMode: ProxyModeKind) -> Bool {
        var hasGlobalIPv6 = false
        var hasIPv6Utun = false
        var addrs: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&addrs) == 0, let first = addrs {
            defer { freeifaddrs(addrs) }
            var cursor: UnsafeMutablePointer<ifaddrs>? = first
            while let ptr = cursor {
                let ifa = ptr.pointee
                let flags = Int32(ifa.ifa_flags)
                let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
                if isUp, let namePtr = ifa.ifa_name, let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET6) {
                    let name = String(cString: namePtr)
                    var addr = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                    var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    if inet_ntop(AF_INET6, &addr, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        let ip = String(cString: buf).lowercased()
                        if !ip.hasPrefix("fe80:") && ip != "::1" {
                            if name.hasPrefix("utun") {
                                // Mihomo / sing-box TUN commonly uses ULA addresses (e.g. fdfe:dcba:9876::1).
                                // Any non-link-local IPv6 on utun indicates active IPv6 TUN routing.
                                hasIPv6Utun = true
                            } else if name.hasPrefix("en") && !ip.hasPrefix("fc") && !ip.hasPrefix("fd") {
                                hasGlobalIPv6 = true
                            }
                        }
                    }
                }
                cursor = ifa.ifa_next
            }
        }
        if proxyMode == .directOrRouter { return false }
        return hasGlobalIPv6 && !hasIPv6Utun
    }

    static func detectProxyMode() -> ProxyModeKind {
        var httpOn = false
        var httpsOn = false
        var socksOn = false
        var pacOn = false
        if let dict = SCDynamicStoreCopyProxies(nil) as? [String: Any] {
            httpOn = (dict[kSCPropNetProxiesHTTPEnable as String] as? Int ?? 0) != 0
            httpsOn = (dict[kSCPropNetProxiesHTTPSEnable as String] as? Int ?? 0) != 0
            socksOn = (dict[kSCPropNetProxiesSOCKSEnable as String] as? Int ?? 0) != 0
            pacOn = (dict[kSCPropNetProxiesProxyAutoConfigEnable as String] as? Int ?? 0) != 0
        }

        var proxyUtunCount = 0
        var primaryIfName: String?
        if let store = SCDynamicStoreCreate(nil, "MacOverseas" as CFString, nil, nil),
           let ipv4Dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           let primary = ipv4Dict["PrimaryInterface"] as? String {
            primaryIfName = primary
            if primary.hasPrefix("utun") { proxyUtunCount += 1 }
        }
        var addrs: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&addrs) == 0, let first = addrs {
            defer { freeifaddrs(addrs) }
            var cursor: UnsafeMutablePointer<ifaddrs>? = first
            while let ptr = cursor {
                let ifa = ptr.pointee
                let flags = Int32(ifa.ifa_flags)
                let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
                if isUp, let namePtr = ifa.ifa_name, let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                    let name = String(cString: namePtr)
                    if name.hasPrefix("utun") && name != primaryIfName {
                        var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                        if inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                            let ipStr = String(cString: buf)
                            if CompanionParsers.isLikelyProxyTUNIPv4(ipStr) {
                                proxyUtunCount += 1
                            }
                        }
                    }
                }
                cursor = ifa.ifa_next
            }
        }
        return CompanionParsers.classifyProxyMode(
            httpEnabled: httpOn,
            httpsEnabled: httpsOn,
            socksEnabled: socksOn,
            pacEnabled: pacOn,
            activeIPv4UtunCount: proxyUtunCount
        )
    }

    private static func detectAppleSiliconHardware() -> Bool {
        var arm64Capable: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &arm64Capable, &size, nil, 0) == 0 && arm64Capable == 1 {
            return true
        }
        var translated: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1 {
            return true
        }
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    private static func readSystemBuildVersion() -> String? {
        let path = "/System/Library/CoreServices/SystemVersion.plist"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let build = dict["ProductBuildVersion"] as? String,
              !build.isEmpty else {
            return nil
        }
        return build
    }

    private static func readSeedEnrolled() -> Bool {
        let path = "/Users/Shared/.SeedEnrollment.plist"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let prog = dict["SeedProgram"] as? String else {
            return false
        }
        return !prog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func readIOPlatformString(key: String) -> String? {
        let matching = IOServiceMatching("IOPlatformExpertDevice")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        if let str = prop as? String {
            return str.replacingOccurrences(of: "\0", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let data = prop as? Data {
            let trimmed = data.prefix(while: { $0 != 0 })
            return String(decoding: trimmed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func runReadOnlyCommand(_ path: String, args: [String], timeoutSeconds: TimeInterval = 6.0) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let watchdog = DispatchWorkItem {
                if proc.isRunning { proc.terminate() }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: watchdog)
            // Read before waitUntilExit to avoid deadlocking if output exceeds pipe buffer size.
            let data = out.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            watchdog.cancel()
            return String(decoding: data, as: UTF8.self)
        } catch {
            return nil
        }
    }
}

// MARK: - Tailored Proxy Rule Generator (Backed by SharedRuleCatalog / rules.json)

enum ProxyRuleGenerator {
    static func sanitizeGroup(_ raw: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")
        return cleaned.isEmpty ? "PROXY" : cleaned
    }

    static func generate(
        client: ProxyClientKind,
        scenarios: [ScenarioID],
        proxyGroup: String = "PROXY"
    ) -> String {
        let active = Set(scenarios.isEmpty ? ScenarioID.allCases : scenarios)
        let group = sanitizeGroup(proxyGroup)
        let matched = SharedRuleCatalog.sections.filter { !$0.scenarios.isDisjoint(with: active) }
        let needsAIProcs = active.contains(.appleIntelligence) || active.contains(.chatgptExtension)

        var out: [String] = []
        switch client {
        case .clashYAML:
            out.append("# Mac外区伴侣 · Clash Verge Rev / Mihomo 覆写规则（可直接粘贴到「全局扩展覆写配置 / Merge」）")
            out.append("# 1. 重要：请务必把下面所有 \(group) 替换为你订阅中真实存在的海外策略组名（不存在会导致配置加载失败）")
            out.append("# 2. prepend-rules 会自动插在所有 DIRECT / Apple-CN / 17.0.0.0/8 / GEOIP,CN 之前；开启 TUN + udp: true，关闭 Apple MITM")
            out.append("prepend-rules:")
            for sec in matched {
                out.append("  # \(sec.title)")
                for r in sec.rules {
                    out.append("  - '\(r.type),\(r.value),\(r.policy ?? group)'")
                }
            }
            if needsAIProcs {
                out.append("  # 系统 AI 守护进程（防直连 17.0.0.0/8）")
                for p in SharedRuleCatalog.aiProcesses {
                    out.append("  - 'PROCESS-NAME,\(p),\(group)'")
                }
                out.append("")
                out.append("# 如开启 fake-ip 且 Siri/PCC 超时，可取消下方 dns.fake-ip-filter 注释（Mihomo 使用 '+.' 前缀）：")
                out.append("# dns:")
                out.append("#   fake-ip-filter:")
                for f in SharedRuleCatalog.mihomoFakeIPFilter {
                    out.append("#     - '\(f)'")
                }
            }

        case .clashScript:
            var ruleStrings: [String] = []
            for sec in matched {
                for r in sec.rules {
                    ruleStrings.append("\(r.type),\(r.value),\(r.policy ?? group)")
                }
            }
            if needsAIProcs {
                for p in SharedRuleCatalog.aiProcesses {
                    ruleStrings.append("PROCESS-NAME,\(p),\(group)")
                }
            }
            out.append("// Mac外区伴侣 · Clash Verge Rev 全局扩展脚本（直接粘贴到「全局扩展脚本」）")
            out.append("function main(config) {")
            out.append("  const extraRules = [")
            for line in ruleStrings {
                out.append("    \(jsonQuoted(line)),")
            }
            out.append("  ];")
            out.append("  config.rules = [...extraRules, ...(config.rules || [])];")
            if needsAIProcs {
                let filterJSON = "[" + SharedRuleCatalog.mihomoFakeIPFilter.map(jsonQuoted).joined(separator: ",") + "]"
                out.append("  // 如 Siri / PCC 在 fake-ip 下超时，取消下方注释以放行真实 DNS 解析：")
                out.append("  // config.dns = config.dns || {};")
                out.append("  // const extraFilter = \(filterJSON);")
                out.append("  // config.dns['fake-ip-filter'] = [...new Set([...(config.dns['fake-ip-filter'] || []), ...extraFilter])];")
            }
            out.append("  return config;")
            out.append("}")

        case .surgeSGModule:
            out.append("#!name=Mac外区伴侣（Apple 外区生态置顶分流）")
            out.append("#!desc=适用于 Surge for Mac / Shadowrocket 模块。Surge 请只开「增强模式」，关闭「设为系统代理」，并确保关闭 Apple MITM。")
            out.append("")
            out.append("[Rule]")
            for sec in matched {
                out.append("# \(sec.title)")
                for r in sec.rules {
                    out.append("\(r.type),\(r.value),\(r.policy ?? group)")
                }
            }
            if needsAIProcs {
                out.append("# 系统 AI 守护进程（防直连 17.0.0.0/8）")
                for p in SharedRuleCatalog.aiProcesses {
                    out.append("PROCESS-NAME,\(p),\(group)")
                }
            }

        case .routerTransparent:
            out.append("# Mac外区伴侣 · 软路由 / 旁路由透明网关规则片段（OpenClash / ShellCrash / PassWall）")
            out.append("# 放到所有直连与 Apple-CN 规则之前，确认旁路由已放行 UDP 443（QUIC / OHTTP）")
            for sec in matched {
                out.append("# \(sec.title)")
                for r in sec.rules {
                    out.append("\(r.type),\(r.value),\(r.policy ?? group)")
                }
            }
        }
        return out.joined(separator: "\n")
    }

    private static func jsonQuoted(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

// MARK: - 8-Scenario Step-Centric Live Evaluator

enum ScenarioEvaluator {
    static func evaluateAll(snapshot: SystemEnvironmentSnapshot, probesLoading: Bool) -> [ScenarioEvaluation] {
        ScenarioID.allCases.map { evaluate($0, snapshot: snapshot, probesLoading: probesLoading) }
    }

    static func evaluate(_ scenario: ScenarioID, snapshot: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        switch scenario {
        case .appleIntelligence: return evaluateAppleIntelligence(snapshot, probesLoading: probesLoading)
        case .chatgptExtension: return evaluateChatGPTExtension(snapshot, probesLoading: probesLoading)
        case .appleNews: return evaluateAppleNews(snapshot, probesLoading: probesLoading)
        case .intlMaps: return evaluateIntlMaps(snapshot, probesLoading: probesLoading)
        case .spotlightWeather: return evaluateSpotlightWeather(snapshot, probesLoading: probesLoading)
        case .privateRelay: return evaluatePrivateRelay(snapshot, probesLoading: probesLoading)
        case .mediaSuite: return evaluateMediaSuite(snapshot, probesLoading: probesLoading)
        case .devAndSafety: return evaluateDevAndSafety(snapshot, probesLoading: probesLoading)
        }
    }

    private static func readinessFromSteps(_ steps: [ScenarioStep]) -> ScenarioReadiness {
        let remaining = steps.filter { $0.completed != true }.count
        return remaining == 0 ? .ready : .needsSteps(remaining: remaining)
    }

    // 1. Siri AI / Apple Intelligence
    private static func evaluateAppleIntelligence(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let hardwareOK = s.isAppleSilicon
        let osOK = s.supportsAppleIntelligenceOS
        let regionOK = s.regionClass.isHardwareRegionReady && !s.eligibility.isDeviceRegionBlockedByEligibility
        let gmReadyOrAbsent = s.eligibility.greymatter?.isEligible ?? true
        let step1OK = hardwareOK && osOK && regionOK && !s.amfiBypassDetected

        // Step 2: Outer App Store/Billing account + language
        // Live eligibility.plist truth: GREYMATTER (Apple Intelligence core) accepts Chinese on macOS 15.4+ (status==3),
        // while macOS 15.1-15.3 requires English (US); both require Device language and Siri language to match!
        // Only AMERICIUM (new LLM Siri) strictly requires English + Apple's HAS_LINWOOD rollout gate.
        let isEnglish = s.primaryLanguage.lowercased().hasPrefix("en")
        let billingRegion = s.eligibility.effectiveAppStoreRegion
        let billingOK = billingRegion.map { $0 != "CN" } ?? true
        let langMismatch = s.eligibility.isGreymatterLanguageMismatch
        let siriLangBlocked = s.eligibility.isGreymatterSiriLanguageBlocked
        let langSupportedByOS = isEnglish || (s.supportsChineseAppleIntelligenceOS && s.eligibility.greymatterAcceptsCurrentLanguage)
        let gmLangOK = !langMismatch && !siriLangBlocked && langSupportedByOS
        let step2OK = billingOK && gmLangOK

        // Step 3: Location & countryd (NEVER false-positive on ActiveTileGroup.pbd or Wi-Fi 802.11d memory noise!)
        // Once countryCodeCache.plist is overseas and locked (uchg), OR Apple's own GREYMATTER already reports
        // eligible (answer=4), Step 3 must pass without looping. If countryd plist exists but could not be parsed,
        // fall back to nil (manual confirmation) instead of permanent red failure.
        let countrydCacheOverseas = !s.countrydCombined.contains("CN") && !s.countrydCombined.isEmpty
        let countrydOK: Bool?
        if s.countrydPresent {
            if s.countrydCombined.isEmpty {
                // Plist exists but unreadable/empty: trust GREYMATTER == 4 if eligible, else ask manual confirmation.
                countrydOK = (s.eligibility.greymatter?.isEligible == true) ? true : nil
            } else {
                countrydOK = countrydCacheOverseas && (s.countrydLocked || !s.eligibility.isGreymatterCountryLocationBlocking)
            }
        } else {
            countrydOK = !s.eligibility.isGreymatterCountryLocationBlocking
        }

        // Step 4: Proxy TUN + Siri & PCC reachability + No MITM
        let tunOK = s.probes.isDaemonTrafficRouted
        let pccOK = s.probes.siri.isOK && s.probes.pccRelay.isOK
        let mitmClean = !s.probes.appleMITMDetected
        let step4OK = !probesLoading && tunOK && pccOK && mitmClean

        // Enforce final GREYMATTER == 4 check when eligibility.plist is present and all other steps look clear.
        let step1EffectiveOK = step1OK && (gmReadyOrAbsent || !(step2OK && countrydOK == true && step4OK))

        // Step 1 checks
        var step1Checks: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "芯片与系统版本",
                value: "\(s.architecture) · macOS \(s.osMajorVersion).\(s.osMinorVersion)\(s.isBetaOS ? "（测试版）" : "")",
                status: (hardwareOK && osOK) ? .pass : .fail,
                hint: !hardwareOK ? "Apple 智能需要 Apple Silicon（M1 及以上）。" : (osOK ? nil : "Apple 智能最低要求 macOS 15.1+，旧系统请先升级，切勿盲目降低安全性。")
            ),
            ScenarioCheckItem(
                title: "硬件销售区码",
                value: s.regionClass.displayLabel,
                status: regionOK ? .pass : .fail,
                hint: regionOK ? nil : "国行 CH/A 被系统资格门拦截（DEVICE_REGION_CODE），需通过内置区码解锁伪装为 LL/A。"
            ),
        ]
        if s.amfiBypassDetected {
            step1Checks.append(ScenarioCheckItem(
                title: "AMFI 启动参数",
                value: "含 amfi_get_out_of_my_way=1（破坏 PCC）",
                status: .fail,
                hint: "必须移除该 boot-args，否则端侧 AI 可用但云端 Siri 必报错。"
            ))
        }
        if s.regionClass.isChinaMainland {
            step1Checks.append(ScenarioCheckItem(
                title: "SIP / kext 策略",
                value: s.sip.kextSigningDisabled ? "已允许第三方 kext" : "尚未放行 kext",
                status: s.sip.kextSigningDisabled ? .pass : .warning,
                hint: s.sip.kextSigningDisabled ? nil : "需在恢复模式先「降低安全性 → 允许第三方内核扩展」，再执行 csrutil enable --without kext。"
            ))
        }

        // Step 2 checks
        var step2Checks: [ScenarioCheckItem] = []
        if let br = billingRegion {
            step2Checks.append(ScenarioCheckItem(
                title: "外区账户地区（App Store / 账单）",
                value: br,
                status: br != "CN" ? .pass : .fail,
                hint: br != "CN" ? nil : "请将「媒体与购买项目」切换为美区等支持区 Apple ID。"
            ))
        }
        let langValue: String
        let langStatus: CheckItemStatus
        let langHint: String?
        if langMismatch {
            langValue = "\(s.primaryLanguage.isEmpty ? "未知" : s.primaryLanguage)（与 Siri 语言不一致）"
            langStatus = .fail
            langHint = "系统语言与 Siri 语言不一致，请在「系统设置 → Apple 智能与 Siri」将 Siri 语言改为与系统一致。"
        } else if siriLangBlocked {
            langValue = "\(s.primaryLanguage.isEmpty ? "未知" : s.primaryLanguage)（Siri 语言未获支持）"
            langStatus = .fail
            langHint = "当前 Siri 语言不受支持，请在「系统设置 → Apple 智能与 Siri」切换为支持语言（如简体中文或 English US）。"
        } else if isEnglish {
            langValue = "\(s.primaryLanguage)（全功能支持）"
            langStatus = .pass
            langHint = nil
        } else if s.eligibility.greymatterAcceptsCurrentLanguage {
            let siriLang = s.eligibility.greymatter?.eligibleSiriLanguage ?? s.primaryLanguage
            langValue = "\(s.primaryLanguage)（Apple 智能核心已放行中文 \(siriLang)）"
            langStatus = .pass
            langHint = s.eligibility.americiumLanguageBlocked ? "基础写作工具/图乐园支持中文；仅新版 LLM Siri 仍需 English (US)。" : nil
        } else {
            langValue = s.primaryLanguage.isEmpty ? "未知" : s.primaryLanguage
            langStatus = .warning
            langHint = "请将系统语言与 Siri 语言设为支持语言（新版 Siri 建议 English US，可用 perapp-zh 汉化单个 App）。"
        }
        step2Checks.append(ScenarioCheckItem(title: "系统与 Siri 语言", value: langValue, status: langStatus, hint: langHint))
        if s.eligibility.americiumLinwoodBlocked {
            step2Checks.append(ScenarioCheckItem(
                title: "新版 LLM Siri 灰度门（HAS_LINWOOD）",
                value: "Apple 服务端暂未对当前环境开放（linwoodAvailability=0）",
                status: .info,
                hint: "属于 Apple 官方灰度节奏，不影响基础 Apple 智能（写作工具 / 图乐园 / 照片消除）。"
            ))
        }

        // Step 3 checks
        let countrydDesc: String
        if s.countrydCombined.isEmpty {
            countrydDesc = s.countrydPresent ? "空" : "未生成"
        } else {
            countrydDesc = "\(s.countrydCombined.joined(separator: ","))（\(s.countrydLocked ? "已锁定" : "未锁定")）"
        }
        let setterNote = s.eligibility.countryLocationSetter.map { "写入进程：\($0)" }
        let wifiNoiseHint: String? = (countrydOK == true && s.eligibility.isCountryLocationBlockedByEligibility)
            ? "磁盘国家码已锁定海外（Apple 智能核心已放行）；重启后 countryd 在内存扫到周边国内 Wi-Fi 广播仍会向 eligibility_inputs 上报 CN，属正常现象、不影响使用，无需反复重设定位。"
            : nil
        let step3Checks: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "countryd 综合国家码",
                value: countrydDesc,
                status: countrydOK == true ? .pass : (countrydOK == nil ? .warning : .fail),
                hint: countrydOK == true
                    ? wifiNoiseHint
                    : (countrydOK == nil
                        ? "未能读取 countryCodeCache.plist，请手动确认或点软件内一键切美区定位。"
                        : (setterNote.map { "当前仍被识别为 CN（\($0)），周边国内 Wi-Fi 广播易触发地区限制。" } ?? "当前国家码含 CN，易触发地区限制。"))
            ),
            ScenarioCheckItem(
                title: "配套工具 MacGPS",
                value: s.macGPS?.displayLabel ?? "未检测到",
                status: s.macGPS != nil ? .pass : .info,
                hint: nil
            ),
        ]

        // Step 4 checks
        var step4Checks: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "代理接管模式",
                value: s.probes.proxyMode.shortLabel + (s.detectedProxyAppName.map { " · \($0)" } ?? ""),
                status: tunOK ? .pass : .fail,
                hint: tunOK ? nil : "系统代理无法接管 Siri/PCC 守护进程，请打开代理软件的 TUN / 增强模式。"
            ),
            ScenarioCheckItem(
                title: "Siri 与 PCC 私有云中继",
                value: probesLoading ? "探测中…" : "Siri=\(s.probes.siri.shortText) · PCC=\(s.probes.pccRelay.shortText)",
                status: probesLoading ? .pending : (pccOK ? .pass : .fail),
                hint: pccOK || probesLoading ? nil : "需置顶 Siri/PCC 域名与进程规则，并开启节点 UDP 转发。"
            ),
        ]
        if s.probes.appleMITMDetected {
            step4Checks.append(ScenarioCheckItem(
                title: "Apple 域名 HTTPS MITM 拦截",
                value: "已检出拦截（签发者：\(s.probes.appleTLSIssuer ?? "自定义根证书")）",
                status: .fail,
                hint: "旧版 wloc 残留的 Apple MITM 会破坏 PCC 证书固定，必须彻底关闭！"
            ))
        }
        if s.probes.fakeIPDetected && !probesLoading && !pccOK {
            step4Checks.append(ScenarioCheckItem(
                title: "Fake-IP 与 PCC 冲突提示",
                value: "198.18.x.x 且 PCC 探测失败",
                status: .warning,
                hint: "可在 Mihomo 的 dns.fake-ip-filter 追加 '+.apple-relay.*' 等真实域名（见下方规则）。"
            ))
        }
        if s.probes.ipv6BypassRisk {
            step4Checks.append(ScenarioCheckItem(
                title: "IPv6 旁路提示",
                value: "检测到物理网卡存在公网 IPv6 但 TUN 未接管",
                status: .info,
                hint: "如偶发分流失效，可在代理中开启 IPv6 或在系统网络中将 IPv6 设为「仅限本地链路」。"
            ))
        }

        let step1Blocker: String? = {
            if !hardwareOK { return "当前为 Intel 机型，Apple 智能仅支持 Apple Silicon（M1+）" }
            if !osOK { return "当前系统为 macOS \(s.osMajorVersion).\(s.osMinorVersion)，低于 Apple 智能最低要求（macOS 15.1+）" }
            if s.amfiBypassDetected { return "启动参数含 AMFI 绕过项，会直接破坏云端 PCC" }
            if !regionOK { return "国行 CH/A 设备被系统资格门拦截，需通过内置组件伪装区码" }
            if !gmReadyOrAbsent, let gm = s.eligibility.greymatter {
                return "eligibilityd 资格尚未就绪（GREYMATTER answer=\(gm.answer)），请刷新 AI 资格或重启 Mac"
            }
            return nil
        }()
        let step1DoneText: String = {
            switch s.regionClass {
            case .spoofedByKext(let c): return "已伪装 \(c)（无需重装）"
            case .nativeOverseas(let c): return "原生外版 \(c)（免关 SIP）"
            default: return "硬件区码已通过"
            }
        }()

        let step2Blocker: String? = {
            if !billingOK { return "当前 App Store 账号为国区（CN），需切换外区 Apple ID" }
            if langMismatch { return "系统语言与 Siri 语言不一致，请在 Siri 设置中改为相同语言" }
            if siriLangBlocked { return "当前 Siri 语言不受支持，请在 Siri 设置中切换支持语言" }
            if !s.supportsChineseAppleIntelligenceOS && !isEnglish {
                return "macOS \(s.osMajorVersion).\(s.osMinorVersion) 暂不支持中文 Apple 智能，请将语言设为 English (US) 或升级至 macOS 15.4+"
            }
            if !gmLangOK { return "系统与 Siri 语言未设为支持语言" }
            return nil
        }()
        let step2DoneText = (billingRegion.map { "账号 \($0) · " } ?? "") + (isEnglish ? "English" : "中文已获核心支持")

        let step3Blocker: String? = {
            if countrydOK == true { return nil }
            if countrydOK == nil { return "未能读取 countryCodeCache.plist，请手动确认或点软件内一键切美区定位" }
            return s.eligibility.countryLocationSetter.map { "系统定位国家码为 CN（\($0) 写入），请在软件内一键锁定海外定位" }
                ?? "countryd 含 CN，周边 Wi-Fi 广播触发地区限制"
        }()
        let step3DoneText = "countryd \(s.countrydCombined.isEmpty ? "正常" : s.countrydCombined.joined(separator: ","))" + (s.countrydLocked ? "（已锁）" : "")

        let step4Blocker: String? = {
            if probesLoading { return "正在探测 Siri 与 PCC 网络连通性…" }
            if !mitmClean { return "检测到 Apple 域名 HTTPS MITM 解密，会直接阻断 PCC" }
            if !tunOK {
                return s.probes.proxyMode == .systemProxyOnly
                    ? "当前仅开系统代理，未启用代理软件 TUN / 增强模式"
                    : "当前未检测到海外代理出口，请开启代理软件 TUN / 增强模式并切海外节点"
            }
            if !pccOK { return "Siri 或 Apple 私有云中继（apple-relay）不可达" }
            return nil
        }()
        let step4DoneText = "\(s.probes.proxyMode.shortLabel) · Siri/PCC 连通"

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "ai.step1",
                number: 1,
                title: s.regionClass.isChinaMainland ? "解除国行 CH/A 硬件区码限制（内置 RegionSpoof）" : "设备硬件区码与 AMFI 资格检查",
                doneSummary: step1DoneText,
                blockerReason: step1Blocker,
                instructions: s.amfiBypassDetected
                    ? [
                        "先移除 nvram boot-args 中的 AMFI 绕过参数（保留其他启动参数，否则云端 Siri 必报错）",
                        "重启 Mac 后再点「重新检测」"
                    ]
                    : [
                        "先用时间机器备份重要数据；关机长按电源键进入恢复模式",
                        "启动安全性实用工具选「降低安全性 → 允许第三方内核扩展」，再在同一次恢复模式终端执行 csrutil enable --without kext",
                        "重启回桌面后直接在本软件点「一键安装国行区码解锁」，系统设置允许后重启"
                    ],
                statusChecks: step1Checks,
                completed: step1EffectiveOK,
                primaryAction: s.amfiBypassDetected
                    ? .copyCommand(label: "复制查看 boot-args 命令", command: "nvram boot-args", toast: "已复制查看 boot-args 命令")
                    : .openURL(label: "打开 enableMacosAI 项目页", urlString: LocalSystemInspector.enableMacosAIURL),
                secondaryActions: [
                    .recheckNow(label: "我改好了，重新检测"),
                ],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "ai.step2",
                number: 2,
                title: "切换外区 Apple ID 与核对系统 / Siri 语言",
                doneSummary: step2DoneText,
                blockerReason: step2Blocker,
                instructions: [
                    "「系统设置 → 你的名字 → 媒体与购买项目」登出并改登美区等外区 Apple ID（不影响主 iCloud 照片）",
                    "核对系统语言与 Siri 语言一致；macOS 15.4+ 基础 Apple 智能已支持中文，如需新版 LLM Siri 或 15.1–15.3 系统请设为 English (US)"
                ],
                statusChecks: step2Checks,
                completed: step2OK,
                primaryAction: .openSystemSettings(label: "打开 Apple 智能与 Siri 设置", urlString: "x-apple.systempreferences:com.apple.Siri-Settings.extension"),
                secondaryActions: [
                    .openSystemSettings(label: "打开语言与地区设置", urlString: "x-apple.systempreferences:com.apple.Localization-Settings.extension"),
                    .recheckNow(label: "重新检测"),
                ],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "ai.step3",
                number: 3,
                title: "一键切海外定位并锁定 countryd（替代旧版 wloc）",
                doneSummary: step3DoneText,
                blockerReason: step3Blocker,
                instructions: [
                    "直接在 Mac外区伴侣点「一键切美区海外定位」（内置定位引擎，无需额外下载或配置 MITM）",
                    "授权写入并自动锁定 countryd 后重启 Mac，即可抵御周边国内 Wi-Fi 广播干扰"
                ],
                statusChecks: step3Checks,
                completed: countrydOK,
                primaryAction: .openMacGPS(preset: "apple-park", label: "一键切美区海外定位"),
                secondaryActions: [
                    .recheckNow(label: "我已重启，重新检测"),
                ],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "ai.step4",
                number: 4,
                title: "打开代理「TUN / 增强模式」并让 Siri 走海外节点",
                doneSummary: step4DoneText,
                blockerReason: step4Blocker,
                instructions: [
                    "打开你的代理软件，把「TUN 模式 / 增强模式」开关打开，选一个美国 / 日本等海外节点（Surge 顺便关掉「设为系统代理」；若以前用过 wloc 请关掉 Apple MITM）",
                    "如果开了 TUN 仍不通：最简单是先切「全局（Global）」模式验证；想在规则模式也生效但看不懂配置文件，直接点下方「让 AI 帮我自动配好代理」"
                ],
                statusChecks: step4Checks,
                completed: step4OK,
                primaryAction: tunOK
                    ? .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .appleIntelligence)
                    : .recheckNow(label: "我已打开 TUN，重新检测"),
                secondaryActions: [
                    tunOK ? .recheckNow(label: "重新检测网络") : .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .appleIntelligence),
                    .refreshPCCDaemons,
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.appleIntelligence, .intlMaps]),
                ],
                relatedProxySection: true
            ),
        ]

        let allChecks = step1Checks + step2Checks + step3Checks + step4Checks
        let summary: String = {
            if step1EffectiveOK && step2OK && countrydOK == true && step4OK {
                return s.eligibility.americiumLinwoodBlocked
                    ? "本机基础 Apple 智能环境已全部就绪！（注：新版 LLM Siri 灰度门由 Apple 服务端控制，当前暂未开放。）"
                    : "全部 4 步核心条件均已就绪，可直接在系统设置中启用 Apple 智能与 Siri。"
            }
            if !regionOK && s.regionClass.isChinaMainland {
                return "国行 CH/A 设备按下方顺序完成未就绪步骤即可，已完成项已自动折叠。"
            }
            return "已完成步骤已自动折叠，按上方「下一步」逐项点按钮解决即可。"
        }()

        return ScenarioEvaluation(
            scenario: .appleIntelligence,
            readiness: readinessFromSteps(steps),
            summary: summary,
            checks: allChecks,
            steps: steps,
            pitfalls: [
                "国行启用第三方 kext 后，启动策略变为 Permissive，Mac 将无法打开 iPhone/iPad 版 iOS App。",
                "云端 Siri 报错时切勿疯狂连点重试！触发 Apple 后端 32001 (RATE_LIMITED) 限流后需停手等待数小时。",
                "若曾照旧视频配过 wloc，务必彻底关掉对 Apple 域名的 HTTPS MITM 解密，否则 PCC 证书固定必失败。",
                "若同时使用国行 iPhone，伪装区码后「iPhone 镜像」可能受区码不一致影响。",
            ]
        )
    }

    // 2. Siri ChatGPT Extension
    private static func evaluateChatGPTExtension(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let gptOK = s.probes.chatgpt.isOK
        let siriOK = s.probes.siri.isOK
        let tunOK = s.probes.isDaemonTrafficRouted
        let step1OK = !probesLoading && gptOK && tunOK && siriOK

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "OpenAI 地区与连通性（chatgpt.com）",
                value: probesLoading ? "探测中…" : s.probes.chatgpt.shortText,
                status: probesLoading ? .pending : (gptOK ? .pass : .fail),
                hint: gptOK || probesLoading ? nil : "OpenAI 独立校验出口 IP，请切至美/日/新等支持节点（避开香港与大陆）。"
            ),
            ScenarioCheckItem(
                title: "代理模式与 Siri 后端",
                value: probesLoading ? "探测中…" : "\(s.probes.proxyMode.shortLabel) · Siri=\(s.probes.siri.shortText)",
                status: probesLoading ? .pending : ((tunOK && siriOK) ? .pass : .fail),
                hint: (tunOK && siriOK) || probesLoading ? nil : "SiriPreferenceExtension 进程不走普通 HTTP 代理，必须开 TUN 并放行进程规则。"
            ),
        ]

        let step1Blocker: String? = {
            if probesLoading { return "正在探测 OpenAI 出口地区与 Siri 连通性…" }
            if !tunOK { return "当前仅开系统代理，SiriPreferenceExtension 进程无法被接管" }
            if !gptOK { return "OpenAI 接口状态异常（\(s.probes.chatgpt.shortText)），请更换美/日/新节点并置顶规则" }
            if !siriOK { return "Siri 后端（guzzoni.apple.com）不可达" }
            return nil
        }()

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "gpt.step1",
                number: 1,
                title: "打开代理「TUN 模式」并切换到美 / 日 / 新节点（避开香港）",
                doneSummary: "OpenAI \(s.probes.chatgpt.shortText) · \(s.probes.proxyMode.shortLabel)",
                blockerReason: step1Blocker,
                instructions: [
                    "在代理软件开启「TUN / 增强模式」，节点选美国 / 日本 / 新加坡（OpenAI 不支持香港与大陆）",
                    "如果规则模式下仍受限：最省事是先切「全局（Global）」测试，或点下方「让 AI 帮我自动改好代理」把 ChatGPT 规则加上"
                ],
                statusChecks: checks1,
                completed: step1OK,
                primaryAction: tunOK
                    ? .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .chatgptExtension)
                    : .recheckNow(label: "我已开 TUN 并换节点，重新检测"),
                secondaryActions: [
                    tunOK ? .recheckNow(label: "重新检测") : .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .chatgptExtension),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.chatgptExtension, .appleIntelligence]),
                ],
                relatedProxySection: true
            ),
            ScenarioStep(
                id: "gpt.step2",
                number: 2,
                title: "在系统设置中开启（或重开一次）「使用 ChatGPT」",
                doneSummary: "已手动确认开启",
                blockerReason: "打开系统设置启用 ChatGPT 扩展；若曾报 unavailable，临时全局关开一次开关即可",
                instructions: [
                    "打开「系统设置 → Apple 智能与 Siri → ChatGPT」，开启「使用 ChatGPT」",
                    "若提示 ChatGPT is unavailable：代理临时切全局（Global）+ TUN，关闭再重开开关刷新鉴权，生效后切回规则模式"
                ],
                statusChecks: [],
                completed: nil,
                primaryAction: .openSystemSettings(label: "打开 Siri 与 ChatGPT 设置", urlString: "x-apple.systempreferences:com.apple.Siri-Settings.extension"),
                secondaryActions: [.refreshPCCDaemons],
                relatedProxySection: false
            ),
        ]

        return ScenarioEvaluation(
            scenario: .chatgptExtension,
            readiness: readinessFromSteps(steps),
            summary: "ChatGPT 扩展由 OpenAI 独立判区，只要 OpenAI 域名与 SiriPreferenceExtension 同时走 TUN 下的支持节点即可。",
            checks: checks1,
            steps: steps,
            pitfalls: [
                "即使图乐园与照片 AI 正常，只要 SiriPreferenceExtension 漏分流或走香港节点，就会报 ChatGPT unavailable。",
                "写作工具在完全空白内容上直接调用 ChatGPT 是系统已知 Bug，先输入几个字再调用即可。",
            ]
        )
    }

    // 3. Apple News & News+ (decoupled from ActiveTileGroup.pbd!)
    private static func evaluateAppleNews(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let localeOK = CompanionParsers.newsSupportedRegions.contains(s.systemRegionCode)
        let countrydOK = !s.countrydCombined.contains("CN") && (!s.countrydCombined.isEmpty || !s.countrydPresent)
        let pepOK = (s.probes.pepGcc != nil && s.probes.pepGcc != "CN")
        let tunOK = s.probes.isDaemonTrafficRouted
        let step1OK = localeOK && countrydOK
        let step2OK = !probesLoading && pepOK && tunOK

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "系统地区（AppleLocale）",
                value: "\(s.localeIdentifier)（\(s.systemRegionCode.isEmpty ? "未知" : s.systemRegionCode)）",
                status: localeOK ? .pass : .fail,
                hint: localeOK ? nil : "Apple News 仅对 US / GB / CA / AU 开放；可在 MacGPS 一键切美区并保留中文界面。"
            ),
            ScenarioCheckItem(
                title: "countryd 国家码",
                value: s.countrydCombined.isEmpty ? "未读取" : "\(s.countrydCombined.joined(separator: ","))（\(s.countrydLocked ? "已锁" : "未锁")）",
                status: countrydOK ? .pass : .fail,
                hint: countrydOK ? nil : "周边 Wi-Fi 广播 CN 会导致 News 提示当前地区不可用，用 MacGPS 锁定海外即可根治。"
            ),
        ]
        let checks2: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "Apple 出口国家（pep/gcc）",
                value: probesLoading ? "探测中…" : (s.probes.pepGcc ?? "检测失败"),
                status: probesLoading ? .pending : (pepOK ? .pass : .fail),
                hint: pepOK || probesLoading ? nil : "需在代理中把 ls.apple.com 与 news-edge/news-events.apple.com 指向美/英/加/澳节点。"
            ),
            ScenarioCheckItem(
                title: "代理接管模式",
                value: s.probes.proxyMode.shortLabel,
                status: tunOK ? .pass : .fail,
                hint: tunOK ? nil : "未开 TUN 时 News 图片资源易加载空白。"
            ),
        ]

        let step1Blocker: String? = {
            if !localeOK && !countrydOK { return "系统地区为 \(s.systemRegionCode) 且 countryd 含 CN，用 MacGPS 一步改好并保留中文界面" }
            if !localeOK { return "系统地区（\(s.systemRegionCode)）不在 US/GB/CA/AU 支持范围" }
            if !countrydOK { return "countryd 含 CN，易导致 News 报「当前地区无法使用」" }
            return nil
        }()
        let step2Blocker: String? = {
            if probesLoading { return "正在探测 Apple 出口国家（pep/gcc）…" }
            if !tunOK { return "未开启代理 TUN 模式，News 图片易加载失败" }
            if !pepOK { return "Apple 出口检测为 \(s.probes.pepGcc ?? "失败")，需把 Apple News 与 ls.apple.com 指向美/英/加/澳节点" }
            return nil
        }()

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "news.step1",
                number: 1,
                title: "用 MacGPS 锁定美区定位并切换系统地区（保留中文、免关 SIP）",
                doneSummary: "地区 \(s.systemRegionCode) · countryd \(s.countrydCombined.joined(separator: ","))",
                blockerReason: step1Blocker,
                instructions: [
                    "点击下方按钮打开 MacGPS（已自动预选 Apple Park 美区，全程无需关 SIP 或改英文）",
                    "保持「海外地区同步」开启 → 点「应用位置」→ 勾选「同时将系统地区改为 US（保留中文界面）」并重启 Mac"
                ],
                statusChecks: checks1,
                completed: step1OK,
                primaryAction: .openMacGPS(preset: "apple-park", label: s.macGPS != nil ? "打开 MacGPS（预选美区）" : "下载安装 MacGPS"),
                secondaryActions: [.recheckNow(label: "我已重启，重新检测")],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "news.step2",
                number: 2,
                title: "打开代理「TUN 模式」并切到美 / 英 / 加 / 澳节点",
                doneSummary: "出口 \(s.probes.pepGcc ?? "海外") · \(s.probes.proxyMode.shortLabel)",
                blockerReason: step2Blocker,
                instructions: [
                    "在代理软件打开「TUN / 增强模式」，选美国 / 英国 / 加拿大 / 澳大利亚节点（不开 TUN 时图片常加载空白）",
                    "如果规则模式下出口仍显示 CN：先切「全局（Global）」立刻就能看；不想一直开全局，点下方「让 AI 帮我自动改好代理」"
                ],
                statusChecks: checks2,
                completed: step2OK,
                primaryAction: tunOK
                    ? .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .appleNews)
                    : .recheckNow(label: "我已开 TUN，重新检测"),
                secondaryActions: [
                    tunOK ? .recheckNow(label: "重新检测网络") : .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .appleNews),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.appleNews, .intlMaps]),
                ],
                relatedProxySection: true
            ),
        ]

        return ScenarioEvaluation(
            scenario: .appleNews,
            readiness: readinessFromSteps(steps),
            summary: "解锁 Apple News 无需关 SIP、无需改英文！核心只需 MacGPS 锁海外 + 系统地区 US/GB/CA/AU + 代理放行。",
            checks: checks1 + checks2,
            steps: steps,
            pitfalls: [
                "如果打开 News 提示「当前地区无法使用」，90% 是周围国内 Wi-Fi 广播把 countryd 冲回 CN；用 MacGPS 锁定 countryd 并重启即可根治。",
                "如果文字能出但图片空白，检查代理是否漏了 news-edge.apple.com / news-events.apple.com 或未开 TUN。",
            ]
        )
    }

    // 4. International Apple Maps & 3D
    private static func evaluateIntlMaps(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let mapsNetOK = s.probes.mapsTile.isOK
        let pepOK = (s.probes.pepGcc != nil && s.probes.pepGcc != "CN")
        let countrydOK = !s.countrydCombined.contains("CN") && (!s.countrydCombined.isEmpty || !s.countrydPresent)
        let tileNotCN = s.tileGroupStatus != .chinaAutoNavi
        let tunOK = s.probes.isDaemonTrafficRouted

        let step1OK = !probesLoading && mapsNetOK && pepOK && tunOK
        let step2OK = countrydOK && tileNotCN

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "国际版地图服务器（gspe21 / gspe19-ssl）",
                value: probesLoading ? "探测中…" : s.probes.mapsTile.shortText,
                status: probesLoading ? .pending : (mapsNetOK ? .pass : .fail),
                hint: mapsNetOK || probesLoading ? nil : "连不上国际地图服务器时锁海外会出现黑格，请先让 *.ls.apple.com 走海外代理。"
            ),
            ScenarioCheckItem(
                title: "代理 TUN 与出口（pep/gcc）",
                value: probesLoading ? "探测中…" : "\(s.probes.proxyMode.shortLabel) · 出口=\(s.probes.pepGcc ?? "失败")",
                status: probesLoading ? .pending : ((tunOK && pepOK) ? .pass : .fail),
                hint: (tunOK && pepOK) || probesLoading ? nil : "地图后台 geod 不走普通系统代理，必须开 TUN 并将 ls.apple.com 指向海外。"
            ),
        ]
        let checks2: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "countryd 锁定状态",
                value: s.countrydCombined.isEmpty ? "未读取" : "\(s.countrydCombined.joined(separator: ","))（\(s.countrydLocked ? "已锁" : "未锁")）",
                status: countrydOK ? .pass : .fail,
                hint: countrydOK ? nil : "打开 MacGPS 选海外城市并保持「海外地区同步」开启。"
            ),
            ScenarioCheckItem(
                title: "地图瓦片来源（ActiveTileGroup.pbd）",
                value: s.tileGroupStatus.label,
                status: s.tileGroupStatus == .international ? .pass : (s.tileGroupStatus == .chinaAutoNavi ? .fail : .info),
                hint: s.tileGroupStatus == .chinaAutoNavi ? "仍残留高德国内服缓存，在 MacGPS 诊断页点「重置地图缓存」即可刷新。" : nil
            ),
        ]

        let step1Blocker: String? = {
            if probesLoading { return "正在探测国际地图服务器与代理出口…" }
            if !tunOK { return "未开启代理 TUN 模式，地图后台进程 geod 无法连国际服（容易黑格）" }
            if !pepOK || !mapsNetOK { return "ls.apple.com 出口或国际地图服务器不可达，请先置顶地图代理规则" }
            return nil
        }()
        let step2Blocker: String? = {
            if !countrydOK { return "countryd 仍含 CN，苹果地图会被切回高德国内服" }
            if !tileNotCN { return "ActiveTileGroup 仍为高德国内服缓存，请在 MacGPS 重置地图缓存" }
            return nil
        }()

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "maps.step1",
                number: 1,
                title: "打开代理「TUN 模式」并切到海外节点（防地图黑格）",
                doneSummary: "国际服连通 · 出口 \(s.probes.pepGcc ?? "海外")",
                blockerReason: step1Blocker,
                instructions: [
                    "在代理软件打开「TUN / 增强模式」并选海外节点（不开 TUN 时苹果地图容易出现黑色网格）",
                    "若规则模式下出口仍是 CN：可先切「全局（Global）」测试，或点下方「让 AI 帮我自动改好代理」把苹果地图域名加到规则里"
                ],
                statusChecks: checks1,
                completed: step1OK,
                primaryAction: tunOK
                    ? .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .intlMaps)
                    : .recheckNow(label: "我已开 TUN，重新检测"),
                secondaryActions: [
                    tunOK ? .recheckNow(label: "重新检测") : .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .intlMaps),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.intlMaps]),
                ],
                relatedProxySection: true
            ),
            ScenarioStep(
                id: "maps.step2",
                number: 2,
                title: "用 MacGPS 定位海外并刷新地图缓存（免关 SIP）",
                doneSummary: "\(s.tileGroupStatus.label) · countryd \(s.countrydCombined.joined(separator: ","))",
                blockerReason: step2Blocker,
                instructions: [
                    "打开 MacGPS 选旧金山 / 东京 / 伦敦，保持「海外地区同步」开启并点击「应用位置」",
                    "重启 Mac 后打开本机苹果「地图」，左下角「法律」跳转 gspe21-ssl 且无高德标即成功"
                ],
                statusChecks: checks2,
                completed: step2OK,
                primaryAction: .openMacGPS(preset: "san-francisco", label: s.macGPS != nil ? "打开 MacGPS（预选旧金山）" : "下载安装 MacGPS"),
                secondaryActions: [.recheckNow(label: "重新检测")],
                relatedProxySection: false
            ),
        ]

        return ScenarioEvaluation(
            scenario: .intlMaps,
            readiness: readinessFromSteps(steps),
            summary: "去掉高德标，解锁 Apple Maps 国际服（3D 精细城市建筑、Look Around 街景与海外公交），全程无需关 SIP。",
            checks: checks1 + checks2,
            steps: steps,
            pitfalls: [
                "如果地图出现黑格且比例尺在 0-100ft 反复跳动，一定是 geod 没走 TUN 模式！开 TUN 后在 MacGPS 点「重置地图缓存」即可秒好。",
                "Look Around 街景仅覆盖海外支持城市（旧金山、纽约、东京、伦敦、台北等），大陆境内无街景。",
            ]
        )
    }

    // 5. Spotlight & International Weather
    private static func evaluateSpotlightWeather(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let regionOK = s.systemRegionCode != "CN" && !s.systemRegionCode.isEmpty
        let countrydOK = !s.countrydCombined.contains("CN") && (!s.countrydCombined.isEmpty || !s.countrydPresent)
        let tunOK = s.probes.isDaemonTrafficRouted
        let netOK = !probesLoading && tunOK && s.probes.siri.isOK

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "系统地区与 countryd",
                value: "地区=\(s.systemRegionCode) · countryd=\(s.countrydCombined.isEmpty ? "无" : s.countrydCombined.joined(separator: ","))",
                status: (regionOK && countrydOK) ? .pass : .fail,
                hint: (regionOK && countrydOK) ? nil : "将地区与 countryd 切至海外即可恢复国际天气源与 Spotlight 知识建议。"
            ),
        ]
        let checks2: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "代理 TUN 与搜索连通性",
                value: probesLoading ? "探测中…" : "\(s.probes.proxyMode.shortLabel) · 搜索/Siri=\(s.probes.siri.shortText)",
                status: probesLoading ? .pending : (netOK ? .pass : .fail),
                hint: netOK || probesLoading ? nil : "需开启 TUN 并放行 *.smoot.apple.com。"
            ),
        ]

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "spot.step1",
                number: 1,
                title: "通过 MacGPS 将系统地区与 countryd 切至海外",
                doneSummary: "地区 \(s.systemRegionCode) · countryd 正常",
                blockerReason: (regionOK && countrydOK) ? nil : "系统地区或 countryd 仍为 CN",
                instructions: [
                    "打开 MacGPS 选海外城市并保持「海外地区同步」开启，应用时切换系统地区（可保留中文界面）",
                    "重启后按 ⌘+空格 搜英文词条或打开天气 App 验收"
                ],
                statusChecks: checks1,
                completed: regionOK && countrydOK,
                primaryAction: .openMacGPS(preset: "apple-park", label: s.macGPS != nil ? "打开 MacGPS（预选美区）" : "下载安装 MacGPS"),
                secondaryActions: [.recheckNow(label: "重新检测")],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "spot.step2",
                number: 2,
                title: "打开代理「TUN 模式」并让聚焦搜索走海外",
                doneSummary: "\(s.probes.proxyMode.shortLabel) · 连通正常",
                blockerReason: netOK ? nil : (probesLoading ? "正在探测连通性…" : "请打开代理 TUN 模式并让搜索建议走海外"),
                instructions: [
                    "打开代理软件的「TUN / 增强模式」并选海外节点",
                    "若规则模式下聚焦搜索仍不出现海外百科卡片，点下方「让 AI 帮我自动改好代理」即可"
                ],
                statusChecks: checks2,
                completed: netOK,
                primaryAction: tunOK
                    ? .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .spotlightWeather)
                    : .recheckNow(label: "我已开 TUN，重新检测"),
                secondaryActions: [
                    tunOK ? .recheckNow(label: "重新检测") : .copyAIProxyFix(label: "让 AI 帮我自动改好代理", scenario: .spotlightWeather),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.spotlightWeather]),
                ],
                relatedProxySection: true
            ),
        ]

        return ScenarioEvaluation(
            scenario: .spotlightWeather,
            readiness: readinessFromSteps(steps),
            summary: "解除国内 Spotlight 联网建议阉割，恢复海外知识卡片与国际天气数据源，无需关 SIP。",
            checks: checks1 + checks2,
            steps: steps,
            pitfalls: [
                "如果代理规则把 *.smoot.apple.com 设为直连，Spotlight 联网建议容易超时或回退。",
            ]
        )
    }

    // 6. iCloud+ Private Relay (decoupled from AppleLocale; uses real iCloudCountryCode from eligibility_inputs!)
    private static func evaluatePrivateRelay(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let relayOK = s.probes.privateRelay.isOK
        let iCloudCC = s.eligibility.effectiveICloudRegion
        let iCloudOK: Bool? = iCloudCC.map { $0 != "CN" }

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "主 iCloud 账户地区",
                value: iCloudCC.map { $0 == "CN" ? "CN（云上贵州，不支持）" : "\($0)（非云上贵州）" } ?? "未能自动读取（请手动确认）",
                status: iCloudOK == true ? .pass : (iCloudOK == false ? .fail : .info),
                hint: iCloudOK == true ? nil : "私密代理只看主 iCloud 账户是否为非云上贵州的外区 iCloud+，与系统地区或定位无关。"
            ),
        ]
        let checks2: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "Private Relay 中继（mask-api.icloud.com）",
                value: probesLoading ? "探测中…" : s.probes.privateRelay.shortText,
                status: probesLoading ? .pending : (relayOK ? .pass : .fail),
                hint: relayOK || probesLoading ? nil : "需在代理规则放行 mask-api.icloud.com、mask.icloud.com 及 *.apple-dns.net。"
            ),
        ]

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "relay.step1",
                number: 1,
                title: "使用非云上贵州（外区）iCloud+ 账户并开启私密代理",
                doneSummary: iCloudCC.map { "主 iCloud：\($0)" } ?? "已手动确认",
                blockerReason: iCloudOK == false ? "当前主 iCloud 为云上贵州（CN），无法开启私密代理" : (iCloudOK == nil ? "请在系统设置确认主 iCloud 为外区 iCloud+" : nil),
                instructions: [
                    "打开「系统设置 → Apple 账户 → iCloud → 私密代理」确认已开启",
                    "注意：国区云上贵州账号会直接隐藏或置灰该开关，仅改 MacGPS 定位无法突破"
                ],
                statusChecks: checks1,
                completed: iCloudOK,
                primaryAction: .openSystemSettings(label: "打开 Apple 账户设置", urlString: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings"),
                secondaryActions: [.recheckNow(label: "重新检测")],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "relay.step2",
                number: 2,
                title: "确保代理允许私密代理中继（mask.icloud.com）连通",
                doneSummary: "mask.icloud.com 连通正常",
                blockerReason: (!probesLoading && !relayOK) ? "mask.icloud.com 当前不可达，可能被代理规则拦截或直连失败" : (probesLoading ? "正在探测中继连通性…" : nil),
                instructions: [
                    "先确认海外代理节点正常连通；若仍不通，点下方「让 AI 帮我自动改好代理」帮你在规则里放行即可"
                ],
                statusChecks: checks2,
                completed: !probesLoading && relayOK,
                primaryAction: .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .privateRelay),
                secondaryActions: [
                    .recheckNow(label: "重新检测"),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.privateRelay]),
                ],
                relatedProxySection: true
            ),
        ]

        return ScenarioEvaluation(
            scenario: .privateRelay,
            readiness: readinessFromSteps(steps),
            summary: "iCloud+ 私密代理取决于非云上贵州的外区 iCloud+ 账号与代理放行，与系统地区（AppleLocale）无关。",
            checks: checks1 + checks2,
            steps: steps,
            pitfalls: [
                "国区云上贵州账号不支持 Private Relay，必须主 iCloud 为外区且订阅 iCloud+。",
                "若日常代理已接管全部海外流量，Safari 本身已走代理，Private Relay 按需开启即可。",
            ]
        )
    }

    // 7. Apple TV+ / Books / Podcasts / Music (Fitness+ removed — not on macOS; 90-day limit noted!)
    private static func evaluateMediaSuite(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let pepOK = s.probes.pepGcc != nil && s.probes.pepGcc != "CN"
        let storeCC = s.eligibility.effectiveAppStoreRegion
        let storeOK: Bool? = storeCC.map { $0 != "CN" }

        let checks1: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "媒体与购买项目地区（App Store）",
                value: storeCC.map { $0 == "CN" ? "CN（国区）" : "\($0)（外区）" } ?? "未能自动读取（请手动确认）",
                status: storeOK == true ? .pass : (storeOK == false ? .fail : .info),
                hint: storeOK == true ? nil : "只需切换「媒体与购买项目」为外区 Apple ID，无需退出主 iCloud。"
            ),
        ]
        let checks2: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "外区代理出口（pep/gcc）",
                value: probesLoading ? "探测中…" : (s.probes.pepGcc ?? "不可用"),
                status: probesLoading ? .pending : (pepOK ? .pass : .fail),
                hint: pepOK || probesLoading ? nil : "Apple TV+、外区图书商店与播客榜单需要对应外区代理出口。"
            ),
        ]

        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "media.step1",
                number: 1,
                title: "切换「媒体与购买项目」为外区 Apple ID（无需退主 iCloud）",
                doneSummary: storeCC.map { "App Store：\($0)" } ?? "已手动确认",
                blockerReason: storeOK == false ? "当前 App Store 为国区（CN），需切换外区媒体账号" : (storeOK == nil ? "请在账户设置中确认「媒体与购买项目」已登录外区 ID" : nil),
                instructions: [
                    "打开「系统设置 → 你的名字 → 媒体与购买项目」登出后改登美/日/港区 Apple ID",
                    "不会影响原有 iCloud 照片与备忘录；解锁 Apple TV+、外区图书商店、播客榜单与 Apple Music"
                ],
                statusChecks: checks1,
                completed: storeOK,
                primaryAction: .openSystemSettings(label: "打开账户与媒体设置", urlString: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings"),
                secondaryActions: [.recheckNow(label: "重新检测")],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "media.step2",
                number: 2,
                title: "确保代理切到对应外区节点",
                doneSummary: "出口 \(s.probes.pepGcc ?? "海外") 正常",
                blockerReason: (!probesLoading && !pepOK) ? "当前网络出口为 \(s.probes.pepGcc ?? "失败")，请切换到美 / 日 / 港等对应节点" : (probesLoading ? "正在探测网络出口…" : nil),
                instructions: [
                    "在代理软件切换到你外区 Apple ID 对应的地区节点（如美区选美国节点），或临时切「全局」测试",
                    "想在规则模式下自动分流 TV+ / 图书 / 播客，直接点下方「让 AI 帮我自动改好代理」"
                ],
                statusChecks: checks2,
                completed: !probesLoading && pepOK,
                primaryAction: .copyAIProxyFix(label: "不会配？让 AI 帮我自动改好代理", scenario: .mediaSuite),
                secondaryActions: [
                    .recheckNow(label: "重新检测"),
                    .revealProxyRules(label: "手动查看规则（进阶）", scenarios: [.mediaSuite]),
                ],
                relatedProxySection: true
            ),
        ]

        return ScenarioEvaluation(
            scenario: .mediaSuite,
            readiness: readinessFromSteps(steps),
            summary: "Apple TV+、外区图书、播客与 Apple Music 只看「媒体与购买项目」外区 ID + 代理，无需改系统底层或关 SIP。",
            checks: checks1 + checks2,
            steps: steps,
            pitfalls: [
                "【90 天设备关联限制】同一台 Mac 切换不同 Apple ID 的 Apple Music 订阅或已购项目下载后，可能触发 Apple 90 天关联冷却期，勿频繁在多个账号间反复切听 Apple Music。",
                "切换「媒体与购买项目」前，本地已下载的 Apple Music 离线曲库会被清空重新同步。",
                "macOS 上没有独立的 Apple Fitness+ 应用（Fitness+ 仅限 iPhone / iPad / Apple TV）。",
            ]
        )
    }

    // 8. Developer Debugging & Safe Rollback
    private static func evaluateDevAndSafety(_ s: SystemEnvironmentSnapshot, probesLoading: Bool) -> ScenarioEvaluation {
        let checks: [ScenarioCheckItem] = [
            ScenarioCheckItem(
                title: "MacGPS 状态",
                value: s.macGPS.map { "\($0.displayLabel)（\($0.path)）" } ?? "未检测到安装",
                status: s.macGPS != nil ? .pass : .info,
                hint: nil
            ),
            ScenarioCheckItem(
                title: "countryd 锁定状态（升级系统前必查）",
                value: s.countrydLocked ? "已锁定 (uchg) · 系统大版本更新前建议先恢复" : "未锁定（可放心系统升级）",
                status: s.countrydLocked ? .warning : .pass,
                hint: s.countrydLocked ? "准备升级 macOS 大版本前，先在 MacGPS 点一次「恢复定位」自动解锁并还原备份。" : nil
            ),
            ScenarioCheckItem(
                title: "RegionSpoof.kext 状态",
                value: s.hasRegionSpoofKext ? "已安装（卸载运行 sudo ./install.sh uninstall）" : "未安装",
                status: .info,
                hint: nil
            ),
        ]
        let steps: [ScenarioStep] = [
            ScenarioStep(
                id: "dev.step1",
                number: 1,
                title: "开发调试与多地区验收（精准大陆多边形纠偏）",
                doneSummary: s.macGPS?.displayLabel ?? "已就绪",
                blockerReason: s.macGPS == nil ? "尚未安装 MacGPS，点击下方按钮下载" : nil,
                instructions: [
                    "MacGPS 内置中国大陆 / 港澳台精准多边形边界，深圳/珠海自动 GCJ-02 纠偏，港澳台与海外零误偏",
                    "支持解析高德 / Apple / Google 分享链接，并可收藏常用坐标随时切换"
                ],
                statusChecks: [checks[0]],
                completed: s.macGPS != nil,
                primaryAction: .openMacGPS(preset: nil, label: s.macGPS != nil ? "打开 MacGPS" : "下载 MacGPS"),
                secondaryActions: [],
                relatedProxySection: false
            ),
            ScenarioStep(
                id: "dev.step2",
                number: 2,
                title: "系统升级前一键安全回退",
                doneSummary: "countryd 未锁定，可安心升级",
                blockerReason: s.countrydLocked ? "当前 countryd 已锁定（uchg），升级 macOS 大版本前请先恢复" : nil,
                instructions: [
                    "在 MacGPS 点「恢复定位」→ 自动还原 locationd、解锁 countryd、恢复 AppleLocale 并清缓存 → 重启 Mac",
                    "若装过 enableMacosAI，卸载执行 sudo ./install.sh uninstall 后在恢复模式重新开启 SIP"
                ],
                statusChecks: [checks[1], checks[2]],
                completed: !s.countrydLocked,
                primaryAction: .openMacGPS(preset: nil, label: "打开 MacGPS 恢复定位"),
                secondaryActions: [
                    .copyCommand(
                        label: "复制只读体检命令",
                        command: "ioreg -ard1 -c IOPlatformExpertDevice | plutil -p - | grep region-info; csrutil status; ls -lO /private/var/db/com.apple.countryd/countryCodeCache.plist; curl -sS --max-time 6 https://gspe1-ssl.ls.apple.com/pep/gcc; echo",
                        toast: "已复制终端只读体检命令"
                    ),
                    .copyAIPrompt(label: "复制全栈 AI 排障提示词", scenario: .devAndSafety),
                ],
                relatedProxySection: false
            ),
        ]
        return ScenarioEvaluation(
            scenario: .devAndSafety,
            readiness: .infoOnly,
            summary: "汇总 MacGPS 调试、系统大版本升级前一键回退及只读排查命令。",
            checks: checks,
            steps: steps,
            pitfalls: [
                "严禁手动删除 /var/db/mac-location-preferences-probe/——那是 MacGPS 还原原始配置的唯一备份。",
                "验证模拟定位以本机苹果「地图」蓝点为准；iPhone 查找显示「在你身边 (With You)」是蓝牙近场感应，并非失效。",
            ]
        )
    }
}

// MARK: - Sanitized Report & AI Agent Troubleshooting Prompt

enum CompanionPromptGenerator {
    static func diagnosticReport(snapshot s: SystemEnvironmentSnapshot, appVersion: String) -> String {
        let p = s.probes
        let comb = s.countrydCombined.isEmpty ? "none" : s.countrydCombined.joined(separator: ",")
        let wifi = s.countrydWiFi.isEmpty ? "none" : s.countrydWiFi.joined(separator: ",")
        let geoip = s.countrydGeoIP.isEmpty ? "none" : s.countrydGeoIP.joined(separator: ",")
        let directNote = p.pepGccDirect.map { " | Direct=\($0)" } ?? ""
        let mitmText = p.appleMITMDetected ? "detected(\(p.appleTLSIssuer ?? "custom"))" : "clean(customCAs=\(p.customTrustedCACount))"
        let eligLine = CompanionParsers.classifyEligibilitySummary(s.eligibility)
        let linwoodVal = s.eligibility.effectiveLinwoodAvailability.map(String.init) ?? "unknown"
        let setter = s.eligibility.countryLocationSetter ?? "unknown"
        let storeCC = s.eligibility.effectiveAppStoreRegion ?? "unknown"
        let iCloudCC = s.eligibility.effectiveICloudRegion ?? "unknown"
        let cleanReport = ProxyCleanlinessEvaluator.evaluate(probes: p)
        let isCNExit = (p.pepGcc == "CN") || (p.cleanliness.countryCode == "CN")
        let cleanSummary: String = {
            if let sc = cleanReport.purityScore {
                let fraudPart = p.cleanliness.fraudScore.map { " | FraudScore=\($0)" } ?? ""
                let asnPart = (!isCNExit ? p.cleanliness.asn.map { " | ASN=AS\($0)" } : nil) ?? ""
                let srcPart = p.cleanliness.sourceName.map { " | Source=\($0)" } ?? ""
                return "\(sc)/100 (\(cleanReport.grade.label))\(fraudPart) | Type=\(p.cleanliness.ipTypeLabel) | Origin=\(p.cleanliness.ipOriginLabel) | Exit=\(p.cleanliness.countryCode ?? "?")(Apple=\(p.pepGcc ?? "?"), CF=\(p.cleanliness.cloudflareLoc ?? "?"))\(asnPart)\(srcPart)"
            }
            return cleanReport.grade.label
        }()
        let cdnSummary = "\(p.appleCDN.status.reportCode) | ActiveUAFDownloads=\(s.appleCDNSpeedup.activeUAFDownloadCount) | TempSpeedup=\(s.appleCDNSpeedup.hostsSpeedupActive)"
        let betaTag = s.isBetaOS ? " | Beta=yes" : ""
        return """
        Mac外区伴侣（MacOverseas \(appVersion)）脱敏体检报告（不含个人坐标、IP、密码或订阅链接）
        - Hardware: \(s.hardwareModel) | \(s.architecture) | \(s.regionClass.displayLabel)
        - macOS: \(s.osVersionString)\(betaTag)
        - SIP: \(s.sip.rawSummary) | kextSigningDisabled=\(s.sip.kextSigningDisabled) | RegionSpoof.kext=\(s.hasRegionSpoofKext) | AMFI_Bypass=\(s.amfiBypassDetected)
        - MacGPS: \(s.macGPS?.displayLabel ?? "not_detected") | DeepLink=\(s.macGPS?.supportsDeepLink == true ? "yes" : "no")
        - Language & Locale: PrimaryLanguage=\(s.primaryLanguage) | AppleLocale=\(s.localeIdentifier) (region=\(s.systemRegionCode))
        - Account Regions (eligibility_inputs): AppStore=\(storeCC) | iCloud=\(iCloudCC) | LocationSetter=\(setter) | linwoodAvailability=\(linwoodVal)
        - Eligibility: \(eligLine)
        - Proxy: \(p.proxyMode.label) | Client=\(s.detectedProxyAppName ?? "unknown") | Fake-IP=\(p.fakeIPDetected ? "yes" : "no") | IPv6Leak=\(p.ipv6BypassRisk) | MITM=\(mitmText)
        - Proxy Cleanliness: \(cleanSummary)
        - Apple Model CDN (updates.cdn-apple.com): \(cdnSummary)
        - Apple pep/gcc: \(p.pepGcc ?? "unavailable")\(directNote)
        - Probes: IntlMaps=\(p.mapsTile.reportCode) | Siri=\(p.siri.reportCode) | PCC=\(p.pccRelay.reportCode) | ChatGPT=\(p.chatgpt.reportCode) | PrivateRelay=\(p.privateRelay.reportCode)
        - countryd: present=\(s.countrydPresent), locked=\(s.countrydLocked), combined=\(comb), wifi=\(wifi), geoIP=\(geoip)
        - GeoServices: tileGroup=\(s.tileGroupStatus.label), DirectStore=\(s.geoServicesCountryCode ?? "cleared")
        """
    }

    static func proxyCleanlinessReport(snapshot s: SystemEnvironmentSnapshot, appVersion: String) -> String {
        let p = s.probes
        let c = p.cleanliness
        let eval = ProxyCleanlinessEvaluator.evaluate(probes: p)
        let metricLines = eval.metrics.map { "- \($0.title)：\($0.value)" }.joined(separator: "\n")
        let cdnLine = "- Apple 模型下载 CDN（updates.cdn-apple.com）：\(p.appleCDN.status.shortText)\(s.appleCDNSpeedup.hostsSpeedupActive ? "（本机临时提速生效中）" : "")"
        let issueLines = eval.issues.isEmpty
            ? "- 未发现明显风控或泄漏问题"
            : eval.issues.map { "- \($0)" }.joined(separator: "\n")
        return """
        Mac外区伴侣（MacOverseas \(appVersion)）网络纯净度脱敏体检报告（不含完整 IP、坐标或订阅链接）
        - 综合结论：\(eval.headline)
        - 出口概览：\(eval.subtitle)（数据来源：\(c.sourceName ?? "基础探针")）
        \(metricLines)
        \(cdnLine)

        检测到的关注项：
        \(issueLines)

        建议：
        \(eval.advice)
        """
    }

    static func aiCleanlinessOptimizePrompt(snapshot s: SystemEnvironmentSnapshot, appVersion: String) -> String {
        let cleanText = proxyCleanlinessReport(snapshot: s, appVersion: appVersion)
        let clientHint = s.detectedProxyAppName ?? "请帮我识别本机代理软件（Clash Verge / FlClash / Surge / Shadowrocket / 软路由）"
        let cdnSlowExtra = s.probes.appleCDN.status.isSlowProxied
            ? "\n4. **Apple 模型下载 CDN 防卡 13%（高优）**：本机实测 `updates.cdn-apple.com` 当前为「\(s.probes.appleCDN.status.shortText)」，请务必在代理规则最顶部置顶 `DOMAIN-SUFFIX,cdn-apple.com,DIRECT`，并在 Mihomo `dns.fake-ip-filter` 追加 `+.cdn-apple.com`（只让静态下载 CDN 直连国内满速，Apple 智能资格、Siri、PCC 与 ChatGPT 仍保持走海外代理）。"
            : ""
        return """
        我刚用「Mac外区伴侣」测了当前网络出口的纯净度，想请你帮我排查并优化代理规则或线路选择，让 Apple 智能 / ChatGPT / Apple News / 外区服务更稳、更纯净（少弹人机验证、防送中、防 IPv6 泄漏）。

        ## 1. 当前网络纯净度脱敏体检（不含完整 IP 与订阅链接）
        \(cleanText)

        ## 2. 本机代理环境
        - 识别到的客户端：\(clientHint)
        - 代理模式：\(s.probes.proxyMode.label) | Fake-IP=\(s.probes.fakeIPDetected ? "yes" : "no") | IPv6Leak=\(s.probes.ipv6BypassRisk) | Apple MITM=\(s.probes.appleMITMDetected)
        - Apple 模型下载 CDN：\(s.probes.appleCDN.status.shortText)

        ## 3. 请帮我做这几件事
        1. 先用只读方式核查我当前代理配置与策略组（改任何配置前必须先备份并征得我同意）；
        2. 针对上面的问题（例如：出口送中/漂移、OpenAI 不支持香港出口、仅开系统代理未开 TUN、IPv6 泄漏、旧版 wloc Apple MITM 残留等）给出最直接的修复或帮我改好分流规则；
        3. 如果只是节点本身机房风控分高（fraudScore 高 / 广播 IP / 套 WARP），请用大白话告诉我换哪类节点（美/日/新低风险原生或家宽节点）以及如何单独把 AI 策略组分流到最干净的节点。\(cdnSlowExtra)
        """
    }

    static func aiTroubleshootingPrompt(
        snapshot s: SystemEnvironmentSnapshot,
        focusScenario: ScenarioID,
        appVersion: String
    ) -> String {
        let report = diagnosticReport(snapshot: s, appVersion: appVersion)
        let eval = ScenarioEvaluator.evaluate(focusScenario, snapshot: s, probesLoading: false)
        let pendingSteps = eval.steps
            .filter { $0.completed != true }
            .map { step in
                let reason = step.blockerReason ?? "待确认"
                return "- 第 \(step.number) 步（\(step.title)）：\(reason)"
            }
        let issuesText = pendingSteps.isEmpty ? "- 当前自动体检未发现明显红灯，可能卡在代理分流细节、账号地区或服务端状态。" : pendingSteps.joined(separator: "\n")

        return """
        我正在这台 Mac 上使用「Mac外区伴侣（MacOverseas \(appVersion)）」配合 MacGPS 解锁海外设备功能，当前想解决的场景是：**\(focusScenario.title)**（\(focusScenario.subtitle)）。请你作为运行在我这台 Mac 上的 AI 排障专家，先通过只读命令核查真实环境，再帮我定位根因并给出/执行安全修复方案。

        ## 1. 当前未完成步骤
        \(issuesText)

        ## 2. 本机实时脱敏体检报告（不含精确经纬度、IP、密码或订阅链接）
        \(report)

        ## 3. 请按以下安全步骤排查
        1. **先执行只读检查**（先核查再动配置）：
           - `curl -sS --max-time 6 https://gspe1-ssl.ls.apple.com/pep/gcc`
           - `scutil --proxy && scutil <<< "show State:/Network/Global/IPv4"`
           - `ls -lO /private/var/db/com.apple.countryd/countryCodeCache.plist`
           - `nvram boot-args 2>/dev/null || true`
           - 检查本机运行的代理客户端（Clash Verge / Mihomo / Surge / Shadowrocket / Stash 等）真实规则：
             - 是否开启 TUN/增强模式与节点 UDP 转发（**Surge 用户只开增强模式，关闭「设为系统代理」**）；
             - 是否彻底关闭了旧版 `wloc` 教程残留的对 Apple 域名的 HTTPS MITM 解密；
             - 是否将 `*.ls.apple.com`、`guzzoni.apple.com`、`smoot.apple.com`、`apple-relay.*`、`cp4.cloudflare.com`、`mask.icloud.com`、`openai.com`、`chatgpt.com`、`oaiusercontent.com` 及 `assistantd`/`Siri`/`SiriPreferenceExtension`/`BlackPowderInferenceExtension`/`generativeexperiencesd` 进程放在所有 Apple 直连与 `GEOIP,CN` 之前；
             - 若在 Mihomo 使用 `fake-ip-filter`，请用 `+.` 前缀（如 `'+.apple-relay.cloudflare.com'`），勿用无效的 `'*.apple-relay.*'`。
           - 若涉及 `eligibilityd`：`GREYMATTER`（Apple 智能核心）与 `AMERICIUM`（新版 LLM Siri）分开判定，注意区分 `HAS_LINWOOD=2`（Apple 服务端灰度门）与本地配置问题。
        2. **安全红线**：
           - 严禁删除 `/var/db/mac-location-preferences-probe/` 下的 MacGPS 原始备份；
           - 修改任何代理配置或执行 `sudo` 前必须先备份并征得我确认；
           - 遇 `32001 / RATE_LIMITED` 切勿连点重试，请停止操作等待冷却。
        3. **请输出**：
           - 用大白话告诉我最可能的 1～2 个根因与具体修复步骤（或经我同意后直接帮我改好代理规则）；
           - 附一段**已脱敏的「发回给工具开发者的环境汇总」**（不含订阅链接、节点域名、密码、坐标或真实 IP）。
        """
    }

    /// Beginner-friendly prompt specifically for asking a local AI Agent to auto-configure Clash / FlClash / Surge rules
    /// so normal users never have to understand YAML, prepend-rules, or proxy group names!
    static func aiProxyAutoConfigPrompt(
        snapshot s: SystemEnvironmentSnapshot,
        focusScenario: ScenarioID,
        appVersion: String
    ) -> String {
        let active: Set<ScenarioID> = focusScenario == .appleIntelligence
            ? [.appleIntelligence, .intlMaps]
            : (focusScenario == .chatgptExtension ? [.chatgptExtension, .appleIntelligence] : [focusScenario])
        let matched = SharedRuleCatalog.sections.filter { !$0.scenarios.isDisjoint(with: active) }
        let directDomains = matched.flatMap { sec in
            sec.rules.filter { $0.policy == "DIRECT" }.map { "  - \($0.type),\($0.value),DIRECT" }
        }
        let proxyDomains = matched.flatMap { sec in
            sec.rules.filter { $0.policy == nil }.map { "  - \($0.type),\($0.value),<我的海外分组>" }
        }
        let domainList = (directDomains + proxyDomains).joined(separator: "\n")
        let directNote = directDomains.isEmpty ? "" : "\n   - 注意：`DOMAIN-SUFFIX,cdn-apple.com,DIRECT` 必须保持 `DIRECT` 直连国内满速下载大模型（防 Apple 智能卡 13%），并在 Clash/Mihomo `dns.fake-ip-filter` 追加 `'+.cdn-apple.com'`；千万不要把 `cdn-apple.com` 走海外代理！"
        let needsProcs = active.contains(.appleIntelligence) || active.contains(.chatgptExtension)
        let procBlock = needsProcs
            ? "\n- 还需要走海外代理的系统进程：\n" + SharedRuleCatalog.aiProcesses.map { "  - PROCESS-NAME,\($0),<我的海外分组>" }.joined(separator: "\n")
            : ""
        let clientHint = s.detectedProxyAppName ?? "未自动识别（请帮我检查 Clash Verge / FlClash / Mihomo Party / Surge / Shadowrocket / Stash 等）"

        return """
        我不懂怎么手动改代理软件的规则配置（看不懂 Clash 覆写 / YAML / 策略组这些术语），请你帮我直接在这台 Mac 上把「**\(focusScenario.title)**」所需的代理分流配好！

        ## 当前本机网络状态（由 Mac外区伴侣 \(appVersion) 只读采集，已脱敏）
        - 识别到的代理客户端：\(clientHint)
        - 当前代理模式：\(s.probes.proxyMode.label)
        - Apple 出口（pep/gcc）：\(s.probes.pepGcc ?? "检测失败")
        - Apple 模型下载 CDN（updates.cdn-apple.com）：\(s.probes.appleCDN.status.shortText)
        - Apple MITM 检测：\(s.probes.appleMITMDetected ? "检出拦截（\(s.probes.appleTLSIssuer ?? "自定义证书")）" : "未检出")
        - 探针状态：地图=\(s.probes.mapsTile.shortText) | Siri=\(s.probes.siri.shortText) | PCC=\(s.probes.pccRelay.shortText) | ChatGPT=\(s.probes.chatgpt.shortText)

        ## 请你按下面 4 步帮我安全搞定（不用让我自己写代码）
        1. **先只读查找我电脑上正在运行的代理软件与真实配置文件**：
           - 找出我真实在用的**海外代理分组名称**（比如「节点选择」「美国节点」「PROXY」等，千万别硬写一个不存在的分组名导致报错）；
           - 检查是否已打开 **TUN / 增强模式**（如果是 Surge，提醒我只开增强模式、关闭「设为系统代理」）；
           - 检查有没有旧版 `wloc` 残留的对 Apple 域名的 HTTPS MITM 解密，有的话帮我关掉。
        2. **修改前必须先备份原配置文件**，并用一句话告诉我你打算改哪个文件、加什么规则，等我点头再写。
        3. **需要置顶到所有 Apple-CN / DIRECT / 17.0.0.0/8 / GEOIP,CN 之前的规则**（把 `<我的海外分组>` 换成第 1 步查到的真实分组名；标 `DIRECT` 的静态 CDN 规则保持 `DIRECT`）：
        \(domainList)\(procBlock)\(directNote)
           - 如果是 Clash / Mihomo 且开了 fake-ip 导致 Siri/PCC 超时或模型下载慢，可在 `dns.fake-ip-filter` 追加 `+.cdn-apple.com`、`+.apple-relay.cloudflare.com`、`+.apple-relay.fastly-edge.com`、`+.apple-relay.apple.com`、`+.mask.icloud.com`、`cp4.cloudflare.com`、`guzzoni.apple.com`（注意 Mihomo 用 `+.` 前缀，不要用 `*.apple-relay.*`）。
        4. **改完后帮我重新验证**：运行 `curl -sS --max-time 6 https://gspe1-ssl.ls.apple.com/pep/gcc` 等只读检查，告诉我结果，并教我下一步怎么回「Mac外区伴侣」点重新检测。
        """
    }

    /// One-click "Hand the ENTIRE remaining workflow to my computer's AI Agent" prompt!
    /// Explicitly lists completed steps (skip!) and remaining steps (with live causes), separates AI-executable
    /// vs human-only actions, and enforces strict backup & confirmation guardrails.
    static func aiDoItAllPrompt(
        snapshot s: SystemEnvironmentSnapshot,
        focusScenario: ScenarioID,
        manualDoneIDs: Set<String> = [],
        appVersion: String
    ) -> String {
        let eval = ScenarioEvaluator.evaluate(focusScenario, snapshot: s, probesLoading: false)
        let doneSteps = eval.steps.filter { $0.isEffectivelyDone(manualDoneIDs: manualDoneIDs) }
        let todoSteps = eval.steps.filter { !$0.isEffectivelyDone(manualDoneIDs: manualDoneIDs) }

        let doneBlock: String = doneSteps.isEmpty
            ? "- 暂无已完成步骤"
            : doneSteps.map { "- 第 \($0.number) 步（\($0.title)）：已完成（\($0.doneSummary)），**请跳过不要重复折腾**" }.joined(separator: "\n")

        let todoBlock: String = todoSteps.isEmpty
            ? "- 所有自动检测项均已通过！如果实际使用仍异常，请直接帮我排查代理分流、账号地区或服务端限流问题。"
            : todoSteps.map { step in
                let reason = step.blockerReason ?? "待确认完成"
                let how = step.instructions.joined(separator: "；")
                return "- 第 \(step.number) 步 · \(step.title)\n  - 当前卡点：\(reason)\n  - 目标做法：\(how)"
            }.joined(separator: "\n")

        let activeRuleScenarios: Set<ScenarioID> = focusScenario == .appleIntelligence
            ? [.appleIntelligence, .intlMaps]
            : (focusScenario == .chatgptExtension ? [.chatgptExtension, .appleIntelligence] : [focusScenario])
        let matchedSections = SharedRuleCatalog.sections.filter { !$0.scenarios.isDisjoint(with: activeRuleScenarios) }
        let neededProxyDomains = matchedSections.flatMap { sec in
            sec.rules.filter { $0.policy == nil }.map { "\($0.type),\($0.value)" }
        }
        let neededDirectDomains = matchedSections.flatMap { sec in
            sec.rules.filter { $0.policy == "DIRECT" }.map { "\($0.type),\($0.value),DIRECT" }
        }
        let directRuleClause = neededDirectDomains.isEmpty
            ? ""
            : "；同时将静态模型下载 CDN（\(neededDirectDomains.joined(separator: "、"))）置顶设为 **DIRECT 直连国内满速**（Mihomo `fake-ip-filter` 加 `+.cdn-apple.com`），不要把 `cdn-apple.com` 走代理以防 Apple 智能下载卡 13%"
        let needsProcs = activeRuleScenarios.contains(.appleIntelligence) || activeRuleScenarios.contains(.chatgptExtension)
        let builtInHint: String = {
            var parts = ["Mac外区伴侣已内置定位/国家码引擎（与 MacGPS 备份互通，无需额外下载）及国行 enableMacosAI 解锁（Apache-2.0）"]
            if let gps = s.macGPS {
                if gps.supportsDeepLink {
                    parts.append("本机亦装有 \(gps.displayLabel)（如需自由选点可 `open \"macgps://select?preset=apple-park&intent=prefill&source=mac-overseas\"` 预填坐标）")
                } else {
                    parts.append("本机亦装有 \(gps.displayLabel)")
                }
            }
            return parts.joined(separator: "；")
        }()

        let report = diagnosticReport(snapshot: s, appVersion: appVersion)
        let sipNote = focusScenario.sipRequirementLabel

        return """
        我想在这台 Mac 上把「**\(focusScenario.title)**」（\(focusScenario.subtitle)）整个流程一次搞定，但我不想自己研究各种术语和配置。请你作为运行在我这台 Mac 上的 AI 助手，**全程接管并一步步带我把剩下的步骤全部做完**！

        ## 1. 当前进度（由 Mac外区伴侣 \(appVersion) 实时只读检测）
        - SIP 要求：**\(sipNote)**（不需要关 SIP 的场景千万别让我去关 SIP！）
        - 工具内置能力：\(builtInHint)

        ### 已完成（请直接跳过，不要重复修改）
        \(doneBlock)

        ### 剩下还没完成的步骤（请你按顺序一项项帮我搞定）
        \(todoBlock)

        ## 2. 本机完整脱敏现状（不含坐标、IP、密码或订阅链接）
        \(report)

        ## 3. 请这样帮我完成（零门槛交互模式）
        1. **能你直接代劳的，你来做（改前先征求我同意并备份）**：
           - 先跑只读命令核实真实现状（如 `curl -sS --max-time 6 https://gspe1-ssl.ls.apple.com/pep/gcc`、`scutil --proxy`、`ls -lO /private/var/db/com.apple.countryd/countryCodeCache.plist`）；
           - 涉及代理规则：自己查我电脑上的 Clash Verge / FlClash / Mihomo Party / Surge / Shadowrocket 真实配置文件和真实的节点分组名，**先备份原文件**，经我同意后直接把需要走海外代理的域名（\(neededProxyDomains.joined(separator: "、"))\(needsProcs ? " 及 assistantd/Siri/SiriPreferenceExtension 等 AI 进程" : "")）置顶\(directRuleClause)，并确认已开启 TUN/增强模式（Surge 只开增强模式、关闭系统代理）、关闭旧版 `wloc` 残留的 Apple MITM；若 Clash 开 fake-ip 需加 `fake-ip-filter`，请用 `+.` 前缀；
           - 涉及系统设置或 MacGPS：可以直接帮我 `open` 打开对应设置面板或预填好 MacGPS 坐标，然后用一句大白话告诉我点哪个按钮。
        2. **必须我本人点的（如输入管理员密码、登录外区 Apple ID、进恢复模式、重启 Mac）**：
           - 请用最简短的 1、2、3 步大白话告诉我点哪里，等我回复「好了」再继续下一步！
        3. **安全红线**：
           - 严禁删除 `/var/db/mac-location-preferences-probe/` 下的 MacGPS 原始备份；
           - 任何修改配置或 `sudo` 操作前，必须先备份并向我确认；
           - 如遇 Siri / PCC 报 `32001 / RATE_LIMITED` 限流，务必让我停手等待冷却，不要反复重试；
           - 全部完成后，帮我跑一遍只读验收，并提醒我切回「Mac外区伴侣」点刷新确认全部变绿！
        """
    }
}
