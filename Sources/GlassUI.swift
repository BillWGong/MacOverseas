import AppKit
import QuartzCore

/// Keep AppKit in charge of frames, anchors and hit testing. Only the presentation moves.
enum GlassMotion {
    static var enabled: Bool {
        #if LAUNCHPAD_TEST
        return false
        #else
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    static func centered(_ layer: CALayer, scale: CGFloat, offsetY: CGFloat = 0) -> CATransform3D {
        // Transform coordinates are relative to the layer's actual anchor, even for flipped views.
        let x = layer.bounds.width * (0.5 - layer.anchorPoint.x)
        let y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        let origin = CATransform3DMakeTranslation(x, y + offsetY, 0)
        return CATransform3DTranslate(CATransform3DScale(origin, scale, scale, 1), -x, -y, 0)
    }

    static func animate(_ duration: TimeInterval, curve: CAMediaTimingFunctionName = .easeOut,
                        changes: () -> Void, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = enabled ? duration : 0
            context.timingFunction = CAMediaTimingFunction(name: curve)
            changes()
        }, completionHandler: completion)
    }

    static func crossfade(_ view: NSView, duration: TimeInterval = 0.18) {
        guard enabled, view.window != nil else { return }
        view.wantsLayer = true
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        view.layer?.add(transition, forKey: "transition")
    }

    private static func add(_ animation: CAAnimation, to layer: CALayer, key: String, delay: TimeInterval) {
        if delay > 0 {
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            animation.fillMode = .backwards
        }
        layer.add(animation, forKey: key)
    }

    static func enter(_ view: NSView, scale: CGFloat = 0.965, drop: CGFloat = 7,
                      delay: TimeInterval = 0, fade: TimeInterval = 0.16) {
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        let reversing = layer.animation(forKey: "exit") != nil
        let current = reversing ? layer.presentation() : nil
        layer.removeAnimation(forKey: "exit")
        guard enabled else { return }
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = current?.opacity ?? 0
        opacity.toValue = 1
        opacity.duration = fade
        opacity.timingFunction = CAMediaTimingFunction(name: .easeOut)
        add(opacity, to: layer, key: "entrance", delay: delay)
        let dy = view.superview?.isFlipped == true ? drop : -drop
        spring(layer, from: current?.transform ?? centered(layer, scale: scale, offsetY: dy), delay: delay)
    }

    @discardableResult
    static func exit(_ view: NSView, completion: @escaping () -> Void) -> DispatchWorkItem? {
        guard enabled, let layer = view.layer else { completion(); return nil }
        let current = layer.presentation() ?? layer
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = current.opacity
        opacity.toValue = 0
        let shrink = CABasicAnimation(keyPath: "transform")
        shrink.fromValue = NSValue(caTransform3D: current.transform)
        shrink.toValue = NSValue(caTransform3D: centered(layer, scale: 0.965))
        let group = CAAnimationGroup()
        group.animations = [opacity, shrink]
        group.duration = 0.16
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        layer.removeAnimation(forKey: "entrance")
        layer.removeAnimation(forKey: "settle")
        layer.add(group, forKey: "exit")
        // Core Animation may suspend callbacks for occluded windows. Keep cleanup bounded.
        let work = DispatchWorkItem(block: completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + group.duration, execute: work)
        return work
    }

    static func spring(_ layer: CALayer, from: CATransform3D, to: CATransform3D = CATransform3DIdentity,
                       delay: TimeInterval = 0) {
        guard enabled else { return }
        let animation = CASpringAnimation(keyPath: "transform")
        animation.mass = 1
        animation.stiffness = 820
        animation.damping = 52
        animation.duration = 0.25
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: to)
        add(animation, to: layer, key: "settle", delay: delay)
    }

    static func feedback(_ layer: CALayer, scale: CGFloat) {
        let target = centered(layer, scale: enabled ? scale : 1)
        guard !CATransform3DEqualToTransform(layer.transform, target) else { return }
        let current = layer.presentation()?.transform ?? layer.transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = target
        CATransaction.commit()
        layer.removeAnimation(forKey: "settle")
        spring(layer, from: current, to: target)
    }

    static func shade(_ layer: CALayer, color: NSColor, pressed: Bool) {
        let old = layer.presentation()?.backgroundColor ?? layer.backgroundColor ?? NSColor.clear.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = color.cgColor
        CATransaction.commit()
        guard enabled else { return }
        let fill = CABasicAnimation(keyPath: "backgroundColor")
        fill.fromValue = old
        fill.toValue = layer.backgroundColor
        fill.duration = pressed ? 0.075 : 0.16
        fill.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fill, forKey: "shade")
    }

    static func breathe(_ layer: CALayer?, active: Bool, low: Float = 0.62, delay: TimeInterval = 0) {
        guard let layer else { return }
        guard active, enabled else {
            layer.removeAnimation(forKey: "breathing")
            return
        }
        guard layer.animation(forKey: "breathing") == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = low
        pulse.duration = 0.88
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        layer.add(pulse, forKey: "breathing")
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class HairlineView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 1)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.28).cgColor
    }
}

