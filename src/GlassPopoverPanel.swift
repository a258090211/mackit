import Cocoa
import SwiftUI

enum GlassAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "暗夜玻璃"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Global glass panel appearance & transparency settings.
/// Uses MiniLaunchpad's crisp native `NSVisualEffectView` behind-window glass recipe
/// (default level 5 = `.hudWindow` for vivid color-transmitting translucency) across all windows.
final class GlassMaterialSettings: ObservableObject {
    static let shared = GlassMaterialSettings()
    static let didChangeNotification = Notification.Name("mackit.glass.transparencyChanged")

    private static let levelKey = "mackit.glass.transparency.level"
    private static let appearanceKey = "mackit.glass.appearance.mode"

    /// 0..5 from most opaque (.contentBackground) to most translucent (.hudWindow). Default 5 (.hudWindow).
    @Published var level: Int {
        didSet {
            let clamped = max(0, min(5, level))
            if clamped != level {
                level = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.levelKey)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }

    @Published var appearanceMode: GlassAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceKey)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }

    static let materials: [NSVisualEffectView.Material] = [
        .contentBackground, // 0: 实色
        .sheet,             // 1: 柔和
        .headerView,        // 2: 轻透
        .menu,              // 3: 标准
        .popover,           // 4: 弹窗磨砂
        .hudWindow          // 5: 极透玻璃 (微启动台同款)
    ]

    static let levelNames: [String] = [
        "实色", "柔和", "轻透", "标准", "弹窗磨砂", "极透玻璃"
    ]

    private init() {
        if UserDefaults.standard.object(forKey: Self.levelKey) != nil {
            self.level = max(0, min(5, UserDefaults.standard.integer(forKey: Self.levelKey)))
        } else {
            self.level = 5 // .hudWindow (MiniLaunchpad glass style) by default
        }
        if let raw = UserDefaults.standard.string(forKey: Self.appearanceKey),
           let mode = GlassAppearanceMode(rawValue: raw) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .system
        }
    }

    var effectiveVisualEffectMaterial: NSVisualEffectView.Material {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            return .windowBackground
        }
        return Self.materials[max(0, min(Self.materials.count - 1, level))]
    }

    var levelName: String {
        Self.levelNames[max(0, min(Self.levelNames.count - 1, level))]
    }
}

/// Borderless anchored panel using MiniLaunchpad's vivid behind-window NSVisualEffectView glass recipe.
final class GlassPopoverPanel: NSPanel {
    static let cornerRadius: CGFloat = 18.0
    static var suppressDismiss: Bool = false

    private let childVC: NSViewController
    private let rootView = NSView()
    private let visualEffectView = NSVisualEffectView()
    private let contentHost = NSView()
    private var rimView: GlassRimOverlayView?
    private var anchorButton: NSStatusBarButton?
    private var globalMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var materialObserver: NSObjectProtocol?
    private var accessibilityObserver: NSObjectProtocol?
    private var currentSize = NSSize(width: 320, height: 320)

    private(set) var lastGlobalCloseTime: TimeInterval = 0
    var onClose: (() -> Void)?

    var isShown: Bool { isVisible }

    init(contentViewController: NSViewController) {
        self.childVC = contentViewController
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        setupFixedHierarchy()
        updateBackdrop()
        observeMaterialChanges()
    }

    deinit {
        if let obs = materialObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = accessibilityObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        closePanel()
    }

    /// Permanent view hierarchy: `contentHost` and `childVC.view` are mounted ONCE and never reparented.
    private func setupFixedHierarchy() {
        let bounds = NSRect(origin: .zero, size: currentSize)

        rootView.frame = bounds
        rootView.autoresizingMask = [.width, .height]
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.clear.cgColor
        rootView.layer?.cornerRadius = Self.cornerRadius
        rootView.layer?.cornerCurve = .continuous
        rootView.layer?.masksToBounds = true

        visualEffectView.frame = bounds
        visualEffectView.autoresizingMask = [.width, .height]
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        rootView.addSubview(visualEffectView)

        contentHost.frame = bounds
        contentHost.autoresizingMask = [.width, .height]
        contentHost.wantsLayer = true
        contentHost.layer?.backgroundColor = NSColor.clear.cgColor

        let childView = childVC.view
        childView.translatesAutoresizingMaskIntoConstraints = true
        childView.autoresizingMask = [.width, .height]
        childView.frame = contentHost.bounds
        contentHost.addSubview(childView)
        rootView.addSubview(contentHost)

        let rim = GlassRimOverlayView(frame: bounds, cornerRadius: Self.cornerRadius)
        rim.autoresizingMask = [.width, .height]
        rootView.addSubview(rim)
        rimView = rim

        contentView = rootView
    }

