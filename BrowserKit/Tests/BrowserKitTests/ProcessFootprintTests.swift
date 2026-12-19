import BrowserKit
import Foundation
import Testing

/// The memory telemetry's two readings: this process through Mach, any other
/// through libproc.
struct ProcessFootprintTests {

    @Test func ownFootprintIsAboveZero() throws {
        let own = try #require(ProcessFootprint.current())
        #expect(own > 0)
    }

    @Test func ourOwnPidReadsThroughLibproc() throws {
        let viaPid = try #require(ProcessFootprint.of(pid: getpid()))
        #expect(viaPid > 0)
    }

    @Test func aPidWithNoProcessReadsNil() {
        // Above the kernel's pid ceiling (PID_MAX, 99 999), so never a process.
        #expect(ProcessFootprint.of(pid: 999_999) == nil)
        #expect(ProcessFootprint.of(pid: -1) == nil)
    }
}
