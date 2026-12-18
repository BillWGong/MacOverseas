// QwenBridgeMain.swift
// Privileged Universal 2 helper & LaunchDaemon CLI for MacOverseas QwenBridge.
// Subcommands:
//   install --config <path>         Install constrained CA, /etc/hosts block, config (0600), and LaunchDaemon
//   update-config --config <path>   Update config (0600) & SIGHUP running daemon without regenerating CA
//   uninstall                       Stop LaunchDaemon, clean /etc/hosts, revoke CA, remove installed files
//   status                          Print JSON status summary
//   serve                           Run HTTPS TLS listener on 127.0.0.1:443 & [::1]:443

import Darwin
import Foundation

private var activeServer: QwenBridgeTLSServer?
private var activeOrchestrator: QwenBridgeOrchestrator?
private var activeSignalSources: [DispatchSourceSignal] = []

@main
struct MacQwenBridgeHelperCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            fputs("Usage: MacQwenBridgeHelper <install|update-config|uninstall|status|serve>\n", stderr)
            exit(2)
        }
        do {
            switch cmd {
            case "install":
                let cfgPath = try parseConfigPath(from: Array(args.dropFirst()))
                try runInstall(configInputPath: cfgPath)
            case "update-config":
                let cfgPath = try parseConfigPath(from: Array(args.dropFirst()))
                try runUpdateConfig(configInputPath: cfgPath)
            case "uninstall":
                try runUninstall()
            case "status":
                try runStatus()
            case "serve":
                try runServe()
            default:
                fputs("Unknown subcommand: \(cmd)\n", stderr)
                exit(2)
            }
        } catch {
            fputs("error:\(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func parseConfigPath(from args: [String]) throws -> String {
        guard args.count >= 2, args[0] == "--config", !args[1].isEmpty else {
            throw QwenBridgeCertError.invalidMaterial("缺少 --config <path> 参数")
        }
        return args[1]
    }

    private static func requireRoot() throws {
        guard geteuid() == 0 else {
            throw QwenBridgeCertError.commandFailed("此操作需要管理员（root）权限。")
        }
    }

    private static func verifyParentDirectoriesSecure() throws {
        let fm = FileManager.default
        for dir in ["/Library", "/Library/Application Support", "/Library/Application Support/MacOverseas"] {
            var st = stat()
            if lstat(dir, &st) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFDIR else {
                    throw QwenBridgeCertError.commandFailed("拒绝操作非目录或符号链接路径：\(dir)")
                }
                guard st.st_uid == 0 else {
                    throw QwenBridgeCertError.commandFailed("目录 \(dir) 属主非 root（uid=\(st.st_uid)），已中止以防提权风险。")
                }
            } else if dir == "/Library/Application Support/MacOverseas" {
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: false)
                chown(dir, 0, 0)
                chmod(dir, 0o755)
            }
        }
    }

    private static func ensureNoSymlink(_ path: String) throws {
        var st = stat()
        if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
            throw QwenBridgeCertError.commandFailed("拒绝写入符号链接：\(path)")
        }
    }

    private static func checkPort443Conflict() throws {
        let (_, out) = runShell("/usr/sbin/lsof", ["-nP", "-iTCP:443", "-sTCP:LISTEN"])
        for line in out.components(separatedBy: .newlines).dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let cols = trimmed.split(whereSeparator: \.isWhitespace)
            guard let procName = cols.first.map(String.init) else { continue }
            if procName.contains("MacQwenBr") || procName.contains("QwenBridge") { continue }
            let pid = cols.count > 1 ? String(cols[1]) : "?"
            throw QwenBridgeCertError.commandFailed("本机 443 端口已被 \(procName) (PID \(pid)) 占用，请先停止该服务后再启用千问桥接。")
        }
    }

    private static func loadIncomingConfig(_ path: String) throws -> QwenBridgeConfig {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return try JSONDecoder().decode(QwenBridgeConfig.self, from: data)
    }

    private static func loadInstalledConfig() -> QwenBridgeConfig? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: QwenBridgeConstants.configPath)) else { return nil }
        return try? JSONDecoder().decode(QwenBridgeConfig.self, from: data)
    }

    private static func writeAtomic(_ data: Data, to path: String, mode: mode_t) throws {
        try ensureNoSymlink(path)
        let dir = (path as NSString).deletingLastPathComponent
        let tmp = (dir as NSString).appendingPathComponent(".tmp-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: Int(mode)])
        chown(tmp, 0, 0)
        chmod(tmp, mode)
        if rename(tmp, path) != 0 {
            try? FileManager.default.removeItem(atPath: tmp)
            throw QwenBridgeCertError.commandFailed("原子写入失败：\(path)")
        }
    }

    private static func writeConfigAndStatus(_ config: QwenBridgeConfig, running: Bool, pid: Int32?, hostsActive: Bool, certTrusted: Bool) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let cfgData = try encoder.encode(config)
        try writeAtomic(cfgData, to: QwenBridgeConstants.configPath, mode: 0o600)
        let status = config.toPublicSummary(running: running, pid: pid, hostsActive: hostsActive, certTrusted: certTrusted)
        let statusData = try encoder.encode(status)
        try writeAtomic(statusData, to: QwenBridgeConstants.statusPath, mode: 0o644)
    }

    private static func flushDNSCache() {
        _ = runShell("/usr/bin/dscacheutil", ["-flushcache"])
        _ = runShell("/usr/bin/killall", ["-HUP", "mDNSResponder"])
    }

    private static func daemonPID() -> Int32? {
        let (code, out) = runShell("/usr/bin/pgrep", ["-f", "\(QwenBridgeConstants.helperInstallPath) serve"])
        guard code == 0 else { return nil }
        for line in out.components(separatedBy: .newlines) {
            if let pid = Int32(line.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 {
                return pid
            }
        }
        return nil
    }

    private static func isCertTrustedInSystemKeychain() -> Bool {
        guard let sha1 = try? String(contentsOfFile: QwenBridgeConstants.caSHA1Path, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased(),
              sha1.count == 40 else { return false }
        let (code, out) = runShell("/usr/bin/security", ["find-certificate", "-a", "-Z", "-c", "MacOverseas QwenBridge Local CA", "/Library/Keychains/System.keychain"])
        return code == 0 && out.uppercased().contains(sha1)
    }

    private static func hostsBlockActive() -> Bool {
        guard let content = try? String(contentsOfFile: "/private/etc/hosts", encoding: .utf8) else { return false }
        return QwenBridgeHostsBlock.containsBlock(in: content)
    }

    // MARK: - install

    private static func runInstall(configInputPath: String) throws {
        try requireRoot()
        try verifyParentDirectoriesSecure()
        try checkPort443Conflict()

        let incoming = try loadIncomingConfig(configInputPath)
        let merged = incoming.mergedPreservingSecrets(previous: loadInstalledConfig())
        guard !merged.normalizedBaseURL().isEmpty, !merged.effectiveModel.isEmpty else {
            throw QwenBridgeCertError.invalidMaterial("服务商地址或模型名称为空。")
        }

        let fm = FileManager.default
        try ensureNoSymlink(QwenBridgeConstants.baseDirectory)
        try fm.createDirectory(atPath: QwenBridgeConstants.baseDirectory, withIntermediateDirectories: true)
        chown(QwenBridgeConstants.baseDirectory, 0, 0)
        chmod(QwenBridgeConstants.baseDirectory, 0o755)

        try ensureNoSymlink(QwenBridgeConstants.certsDirectory)
        try fm.createDirectory(atPath: QwenBridgeConstants.certsDirectory, withIntermediateDirectories: true)
        chown(QwenBridgeConstants.certsDirectory, 0, 0)
        chmod(QwenBridgeConstants.certsDirectory, 0o700)

        // Stop existing daemon cleanly before replacing binary/certs.
        _ = runShell("/bin/launchctl", ["bootout", "system/\(QwenBridgeConstants.daemonLabel)"])

        // Install our verified binary into root-owned directory.
        let selfPath = CommandLine.arguments[0]
        let selfData = try Data(contentsOf: URL(fileURLWithPath: selfPath))
        try writeAtomic(selfData, to: QwenBridgeConstants.helperInstallPath, mode: 0o755)
        _ = runShell("/usr/bin/xattr", ["-dr", "com.apple.quarantine", QwenBridgeConstants.helperInstallPath])

        // Generate per-machine name-constrained CA + leaf cert if not already present & trusted.
        let needNewCerts = !fm.fileExists(atPath: QwenBridgeConstants.leafP12Path)
            || !fm.fileExists(atPath: QwenBridgeConstants.p12PassPath)
            || !isCertTrustedInSystemKeychain()

        if needNewCerts {
            revokeExistingCAIfPresent()
            let mat = try QwenBridgeCertTool.generateConstrainedCertificates(in: QwenBridgeConstants.certsDirectory)
            chown(mat.caCertPath, 0, 0); chmod(mat.caCertPath, 0o644)
            chown(mat.leafP12Path, 0, 0); chmod(mat.leafP12Path, 0o600)
            try writeAtomic(Data(mat.p12Passphrase.utf8), to: QwenBridgeConstants.p12PassPath, mode: 0o600)
            try writeAtomic(Data(mat.caSHA1Hex.utf8), to: QwenBridgeConstants.caSHA1Path, mode: 0o644)

            let (tc, tout) = runShell("/usr/bin/security", [
                "add-trusted-cert", "-d", "-r", "trustRoot",
                "-k", "/Library/Keychains/System.keychain",
                mat.caCertPath,
            ])
            guard tc == 0 else {
                throw QwenBridgeCertError.commandFailed("写入系统级 CA 信任失败：\(tout)")
            }
        }

        // Write config (0600) & initial status (0644).
        try writeConfigAndStatus(merged, running: false, pid: nil, hostsActive: false, certTrusted: true)

        // Apply /private/etc/hosts marker block atomically.
        let origHosts = (try? String(contentsOfFile: "/private/etc/hosts", encoding: .utf8)) ?? ""
        let updatedHosts = QwenBridgeHostsBlock.applyBlock(to: origHosts)
        try writeAtomic(Data(updatedHosts.utf8), to: "/private/etc/hosts", mode: 0o644)
        flushDNSCache()

        // Install & bootstrap LaunchDaemon.
        let plistDict: [String: Any] = [
            "Label": QwenBridgeConstants.daemonLabel,
            "ProgramArguments": [QwenBridgeConstants.helperInstallPath, "serve"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": QwenBridgeConstants.logPath,
            "StandardErrorPath": QwenBridgeConstants.logPath,
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
        try writeAtomic(plistData, to: QwenBridgeConstants.daemonPlistPath, mode: 0o644)

        let (bc, bout) = runShell("/bin/launchctl", ["bootstrap", "system", QwenBridgeConstants.daemonPlistPath])
        if bc != 0 {
            let (pc, _) = runShell("/bin/launchctl", ["print", "system/\(QwenBridgeConstants.daemonLabel)"])
            if pc != 0 {
                throw QwenBridgeCertError.commandFailed("启动千问桥接守护进程失败：\(bout)")
            }
        }

        // Wait up to 4 seconds for daemon PID to appear.
        var pid: Int32?
        for _ in 0..<20 {
            if let p = daemonPID() { pid = p; break }
            usleep(200_000)
        }
        let trusted = isCertTrustedInSystemKeychain()
        let hostsOK = hostsBlockActive()
        try writeConfigAndStatus(merged, running: pid != nil, pid: pid, hostsActive: hostsOK, certTrusted: trusted)
        guard let pid else {
            throw QwenBridgeCertError.commandFailed("守护进程未能在 443 端口启动，请检查日志 \(QwenBridgeConstants.logPath)。")
        }
        print("installed|pid:\(pid)|model:\(merged.effectiveModel)")
    }

    // MARK: - update-config

    private static func runUpdateConfig(configInputPath: String) throws {
        try requireRoot()
        let incoming = try loadIncomingConfig(configInputPath)
        let merged = incoming.mergedPreservingSecrets(previous: loadInstalledConfig())
        guard !merged.normalizedBaseURL().isEmpty, !merged.effectiveModel.isEmpty else {
            throw QwenBridgeCertError.invalidMaterial("服务商地址或模型名称为空。")
        }

        let pid = daemonPID()
        try writeConfigAndStatus(merged, running: pid != nil, pid: pid, hostsActive: hostsBlockActive(), certTrusted: isCertTrustedInSystemKeychain())
        if let pid {
            kill(pid, SIGHUP)
            print("updated|pid:\(pid)|model:\(merged.effectiveModel)")
        } else {
            // If daemon was not running, reinstall cleanly.
            try runInstall(configInputPath: configInputPath)
        }
    }

    // MARK: - uninstall

    private static func revokeExistingCAIfPresent() {
        let fm = FileManager.default
        if fm.fileExists(atPath: QwenBridgeConstants.caCertPath) {
            _ = runShell("/usr/bin/security", ["remove-trusted-cert", "-d", QwenBridgeConstants.caCertPath])
        }
        if let sha1 = try? String(contentsOfFile: QwenBridgeConstants.caSHA1Path, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased(),
           sha1.count == 40 {
            _ = runShell("/usr/bin/security", ["delete-certificate", "-Z", sha1, "/Library/Keychains/System.keychain"])
        }
    }

    private static func runUninstall() throws {
        try requireRoot()
        _ = runShell("/bin/launchctl", ["bootout", "system/\(QwenBridgeConstants.daemonLabel)"])
        if let pid = daemonPID() {
            kill(pid, SIGTERM)
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: QwenBridgeConstants.daemonPlistPath) {
            try? fm.removeItem(atPath: QwenBridgeConstants.daemonPlistPath)
        }

        // Remove our dedicated /private/etc/hosts marker block (preserves everything else, including AppleCDN block!).
        if let origHosts = try? String(contentsOfFile: "/private/etc/hosts", encoding: .utf8),
           QwenBridgeHostsBlock.containsBlock(in: origHosts) {
            let cleaned = QwenBridgeHostsBlock.removeBlock(from: origHosts)
            try writeAtomic(Data(cleaned.utf8), to: "/private/etc/hosts", mode: 0o644)
        }
        flushDNSCache()

        // Revoke and delete ONLY our exact constrained CA from System.keychain.
        revokeExistingCAIfPresent()

        if fm.fileExists(atPath: QwenBridgeConstants.baseDirectory) {
            try? fm.removeItem(atPath: QwenBridgeConstants.baseDirectory)
        }
        print("uninstalled")
    }

    // MARK: - status

    private static func runStatus() throws {
        let fm = FileManager.default
        let installed = fm.fileExists(atPath: QwenBridgeConstants.helperInstallPath)
            || fm.fileExists(atPath: QwenBridgeConstants.daemonPlistPath)
            || hostsBlockActive()
        let pid = daemonPID()
        let summary: QwenBridgePublicStatus
        if let cfg = loadInstalledConfig() {
            summary = cfg.toPublicSummary(
                running: pid != nil,
                pid: pid,
                hostsActive: hostsBlockActive(),
                certTrusted: isCertTrustedInSystemKeychain()
            )
        } else {
            var empty = QwenBridgePublicStatus.notInstalled
            empty.installed = installed
            empty.running = pid != nil
            empty.pid = pid
            empty.hostsActive = hostsBlockActive()
            empty.certTrusted = isCertTrustedInSystemKeychain()
            summary = empty
        }
        let data = try JSONEncoder().encode(summary)
        print(String(decoding: data, as: UTF8.self))
    }

    // MARK: - serve

    private static func runServe() throws {
        try requireRoot()
        let config = loadInstalledConfig() ?? .defaultConfig
        let pass = try String(contentsOfFile: QwenBridgeConstants.p12PassPath, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let identity = try QwenBridgeCertTool.loadSecIdentity(p12Path: QwenBridgeConstants.leafP12Path, passphrase: pass)
        let orchestrator = QwenBridgeOrchestrator(config: config)
        let server = QwenBridgeTLSServer(identity: identity, orchestrator: orchestrator)
        try server.start(port: 443, bindIPv6: true)

        activeOrchestrator = orchestrator
        activeServer = server

        // Update status.json with live running PID.
        try? writeConfigAndStatus(config, running: true, pid: getpid(), hostsActive: hostsBlockActive(), certTrusted: isCertTrustedInSystemKeychain())

        // Install SIGHUP handler for zero-downtime config hot-reload.
        signal(SIGHUP, SIG_IGN)
        let hupSource = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
        hupSource.setEventHandler {
            if let fresh = loadInstalledConfig() {
                activeOrchestrator?.updateConfig(fresh)
                try? writeConfigAndStatus(fresh, running: true, pid: getpid(), hostsActive: hostsBlockActive(), certTrusted: isCertTrustedInSystemKeychain())
                fputs("[QwenBridge] Reloaded config: \(fresh.provider.rawValue)/\(fresh.effectiveModel)\n", stderr)
            }
        }
        hupSource.resume()

        // Install SIGTERM handler for clean shutdown.
        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler {
            activeServer?.stop()
            exit(0)
        }
        termSource.resume()
        activeSignalSources = [hupSource, termSource]

        fputs("[QwenBridge] Listening on 127.0.0.1:443 & [::1]:443 (pid=\(getpid()), provider=\(config.provider.rawValue), model=\(config.effectiveModel))\n", stderr)
        dispatchMain()
    }

    @discardableResult
    private static func runShell(_ executable: String, _ args: [String]) -> (Int32, String) {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return (1, error.localizedDescription)
        }
    }
}
