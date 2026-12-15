//
//  DownloadResumeTests.swift
//  LunaTests
//
//  The two pure halves of resuming a download after Luna was quit: pointing
//  WebKit's resume data at the partial file where it now is, and deciding
//  whether the server's answer is safe to resume at all.
//

import XCTest
@testable import Luna

final class DownloadResumeDataTests: XCTestCase {

    /// Archived the way WebKit archives it on macOS 26.5 (read off a real
    /// cancel): a dictionary under the literal key `NSKeyedArchiveRootObjectKey`,
    /// holding the path and an opaque `data` blob.
    private func resumeData(localPath: String) throws -> Data {
        let info: [String: Any] = [
            "NSURLSessionResumeInfoLocalPath": localPath,
            "NSURLSessionResumeInfoTempFileName": (localPath as NSString).lastPathComponent,
            "data": Data([0x36, 0x15, 0x08, 0x25])
        ]
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.encode(info, forKey: "NSKeyedArchiveRootObjectKey")
        archiver.finishEncoding()
        return archiver.encodedData
    }

    func testRewritesLocalPathAndTempName() throws {
        let original = try resumeData(localPath: "/private/var/folders/xx/CFNetworkDownload_ab12.tmp")
        let partial = URL(filePath: "/Users/someone/Downloads/report.pdf.lunadownload")

        var data = try DownloadResumeData(original)
        data.point(at: partial)
        let rewritten = try DownloadResumeData(data.data())

        XCTAssertEqual(rewritten.localPath, partial.path(percentEncoded: false))
        XCTAssertEqual(rewritten.tempFileName, "report.pdf.lunadownload")
        XCTAssertEqual(rewritten.opaque, Data([0x36, 0x15, 0x08, 0x25]), "everything else in the record is kept")
    }

    func testCorruptDataThrows() {
        XCTAssertThrowsError(try DownloadResumeData(Data("not an archive".utf8)))
        XCTAssertThrowsError(try DownloadResumeData(Data()))
    }
}

final class ResumePolicyTests: XCTestCase {

    private func response(_ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://files.example/big.bin")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    func testWeakETagRestarts() {
        XCTAssertEqual(ResumePolicy.decide(response: response(["ETag": "W/\"v1\""])), .restart)
    }

    func testNoValidatorRestarts() {
        XCTAssertEqual(ResumePolicy.decide(response: response([:])), .restart)
        XCTAssertEqual(ResumePolicy.decide(response: nil), .restart)
    }

    func testLastModifiedResumes() {
        let headers = ["Last-Modified": "Wed, 09 Dec 2026 10:00:00 GMT"]
        XCTAssertEqual(ResumePolicy.decide(response: response(headers)), .resume)
        XCTAssertEqual(ResumePolicy.decide(response: response(["ETag": "\"v1\""])), .resume)
    }
}
