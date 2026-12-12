import CryptoKit
import Darwin
import Foundation

enum CodexRuntimeStatus: Equatable {
    case working, waitingOnApproval, waitingOnUserInput

    static func read(socketPath: String, threadIDs: Set<String>) -> [String: Self] {
        guard !threadIDs.isEmpty, let socket = try? StatusSocket(path: socketPath) else { return [:] }
        do {
            try socket.send("initialize", id: 1, params: ["clientInfo": ["name": "agent_light", "version": "1"]])
            guard try socket.result(1) != nil else { return [:] }
            try socket.send("initialized")
            try socket.send("thread/loaded/list", id: 2, params: [:])
            let loaded = try socket.result(2)?["data"] as? [String] ?? []
            var statuses: [String: Self] = [:]
            for (offset, id) in Set(loaded).intersection(threadIDs).sorted().enumerated() {
                try socket.send("thread/read", id: offset + 3, params: ["threadId": id, "includeTurns": false])
                guard let thread = try socket.result(offset + 3)?["thread"] as? [String: Any],
                      thread["id"] as? String == id,
                      let status = thread["status"] as? [String: Any],
                      status["type"] as? String == "active",
                      let flags = status["activeFlags"] as? [String] else { continue }
                if flags.contains("waitingOnUserInput") { statuses[id] = .waitingOnUserInput }
                else if flags.contains("waitingOnApproval") { statuses[id] = .waitingOnApproval }
                else if flags.isEmpty { statuses[id] = .working }
            }
            return statuses
        } catch {
            return [:]
        }
    }
}

// The daemon speaks WebSocket over a Unix socket, which URLSession does not support.
private final class StatusSocket {
    private var fd: Int32
    private let deadline = DispatchTime.now() + .milliseconds(650)
    private var buffer = Data()

    init(path: String) throws {
        var address = sockaddr_un()
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw SocketError.invalid }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw SocketError.invalid }
        fd = descriptor
        do {
            var noSignal: Int32 = 1
            guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0,
                  fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw SocketError.invalid }
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            if connected != 0 {
                guard errno == EINPROGRESS else { throw SocketError.invalid }
                try ready(Int16(POLLOUT))
            }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid() else { throw SocketError.invalid }
            let key = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
            let expected = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
            try write(Data("GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: \(key)\r\n\r\n".utf8))
            let boundary = Data("\r\n\r\n".utf8)
            while buffer.range(of: boundary) == nil, buffer.count < 8192 { try fill() }
            guard let end = buffer.range(of: boundary),
                  let header = String(data: buffer.prefix(upTo: end.lowerBound), encoding: .utf8) else { throw SocketError.invalid }
            let lines = header.components(separatedBy: "\r\n")
            guard lines.first?.hasPrefix("HTTP/1.1 101 ") == true,
                  lines.dropFirst().contains(where: {
                      let parts = $0.split(separator: ":", maxSplits: 1)
                      return parts.count == 2 && parts[0].lowercased() == "sec-websocket-accept"
                          && parts[1].trimmingCharacters(in: .whitespaces) == expected
                  }) else { throw SocketError.invalid }
            buffer.removeSubrange(buffer.startIndex..<end.upperBound)
        } catch {
            Darwin.close(descriptor)
            fd = -1
            throw error
        }
    }

    deinit { if fd >= 0 { Darwin.close(fd) } }
    private enum SocketError: Error { case invalid }

    func send(_ method: String, id: Int? = nil, params: [String: Any]? = nil) throws {
        var message: [String: Any] = ["jsonrpc": "2.0", "method": method]
        message["id"] = id
        message["params"] = params
        try frame(0x81, JSONSerialization.data(withJSONObject: message))
    }

    func result(_ id: Int) throws -> [String: Any]? {
        while true {
            let header = Array(try read(2))
            guard header[1] & 0x80 == 0 else { throw SocketError.invalid }
            var count = Int(header[1])
            if count >= 126 {
                let length = try read(count == 126 ? 2 : 8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                guard length <= 256 * 1024 else { throw SocketError.invalid }
                count = Int(length)
            }
            let payload = try read(count)
            if header[0] == 0x89 { try frame(0x8A, payload); continue }
            if header[0] == 0x8A { continue }
            guard header[0] == 0x81 else { throw SocketError.invalid }
            let value = try JSONSerialization.jsonObject(with: payload) as? [String: Any]
            if value?["id"] as? Int == id, value?["method"] == nil { return value?["result"] as? [String: Any] }
        }
    }

    private func frame(_ opcode: UInt8, _ payload: Data) throws {
        guard payload.count <= Int(UInt16.max) else { throw SocketError.invalid }
        let mask = (0..<4).map { _ in UInt8.random(in: .min ... .max) }
        var bytes = [opcode]
        if payload.count < 126 { bytes.append(0x80 | UInt8(payload.count)) }
        else { bytes += [0xFE, UInt8(payload.count >> 8), UInt8(truncatingIfNeeded: payload.count)] }
        bytes += mask
        bytes += payload.enumerated().map { $0.element ^ mask[$0.offset % 4] }
        try write(Data(bytes))
    }

    private func ready(_ events: Int16) throws {
        let now = DispatchTime.now()
        guard now < deadline else { throw SocketError.invalid }
        let remaining = Int32(max(1, (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000))
        var descriptor = pollfd(fd: fd, events: events, revents: 0)
        guard poll(&descriptor, 1, remaining) == 1, descriptor.revents & events != 0 else { throw SocketError.invalid }
    }

    private func write(_ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                try ready(Int16(POLLOUT))
                let count = Darwin.send(fd, start + offset, bytes.count - offset, 0)
                guard count > 0 else { throw SocketError.invalid }
                offset += count
            }
        }
    }

    private func fill() throws {
        try ready(Int16(POLLIN))
        var bytes = [UInt8](repeating: 0, count: 4096)
        let count = recv(fd, &bytes, bytes.count, 0)
        guard count > 0 else { throw SocketError.invalid }
        buffer.append(contentsOf: bytes.prefix(count))
    }

    private func read(_ count: Int) throws -> Data {
        guard DispatchTime.now() < deadline else { throw SocketError.invalid }
        while buffer.count < count { try fill() }
        let result = buffer.prefix(count)
        buffer.removeFirst(count)
        return result
    }
}