    /// Updates material & appearance live without ever reparenting views.
    private func updateBackdrop() {
        let settings = GlassMaterialSettings.shared
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        appearance = settings.appearanceMode.nsAppearance
        visualEffectView.material = settings.effectiveVisualEffectMaterial
        rimView?.isLiquidGlass = (!reduceTransparency && settings.level >= 4)
        rimView?.isSolid = (reduceTransparency || settings.level <= 0)
        rimView?.needsDisplay = true
        invalidateShadow()
    }

    private func observeMaterialChanges() {
        materialObserver = NotificationCenter.default.addObserver(
            forName: GlassMaterialSettings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateBackdrop()
        }
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateBackdrop()
        }
    }

    func show(relativeTo button: NSStatusBarButton, size: NSSize) {
        anchorButton = button
        let targetFrame = anchoredFrame(for: button, size: size)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if reduceMotion {
            setFrame(targetFrame, display: true)
            syncChildFrame(size: targetFrame.size)
            invalidateShadow()
            alphaValue = 1
            NSApp.activate(ignoringOtherApps: true)
            orderFrontRegardless()
            makeKey()
            invalidateShadow()
        } else {
            var startFrame = targetFrame
            startFrame.origin.y += 4
            setFrame(startFrame, display: true)
            syncChildFrame(size: targetFrame.size)
            invalidateShadow()

            alphaValue = 0
            NSApp.activate(ignoringOtherApps: true)
            orderFrontRegardless()
            makeKey()
            invalidateShadow()

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
                animator().alphaValue = 1
                animator().setFrame(targetFrame, display: true)
            }
        }

        installDismissMonitors()
    }

    func updateSize(_ newSize: NSSize, animated: Bool = false) {
        guard isVisible, let button = anchorButton else {
            setContentSize(newSize)
            syncChildFrame(size: newSize)
            return
        }
        let targetFrame = anchoredFrame(for: button, size: newSize)
        let changed = abs(frame.width - targetFrame.width) > 0.5
            || abs(frame.height - targetFrame.height) > 0.5
            || abs(frame.origin.x - targetFrame.origin.x) > 0.5
            || abs(frame.origin.y - targetFrame.origin.y) > 0.5
        guard changed else { return }

        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                ctx.allowsImplicitAnimation = true
                self.animator().setFrame(targetFrame, display: true)
            }, completionHandler: { [weak self] in
                guard let self else { return }
                self.syncChildFrame(size: targetFrame.size)
                self.invalidateShadow()
            })
        } else {
            setFrame(targetFrame, display: true)
            syncChildFrame(size: targetFrame.size)
            invalidateShadow()
        }
    }

    func closePanel() {
        removeDismissMonitors()
        guard isVisible else { return }
        orderOut(nil)
        onClose?()
    }

    private func syncChildFrame(size: NSSize) {
        currentSize = size
        let bounds = NSRect(origin: .zero, size: size)
        rootView.frame = bounds
        visualEffectView.frame = bounds
        contentHost.frame = bounds
        childVC.view.frame = bounds
        rimView?.frame = bounds
    }

    private func anchoredFrame(for button: NSStatusBarButton, size: NSSize) -> NSRect {
        let gap: CGFloat = 6.0
        let screenMargin: CGFloat = 8.0
        let screen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let clampedHeight = min(size.height, max(200, visible.height - screenMargin * 2))
        let clampedWidth = min(size.width, visible.width - screenMargin * 2)

        guard let win = button.window else {
            return NSRect(
                x: visible.midX - clampedWidth / 2,
                y: visible.maxY - clampedHeight - gap,
                width: clampedWidth,
                height: clampedHeight
            )
        }

        let btnInWin = button.convert(button.bounds, to: nil)
        let anchorScreen = win.convertToScreen(btnInWin)

        var x = round(anchorScreen.midX - clampedWidth / 2)
        x = max(visible.minX + screenMargin, min(x, visible.maxX - clampedWidth - screenMargin))

        var y = round(anchorScreen.minY - gap - clampedHeight)
        y = max(visible.minY + screenMargin, min(y, visible.maxY - clampedHeight))

        return NSRect(x: x, y: y, width: clampedWidth, height: clampedHeight)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.isVisible else { return }
            self.globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard !Self.suppressDismiss else { return }
                self?.lastGlobalCloseTime = ProcessInfo.processInfo.systemUptime
                self?.closePanel()
            }
            self.resignObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard !Self.suppressDismiss else { return }
                self?.closePanel()
            }
        }
    }

    private func removeDismissMonitors() {
        if let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
            resignObserver = nil
        }
    }
}

