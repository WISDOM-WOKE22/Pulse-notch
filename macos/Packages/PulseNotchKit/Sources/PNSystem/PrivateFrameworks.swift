import Foundation
import CoreGraphics

/// Private frameworks are loaded with `dlopen` at run time, never linked, so a missing symbol on
/// a future macOS degrades one feature instead of stopping the app from launching (PRD §8.4).
enum PrivateFramework {
    static func open(_ path: String) -> UnsafeMutableRawPointer? { dlopen(path, RTLD_LAZY) }

    static func symbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, as _: T.Type) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }
}

/// Built-in display brightness through DisplayServices (F4). External displays need DDC (post-1.0).
public struct DisplayBrightness: Sendable {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    nonisolated(unsafe) private static let handle = PrivateFramework.open(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices")
    private static let getFn = PrivateFramework.symbol(handle, "DisplayServicesGetBrightness", as: Get.self)
    private static let setFn = PrivateFramework.symbol(handle, "DisplayServicesSetBrightness", as: Set.self)

    public static var isAvailable: Bool { getFn != nil && setFn != nil }

    /// 0…1, or nil if the display doesn't support it.
    public static func get(_ display: CGDirectDisplayID = CGMainDisplayID()) -> Float? {
        guard let getFn else { return nil }
        var value: Float = 0
        return getFn(display, &value) == 0 ? value : nil
    }

    @discardableResult
    public static func set(_ value: Float, display: CGDirectDisplayID = CGMainDisplayID()) -> Bool {
        guard let setFn else { return false }
        return setFn(display, max(0, min(1, value))) == 0
    }
}

/// Direct MediaRemote access. On macOS 15.4+ Apple limits it to entitled processes, which is why
/// PulseNotch reads Now Playing through mediaremote-adapter instead (MUSIC.md §3). This probe
/// only reports whether direct access still returns data.
public enum MediaRemoteProbe {
    private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void

    public static var frameworkLoads: Bool {
        PrivateFramework.open("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote") != nil
    }

    /// Calls `MRMediaRemoteGetNowPlayingInfo` and returns how many keys came back
    /// (nil = the symbol is missing; 0 = no data, typically blocked or nothing playing).
    public static func nowPlayingKeyCount(timeout: TimeInterval = 1.5) -> Int? {
        let h = PrivateFramework.open("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote")
        guard let fn = PrivateFramework.symbol(h, "MRMediaRemoteGetNowPlayingInfo", as: GetInfo.self) else { return nil }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var count = 0
        fn(DispatchQueue.global()) { dict in
            count = (dict as? [String: Any])?.count ?? 0
            done.signal()
        }
        return done.wait(timeout: .now() + timeout) == .success ? count : 0
    }
}

/// Keyboard backlight through CoreBrightness `KeyboardBrightnessClient` (F4). Verified on macOS 15+
/// (Apple silicon, built-in keyboard): `copyKeyboardBacklightIDs`, `brightnessForKeyboard:` (0…1,
/// the user's level, not the idle-dimmed one) and `setBrightness:forKeyboard:` all work.
@MainActor
public enum KeyboardBacklight {
    private typealias GetF = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias GetB = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias SetF = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let client: NSObject? = {
        guard PrivateFramework.open("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness") != nil,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let c = cls.init()
        for s in ["copyKeyboardBacklightIDs", "brightnessForKeyboard:", "setBrightness:forKeyboard:"] where !c.responds(to: NSSelectorFromString(s)) { return nil }
        return c
    }()

    /// The built-in keyboard's id (first one listed).
    private static let keyboardID: UInt64? = {
        guard let c = client, let ids = c.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?.takeRetainedValue() as? [NSNumber] else { return nil }
        return ids.first?.uint64Value
    }()

    private static func imp<T>(_ name: String, _: T.Type) -> (NSObject, Selector, T)? {
        guard let c = client, let m = class_getMethodImplementation(type(of: c), NSSelectorFromString(name)) else { return nil }
        return (c, NSSelectorFromString(name), unsafeBitCast(m, to: T.self))
    }

    public static var isAvailable: Bool { keyboardID != nil }

    public static func get() -> Float? {
        guard let id = keyboardID, let (c, s, f) = imp("brightnessForKeyboard:", GetF.self) else { return nil }
        let v = f(c, s, id)
        return v.isFinite ? max(0, min(1, v)) : nil
    }

    /// Idle-dimmed or suppressed (lid closed, bright room): changes then are not the user's.
    public static var isDimmedOrSuppressed: Bool {
        guard let id = keyboardID else { return false }
        for name in ["isBacklightDimmedOnKeyboard:", "isBacklightSuppressedOnKeyboard:"] {
            if let (c, s, f) = imp(name, GetB.self), c.responds(to: s), f(c, s, id) { return true }
        }
        return false
    }

    @discardableResult
    public static func set(_ value: Float) -> Bool {
        guard let id = keyboardID, let (c, s, f) = imp("setBrightness:forKeyboard:", SetF.self) else { return false }
        return f(c, s, max(0, min(1, value)), id)
    }
}