/// Auto-wrapping horizontal flow container that never overflows or clips action buttons at narrow window widths.
final class FlowView: NSView {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8
    private var cachedHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    func setItems(_ views: [NSView]) {
        subviews.forEach { $0.removeFromSuperview() }
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = true
            addSubview(v)
        }
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        let availWidth = bounds.width > 10 ? bounds.width : 540
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for sub in subviews where !sub.isHidden {
            let fitting = sub.fittingSize
            let w = min(ceil(fitting.width), availWidth)
            let h = ceil(max(fitting.height, 26))
            if x > 0 && x + w > availWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            sub.frame = NSRect(x: x, y: y, width: w, height: h)
            x += w + horizontalSpacing
            rowHeight = max(rowHeight, h)
        }

        let totalHeight = subviews.isEmpty ? 0 : (y + rowHeight)
        if abs(totalHeight - cachedHeight) > 0.5 {
            cachedHeight = totalHeight
            invalidateIntrinsicContentSize()
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: cachedHeight)
    }
}

/// Native Liquid Glass surface using NSGlassEffectView on macOS 26+ with refined NSVisualEffectView fallback on macOS 13–15.
final class GlassSurfaceView: NSView {
    let contentContainer = NSView()
    private let cornerRadiusValue: CGFloat
    private let fallbackEffectView: NSVisualEffectView?
    private let glassBackdrop: NSView?

    init(
        cornerRadius: CGFloat = 16,
        fallbackMaterial: NSVisualEffectView.Material = .hudWindow
    ) {
        self.cornerRadiusValue = cornerRadius
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.translatesAutoresizingMaskIntoConstraints = false
            glass.cornerRadius = cornerRadius
            glass.style = .regular
            self.glassBackdrop = glass
            self.fallbackEffectView = nil
        } else {
            let vev = NSVisualEffectView()
            vev.translatesAutoresizingMaskIntoConstraints = false
            vev.material = fallbackMaterial
            vev.blendingMode = .withinWindow
            vev.state = .active
            vev.wantsLayer = true
            vev.layer?.cornerRadius = cornerRadius
            vev.layer?.cornerCurve = .continuous
            vev.layer?.masksToBounds = true
            self.fallbackEffectView = vev
            self.glassBackdrop = nil
        }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 26.0, *), let glass = glassBackdrop as? NSGlassEffectView {
            addSubview(glass)
            glass.contentView = contentContainer
            NSLayoutConstraint.activate([
                glass.leadingAnchor.constraint(equalTo: leadingAnchor),
                glass.trailingAnchor.constraint(equalTo: trailingAnchor),
                glass.topAnchor.constraint(equalTo: topAnchor),
                glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        } else if let vev = fallbackEffectView {
            addSubview(vev)
            vev.addSubview(contentContainer)
            NSLayoutConstraint.activate([
                vev.leadingAnchor.constraint(equalTo: leadingAnchor),
                vev.trailingAnchor.constraint(equalTo: trailingAnchor),
                vev.topAnchor.constraint(equalTo: topAnchor),
                vev.bottomAnchor.constraint(equalTo: bottomAnchor),
                contentContainer.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
                contentContainer.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
                contentContainer.topAnchor.constraint(equalTo: vev.topAnchor),
                contentContainer.bottomAnchor.constraint(equalTo: vev.bottomAnchor),
            ])
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateLayer() {
        if #available(macOS 26.0, *) {
            layer?.borderWidth = 0
        } else {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.borderWidth = 0.75
            layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.08)).cgColor
        }
    }
}

