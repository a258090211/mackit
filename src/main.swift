import Cocoa

final class MacKitAppDelegate: NSObject, NSApplicationDelegate {
    private var controlCenter: ControlCenterMenuController!
    private var calendar: CalendarMenuController!
    private var sysMonitor: SystemStatusMenuController!

    func applicationDidFinishLaunching(_ notification: Notification) {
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

        // Start MouseFix engine if Accessibility permission is already granted
        MouseFixEngine.shared.start()
        UpdateManager.shared.startAutoCheck()

        // Periodically check if Accessibility was newly granted so MouseFix starts automatically without restart
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
            if MouseFixEngine.shared.config.enabled && MouseFixEngine.shared.hasAccessibilityPermission {
                MouseFixEngine.shared.start()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MoleModel.shared.stopPreview()
        HardwareControl.shared.stopCaffeinate(clearPersistence: false)
        MouseFixEngine.shared.stop()
        LogitechButtonDiverter.shared.restoreNativeBehavior()
    }
}

let app = NSApplication.shared
let delegate = MacKitAppDelegate()
app.delegate = delegate
app.run()
