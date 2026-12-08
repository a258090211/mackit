import Cocoa

final class MacKitAppDelegate: NSObject, NSApplicationDelegate {
    private var instanceGuard: SingleInstanceGuard?
    private var controlCenter: ControlCenterMenuController!
    private var calendar: CalendarMenuController!
    private var sysMonitor: SystemStatusMenuController!
    private var accessibilityPollTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        switch SingleInstanceGuard.acquire() {
        case .acquired(let guardLock):
            instanceGuard = guardLock
        case .rejected(.alreadyRunning):
            NSApp.terminate(nil)
            return
        case .rejected(.lockUnavailable):
            break
        }

        NSApp.setActivationPolicy(.accessory)

        // Order matters (created right-to-left in macOS menu bar):
        // 1. Control Center tool icon (rightmost)
        // 2. Calendar date icon (middle)
        // 3. System Monitor live status (leftmost)
        controlCenter = ControlCenterMenuController()
        calendar = CalendarMenuController()
        sysMonitor = SystemStatusMenuController()

        controlCenter.onWillOpen = { [weak self] in
            self?.calendar.closePopover()
            self?.sysMonitor.closePopover()
            MiniLaunchpadController.shared.hide()
        }
        calendar.onWillOpen = { [weak self] in
            self?.controlCenter.closePopover()
            self?.sysMonitor.closePopover()
            MiniLaunchpadController.shared.hide()
        }
        sysMonitor.onWillOpen = { [weak self] in
            self?.controlCenter.closePopover()
            self?.calendar.closePopover()
            MiniLaunchpadController.shared.hide()
        }

        // Restore persistent always-on caffeinate if previously enabled
        HardwareControl.shared.restoreCaffeinateIfNeeded()

        // Preload Mini Launchpad app catalog in background for instant popup
        MiniLaunchpadController.shared.preload()

        // Zero-Accessibility global hotkeys (Carbon)
        GlobalHotKeyManager.shared.onTrigger = { [weak self] action in
            switch action {
            case .toggleMiniLaunchpad:
                self?.controlCenter.closePopover()
                self?.calendar.closePopover()
                self?.sysMonitor.closePopover()
                MiniLaunchpadController.shared.toggle()
            case .toggleCalendar:
                self?.controlCenter.closePopover()
                self?.sysMonitor.closePopover()
                MiniLaunchpadController.shared.hide()
                self?.calendar.togglePopover()
            case .toggleCaffeinate:
                HardwareControl.shared.toggleCaffeinate()
            case .startCleanMode:
                self?.controlCenter.closePopover()
                self?.calendar.closePopover()
                self?.sysMonitor.closePopover()
                MiniLaunchpadController.shared.hide()
                HardwareControl.shared.startCleanMode()
            }
        }
        GlobalHotKeyManager.shared.start()

        // Start MouseFix engine if Accessibility permission is already granted
        MouseFixEngine.shared.start()
        UpdateManager.shared.startAutoCheck()

        // Poll for newly granted Accessibility permission ONLY until granted, then invalidate timer.
        if !MouseFixEngine.shared.hasAccessibilityPermission {
            accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] timer in
                if MouseFixEngine.shared.hasAccessibilityPermission {
                    if MouseFixEngine.shared.config.enabled {
                        MouseFixEngine.shared.start()
                    }
                    timer.invalidate()
                    self?.accessibilityPollTimer = nil
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil
        MoleModel.shared.stopPreview()
        MoleModel.shared.stopInstall()
        HardwareControl.shared.stopCaffeinate(clearPersistence: false)
        MouseFixEngine.shared.stop()
        LogitechButtonDiverter.shared.restoreNativeBehavior()
    }
}

let app = NSApplication.shared
let delegate = MacKitAppDelegate()
app.delegate = delegate
app.run()
