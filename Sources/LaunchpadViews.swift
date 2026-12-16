import AppKit
import QuartzCore

extension ScenarioID {
    var launchIcon: NSImage {
        let path: String
        let tint: NSColor
        switch self {
        case .appleIntelligence: (path, tint) = ("/System/Applications/Siri.app", .systemIndigo)
        case .chatgptExtension: (path, tint) = ("/Applications/ChatGPT.app", .systemTeal)
        case .appleNews: (path, tint) = ("/System/Applications/News.app", .systemRed)
        case .intlMaps: (path, tint) = ("/System/Applications/Maps.app", .systemGreen)
        case .spotlightWeather: (path, tint) = ("/System/Applications/Weather.app", .systemBlue)
        case .privateRelay: (path, tint) = ("/System/Library/CoreServices/iCloud.app", .systemCyan)
        case .mediaSuite: (path, tint) = ("/System/Applications/TV.app", .darkGray)
        case .devAndSafety: (path, tint) = ("/System/Applications/Time Machine.app", .systemMint)
        }
        if self == .privateRelay, let bundled = NSImage(contentsOfFile: path + "/Contents/Resources/AppIcon.icns") {
            return bundled
        }
        if FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        let glyph = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.white]))
        return NSImage(size: NSSize(width: 68, height: 68), flipped: false) { _ in
            tint.setFill()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 56, height: 56), xRadius: 13, yRadius: 13).fill()
            glyph?.draw(in: NSRect(x: 18, y: 18, width: 32, height: 32))
            return true
        }
    }
}

extension NSView {
    func pinEdges(to parent: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            topAnchor.constraint(equalTo: parent.topAnchor),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    @discardableResult
    func place<T: NSView>(_ view: T, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> T {
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = NSRect(x: x, y: y, width: w, height: h)
        addSubview(view)
        return view
    }

    @discardableResult
    func addText(
        _ message: String,
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
        size: CGFloat = 14,
        weight: NSFont.Weight = .regular,
        secondary: Bool = false,
        alignment: NSTextAlignment = .center
    ) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: message)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.alignment = alignment
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        field.isSelectable = false
        return place(field, x, y, w, h)
    }
}

