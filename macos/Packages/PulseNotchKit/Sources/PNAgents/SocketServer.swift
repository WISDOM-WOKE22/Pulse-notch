import Darwin
import Foundation
import PNCore
import PNProtocol

/// One accepted connection. For held requests it is the only path a decision can travel
/// (AGENTS.md §8.2, §15): there is no other API that can answer.
public final class HookConnection: @unchecked Sendable {
    let fd: Int32
    private let queue: DispatchQueue
    private var replied = false
    private var closed = false
    private var source: (any DispatchSourceRead)?
    /// Called once on the main actor when the peer goes away before a reply.
    var onPeerClosed: (@MainActor () -> Void)?

    init(fd: Int32, queue: DispatchQueue) {
        self.fd = fd
        self.queue = queue
    }

    func attach(_ s: any DispatchSourceRead) { source = s }

    /// Writes one reply line and closes. Later calls do nothing.
    public func reply(_ r: DecisionReply) {
        queue.async { [self] in
            guard !replied, !closed else { return }
            replied = true
            if let line = try? PulseCoding.line(r) {
                line.withUnsafeBytes { _ = write(fd, $0.baseAddress, $0.count) }
            }
            closeNow()
        }
    }

    func closeNow() {
        guard !closed else { return }
        closed = true
        source?.cancel() // the cancel handler closes the fd
        source = nil
    }

    func peerClosed() {
        guard !replied, !closed else { closeNow(); return }
        let cb = onPeerClosed
        closeNow()
        if let cb { DispatchQueue.main.async { MainActor.assumeIsolated { cb() } } }
    }
}

/// Unix socket at `~/Library/Application Support/PulseNotch/pulse.sock` (AGENTS.md §2.3, §15):
/// mode 0600 in a 0700 directory, peer UID checked, NDJSON lines capped, rate-limited.
public final class SocketServer: @unchecked Sendable {
    public typealias Handler = @MainActor (HookMessage, HookConnection) -> Void

    public enum ServerError: Error { case socket(String), alreadyRunning }

    let path: String
    private let queue = DispatchQueue(label: "app.pulsenotch.socket")
    private var listenFD: Int32 = -1
    private var listenSource: (any DispatchSourceRead)?
    private var handler: Handler?
    private var bucket = TokenBucket(rate: 500, burst: 1000)
    public static let maxLinesPerConnection = 200

    public init(path: String = PulseProtocol.socketPath) { self.path = path }

    public func start(handler: @escaping Handler) throws {
        self.handler = handler
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir, 0o700)
        if FileManager.default.fileExists(atPath: path) {
            if SocketClient(path: path, timeout: 0.1) != nil { throw ServerError.alreadyRunning }
            unlink(path)
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ServerError.socket("socket() \(errno)") }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); throw ServerError.socket("path too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes); $0[bytes.count] = 0 }
        let old = umask(0o177) // created as 0600, no window where it's wider
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        umask(old)
        guard bound == 0 else { close(fd); throw ServerError.socket("bind() \(errno)") }
        chmod(path, 0o600)
        guard listen(fd, 64) == 0 else { close(fd); throw ServerError.socket("listen() \(errno)") }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listenFD = fd
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in self?.acceptAll() }
        src.setCancelHandler { close(fd) }
        src.resume()
        listenSource = src
        Log.core.info("Socket listening at \(self.path, privacy: .public)")
    }

    public func stop() {
        listenSource?.cancel()
        listenSource = nil
        unlink(path)
    }

    private func acceptAll() {
        while true {
            let c = accept(listenFD, nil, nil)
            if c < 0 { return }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }
            var one: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(c, F_SETFL, fcntl(c, F_GETFL) | O_NONBLOCK)
            serve(c)
        }
    }

    private func serve(_ fd: Int32) {
        let conn = HookConnection(fd: fd, queue: queue)
        var buffer = Data()
        var lines = 0
        var held = false
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            var chunk = [UInt8](repeating: 0, count: 16 * 1024)
            let n = read(fd, &chunk, chunk.count)
            if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { conn.peerClosed(); return }
            guard n > 0 else { return }
            buffer.append(contentsOf: chunk[0..<n])
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<nl]
                buffer.removeSubrange(buffer.startIndex...nl)
                lines += 1
                guard lines <= Self.maxLinesPerConnection, self.bucket.take() else { continue }
                guard let msg = try? PulseCoding.decoder.decode(HookMessage.self, from: line), msg.v == PulseProtocol.version else { continue }
                held = held || msg.hold
                let h = self.handler
                DispatchQueue.main.async { MainActor.assumeIsolated { h?(msg, conn) } }
            }
            if buffer.count > PulseProtocol.maxLineBytes { conn.closeNow() }
            _ = held
        }
        src.setCancelHandler { close(fd) }
        conn.attach(src)
        src.resume()
    }
}

/// Global rate limit so a runaway script can't flood the island.
struct TokenBucket {
    let rate: Double
    let burst: Double
    var tokens: Double
    var last = Date()

    init(rate: Double, burst: Double) { self.rate = rate; self.burst = burst; tokens = burst }

    mutating func take() -> Bool {
        let now = Date()
        tokens = min(burst, tokens + now.timeIntervalSince(last) * rate)
        last = now
        guard tokens >= 1 else { return false }
        tokens -= 1
        return true
    }
}
