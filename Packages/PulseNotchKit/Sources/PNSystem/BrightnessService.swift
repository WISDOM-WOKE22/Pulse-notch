import AppKit
import PNCore

/// Built-in display brightness HUD (FEATURES F4).
///
/// There is no change event for brightness, so it polls at 1 Hz only while the HUD is enabled.
/// Auto-brightness drifts slowly; a HUD is shown only for jumps of at least half a key step,
/// so ambient adjustments don't keep popping the island. Keys handled by the media-key tap
/// show the HUD at once.
@MainActor
public final class BrightnessService: NotchService {
    public let id = "system.brightness"
    public let category = ActivityCategory.batteryAndHUDs
    public var hudStyle: HUDStyle = .bar
    private weak var sink: (any ActivitySink)?
    private var pollTask: Task<Void, Never>?
    private var last: Float?
    private var lastKeyboard: Float?
    private var nudge = 0
    private var display: CGDirectDisplayID { Self.builtInDisplay() ?? CGMainDisplayID() }

    nonisolated static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    public init() {}

    public static var isAvailable: Bool { DisplayBrightness.isAvailable }

    public func start(sink: any ActivitySink) async throws {
        // F4 acceptance: if the private API is missing, the brightness HUD turns itself off.
        guard DisplayBrightness.isAvailable, let current = DisplayBrightness.get(display) else {
            throw ServiceError.unavailable("DisplayServices brightness is not available on this display")
        }
        self.sink = sink
        last = current
        lastKeyboard = KeyboardBacklight.get()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.poll()
            }
        }
    }

    public func stop() async {
        pollTask?.cancel()
        pollTask = nil
    }

    private func poll() {
        pollKeyboard()
        guard let value = DisplayBrightness.get(display) else { return }
        defer { last = value }
        guard let last, abs(value - last) >= 1 / 32 else { return }
        show(value)
    }

    /// Brightness key from the media-key tap: 1/16 steps, 1/64 with Option+Shift (macOS behaviour).
    public func handleKey(_ key: MediaKey, fine: Bool) {
        let step: Float = fine ? 1 / 64 : 1 / 16
        let current = DisplayBrightness.get(display) ?? last ?? 0.5
        let target: Float
        switch key {
        case .brightnessUp:
            if current >= 1 { nudge += 1; show(current); return }
            target = VolumeService.snap(current + step, step: step)
        case .brightnessDown:
            if current <= 0 { nudge += 1; show(current); return }
            target = VolumeService.snap(current - step, step: step)
        default: return
        }
        DisplayBrightness.set(target, display: display)
        last = target
        show(target)
    }

    /// Keyboard backlight (Control Center slider, keys, or the auto-brightness step): a HUD for
    /// changes of at least 1/16, never while idle-dimmed or suppressed (those aren't the user's).
    private func pollKeyboard() {
        guard KeyboardBacklight.isAvailable, let value = KeyboardBacklight.get() else { return }
        defer { lastKeyboard = value }
        guard let old = lastKeyboard, abs(value - old) >= 1 / 16 - 0.001, !KeyboardBacklight.isDimmedOrSuppressed else { return }
        showKeyboard(value)
    }

    /// Illumination keys (older keyboards, external Apple keyboards): 1/16 steps like macOS.
    public func handleKeyboardKey(_ key: MediaKey, fine: Bool) {
        let step: Float = fine ? 1 / 64 : 1 / 16
        let current = KeyboardBacklight.get() ?? lastKeyboard ?? 0.5
        let target = VolumeService.snap(current + (key == .illuminationUp ? step : -step), step: step)
        let clamped = max(0, min(1, target))
        if clamped != current { KeyboardBacklight.set(clamped) } else { nudge += 1 }
        lastKeyboard = clamped
        showKeyboard(clamped)
    }

    private func showKeyboard(_ value: Float) {
        sink?.upsert(Activity(
            id: VolumeService.activityID, kind: .systemFeedback, category: category,
            content: .init(title: "Keyboard", symbol: value < 0.01 ? "light.min" : "light.max", status: .info,
                           progress: Double(value), trailing: "\(Int((value * 100).rounded()))%",
                           meta: ["hud": "keyboard", "nudge": String(nudge), "style": hudStyle.rawValue]),
            renderer: "hud", startedAt: Date()))
    }

    private func show(_ value: Float) {
        sink?.upsert(Activity(
            id: VolumeService.activityID, kind: .systemFeedback, category: category,
            content: .init(title: "Brightness", symbol: value < 0.5 ? "sun.min.fill" : "sun.max.fill", status: .info,
                           progress: Double(value), trailing: "\(Int((value * 100).rounded()))%",
                           meta: ["hud": "brightness", "nudge": String(nudge), "style": hudStyle.rawValue]),
            renderer: "hud", startedAt: Date()))
    }
}