/// Elevated translucent card with dynamic light/dark colors and optional focus/status tint.
final class GlassCardView: NSView {
    enum Tone {
        case neutral
        case accentFocus
        case readySuccess
        case subtleRow
    }

    var tone: Tone { didSet { needsDisplay = true; updateLayer() } }
    private let cornerRadiusValue: CGFloat

    init(cornerRadius: CGFloat = 14, tone: Tone = .neutral) {
        self.cornerRadiusValue = cornerRadius
        self.tone = tone
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        switch tone {
        case .neutral:
            layer?.backgroundColor = (isDark ? NSColor.white.withAlphaComponent(0.055) : NSColor.white.withAlphaComponent(0.78)).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).cgColor
        case .accentFocus:
            layer?.backgroundColor = (isDark ? NSColor.controlAccentColor.withAlphaComponent(0.10) : NSColor.white.withAlphaComponent(0.92)).cgColor
            layer?.borderWidth = 1.25
            layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.55 : 0.40).cgColor
        case .readySuccess:
            layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(isDark ? 0.12 : 0.08).cgColor
            layer?.borderWidth = 1.0
            layer?.borderColor = NSColor.systemGreen.withAlphaComponent(isDark ? 0.38 : 0.28).cgColor
        case .subtleRow:
            layer?.backgroundColor = (isDark ? NSColor.white.withAlphaComponent(0.035) : NSColor.white.withAlphaComponent(0.55)).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)).cgColor
        }
    }

    func pulseHighlight() {
        guard GlassMotion.enabled else { return }
        let anim = CABasicAnimation(keyPath: "borderColor")
        anim.fromValue = NSColor.controlAccentColor.cgColor
        anim.toValue = layer?.borderColor
        anim.duration = 0.65
        layer?.add(anim, forKey: "pulseBorder")
    }
}

/// Appearance-aware recessed well for code / rule preview.
final class CodeWellView: NSView {
    init(cornerRadius: CGFloat = 10) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (isDark ? NSColor.black.withAlphaComponent(0.28) : NSColor.black.withAlphaComponent(0.04)).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.06)).cgColor
    }
}

/// Compact semantic status badge pill.
final class GlassBadgePill: NSView {
    private let label = NSTextField(labelWithString: "")
    private var tintColor: NSColor
    private(set) var isLoading = false

    init(text: String, tint: NSColor, fontSize: CGFloat = 10.5) {
        self.tintColor = tint
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous

        label.wantsLayer = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = .systemFont(ofSize: fontSize, weight: .semibold)
        label.textColor = tint
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2.5),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        needsDisplay = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func setLoading(_ isLoading: Bool) {
        self.isLoading = isLoading
        GlassMotion.breathe(label.layer, active: isLoading)
    }

    func update(text: String, tint: NSColor, width: ClosedRange<CGFloat>, centered: Bool = false) {
        guard text != label.stringValue || tint != tintColor else { return }
        GlassMotion.crossfade(self)
        label.stringValue = text
        label.textColor = tint
        tintColor = tint
        needsDisplay = true
        updateLayer()
        var target = frame
        let natural = ceil(label.intrinsicContentSize.width) + (centered ? 28 : 22)
        target.size.width = min(width.upperBound, max(width.lowerBound, natural))
        if centered { target.origin.x = (frame.midX - target.width / 2).rounded() }
        if GlassMotion.enabled {
            GlassMotion.animate(0.22) { self.animator().frame = target }
        } else {
            frame = target
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = tintColor.withAlphaComponent(isDark ? 0.22 : 0.12).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = tintColor.withAlphaComponent(isDark ? 0.36 : 0.22).cgColor
    }
}

/// Tactile native pill button with keyboard + VoiceOver + hover/press states.
final class GlassPillButton: NSControl {
    enum Style {
        case primaryAccent
        case secondary
        case subtle
    }

