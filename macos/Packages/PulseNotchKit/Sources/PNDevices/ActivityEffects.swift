import Foundation
import PNCore

/// What pure logic asks a service to do. Keeps every rule testable without a sink or timers.
public enum ActivityEffect: Sendable, Equatable {
    case upsert(Activity)
    case remove(id: String)
    /// Upsert at `at`. A later `schedule` or `remove` for the same id replaces / cancels it.
    case schedule(Activity, at: Date)
    /// Remove at `at`, unless an `upsert`/`schedule`/`remove` for the same id comes first.
    case removeLater(id: String, at: Date)

    public var activityID: String {
        switch self {
        case .upsert(let a), .schedule(let a, _): a.id
        case .remove(let id), .removeLater(let id, _): id
        }
    }
}

/// Applies effects to a sink and owns the timers for scheduled ones.
@MainActor
final class EffectRunner {
    weak var sink: (any ActivitySink)?
    private var pending: [String: Task<Void, Never>] = [:]

    init(sink: (any ActivitySink)? = nil) { self.sink = sink }

    func apply(_ effects: [ActivityEffect], now: Date = Date()) {
        for effect in effects {
            switch effect {
            case .upsert(let a):
                pending.removeValue(forKey: a.id)?.cancel()
                sink?.upsert(a)
            case .remove(let id):
                pending.removeValue(forKey: id)?.cancel()
                sink?.remove(id: id)
            case .removeLater(let id, let at):
                pending.removeValue(forKey: id)?.cancel()
                let delay = at.timeIntervalSince(now)
                if delay <= 0 { sink?.remove(id: id); continue }
                pending[id] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.pending[id] = nil
                    self.sink?.remove(id: id)
                }
            case .schedule(let a, let at):
                pending.removeValue(forKey: a.id)?.cancel()
                let delay = at.timeIntervalSince(now)
                if delay <= 0 { sink?.upsert(a); continue }
                pending[a.id] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.pending[a.id] = nil
                    self.sink?.upsert(a)
                }
            }
        }
    }

    var pendingIDs: Set<String> { Set(pending.keys) }

    func cancelAll() {
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
    }
}

extension ActivityMode {
    /// Peek → banner that peeks; silent → in the expanded list / wings only; off → nothing.
    var publishes: Bool { self != .off }
    var peeks: Bool { self == .peek }
}

public enum DeviceServiceError: Error, LocalizedError {
    case unavailable(String)
    public var errorDescription: String? {
        switch self { case .unavailable(let s): s }
    }
}
