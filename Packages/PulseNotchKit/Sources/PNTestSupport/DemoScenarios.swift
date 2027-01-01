import Foundation
import PNCore

/// Ready-made activities, for tests and for the app's Demo menu (so each Figma screen can be
/// compared with the build without a real agent, song or battery).
public enum Demo {
    public static func volume(_ level: Double, at t: Date) -> Activity {
        Activity(id: "system.volume", kind: .systemFeedback, category: .batteryAndHUDs,
                 content: .init(title: "Volume", symbol: "speaker.wave.2.fill", progress: level), startedAt: t)
    }

    public static func permission(_ n: Int = 1, agent: String = "Claude Code", at t: Date) -> Activity {
        Activity(id: "agent.permission.\(n)", kind: .agentNeedsInput, category: .agents,
                 content: .init(title: "\(agent) needs your permission", subtitle: "npm test", symbol: "hand.raised.fill",
                                status: .needsInput), startedAt: t)
    }

    public static func batteryCritical(at t: Date) -> Activity {
        Activity(id: "system.battery.critical", kind: .batteryCritical, category: .batteryAndHUDs,
                 content: .init(title: "Battery 9%", symbol: "battery.0percent", status: .error, progress: 0.09), startedAt: t)
    }

    public static func meeting(at t: Date) -> Activity {
        Activity(id: "calendar.next", kind: .meetingSoon, category: .calendar,
                 content: .init(title: "Design review", subtitle: "in 2 min", symbol: "video.fill"), startedAt: t)
    }

    public static func agentDone(_ n: Int = 1, at t: Date) -> Activity {
        Activity(id: "agent.done.\(n)", kind: .completed, category: .agents,
                 content: .init(title: "Done · 8m", subtitle: "api", symbol: "checkmark", status: .done), startedAt: t)
    }

    public static func charging(at t: Date) -> Activity {
        Activity(id: "system.battery.charging", kind: .connection, category: .batteryAndHUDs,
                 content: .init(title: "Charging", subtitle: "64%", symbol: "bolt.fill", status: .done, progress: 0.64), startedAt: t)
    }

    public static func batteryLow(at t: Date) -> Activity {
        Activity(id: "system.battery.low", kind: .batteryLow, category: .batteryAndHUDs,
                 content: .init(title: "Battery 19%", symbol: "battery.25percent", status: .needsInput, progress: 0.19), startedAt: t)
    }

    public static func nowPlaying(at t: Date) -> Activity {
        Activity(id: "media.nowPlaying", kind: .nowPlaying, category: .music,
                 content: .init(title: "Afterglow", subtitle: "Glass Hours", symbol: "music.note", status: .running), startedAt: t)
    }

    public static func agentRunning(at t: Date) -> Activity {
        Activity(id: "agents.run.demo", kind: .agentRunning, category: .agents,
                 content: .init(title: "api", subtitle: "Run tests", symbol: "sparkles", status: .running, trailing: "2:14"), startedAt: t)
    }

    /// One activity of every kind, in priority order.
    public static func oneOfEach(at t: Date) -> [Activity] {
        [volume(0.5, at: t), permission(at: t), batteryCritical(at: t), meeting(at: t),
         agentDone(at: t), charging(at: t), batteryLow(at: t), nowPlaying(at: t), agentRunning(at: t)]
    }

    /// Same as `oneOfEach`, keyed by kind.
    public static func make(_ kind: ActivityKind, at t: Date) -> Activity {
        oneOfEach(at: t).first { $0.kind == kind }!
    }
}