    var pillStyle: Style { didSet { updateAppearance() } }
    var title: String {
        didSet {
            titleField.stringValue = title
            setAccessibilityLabel(title)
            invalidateIntrinsicContentSize()
        }
    }
    override var isEnabled: Bool {
        didSet {
            alphaValue = isEnabled ? 1.0 : 0.45
            updateAppearance()
        }
    }

    override var acceptsFirstResponder: Bool { isEnabled }

    var onClick: (() -> Void)?
    private var hovered = false { didSet { updateAppearance() } }
    private var pressed = false { didSet { updateAppearance() } }
    private var hoverTrackingArea: NSTrackingArea?
    private let contentStack = NSStackView()
    private let iconView = NSImageView()
    private let titleField: NSTextField
    private let buttonHeight: CGFloat

    init(
        title: String,
        symbol: String? = nil,
        style: Style = .secondary,
        height: CGFloat = 29,
        fontSize: CGFloat = 12,
        onClick: (() -> Void)? = nil
    ) {
        self.title = title
        self.pillStyle = style
        self.buttonHeight = height
        self.onClick = onClick
        self.titleField = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)

        wantsLayer = true
        layer?.cornerRadius = height / 2
        layer?.cornerCurve = .continuous

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.spacing = 5

        if let symbol {
            let cfg = NSImage.SymbolConfiguration(pointSize: fontSize - 0.5, weight: .semibold)
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
            img?.isTemplate = true
            iconView.image = img
            iconView.translatesAutoresizingMaskIntoConstraints = false
            contentStack.addArrangedSubview(iconView)
        }

        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = .systemFont(ofSize: fontSize, weight: .medium)
        titleField.lineBreakMode = .byTruncatingTail
        contentStack.addArrangedSubview(titleField)

        addSubview(contentStack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let stackSize = contentStack.fittingSize
        return NSSize(width: ceil(stackSize.width) + 24, height: buttonHeight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        hovered = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        pressed = false
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        if inside { triggerAction() }
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { super.keyDown(with: event); return }
        if event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76 {
            triggerAction()
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        triggerAction()
        return true
    }

    private func triggerAction() {
        onClick?()
        if let action { NSApp.sendAction(action, to: target, from: self) }
    }

    private func updateAppearance() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        switch pillStyle {
        case .primaryAccent:
            let base = NSColor.controlAccentColor
            let bg = pressed ? base.blended(withFraction: 0.22, of: .black) ?? base
                : (hovered ? base.blended(withFraction: 0.10, of: .white) ?? base : base)
            layer?.backgroundColor = bg.cgColor
            layer?.borderWidth = 0
            titleField.textColor = .white
            iconView.contentTintColor = .white
        case .secondary:
            let alpha: CGFloat = pressed ? (isDark ? 0.22 : 0.14) : (hovered ? (isDark ? 0.16 : 0.09) : (isDark ? 0.10 : 0.055))
            layer?.backgroundColor = (isDark ? NSColor.white : NSColor.black).withAlphaComponent(alpha).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = (isDark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.10)).cgColor
            titleField.textColor = .labelColor
            iconView.contentTintColor = .controlAccentColor
        case .subtle:
            let alpha: CGFloat = pressed ? 0.14 : (hovered ? 0.08 : 0.0)
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(alpha).cgColor
            layer?.borderWidth = 0
            titleField.textColor = .controlAccentColor
            iconView.contentTintColor = .controlAccentColor
        }
    }
}

/// Full-width clickable bar for collapsing/expanding completed steps and secondary drawers.
final class InteractiveRowControl: NSControl {
    var onToggle: (() -> Void)?
    private var hovered = false { didSet { updateAppearance() } }
    private var hoverTrackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    init(accessibilityLabel: String, onToggle: @escaping () -> Void) {
        self.onToggle = onToggle
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibilityLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt) else { return }
        // Ignore clicks on interactive subviews (e.g., an inline quick copy button inside the header)
        if let hit = hitTest(pt), hit !== self, hit.isKind(of: GlassPillButton.self) || hit.superview?.isKind(of: GlassPillButton.self) == true {
            return
        }
        onToggle?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76 {
            onToggle?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onToggle?()
        return true
    }

    private func updateAppearance() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = hovered
            ? (isDark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.035)).cgColor
            : NSColor.clear.cgColor
    }
}
