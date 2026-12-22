import Darwin
import Foundation
import os
import WebKit

/// Where the size cap and the extension lifecycle say what they did:
/// `log show --predicate 'subsystem == "dev.novapps.luna" AND category == "extensions"'`.
let extensionLog = Logger(subsystem: "dev.novapps.luna", category: "extensions")

/// One process running extension backgrounds, for the size cap and the
/// memory log.
public struct ExtensionProcess: Equatable, Sendable {
    public let pid: pid_t
    public let extensionIDs: [String]
    public let spaceID: UUID
}

/// Which process runs a context's background, through private WebKit API:
/// a WebKit without it turns the size cap off rather than failing.
@MainActor
enum ExtensionFootprint {

    /// Whether `pid` is still a WebKit page process: a remembered pid can
    /// have gone and been handed to something else.
    nonisolated static func isWebContent(_ pid: pid_t) -> Bool {
        // PROC_PIDPATHINFO_MAXSIZE, which Swift does not import.
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
        return String(cString: path).hasSuffix("/com.apple.WebKit.WebContent")
    }

    /// The WebContent process of the context's background page, or nil while
    /// none is loaded. WebKit has no public way to say; `_backgroundWebView`
    /// and `_webProcessIdentifier` are private, read only where they answer.
    static func backgroundPID(of context: WKWebExtensionContext) -> pid_t? {
        guard context.responds(to: NSSelectorFromString("_backgroundWebView")) else {
            return missing("WKWebExtensionContext._backgroundWebView")
        }
        guard let webView = context.value(forKey: "_backgroundWebView") as? WKWebView else { return nil }
        guard webView.responds(to: NSSelectorFromString("_webProcessIdentifier")) else {
            return missing("WKWebView._webProcessIdentifier")
        }
        let pid = (webView.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value ?? 0
        return pid > 0 ? pid : nil
    }

    private static var hasLoggedMissing = false

    private static func missing(_ what: String) -> pid_t? {
        if !hasLoggedMissing {
            hasLoggedMissing = true
            extensionLog.error("size cap off: \(what, privacy: .public) is not in this WebKit")
        }
        return nil
    }
}
