import Cocoa
import CoreGraphics
import Foundation
import IOKit.hid

// Ported from Mac Mouse Fix's LogitechButtonDiverter.m:
// Newer Logitech mice (MX Master 3/3S, MX Anywhere 3/3S, M650, Lift, etc.) do not report
// side button "held down" state natively over standard HID without Logi Options+.
// Using HID++ 2.0 feature 0x1B04 (ReprogControlsV4), we temporarily divert Back (0x0053)
// and Forward (0x0056) so the firmware sends real press + release notifications, which we
// translate into standard CGEvent otherMouseDown / otherMouseUp events.

final class LogitechButtonDiverter {
    static let shared = LogitechButtonDiverter()

    private let logiVendorID: Int = 0x046D

    private let hidppReportShort: UInt8 = 0x10
    private let hidppReportLong: UInt8 = 0x11
    private let hidppLongLength: Int = 20
    private let hidppDeviceIndexDirect: UInt8 = 0xFF
    private let hidppMaxReceiverSlots: UInt8 = 6
    private let hidppSoftwareID: UInt8 = 0x0C
    private let hidppErrorFeatureIndex: UInt8 = 0xFF
    private let hidppResponseTimeout: TimeInterval = 0.6

    private let featureReprogControlsV4: UInt16 = 0x1B04
    private let featureWirelessStatus: UInt16 = 0x1D4B
    private let hidpp1NotificationDeviceConnection: UInt8 = 0x41

    private let cidInfoFlagDivertable: UInt8 = 0x20
    private let cidReportingDivert: UInt8 = 0x01
    private let cidReportingDivertValid: UInt8 = 0x02

    private let verifyInterval: TimeInterval = 30.0

    // Control IDs -> 1-based mouse button number (4 = Back, 5 = Forward)
    private let wantedControls: [(cid: UInt16, button: Int)] = [
        (0x0053, 4), // Back
        (0x0056, 5), // Forward
    ]

    private final class LogiTarget {
        let deviceIndex: UInt8
        var reprogFeatureIndex: UInt8 = 0
        var wirelessFeatureIndex: UInt8 = 0
        var name: String
        var buttonForCID: [UInt16: Int] = [:]
        var pressedCIDs: [UInt16] = []

        init(deviceIndex: UInt8, name: String) {
            self.deviceIndex = deviceIndex
            self.name = name
        }
    }

    private final class LogiInterface {
        let device: IOHIDDevice
        let name: String
        let productID: UInt16
        let isReceiver: Bool
        var isOpen: Bool = false
        var targets: [LogiTarget] = []

        var reportBuffer = [UInt8](repeating: 0, count: 64)
        var waiting: Bool = false
        var gotResponse: Bool = false
        var pendingDeviceIndex: UInt8 = 0
        var pendingFeatureIndex: UInt8 = 0
        var pendingFunction: UInt8 = 0
        var responseBytes = [UInt8](repeating: 0, count: 20)

        init(device: IOHIDDevice, name: String, productID: UInt16, isReceiver: Bool) {
            self.device = device
            self.name = name
            self.productID = productID
            self.isReceiver = isReceiver
        }

        func target(for deviceIndex: UInt8) -> LogiTarget? {
            targets.first { $0.deviceIndex == deviceIndex }
        }
    }

    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private let threadReady = NSCondition()
    private var isStarted = false

    private var manager: IOHIDManager?
    private var interfaces: [LogiInterface] = []
    private let interfacesLock = NSLock()

    private var workQueue: [() -> Void] = []
    private let workQueueLock = NSLock()
    private var isDraining = false
    private var wakeObserver: NSObjectProtocol?

    private init() {}

    func start() {
        guard !isStarted else { return }
        isStarted = true
        startThread()
        enqueue { [weak self] in
            self?.setUpManager()
        }
        observeSystemWake()
    }