final class LaunchActionButton: NSButton {
    private let onClick: (NSButton) -> Void
    private let primary: Bool
    private let customIcon: NSImage?
    private var symbolTint: NSColor?
    private var hot = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(
        _ label: String,
        symbol: String? = nil,
        symbolTint: NSColor? = nil,
        appIcon: NSImage? = nil,
        primary: Bool = false,
        iconOnly: Bool = false,
        action: @escaping (NSButton) -> Void
    ) {
        self.onClick = action
        self.primary = primary
        self.symbolTint = symbolTint
        if let appIcon {
            let sized = (appIcon.copy() as? NSImage) ?? appIcon
            sized.size = NSSize(width: 16, height: 16)
            self.customIcon = sized
        } else {
            self.customIcon = nil
        }
        super.init(frame: .zero)
        title = iconOnly ? "" : label
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(label)
        isBordered = false
        if let customIcon {
            image = customIcon
            imagePosition = iconOnly ? .imageOnly : .imageLeading
            imageHugsTitle = true
        } else if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
            imagePosition = iconOnly ? .imageOnly : .imageLeading
            imageHugsTitle = true
        }
        if iconOnly { toolTip = label }
        font = .systemFont(ofSize: 13, weight: .medium)
        target = self
        self.action = #selector(tapped)
    }

    @objc private func tapped() { onClick(self) }
    required init?(coder: NSCoder) { fatalError() }

    func updateAppearance(title newTitle: String, symbol: String? = nil, symbolTint newTint: NSColor? = nil) {
        title = newTitle
        setAccessibilityLabel(newTitle)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        }
        if let newTint {
            symbolTint = newTint
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    override func draw(_ dirtyRect: NSRect) {
        let tall = imagePosition == .imageAbove
        let radius = tall ? 17 : bounds.height / 2
        let area = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), xRadius: radius, yRadius: radius)
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tint = primary ? NSColor.systemBlue : NSColor.white.withAlphaComponent(dark ? 0.10 : 0.62)
        NSGraphicsContext.saveGraphicsState()
        if !isEnabled { NSGraphicsContext.current?.cgContext.setAlpha(0.52) }
        tint.setFill()
        area.fill()
        if hot || isHighlighted {
            (isHighlighted ? NSColor.black.withAlphaComponent(0.14) : NSColor.labelColor.withAlphaComponent(0.045)).setFill()
            area.fill()
        }
        (dark || primary ? NSColor.white.withAlphaComponent(0.19) : NSColor.black.withAlphaComponent(0.09)).setStroke()
        area.lineWidth = 0.75
        area.stroke()

        let ink: NSColor = primary ? .white : .labelColor
        let glyphInk: NSColor = primary ? .white : (symbolTint ?? ink)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = tall ? .center : .left
        let style: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: ink,
            .paragraphStyle: para,
        ]
        let string = title as NSString
        let rawTextSize = string.size(withAttributes: style)
        let imageSize = image?.size ?? .zero
        let gap: CGFloat = image != nil && !title.isEmpty ? (tall ? 10 : 5) : 0
        let horizontalPad: CGFloat = 10
        let maxTextW = max(0, bounds.width - horizontalPad * 2 - (tall ? 0 : (imageSize.width + gap)))
        let textWidth = min(rawTextSize.width, maxTextW)
        let textSize = NSSize(width: textWidth, height: rawTextSize.height)
        let left = max(horizontalPad, bounds.midX - (imageSize.width + gap + textSize.width) / 2)
        let top = bounds.midY - (imageSize.height + gap + textSize.height) / 2
        let x = tall ? bounds.midX - imageSize.width / 2 : left
        let y = tall ? top : bounds.midY - imageSize.height / 2
        area.addClip()
        if let customIcon {
            customIcon.draw(
                in: NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: imageSize),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        } else {
            image?.withSymbolConfiguration(.init(paletteColors: [glyphInk]))?.draw(
                in: NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: imageSize),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        }
        let tx = tall ? max(horizontalPad, bounds.midX - textSize.width / 2) : left + imageSize.width + gap
        let ty = tall ? top + imageSize.height + gap : bounds.midY - textSize.height / 2
        string.draw(
            in: NSRect(x: tx.rounded(), y: ty.rounded(), width: ceil(textSize.width) + 2, height: ceil(textSize.height) + 1),
            withAttributes: style
        )
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class LaunchTileButton: NSButton {
    private let iconView = NSImageView()
    private let nameField: NSTextField
    private let statusField = NSTextField(labelWithString: "")
    private let mark = NSImageView()
    private let onClick: () -> Void
    private var tracking: NSTrackingArea?
    private var hovering = false
    private var status: LaunchTileStatus?

    override var isFlipped: Bool { true }
    override var isHighlighted: Bool { didSet { updateMaterial() } }

    init(_ scenario: ScenarioID, action: @escaping () -> Void) {
        self.onClick = action
        self.nameField = NSTextField(labelWithString: scenario.tileCaption)
        super.init(frame: NSRect(x: 0, y: 0, width: 132, height: 122))
        title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.cornerCurve = .continuous
        iconView.image = scenario.launchIcon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        nameField.alignment = .center
        nameField.font = .systemFont(ofSize: 13, weight: .semibold)
        statusField.font = .systemFont(ofSize: 11.5, weight: .medium)
        for v in [iconView, nameField, statusField, mark] {
            v.setAccessibilityElement(false)
            addSubview(v)
        }
        target = self
        self.action = #selector(tapped)
        setStatus(.checking)
    }

    @objc private func tapped() { onClick() }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        let center = bounds.midX.rounded()
        iconView.frame = NSRect(x: center - 35, y: 4, width: 70, height: 70)
        nameField.frame = NSRect(x: 0, y: 76, width: bounds.width, height: 19)
        let width = ceil(statusField.intrinsicContentSize.width)
        let start = center - ((width + 14) / 2).rounded()
        mark.frame = NSRect(x: start, y: 99, width: 11, height: 13)
        statusField.frame = NSRect(x: start + 14, y: 97, width: width + 2, height: 18)
    }

    func setStatus(_ next: LaunchTileStatus) {
        guard status != next else { return }
        status = next
        let symbol: String
        let color: NSColor
        switch next {
        case .available: (symbol, color) = ("checkmark", .systemGreen)
        case .remaining, .confirm: (symbol, color) = ("circle.fill", .systemOrange)
        case .checking: (symbol, color) = ("ellipsis", .secondaryLabelColor)
        case .unsupported: (symbol, color) = ("minus.circle", .secondaryLabelColor)
        case .recovery: (symbol, color) = ("arrow.counterclockwise", .controlAccentColor)
        }
        mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: symbol == "circle.fill" ? 6.5 : 10, weight: .bold))
        mark.contentTintColor = color
        statusField.textColor = NSColor(name: nil) { appearance in
            if color == NSColor.systemGreen || color == NSColor.systemOrange {
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return color.blended(withFraction: dark ? 0.22 : 0.34, of: dark ? .white : .black) ?? color
            }
            return color
        }
        statusField.stringValue = next.label
        setAccessibilityLabel("\(nameField.stringValue)，\(next.label)")
        needsLayout = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; updateMaterial() }
    override func mouseExited(with event: NSEvent) { hovering = false; updateMaterial() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateMaterial() }

    private func updateMaterial() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.10 : (hovering ? 0.05 : 0)).cgColor
        let scale = isHighlighted ? 0.93 : (hovering ? 1.065 : 1.0)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        iconView.wantsLayer = true
        if let target = iconView.layer {
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.damping = 19
            spring.stiffness = 320
            spring.mass = 0.7
            spring.fromValue = target.presentation()?.value(forKeyPath: "transform.scale") ?? 1.0
            spring.toValue = scale
            spring.duration = 0.28
            target.setValue(scale, forKeyPath: "transform.scale")
            target.add(spring, forKey: "lift")
        }
    }
}

