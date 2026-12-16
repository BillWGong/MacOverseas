// Auto-generated from rules.json by Tools/sync-rules.py. Do not edit manually.
import Foundation

struct RuleEntrySpec: Equatable {
    let type: String
    let value: String
    let policy: String?
}

struct RuleSectionSpec: Equatable {
    let id: String
    let title: String
    let scenarios: Set<ScenarioID>
    let rules: [RuleEntrySpec]
}

enum SharedRuleCatalog {
    static let sha256 = "05b42b1b21fefd1e585503ffe535fca857147e390cb1526c13967de1f96e3e37"
    static let sections: [RuleSectionSpec] = [
        RuleSectionSpec(
            id: "apple_cdn_direct",
            title: "Apple 模型 / 系统更新静态 CDN（直连国内满速，防 Apple 智能卡 13%；资格与 Siri/PCC 仍走外区代理）",
            scenarios: [ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "chatgpt_extension")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "cdn-apple.com", policy: "DIRECT"),
            ]
        ),
        RuleSectionSpec(
            id: "apple_geo",
            title: "Apple 地图 / 定位 / 地理配置（去高德标 & 防黑格）",
            scenarios: [ScenarioID(rawValue: "apple_news")!, ScenarioID(rawValue: "intl_maps")!, ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "spotlight_weather")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "ls.apple.com", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "apple_news",
            title: "Apple News & News+",
            scenarios: [ScenarioID(rawValue: "apple_news")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-edge.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-events.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple.news", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "siri_pcc",
            title: "Siri / Spotlight 联网建议 / Apple Intelligence PCC 私有云中继",
            scenarios: [ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "chatgpt_extension")!, ScenarioID(rawValue: "spotlight_weather")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN", value: "guzzoni.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "smoot.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "siri.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "cp4.cloudflare.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.cloudflare.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.fastly-edge.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.mask.apple-dns.net", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "private_relay",
            title: "iCloud Private Relay / OHTTP 隐私中继",
            scenarios: [ScenarioID(rawValue: "private_relay")!, ScenarioID(rawValue: "apple_intelligence")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-h2.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-api.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-api.fe.apple-dns.net", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask.apple-dns.net", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-t.apple-dns.net", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "chatgpt_extension",
            title: "Siri ChatGPT 扩展（OpenAI，需避开香港/大陆节点）",
            scenarios: [ScenarioID(rawValue: "chatgpt_extension")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "openai.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "chatgpt.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "oaiusercontent.com", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "media_suite",
            title: "Apple TV+ / Books / Podcasts / Music",
            scenarios: [ScenarioID(rawValue: "media_suite")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "tv.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "uts-api.itunes.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "books.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "podcasts.apple.com", policy: nil),
            ]
        ),
    ]
    static let aiProcesses: [String] = ["assistantd", "Siri", "SiriPreferenceExtension", "BlackPowderInferenceExtension", "generativeexperiencesd", "modelmanagerd"]
    static let mihomoFakeIPFilter: [String] = ["+.cdn-apple.com", "+.apple-relay.apple.com", "+.apple-relay.cloudflare.com", "+.apple-relay.fastly-edge.com", "+.apple-relay.mask.apple-dns.net", "cp4.cloudflare.com", "+.mask.icloud.com", "guzzoni.apple.com", "+.smoot.apple.com"]
}
