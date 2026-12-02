import CoreGraphics
import Foundation
import IOKit

// Ported from Mac Mouse Fix's TouchSimulator.m + CGEventHIDEventBridge.m:
// Sends native macOS DockSwipe (3-finger trackpad swipe) gesture events so switching Spaces
// tracks the scroll wheel continuously, allowing instant mid-swipe reversal and smooth snap-back.

final class DockSwipeSimulator {
    static let shared = DockSwipeSimulator()

    enum Phase: UInt32 {
        case began = 1       // kIOHIDEventPhaseBegan (1 << 0)
        case changed = 2     // kIOHIDEventPhaseChanged (1 << 1)
        case ended = 4       // kIOHIDEventPhaseEnded (1 << 2)
        case cancelled = 8   // kIOHIDEventPhaseCancelled (1 << 3)
    }

    private let kIOHIDEventTypeVelocity: UInt32 = 9
    private let kIOHIDEventTypeDockSwipe: UInt32 = 23

    private let kIOHIDEventFieldVelocityX: UInt32 = (9 << 16) | 0
    private let kIOHIDEventFieldVelocityY: UInt32 = (9 << 16) | 1
    private let kIOHIDEventFieldVelocityZ: UInt32 = (9 << 16) | 2

    private let kIOHIDEventFieldDockSwipeMotion: UInt32 = (23 << 16) | 1
    private let kIOHIDEventFieldDockSwipeProgress: UInt32 = (23 << 16) | 2
    private let kIOHIDEventFieldDockSwipeFlavor: UInt32 = (23 << 16) | 5

    private let kIOHIDGestureFlavorDockPrimary: Int = 3
    private let kMFDockSwipeTypeHorizontal: Int = 1
    private let kIOHIDEventOptionPhaseShift: UInt32 = 24

