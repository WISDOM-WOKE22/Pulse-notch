import Foundation

/// Which sound a peek plays (F22, SETTINGS S10). Sounds follow peeks, not events, so everything
/// that already keeps the island quiet (agent window in front, Focus, pause, presenting, a
/// category switched off) keeps it silent too.
public enum AlertSounds {
    public enum Event: String, CaseIterable, Sendable {
        case needsYou, finished, failed, device
    }

    /// The sound event for a peek that just appeared, or nil for peeks that stay silent
    /// (volume HUDs, music, running agents, battery: battery has its own glow).
    public static func event(for a: Activity) -> Event? {
        switch a.category {
        case .agents, .commands:
            if a.kind == .agentNeedsInput { return a.content.status == .error ? .failed : .needsYou }
            if a.content.status == .error { return .failed }
            if a.kind == .completed { return .finished }
            return nil
        case .devices:
            return a.kind == .connection ? .device : nil
        case .music, .batteryAndHUDs, .calendar:
            return nil
        }
    }

    /// The sound set presets (Soft is the default). Picking a set fills the three event sounds.
    public static func preset(_ set: SoundSet) -> [String: String] {
        switch set {
        case .soft: ["needsYou": "Glass", "finished": "Tink", "failed": "Basso"]
        case .classic: ["needsYou": "Ping", "finished": "Hero", "failed": "Sosumi"]
        case .minimal: ["needsYou": "Pop", "finished": "Tink", "failed": "Funk"]
        }
    }

    /// The system sounds people can pick from.
    public static let systemSounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]

    /// Device peeks use one quiet sound.
    public static let deviceSound = "Pop"
}