private final class AmbientTintView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSGradient(colors: [
            NSColor.systemCyan.withAlphaComponent(0.06),
            NSColor.systemPink.withAlphaComponent(dark ? 0.05 : 0.075),
            NSColor.systemIndigo.withAlphaComponent(0.08),
        ])?.draw(in: bounds, angle: 43)
    }
}

final class LaunchpadBackdropView: NSVisualEffectView {
    let grid = FlippedView()
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .active
        AmbientTintView().pinEdges(to: self)
        grid.frame = bounds
        grid.autoresizingMask = [.width, .height]
        addSubview(grid)
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class GlassModalOverlay: NSVisualEffectView {
    let body = FlippedView()
    private let dismiss: () -> Void
    private let panel: GlassSurfaceView

    init(over parent: NSView, width: CGFloat, height: CGFloat, allowDismiss: Bool = true, dismiss: @escaping () -> Void) {
        self.dismiss = dismiss
        self.panel = GlassSurfaceView(cornerRadius: 23, fallbackMaterial: .popover)
        super.init(frame: parent.bounds)
        autoresizingMask = [.width, .height]
        state = .active
        material = .headerView
        blendingMode = .withinWindow
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.11).cgColor
        addSubview(panel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -4),
            panel.widthAnchor.constraint(equalToConstant: width),
            panel.heightAnchor.constraint(equalToConstant: height),
        ])
        body.pinEdges(to: panel.contentContainer)
        if allowDismiss {
            let close = LaunchActionButton("关闭", symbol: "xmark", iconOnly: true) { _ in dismiss() }
            close.keyEquivalent = "\u{1b}"
            body.place(close, width - 43, 10, 31, 28)
        }
        parent.addSubview(self)
        parent.layoutSubtreeIfNeeded()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let anim = CASpringAnimation(keyPath: "transform.scale")
            anim.fromValue = 0.94
            anim.toValue = 1
            anim.damping = 22
            anim.stiffness = 310
            anim.duration = 0.26
            panel.layer?.add(anim, forKey: "present")
        }
    }

    override func mouseDown(with event: NSEvent) {
        if !panel.frame.contains(convert(event.locationInWindow, from: nil)) {
            dismiss()
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

func makeChoiceTile(_ title: String, symbol: String, primary: Bool, action: @escaping (NSButton) -> Void) -> NSButton {
    let button = LaunchActionButton(title, symbol: symbol, primary: primary, action: action)
    button.font = .systemFont(ofSize: 14, weight: .semibold)
    button.imagePosition = .imageAbove
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 28, weight: .medium))
    return button
}

