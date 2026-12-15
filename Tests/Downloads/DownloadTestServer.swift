//
//  DownloadTestServer.swift
//  LunaTests
//
//  A local HTTP server with one large file, for the tests that need WebKit to
//  really download, be stopped part-way and resume. A plain body goes out
//  slowly so a test can stop it in the middle; a `Range` request is answered
//  with a 206 at full speed, `bytes=a-b` as well as `bytes=a-`. Same
//  `NWListener` shape as `ErrorPageReloadTests`. Paths in `files` are served
//  from there instead, at full speed and with ranges, for the video tests.
//  A POST is a JSON-RPC call (`Aria2RPCTests`): its body is kept in `posts`
//  and answered with `rpcReply`.
//

import Foundation
import Network
import XCTest

@MainActor
final class DownloadTestServer {

    /// Byte `i` of the file is `i % 251`, so any slice can be checked without
    /// keeping a copy.
    nonisolated static func byte(at offset: Int) -> UInt8 { UInt8(offset % 251) }

    /// Bytes `range` of the file, copied out of one buffer. Built a byte at a
    /// time, a Debug build spent the main thread making chunks: 20 MB "paced
    /// at 5 MB/s" took 8 to 10 s on a developer Mac, longer on CI, and the
    /// queue tests' timing moved with the machine's load.
    nonisolated static func bytes(_ range: Range<Int>) -> Data {
        var data = Data(capacity: range.count)
        var offset = range.lowerBound
        while offset < range.upperBound {
            let start = offset % 251
            let count = min(pattern.count - start, range.upperBound - offset)
            data.append(pattern[start ..< start + count])
            offset += count
        }
        return data
    }

    private nonisolated static let chunkSize = 128 * 1024
    private nonisolated static let pattern = Data((0 ..< chunkSize + 251).map(byte(at:)))

