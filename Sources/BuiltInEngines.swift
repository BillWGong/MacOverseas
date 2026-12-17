import CryptoKit
import Foundation

struct BuiltInError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - Built-In Locale Switcher & GeoServices Cache Cleaner (Zero sudo)

enum BuiltInLocaleHelper {
    private static let backupKey = "originalAppleLocaleBackup"
    private static let absentSentinel = "__MACOVERSEAS_LOCALE_ABSENT__"

    static func targetLocale(currentLocale: String, targetRegion: String) -> String {
        let region = targetRegion.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard region.count == 2 else { return currentLocale }
        let base = currentLocale.split(separator: "@", maxSplits: 1).first.map(String.init) ?? currentLocale
        let suffix = currentLocale.contains("@") ? "@" + (currentLocale.split(separator: "@", maxSplits: 1).last.map(String.init) ?? "") : ""
        // Preserve script subtags like "zh_Hans_CN" -> "zh_Hans_US" and "zh-Hans_CN" -> "zh-Hans_US"
        // by stripping only the trailing region subtag after the last "_" (2 ASCII letters or 3 digits).
        let langPart: String
        if let lastUnderscore = base.lastIndex(of: "_") {
            let prefix = String(base[..<lastUnderscore])
            let tail = String(base[base.index(after: lastUnderscore)...])
            let isRegionTail = (tail.count == 2 && tail.unicodeScalars.allSatisfy { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) })
                || (tail.count == 3 && tail.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 })
            if !prefix.isEmpty && isRegionTail {
                langPart = prefix
            } else {
                langPart = base.isEmpty ? "zh-Hans" : base
            }
        } else {
            langPart = base.isEmpty ? "zh-Hans" : base
        }
        return "\(langPart)_\(region)\(suffix)"
    }

    private static func explicitGlobalAppleLocale() -> String? {
        guard let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLocale"] as? String,
              !global.isEmpty else {
            return nil
        }
        return global
    }

    static func switchRegion(to regionCode: String, defaults: UserDefaults = .standard) -> (previous: String, updated: String) {
        let explicit = explicitGlobalAppleLocale()
        let current = explicit ?? Locale.current.identifier
        if defaults.string(forKey: backupKey)?.isEmpty != false {
            defaults.set(explicit ?? absentSentinel, forKey: backupKey)
        }
        let target = targetLocale(currentLocale: current, targetRegion: regionCode)
        CFPreferencesSetValue("AppleLocale" as CFString, target as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (current, target)
    }

    @discardableResult
    static func restoreIfBackedUp(defaults: UserDefaults = .standard) -> String? {
        guard let saved = defaults.string(forKey: backupKey), !saved.isEmpty else { return nil }
        if saved == absentSentinel {
            CFPreferencesSetValue("AppleLocale" as CFString, nil, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        } else {
            CFPreferencesSetValue("AppleLocale" as CFString, saved as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        defaults.removeObject(forKey: backupKey)
        return saved == absentSentinel ? "系统默认" : saved
    }

    /// Clears user-level GeoServices caches & restarts Maps/geod (zero sudo).
    static func resetGeoServicesCaches() {
        for procName in ["Maps", "geod"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            p.arguments = [procName]
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            try? p.run()
            p.waitUntilExit()
        }
        let fm = FileManager.default
        let cacheDir = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Caches/GeoServices")
        if let entries = try? fm.contentsOfDirectory(atPath: cacheDir) {
            for name in entries {
                let full = (cacheDir as NSString).appendingPathComponent(name)
                try? fm.removeItem(atPath: full)
            }
        }
    }
}

// MARK: - Built-In Privileged Location & Country Engine (Shares MacGPS Backup Schema)

enum BuiltInLocationPreset: String, Equatable {
    case applePark = "apple-park"
    case sanFrancisco = "san-francisco"
    case tokyo = "tokyo"
    case london = "london"

    var coordinates: (lat: Double, lon: Double) {
        switch self {
        case .applePark: return (37.335556, -122.009167)
        case .sanFrancisco: return (37.774929, -122.419416)
        case .tokyo: return (35.681236, 139.767125)
        case .london: return (51.507351, -0.127758)
        }
    }

    var countryCode: String {
        switch self {
        case .applePark, .sanFrancisco: return "US"
        case .tokyo: return "JP"
        case .london: return "GB"
        }
    }

    var displayName: String {
        switch self {
        case .applePark: return "美国 · Apple Park"
        case .sanFrancisco: return "美国 · 旧金山"
        case .tokyo: return "日本 · 东京"
        case .london: return "英国 · 伦敦"
        }
    }
}

enum BuiltInLocationOutcome: Equatable {
    case applied(detail: String)
    case restored(detail: String)
    case partialWarning(title: String, detail: String)
    case cancelled
    case failed(String)
}

enum BuiltInLocationRunner {
    private static let stageAndRun = #"""
    set -eu
    umask 077
    source=$1; hash=$2; length=$3; parent=$4; shift 4
    dir=$(/usr/bin/mktemp -d "$parent/MacLocation.XXXXXXXX")
    target="$dir/helper"
    trap '/bin/rm -f "$target"; /bin/rmdir "$dir"' EXIT
    /usr/bin/head -c "$((length + 1))" "$source" > "$target"
    actual=$(/usr/bin/shasum -a 256 < "$target")
    if [ "${actual%% *}" != "$hash" ]; then
      echo '内置定位组件完整性校验失败；未执行任何修改。' >&2
      exit 1
    fi
    /bin/chmod 500 "$target"
    if ! /usr/bin/codesign --verify --strict --all-architectures "$target"; then
      echo '内置定位组件签名无效；未执行任何修改。' >&2
      exit 1
    fi
    "$target" "$@"
    """#

    static let authorizationScript = #"""
    on run argv
        set promptText to item 1 of argv
        set cmd to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/var/root LC_ALL=C /bin/sh -c"
        repeat with i from 2 to count of argv
            set cmd to cmd & " " & quoted form of (item i of argv)
        end repeat
        return do shell script cmd with prompt promptText with administrator privileges
    end run
    """#

    static func cleanOSAScriptError(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: #"^\d+:\d+:\s*execution error:\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        if let range = text.range(of: #"\s*\(-?\d+\)$"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isUserCancelled(_ raw: String) -> Bool {
        raw.contains("-128") || raw.localizedCaseInsensitiveContains("User canceled") || raw.contains("用户已取消")
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func parseApplyOutput(
        _ output: String,
        preset: BuiltInLocationPreset,
        localeNote: String
    ) -> BuiltInLocationOutcome {
        let tokens = output
            .split(separator: "|")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let ccErr = tokens.first(where: { $0.hasPrefix("country_error:") }) {
            let errText = String(ccErr.dropFirst("country_error:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return .partialWarning(
                title: "定位已写入，但国家码锁定失败",
                detail: "已定位至\(preset.displayName)\(localeNote)，但 countryd 国家码未能锁定：\(errText)。"
            )
        }
        if tokens.contains(where: { $0.hasPrefix("country_applied:") }) {
            return .applied(detail: "已定位至\(preset.displayName)并已锁定国家码 \(preset.countryCode)\(localeNote)。请重启 Mac 生效！")
        }
        if tokens.contains("country_skipped_missing") {
            return .partialWarning(
                title: "定位已应用（countryd 缓存暂未生成）",
                detail: "已定位至\(preset.displayName)\(localeNote)；系统尚未生成 countryCodeCache.plist，重启后如仍受国内 Wi-Fi 干扰请再点一次锁定。"
            )
        }
        return .applied(detail: "已定位至\(preset.displayName)\(localeNote)。请重启 Mac 生效！")
    }

    static func parseRestoreOutput(_ output: String, localeNote: String) -> BuiltInLocationOutcome {
        let tokens = output
            .split(separator: "|")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        let locErr = tokens.first(where: { $0.hasPrefix("location_error:") })
            .map { String($0.dropFirst("location_error:".count)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let ccErr = tokens.first(where: { $0.hasPrefix("country_error:") })
            .map { String($0.dropFirst("country_error:".count)).trimmingCharacters(in: .whitespacesAndNewlines) }
        let ccRestored = tokens.contains("country_restored")
        let locRestored = tokens.contains("restored")
        let locNothing = tokens.contains("nothing")

        if let locErr {
            let suffix = ccRestored ? "国家码锁定已解除，但系统定位未能还原：\(locErr)" : "系统定位未能还原：\(locErr)"
            return .partialWarning(title: "部分恢复失败（请勿直接升级系统）", detail: suffix)
        }
        if let ccErr {
            let prefix = locRestored ? "模拟定位已还原\(localeNote)，但" : "未能解除"
            return .partialWarning(
                title: "国家码解锁失败（升级系统前请处理）",
                detail: "\(prefix) countryd 国家码恢复失败：\(ccErr)"
            )
        }
        if locNothing && !ccRestored && localeNote.isEmpty {
            return .restored(detail: "未检测到本工具写入的模拟定位或国家码锁定备份，无需还原（如曾由其他工具锁定，请用原工具恢复）。")
        }
        return .restored(detail: "已还原定位配置与国家码锁定\(localeNote)并清理地图缓存。重启 Mac 后完全恢复默认。")
    }

    static func apply(preset: BuiltInLocationPreset, switchRegionToUS: Bool, defaults: UserDefaults = .standard) -> BuiltInLocationOutcome {
        do {
            let (lat, lon) = preset.coordinates
            let (code, output) = try executeHelper(args: ["apply", String(lat), String(lon), "--country", preset.countryCode])
            if code != 0 {
                if isUserCancelled(output) { return .cancelled }
                return .failed(cleanOSAScriptError(output))
            }
            BuiltInLocaleHelper.resetGeoServicesCaches()
            var localeNote = ""
            if switchRegionToUS {
                let res = BuiltInLocaleHelper.switchRegion(to: "US", defaults: defaults)
                localeNote = "，系统地区已切换为 \(res.updated)（保留中文界面）"
            }
            return parseApplyOutput(output, preset: preset, localeNote: localeNote)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func restore(defaults: UserDefaults = .standard) -> BuiltInLocationOutcome {
        do {
            let (code, output) = try executeHelper(args: ["restore"])
            if code != 0 {
                if isUserCancelled(output) { return .cancelled }
                return .failed(cleanOSAScriptError(output))
            }
            let hasLocationError = output.contains("location_error:")
            let restoredLocale = hasLocationError ? nil : BuiltInLocaleHelper.restoreIfBackedUp(defaults: defaults)
            BuiltInLocaleHelper.resetGeoServicesCaches()
            let localeNote = restoredLocale.map { "，系统地区已还原（\($0)）" } ?? ""
            return parseRestoreOutput(output, localeNote: localeNote)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func executeHelper(args: [String]) throws -> (Int32, String) {
        let helperURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MacLocationHelper")
        guard let handle = try? FileHandle(forReadingFrom: helperURL) else {
            throw BuiltInError("应用缺少内置定位组件，请重新获取完整应用。")
        }
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: expectedLocationHelperSize + 1) ?? Data()
        guard bytes.count == expectedLocationHelperSize,
              sha256Hex(of: bytes) == expectedLocationHelperSHA256 else {
            throw BuiltInError("内置定位组件完整性校验失败，未执行任何修改。")
        }
        let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent("MacOverseasLoc-" + UUID().uuidString)
        try bytes.write(to: tempCopy, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: tempCopy) }

        let promptText = (args.first == "restore")
            ? "Mac外区伴侣需要管理员权限以安全还原系统定位与国家码锁定备份。"
            : "Mac外区伴侣需要管理员权限以写入海外定位并锁定国家码缓存（已自动备份原配置）。"
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [
            "-e", authorizationScript, "--", promptText, stageAndRun, "MacOverseasLoc",
            tempCopy.path, expectedLocationHelperSHA256, String(expectedLocationHelperSize), "/private/var/db",
        ] + args
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (proc.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

// MARK: - Built-In RegionSpoof (enableMacosAI, Apache-2.0) Engine

enum RegionSpoofCommand: String, Equatable {
    case install
    case refresh
    case uninstall
    case status
    case pcc

    var scriptArguments: [String] {
        switch self {
        case .install: return []
        case .refresh: return ["refresh"]
        case .uninstall: return ["uninstall"]
        case .status: return ["status"]
        case .pcc: return ["pcc"]
        }
    }
}

enum RegionSpoofOutcome: Equatable {
    case succeeded(summary: String, log: String)
    case needsPrivacyApproval(summary: String, log: String)
    case needsRecoveryMode(summary: String, log: String)
    case needsReboot(summary: String, log: String)
    case cancelled
    case failed(message: String, log: String)
}

enum RegionSpoofParser {
    static func stripANSI(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\u{001B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
    }

    static func classify(command: RegionSpoofCommand, exitCode: Int32, rawOutput: String) -> RegionSpoofOutcome {
        if exitCode != 0 && BuiltInLocationRunner.isUserCancelled(rawOutput) {
            return .cancelled
        }
        let log = stripANSI(rawOutput).trimmingCharacters(in: .whitespacesAndNewlines)

        if command == .uninstall {
            if exitCode == 0 || log.contains("已移除 kext") {
                return .needsReboot(
                    summary: "已卸载国行区码伪装扩展（RegionSpoof）。重启 Mac 后即恢复原厂出厂区码；如需恢复最高系统安全性，可在恢复模式「启动安全性实用工具」切回「完整安全性」并运行 csrutil enable。",
                    log: log
                )
            }
            return .failed(message: BuiltInLocationRunner.cleanOSAScriptError(log), log: log)
        }

        if log.contains("本地启动策略未允许第三方 kext")
            || log.contains("当前 SIP 配置仍强制 kext 签名")
            || log.contains("第三方 kext 未允许")
            || log.contains("auxiliary extensions not allowed")
        {
            return .needsRecoveryMode(
                summary: "系统尚未在恢复模式放行第三方内核扩展，请先按 3 步恢复模式引导设置后再点安装。",
                log: log
            )
        }

        if log.contains("需要你先手动批准一次")
            || log.contains("com.local.RegionSpoof 被阻止")
            || log.contains("重新点一次 [允许")
        {
            return .needsPrivacyApproval(
                summary: "驱动文件已安装！现在请打开「系统设置 → 隐私与安全性」拉到最底部点「允许」，再重启 Mac 即可生效。",
                log: log
            )
        }

        if log.contains("requires a reboot") || log.contains("请【重启一次】") || log.contains("需要重启后才会加载") {
            return .needsReboot(
                summary: "国行区码解锁已就绪！请重启 Mac（首次加载扩展可能自动重启两次），重启后回来点「重新检测」即可。",
                log: log
            )
        }

        if exitCode == 0 && (log.contains("Apple 智能已开启") || log.contains("GREYMATTER=4") || log.contains("region-info = LL/A")) {
            return .succeeded(
                summary: "国行区码伪装（LL/A）已生效！现在可以刷新启动台继续核对后续步骤。",
                log: log
            )
        }

        if exitCode == 0 {
            return .needsReboot(
                summary: "操作已执行完成。若「隐私与安全性」出现允许提示请点允许，并重启 Mac 使驱动生效。",
                log: log
            )
        }

        let cleaned = BuiltInLocationRunner.cleanOSAScriptError(log)
        let firstUseful = cleaned.split(whereSeparator: \.isNewline).last.map(String.init) ?? cleaned
        return .failed(message: firstUseful.isEmpty ? "安装脚本执行失败（退出码 \(exitCode)）" : firstUseful, log: log)
    }
}

enum BuiltInRegionSpoofRunner {
    static let bundledRelativeDir = "Contents/Resources/enableMacosAI"

    private static let stageAndRunScript = #"""
    set -eu
    umask 077
    src_dir=$1; h_install=$2; h_loader=$3; h_plist=$4; h_pcc=$5; h_kext_bin=$6; h_kext_plist=$7; h_kext_res=$8; shift 8
    dir=$(/usr/bin/mktemp -d "/private/var/db/MacOverseasAI.XXXXXXXX")
    trap '/bin/rm -rf "$dir"' EXIT
    /bin/mkdir -p "$dir/RegionSpoof.kext/Contents/MacOS" "$dir/RegionSpoof.kext/Contents/_CodeSignature"

    # Copy ONLY the 7 allowlisted regular files by raw bytes into root-owned 0700 staging
    # (never cp -R from user-writable temp, eliminating symlink / TOCTOU / extra-file races).
    copy_and_verify() {
      rel=$1; expected=$2
      src="$src_dir/$rel"
      dst="$dir/$rel"
      if [ -L "$src" ] || [ ! -f "$src" ]; then
        echo "拒绝非普通文件或符号链接：$rel" >&2
        exit 1
      fi
      /bin/cat "$src" > "$dst"
      if [ -L "$dst" ] || [ ! -f "$dst" ]; then
        echo "暂存目标异常：$rel" >&2
        exit 1
      fi
      actual=$(/usr/bin/shasum -a 256 < "$dst")
      if [ "${actual%% *}" != "$expected" ]; then
        echo "内置 enableMacosAI 文件完整性校验失败：$rel" >&2
        exit 1
      fi
    }

    copy_and_verify "install.sh" "$h_install"
    copy_and_verify "region-kext-load.sh" "$h_loader"
    copy_and_verify "com.local.regionkext.plist" "$h_plist"
    copy_and_verify "pcc-diagnose.sh" "$h_pcc"
    copy_and_verify "RegionSpoof.kext/Contents/MacOS/RegionSpoof" "$h_kext_bin"
    copy_and_verify "RegionSpoof.kext/Contents/Info.plist" "$h_kext_plist"
    copy_and_verify "RegionSpoof.kext/Contents/_CodeSignature/CodeResources" "$h_kext_res"

    # Confirm zero symlinks or unexpected files exist anywhere in staging tree
    if [ -n "$(/usr/bin/find "$dir" \( -type l -o \( ! -type f ! -type d \) \))" ]; then
      echo "暂存目录检测到非法文件类型，已中止。" >&2
      exit 1
    fi
    if [ "$(/usr/bin/find "$dir" -type f | /usr/bin/wc -l | /usr/bin/tr -d ' ')" != "7" ]; then
      echo "暂存目录文件数量与清单不一致，已中止。" >&2
      exit 1
    fi

    /usr/bin/xattr -dr com.apple.quarantine "$dir" 2>/dev/null || true
    /bin/chmod 755 "$dir/install.sh" "$dir/region-kext-load.sh" "$dir/pcc-diagnose.sh"
    /bin/bash "$dir/install.sh" "$@"
    """#

    static func verifyBundledFiles(in baseDir: URL) throws {
        let checks: [(rel: String, expected: String)] = [
            ("install.sh", expectedEnableAIInstallSHSHA256),
            ("region-kext-load.sh", expectedEnableAILoaderSHSHA256),
            ("com.local.regionkext.plist", expectedEnableAIPlistSHA256),
            ("pcc-diagnose.sh", expectedEnableAIPCCSHSHA256),
            ("RegionSpoof.kext/Contents/MacOS/RegionSpoof", expectedEnableAIKextBinSHA256),
            ("RegionSpoof.kext/Contents/Info.plist", expectedEnableAIKextPlistSHA256),
            ("RegionSpoof.kext/Contents/_CodeSignature/CodeResources", expectedEnableAIKextCodeResSHA256),
        ]
        for item in checks {
            let fileURL = baseDir.appendingPathComponent(item.rel)
            let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
            if (attrs?[.type] as? FileAttributeType) == .typeSymbolicLink {
                throw BuiltInError("内置组件检测到非法符号链接（\(item.rel)），已中止操作。")
            }
            guard let data = try? Data(contentsOf: fileURL) else {
                throw BuiltInError("应用缺少内置国行解锁组件（\(item.rel)），请重新获取完整应用。")
            }
            let actual = BuiltInLocationRunner.sha256Hex(of: data)
            guard actual == item.expected else {
                throw BuiltInError("内置国行解锁组件校验不匹配（\(item.rel)），已中止操作以保护系统安全。")
            }
        }
    }

    static func run(_ command: RegionSpoofCommand) -> RegionSpoofOutcome {
        do {
            let bundleDir = Bundle.main.bundleURL.appendingPathComponent(bundledRelativeDir)
            try verifyBundledFiles(in: bundleDir)

            let tempStage = FileManager.default.temporaryDirectory.appendingPathComponent("MacOverseasAI-" + UUID().uuidString)
            try FileManager.default.copyItem(at: bundleDir, to: tempStage)
            defer { try? FileManager.default.removeItem(at: tempStage) }

            let promptText: String
            switch command {
            case .uninstall:
                promptText = "Mac外区伴侣需要管理员权限以卸载国行区码伪装扩展（RegionSpoof）。"
            case .refresh:
                promptText = "Mac外区伴侣需要管理员权限以刷新本机 Apple 智能资格缓存。"
            default:
                promptText = "Mac外区伴侣需要管理员权限以安装并加载内置国行区码解锁组件（RegionSpoof）。"
            }

            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = [
                "-e", BuiltInLocationRunner.authorizationScript, "--", promptText, stageAndRunScript, "MacOverseasAI",
                tempStage.path,
                expectedEnableAIInstallSHSHA256,
                expectedEnableAILoaderSHSHA256,
                expectedEnableAIPlistSHA256,
                expectedEnableAIPCCSHSHA256,
                expectedEnableAIKextBinSHA256,
                expectedEnableAIKextPlistSHA256,
                expectedEnableAIKextCodeResSHA256,
            ] + command.scriptArguments
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let raw = String(decoding: data, as: UTF8.self)
            return RegionSpoofParser.classify(command: command, exitCode: proc.terminationStatus, rawOutput: raw)
        } catch {
            return .failed(message: error.localizedDescription, log: error.localizedDescription)
        }
    }
}

// MARK: - Built-In Legacy Apple Model CDN Speedup Restore Engine

enum AppleCDNSpeedupOutcome: Equatable {
    case restored(detail: String)
    case cancelled
    case failed(String)
}

enum BuiltInAppleCDNSpeedupRunner {
    private static let restoreScript = #"""
    set -eu
    umask 022

    if [ ! -f /etc/hosts ]; then
      echo 'cdn_speedup_nothing'
      exit 0
    fi

    MATCHED=$(/usr/bin/grep -c -E '# (macoverseas|temp)-apple-cdn-speedup' /etc/hosts 2>/dev/null || true)
    if [ "${MATCHED:-0}" -eq 0 ]; then
      echo 'cdn_speedup_nothing'
      exit 0
    fi

    for old_ip in $(/usr/bin/awk '/# (macoverseas|temp)-apple-cdn-speedup/{print $1}' /etc/hosts 2>/dev/null | /usr/bin/sort -u); do
      case "$old_ip" in
        [0-9]*.[0-9]*.[0-9]*.[0-9]*)
          /sbin/route -n delete -host "$old_ip" >/dev/null 2>&1 || true ;;
      esac
    done

    TMP_HOSTS=$(/usr/bin/mktemp /etc/hosts.macoverseas.XXXXXXXX)
    trap '/bin/rm -f "$TMP_HOSTS" 2>/dev/null || true' EXIT
    /usr/bin/grep -v -E '# (macoverseas|temp)-apple-cdn-speedup' /etc/hosts > "$TMP_HOSTS" || true
    /bin/chmod 644 "$TMP_HOSTS"
    /usr/sbin/chown 0:0 "$TMP_HOSTS"
    /bin/mv -f "$TMP_HOSTS" /etc/hosts
    trap - EXIT

    /usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true
    /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true
    printf 'cdn_speedup_restored|%s\n' "$MATCHED"
    """#

    static func parseRestoreOutcome(exitCode: Int32, rawOutput: String) -> AppleCDNSpeedupOutcome {
        if exitCode != 0 {
            if BuiltInLocationRunner.isUserCancelled(rawOutput) { return .cancelled }
            return .failed(BuiltInLocationRunner.cleanOSAScriptError(rawOutput))
        }
        let cleaned = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(separator: "|").map(String.init)
        if parts.first == "cdn_speedup_nothing" {
            return .restored(detail: "未检测到临时 Apple CDN 加速条目，/etc/hosts 已是干净状态。")
        }
        return .restored(detail: "已移除 /etc/hosts 中的 Apple CDN 临时加速条目、清理对应静态路由并刷新 DNS 缓存。")
    }

    static func restore() -> AppleCDNSpeedupOutcome {
        do {
            let promptText = "Mac外区伴侣需要管理员权限以还原 /etc/hosts 中的 Apple CDN 临时加速条目与静态路由。"
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", BuiltInLocationRunner.authorizationScript, "--", promptText, restoreScript, "MacOverseasCDNRestore"]
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let raw = String(decoding: data, as: UTF8.self)
            return parseRestoreOutcome(exitCode: proc.terminationStatus, rawOutput: raw)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