/// Non-interactive Liquid Glass Fresnel rim border + subtle top curved-glass specular sheen.
private final class GlassRimOverlayView: NSView {
    private let cornerRadius: CGFloat
    var isLiquidGlass: Bool = true
    var isSolid: Bool = false

    init(frame: NSRect, cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        // 1. Subtle top curved-glass light sheen (gives physical lens depth)
        if isLiquidGlass {
            ctx.saveGState()
            let clipPath = CGPath(roundedRect: bounds, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
            ctx.addPath(clipPath)
            ctx.clip()

            let sheenTopAlpha: CGFloat = isDark ? 0.11 : 0.28
            let sheenColors = [
                NSColor.white.withAlphaComponent(sheenTopAlpha).cgColor,
                NSColor.white.withAlphaComponent(0.0).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sheenColors, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: bounds.midX, y: bounds.maxY),
                    end: CGPoint(x: bounds.midX, y: bounds.maxY - 34),
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // 2. Diagonal Fresnel specular rim (bright catch-lights at top-left and bottom-right)
        if !isSolid {
            ctx.saveGState()
            let insetRect = bounds.insetBy(dx: 0.75, dy: 0.75)
            let rimPath = CGPath(roundedRect: insetRect, cornerWidth: cornerRadius - 0.75, cornerHeight: cornerRadius - 0.75, transform: nil)
            ctx.addPath(rimPath)
            ctx.setLineWidth(isLiquidGlass ? 1.25 : 1.0)
            ctx.replacePathWithStrokedPath()
            ctx.clip()

            let peakAlpha: CGFloat = isDark ? (isLiquidGlass ? 0.44 : 0.24) : (isLiquidGlass ? 0.88 : 0.65)
            let midAlpha: CGFloat = isDark ? 0.08 : 0.16
            let tailAlpha: CGFloat = isDark ? (isLiquidGlass ? 0.26 : 0.14) : (isLiquidGlass ? 0.58 : 0.35)
            let rimColors = [
                NSColor.white.withAlphaComponent(peakAlpha).cgColor,
                NSColor.white.withAlphaComponent(midAlpha).cgColor,
                NSColor.white.withAlphaComponent(tailAlpha).cgColor
            ] as CFArray
            if let rimGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: rimColors, locations: [0.0, 0.5, 1.0]) {
                ctx.drawLinearGradient(
                    rimGrad,
                    start: CGPoint(x: bounds.minX, y: bounds.maxY),
                    end: CGPoint(x: bounds.maxX, y: bounds.minY),
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // 3. Razor-crisp outer hairline definition
        let outerPath = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: cornerRadius - 0.5,
            yRadius: cornerRadius - 0.5
        )
        outerPath.lineWidth = isSolid ? 1.0 : 0.5
        let outerStroke: NSColor = isSolid
            ? (isDark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.12))
            : (isDark ? NSColor.black.withAlphaComponent(0.32) : NSColor.black.withAlphaComponent(0.11))
        outerStroke.setStroke()
        outerPath.stroke()
    }
}

private extension NSImage {
    /// 9-slice stretchable rounded-rect mask for NSVisualEffectView.maskImage.
    /// Preserves native WindowServer vibrancy and exact rounded window shadows without layer clipping artifacts.
    static func glassMask(withCornerRadius radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Reusable SwiftUI background view that mirrors the global `GlassMaterialSettings`
/// (native Liquid Glass `NSGlassEffectView` on macOS 26+ / `NSVisualEffectView` fallback + Fresnel rim).
struct GlobalGlassBackgroundView: View {
    var cornerRadius: CGFloat = GlassPopoverPanel.cornerRadius
    @ObservedObject private var settings = GlassMaterialSettings.shared

    var body: some View {
        GlobalGlassBackdropRepresentable(
            cornerRadius: cornerRadius,
            level: settings.level,
            appearanceMode: settings.appearanceMode
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct GlobalGlassBackdropRepresentable: NSViewRepresentable {
    let cornerRadius: CGFloat
    let level: Int
    let appearanceMode: GlassAppearanceMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let fx = NSVisualEffectView()
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.material = GlassMaterialSettings.shared.effectiveVisualEffectMaterial
        return fx
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.window?.appearance = appearanceMode.nsAppearance
        nsView.appearance = appearanceMode.nsAppearance
        nsView.material = GlassMaterialSettings.shared.effectiveVisualEffectMaterial
    }
}