    private typealias IOHIDEventCreateFn = @convention(c) (CFAllocator?, UInt32, UInt64, UInt32) -> UnsafeMutableRawPointer?
    private typealias IOHIDEventSetIntegerValueFn = @convention(c) (UnsafeMutableRawPointer, UInt32, Int) -> Void
    private typealias IOHIDEventSetFloatValueFn = @convention(c) (UnsafeMutableRawPointer, UInt32, Double) -> Void
    private typealias IOHIDEventAppendEventFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32) -> Void
    private typealias CFReleaseFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private var iohidCreate: IOHIDEventCreateFn?
    private var iohidSetInt: IOHIDEventSetIntegerValueFn?
    private var iohidSetFloat: IOHIDEventSetFloatValueFn?
    private var iohidAppend: IOHIDEventAppendEventFn?
    private var cfRelease: CFReleaseFn?

    // Gesture state
    private var isActive: Bool = false
    private var originOffset: Double = 0.0
    private var lastDelta: Double = 0.0
    private var recentVelocity: Double = 0.0
    private var pendingDelta: Double = 0.0
    private var lastInputTime: TimeInterval = 0
    private var animTimer: DispatchSourceTimer?

    private init() {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
        func load<T>(_ name: String, as type: T.Type) -> T? {
            if let p = dlsym(rtldDefault, name) { return unsafeBitCast(p, to: type) }
            if let h = iokit, let p = dlsym(h, name) { return unsafeBitCast(p, to: type) }
            return nil
        }
        iohidCreate = load("IOHIDEventCreate", as: IOHIDEventCreateFn.self)
        iohidSetInt = load("IOHIDEventSetIntegerValue", as: IOHIDEventSetIntegerValueFn.self)
        iohidSetFloat = load("IOHIDEventSetFloatValue", as: IOHIDEventSetFloatValueFn.self)
        iohidAppend = load("IOHIDEventAppendEvent", as: IOHIDEventAppendEventFn.self)
        cfRelease = load("CFRelease", as: CFReleaseFn.self)
    }

    var active: Bool { isActive }

    /// Feed a scroll delta (normalized so ~±10 is one wheel notch) while side button is held.
    func feedScroll(delta: Double) {
        guard abs(delta) > 0.01 else { return }
        // Clamp acceleration spikes and scale to match Mac Mouse Fix's DockSwipe sensitivity
        let clamped = max(-24.0, min(24.0, delta))
        let scaled = clamped / 160.0
        lastInputTime = ProcessInfo.processInfo.systemUptime

        // Instant direction reversal: cancel leftover momentum in the old direction immediately
        if (scaled > 0 && pendingDelta < 0) || (scaled < 0 && pendingDelta > 0) {
            pendingDelta = 0
            recentVelocity = 0
        }
        pendingDelta += scaled

        if !isActive {
            isActive = true
            originOffset = 0
            lastDelta = scaled
            let sign: Double = pendingDelta >= 0 ? 1.0 : -1.0
            let mag = min(abs(pendingDelta), max(abs(pendingDelta) * 0.32, 0.016))
            let firstStep = sign * mag
            pendingDelta -= firstStep
            recentVelocity = firstStep
            postDockSwipe(delta: firstStep, phase: .began)
            startAnimTimer()
        }
    }

    /// Finish the current swipe immediately (e.g. when the side button is released).
    func endGesture() {
        guard isActive else { return }
        stopAnimTimer()
        isActive = false
        pendingDelta = 0
        postDockSwipe(delta: 0, phase: .ended)
    }

    private func startAnimTimer() {
        guard animTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .milliseconds(8), repeating: .milliseconds(8)) // ~120Hz
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        animTimer = timer
        timer.resume()
    }

    private func stopAnimTimer() {
        animTimer?.cancel()
        animTimer = nil
    }

    private func tick() {
        guard isActive else {
            stopAnimTimer()
            return
        }

        if abs(pendingDelta) >= 0.001 {
            // Keep a steady minimum glide velocity instead of decaying to a crawl before handoff
            let sign: Double = pendingDelta >= 0 ? 1.0 : -1.0
            let mag = min(abs(pendingDelta), max(abs(pendingDelta) * 0.28, 0.015))
            let step = sign * mag
            pendingDelta -= step
            lastDelta = step
            recentVelocity = recentVelocity * 0.5 + step * 0.5
            postDockSwipe(delta: step, phase: .changed)
            return
        }

        // Hand off directly at cruising speed into Dock's native spring deceleration
        let idle = ProcessInfo.processInfo.systemUptime - lastInputTime
        if idle >= 0.030 {
            endGesture()
        }
    }

    private func postDockSwipe(delta d: Double, phase rawPhase: Phase) {
        var phase = rawPhase
        if phase == .began {
            originOffset = d
            if d != 0 { lastDelta = d }
        } else if phase == .changed {
            if d == 0 { return }
            originOffset += d
            lastDelta = d
        }

        let exitSpeed: Double
        if phase == .ended || phase == .cancelled {
            let dirSign: Double = lastDelta >= 0 ? 1.0 : -1.0
            let mag = max(abs(recentVelocity), 0.016)
            exitSpeed = dirSign * mag * 220.0
        } else {
            exitSpeed = 0.0
        }

        // If the user reversed direction back toward the origin, cancel so macOS snaps back smoothly
        if phase == .ended {
            let sameSign = (lastDelta > 0 && originOffset > 0) || (lastDelta < 0 && originOffset < 0)
            phase = sameSign ? .ended : .cancelled
        }

        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        if osVer.majorVersion >= 27,
           let create = iohidCreate,
           let setInt = iohidSetInt,
           let setFloat = iohidSetFloat,
           let append = iohidAppend,
           let release = cfRelease {

            let options: UInt32 = phase.rawValue << kIOHIDEventOptionPhaseShift
            guard let hidEvent = create(kCFAllocatorDefault, kIOHIDEventTypeDockSwipe, 0, options) else { return }

            setInt(hidEvent, kIOHIDEventFieldDockSwipeMotion, kMFDockSwipeTypeHorizontal)
            setInt(hidEvent, kIOHIDEventFieldDockSwipeFlavor, kIOHIDGestureFlavorDockPrimary)
            setFloat(hidEvent, kIOHIDEventFieldDockSwipeProgress, originOffset)

            if phase == .ended || phase == .cancelled {
                if let velEvent = create(kCFAllocatorDefault, kIOHIDEventTypeVelocity, 0, 0) {
                    setFloat(velEvent, kIOHIDEventFieldVelocityX, exitSpeed)
                    setFloat(velEvent, kIOHIDEventFieldVelocityY, exitSpeed)
                    setFloat(velEvent, kIOHIDEventFieldVelocityZ, 0.0)
                    append(hidEvent, velEvent, 0)
                    release(velEvent)
                }
            }

            guard let e30 = CGEvent(source: nil) else {
                release(hidEvent)
                return
            }
            if let type30 = CGEventType(rawValue: 30) {
                e30.type = type30
            }

            // Attach IOHIDEventRef directly into CGEvent's CGSEventRecord (+0x18 -> +0xd0),
            // matching Mac Mouse Fix CGEventHIDEventBridge.m (e30 takes ownership of hidEvent's +1 ref).
            let cgPtr = Unmanaged.passUnretained(e30).toOpaque()
            let recordPtr = cgPtr.advanced(by: 0x18).load(as: UnsafeMutableRawPointer.self)
            recordPtr.advanced(by: 0xd0).storeBytes(of: hidEvent, as: UnsafeMutableRawPointer.self)

            e30.post(tap: .cgSessionEventTap)
        } else {
            // Pre-macOS 27 fallback using CGEvent fields
            guard let e29 = CGEvent(source: nil), let e30 = CGEvent(source: nil) else { return }
            let f55 = CGEventField(rawValue: 55)!
            let f41 = CGEventField(rawValue: 41)!
            e29.setDoubleValueField(f55, value: 29)
            e29.setDoubleValueField(f41, value: 33231)

            e30.setDoubleValueField(f55, value: 30)
            e30.setDoubleValueField(CGEventField(rawValue: 110)!, value: Double(kIOHIDEventTypeDockSwipe))
            e30.setDoubleValueField(CGEventField(rawValue: 132)!, value: Double(phase.rawValue))
            e30.setDoubleValueField(CGEventField(rawValue: 134)!, value: Double(phase.rawValue))
            e30.setDoubleValueField(CGEventField(rawValue: 124)!, value: originOffset)
            let ofsBits = Int64(Float32(originOffset).bitPattern)
            e30.setIntegerValueField(CGEventField(rawValue: 135)!, value: ofsBits)
            e30.setDoubleValueField(f41, value: 33231)
            let horizontalWeird = 1.401298464324817e-45
            e30.setDoubleValueField(CGEventField(rawValue: 119)!, value: horizontalWeird)
            e30.setDoubleValueField(CGEventField(rawValue: 139)!, value: horizontalWeird)
            e30.setDoubleValueField(CGEventField(rawValue: 123)!, value: Double(kMFDockSwipeTypeHorizontal))
            e30.setDoubleValueField(CGEventField(rawValue: 165)!, value: Double(kMFDockSwipeTypeHorizontal))
            e30.setIntegerValueField(CGEventField(rawValue: 136)!, value: 0)
            if phase == .ended || phase == .cancelled {
                e30.setDoubleValueField(CGEventField(rawValue: 129)!, value: exitSpeed)
                e30.setDoubleValueField(CGEventField(rawValue: 130)!, value: exitSpeed)
            }

            e30.post(tap: .cgSessionEventTap)
            e29.post(tap: .cgSessionEventTap)
        }
    }
}
