import Foundation

enum AppLanguage: String, CaseIterable, Equatable {
    case zhHans = "zh-Hans"
    case ja = "ja"

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .ja: return "日本語"
        }
    }
}

enum AppLanguagePreference: String, CaseIterable, Equatable {
    case system = "system"
    case zhHans = "zh-Hans"
    case ja = "ja"

    func menuTitle(current: AppLanguage) -> String {
        switch self {
        case .system:
            return current == .ja ? "システム言語に従う" : "跟随系统语言"
        case .zhHans:
            return "简体中文"
        case .ja:
            return "日本語"
        }
    }
}

enum AppLanguageManager {
    static let defaultsKey = "appLanguagePreferenceV1"
    private static let lock = NSLock()
    private static var _override: AppLanguage?
    private static var _cached: AppLanguage = resolve(
        preference: loadPreference(from: .standard),
        preferredLanguages: Locale.preferredLanguages
    )

    static var current: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return _override ?? _cached
    }

    static func loadPreference(from defaults: UserDefaults = .standard) -> AppLanguagePreference {
        guard let raw = defaults.string(forKey: defaultsKey),
              let pref = AppLanguagePreference(rawValue: raw) else {
            return .system
        }
        return pref
    }

    static func resolve(preference: AppLanguagePreference, preferredLanguages: [String]) -> AppLanguage {
        switch preference {
        case .zhHans:
            return .zhHans
        case .ja:
            return .ja
        case .system:
            if let first = preferredLanguages.first?.lowercased(), first.hasPrefix("ja") {
                return .ja
            }
            return .zhHans
        }
    }

    @discardableResult
    static func apply(
        preference: AppLanguagePreference,
        defaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        if preference == .system {
            defaults.removeObject(forKey: defaultsKey)
        } else {
            defaults.set(preference.rawValue, forKey: defaultsKey)
        }
        let resolved = resolve(preference: preference, preferredLanguages: preferredLanguages)
        lock.lock()
        _cached = resolved
        lock.unlock()
        return resolved
    }

    @discardableResult
    static func syncFromDefaults(
        _ defaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        let resolved = resolve(preference: loadPreference(from: defaults), preferredLanguages: preferredLanguages)
        lock.lock()
        _cached = resolved
        lock.unlock()
        return resolved
    }

    /// Scoped override for deterministic multi-language unit tests.
    static func withLanguage<T>(_ language: AppLanguage, _ body: () throws -> T) rethrows -> T {
        lock.lock()
        let previous = _override
        _override = language
        lock.unlock()
        defer {
            lock.lock()
            _override = previous
            lock.unlock()
        }
        return try body()
    }
}

@inline(__always)
func L(_ zh: @autoclosure () -> String, ja: @autoclosure () -> String) -> String {
    AppLanguageManager.current == .ja ? ja() : zh()
}
