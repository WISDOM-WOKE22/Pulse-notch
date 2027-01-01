import AppKit
import ApplicationServices

/// Volume, brightness and keyboard-backlight keys, intercepted before macOS draws its own HUD (F4).
/// Needs the Accessibility permission. S12 wires it to CoreAudio and the HUD; this is the S06 probe.
public enum MediaKey: Int32, Sendable {
    // NX_KEYTYPE_* from IOKit/hidsystem/ev_keymap.h
    case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    case illuminationUp = 21, illuminationDown = 22
    case play = 16, next = 17, previous = 18
}

public enum MediaKeyTapProbe {
    /// `NSEvent.EventType.systemDefined`
    static let systemDefinedType: UInt32 = 14

    /// Is PulseNotch (or the terminal running the probe) trusted for Accessibility?
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Prompts for Accessibility (shows the system dialog once).
    public static func requestTrust() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Tries to create a listen-only tap on system-defined events. Creating it is the test:
    /// it fails without the permission. The tap is released at once.
    public static func canCreateTap() -> Bool {
        let mask = CGEventMask(1) << CGEventMask(systemDefinedType)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
                                          userInfo: nil) else { return false }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        return true
    }

    /// Decodes the media key from a system-defined event's `data1` (subtype 8).
    public static func decode(subtype: Int16, data1: Int) -> (key: MediaKey, isDown: Bool, isRepeat: Bool)? {
        guard subtype == 8 else { return nil }
        let code = Int32((data1 & 0xFFFF_0000) >> 16)
        let flags = data1 & 0x0000_FFFF
        guard let key = MediaKey(rawValue: code) else { return nil }
        let isDown = ((flags & 0xFF00) >> 8) == 0xA
        return (key, isDown, (flags & 0x1) == 1)
    }
}

/// Intercepts volume and brightness keys so PulseNotch can apply them itself and macOS never
/// draws its own HUD (FEATURES F4 "System HUD suppression", off by default, needs Accessibility).
///
/// If macOS disables the tap (timeout or user input), it is re-enabled at once. After 3 failures
/// within 60 s suppression switches off and `onGiveUp` is called, so the user isn't left without
/// working keys.
@MainActor
public final class MediaKeyTap {
    public var onKey: (@MainActor (MediaKey, _ fine: Bool) -> Void)?
    public var onGiveUp: (@MainActor () -> Void)?
    /// Keys PulseNotch takes over. Everything else passes through untouched.
    public var handled: Set<MediaKey> = [.soundUp, .soundDown, .mute, .brightnessUp, .brightnessDown]
    public private(set) var isRunning = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var failures: [Date] = []

    public init() {}

    /// Returns false if the tap can't be created (Accessibility not granted).
    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1) << CGEventMask(MediaKeyTapProbe.systemDefinedType)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: mediaKeyTapCallback, userInfo: refcon) else {
            return false
        }
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        source = src
        isRunning = true
        return true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        isRunning = false
    }

    /// Called from the C callback on the main run loop. Returns true to swallow the event.
    fileprivate func handle(type: CGEventType, info: (subtype: Int16, data1: Int, flags: CGEventFlags)?) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let now = Date()
            failures = failures.filter { now.timeIntervalSince($0) < 60 } + [now]
            if failures.count >= 3 {
                stop()
                onGiveUp?()
            } else if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }
        guard type.rawValue == MediaKeyTapProbe.systemDefinedType, let info,
              let decoded = MediaKeyTapProbe.decode(subtype: info.subtype, data1: info.data1),
              handled.contains(decoded.key) else { return false }
        if decoded.isDown {
            let flags = info.flags
            let fine = flags.contains(.maskAlternate) && flags.contains(.maskShift)
            onKey?(decoded.key, fine)
        }
        return true // swallow both down and up, so macOS shows nothing
    }
}

private func mediaKeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                 refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
    // Read what we need from the event here, so nothing non-Sendable crosses into the main actor.
    var info: (subtype: Int16, data1: Int, flags: CGEventFlags)?
    if type.rawValue == MediaKeyTapProbe.systemDefinedType, let ns = NSEvent(cgEvent: event) {
        info = (ns.subtype.rawValue, ns.data1, event.flags)
    }
    let captured = info
    let swallow = MainActor.assumeIsolated { tap.handle(type: type, info: captured) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
