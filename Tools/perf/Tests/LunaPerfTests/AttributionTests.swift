@testable import LunaPerf
import Testing

// `launchctl print pid/N` as it reads on macOS 26.5, cut to the parts the
// parser looks at. The coalition IDs and names are real ones from one machine.
private func launchctl(pid: Int32, coalition: Int, name: String, bundleID: String?) -> String {
    """
    pid/\(pid) = {
    \ttype = pid
    \thandle = \(pid)
    \toriginator = /System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc
    \tresource coalition = {
    \t\tID = \(coalition)
    \t\ttype = resource
    \t\tstate = active
    \t\tname = \(name)
    \(bundleID.map { "\t\tbundle ID = \($0)" } ?? "")
    \t}

    \tjetsam coalition = {
    \t\tID = \(coalition + 1)
    \t\ttype = jetsam
    \t\tname = \(name)
    \(bundleID.map { "\t\tbundle ID = \($0)" } ?? "")
    \t}

    \tproperties = uncorked
    }
    """
}

private let raycast = launchctl(
    pid: 91910, coalition: 1106, name: "application.com.raycast-x.macos.8483593.8483620", bundleID: "com.raycast-x.macos"
)
private let safari = launchctl(
    pid: 24659, coalition: 2210, name: "application.com.apple.Safari.12696.13580", bundleID: "com.apple.Safari"
)
private let harness = launchctl(
    pid: 5001, coalition: 4242, name: "application.dev.novapps.luna.perf.soak.1.2", bundleID: "dev.novapps.luna.perf.soak"
)
// The installed Luna the owner is browsing with while the harness runs.
private let realLuna = launchctl(
    pid: 3668, coalition: 138211, name: "application.dev.novapps.luna.245935809.245935817", bundleID: "dev.novapps.luna"
)
// A second Luna, built from the checkout and started by `launch`: the same
// bundle ID as the installed one, its own coalition.
private let builtLuna = launchctl(
    pid: 7001, coalition: 9000, name: "application.dev.novapps.luna.1.2", bundleID: "dev.novapps.luna"
)
// A simulator process: launchd knows it, but it has no application coalition.
private let simulator = """
pid/22162 = {
\ttype = pid
\tresource coalition = {
\t\tID = 149602
\t\ttype = resource
\t\tname = com.apple.CoreSimulator.SimDevice.09AE51B9-42E7-4D22-8470-5853825286DF
\t}
}
"""

@Test func readsTheCoalitionAndBundleID() {
    let owner = Attribution.owner(launchctl: raycast)
    #expect(owner == Owner(coalition: 1106, bundleID: "com.raycast-x.macos"))
    #expect(Attribution.owner(launchctl: simulator) == Owner(coalition: 149602, bundleID: nil))
    #expect(Attribution.owner(launchctl: "Could not find process") == nil)
}

@Test func keepsOnlyTheOwnersProcesses() throws {
    let table: [Int32: String] = [
        91910: raycast, 24659: safari, 5001: harness, 5002: harness, 3668: realLuna, 22162: simulator, 6000: ""
    ]
    let owner = try #require(Attribution.owner(launchctl: harness))
    #expect(Attribution.pids(ownedBy: owner, in: table) == [5001, 5002])
}

@Test func tellsTwoLunasApartThoughTheyShareABundleID() throws {
    let table: [Int32: String] = [3668: realLuna, 3669: realLuna, 7001: builtLuna, 7002: builtLuna]
    let owner = try #require(Attribution.owner(launchctl: builtLuna))
    #expect(Attribution.pids(ownedBy: owner, in: table) == [7001, 7002])
}
