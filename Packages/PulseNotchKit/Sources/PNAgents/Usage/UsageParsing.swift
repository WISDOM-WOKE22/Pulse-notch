import Foundation

/// Tolerant number/date readers shared by the usage parsers (AGENTS.md §12): vendors send
/// percentages as ints, doubles or strings, and reset times as epoch seconds, epoch ms or ISO 8601.
enum UsageParsing {
    static func number(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber where !(n === kCFBooleanTrue || n === kCFBooleanFalse): return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    static func date(_ v: Any?) -> Date? {
        if let n = number(v) {
            // Epoch ms when it is far past year 2286 in seconds.
            return Date(timeIntervalSince1970: n > 10_000_000_000 ? n / 1000 : n)
        }
        guard let s = v as? String, !s.isEmpty else { return nil }
        if let d = try? Date(s, strategy: .iso8601) { return d }
        if let d = try? Date(s, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) { return d }
        return nil
    }

    /// First value present under any of the keys (snake_case / camelCase).
    static func value(_ o: [String: Any]?, _ keys: String...) -> Any? {
        guard let o else { return nil }
        for k in keys { if let v = o[k], !(v is NSNull) { return v } }
        return nil
    }

    static func object(_ o: [String: Any]?, _ keys: String...) -> [String: Any]? {
        guard let o else { return nil }
        for k in keys { if let v = o[k] as? [String: Any] { return v } }
        return nil
    }

    static func clampPercent(_ v: Double?) -> Double? { v.map { min(100, max(0, $0)) } }
}
