@testable import LunaPerf
import Testing

/// One process sampled every 30 s from `start`, one footprint per sample.
private func series(_ pid: Int32, _ role: String, from start: Double = 0, _ megabytes: [Double]) -> [SoakSample] {
    megabytes.enumerated().map { SoakSample(seconds: start + Double($0.offset) * 30, pid: pid, role: role, megabytes: $0.element) }
}

@Test func measuresGrowthPerMinuteAcrossEverySample() throws {
    // 5 MB per 30 s is 10 MB/min, with one noisy sample the fit has to ride out.
    let trends = Soak.trends(series(1, "tab", [100, 105, 125, 115, 120]))
    let trend = try #require(trends.first)
    #expect(abs(trend.megabytesPerMinute - 10) < 0.01)
    #expect(trend.first == 100 && trend.last == 120 && trend.peak == 125)
}

@Test func failsOnlyWhatGrowsFasterThanTheLimit() {
    let samples = series(1, "tab", [100, 100, 101, 100])
        + series(2, "extension host", [270, 285, 300, 315])  // 30 MB/min
        + series(3, "Networking", [20, 30, 40, 50])           // 20 MB/min: at the limit, not over it
    let offenders = Soak.offenders(Soak.trends(samples), limit: 20)
    #expect(offenders.map(\.pid) == [2])
}

@Test func judgesNothingOnFewerThanThreeSamples() {
    // Born just before the run ended: two points are a line through anything.
    let offenders = Soak.offenders(Soak.trends(series(4, "tab", from: 540, [50, 400])), limit: 20)
    #expect(offenders.isEmpty)
}

@Test func judgesAProcessWebKitReplacedApartFromItsSuccessor() {
    // WebKit ends a WebContent process near 1 GB and starts another: two pids,
    // each with its own slope, not one line through a cliff.
    let samples = series(5, "extension host", [900, 960, 1020, 1070])
        + series(6, "extension host", from: 120, [267, 293, 320, 347])
    let trends = Soak.trends(samples)
    #expect(Set(trends.map(\.pid)) == [5, 6])
    #expect(Soak.offenders(trends, limit: 20).map(\.pid).sorted() == [5, 6])
}

@Test func foldsShortLivedProcessesIntoOneRowPerRole() {
    // A background restarted every minute is one row saying so, not a row per pid.
    let samples = series(7, "extension host (1Password)", [190, 190])
        + series(8, "extension host (1Password)", from: 60, [172, 172])
        + series(9, "extension host (1Password)", from: 120, [191])
        + series(10, "tab example.com", [50, 50, 50])
    let rows = Soak.table(Soak.trends(samples)).split(separator: "\n").dropFirst(2)
    #expect(rows.count == 2)
    #expect(rows.contains("| extension host (1Password) | 3 processes, each too short to judge | 172–191 MB | | | | |"))
}