    let size: Int
    let etag: String?
    /// Hangs up after this many bytes of a body, the way a dropped
    /// connection does.
    var dropAfter: Int?
    /// The status a request without `Range` is answered with.
    var status = 200
    /// Answers a `Range` request with a 200 and the whole file, as a server
    /// that does not do ranges.
    var ignoresRange = false
    /// Sends range bodies at the same pace as plain ones.
    var pacesRanges = false
    /// While set, paced bodies stop after their first chunk, the one WebKit
    /// needs before it asks for a destination: a download stays running
    /// for exactly as long as a test needs, however slow the machine.
    var holding = false
    /// Bodies by path (`/hls/master.m3u8`). With any set, a path not here
    /// is a 404 rather than the big file.
    var files: [String: Data] = [:]
    /// Status and body a POST is answered with; a 3xx gets `Location: rpcRedirect`.
    var rpcReply = (status: 200, body: #"{"jsonrpc":"2.0","id":"1","result":"2089b05ecca3d829"}"#)
    var rpcRedirect: String?
    /// A GET or HEAD of one of these paths is a 302 to the value.
    var redirects: [String: String] = [:]
    /// Answers HEAD with a 405, as servers that only take GET do.
    var refusesHead = false
    /// Bodies of every POST received.
    private(set) var posts: [Data] = []
    /// Header blocks of every request received, in order, names lower-cased,
    /// with the request's path under `:path`.
    private(set) var requests: [[String: String]] = []
    private let listener: NWListener
    private var connections: [NWConnection] = []

    init(size: Int = 20 * 1024 * 1024, etag: String? = "\"v1\"") throws {
        self.size = size
        self.etag = etag
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
    }

    func ready() async throws {
        for _ in 0 ..< 250 where listener.port == nil || listener.state != .ready {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }

    var url: URL { URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/big.bin")! }

    /// Closes what is still open too: cancelling the listener alone left a
    /// paced body streaming into the next test from the main thread.
    func stop() {
        listener.cancel()
        connections.forEach { $0.cancel() }
        connections = []
    }

    func clearRequests() { requests = [] }

    private func accept(_ connection: NWConnection) {
        connections.append(connection)
        connection.start(queue: .main)
        receive(Data(), on: connection)
    }

    /// Reads until the header block, and a POST's whole body, are in.
    private func receive(_ received: Data, on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, let data else { return connection.cancel() }
                let received = received + data
                guard let end = received.range(of: Data("\r\n\r\n".utf8)),
                      let head = String(data: received[..<end.lowerBound], encoding: .utf8) else {
                    return self.receive(received, on: connection)
                }
                var headers = Self.headers(head)
                headers[":method"] = head.split(separator: " ", maxSplits: 1).first.map(String.init)
                guard headers[":method"] == "POST" else { return self.respond(to: headers, on: connection) }
                let body = received[end.upperBound...]
                guard body.count >= Int(headers["content-length"] ?? "0") ?? 0 else {
                    return self.receive(received, on: connection)
                }
                self.requests.append(headers)
                self.posts.append(Data(body))
                self.answerPost(on: connection)
            }
        }
    }

    private func answerPost(on connection: NWConnection) {
        let body = Data(rpcReply.body.utf8)
        var head = "HTTP/1.1 \(rpcReply.status) Status\r\nContent-Type: application/json\r\n"
        if let rpcRedirect { head += "Location: \(rpcRedirect)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func headers(_ head: String) -> [String: String] {
        var headers: [String: String] = [:]
        let lines = head.components(separatedBy: "\r\n")
        let target = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        headers[":path"] = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return headers
    }

    private func respond(to headers: [String: String], on connection: NWConnection) {
        requests.append(headers)
        if let location = redirects[headers[":path"] ?? ""] {
            return answer("302 Found", extra: "Location: \(location)\r\n", on: connection)
        }
        if refusesHead, headers[":method"] == "HEAD" { return answer("405 Method Not Allowed", on: connection) }
        if !files.isEmpty { return serveFile(headers, on: connection) }
        let range = ignoresRange ? nil : headers["range"].flatMap { Self.range($0, size: size) }
        let body = range ?? 0 ..< size
        var head = range == nil ? "HTTP/1.1 \(status) Status\r\n" : "HTTP/1.1 206 Partial Content\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Disposition: attachment; filename=\"big.bin\"\r\n"
        head += "Accept-Ranges: bytes\r\n"
        if let etag { head += "ETag: \(etag)\r\n" }
        if let range { head += "Content-Range: bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .idempotent)
        send(from: body.lowerBound, to: body.upperBound, on: connection, paced: range == nil || pacesRanges)
    }

    private func serveFile(_ headers: [String: String], on connection: NWConnection) {
        guard let body = files[headers[":path"] ?? ""] else { return answer("404 Not Found", on: connection) }
        let range = headers["range"].flatMap { Self.range($0, size: body.count) }
        var head = range == nil ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\n"
        if let range { head += "Content-Range: bytes \(range.lowerBound)-\(range.upperBound - 1)/\(body.count)\r\n" }
        let slice = range.map { body.subdata(in: $0) } ?? body
        head += "Content-Length: \(slice.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + slice, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// A bodiless answer.
    private func answer(_ status: String, extra: String = "", on connection: NWConnection) {
        let head = "HTTP/1.1 \(status)\r\n\(extra)Content-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// `bytes=a-` or `bytes=a-b`, as the bytes it names. `bytes=0-` asks for
    /// the whole file and is answered as a plain request.
    private static func range(_ value: String, size: Int) -> Range<Int>? {
        guard value.hasPrefix("bytes=") else { return nil }
        let bounds = value.dropFirst("bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        guard let start = bounds.first.flatMap({ Int($0) }), start < size else { return nil }
        let end = bounds.dropFirst().first.flatMap { Int($0) }.map { min($0 + 1, size) } ?? size
        if start == 0, end == size { return nil }
        return start ..< end
    }

    /// 128 KB every 25 ms when paced, about 5 MB/s.
    private func send(from offset: Int, to limit: Int, on connection: NWConnection, paced: Bool) {
        guard offset < limit, connection.state == .ready || connection.state == .preparing else {
            connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        if let dropAfter, offset >= dropAfter {
            connection.cancel()
            return
        }
        let end = min(offset + Self.chunkSize, limit)
        let chunk = Self.bytes(offset ..< end)
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                guard error == nil, let self else {
                    connection.cancel()
                    return
                }
                if paced {
                    self.sendLater(from: end, to: limit, on: connection)
                } else {
                    self.send(from: end, to: limit, on: connection, paced: paced)
                }
            }
        })
    }

    /// The next paced chunk, 25 ms on, or once `holding` is let go.
    private func sendLater(from offset: Int, to limit: Int, on connection: NWConnection) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                if self.holding { return self.sendLater(from: offset, to: limit, on: connection) }
                self.send(from: offset, to: limit, on: connection, paced: true)
            }
        }
    }
}

struct WaitTimedOut: Error {}

extension XCTestCase {
    /// Polls until `condition` holds, failing at the caller's line after
    /// `seconds`. A wait that ran out quietly let the next assertion report a
    /// state the test had never reached, which is how a slow runner's failure
    /// read as the queue misbehaving.
    @MainActor
    func until(
        seconds: Double = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("waited \(seconds) s and the condition never held", file: file, line: line)
                throw WaitTimedOut()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
