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

// MARK: - Built-In Temporary Apple Model CDN Speedup & Restore Engine

enum AppleCDNSpeedupOutcome: Equatable {
    case applied(detail: String)
    case restored(detail: String)
    case cancelled
    case failed(String)
}

enum BuiltInAppleCDNSpeedupRunner {
    private static let applyScript = #"""
    set -eu
    umask 022

    is_public_ipv4() {
      case "$1" in
        ''|*[!0-9.]*) return 1 ;;
      esac
      IFS=. read -r a b c d extra <<EOF
    $1
    EOF
      if [ -n "${extra:-}" ]; then return 1; fi
      for oct in "$a" "$b" "$c" "$d"; do
        case "$oct" in ''|*[!0-9]*) return 1 ;; esac
        if [ "$oct" -lt 0 ] || [ "$oct" -gt 255 ]; then return 1; fi
      done
      # Reject private, loopback, link-local, CGNAT, multicast/reserved, and Mihomo/Clash Fake-IP (198.18.0.0/15)
      if [ "$a" -eq 0 ] || [ "$a" -eq 10 ] || [ "$a" -eq 127 ] || [ "$a" -ge 224 ]; then return 1; fi
      if [ "$a" -eq 169 ] && [ "$b" -eq 254 ]; then return 1; fi
      if [ "$a" -eq 172 ] && [ "$b" -ge 16 ] && [ "$b" -le 31 ]; then return 1; fi
      if [ "$a" -eq 192 ] && [ "$b" -eq 168 ]; then return 1; fi
      if [ "$a" -eq 100 ] && [ "$b" -ge 64 ] && [ "$b" -le 127 ]; then return 1; fi
      if [ "$a" -eq 198 ] && { [ "$b" -eq 18 ] || [ "$b" -eq 19 ]; }; then return 1; fi
      return 0
    }

    ROUTE_INFO=$(/sbin/route -n get default 2>/dev/null || true)
    GW=$(printf '%s\n' "$ROUTE_INFO" | /usr/bin/awk '/gateway:/{print $2; exit}')
    [ -n "$GW" ] || { echo '未检测到默认 IPv4 网关，无法执行旁路由临时加速。' >&2; exit 1; }

    PREFIX="${GW%.*}"
    LAST="${GW##*.}"
    if [ "$LAST" = "1" ]; then
      echo '当前默认网关已是主路由（.1，非旁路由架构）；请直接在代理软件置顶 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 并加 fake-ip-filter "+.cdn-apple.com"。' >&2
      exit 1
    fi
    MAIN_GW="${PREFIX}.1"

    CANDIDATES=""
    COUNT=0
    for candidate in $(/usr/bin/dig +short +time=3 +tries=1 @"$MAIN_GW" updates.cdn-apple.com A 2>/dev/null || true); do
      if is_public_ipv4 "$candidate"; then
        CANDIDATES="${CANDIDATES} ${candidate}"
        COUNT=$((COUNT + 1))
        [ "$COUNT" -ge 4 ] && break
      fi
    done
    if [ -z "$CANDIDATES" ]; then
      echo "未能通过主路由（${MAIN_GW}）解析出 updates.cdn-apple.com 的国内公网 IP，未改动系统；建议直接在旁路由置顶 DOMAIN-SUFFIX,cdn-apple.com,DIRECT。" >&2
      exit 1
    fi

    CDN_IP=""
    ACTIVE_ROUTE_IP=""
    COMMITTED=0
    TMP_HOSTS=""
    cleanup() {
      [ -n "$TMP_HOSTS" ] && /bin/rm -f "$TMP_HOSTS" 2>/dev/null || true
      if [ -n "$ACTIVE_ROUTE_IP" ] && [ "$COMMITTED" != "1" ]; then
        /sbin/route -n delete -host "$ACTIVE_ROUTE_IP" >/dev/null 2>&1 || true
      fi
    }
    trap cleanup EXIT

    TLS_MS=""
    EDGE_LABEL="国内高速 CDN"
    LAST_ERR="经主路由直连验证 updates.cdn-apple.com 失败，已自动撤销临时路由且未改动 /etc/hosts。"

    # Never alter default gateway; try up to 4 candidate /32 host routes via main router and live-verify first!
    for candidate in $CANDIDATES; do
      if /sbin/route -n add -host "$candidate" "$MAIN_GW" >/dev/null 2>&1 || \
         /sbin/route -n change -host "$candidate" "$MAIN_GW" >/dev/null 2>&1; then
        ACTIVE_ROUTE_IP="$candidate"
      else
        LAST_ERR="无法添加单 IP 静态路由，未改动 /etc/hosts。"
        continue
      fi

      PROBE_OUT=$(/usr/bin/curl -sS -I --max-time 5 \
        --resolve "updates.cdn-apple.com:443:${candidate}" \
        -w '\n__METRICS__ %{http_code} %{time_appconnect}\n' \
        https://updates.cdn-apple.com/ 2>/dev/null || true)

      METRICS_LINE=$(printf '%s\n' "$PROBE_OUT" | /usr/bin/grep '^__METRICS__ ' | /usr/bin/tail -n 1 || true)
      HTTP_CODE=$(printf '%s\n' "$METRICS_LINE" | /usr/bin/awk '{print $2}')
      TLS_SEC=$(printf '%s\n' "$METRICS_LINE" | /usr/bin/awk '{print $3}')
      if [ -z "$HTTP_CODE" ] || [ "$HTTP_CODE" = "000" ]; then
        /sbin/route -n delete -host "$candidate" >/dev/null 2>&1 || true
        ACTIVE_ROUTE_IP=""
        continue
      fi

      CAND_TLS_MS=$(/usr/bin/awk -v t="${TLS_SEC:-1}" 'BEGIN { printf "%d", (t * 1000) + 0.5 }')
      LOWER_HDR=$(printf '%s' "$PROBE_OUT" | /usr/bin/tr '[:upper:]' '[:lower:]')
      IS_DOMESTIC=0
      CAND_EDGE="国内高速 CDN"
      case "$LOWER_HDR" in
        *ks-cloud*|*x-ksc-request-id*) IS_DOMESTIC=1; CAND_EDGE="金山云国内 CDN" ;;
        *kunlun*|*alikunlun*|*alicdn*|*eagleid*|*x-swift-*) IS_DOMESTIC=1; CAND_EDGE="阿里昆仑国内 CDN" ;;
        *qtlcdn*|*chinanetcenter*|*wswebpic*|*wscdns*) IS_DOMESTIC=1; CAND_EDGE="网宿国内 CDN" ;;
        *cdngslb*|*myqcloud*) IS_DOMESTIC=1; CAND_EDGE="国内高速 CDN" ;;
      esac

      IS_OVERSEAS=0
      case "$LOWER_HDR" in
        *uslax*|*ussjc*|*usnyc*|*usmsc*|*eulon*|*eufra*) IS_OVERSEAS=1 ;;
      esac

      if [ "$IS_DOMESTIC" = "1" ] || { [ "$IS_OVERSEAS" != "1" ] && [ "$CAND_TLS_MS" -lt 350 ]; }; then
        CDN_IP="$candidate"
        TLS_MS="$CAND_TLS_MS"
        EDGE_LABEL="$CAND_EDGE"
        break
      fi

      LAST_ERR="验证阶段仍命中慢速/海外边缘（握手 ${CAND_TLS_MS}ms），已自动撤销临时路由且未改动 /etc/hosts。"
      /sbin/route -n delete -host "$candidate" >/dev/null 2>&1 || true
      ACTIVE_ROUTE_IP=""
    done

    if [ -z "$CDN_IP" ]; then
      echo "$LAST_ERR" >&2
      exit 1
    fi

    # Clean old routes from previous speedup markers if IP changed
    if [ -f /etc/hosts ]; then
      for old_ip in $(/usr/bin/awk '/# (macoverseas|temp)-apple-cdn-speedup/{print $1}' /etc/hosts 2>/dev/null | /usr/bin/sort -u); do
        if [ "$old_ip" != "$CDN_IP" ] && is_public_ipv4 "$old_ip"; then
          /sbin/route -n delete -host "$old_ip" >/dev/null 2>&1 || true
        fi
      done
    fi

    TMP_HOSTS=$(/usr/bin/mktemp /etc/hosts.macoverseas.XXXXXXXX)
    if [ -f /etc/hosts ]; then
      /usr/bin/grep -v -E '# (macoverseas|temp)-apple-cdn-speedup' /etc/hosts > "$TMP_HOSTS" || true
      if [ -s "$TMP_HOSTS" ] && [ "$(/usr/bin/tail -c 1 "$TMP_HOSTS" | /usr/bin/wc -l | /usr/bin/tr -d ' ')" = "0" ]; then
        printf '\n' >> "$TMP_HOSTS"
      fi
    fi
    printf '%s updates.cdn-apple.com # macoverseas-apple-cdn-speedup\n' "$CDN_IP" >> "$TMP_HOSTS"
    printf '%s updates-http.cdn-apple.com # macoverseas-apple-cdn-speedup\n' "$CDN_IP" >> "$TMP_HOSTS"
    /bin/chmod 644 "$TMP_HOSTS"
    /usr/sbin/chown 0:0 "$TMP_HOSTS"
    /bin/mv -f "$TMP_HOSTS" /etc/hosts
    TMP_HOSTS=""
    COMMITTED=1

    /usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true
    /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true
    printf 'cdn_speedup_applied|%s|%s\n' "$TLS_MS" "$EDGE_LABEL"
    """#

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

    static func parseOutcome(isRestore: Bool, exitCode: Int32, rawOutput: String) -> AppleCDNSpeedupOutcome {
        if exitCode != 0 {
            if BuiltInLocationRunner.isUserCancelled(rawOutput) { return .cancelled }
            return .failed(BuiltInLocationRunner.cleanOSAScriptError(rawOutput))
        }
        let cleaned = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(separator: "|").map(String.init)
        if isRestore {
            if parts.first == "cdn_speedup_nothing" {
                return .restored(detail: "未检测到临时 Apple CDN 加速条目，/etc/hosts 已是干净状态。")
            }
            return .restored(detail: "已移除 /etc/hosts 中的 Apple CDN 临时加速条目、清理对应静态路由并刷新 DNS 缓存。")
        }
        if parts.first == "cdn_speedup_applied" {
            let ms = parts.count > 1 ? parts[1] : ""
            let edge = parts.count > 2 ? parts[2] : "国内高速 CDN"
            let speedText = ms.isEmpty ? edge : "\(edge)（实测握手 \(ms)ms）"
            return .applied(detail: "已临时接通 \(speedText) 并刷新 DNS！请开关一次 Wi-Fi 让旧慢连接断开即可满速下载（未重启 mobileassetd，不丢进度）。下载完成后或带电脑出门前请在「安全回退」一键还原，长期治本建议配置 DOMAIN-SUFFIX,cdn-apple.com,DIRECT。")
        }
        return .applied(detail: "已应用 Apple CDN 临时加速并刷新 DNS；请开关一次 Wi-Fi 使新连接生效。")
    }

    static func apply() -> AppleCDNSpeedupOutcome {
        runShell(script: applyScript, tag: "MacOverseasCDNApply", isRestore: false)
    }

    static func restore() -> AppleCDNSpeedupOutcome {
        runShell(script: restoreScript, tag: "MacOverseasCDNRestore", isRestore: true)
    }

    private static func runShell(script: String, tag: String, isRestore: Bool) -> AppleCDNSpeedupOutcome {
        do {
            let promptText = isRestore
                ? "Mac外区伴侣需要管理员权限以还原 /etc/hosts 中的 Apple CDN 临时加速条目与静态路由。"
                : "Mac外区伴侣需要管理员权限以配置 Apple CDN 临时加速。"
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", BuiltInLocationRunner.authorizationScript, "--", promptText, script, tag]
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let raw = String(decoding: data, as: UTF8.self)
            return parseOutcome(isRestore: isRestore, exitCode: proc.terminationStatus, rawOutput: raw)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
