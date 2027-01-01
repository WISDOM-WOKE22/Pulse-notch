import Foundation

/// A tiny blocking Unix-socket client for the CLI tools. Every failure is silent and returns nil:
/// callers treat "no answer" as "no decision" (AGENTS.md §14).
public final class SocketClient: @unchecked Sendable {
    private let fd: Int32

    /// Connects with a send timeout. Returns nil if the socket is missing or refuses.
    public init?(path: String = PulseProtocol.socketPath, timeout: Double = 0.2) {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(seconds: timeout)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { close(fd); return nil }
        self.fd = fd
    }

    deinit { close(fd) }

    @discardableResult
    public func send(_ data: Data) -> Bool {
        data.withUnsafeBytes { buf in
            var sent = 0
            while sent < buf.count {
                let n = write(fd, buf.baseAddress!.advanced(by: sent), buf.count - sent)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    /// Reads one newline-terminated line, waiting at most `timeout` seconds in total.
    public func readLine(timeout: Double, maxBytes: Int = 64 * 1024) -> Data? {
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            var tv = timeval(seconds: max(0.01, deadline.timeIntervalSinceNow))
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            let n = read(fd, &chunk, chunk.count)
            if n == 0 { return nil } // the app closed the connection: no decision
            if n < 0 { if errno == EAGAIN || errno == EINTR { continue } else { return nil } }
            buffer.append(contentsOf: chunk[0..<n])
            if let nl = buffer.firstIndex(of: 0x0A) { return buffer[buffer.startIndex..<nl] }
            if buffer.count > maxBytes { return nil }
        }
        return nil
    }
}

extension timeval {
    init(seconds: Double) {
        let whole = floor(seconds)
        self.init(tv_sec: Int(whole), tv_usec: Int32((seconds - whole) * 1_000_000))
    }
}
