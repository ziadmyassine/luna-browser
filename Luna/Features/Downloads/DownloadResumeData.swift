//
//  DownloadResumeData.swift
//  Luna
//
//  The two decisions behind resuming a download after a relaunch: where
//  WebKit's resume data says the partial file is, and whether the server's
//  answer can be resumed at all. Both pure, so they are tested without a
//  network.
//

import Foundation

/// WebKit's resume data, opened up far enough to move the partial file.
///
/// The record is a keyed archive of a dictionary under the literal root key
/// `NSKeyedArchiveRootObjectKey`, which is not the value of Foundation's
/// constant of that name (`root`). On macOS 26.5 it holds the partial file's
/// path and an opaque `data` blob; a `…TempFileName` key, which DuckDuckGo
/// also rewrites, is kept in step when present. The keys are undocumented: should a future macOS rename them, the rewrite does
/// nothing and WebKit starts the file again. The idea of rewriting them is
/// DuckDuckGo's (`DownloadResumeData.swift`, Apache-2.0).
struct DownloadResumeData {

    private static let rootKey = "NSKeyedArchiveRootObjectKey"
    private static let localPathKey = "NSURLSessionResumeInfoLocalPath"
    private static let tempFileNameKey = "NSURLSessionResumeInfoTempFileName"

    private var info: [String: Any]

    init(_ data: Data) throws {
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        // The value classes a resume record holds, including the original
        // and current requests.
        let classes: [AnyClass] = [
            NSDictionary.self, NSArray.self, NSString.self, NSNumber.self,
            NSData.self, NSURL.self, NSURLRequest.self, NSDate.self
        ]
        let object = unarchiver.decodeObject(of: classes, forKey: Self.rootKey)
        unarchiver.finishDecoding()
        guard let info = object as? [String: Any] else {
            throw unarchiver.error ?? CocoaError(.coderReadCorrupt)
        }
        self.info = info
    }

    var localPath: String? { info[Self.localPathKey] as? String }
    var tempFileName: String? { info[Self.tempFileNameKey] as? String }
    var opaque: Data? { info["data"] as? Data }

    /// Points the record at the partial file where it is now.
    mutating func point(at partial: URL) {
        info[Self.localPathKey] = partial.path(percentEncoded: false)
        if info[Self.tempFileNameKey] != nil { info[Self.tempFileNameKey] = partial.lastPathComponent }
    }

    func data() throws -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.encode(info, forKey: Self.rootKey)
        archiver.finishEncoding()
        if let error = archiver.error { throw error }
        return archiver.encodedData
    }
}

/// Whether bytes already on disk may be continued: only when the server gave
/// a strong validator, so a changed file cannot be stitched onto the old one.
/// Chromium's rule: a weak ETag or none, and no Last-Modified, means start
/// again.
enum ResumePolicy: Equatable {
    case resume
    case restart

    static func decide(response: URLResponse?) -> ResumePolicy {
        guard let response = response as? HTTPURLResponse else { return .restart }
        return decide(
            etag: response.value(forHTTPHeaderField: "ETag"),
            lastModified: response.value(forHTTPHeaderField: "Last-Modified")
        )
    }

    static func decide(etag: String?, lastModified: String?) -> ResumePolicy {
        if let etag, !etag.isEmpty, !etag.hasPrefix("W/") { return .resume }
        if let lastModified, !lastModified.isEmpty { return .resume }
        return .restart
    }
}
