import os

/// One subsystem, one category per module. View with:
/// `log stream --predicate 'subsystem == "app.pulsenotch"' --level debug`
public enum Log {
    public static let subsystem = "app.pulsenotch"
    public static let core = Logger(subsystem: subsystem, category: "core")
    public static let shell = Logger(subsystem: subsystem, category: "shell")
    public static let system = Logger(subsystem: subsystem, category: "system")
    public static let devices = Logger(subsystem: subsystem, category: "devices")
    public static let media = Logger(subsystem: subsystem, category: "media")
    public static let agents = Logger(subsystem: subsystem, category: "agents")
    public static let commands = Logger(subsystem: subsystem, category: "commands")
    public static let calendar = Logger(subsystem: subsystem, category: "calendar")
    public static let settings = Logger(subsystem: subsystem, category: "settings")
}
