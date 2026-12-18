import Foundation
import Testing
@testable import BrowserKit

/// A native host's stdin after the host has gone (§5).
@Suite("Native host pipe", .timeLimit(.minutes(1)))
struct NativeHostPipeTests {

    /// A port's message arriving after its host exited wrote to a dead file
    /// handle, and `try?` cannot catch a bad access: Luna crashed twice in
    /// `NSFileHandle.write`. Every write after the end has to throw instead.
    @Test func writesAfterTheHostExitsThrow() async throws {
        let pipe = NativeHostPipe(program: URL(filePath: "/usr/bin/true"), origin: "chrome-extension://gone/")
        try pipe.start()
        await #expect(throws: ExtensionNative.Refused.self) { try await pipe.readOne() }
        #expect(pipe.hasEnded)
        for _ in 0 ..< 200 {
            #expect(throws: ExtensionNative.Refused.self) { try pipe.write(["word": "late"]) }
        }
    }

    /// Stopped while the host still runs: nothing more reaches it, at once.
    @Test func writesAfterStopThrow() throws {
        let pipe = NativeHostPipe(program: URL(filePath: "/bin/cat"), origin: "chrome-extension://stopped/")
        try pipe.start()
        try pipe.write(["word": "first"])
        pipe.stop()
        #expect(pipe.hasEnded)
        for _ in 0 ..< 200 {
            #expect(throws: ExtensionNative.Refused.self) { try pipe.write(["word": "late"]) }
        }
    }
}
