//
//  DownloadTestServer.swift
//  LunaTests
//
//  A local HTTP server with one large file, for the tests that need WebKit to
//  really download, be stopped part-way and resume. A plain body goes out
//  slowly so a test can stop it in the middle; a `Range` request is answered
//  with a 206 at full speed. Same `NWListener` shape as `ErrorPageReloadTests`.
//

import Foundation
import Network

@MainActor
final class DownloadTestServer {

    /// Byte `i` of the file is `i % 251`, so any slice can be checked without
    /// keeping a copy.
    static func byte(at offset: Int) -> UInt8 { UInt8(offset % 251) }

    let size: Int
    let etag: String?
    /// Hangs up after this many bytes of a body, the way a dropped
    /// connection does.
    var dropAfter: Int?
    /// The status a request without `Range` is answered with.
    var status = 200
    /// Header blocks of every request received, in order, names lower-cased.
    private(set) var requests: [[String: String]] = []
    private let listener: NWListener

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

    var url: URL { URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/big.bin")! }

    func stop() { listener.cancel() }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, let data, let head = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                self.respond(to: Self.headers(head), on: connection)
            }
        }
    }

    private static func headers(_ head: String) -> [String: String] {
        var headers: [String: String] = [:]
        for line in head.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return headers
    }

    private func respond(to headers: [String: String], on connection: NWConnection) {
        requests.append(headers)
        let start = headers["range"].flatMap(Self.rangeStart) ?? 0
        var head = start > 0 ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 \(status) Status\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Disposition: attachment; filename=\"big.bin\"\r\n"
        head += "Accept-Ranges: bytes\r\n"
        if let etag { head += "ETag: \(etag)\r\n" }
        if start > 0 { head += "Content-Range: bytes \(start)-\(size - 1)/\(size)\r\n" }
        head += "Content-Length: \(size - start)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .idempotent)
        send(from: start, on: connection, paced: start == 0)
    }

    private static func rangeStart(_ value: String) -> Int? {
        guard value.hasPrefix("bytes=") else { return nil }
        return Int(value.dropFirst("bytes=".count).prefix { $0.isNumber })
    }

    /// 128 KB every 25 ms when paced, about 5 MB/s.
    private func send(from offset: Int, on connection: NWConnection, paced: Bool) {
        guard offset < size, connection.state == .ready || connection.state == .preparing else {
            connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        if let dropAfter, offset >= dropAfter {
            connection.cancel()
            return
        }
        let end = min(offset + 128 * 1024, size)
        let chunk = Data((offset ..< end).map(Self.byte(at:)))
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                guard error == nil, let self else {
                    connection.cancel()
                    return
                }
                if paced {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                        MainActor.assumeIsolated { self.send(from: end, on: connection, paced: paced) }
                    }
                } else {
                    self.send(from: end, on: connection, paced: paced)
                }
            }
        })
    }
}