/// Compact appearance-aware metric tile used inside the Proxy Cleanliness modal.
final class CleanlinessMetricTileView: NSView {
    private let dot = NSView()
    private let titleField = NSTextField(labelWithString: "")
    private let valueField = NSTextField(labelWithString: "")
    private let status: CheckItemStatus

    override var isFlipped: Bool { true }

    init(metric: ProxyCleanlinessMetric) {
        self.status = metric.status
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.frame = NSRect(x: 11, y: 10, width: 7, height: 7)

        titleField.stringValue = metric.title
        titleField.font = .systemFont(ofSize: 10.5, weight: .medium)
        titleField.textColor = .secondaryLabelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.frame = NSRect(x: 23, y: 6, width: 185, height: 14)

        valueField.stringValue = metric.value
        valueField.font = .systemFont(ofSize: 12.5, weight: .semibold)
        valueField.textColor = .labelColor
        valueField.lineBreakMode = .byTruncatingTail
        valueField.frame = NSRect(x: 11, y: 22, width: 196, height: 17)
        valueField.toolTip = metric.value

        addSubview(dot)
        addSubview(titleField)
        addSubview(valueField)
        setAccessibilityElement(true)
        setAccessibilityLabel("\(metric.title)：\(metric.value)")
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.white.withAlphaComponent(0.62)).cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).cgColor
        let dotColor: NSColor
        switch status {
        case .pass: dotColor = .systemGreen
        case .warning: dotColor = .systemOrange
        case .fail: dotColor = .systemRed
        case .pending, .info: dotColor = .systemBlue
        }
        dot.layer?.backgroundColor = dotColor.cgColor
    }
}

/// Compact 1-row Apple Model CDN status strip with an inline action button inside the Cleanliness modal.
final class AppleCDNStatusStripView: NSView {
    private let dot = NSView()
    private let textField = NSTextField(labelWithString: "")
    private let status: CheckItemStatus

    override var isFlipped: Bool { true }

    init(
        text: String,
        status: CheckItemStatus,
        actionTitle: String,
        onAction: @escaping (NSButton) -> Void
    ) {
        self.status = status
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.frame = NSRect(x: 11, y: 13.5, width: 7, height: 7)

        textField.stringValue = text
        textField.font = .systemFont(ofSize: 11.5, weight: .medium)
        textField.textColor = .labelColor
        textField.lineBreakMode = .byTruncatingTail
        textField.toolTip = text
        textField.frame = NSRect(x: 24, y: 8.5, width: 304, height: 17)

        let btn = LaunchActionButton(actionTitle, action: onAction)
        btn.font = .systemFont(ofSize: 11, weight: .medium)
        btn.frame = NSRect(x: 334, y: 4.5, width: 104, height: 25)

        addSubview(dot)
        addSubview(textField)
        addSubview(btn)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.white.withAlphaComponent(0.62)).cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).cgColor
        let dotColor: NSColor
        switch status {
        case .pass: dotColor = .systemGreen
        case .warning: dotColor = .systemOrange
        case .fail: dotColor = .systemRed
        case .pending, .info: dotColor = .systemBlue
        }
        dot.layer?.backgroundColor = dotColor.cgColor
    }
}
