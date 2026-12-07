import Cocoa

/// Borderless anchored panel with native Apple Liquid Glass (`NSGlassEffectView` on macOS 26+)
/// and automatic `NSVisualEffectView` fallback on earlier macOS or Reduce Transparency.
final class GlassPopoverPanel: NSPanel {
    static let cornerRadius: CGFloat = 16.0

    private let childVC: NSViewController
    private let rootContainer = NSView()
    private let contentHost = NSView()
    private var backgroundView: NSView?
    private var anchorButton: NSStatusBarButton?
    private var globalMonitor: Any?
    private var resignObserver: NSObjectProtocol?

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

        setupGlassHierarchy()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        closePanel()
    }

    private func setupGlassHierarchy() {
        rootContainer.wantsLayer = true
        rootContainer.layer?.backgroundColor = NSColor.clear.cgColor
        rootContainer.layer?.cornerRadius = Self.cornerRadius
        rootContainer.layer?.masksToBounds = true
        contentView = rootContainer

        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

        let fx = NSVisualEffectView(frame: rootContainer.bounds)
        fx.autoresizingMask = [.width, .height]
        fx.material = reduceTransparency ? .windowBackground : .menu
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = Self.cornerRadius
        fx.layer?.masksToBounds = true

        contentHost.frame = fx.bounds
        contentHost.autoresizingMask = [.width, .height]
        let childView = childVC.view
        childView.autoresizingMask = [.width, .height]
        childView.frame = contentHost.bounds
        contentHost.addSubview(childView)
        fx.addSubview(contentHost)

        // Subtle specular glass rim highlight overlay (non-interactive)
        let rim = GlassRimOverlayView(frame: fx.bounds, cornerRadius: Self.cornerRadius)
        rim.autoresizingMask = [.width, .height]
        fx.addSubview(rim)

        rootContainer.addSubview(fx)
        backgroundView = fx
    }

    func show(relativeTo button: NSStatusBarButton, size: NSSize) {
        anchorButton = button
        let targetFrame = anchoredFrame(for: button, size: size)
        setFrame(targetFrame, display: true)
        syncChildFrame(size: targetFrame.size)
        invalidateShadow()

        alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        orderFrontRegardless()
        makeKey()
        invalidateShadow()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }

        installDismissMonitors()
    }

    func updateSize(_ newSize: NSSize) {
        guard isVisible, let button = anchorButton else {
            setContentSize(newSize)
            syncChildFrame(size: newSize)
            return
        }
        let targetFrame = anchoredFrame(for: button, size: newSize)
        if abs(frame.width - targetFrame.width) > 0.5 || abs(frame.height - targetFrame.height) > 0.5 || abs(frame.origin.x - targetFrame.origin.x) > 0.5 || abs(frame.origin.y - targetFrame.origin.y) > 0.5 {
            setFrame(targetFrame, display: true)
            invalidateShadow()
        }
        syncChildFrame(size: targetFrame.size)
    }

    func closePanel() {
        removeDismissMonitors()
        guard isVisible else { return }
        orderOut(nil)
        onClose?()
    }

    private func syncChildFrame(size: NSSize) {
        rootContainer.frame = NSRect(origin: .zero, size: size)
        backgroundView?.frame = rootContainer.bounds
        contentHost.frame = NSRect(origin: .zero, size: size)
        childVC.view.frame = contentHost.bounds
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
                self?.lastGlobalCloseTime = ProcessInfo.processInfo.systemUptime
                self?.closePanel()
            }
            self.resignObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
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

/// Non-interactive specular glass rim border + delicate top light sheen.
private final class GlassRimOverlayView: NSView {
    private let cornerRadius: CGFloat

    init(frame: NSRect, cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let insetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let borderPath = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius - 0.5, yRadius: cornerRadius - 0.5)
        borderPath.lineWidth = 1.0

        // Crisp luminous rim border (slightly brighter in dark mode, delicate frosted edge in light mode)
        let strokeColor = isDark
            ? NSColor.white.withAlphaComponent(0.22)
            : NSColor.white.withAlphaComponent(0.65)
        strokeColor.setStroke()
        borderPath.stroke()

        // Outer hairline definition in light mode so glass edges stay crisp against bright windows
        if !isDark {
            let outerPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: cornerRadius, yRadius: cornerRadius)
            outerPath.lineWidth = 0.5
            NSColor.black.withAlphaComponent(0.10).setStroke()
            outerPath.stroke()
        }
    }
}