    func restoreNativeBehavior() {
        interfacesLock.lock()
        let currentInterfaces = interfaces
        interfacesLock.unlock()

        for iface in currentInterfaces {
            guard iface.isOpen else { continue }
            for target in iface.targets {
                guard target.reprogFeatureIndex != 0 else { continue }
                for cid in target.buttonForCID.keys {
                    var packet = [UInt8](repeating: 0, count: hidppLongLength)
                    packet[0] = hidppReportLong
                    packet[1] = target.deviceIndex
                    packet[2] = target.reprogFeatureIndex
                    packet[3] = (0x03 << 4) | hidppSoftwareID
                    packet[4] = UInt8((cid >> 8) & 0xFF)
                    packet[5] = UInt8(cid & 0xFF)
                    packet[6] = cidReportingDivertValid // divert = 0
                    IOHIDDeviceSetReport(iface.device, kIOHIDReportTypeOutput, CFIndex(hidppReportLong), packet, packet.count)
                }
                target.buttonForCID.removeAll()
            }
        }
    }

    private static func isReceiverPID(_ pid: UInt16) -> Bool {
        pid == 0xC52B || pid == 0xC532 || pid == 0xC534 || pid == 0xC548 || pid == 0xC547
    }

    // MARK: - Thread & Work Queue

    private func startThread() {
        threadReady.lock()
        let t = Thread { [weak self] in
            self?.threadMain()
        }
        t.name = "com.local.mackit.logitech-hidpp"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
        while runLoop == nil {
            threadReady.wait(until: Date(timeIntervalSinceNow: 0.1))
        }
        threadReady.unlock()
    }

    private func threadMain() {
        autoreleasepool {
            let rl = CFRunLoopGetCurrent()!
            var ctx = CFRunLoopSourceContext()
            if let emptySource = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &ctx) {
                CFRunLoopAddSource(rl, emptySource, .commonModes)
            }
            if let timer = CFRunLoopTimerCreateWithHandler(
                kCFAllocatorDefault,
                CFAbsoluteTimeGetCurrent() + verifyInterval,
                verifyInterval,
                0,
                0,
                { [weak self] _ in
                    self?.enqueue { [weak self] in
                        self?.verifyAll(force: false)
                    }
                }
            ) {
                CFRunLoopAddTimer(rl, timer, .commonModes)
            }

            threadReady.lock()
            runLoop = rl
            threadReady.signal()
            threadReady.unlock()
        }

