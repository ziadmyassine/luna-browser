//
//  Attribution.swift
//  luna-perf
//
//  Which processes on the machine are the measured app's. WebKit's helpers are
//  children of launchd, not of the app, and Outlook, Raycast and Safari run
//  WebContent processes of their own, so a path match counts their pages as
//  Luna's: a 156 MB Raycast process once landed in `tabs`' after-hibernation
//  total that way.
//
//  launchd puts every XPC service an app starts into the app's resource
//  coalition, and `launchctl print pid/N` names it. The coalition, not the
//  bundle ID, is what is matched: the Luna that `launch` builds from the
//  checkout and the installed one the owner is browsing with share
//  `dev.novapps.luna`, and only the coalition tells them apart.
//
//  There is no public API for it. The SDK's `libproc.h` and `sys/proc_info.h`
//  have no coalition flavor (checked against macOS 26.5's SDK; xnu's
//  `PROC_PIDCOALITIONINFO` is in a private header), `responsibility_get_pid_…`
//  is banned (D10), and `launchctl procinfo` needs root. `launchctl print` needs
//  neither.
//

import Foundation

/// The resource coalition a process runs in, and the app it is named after.
struct Owner: Equatable, Sendable {
    var coalition: Int
    /// Nil for a coalition that is not an application's, a simulator's say.
    var bundleID: String?
}

enum Attribution {

    /// The owner from one process's `launchctl print pid/N`, or nil when
    /// launchd does not know the pid (it died, or it belongs to another user).
    static func owner(launchctl text: String) -> Owner? {
        var inBlock = false
        var coalition: Int?
        var bundleID: String?
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "resource coalition = {" {
                inBlock = true
            } else if inBlock, trimmed == "}" {
                break
            } else if inBlock, let value = trimmed.value(after: "ID = ") {
                coalition = Int(value)
            } else if inBlock, let value = trimmed.value(after: "bundle ID = ") {
                bundleID = value
            }
        }
        return coalition.map { Owner(coalition: $0, bundleID: bundleID) }
    }

    /// The pids in `table` (pid → its `launchctl print`) that share `owner`'s coalition.
    static func pids(ownedBy owner: Owner, in table: [Int32: String]) -> Set<Int32> {
        Set(table.filter { self.owner(launchctl: $0.value)?.coalition == owner.coalition }.keys)
    }
}

private extension String {
    func value(after prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
