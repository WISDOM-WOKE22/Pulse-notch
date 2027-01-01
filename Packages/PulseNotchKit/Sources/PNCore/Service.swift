import Foundation

/// Where services send their activities. The app wires this to `NotchStateStore`.
@MainActor
public protocol ActivitySink: AnyObject {
    func upsert(_ activity: Activity)
    func remove(id: String)
}

extension NotchStateStore: ActivitySink {}

/// A feature module's runtime piece (battery reader, agent socket, now playing…).
///
/// Services are started only while their module is enabled, and a failing service never takes
/// the shell down: the supervisor restarts it with backoff (PRD §7 Reliability).
@MainActor
public protocol NotchService: AnyObject {
    /// Stable id, e.g. "system.battery".
    var id: String { get }
    var category: ActivityCategory { get }
    /// Start producing activities. Throw to report a failure; the supervisor will retry.
    func start(sink: any ActivitySink) async throws
    /// Stop and release resources. Must be safe to call more than once.
    func stop() async
}

/// Starts, stops and restarts services.
@MainActor
public final class ServiceSupervisor {
    public enum State: Equatable, Sendable {
        case stopped, running, failed(attempt: Int, retryIn: TimeInterval)
    }

    private let sink: any ActivitySink
    private var services: [String: any NotchService] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    public private(set) var states: [String: State] = [:]
    /// Backoff: 1, 2, 4 … capped at `maxBackoff` seconds.
    public var maxBackoff: TimeInterval = 60

    public init(sink: any ActivitySink) { self.sink = sink }

    public func register(_ service: any NotchService) {
        services[service.id] = service
        states[service.id] = .stopped
    }

    public func setEnabled(_ enabled: Bool, serviceID id: String) {
        enabled ? start(id) : stop(id)
    }

    public func start(_ id: String) {
        guard let service = services[id], tasks[id] == nil else { return }
        let sink = self.sink
        tasks[id] = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    try await service.start(sink: sink)
                    self?.states[id] = .running
                    return
                } catch {
                    attempt += 1
                    let delay = min(self?.maxBackoff ?? 60, pow(2, Double(attempt - 1)))
                    self?.states[id] = .failed(attempt: attempt, retryIn: delay)
                    Log.core.error("Service \(id, privacy: .public) failed (attempt \(attempt)): \(error.localizedDescription, privacy: .public)")
                    await service.stop()
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
        }
    }

    public func stop(_ id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        guard let service = services[id] else { return }
        states[id] = .stopped
        Task { await service.stop() }
    }

    public func stopAll() { services.keys.forEach(stop) }
}
