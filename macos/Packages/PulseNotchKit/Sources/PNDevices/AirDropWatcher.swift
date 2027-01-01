import AppKit
import Foundation
import PNCore

/// Decides whether a file arrived through AirDrop, from its extended attributes.
///
/// Marker (⚠︎ LIVE_ACTIVITIES §9 Q2): files written by AirDrop carry `com.apple.quarantine` with
/// the agent field set to the process that received them — `sharingd` (seen on macOS 13–15;
/// some builds write "AirDrop"). Format: `<flags hex>;<unix time hex>;<agent>;<uuid>`.
/// `com.apple.metadata:kMDItemWhereFroms` (binary plist array of strings) is read only to name
/// the sender when it holds a non-URL entry; it is never enough on its own (browsers set it too).
public enum AirDropDetector {
    public static let quarantineAttribute = "com.apple.quarantine"
    public static let whereFromsAttribute = "com.apple.metadata:kMDItemWhereFroms"
    public static let airDropAgents: Set<String> = ["sharingd", "airdrop"]

    public struct Quarantine: Sendable, Equatable {
        public var flags: UInt32
        public var date: Date?
        public var agent: String
        public var uuid: String?
    }

    public struct Origin: Sendable, Equatable {
        /// Sender device / person when known ("Ana's iPhone"), else nil (UI says "AirDrop").
        public var source: String?
    }

    public static func parseQuarantine(_ value: String) -> Quarantine? {
        let parts = value.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, let flags = UInt32(parts[0], radix: 16) else { return nil }
        let date = UInt64(parts[1], radix: 16).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return Quarantine(flags: flags, date: date, agent: parts[2], uuid: parts.count > 3 ? parts[3] : nil)
    }

    /// Pure decision. `nil` = not an AirDrop file.
    public static func origin(quarantine: String?, whereFroms: [String]?) -> Origin? {
        guard let q = quarantine.flatMap(parseQuarantine),
              airDropAgents.contains(q.agent.lowercased()) || q.agent.lowercased().contains("airdrop")
        else { return nil }
        let source = whereFroms?.first { !$0.isEmpty && !$0.contains("://") }
        return Origin(source: source)
    }

    public static func origin(ofFileAt url: URL) -> Origin? {
        let q = readAttribute(quarantineAttribute, at: url).map { String(decoding: $0, as: UTF8.self) }
        let wf = readAttribute(whereFromsAttribute, at: url).flatMap(decodeWhereFroms)
        return origin(quarantine: q?.trimmingCharacters(in: .controlCharacters), whereFroms: wf)
    }

    static func decodeWhereFroms(_ data: Data) -> [String]? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String]
    }

    static func readAttribute(_ name: String, at url: URL) -> Data? {
        url.withUnsafeFileSystemRepresentation { path -> Data? in
            guard let path else { return nil }
            let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard size > 0 else { return nil }
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
            return read > 0 ? data.prefix(read) : nil
        }
    }
}

/// Pure L17 rules. One id, `devices.airdrop`: files within `burstWindow` (2 s) of the previous
/// one join the same peek (`count`).
public struct AirDropLogic: Sendable {
    public static let activityID = "devices.airdrop"
    public static let openAction = ActivityAction(id: "open", title: "Open", symbol: "arrow.up.forward.app", role: .primary)
    public static let revealAction = ActivityAction(id: "reveal", title: "Show in Finder", symbol: "folder")

    public var mode: ActivityMode = .peek
    public var burstWindow: TimeInterval = 2
    public var peekSeconds: TimeInterval = 5
    private(set) var paths: [String] = []
    private var source: String?
    private var startedAt: Date?
    private var lastAt: Date?

    public init() {}

    public mutating func received(path: String, source: String?, at now: Date) -> [ActivityEffect] {
        guard mode.publishes else { return [] }
        if let last = lastAt, now.timeIntervalSince(last) <= burstWindow {
            if !paths.contains(path) { paths.append(path) }
            if source != nil { self.source = self.source ?? source }
        } else {
            paths = [path]
            self.source = source
            startedAt = now
        }
        lastAt = now
        let first = paths[0]
        let name = (first as NSString).lastPathComponent
        let from = self.source ?? "AirDrop"
        let title = paths.count == 1 ? "\(name) from \(from)" : "\(paths.count) files from \(from)"
        var meta = ["path": first, "paths": paths.joined(separator: "\n"), "count": String(paths.count),
                    "name": name]
        if let s = self.source { meta["source"] = s }
        return [.upsert(Activity(
            id: Self.activityID, kind: .connection, category: .devices,
            lifetime: .transient(seconds: peekSeconds), style: .banner,
            content: .init(title: title, subtitle: from, symbol: "airdrop", status: .done, meta: meta),
            actions: [Self.openAction, Self.revealAction], renderer: "airdrop.received",
            startedAt: startedAt ?? now, updatedAt: now, showsInPeek: mode.peeks))]
    }
}

/// L17: watches `~/Downloads` (a vnode DispatchSource on the folder, no polling) and publishes
/// files whose quarantine says AirDrop. Touching Downloads can show a TCC prompt, so nothing is
/// read until `start`.
@MainActor
public final class AirDropWatcher: NotchService {
    public let id = "devices.airdrop"
    public let category = ActivityCategory.devices

    /// `Settings.liveActivityModes["airdrop"]`.
    public var mode: ActivityMode {
        get { logic.mode }
        set { logic.mode = newValue }
    }
    public let folder: URL

    var logic = AirDropLogic()
    let runner = EffectRunner()
    private var source: (any DispatchSourceFileSystemObject)?
    private var known: Set<String> = []
    private var retries: [String: Int] = [:]
    private var scanTask: Task<Void, Never>?

    public init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        known = Set(list())
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { throw DeviceServiceError.unavailable("Can't watch \(folder.path) (errno \(errno))") }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link], queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.scheduleScan(after: 0.5) } }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    public func stop() async {
        source?.cancel()
        source = nil
        scanTask?.cancel()
        scanTask = nil
        runner.cancelAll()
    }

    /// Routes the activity's buttons ("open", "reveal"). Returns false for unknown ids.
    @discardableResult
    public func handleAction(_ actionID: String) -> Bool {
        let urls = logic.paths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return false }
        switch actionID {
        case AirDropLogic.openAction.id:
            urls.forEach { NSWorkspace.shared.open($0) }
        case AirDropLogic.revealAction.id:
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        default:
            return false
        }
        runner.apply([.remove(id: AirDropLogic.activityID)])
        return true
    }

    private func list() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }
    }

    private func scheduleScan(after delay: TimeInterval) {
        scanTask?.cancel()
        scanTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.scan()
        }
    }

    /// New entries are checked now and, while unmarked, twice more (the xattr can land a moment
    /// after the file).
    func scan(now: Date = Date()) {
        let current = Set(list())
        let fresh = current.subtracting(known).union(retries.keys.filter(current.contains))
        known = current
        var retryLater = false
        for name in fresh.sorted() {
            let url = folder.appendingPathComponent(name)
            if name.hasSuffix(".download") || name.hasSuffix(".crdownload") || name.hasSuffix(".part") { continue }
            if let origin = AirDropDetector.origin(ofFileAt: url) {
                retries[name] = nil
                runner.apply(logic.received(path: url.path, source: origin.source, at: now), now: now)
            } else {
                let n = (retries[name] ?? 0) + 1
                if n <= 2 { retries[name] = n; retryLater = true } else { retries[name] = nil }
            }
        }
        if retryLater { scheduleScan(after: 1) }
    }
}
