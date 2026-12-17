import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

private final class MenuClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", perform: @escaping () -> Void) {
        self.handler = perform
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }
    @objc private func invoke() { handler() }
    required init(coder: NSCoder) { fatalError() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let surface = LaunchpadBackdropView(frame: NSRect(x: 0, y: 0, width: 632, height: 396))
    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private let manualDoneKey = "manualCompletedStepsV11"
    private let preferredAssistantKey = "preferredAITargetV12"
    private let legacyPreferredAssistantKey = "preferredAssistantV11"
    private let customAIAppPathKey = "customAIAppPathV12"
    private let autoPasteKey = "autoPasteAfterLaunchV12"
    private let lastPCCRefreshKey = "lastPCCRefreshTimestamp"
    private let hasStarredKey = "hasStarredAuthorV11"
    private let seenOnboardingStarKey = "seenOnboardingStarV12"
    private let seenAIPendingKey = "seenAIPendingV12"
    private let seenAnyPendingKey = "seenAnyPendingV12"
    private let promptedAIUnlockedKey = "promptedAIUnlockedV12"
    private let promptedAllUnlockedKey = "promptedAllUnlockedV12"
    private let windowFrameName = "MacOverseasLaunchpadWindowV11"

    private var starFlags: StarPromptFlags {
        get {
            StarPromptFlags(
                hasStarred: defaults.bool(forKey: hasStarredKey),
                seenOnboarding: defaults.bool(forKey: seenOnboardingStarKey),
                seenAIPending: defaults.bool(forKey: seenAIPendingKey),
                seenAnyPending: defaults.bool(forKey: seenAnyPendingKey),
                promptedAIUnlocked: defaults.bool(forKey: promptedAIUnlockedKey),
                promptedAllUnlocked: defaults.bool(forKey: promptedAllUnlockedKey)
            )
        }
        set {
            defaults.set(newValue.hasStarred, forKey: hasStarredKey)
            defaults.set(newValue.seenOnboarding, forKey: seenOnboardingStarKey)
            defaults.set(newValue.seenAIPending, forKey: seenAIPendingKey)
            defaults.set(newValue.seenAnyPending, forKey: seenAnyPendingKey)
            defaults.set(newValue.promptedAIUnlocked, forKey: promptedAIUnlockedKey)
            defaults.set(newValue.promptedAllUnlocked, forKey: promptedAllUnlockedKey)
        }
    }

    private var customDesktopTarget: ResolvedAITarget? {
        AIAssistantCatalog.customDesktopTarget(appPath: defaults.string(forKey: customAIAppPathKey))
    }

    private func resolveSelectedTarget(desktopApps: [ResolvedAITarget]) -> ResolvedAITarget? {
        guard let id = selectedTargetID else { return nil }
        if id == .customDesktop { return customDesktopTarget }
        return AIAssistantCatalog.resolveTarget(id: id, desktopTargets: desktopApps)
    }

    private var isAutoPasteEnabled: Bool {
        defaults.bool(forKey: autoPasteKey) && AutoPasteHelper.isAccessibilityGranted
    }

    private func toggleAutoPaste(feedbackLabel: NSTextField? = nil, button: NSButton? = nil) {
        if isAutoPasteEnabled {
            defaults.set(false, forKey: autoPasteKey)
            button?.title = "自动 ⌘V：关"
            feedbackLabel?.stringValue = "已关闭自动粘贴；打开 T3 Code / ChatGPT 等应用后手动按 ⌘V 即可。"
            return
        }
        if AutoPasteHelper.isAccessibilityGranted {
            defaults.set(true, forKey: autoPasteKey)
            button?.title = "自动 ⌘V：开"
            feedbackLabel?.stringValue = "已开启自动粘贴：点击桌面 AI 后将自动 ⌘V 粘贴（不会自动发送）。"
            return
        }
        defaults.set(true, forKey: autoPasteKey)
        _ = AutoPasteHelper.requestAccessibilityPrompt()
        showNotice(
            title: "需要开启一次「辅助功能」权限",
            details: "因为 T3 Code、ChatGPT 桌面版、DeepSeek、Kimi、MiniMax、豆包等软件本身不支持链接写入提示词，开启系统「隐私与安全性 → 辅助功能」勾选 Mac外区伴侣后，点开它们就能自动帮你 ⌘V 粘贴进去（绝不自动发送）。",
            glyph: "hand.raised.fill",
            tint: .controlAccentColor,
            primaryTitle: "打开辅助功能设置",
            primaryAction: { [weak self] in
                self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                self?.dismissOverlay()
            },
            secondaryTitle: "暂不开，手动 ⌘V",
            secondaryAction: { [weak self] in
                self?.defaults.set(false, forKey: self?.autoPasteKey ?? "")
                self?.dismissOverlay()
            }
        )
    }

    private var selectedTargetID: AITargetID? {
        if let raw = defaults.string(forKey: preferredAssistantKey),
           let id = AITargetID(rawValue: raw) {
            return id
        }
        // Seamless one-way fallback from v1.1 legacy preference names
        switch defaults.string(forKey: legacyPreferredAssistantKey) {
        case "ChatGPT", "Codex": return .chatgptDesktop
        case "Claude": return .claudeDesktop
        case "Cursor": return .cursor
        default: return nil
        }
    }

    private func setSelectedTargetID(_ id: AITargetID?) {
        defaults.removeObject(forKey: legacyPreferredAssistantKey)
        if let id {
            defaults.set(id.rawValue, forKey: preferredAssistantKey)
        } else {
            defaults.removeObject(forKey: preferredAssistantKey)
        }
    }

    private var heading: NSTextField!
    private var statusBadge: GlassBadgePill!
    private var batchAIButton: LaunchActionButton!
    private var macGPSButton: LaunchActionButton!
    private var cleanlinessButton: LaunchActionButton!
    private var feedbackButton: LaunchActionButton!
    private var starButton: LaunchActionButton!
    private var moreButton: LaunchActionButton!
    private var tiles: [ScenarioID: LaunchTileButton] = [:]
    private var cachedGitHubStars: Int?
    private var gitHubStatus: GitHubConnectivityStatus = .checking
    private var gitHubProbeToken = 0
    private weak var starRepoBadge: GlassBadgePill?
    private var starBadgeModalWidth: CGFloat = 456
    private var activeStarContext: StarPromptContext?

    private(set) var overlay: GlassModalOverlay?
    private(set) var window: NSWindow!
    private(set) var state: LaunchpadState?

    private var checking = false
    private var busyOperation = false
    private var recheckOnReturn: ScenarioID?
    private var lastChecked = Date.distantPast
    private var refreshToken = 0

    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareWindow()
        setupMainMenu()
        if GlassMotion.enabled {
            window.alphaValue = 0
            surface.layoutSubtreeIfNeeded()
            let controls: [NSView] = [macGPSButton, cleanlinessButton, feedbackButton, starButton, moreButton, heading, statusBadge]
            for (index, control) in controls.enumerated() {
                GlassMotion.enter(control, delay: Double(index) * 0.012)
            }
            for (index, id) in ScenarioID.allCases.enumerated() {
                if let tile = tiles[id] { GlassMotion.enter(tile, delay: 0.028 + Double(index) * 0.024) }
            }
        }
        window.makeKeyAndOrderFront(nil)
        if window.alphaValue < 1 {
            GlassMotion.animate(0.16) { self.window.animator().alphaValue = 1 }
        }
        NSApp.activate(ignoringOtherApps: true)
        if StarPromptCoordinator.shouldShowOnboarding(flags: starFlags) {
            showStarSupportModal(context: .onboardingNetworkCheck)
            refreshAll(preserveOverlay: true)
        } else {
            refreshAll()
            #if !LAUNCHPAD_TEST
            probeGitHubConnectivity()
            #endif
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busyOperation { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard state != nil, !checking, !busyOperation else { return }
        if let scene = recheckOnReturn {
            recheckOnReturn = nil
            refreshAll(resume: scene)
        } else if overlay == nil && Date().timeIntervalSince(lastChecked) > 45 {
            refreshAll()
        }
    }

    func prepareWindow() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        window = NSWindow(
            contentRect: surface.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Mac外区伴侣"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = surface
        window.setFrameAutosaveName(windowFrameName)
        if window.setFrameUsingName(windowFrameName) {
            let currentContent = window.contentRect(forFrameRect: window.frame).size
            if abs(currentContent.width - surface.bounds.width) > 0.5 ||
               abs(currentContent.height - surface.bounds.height) > 0.5 {
                window.setContentSize(surface.bounds.size)
            }
        } else {
            window.center()
        }

        let grid = surface.grid
        macGPSButton = grid.place(
            LaunchActionButton(
                "MacGPS 定位",
                symbol: "location.fill",
                symbolTint: .systemBlue
            ) { [weak self] _ in
                self?.showMacGPSModal()
            },
            92, 8, 118, 29
        )
        macGPSButton.font = .systemFont(ofSize: 12, weight: .medium)
        macGPSButton.toolTip = "打开配套定位工具 MacGPS（自由选点、大陆/港澳台纠偏、与本软件备份互通，⌘L）"

        cleanlinessButton = grid.place(
            LaunchActionButton(
                "网络体检中…",
                symbol: "ellipsis.circle",
                symbolTint: .secondaryLabelColor
            ) { [weak self] _ in
                self?.showProxyCleanlinessModal()
            },
            218, 8, 146, 29
        )
        cleanlinessButton.font = .systemFont(ofSize: 12, weight: .medium)
        cleanlinessButton.toolTip = "查看网络纯净度评分、IP 属性、多出口一致性与防泄漏检测 (⌘K)"
        cleanlinessButton.isEnabled = false
        cleanlinessButton.setLoading(true)

        feedbackButton = grid.place(
            LaunchActionButton(
                "问题反馈",
                symbol: "exclamationmark.bubble",
                symbolTint: .systemTeal
            ) { [weak self] _ in
                self?.showFeedbackModal()
            },
            372, 8, 92, 29
        )
        feedbackButton.font = .systemFont(ofSize: 12, weight: .medium)
        feedbackButton.toolTip = "遇到问题或建议？优先 GitHub 提交 Issue，也可通过 QQ 频道、公众号或 X 私信反馈 (⌘/)"

        let alreadyStarred = defaults.bool(forKey: hasStarredKey)
        starButton = grid.place(
            LaunchActionButton(
                alreadyStarred ? "感谢鼓励" : "给作者鼓励",
                symbol: alreadyStarred ? "star.fill" : "star",
                symbolTint: .systemOrange
            ) { [weak self] _ in
                self?.showStarSupportModal()
            },
            472, 8, 104, 29
        )
        starButton.font = .systemFont(ofSize: 12, weight: .medium)
        starButton.toolTip = "免费开源项目，去 GitHub 给作者点一颗 Star 支持持续更新"

        moreButton = grid.place(
            LaunchActionButton("更多", symbol: "ellipsis", iconOnly: true) { [weak self] sender in
                self?.showMoreMenu(sender)
            },
            584, 8, 34, 29
        )
        heading = grid.addText("你要解锁什么？", 26, 46, 220, 34, size: 23, weight: .bold, alignment: .left)
        statusBadge = GlassBadgePill(text: "正在体检…", tint: .secondaryLabelColor, fontSize: 10.5)
        grid.place(statusBadge, 26, 80, 110, 20)
        statusBadge.setLoading(true)

        batchAIButton = grid.place(
            LaunchActionButton("交给 AI 全搞定", symbol: "sparkles", primary: true) { [weak self] _ in
                self?.handoffToAI(nil)
            },
            452, 48, 154, 36
        )
        batchAIButton.toolTip = "一键打包所有未完成待办，复制后发给电脑上的 AI 帮你全办完 (⇧⌘P)"
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)

        for (i, scenario) in ScenarioID.allCases.enumerated() {
            let tile = LaunchTileButton(scenario, index: i) { [weak self] in self?.openTile(scenario) }
            tile.toolTip = scenario.tileCaption
            grid.place(tile, 25 + CGFloat(i % 4) * 148, 114 + CGFloat(i / 4) * 134, 138, 122)
            tiles[scenario] = tile
        }
    }

    @objc private func motionPreferenceChanged() {
        for tile in tiles.values { tile.updateLoading() }
        statusBadge.setLoading(statusBadge.isLoading)
        cleanlinessButton.setLoading(cleanlinessButton.isLoading)
        overlay?.updateBusyIndicator()
        updateStarRepoBadgeUI()
    }

    private func setupMainMenu() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let m = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
            return m
        }
        let app = submenu("Mac外区伴侣")
        app.addItem(MenuClosureItem("关于 Mac外区伴侣") { [weak self] in self?.showAbout() })
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 Mac外区伴侣", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 Mac外区伴侣", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu("编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let launch = submenu("功能")
        for (i, sc) in ScenarioID.allCases.enumerated() {
            launch.addItem(MenuClosureItem(sc.tileCaption, key: String(i + 1)) { [weak self] in self?.openTile(sc) })
        }

        let tools = submenu("操作")
        tools.addItem(MenuClosureItem("重新检测", key: "r") { [weak self] in self?.refreshAll() })
        tools.addItem(MenuClosureItem("网络纯净度体检", key: "k") { [weak self] in self?.showProxyCleanlinessModal() })
        let aiAll = MenuClosureItem("一键交给 AI 全搞定", key: "p") { [weak self] in self?.handoffToAI(nil) }
        aiAll.keyEquivalentModifierMask = [.command, .shift]
        tools.addItem(aiAll)
        tools.addItem(MenuClosureItem("MacGPS 定位工具", key: "l") { [weak self] in self?.showMacGPSModal() })
        tools.addItem(MenuClosureItem("打开网页版指南", key: "g") { [weak self] in self?.openExternalURL(LocalSystemInspector.webGuideURL) })
        tools.addItem(.separator())
        tools.addItem(MenuClosureItem("问题反馈…", key: "/") { [weak self] in self?.showFeedbackModal() })
        tools.addItem(MenuClosureItem("给作者加 Star（GitHub）") { [weak self] in self?.showStarSupportModal() })

        let windows = submenu("窗口")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let reload = MenuClosureItem(checking ? "正在体检…" : "重新检测", key: "r") { [weak self] in self?.refreshAll() }
        reload.isEnabled = !checking && !busyOperation
        menu.addItem(reload)

        let aiSub = buildPreferredAIMenu(onChange: nil)
        menu.addItem(withTitle: "复制后自动打开 AI", action: nil, keyEquivalent: "").submenu = aiSub

        if let state, !checking {
            menu.addItem(.separator())
            menu.addItem(MenuClosureItem("网络纯净度体检…", key: "k") { [weak self] in
                self?.showProxyCleanlinessModal()
            })
            menu.addItem(MenuClosureItem("查看脱敏体检详情") { [weak self] in
                self?.showDocument(title: "脱敏体检详情（不含坐标与 IP）", text: state.sanitizedReport)
            })
            let proxyScopes = state.relatedProxyScenarios(for: state.pendingScenarios)
            let ruleScenarios = proxyScopes.isEmpty ? ScenarioID.allCases : proxyScopes
            let rulesSub = NSMenu(title: "进阶：手动代理规则")
            for client in ProxyClientKind.allCases {
                rulesSub.addItem(MenuClosureItem(client.shortName) { [weak self] in
                    let body = "使用说明：\(client.whereToUseHint)\n\n" + ProxyRuleGenerator.generate(client: client, scenarios: ruleScenarios)
                    self?.showDocument(title: "手动代理规则 · \(client.shortName)", text: body)
                })
            }
            menu.addItem(withTitle: "进阶：手动代理规则", action: nil, keyEquivalent: "").submenu = rulesSub

            if !state.manualConfirmed.isEmpty {
                menu.addItem(MenuClosureItem("重置手动确认项") { [weak self] in
                    guard let self else { return }
                    self.defaults.set([String](), forKey: self.manualDoneKey)
                    self.apply(snapshot: state.snapshot, confirmed: [])
                })
            }
        }
        menu.addItem(.separator())
        menu.addItem(MenuClosureItem("需要地图自由选点？打开 MacGPS") { [weak self] in self?.openExternalMacGPS() })
        menu.addItem(MenuClosureItem("打开网页版指南") { [weak self] in self?.openExternalURL(LocalSystemInspector.webGuideURL) })
        menu.addItem(MenuClosureItem("问题反馈…", key: "/") { [weak self] in self?.showFeedbackModal() })
        menu.addItem(MenuClosureItem("给作者加 Star（GitHub）") { [weak self] in self?.showStarSupportModal() })
        menu.addItem(MenuClosureItem("关于与开源致谢") { [weak self] in self?.showAbout() })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    private func refreshAll(resume scenario: ScenarioID? = nil, openCleanliness: Bool = false, preserveOverlay: Bool = false) {
        guard !checking, !busyOperation else { return }
        recheckOnReturn = nil
        refreshToken += 1
        let token = refreshToken
        if !preserveOverlay {
            dismissOverlay()
        }
        checking = true
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)
        cleanlinessButton.isEnabled = false
        cleanlinessButton.setLoading(true)
        cleanlinessButton.updateAppearance(title: "网络体检中…", symbol: "ellipsis.circle", symbolTint: .secondaryLabelColor)
        statusBadge.update(text: "正在体检…", tint: .secondaryLabelColor, width: 110...250)
        statusBadge.setLoading(true)
        for tile in tiles.values { tile.setStatus(.checking) }

        LiveNetworkProber.runAllProbes { [weak self] probes in
            DispatchQueue.global(qos: .userInitiated).async {
                let snap = LocalSystemInspector.readSnapshot(probes: probes)
                DispatchQueue.main.async { [weak self] in
                    guard let self, token == self.refreshToken else { return }
                    let saved = self.defaults.stringArray(forKey: self.manualDoneKey) ?? []
                    let prev = self.state
                    self.apply(snapshot: snap, confirmed: Set(saved))
                    if openCleanliness {
                        self.showProxyCleanlinessModal()
                    } else if let scenario {
                        if self.state?.remainingSteps(for: scenario).isEmpty == true,
                           let milestone = self.consumeUnlockMilestone(previous: prev) {
                            self.showStarSupportModal(context: milestone)
                        } else {
                            self.openManualStep(scenario)
                        }
                    } else if self.overlay == nil,
                              let milestone = self.consumeUnlockMilestone(previous: prev) {
                        self.showStarSupportModal(context: milestone)
                    }
                }
            }
        }
    }

    private func consumeUnlockMilestone(previous: LaunchpadState?) -> StarPromptContext? {
        guard let current = self.state else { return nil }
        let (milestone, updated) = StarPromptCoordinator.evaluateUnlockMilestone(
            previous: previous,
            current: current,
            flags: starFlags
        )
        starFlags = updated
        return milestone
    }

    private func cleanlinessTint(for grade: ProxyCleanlinessGrade) -> NSColor {
        switch grade {
        case .excellent: return .systemGreen
        case .good: return .systemBlue
        case .fair: return .systemOrange
        case .poor: return .systemRed
        case .pending, .unavailable: return .secondaryLabelColor
        }
    }

    func apply(snapshot: SystemEnvironmentSnapshot, confirmed: Set<String>) {
        let previousState = self.state
        checking = false
        lastChecked = Date()
        let nextState = LaunchpadState(snapshot: snapshot, manualConfirmed: confirmed)
        self.state = nextState

        // Passively record pending history (survives Mac reboot) without consuming one-time celebration prompts.
        let (_, observed) = StarPromptCoordinator.evaluateUnlockMilestone(
            previous: previousState,
            current: nextState,
            flags: starFlags
        )
        var passive = starFlags
        passive.seenAIPending = passive.seenAIPending || observed.seenAIPending
        passive.seenAnyPending = passive.seenAnyPending || observed.seenAnyPending
        starFlags = passive

        for (index, sc) in ScenarioID.allCases.enumerated() {
            tiles[sc]?.setStatus(nextState.status(for: sc), delay: Double(index) * 0.026)
        }

        let clean = nextState.cleanlinessReport
        let wasLoading = cleanlinessButton.isLoading
        cleanlinessButton.setLoading(false)
        cleanlinessButton.updateAppearance(
            title: clean.topbarLabel,
            symbol: clean.grade.symbolName,
            symbolTint: cleanlinessTint(for: clean.grade)
        )
        cleanlinessButton.isEnabled = (overlay == nil)
        if wasLoading, let layer = cleanlinessButton.layer {
            GlassMotion.spring(layer, from: GlassMotion.centered(layer, scale: 0.97, offsetY: 3))
        }

        let badgeTint: NSColor = (snapshot.probes.pepGcc == "CN" || snapshot.probes.pepGcc == nil)
            ? .systemOrange
            : (snapshot.regionClass.isChinaMainland ? .controlAccentColor : .systemGreen)
        statusBadge.setLoading(false)
        statusBadge.update(text: nextState.compactStatusChipText, tint: badgeTint, width: 110...250)

        let hasPending = !nextState.pendingScenarios.isEmpty
        batchAIButton.isEnabled = overlay == nil && hasPending
        batchAIButton.setVisible(hasPending)
        let title = hasPending ? "你要解锁什么？" : "全部已就绪"
        if heading.stringValue != title {
            GlassMotion.crossfade(heading)
            heading.stringValue = title
        }
    }

    // MARK: - Modal Overlay Presentation

    private func dismissOverlay() {
        guard !busyOperation else { return }
        if activeStarContext == .onboardingNetworkCheck {
            defaults.set(true, forKey: seenOnboardingStarKey)
        }
        activeStarContext = nil
        let departing = overlay
        overlay = nil
        departing?.dismissAnimated()
        if departing != nil { surface.setDimmed(false) }
        surface.grid.setAccessibilityHidden(false)
        for tile in tiles.values { tile.isEnabled = true }
        macGPSButton.isEnabled = true
        cleanlinessButton.isEnabled = !checking
        feedbackButton.isEnabled = true
        starButton.isEnabled = true
        moreButton.isEnabled = true
        batchAIButton.isEnabled = !checking && state?.pendingScenarios.isEmpty == false
        window.makeFirstResponder(nil)
    }

    private func presentPopover(width: CGFloat, height: CGFloat, allowDismiss: Bool = true) -> FlippedView {
        if activeStarContext == .onboardingNetworkCheck {
            defaults.set(true, forKey: seenOnboardingStarKey)
        }
        activeStarContext = nil
        if let previous = overlay {
            window.makeFirstResponder(nil)
            previous.dismissAnimated()
        } else {
            surface.setDimmed(true)
        }
        for tile in tiles.values { tile.isEnabled = false }
        batchAIButton.isEnabled = false
        macGPSButton.isEnabled = false
        cleanlinessButton.isEnabled = false
        feedbackButton.isEnabled = false
        starButton.isEnabled = false
        moreButton.isEnabled = false
        surface.grid.setAccessibilityHidden(true)
        let modal = GlassModalOverlay(over: surface, width: width, height: height, allowDismiss: allowDismiss) { [weak self] in
            if allowDismiss { self?.dismissOverlay() }
        }
        overlay = modal
        return modal.body
    }

    private func showBusyModal(title: String, detail: String) {
        let body = presentPopover(width: 372, height: 158, allowDismiss: false)
        overlay?.addBusyIndicator()
        let headline = body.addText(title, 20, 68, 332, 24, size: 16, weight: .semibold)
        let subtitle = body.addText(detail, 20, 96, 332, 38, size: 12.5, secondary: true)
        GlassMotion.enter(headline, scale: 1, drop: 4, delay: 0.025)
        GlassMotion.enter(subtitle, scale: 1, drop: 4, delay: 0.055)
    }

    private func showNotice(
        title: String,
        details: String,
        glyph: String,
        tint: NSColor = .controlAccentColor,
        primaryTitle: String = "好的",
        primaryAction: (() -> Void)? = nil,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil
    ) {
        let detailW: CGFloat = 362
        let measureField = NSTextField(wrappingLabelWithString: details)
        measureField.font = .systemFont(ofSize: 12.5, weight: .regular)
        let measuredH = ceil(measureField.sizeThatFits(NSSize(width: detailW, height: 180)).height)
        let detailH = min(140, max(54, measuredH + 4))
        let buttonY = 94 + detailH + 12
        let modalH = min(334, buttonY + 34 + 18)
        let body = presentPopover(width: 406, height: modalH)
        let img = NSImageView()
        img.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
        img.contentTintColor = tint
        body.place(img, 181, 16, 44, 42)
        body.addText(title, 18, 64, 370, 26, size: 17.5, weight: .semibold)
        body.addText(details, 22, 94, detailW, detailH, size: 12.5, secondary: true)
        if let secondaryTitle, let secondaryAction {
            body.place(LaunchActionButton(secondaryTitle) { _ in secondaryAction() }, 28, buttonY, 170, 34)
            body.place(LaunchActionButton(primaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 208, buttonY, 170, 34)
        } else {
            body.place(LaunchActionButton(primaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 133, buttonY, 140, 34)
        }
    }

    // MARK: - Tile Flows

    private func openTile(_ scenario: ScenarioID) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        switch state.status(for: scenario) {
        case .checking:
            return
        case .available:
            if scenario == .appleIntelligence && state.shouldShowAppleCDNNotice {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let extraNote: String
                let secondaryLabel: String
                if cdn.status.isSlowProxied {
                    extraNote = "\n\n注意：检测到 Apple 模型 CDN 疑似误走慢速代理（\(cdn.status.shortText)），下载大模型易卡 13%（普通 Siri 仍可用）。"
                    secondaryLabel = "模型卡 13%？去提速"
                } else if spd.hostsSpeedupActive {
                    extraNote = "\n\n提示：本机 Apple CDN 临时加速生效中（\(cdn.status.shortText)）；下载完或带出门前记得一键还原。"
                    secondaryLabel = "管理临时 CDN 加速"
                } else {
                    extraNote = "\n\n检测到系统正在后台下载 \(spd.activeUAFDownloadCount) 项 Apple 智能模型（CDN：\(cdn.status.shortText)）。"
                    secondaryLabel = "查看模型下载加速"
                }
                showNotice(
                    title: "\(scenario.tileCaption) · 已可用",
                    details: state.availableNote(for: scenario) + extraNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    secondaryTitle: secondaryLabel,
                    secondaryAction: { [weak self] in self?.showAppleCDNSpeedupModal() }
                )
                return
            }
            showNotice(
                title: "\(scenario.tileCaption) · 已可用",
                details: state.availableNote(for: scenario),
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                secondaryTitle: "遇到异常？交给 AI",
                secondaryAction: { [weak self] in self?.copyTroubleshootingFallback(for: scenario) }
            )
        case .unsupported:
            showNotice(
                title: "\(scenario.tileCaption) · 暂不支持",
                details: state.unsupportedReason(for: scenario),
                glyph: "desktopcomputer",
                tint: .secondaryLabelColor
            )
        case .recovery:
            showRecoveryCard(state.snapshot)
        case .remaining, .confirm:
            let todo = state.remainingSteps(for: scenario)
            guard let first = todo.first else { return }
            let action = state.nextAction(for: first)
            let done = state.completedCount(for: scenario)
            let total = state.totalSteps(for: scenario)
            let progressText = done > 0 ? "（已完成 \(done)/\(total) 步）" : "（共 \(total) 步）"

            let showCDNFooter = (scenario == .appleIntelligence && state.shouldShowAppleCDNNotice)
            let body = presentPopover(width: 468, height: showCDNFooter ? 264 : 228)
            body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
            body.addText("\(scenario.tileCaption) · 差 \(todo.count) 步", 82, 16, 336, 24, size: 17, weight: .semibold, alignment: .left)
            body.addText(action.summary + " " + progressText, 82, 42, 364, 44, size: 12.5, secondary: true, alignment: .left)

            let aiTile = makeChoiceTile("一键交给 AI 全搞定", symbol: "sparkles", primary: true) { [weak self] _ in
                self?.handoffToAI(scenario)
            }
            let ownLabel = (first.isManualCheckable && todo.count == 1) ? "我花 30 秒自己点" : "软件内直接搞定"
            let ownTile = makeChoiceTile(ownLabel, symbol: "wand.and.stars", primary: false) { [weak self] _ in
                self?.openManualStep(scenario)
            }

            let group = FlippedView(frame: NSRect(x: 0, y: 0, width: 432, height: 112))
            group.place(aiTile, 0, 0, 211, 112)
            group.place(ownTile, 221, 0, 211, 112)
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectContainerView()
                glass.spacing = 6
                glass.contentView = group
                body.place(glass, 18, 98, 432, 112)
            } else {
                body.place(group, 18, 98, 432, 112)
            }
            if showCDNFooter {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let footerLabel: String
                let footerTint: NSColor
                if cdn.status.isSlowProxied {
                    footerLabel = "模型 CDN 误走慢速代理（易卡 13%）· 点此提速"
                    footerTint = .systemOrange
                } else if spd.hostsSpeedupActive {
                    footerLabel = "Apple CDN 临时加速生效中 · 点此查看或还原"
                    footerTint = .systemBlue
                } else {
                    footerLabel = "检测到正在下载 \(spd.activeUAFDownloadCount) 项模型 · 查看 CDN 加速"
                    footerTint = .controlAccentColor
                }
                let cdnBtn = LaunchActionButton(footerLabel, symbol: "bolt.horizontal.circle.fill", symbolTint: footerTint) { [weak self] _ in
                    self?.showAppleCDNSpeedupModal()
                }
                cdnBtn.font = .systemFont(ofSize: 12, weight: .medium)
                body.place(cdnBtn, 18, 220, 432, 30)
            }
            window.makeFirstResponder(aiTile)
        }
    }

    private func openManualStep(_ scenario: ScenarioID) {
        guard let state else { return }
        guard scenario != .devAndSafety, let step = state.remainingSteps(for: scenario).first else {
            openTile(scenario)
            return
        }
        let action = state.nextAction(for: step)
        let done = state.completedCount(for: scenario)
        let total = state.totalSteps(for: scenario)
        let hasExtra = action.canCopyProxyAI || action.canRefreshPCC
        let height: CGFloat = hasExtra ? 268 : 228

        let body = presentPopover(width: 434, height: height)
        body.addText("\(scenario.tileCaption) · 第 \(step.number)/\(total) 步", 38, 18, 358, 26, size: 17, weight: .semibold)
        let subHint = done > 0 ? "已完成 \(done) 步已自动跳过" : "全程无需跳转外部项目"
        body.addText(subHint, 24, 44, 386, 18, size: 11.5, secondary: true)
        body.addText(action.summary, 22, 68, 390, 46, size: 13)

        let btnSymbol: String
        switch action.destination {
        case .builtInLocation: btnSymbol = "location.fill"
        case .builtInSwitchRegionToUS: btnSymbol = "globe"
        case .builtInResetMapsCache: btnSymbol = "trash.circle"
        case .builtInRegionSpoofInstall, .builtInRegionSpoofRefresh: btnSymbol = "bolt.shield.fill"
        case .builtInRecoveryGuide: btnSymbol = "list.number"
        case .copyBootArgsCleanup: btnSymbol = "terminal"
        case .settings: btnSymbol = "gearshape"
        case .networkApp: btnSymbol = "network"
        }

        body.place(
            LaunchActionButton(action.buttonLabel, symbol: btnSymbol, primary: true) { [weak self] _ in
                self?.performDestination(action.destination, for: scenario)
            },
            79, 122, 276, 36
        )

        body.place(
            LaunchActionButton(
                step.isManualCheckable ? "我已确认完成" : "我改好了，重新检测",
                symbol: step.isManualCheckable ? "checkmark" : "arrow.clockwise"
            ) { [weak self] _ in
                guard let self else { return }
                if step.isManualCheckable {
                    var updated = state.manualConfirmed
                    updated.insert(step.id)
                    self.defaults.set(Array(updated), forKey: self.manualDoneKey)
                    let prev = self.state
                    self.apply(snapshot: state.snapshot, confirmed: updated)
                    if self.state?.remainingSteps(for: scenario).isEmpty == true,
                       let milestone = self.consumeUnlockMilestone(previous: prev) {
                        self.showStarSupportModal(context: milestone)
                    } else {
                        self.openManualStep(scenario)
                    }
                } else {
                    self.refreshAll(resume: scenario)
                }
            },
            79, 166, 276, 35
        )

        if hasExtra {
            if action.canCopyProxyAI && action.canRefreshPCC {
                body.place(
                    LaunchActionButton("不会配？让 AI 改代理", symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    26, 212, 188, 32
                )
                body.place(
                    LaunchActionButton("刷新 PCC 服务", symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    220, 212, 188, 32
                )
            } else if action.canCopyProxyAI {
                body.place(
                    LaunchActionButton("不会配代理？一键让 AI 帮我改好", symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    79, 212, 276, 32
                )
            } else if action.canRefreshPCC {
                body.place(
                    LaunchActionButton("刷新 Siri / PCC 服务", symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    79, 212, 276, 32
                )
            }
        }
    }

    // MARK: - Built-In CH/A Recovery Guide & One-Click RegionSpoof Flow

    private func showRecoveryModeGuideModal(for scenario: ScenarioID) {
        let body = presentPopover(width: 486, height: 296)
        body.addText("国行解锁前 · 恢复模式 3 步（仅需做 1 次）", 34, 16, 418, 24, size: 16, weight: .semibold)
        let steps = """
        1. 关机后长按电源键进入「选项」→ 顶部菜单栏「实用工具 → 启动安全性实用工具」→ 选「降低安全性」，勾选「允许用户管理来自被认可开发者的内核扩展」。
        2. 在同一次恢复模式打开「终端」，执行下面这行命令（顺序不能反）：
           csrutil enable --without kext
        3. 输入 reboot 重启回到桌面，再次点这里就能直接「一键安装国行区码解锁」。
        """
        body.addText(steps, 22, 48, 442, 134, size: 12.5, alignment: .left)
        body.addText("提示：放行第三方扩展后本机将无法运行 iPhone/iPad 版 App，随时可在「安全回退」一键卸载还原。", 22, 184, 442, 32, size: 11.5, secondary: true, alignment: .left)

        body.place(
            LaunchActionButton("复制恢复模式命令", symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard("csrutil enable --without kext") == true {
                    sender.title = "已复制命令"
                }
            },
            24, 226, 212, 34
        )
        body.place(
            LaunchActionButton("我已重启，重新检测", symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll(resume: scenario)
            },
            250, 226, 212, 34
        )
        body.place(
            LaunchActionButton("已放行 SIP？直接尝试一键安装", symbol: "bolt.shield") { [weak self] _ in
                self?.confirmAndRunRegionSpoof(.install, for: scenario)
            },
            108, 264, 270, 24
        )
    }

    private func confirmAndRunRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let title: String
        let desc: String
        let btnTitle: String
        switch command {
        case .install:
            title = "一键安装国行区码解锁"
            desc = "将安装内置的 RegionSpoof.kext（开源项目 enableMacosAI，Apache-2.0），在系统层面把国行 CH/A 伪装为 LL/A。\n\n注意：启用第三方扩展后无法在本机打开 iOS App，随时可在「安全回退」一键卸载。"
            btnTitle = "确认并输入密码安装"
        case .refresh:
            title = "一键刷新 Apple 智能资格"
            desc = "将在不改动 SIP 的前提下，重新计算本机 Apple 智能资格缓存。"
            btnTitle = "确认刷新"
        case .uninstall:
            title = "一键卸载国行区码解锁"
            desc = "将移除 RegionSpoof.kext 与开机自启守护进程；重启 Mac 后恢复原厂状态（如需重开完整 SIP 可在恢复模式执行 csrutil enable）。"
            btnTitle = "确认卸载"
        default:
            title = "执行操作"
            desc = "需要管理员授权执行。"
            btnTitle = "继续"
        }

        showNotice(
            title: title,
            details: desc,
            glyph: command == .uninstall ? "trash.circle.fill" : "bolt.shield.fill",
            tint: command == .uninstall ? .systemOrange : .controlAccentColor,
            primaryTitle: btnTitle,
            primaryAction: { [weak self] in
                self?.executeRegionSpoof(command, for: scenario)
            },
            secondaryTitle: "取消",
            secondaryAction: { [weak self] in
                self?.dismissOverlay()
            }
        )
    }

    private func executeRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        busyOperation = true
        showBusyModal(
            title: command == .uninstall ? "正在卸载区码解锁…" : "正在运行内置解锁组件…",
            detail: "请在弹出的系统密码窗口完成授权，完成后自动显示结果。"
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInRegionSpoofRunner.run(command)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .succeeded(let summary, let log):
                    self.showNotice(
                        title: "已完成！",
                        details: summary,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: "刷新启动台",
                        primaryAction: { [weak self] in self?.refreshAll() },
                        secondaryTitle: "查看日志",
                        secondaryAction: { [weak self] in self?.showDocument(title: "执行日志", text: log) }
                    )
                case .needsPrivacyApproval(let summary, let log):
                    self.showNotice(
                        title: "请去系统设置点一次「允许」",
                        details: summary,
                        glyph: "hand.raised.fill",
                        tint: .systemOrange,
                        primaryTitle: "打开隐私与安全性",
                        primaryAction: { [weak self] in
                            self?.recheckOnReturn = scenario
                            self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?General")
                        },
                        secondaryTitle: "查看日志",
                        secondaryAction: { [weak self] in self?.showDocument(title: "执行日志", text: log) }
                    )
                case .needsRecoveryMode(_, _):
                    self.showRecoveryModeGuideModal(for: scenario ?? .appleIntelligence)
                case .needsReboot(let summary, let log):
                    self.showNotice(
                        title: "已就绪，请重启 Mac",
                        details: summary,
                        glyph: "restart.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: "知道了",
                        primaryAction: { [weak self] in self?.refreshAll() },
                        secondaryTitle: "查看日志",
                        secondaryAction: { [weak self] in self?.showDocument(title: "执行日志", text: log) }
                    )
                case .failed(let message, let log):
                    self.showNotice(
                        title: "未能完成",
                        details: message,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemRed,
                        primaryTitle: "查看完整日志",
                        primaryAction: { [weak self] in self?.showDocument(title: "错误日志", text: log) },
                        secondaryTitle: "关闭",
                        secondaryAction: { [weak self] in self?.dismissOverlay() }
                    )
                }
            }
        }
    }

    // MARK: - Built-In One-Click Location & Recovery Flows

    private func confirmAndApplyBuiltInLocation(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        let extra = switchRegionToUS ? "，并将系统地区切为 US（保留中文界面）" : ""
        showNotice(
            title: "软件内一键切海外定位",
            details: "将直接应用「\(preset.displayName)」定位、锁定国家码 \(preset.countryCode)\(extra) 并清理地图缓存（自动备份原配置，与 MacGPS 备份互通，随时可一键还原）。",
            glyph: "location.fill",
            tint: .controlAccentColor,
            primaryTitle: "确认并输入密码",
            primaryAction: { [weak self] in
                self?.executeBuiltInLocationApply(preset: preset, switchRegionToUS: switchRegionToUS)
            },
            secondaryTitle: "取消",
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func executeBuiltInLocationApply(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        busyOperation = true
        showBusyModal(title: "正在应用海外定位…", detail: "请在系统密码窗口授权，完成后会自动清理地图缓存。")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.apply(preset: preset, switchRegionToUS: switchRegionToUS)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .applied(let detail):
                    self.showNotice(
                        title: "定位已应用 · 请重启 Mac",
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: "刷新检测",
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .restored(let detail):
                    self.showNotice(title: "已恢复", details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: "刷新检测",
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: "定位操作失败", details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func executeBuiltInLocationRestore() {
        busyOperation = true
        showBusyModal(title: "正在恢复原始定位与国家码…", detail: "请在系统密码窗口授权，将自动还原原始备份。")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail), .applied(let detail):
                    self.showNotice(
                        title: "已一键恢复 · 建议重启 Mac",
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: "刷新状态",
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: "刷新状态",
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: "恢复失败", details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func showRecoveryCard(_ snap: SystemEnvironmentSnapshot) {
        let hasKext = snap.hasRegionSpoofKext
        let hasCDNSpeedup = snap.appleCDNSpeedup.hostsSpeedupActive
        let extraCount = (hasKext ? 1 : 0) + (hasCDNSpeedup ? 1 : 0)
        var notes: [String] = []
        if snap.countrydLocked {
            notes.append("国家码已锁定（升级 macOS 前建议先一键恢复）")
        }
        if hasKext {
            notes.append("已安装国行区码扩展（每次系统大版本/Beta 升级后可能需重刷资格；完全还原请先卸载并在恢复模式切回完整安全性）")
        }
        if hasCDNSpeedup {
            notes.append("检测到 /etc/hosts 存在旧版 Apple CDN 临时加速（升级系统或带出门前务必先一键还原）")
        }
        if snap.isBetaOS {
            notes.append("当前为测试版系统（Beta 更新频繁，升级前建议先一键恢复定位）")
        }
        if notes.isEmpty {
            notes.append("当前未检测到国家码锁定、区码扩展或 hosts 临时加速，可安心升级 macOS")
        }
        let noteText = notes.joined(separator: "；") + "。"
        let noteH: CGFloat = noteText.count > 68 ? 64 : 46
        let modalH: CGFloat = 182 + noteH + CGFloat(extraCount) * 42
        let body = presentPopover(width: 432, height: modalH)
        body.addText("安全回退与系统升级准备", 34, 18, 364, 26, size: 17, weight: .semibold)
        body.addText(noteText, 22, 50, 388, noteH, size: 12, secondary: true)

        var y: CGFloat = 58 + noteH
        body.place(
            LaunchActionButton("一键恢复定位与国家码", symbol: "arrow.counterclockwise", primary: true) { [weak self] _ in
                self?.executeBuiltInLocationRestore()
            },
            81, y, 270, 36
        )
        y += 44
        body.place(
            LaunchActionButton("仅重置地图缓存（会重启地图）", symbol: "trash") { [weak self] _ in
                self?.runMapsCacheResetAsync()
            },
            81, y, 270, 34
        )
        if hasCDNSpeedup {
            y += 42
            body.place(
                LaunchActionButton("一键还原 Apple CDN 临时加速", symbol: "bolt.horizontal.circle") { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                81, y, 270, 34
            )
        }
        if hasKext {
            y += 42
            body.place(
                LaunchActionButton("一键卸载国行区码解锁（RegionSpoof）", symbol: "bolt.slash") { [weak self] _ in
                    self?.confirmAndRunRegionSpoof(.uninstall, for: nil)
                },
                81, y, 270, 34
            )
        }
    }

    private func runMapsCacheResetAsync() {
        busyOperation = true
        showBusyModal(title: "正在重置地图缓存…", detail: "将关闭苹果「地图」并清理 GeoServices 缓存，无需管理员密码。")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            BuiltInLocaleHelper.resetGeoServicesCaches()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.showNotice(
                    title: "地图缓存已清理",
                    details: "已重启地图后台并清理 GeoServices 缓存，重新打开苹果「地图」即可生效。",
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: "刷新状态",
                    primaryAction: { [weak self] in self?.refreshAll() }
                )
            }
        }
    }

    private func showAppleCDNSpeedupModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let cdn = state.snapshot.probes.appleCDN
        let spd = state.snapshot.appleCDNSpeedup
        let modalW: CGFloat = 468
        let modalH: CGFloat = 294
        let body = presentPopover(width: modalW, height: modalH)

        let title = spd.hostsSpeedupActive
            ? "Apple 模型下载加速（检测到旧版临时 hosts）"
            : (cdn.status.isSlowProxied ? "Apple 模型下载卡 13%？配置直连提速" : "Apple 模型下载 CDN 状态")
        body.addText(title, 34, 16, modalW - 68, 24, size: 16, weight: .semibold)

        let dlNote = spd.activeUAFDownloadCount > 0 ? " · 正在下载 \(spd.activeUAFDownloadCount) 项模型" : ""
        let statusText = "updates.cdn-apple.com：\(cdn.status.shortText)\(dlNote)"
        let statusTint: NSColor = cdn.status.isSlowProxied ? .systemOrange : (cdn.status.isFast ? .systemGreen : .secondaryLabelColor)
        let pill = GlassBadgePill(text: statusText, tint: statusTint, fontSize: 11)
        let pillW = min(modalW - 44, max(200, pill.fittingSize.width + 12))
        body.place(pill, ((modalW - pillW) / 2).rounded(), 48, pillW, 22)

        let explain = """
        基础 Siri 本身可用；Apple 智能卡在 13% 通常是数 GB 大模型静态域名 updates.cdn-apple.com 被旁路由或全局代理误送往海外慢节点所致。
        • 推荐方案（永久治本、换网无忧）：在代理规则置顶 DOMAIN-SUFFIX,cdn-apple.com,DIRECT，并在 Mihomo fake-ip-filter 追加 +.cdn-apple.com（资格/Siri/PCC 仍走外区）。
        • 安全说明：为避免带电脑出门换网或卸载软件后影响 macOS 系统更新，本版本不再硬写 /etc/hosts；若曾启用过旧版临时 hosts 加速，可直接点下方一键还原。
        """
        body.addText(explain, 22, 80, modalW - 44, 114, size: 11.5, secondary: true, alignment: .left)

        let btnW: CGFloat = 206
        if spd.hostsSpeedupActive {
            body.place(
                LaunchActionButton("一键还原临时 CDN 加速", symbol: "arrow.uturn.backward.circle", primary: true) { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton("复制直连规则（长期治本）", symbol: "doc.on.doc") { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = "已复制直连规则"
                        FloatingPasteHUD.shared.show(message: "已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 规则", symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                    }
                },
                240, 204, btnW, 34
            )
        } else {
            body.place(
                LaunchActionButton("复制直连规则（长期治本）", symbol: "doc.on.doc", primary: true) { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = "已复制直连规则"
                        FloatingPasteHUD.shared.show(message: "已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 规则", symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                    }
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton("让 AI 帮我配好直连规则", symbol: "sparkles") { [weak self] _ in
                    self?.handoffProxyToAI(for: .appleIntelligence)
                },
                240, 204, btnW, 34
            )
        }
        body.place(
            LaunchActionButton("改完规则后，重新测速检测", symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll()
            },
            22, 246, modalW - 44, 32
        )
    }

    private func executeAppleCDNSpeedupRestore() {
        busyOperation = true
        showBusyModal(title: "正在还原 Apple CDN 临时加速…", detail: "请授权管理员密码，将清理 /etc/hosts 标记与临时路由。")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInAppleCDNSpeedupRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail):
                    self.showNotice(
                        title: "已还原 Apple CDN 设置",
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: "刷新状态",
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: "还原失败", details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    // MARK: - AI Handoff

    private func handoffToAI(_ scenario: ScenarioID?) {
        guard !checking, let state, let prompt = state.buildAIHandoff(for: scenario) else {
            NSSound.beep()
            return
        }
        let compact = state.buildCompactAIHandoff(for: scenario)
        let subtitle = isAutoPasteEnabled
            ? "指令已复制；支持直填的 AI 会自动填入，其余桌面 AI 打开后自动 ⌘V 粘贴（不自动发送）。"
            : "指令已复制；支持直填的 AI 会自动填入，其余可开启下方「自动 ⌘V」或打开后按 ⌘V 粘贴。"
        presentAIHandoffCopiedModal(
            title: scenario.map { "\($0.tileCaption)待办已复制" } ?? "已打包 \(state.pendingScenarios.count) 项待办",
            subtitle: subtitle,
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func handoffProxyToAI(for scenario: ScenarioID) {
        guard let state else { return }
        let prompt = CompanionPromptGenerator.aiProxyAutoConfigPrompt(
            snapshot: state.snapshot,
            focusScenario: scenario,
            appVersion: appVersionString
        )
        let compact = state.buildCompactAIHandoff(for: scenario)
        presentAIHandoffCopiedModal(
            title: "「让 AI 帮改代理」指令已复制",
            subtitle: "点选下方任一 AI 发给它即可；它会先备份配置再帮你安全改好。",
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func copyTroubleshootingFallback(for scenario: ScenarioID) {
        guard let state else { return }
        let prompt = CompanionPromptGenerator.aiTroubleshootingPrompt(
            snapshot: state.snapshot,
            focusScenario: scenario,
            appVersion: appVersionString
        )
        let compact = state.buildCompactAIHandoff(for: scenario)
        presentAIHandoffCopiedModal(
            title: "\(scenario.tileCaption)排障提示词已复制",
            subtitle: "自动检测已通过，若实际使用仍异常，点下方任一 AI 发给它即可深度排查。",
            prompt: prompt,
            compactPrompt: compact
        )
    }

    private func presentAIHandoffCopiedModal(title: String, subtitle: String, prompt: String, compactPrompt: String) {
        guard copyToPasteboard(prompt) else { return }
        let cachedPath = AIHandoffPayloadBuilder.writePromptCache(prompt)
        let desktopApps = AIAssistantCatalog.discoverDesktopTargets()
        let primaryDesktop = Array(desktopApps.prefix(4))
        let overflowDesktop = Array(desktopApps.dropFirst(4))

        let hasDesktop = !primaryDesktop.isEmpty
        let webRowY: CGFloat = hasDesktop ? 148 : 86
        let modalW: CGFloat = 486
        let modalH: CGFloat = hasDesktop ? 284 : 222

        let body = presentPopover(width: modalW, height: modalH)
        body.addText(title, 34, 16, modalW - 68, 25, size: 17, weight: .semibold)
        body.addText(subtitle, 22, 43, modalW - 44, 34, size: 12, secondary: true)

        let statusLine = body.addText(
            "完整指令已复制到剪贴板，点选下方任意 AI 立即交给它处理。",
            20, webRowY + 60, modalW - 40, 18,
            size: 11.5, secondary: true
        )

        let launch: (ResolvedAITarget) -> Void = { [weak self] target in
            self?.launchAssistant(
                target,
                fullPrompt: prompt,
                compactPrompt: compactPrompt,
                cachedPromptPath: cachedPath,
                statusLine: statusLine
            )
        }

        if hasDesktop {
            body.addText("本机已装 AI", 22, 82, 220, 16, size: 11, weight: .medium, secondary: true, alignment: .left)
            let count = primaryDesktop.count
            let gap: CGFloat = 8
            let rowW: CGFloat = modalW - 44
            let btnW = floor((rowW - gap * CGFloat(count - 1)) / CGFloat(count))
            let startX = (modalW - (btnW * CGFloat(count) + gap * CGFloat(count - 1))) / 2
            for (i, target) in primaryDesktop.enumerated() {
                let icon = target.appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                let btn = LaunchActionButton(
                    target.shortLabel,
                    symbol: icon == nil ? target.symbolName : nil,
                    appIcon: icon,
                    primary: target.id == selectedTargetID
                ) { _ in
                    launch(target)
                }
                btn.font = .systemFont(ofSize: 12, weight: .medium)
                btn.toolTip = target.buttonToolTip
                body.place(btn, startX + (btnW + gap) * CGFloat(i), 102, btnW, 34)
            }
        }

        body.addText("网页版与更多 AI", 22, webRowY, 240, 16, size: 11, weight: .medium, secondary: true, alignment: .left)
        let featuredWebIDs: [AITargetID] = [.geminiWeb, .deepseekWeb, .chatgptWeb]
        let featuredWeb = featuredWebIDs.compactMap { AIAssistantCatalog.resolveTarget(id: $0) }
        let extraWeb = AIAssistantCatalog.webTargets.filter { !featuredWebIDs.contains($0.id) }

        let webCols = featuredWeb.count + 1
        let webGap: CGFloat = 8
        let webBtnW = floor(((modalW - 44) - webGap * CGFloat(webCols - 1)) / CGFloat(webCols))
        let webStartX = (modalW - (webBtnW * CGFloat(webCols) + webGap * CGFloat(webCols - 1))) / 2

        for (i, target) in featuredWeb.enumerated() {
            let btn = LaunchActionButton(
                target.shortLabel,
                symbol: target.symbolName,
                primary: target.id == selectedTargetID
            ) { _ in
                launch(target)
            }
            btn.font = .systemFont(ofSize: 12, weight: .medium)
            btn.toolTip = target.buttonToolTip
            body.place(btn, webStartX + (webBtnW + webGap) * CGFloat(i), webRowY + 20, webBtnW, 34)
        }

        let moreAIBtn = LaunchActionButton("更多 AI ▾", symbol: "ellipsis.circle") { [weak self] sender in
            self?.showMoreAITargetsMenu(
                anchor: sender,
                overflowDesktop: overflowDesktop,
                extraWeb: extraWeb,
                onSelect: launch
            )
        }
        moreAIBtn.font = .systemFont(ofSize: 12, weight: .medium)
        moreAIBtn.toolTip = "Kimi、MiniMax、豆包、腾讯元宝、通义千问、智谱清言、Claude、Grok、Perplexity 以及本机其他 AI 应用"
        body.place(moreAIBtn, webStartX + (webBtnW + webGap) * CGFloat(featuredWeb.count), webRowY + 20, webBtnW, 34)

        let bottomY = webRowY + 86
        body.place(
            LaunchActionButton("查看 / 复制全文", symbol: "doc.text") { [weak self] _ in
                self?.showDocument(title: "AI 代办指令预览", text: prompt)
            },
            22, bottomY, 138, 32
        )

        let autoPasteBtn = LaunchActionButton(
            isAutoPasteEnabled ? "自动 ⌘V：开" : "自动 ⌘V：关",
            symbol: "keyboard"
        ) { [weak self] sender in
            self?.toggleAutoPaste(feedbackLabel: statusLine, button: sender)
        }
        autoPasteBtn.font = .systemFont(ofSize: 12, weight: .medium)
        autoPasteBtn.toolTip = "开启后，打开不支持协议直传的桌面 AI 时自动粘贴提示词（需授一次辅助功能权限，绝不自动发送）"
        body.place(autoPasteBtn, 168, bottomY, 140, 32)

        let prefTitle: String = {
            guard let resolved = resolveSelectedTarget(desktopApps: desktopApps) else {
                return "默认打开：仅复制 ▾"
            }
            return "默认：\(resolved.shortLabel) ▾"
        }()
        let prefBtn = LaunchActionButton(prefTitle, symbol: "bolt.circle") { [weak self] sender in
            guard let self else { return }
            let menu = self.buildPreferredAIMenu { newID in
                if let resolved = self.resolveSelectedTarget(desktopApps: desktopApps), newID != nil {
                    sender.title = "默认：\(resolved.shortLabel) ▾"
                } else {
                    sender.title = "默认打开：仅复制 ▾"
                }
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
        }
        prefBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(prefBtn, 316, bottomY, 148, 32)

        if let prefTarget = resolveSelectedTarget(desktopApps: desktopApps) {
            launch(prefTarget)
        }
    }

    private func pickCustomDesktopAI(onPicked: @escaping (ResolvedAITarget) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "选择本机其他 AI 应用"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: customAIAppPathKey)
        if let target = AIAssistantCatalog.customDesktopTarget(appPath: url.path) {
            onPicked(target)
        }
    }

    private func showMoreAITargetsMenu(
        anchor: NSButton,
        overflowDesktop: [ResolvedAITarget],
        extraWeb: [ResolvedAITarget],
        onSelect: @escaping (ResolvedAITarget) -> Void
    ) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hasExtraDesktop = !overflowDesktop.isEmpty || customDesktopTarget != nil
        if hasExtraDesktop {
            let hdr = NSMenuItem(title: "本机其他已装 AI", action: nil, keyEquivalent: "")
            hdr.isEnabled = false
            menu.addItem(hdr)
            var seen = Set<String>()
            for target in overflowDesktop {
                if let p = target.appURL?.resolvingSymlinksInPath().standardizedFileURL.path { seen.insert(p) }
                let item = MenuClosureItem(target.menuTitle) { onSelect(target) }
                if let url = target.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
            if let custom = customDesktopTarget,
               let p = custom.appURL?.resolvingSymlinksInPath().standardizedFileURL.path,
               !seen.contains(p) {
                let item = MenuClosureItem(custom.menuTitle) { onSelect(custom) }
                if let url = custom.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                menu.addItem(item)
            }
        }
        menu.addItem(MenuClosureItem("选择本机其他 AI 应用…") { [weak self] in
            self?.pickCustomDesktopAI { target in onSelect(target) }
        })
        menu.addItem(.separator())

        let webHdr = NSMenuItem(title: "更多网页版 AI", action: nil, keyEquivalent: "")
        webHdr.isEnabled = false
        menu.addItem(webHdr)
        for target in extraWeb {
            menu.addItem(MenuClosureItem(target.menuTitle) { onSelect(target) })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.minY), in: anchor)
    }

    private func buildPreferredAIMenu(onChange: ((AITargetID?) -> Void)?) -> NSMenu {
        let aiSub = NSMenu(title: "复制后自动打开 AI")
        aiSub.autoenablesItems = false
        let current = selectedTargetID

        let copyOnly = MenuClosureItem("仅复制到剪贴板（弹出选择面板）") { [weak self] in
            self?.setSelectedTargetID(nil)
            onChange?(nil)
        }
        copyOnly.state = (current == nil) ? .on : .off
        aiSub.addItem(copyOnly)

        let desktopApps = AIAssistantCatalog.discoverDesktopTargets()
        if !desktopApps.isEmpty || customDesktopTarget != nil {
            aiSub.addItem(.separator())
            let hdr = NSMenuItem(title: "本机已装 AI", action: nil, keyEquivalent: "")
            hdr.isEnabled = false
            aiSub.addItem(hdr)
            var seen = Set<String>()
            for target in desktopApps {
                if let p = target.appURL?.resolvingSymlinksInPath().standardizedFileURL.path { seen.insert(p) }
                let item = MenuClosureItem(target.menuTitle) { [weak self] in
                    self?.setSelectedTargetID(target.id)
                    onChange?(target.id)
                }
                if let url = target.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                item.state = (current == target.id) ? .on : .off
                aiSub.addItem(item)
            }
            if let custom = customDesktopTarget,
               let p = custom.appURL?.resolvingSymlinksInPath().standardizedFileURL.path,
               !seen.contains(p) {
                let item = MenuClosureItem(custom.menuTitle) { [weak self] in
                    self?.setSelectedTargetID(.customDesktop)
                    onChange?(.customDesktop)
                }
                if let url = custom.appURL {
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    item.image = icon
                }
                item.state = (current == .customDesktop) ? .on : .off
                aiSub.addItem(item)
            }
        }
        aiSub.addItem(MenuClosureItem("选择本机其他 AI 应用…") { [weak self] in
            self?.pickCustomDesktopAI { _ in
                self?.setSelectedTargetID(.customDesktop)
                onChange?(.customDesktop)
            }
        })

        aiSub.addItem(.separator())
        let webHdr = NSMenuItem(title: "网页版 AI", action: nil, keyEquivalent: "")
        webHdr.isEnabled = false
        aiSub.addItem(webHdr)
        for target in AIAssistantCatalog.webTargets {
            let item = MenuClosureItem(target.menuTitle) { [weak self] in
                self?.setSelectedTargetID(target.id)
                onChange?(target.id)
            }
            item.state = (current == target.id) ? .on : .off
            aiSub.addItem(item)
        }
        aiSub.addItem(.separator())
        let autoPasteItem = MenuClosureItem("桌面 AI 打开后自动 ⌘V 粘贴（不自动发送）") { [weak self] in
            self?.toggleAutoPaste()
        }
        autoPasteItem.state = isAutoPasteEnabled ? .on : .off
        aiSub.addItem(autoPasteItem)
        return aiSub
    }

    // MARK: - Actions & Utilities

    @discardableResult
    private func copyToPasteboard(_ text: String) -> Bool {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            showDocument(title: "未能自动复制，请手动全选复制", text: text)
            return false
        }
        return true
    }

    private func showDocument(title: String, text: String) {
        let body = presentPopover(width: 520, height: 306)
        body.addText(title, 36, 14, 448, 24, size: 15.5, weight: .semibold)
        let scroll = body.place(NSScrollView(), 16, 48, 488, 198)
        scroll.hasVerticalScroller = true
        let tv = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        tv.textContainerInset = NSSize(width: 8, height: 8)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.string = text
        scroll.documentView = tv
        body.place(LaunchActionButton("一键复制", symbol: "doc.on.doc", primary: true) { [weak self] sender in
            if self?.copyToPasteboard(text) == true { sender.title = "已复制" }
        }, 197, 258, 126, 34)
    }

    private func starBadgeAppearance(for context: StarPromptContext) -> (text: String, tint: NSColor) {
        switch context {
        case .onboardingNetworkCheck, .manualSupport:
            let tint: NSColor
            switch gitHubStatus {
            case .checking: tint = .secondaryLabelColor
            case .reachable: tint = .systemGreen
            case .unreachable: tint = .systemOrange
            }
            return (gitHubStatus.badgeText(cachedStars: cachedGitHubStars), tint)
        case .aiUnlocked, .allUnlocked:
            if let stars = cachedGitHubStars, stars > 0 {
                return ("GitHub · yushu-ing/MacOverseas · \(stars) Stars", .systemOrange)
            }
            return ("GitHub · yushu-ing/MacOverseas", .systemOrange)
        }
    }

    private func updateStarRepoBadgeUI() {
        guard let badge = starRepoBadge, let ctx = activeStarContext else { return }
        let (text, tint) = starBadgeAppearance(for: ctx)
        badge.setLoading(gitHubStatus == .checking && (ctx == .onboardingNetworkCheck || ctx == .manualSupport))
        badge.update(text: text, tint: tint, width: 200...(starBadgeModalWidth - 40), centered: true)
    }

    private func probeGitHubConnectivity(force: Bool = false) {
        if !force {
            if case .reachable = gitHubStatus, cachedGitHubStars != nil { return }
        }
        gitHubProbeToken += 1
        let token = gitHubProbeToken
        gitHubStatus = .checking
        updateStarRepoBadgeUI()

        guard let apiURL = URL(string: LocalSystemInspector.projectStarAPIURL) else { return }
        var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
        let started = CFAbsoluteTimeGetCurrent()

        URLSession.shared.dataTask(with: req) { [weak self] data, response, err in
            let ms = max(1, Int((CFAbsoluteTimeGetCurrent() - started) * 1000))
            if let http = response as? HTTPURLResponse, (200...499).contains(http.statusCode) {
                let stars: Int? = {
                    guard http.statusCode == 200, let data,
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                    return json["stargazers_count"] as? Int
                }()
                DispatchQueue.main.async {
                    guard let self, token == self.gitHubProbeToken else { return }
                    if let stars { self.cachedGitHubStars = stars }
                    self.gitHubStatus = .reachable(latencyMs: ms, stars: stars ?? self.cachedGitHubStars)
                    self.updateStarRepoBadgeUI()
                }
                return
            }

            // Fallback: HEAD github.com repo page (handles api.github.com blocks/timeouts separately)
            guard let webURL = URL(string: LocalSystemInspector.projectHomeURL) else { return }
            var headReq = URLRequest(url: webURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
            headReq.httpMethod = "HEAD"
            headReq.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
            let headStart = CFAbsoluteTimeGetCurrent()
            URLSession.shared.dataTask(with: headReq) { [weak self] _, webResp, webErr in
                let headMs = max(1, Int((CFAbsoluteTimeGetCurrent() - headStart) * 1000))
                DispatchQueue.main.async {
                    guard let self, token == self.gitHubProbeToken else { return }
                    if let http = webResp as? HTTPURLResponse, (200...499).contains(http.statusCode) {
                        self.gitHubStatus = .reachable(latencyMs: headMs, stars: self.cachedGitHubStars)
                    } else {
                        let reason = webErr?.localizedDescription ?? err?.localizedDescription ?? "连接超时"
                        self.gitHubStatus = .unreachable(detail: reason)
                    }
                    self.updateStarRepoBadgeUI()
                }
            }.resume()
        }.resume()
    }

    private func openGitHubStarPage(
        urlString: String = LocalSystemInspector.projectHomeURL,
        hudMessage: String = "已打开 GitHub 项目页，点一下右上角 Star 即可支持作者"
    ) {
        defaults.set(true, forKey: hasStarredKey)
        defaults.set(true, forKey: seenOnboardingStarKey)
        starButton.updateAppearance(title: "感谢鼓励", symbol: "star.fill", symbolTint: .systemOrange)
        openExternalURL(urlString)
        dismissOverlay()
        FloatingPasteHUD.shared.show(
            message: hudMessage,
            symbol: "star.fill",
            tint: .systemOrange
        )
    }

    private func showProxyCleanlinessModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let report = state.cleanlinessReport
        let modalW: CGFloat = 486
        let modalH: CGFloat = 356
        let body = presentPopover(width: modalW, height: modalH)

        let tint = cleanlinessTint(for: report.grade)
        let emblem = NSImageView()
        emblem.image = NSImage(systemSymbolName: report.grade.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 30, weight: .semibold))
        emblem.contentTintColor = tint
        body.place(emblem, 20, 14, 40, 40)

        body.addText("网络纯净度 · \(report.headline)", 68, 13, 366, 24, size: 16.5, weight: .bold, alignment: .left)
        let subField = body.addText(report.subtitle, 68, 39, 396, 18, size: 11.5, secondary: true, alignment: .left)
        subField.lineBreakMode = .byTruncatingTail
        subField.maximumNumberOfLines = 1

        let metrics = Array(report.metrics.prefix(6))
        let colGap: CGFloat = 10
        let rowGap: CGFloat = 7
        let cellW: CGFloat = (modalW - 40 - colGap) / 2
        let cellH: CGFloat = 42
        for (idx, metric) in metrics.enumerated() {
            let col = idx % 2
            let row = idx / 2
            let cell = CleanlinessMetricTileView(metric: metric)
            body.place(cell, 20 + CGFloat(col) * (cellW + colGap), 66 + CGFloat(row) * (cellH + rowGap), cellW, cellH)
        }

        // Compact 1-row Apple Model CDN (updates.cdn-apple.com) strip
        let cdn = state.snapshot.probes.appleCDN
        let spd = state.snapshot.appleCDNSpeedup
        let cdnStripText: String
        let cdnStripStatus: CheckItemStatus
        let cdnActionTitle: String
        let cdnAction: (NSButton) -> Void
        if spd.hostsSpeedupActive {
            cdnStripText = "Apple 模型下载：临时加速中（\(cdn.status.shortText)）"
            cdnStripStatus = .info
            cdnActionTitle = "管理 / 还原"
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        } else if cdn.status.isSlowProxied {
            cdnStripText = "Apple 模型下载：\(cdn.status.shortText)（易卡 13%）"
            cdnStripStatus = .warning
            cdnActionTitle = "提速 / 规则"
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        } else if cdn.status.isFast {
            cdnStripText = "Apple 模型下载：\(cdn.status.shortText)"
            cdnStripStatus = .pass
            cdnActionTitle = "复制直连规则"
            cdnAction = { [weak self] sender in
                guard let self else { return }
                if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                    sender.title = "已复制规则"
                    FloatingPasteHUD.shared.show(message: "已复制 DOMAIN-SUFFIX,cdn-apple.com,DIRECT 直连规则", symbol: "doc.on.clipboard.fill", tint: .systemGreen)
                }
            }
        } else {
            cdnStripText = "Apple 模型下载：\(cdn.status.shortText)"
            cdnStripStatus = .fail
            cdnActionTitle = "提速 / 规则"
            cdnAction = { [weak self] _ in self?.showAppleCDNSpeedupModal() }
        }
        let cdnStrip = AppleCDNStatusStripView(
            text: cdnStripText,
            status: cdnStripStatus,
            actionTitle: cdnActionTitle,
            onAction: cdnAction
        )
        body.place(cdnStrip, 20, 214, modalW - 40, 34)

        let adviceField = body.addText(report.advice, 22, 254, modalW - 44, 44, size: 11.5, secondary: true, alignment: .left)
        adviceField.maximumNumberOfLines = 3

        let btnY: CGFloat = 308
        let btnW: CGFloat = 144
        body.place(
            LaunchActionButton("重新测速体检", symbol: "arrow.clockwise", primary: true) { [weak self] _ in
                self?.refreshAll(openCleanliness: true)
            },
            20, btnY, btnW, 34
        )
        body.place(
            LaunchActionButton("复制脱敏报告", symbol: "doc.on.doc") { [weak self] sender in
                guard let self else { return }
                if self.copyToPasteboard(state.sanitizedCleanlinessReport) {
                    sender.title = "已复制报告"
                    FloatingPasteHUD.shared.show(
                        message: "已复制网络纯净度脱敏报告（不含完整 IP 与订阅链接）",
                        symbol: "checkmark.shield.fill",
                        tint: .systemGreen
                    )
                }
            },
            171, btnY, btnW, 34
        )
        body.place(
            LaunchActionButton("让 AI 帮优化", symbol: "sparkles") { [weak self] _ in
                self?.handoffCleanlinessToAI()
            },
            322, btnY, btnW, 34
        )
    }

    private func handoffCleanlinessToAI() {
        guard let state else { return }
        let prompt = state.cleanlinessAIPrompt
        let compact = state.sanitizedCleanlinessReport
        presentAIHandoffCopiedModal(
            title: "网络优化指令已复制",
            subtitle: "点选下方任一 AI，它会基于你的脱敏网络体检帮你排查分流或给出线路建议。",
            prompt: prompt,
            compactPrompt: compact
        )
    }

    func showStarSupportModal(context: StarPromptContext = .manualSupport) {
        let modalW: CGFloat = 456
        let modalH: CGFloat = (context == .onboardingNetworkCheck) ? 292 : 276
        let body = presentPopover(width: modalW, height: modalH)
        activeStarContext = context
        starBadgeModalWidth = modalW

        let glyph: String
        let tint: NSColor
        let titleText: String
        let descText: String
        let primaryLabel: String
        let hudText: String

        switch context {
        case .onboardingNetworkCheck:
            glyph = "star.circle.fill"
            tint = .systemOrange
            titleText = "欢迎使用 Mac外区伴侣 · 先测一下 GitHub"
            descText = "能顺畅打开 GitHub 是解锁 Apple 智能、Apple News 等外区功能的最低海外网络门槛。本项目完全免费开源、用爱发电，点下方即可顺手验网并给项目点颗 Star，为我们持续更新免费黑科技增加动力。"
            primaryLabel = "打开 GitHub 验网并点 Star"
            hudText = "已打开 GitHub：页面能顺利打开即说明基础海外网络达标，顺手点右上角 Star 支持作者"
        case .aiUnlocked:
            glyph = "sparkles"
            tint = .systemGreen
            titleText = "恭喜！Apple 智能（Siri AI）已完美解锁"
            descText = "Apple 智能的全部检测项都已通过，快去体验写作工具、图乐园与新版 Siri 吧。本项目坚持免费开源、用爱发电，点一颗 Star 就是给我们持续维护更新免费黑科技软件最大的动力。"
            primaryLabel = "前往 GitHub 点 Star 支持作者"
            hudText = "已打开 GitHub 项目页，点一下右上角 Star 为我们用爱发电加把劲"
        case .allUnlocked:
            glyph = "checkmark.seal.fill"
            tint = .systemOrange
            titleText = "大满贯！本机全部外区功能已解锁"
            descText = "Apple 智能、ChatGPT 扩展、Apple News、国际版地图等全套外区生态已全部就绪。软件全程免费开源、用爱发电，去 GitHub 点一颗 Star，给我们持续打磨免费黑科技软件增加动力。"
            primaryLabel = "前往 GitHub 点 Star 支持作者"
            hudText = "已打开 GitHub 项目页，感谢你的 Star 支持，我们会持续免费更新"
        case .manualSupport:
            glyph = "star.fill"
            tint = .systemOrange
            titleText = "给作者加个 Star · 用爱发电持续更新"
            descText = "Mac外区伴侣完全免费开源、用爱发电。能顺畅打开 GitHub 也意味着满足外区功能的基础网络门槛——如果它帮到了你，点一颗 Star 就是给我们持续更新免费黑科技软件最大的动力。"
            primaryLabel = "前往 GitHub 给作者点 Star"
            hudText = "已打开 GitHub 项目页，点一下右上角 Star 即可支持作者"
        }

        let img = NSImageView()
        img.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
        img.contentTintColor = tint
        body.place(img, ((modalW - 44) / 2).rounded(), 14, 44, 42)
        body.addText(titleText, 22, 58, modalW - 44, 24, size: 17, weight: .semibold)

        let (badgeText, badgeTint) = starBadgeAppearance(for: context)
        let badge = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 11)
        let badgeW = max(200, min(modalW - 40, badge.fittingSize.width + 12))
        body.place(badge, ((modalW - badgeW) / 2).rounded(), 90, badgeW, 22)
        starRepoBadge = badge
        updateStarRepoBadgeUI()

        let descH: CGFloat = (context == .onboardingNetworkCheck) ? 72 : 62
        body.addText(descText, 26, 118, modalW - 52, descH, size: 12.5, secondary: true)

        let primaryY: CGFloat = (context == .onboardingNetworkCheck) ? 198 : 186
        body.place(
            LaunchActionButton(primaryLabel, symbol: "star.fill", primary: true) { [weak self] _ in
                self?.openGitHubStarPage(hudMessage: hudText)
            },
            24, primaryY, modalW - 48, 36
        )

        let secondaryY = primaryY + 44
        let halfW = floor((modalW - 48 - 10) / 2)
        switch context {
        case .onboardingNetworkCheck:
            let retestBtn = LaunchActionButton("重新检测 GitHub", symbol: "arrow.clockwise") { [weak self] _ in
                self?.probeGitHubConnectivity(force: true)
            }
            retestBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(retestBtn, 24, secondaryY, halfW, 30)

            let skipBtn = LaunchActionButton("先直接体检，稍后再说", symbol: "arrow.right") { [weak self] _ in
                self?.defaults.set(true, forKey: self?.seenOnboardingStarKey ?? "")
                self?.dismissOverlay()
            }
            skipBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(skipBtn, 24 + halfW + 10, secondaryY, halfW, 30)

        case .aiUnlocked, .allUnlocked:
            let copyBtn = LaunchActionButton("复制仓库链接", symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectHomeURL) == true {
                    sender.title = "已复制链接"
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 24, secondaryY, halfW, 30)

            let laterTitle = (context == .allUnlocked) ? "已就绪，先用起来" : "下次再说"
            let laterBtn = LaunchActionButton(laterTitle) { [weak self] _ in
                self?.dismissOverlay()
            }
            laterBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(laterBtn, 24 + halfW + 10, secondaryY, halfW, 30)

        case .manualSupport:
            let copyBtn = LaunchActionButton("复制仓库链接", symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectHomeURL) == true {
                    sender.title = "已复制链接"
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 24, secondaryY, halfW, 30)

            let macGPSStarBtn = LaunchActionButton("顺手给 MacGPS 点 Star", symbol: "location.fill") { [weak self] _ in
                self?.openGitHubStarPage(urlString: LocalSystemInspector.macGPSHomeURL)
            }
            macGPSStarBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(macGPSStarBtn, 24 + halfW + 10, secondaryY, halfW, 30)
        }

        #if !LAUNCHPAD_TEST
        probeGitHubConnectivity(force: context == .onboardingNetworkCheck)
        #endif
    }

    private func showMacGPSModal() {
        let modalW: CGFloat = 446
        let modalH: CGFloat = 266
        let body = presentPopover(width: modalW, height: modalH)
        let installed = state?.snapshot.macGPS ?? LocalSystemInspector.findMacGPSInstallInfo()

        let iconView = NSImageView()
        if let info = installed, FileManager.default.fileExists(atPath: info.path) {
            iconView.image = NSWorkspace.shared.icon(forFile: info.path)
            iconView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            iconView.image = NSImage(systemSymbolName: "location.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 36, weight: .medium))
            iconView.contentTintColor = .systemBlue
        }
        body.place(iconView, ((modalW - 46) / 2).rounded(), 14, 46, 46)
        body.addText("MacGPS · Mac 定位修改", 22, 64, modalW - 44, 24, size: 17, weight: .semibold)

        let badgeText = installed.map { "本机已安装 · \($0.displayLabel)" } ?? "免费开源配套项目 · chuupiAye/macgps"
        let badgeTint: NSColor = installed != nil ? .systemGreen : .systemBlue
        let badge = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 11)
        let badgeW = max(190, min(modalW - 40, badge.fittingSize.width + 12))
        body.place(badge, ((modalW - badgeW) / 2).rounded(), 94, badgeW, 22)

        body.addText(
            "自由在地图选点修改 Mac 系统定位，内置精准大陆与港澳台边界纠偏，支持解析高德 / Apple / Google 分享链接，并与本软件共用同一份安全还原备份。",
            26, 122, modalW - 52, 52,
            size: 12.5, secondary: true
        )

        if installed != nil {
            body.place(
                LaunchActionButton("打开 MacGPS 自由选点", symbol: "location.fill", primary: true) { [weak self] _ in
                    self?.dismissOverlay()
                    self?.openExternalMacGPS()
                },
                24, 180, modalW - 48, 36
            )
        } else {
            body.place(
                LaunchActionButton("前往 GitHub 下载 MacGPS", symbol: "arrow.down.circle.fill", primary: true) { [weak self] _ in
                    self?.dismissOverlay()
                    self?.openExternalURL(LocalSystemInspector.macGPSReleaseURL)
                },
                24, 180, modalW - 48, 36
            )
        }

        let halfW = floor((modalW - 48 - 10) / 2)
        if installed != nil {
            let starGPSBtn = LaunchActionButton("给 MacGPS 点 Star", symbol: "star.fill") { [weak self] _ in
                self?.openGitHubStarPage(
                    urlString: LocalSystemInspector.macGPSHomeURL,
                    hudMessage: "已打开 MacGPS 项目页，点一下右上角 Star 即可支持作者"
                )
            }
            starGPSBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(starGPSBtn, 24, 224, halfW, 30)
        } else {
            let builtInBtn = LaunchActionButton("先用内置一键切美区定位", symbol: "wand.and.stars") { [weak self] _ in
                self?.confirmAndApplyBuiltInLocation(preset: .applePark, switchRegionToUS: false)
            }
            builtInBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(builtInBtn, 24, 224, halfW, 30)
        }

        let copyBtn = LaunchActionButton("复制 MacGPS 链接", symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.macGPSHomeURL) == true {
                sender.title = "已复制链接"
            }
        }
        copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
        body.place(copyBtn, 24 + halfW + 10, 224, halfW, 30)
    }

    func showFeedbackModal() {
        let modalW: CGFloat = 556
        let modalH: CGFloat = 368
        let body = presentPopover(width: modalW, height: modalH)

        body.addText("问题反馈与交流", 22, 14, 460, 24, size: 17, weight: .bold, alignment: .left)
        body.addText(
            "遇到 Bug、检测误报或有功能建议？建议按以下推荐顺序反馈",
            22, 39, 480, 16,
            size: 11.5, secondary: true, alignment: .left
        )

        // 1. Primary recommended channel: GitHub Issue
        let ghCard = FeedbackCardView(cornerRadius: 14, tone: .accent)
        body.place(ghCard, 20, 62, 516, 94)

        ghCard.place(GlassBadgePill(text: "1 · 首选推荐", tint: .controlAccentColor, fontSize: 10), 12, 10, 76, 20)
        ghCard.addText("前往 GitHub 提交 Issue", 96, 10, 232, 20, size: 13.5, weight: .semibold, alignment: .left)
        ghCard.addText("yushu-ing/MacOverseas", 340, 12, 164, 16, size: 11, secondary: true, alignment: .right)
        ghCard.addText(
            "最便于追踪复现步骤与版本修复；建议先点右侧复制脱敏体检报告一并粘贴。",
            12, 34, 492, 16,
            size: 11.5, secondary: true, alignment: .left
        )

        let issueBtn = LaunchActionButton("前往 GitHub 提交 Issue", symbol: "arrow.up.right.square", primary: true) { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.projectNewIssueURL)
            FloatingPasteHUD.shared.show(
                message: "已打开 GitHub Issue 页面，感谢反馈与支持",
                symbol: "exclamationmark.bubble.fill",
                tint: .controlAccentColor
            )
        }
        issueBtn.font = .systemFont(ofSize: 12, weight: .medium)
        ghCard.place(issueBtn, 12, 56, 250, 29)

        if let report = state?.sanitizedReport {
            let copyReportBtn = LaunchActionButton("复制脱敏体检报告", symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(report) == true {
                    sender.title = "已复制脱敏报告"
                    FloatingPasteHUD.shared.show(
                        message: "已复制脱敏体检报告（不含 IP 与坐标），提交 Issue 时直接粘贴即可",
                        symbol: "checkmark.shield.fill",
                        tint: .systemGreen
                    )
                }
            }
            copyReportBtn.font = .systemFont(ofSize: 12, weight: .medium)
            ghCard.place(copyReportBtn, 272, 56, 232, 29)
        } else {
            let copyIssueURLBtn = LaunchActionButton("复制 GitHub Issue 链接", symbol: "doc.on.doc") { [weak self] sender in
                if self?.copyToPasteboard(LocalSystemInspector.projectNewIssueURL) == true {
                    sender.title = "已复制链接"
                }
            }
            copyIssueURLBtn.font = .systemFont(ofSize: 12, weight: .medium)
            ghCard.place(copyIssueURLBtn, 272, 56, 232, 29)
        }

        // 2. Second recommended channel: QQ Channel QR (小宇黑科技 / XiaoyuBoi001)
        let qqCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(qqCard, 20, 166, 252, 138)

        let qqQRImage = FeedbackAssetLoader.qrImage(named: "qr-qq-channel", ext: "png")
        let openQQZoom: () -> Void = { [weak self] in
            self?.showFeedbackQRZoomModal(
                title: "QQ 频道 · \(LocalSystemInspector.feedbackQQChannelName)",
                subtitle: "微信或 QQ 扫一扫加入频道反馈（频道号：\(LocalSystemInspector.feedbackQQChannelID)）",
                image: qqQRImage,
                copyLabel: "复制频道号",
                copyValue: LocalSystemInspector.feedbackQQChannelID
            )
        }
        qqCard.place(FeedbackQRButton(image: qqQRImage, accessibilityLabel: "放大 QQ 频道二维码", action: openQQZoom), 10, 12, 114, 114)
        qqCard.place(GlassBadgePill(text: "2 · 推荐", tint: .systemBlue, fontSize: 9.5), 134, 12, 56, 18)
        qqCard.addText("QQ 频道反馈", 134, 35, 108, 18, size: 13, weight: .semibold, alignment: .left)
        qqCard.addText(LocalSystemInspector.feedbackQQChannelName, 134, 55, 108, 16, size: 11.5, weight: .medium, secondary: true, alignment: .left)
        qqCard.addText("频道号 \(LocalSystemInspector.feedbackQQChannelID)", 134, 72, 108, 16, size: 10.5, secondary: true, alignment: .left)
        let copyQQBtn = LaunchActionButton("复制频道号", symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.feedbackQQChannelID) == true {
                sender.title = "已复制频道号"
                FloatingPasteHUD.shared.show(
                    message: "已复制 QQ 频道号：\(LocalSystemInspector.feedbackQQChannelID)",
                    symbol: "doc.on.clipboard.fill",
                    tint: .systemBlue
                )
            }
        }
        copyQQBtn.font = .systemFont(ofSize: 11, weight: .medium)
        qqCard.place(copyQQBtn, 134, 98, 106, 26)

        // 3. Third channel: WeChat Official Account QR
        let wechatCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(wechatCard, 284, 166, 252, 138)

        let wechatQRImage = FeedbackAssetLoader.qrImage(named: "qr-wechat-mp", ext: "jpg")
        let openWeChatZoom: () -> Void = { [weak self] in
            self?.showFeedbackQRZoomModal(
                title: "微信公众号反馈",
                subtitle: "微信扫一扫关注公众号，直接在后台发消息留言反馈问题",
                image: wechatQRImage,
                copyLabel: nil,
                copyValue: nil
            )
        }
        wechatCard.place(FeedbackQRButton(image: wechatQRImage, accessibilityLabel: "放大微信公众号二维码", action: openWeChatZoom), 10, 12, 114, 114)
        wechatCard.place(GlassBadgePill(text: "3 · 公众号", tint: .systemGreen, fontSize: 9.5), 134, 12, 66, 18)
        wechatCard.addText("微信公众号", 134, 35, 108, 18, size: 13, weight: .semibold, alignment: .left)
        wechatCard.addText("微信扫码关注\n发消息留言反馈", 134, 55, 108, 34, size: 10.5, secondary: true, alignment: .left)
        let zoomWeChatBtn = LaunchActionButton("放大二维码", symbol: "plus.magnifyingglass") { _ in
            openWeChatZoom()
        }
        zoomWeChatBtn.font = .systemFont(ofSize: 11, weight: .medium)
        wechatCard.place(zoomWeChatBtn, 134, 98, 106, 26)

        // 4. Fourth fallback channel: X (Twitter) DM
        let xStrip = FeedbackCardView(cornerRadius: 12, tone: .subtle)
        body.place(xStrip, 20, 314, 516, 40)

        let xBadgeTint = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? NSColor.white.withAlphaComponent(0.82) : NSColor.black.withAlphaComponent(0.65)
        }
        xStrip.place(GlassBadgePill(text: "4 · X 私信", tint: xBadgeTint, fontSize: 10), 12, 10, 68, 20)
        xStrip.addText("\(LocalSystemInspector.feedbackXHandle) · x.com/xiaoyuboi", 88, 11, 212, 18, size: 11.5, secondary: true, alignment: .left)

        let copyXBtn = LaunchActionButton("复制链接", symbol: "doc.on.doc") { [weak self] sender in
            if self?.copyToPasteboard(LocalSystemInspector.feedbackXProfileURL) == true {
                sender.title = "已复制"
            }
        }
        copyXBtn.font = .systemFont(ofSize: 11, weight: .medium)
        xStrip.place(copyXBtn, 308, 7, 88, 26)

        let openXBtn = LaunchActionButton("打开 X 私信", symbol: "arrow.up.right") { [weak self] _ in
            self?.openExternalURL(LocalSystemInspector.feedbackXProfileURL)
            FloatingPasteHUD.shared.show(
                message: "已打开 X 主页（\(LocalSystemInspector.feedbackXHandle)），可发私信联系作者",
                symbol: "paperplane.fill",
                tint: .controlAccentColor
            )
        }
        openXBtn.font = .systemFont(ofSize: 11, weight: .medium)
        xStrip.place(openXBtn, 402, 7, 102, 26)
    }

    private func showFeedbackQRZoomModal(
        title: String,
        subtitle: String,
        image: NSImage?,
        copyLabel: String?,
        copyValue: String?
    ) {
        let modalW: CGFloat = 348
        let modalH: CGFloat = 356
        let body = presentPopover(width: modalW, height: modalH)

        body.addText(title, 34, 14, modalW - 68, 24, size: 16.5, weight: .semibold)
        body.addText(subtitle, 20, 40, modalW - 40, 32, size: 11.5, secondary: true)

        let qrTile = NSView()
        qrTile.wantsLayer = true
        qrTile.layer?.backgroundColor = NSColor.white.cgColor
        qrTile.layer?.cornerRadius = 14
        qrTile.layer?.cornerCurve = .continuous
        qrTile.layer?.borderWidth = 0.75
        qrTile.layer?.borderColor = NSColor.black.withAlphaComponent(0.09).cgColor
        let qrImgView = NSImageView()
        qrImgView.image = image
        qrImgView.imageScaling = .scaleProportionallyUpOrDown
        qrImgView.frame = NSRect(x: 8, y: 8, width: 204, height: 204)
        qrTile.addSubview(qrImgView)
        body.place(qrTile, 64, 78, 220, 220)

        if let copyLabel, let copyValue {
            let backBtn = LaunchActionButton("返回问题反馈", symbol: "chevron.left") { [weak self] _ in
                self?.showFeedbackModal()
            }
            backBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(backBtn, 22, 310, 146, 32)

            let copyBtn = LaunchActionButton(copyLabel, symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard(copyValue) == true {
                    sender.title = "已复制"
                }
            }
            copyBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(copyBtn, 180, 310, 146, 32)
        } else {
            let backBtn = LaunchActionButton("返回问题反馈", symbol: "chevron.left", primary: true) { [weak self] _ in
                self?.showFeedbackModal()
            }
            backBtn.font = .systemFont(ofSize: 12, weight: .medium)
            body.place(backBtn, 94, 310, 160, 32)
        }
    }

    private func showAbout() {
        showNotice(
            title: "Mac外区伴侣 v\(appVersionString)",
            details: "一站式大陆 Mac 外区生态启动台。内置定位/国家码引擎（与 MacGPS 互通）及开源国行区码解锁组件 enableMacosAI（Author: SkyBlue997, Apache-2.0）。",
            glyph: "globe.asia.australia.fill",
            tint: .controlAccentColor,
            primaryTitle: "给作者点 Star",
            primaryAction: { [weak self] in self?.openGitHubStarPage() },
            secondaryTitle: "关闭",
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func performDestination(_ dest: LaunchNextAction.Destination, for scenario: ScenarioID) {
        switch dest {
        case .builtInLocation(let preset, let sw):
            confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: sw)
        case .builtInSwitchRegionToUS:
            let res = BuiltInLocaleHelper.switchRegion(to: "US", defaults: defaults)
            showNotice(
                title: "系统地区已切为美国（保留中文）",
                details: "已免密码将 AppleLocale 从 \(res.previous) 切换为 \(res.updated)（已自动备份，可在「安全回退」随时还原）。",
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: "刷新检测",
                primaryAction: { [weak self] in self?.refreshAll() }
            )
        case .builtInResetMapsCache:
            runMapsCacheResetAsync()
        case .builtInRegionSpoofInstall:
            confirmAndRunRegionSpoof(.install, for: scenario)
        case .builtInRegionSpoofRefresh:
            confirmAndRunRegionSpoof(.refresh, for: scenario)
        case .builtInRecoveryGuide:
            showRecoveryModeGuideModal(for: scenario)
        case .copyBootArgsCleanup:
            let cmd = #"ba=$(nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//'); new=$(printf '%s\n' "$ba" | /usr/bin/awk '{out=""; for(i=1;i<=NF;i++){t=tolower($i); if(t=="amfi_get_out_of_my_way" || index(t,"amfi_get_out_of_my_way=")==1 || t=="amfi=0x80") continue; out=(out==""?$i:out" "$i)} print out}'); if [ -z "$new" ]; then sudo nvram -d boot-args; else sudo nvram boot-args="$new"; fi"#
            _ = copyToPasteboard(cmd)
            showNotice(
                title: "已复制精准清理命令",
                details: "已复制仅移除 AMFI 绕过参数（自动保留其他 boot-args）的终端命令。在终端粘贴执行并重启 Mac 后点刷新即可。",
                glyph: "terminal.fill",
                tint: .controlAccentColor,
                primaryTitle: "知道了"
            )
        case .settings(let url):
            recheckOnReturn = scenario
            openExternalURL(url)
        case .networkApp:
            recheckOnReturn = scenario
            if let path = state?.snapshot.detectedProxyAppPath {
                openApplication(URL(fileURLWithPath: path))
            } else if let name = state?.snapshot.detectedProxyAppName {
                openApplication(URL(fileURLWithPath: "/Applications/\(name).app"))
            } else {
                openExternalURL("x-apple.systempreferences:com.apple.Network-Settings.extension")
            }
        }
    }

    private func launchAssistant(
        _ target: ResolvedAITarget,
        fullPrompt: String,
        compactPrompt: String,
        cachedPromptPath: String?,
        statusLine: NSTextField?
    ) {
        let launchURL = AIHandoffPayloadBuilder.buildLaunchURL(
            for: target,
            fullPrompt: fullPrompt,
            compactPrompt: compactPrompt,
            cachedPromptPath: cachedPromptPath
        )
        if target.isDesktop {
            if let deepLink = launchURL, NSWorkspace.shared.open(deepLink) {
                let msg = "已打开 \(target.displayName) 并自动传入指令（完整版也在剪贴板，如未出现可 ⌘V）"
                statusLine?.stringValue = msg
                FloatingPasteHUD.shared.show(message: msg, symbol: "bolt.fill", tint: .systemBlue)
                return
            }
            if let appURL = target.appURL {
                openApplication(appURL)
                if isAutoPasteEnabled {
                    statusLine?.stringValue = "正在打开 \(target.displayName) 并自动粘贴（不自动发送）…"
                    AutoPasteHelper.scheduleVerifiedPaste(expectedAppURL: appURL, delaySeconds: 0.75) { pasted in
                        if pasted {
                            let msg = "已自动粘贴到 \(target.displayName)（核对后按回车发送；若输入框未聚焦可再按 ⌘V）"
                            statusLine?.stringValue = msg
                            FloatingPasteHUD.shared.show(message: msg, symbol: "checkmark.circle.fill", tint: .systemGreen)
                        } else {
                            let msg = "指令已复制，在 \(target.displayName) 输入框按 ⌘V 粘贴即可"
                            statusLine?.stringValue = msg
                            FloatingPasteHUD.shared.show(message: msg, symbol: "doc.on.clipboard.fill", tint: .systemBlue)
                        }
                    }
                } else {
                    let msg = "指令已复制，在 \(target.displayName) 输入框按 ⌘V 粘贴（可开启软件内「自动 ⌘V」）"
                    statusLine?.stringValue = msg
                    FloatingPasteHUD.shared.show(message: msg, symbol: "doc.on.clipboard.fill", tint: .systemBlue)
                }
            }
            return
        }
        if let webURL = launchURL {
            if NSWorkspace.shared.open(webURL) {
                let msg = target.supportsAutoPrefill
                    ? "已在浏览器打开 \(target.displayName) 并自动填入指令（剪贴板已保留完整版）"
                    : "指令已复制，在 \(target.displayName) 输入框点击并按 ⌘V 粘贴即可"
                statusLine?.stringValue = msg
                FloatingPasteHUD.shared.show(
                    message: msg,
                    symbol: target.supportsAutoPrefill ? "bolt.fill" : "doc.on.clipboard.fill",
                    tint: .systemBlue
                )
            } else {
                showNotice(title: "未能打开链接", details: "请稍后重试，或直接打开浏览器按 ⌘V 粘贴。", glyph: "exclamationmark.circle", tint: .systemOrange)
            }
        }
    }

    private func openExternalMacGPS() {
        guard let info = LocalSystemInspector.findMacGPSInstallInfo() else {
            openExternalURL(LocalSystemInspector.macGPSReleaseURL)
            return
        }
        openApplication(URL(fileURLWithPath: info.path))
    }

    private func openApplication(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
            if err != nil {
                DispatchQueue.main.async {
                    self?.recheckOnReturn = nil
                    self?.showNotice(title: "未能打开应用", details: "请确认应用已安装后重试。", glyph: "exclamationmark.circle", tint: .systemOrange)
                }
            }
        }
    }

    private func openExternalURL(_ string: String) {
        guard let url = URL(string: string), NSWorkspace.shared.open(url) else {
            recheckOnReturn = nil
            showNotice(title: "未能打开链接", details: "请稍后重试。", glyph: "exclamationmark.circle", tint: .systemOrange)
            return
        }
    }

    private func refreshPCCDaemons() {
        let cooldown: TimeInterval = 300
        let lastTS = defaults.double(forKey: lastPCCRefreshKey)
        let elapsed = Date().timeIntervalSince1970 - lastTS
        if lastTS > 0 && elapsed >= 0 && elapsed < cooldown {
            let remain = Int(ceil(cooldown - elapsed))
            showNotice(
                title: "请稍等冷却",
                details: "为防止触发 Apple 32001 限流，请在 \(remain / 60) 分 \(remain % 60) 秒后再刷新 PCC 服务。",
                glyph: "clock.badge.exclamationmark",
                tint: .systemOrange
            )
            return
        }
        defaults.set(Date().timeIntervalSince1970, forKey: lastPCCRefreshKey)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let uid = getuid()
            let svcs = [
                "gui/\(uid)/com.apple.privatecloudcomputed",
                "gui/\(uid)/com.apple.networkserviceproxy",
                "gui/\(uid)/com.apple.swtransparencyd",
            ]
            var count = 0
            for svc in svcs {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
                proc.arguments = ["kickstart", "-k", svc]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 { count += 1 }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                let msg = count > 0 ? "已刷新 \(count) 项 Siri / PCC 服务（5 分钟内请勿重复点击）。" : "本机暂未找到可刷新的 PCC 服务。"
                self.showNotice(title: "PCC 服务刷新完成", details: msg, glyph: "checkmark.circle.fill", tint: .systemGreen)
            }
        }
    }
}

#if !LAUNCHPAD_TEST
@main enum MacOverseasMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