        while true {
            autoreleasepool {
                CFRunLoopRun()
            }
        }
    }

    private func enqueue(_ block: @escaping () -> Void) {
        guard let rl = runLoop else { return }
        workQueueLock.lock()
        workQueue.append(block)
        workQueueLock.unlock()

        CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            self?.drain()
        }
        CFRunLoopWakeUp(rl)
    }

    private func drain() {
        guard !isDraining else { return }
        isDraining = true
        while true {
            workQueueLock.lock()
            let job = workQueue.isEmpty ? nil : workQueue.removeFirst()
            workQueueLock.unlock()
            guard let job = job else { break }
            autoreleasepool { job() }
        }
        isDraining = false
    }

    private func enqueueAfterDelay(_ delay: TimeInterval, block: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.enqueue(block)
        }
    }

    // MARK: - IOHIDManager

    private func setUpManager() {
        guard let rl = runLoop else { return }
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = mgr

        let matching: [[String: Any]] = [
            // Bluetooth LE HID++ collection
            [kIOHIDVendorIDKey: logiVendorID, kIOHIDDeviceUsagePageKey: 0xFF43, kIOHIDDeviceUsageKey: 0x0202],
            // USB, Bolt & Unifying receiver HID++ collections
            [kIOHIDVendorIDKey: logiVendorID, kIOHIDDeviceUsagePageKey: 0xFF00, kIOHIDDeviceUsageKey: 0x0001],
            [kIOHIDVendorIDKey: logiVendorID, kIOHIDDeviceUsagePageKey: 0xFF00, kIOHIDDeviceUsageKey: 0x0002],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(mgr, matching as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            let diverter = Unmanaged<LogitechButtonDiverter>.fromOpaque(ctx).takeUnretainedValue()
            diverter.enqueue {
                diverter.handleInterfaceMatched(device)
            }
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            let diverter = Unmanaged<LogitechButtonDiverter>.fromOpaque(ctx).takeUnretainedValue()
            diverter.enqueue {
                diverter.handleInterfaceRemoved(device)
            }
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
        _ = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func interface(for device: IOHIDDevice) -> LogiInterface? {
        let uid = IOHIDDeviceGetProperty(device, kIOHIDUniqueIDKey as CFString) as? NSNumber
        for iface in interfaces {
            if iface.device === device { return iface }
            let otherUID = IOHIDDeviceGetProperty(iface.device, kIOHIDUniqueIDKey as CFString) as? NSNumber
            if let uid = uid, let otherUID = otherUID, uid == otherUID {
                return iface
            }
        }
        return nil
    }

    private func handleInterfaceMatched(_ device: IOHIDDevice) {
        guard let rl = runLoop else { return }
        if interface(for: device) != nil { return }

        let name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "Logitech device"
        let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.uint16Value ?? 0
        let isReceiver = Self.isReceiverPID(productID)

        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return
        }

        let iface = LogiInterface(device: device, name: name, productID: productID, isReceiver: isReceiver)
        iface.isOpen = true

        let ifacePtr = Unmanaged.passUnretained(iface).toOpaque()
        iface.reportBuffer.withUnsafeMutableBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            IOHIDDeviceRegisterInputReportCallback(
                device,
                base,
                buf.count,
                { context, result, _, _, reportID, report, length in
                    guard let context = context else { return }
                    let iface = Unmanaged<LogiInterface>.fromOpaque(context).takeUnretainedValue()
                    LogitechButtonDiverter.shared.handleInputReport(
                        iface: iface,
                        result: result,
                        reportID: reportID,
                        report: report,
                        length: length
                    )
                },
                ifacePtr
            )
        }
        IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)

        interfacesLock.lock()
        interfaces.append(iface)
        interfacesLock.unlock()

        if iface.isReceiver {
            for slot in 1...hidppMaxReceiverSlots {
                let target = LogiTarget(deviceIndex: slot, name: "\(name) slot \(slot)")
                iface.targets.append(target)
                activateTarget(target, on: iface)
            }
        } else {
            let target = LogiTarget(deviceIndex: hidppDeviceIndexDirect, name: name)
            iface.targets.append(target)
            activateTarget(target, on: iface)
        }
    }

    private func handleInterfaceRemoved(_ device: IOHIDDevice) {
        guard let rl = runLoop, let iface = interface(for: device) else { return }
        for target in iface.targets {
            releaseAllPressed(on: target)
        }
        if iface.isOpen {
            iface.reportBuffer.withUnsafeMutableBufferPointer { buf in
                if let base = buf.baseAddress {
                    IOHIDDeviceRegisterInputReportCallback(iface.device, base, buf.count, nil, nil)
                }
            }
            IOHIDDeviceUnscheduleFromRunLoop(iface.device, rl, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(iface.device, IOOptionBits(kIOHIDOptionsTypeNone))
            iface.isOpen = false
        }
        interfacesLock.lock()
        interfaces.removeAll { $0 === iface }
        interfacesLock.unlock()
    }

    // MARK: - HID++ 2.0 Protocol

    /// Returns 0 on success, 1 on HID++ error, -1 on transport failure / timeout.
    private func request(
        on iface: LogiInterface,
        deviceIndex: UInt8,
        feature: UInt8,
        function: UInt8,
        params: [UInt8] = []
    ) -> Int {
        guard iface.isOpen else { return -1 }

        var packet = [UInt8](repeating: 0, count: hidppLongLength)
        packet[0] = hidppReportLong
        packet[1] = deviceIndex
        packet[2] = feature
        packet[3] = (function << 4) | hidppSoftwareID
        for i in 0..<min(params.count, hidppLongLength - 4) {
            packet[4 + i] = params[i]
        }

        iface.gotResponse = false
        iface.waiting = true
        iface.pendingDeviceIndex = deviceIndex
        iface.pendingFeatureIndex = feature
        iface.pendingFunction = function

        let r = IOHIDDeviceSetReport(iface.device, kIOHIDReportTypeOutput, CFIndex(hidppReportLong), packet, packet.count)
        if r != kIOReturnSuccess {
            iface.waiting = false
            return -1
        }

        let deadline = CFAbsoluteTimeGetCurrent() + hidppResponseTimeout
        while !iface.gotResponse && CFAbsoluteTimeGetCurrent() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.005, true)
        }
        iface.waiting = false

        if !iface.gotResponse { return -1 }
        if iface.responseBytes[2] == hidppErrorFeatureIndex { return 1 }
        return 0
    }

    private func featureIndex(of featureID: UInt16, on iface: LogiInterface, deviceIndex: UInt8) -> (index: UInt8, responded: Bool) {
        let params: [UInt8] = [UInt8((featureID >> 8) & 0xFF), UInt8(featureID & 0xFF)]
        let r = request(on: iface, deviceIndex: deviceIndex, feature: 0x00, function: 0x00, params: params)
        if r == -1 { return (0, false) }
        if r != 0 { return (0, true) }
        return (iface.responseBytes[4], true)
    }

    private func activateTarget(_ target: LogiTarget, on iface: LogiInterface) {
        releaseAllPressed(on: target)
        target.buttonForCID.removeAll()
        target.reprogFeatureIndex = 0
        target.wirelessFeatureIndex = 0

        let reprog = featureIndex(of: featureReprogControlsV4, on: iface, deviceIndex: target.deviceIndex)
        guard reprog.responded, reprog.index != 0 else { return }
        target.reprogFeatureIndex = reprog.index
        target.wirelessFeatureIndex = featureIndex(of: featureWirelessStatus, on: iface, deviceIndex: target.deviceIndex).index

        // Enumerate controls: getCount (fn 0) + getCidInfo (fn 1)
        guard request(on: iface, deviceIndex: target.deviceIndex, feature: reprog.index, function: 0x00) == 0 else { return }
        let count = Int(iface.responseBytes[4])
        var flagsForCID: [UInt16: UInt8] = [:]
        for i in 0..<count {
            if request(on: iface, deviceIndex: target.deviceIndex, feature: reprog.index, function: 0x01, params: [UInt8(i)]) != 0 {
                continue
            }
            let cid = (UInt16(iface.responseBytes[4]) << 8) | UInt16(iface.responseBytes[5])
            flagsForCID[cid] = iface.responseBytes[8]
        }

        // Divert Back (0x0053) and Forward (0x0056)
        for item in wantedControls {
            guard let flags = flagsForCID[item.cid], (flags & cidInfoFlagDivertable) != 0 else { continue }
            if setDivert(true, cid: item.cid, on: iface, target: target) {
                target.buttonForCID[item.cid] = item.button
            }
        }
    }

    private func setDivert(_ divert: Bool, cid: UInt16, on iface: LogiInterface, target: LogiTarget) -> Bool {
        let flags: UInt8 = cidReportingDivertValid | (divert ? cidReportingDivert : 0)
        let params: [UInt8] = [UInt8((cid >> 8) & 0xFF), UInt8(cid & 0xFF), flags, 0, 0]
        return request(on: iface, deviceIndex: target.deviceIndex, feature: target.reprogFeatureIndex, function: 0x03, params: params) == 0
    }

    private func isDiverted(cid: UInt16, on iface: LogiInterface, target: LogiTarget) -> Int {
        let params: [UInt8] = [UInt8((cid >> 8) & 0xFF), UInt8(cid & 0xFF)]
        let r = request(on: iface, deviceIndex: target.deviceIndex, feature: target.reprogFeatureIndex, function: 0x02, params: params)
        if r != 0 { return -1 }
        return (iface.responseBytes[6] & cidReportingDivert) != 0 ? 1 : 0
    }

    private func verifyAll(force: Bool) {
        interfacesLock.lock()
        let snapshot = interfaces
        interfacesLock.unlock()

        for iface in snapshot {
            for target in iface.targets {
                if target.reprogFeatureIndex == 0 {
                    if force || iface.isReceiver {
                        activateTarget(target, on: iface)
                    }
                    continue
                }
                guard let firstCID = target.buttonForCID.keys.first else { continue }
                let state = force ? 0 : isDiverted(cid: firstCID, on: iface, target: target)
                if state == 1 { continue }
                if state == -1 && !force { continue }
                activateTarget(target, on: iface)
            }
        }
    }

    // MARK: - Input Reports

    private func handleInputReport(
        iface: LogiInterface,
        result: IOReturn,
        reportID: UInt32,
        report: UnsafeMutablePointer<UInt8>,
        length: CFIndex
    ) {
        guard result == kIOReturnSuccess, length >= 4 else { return }
        guard reportID == UInt32(hidppReportLong) || reportID == UInt32(hidppReportShort) else { return }

        var r = [UInt8](repeating: 0, count: hidppLongLength)
        let n: Int
        if report[0] == UInt8(reportID) {
            n = min(Int(length), hidppLongLength)
            for i in 0..<n { r[i] = report[i] }
        } else {
            r[0] = UInt8(reportID)
            n = min(Int(length) + 1, hidppLongLength)
            for i in 1..<n { r[i] = report[i - 1] }
        }
        guard n >= 5 else { return }

        let deviceIndex = r[1]
        let featureIndex = r[2]
        let function = r[3] >> 4
        let softwareID = r[3] & 0x0F

        // Response to pending request?
        if iface.waiting && deviceIndex == iface.pendingDeviceIndex {
            let isReply = (featureIndex == iface.pendingFeatureIndex && function == iface.pendingFunction && softwareID == hidppSoftwareID)
            let isError = (featureIndex == hidppErrorFeatureIndex && r[4] == iface.pendingFeatureIndex && (r[5] >> 4) == iface.pendingFunction && (r[5] & 0x0F) == hidppSoftwareID)
            if isReply || isError {
                iface.responseBytes = r
                iface.gotResponse = true
                return
            }
        }

        // HID++ 1.0 receiver device connection notification
        if iface.isReceiver && featureIndex == hidpp1NotificationDeviceConnection {
            let linkEstablished = (r[4] & 0x40) == 0
            if linkEstablished, let target = iface.target(for: deviceIndex) {
                enqueueAfterDelay(0.5) { [weak self] in
                    self?.activateTarget(target, on: iface)
                }
            }
            return
        }

        // HID++ 2.0 notifications carry softwareID == 0
        guard softwareID == 0 else { return }
        guard let target = iface.target(for: deviceIndex), target.reprogFeatureIndex != 0 else { return }

        if featureIndex == target.reprogFeatureIndex && function == 0x00 {
            handleDivertedButtons(r, length: n, target: target)
        } else if target.wirelessFeatureIndex != 0 && featureIndex == target.wirelessFeatureIndex && function == 0x00 {
            enqueueAfterDelay(0.3) { [weak self] in
                self?.activateTarget(target, on: iface)
            }
        }
    }

    private func handleDivertedButtons(_ r: [UInt8], length n: Int, target: LogiTarget) {
        var nowPressed: [UInt16] = []
        var offset = 4
        while offset + 1 < n && offset < 12 {
            let cid = (UInt16(r[offset]) << 8) | UInt16(r[offset + 1])
            if cid != 0 { nowPressed.append(cid) }
            offset += 2
        }

        // Releases first, then presses
        for cid in target.pressedCIDs where !nowPressed.contains(cid) {
            postCID(cid, down: false, target: target)
        }
        for cid in nowPressed where !target.pressedCIDs.contains(cid) {
            postCID(cid, down: true, target: target)
        }
        target.pressedCIDs = nowPressed
    }

    private func releaseAllPressed(on target: LogiTarget) {
        for cid in target.pressedCIDs {
            postCID(cid, down: false, target: target)
        }
        target.pressedCIDs.removeAll()
    }

    private func postCID(_ cid: UInt16, down: Bool, target: LogiTarget) {
        guard let button = target.buttonForCID[cid] else { return }
        let cgButtonRaw = UInt32(button - 1)
        guard let cgBtn = CGMouseButton(rawValue: cgButtonRaw) else { return }

        let loc = CGEvent(source: nil)?.location ?? .zero
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: down ? .otherMouseDown : .otherMouseUp,
            mouseCursorPosition: loc,
            mouseButton: cgBtn
        ) else { return }

        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button - 1))
        event.post(tap: .cghidEventTap)
    }

    // MARK: - System Wake

    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.enqueueAfterDelay(3.0) { [weak self] in
                self?.verifyAll(force: true)
            }
        }
    }
}
