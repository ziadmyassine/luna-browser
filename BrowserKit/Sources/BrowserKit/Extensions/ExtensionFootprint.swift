import Darwin
import Foundation
import WebKit

/// The two readings behind the extension size cap: which process runs a
/// context's background, and how much memory that process holds.
///
/// ponytail: a shared `ProcessFootprint` is being added under Diagnostics;
/// `bytes(of:)` belongs there once it lands. The pid comes through private
/// WebKit API, so a WebKit without it turns the cap off rather than failing.
@MainActor
enum ExtensionFootprint {

    /// `phys_footprint`, the figure Activity Monitor and footprint(1) show.
    /// Nil once the process has gone; Luna has no sandbox, so any process of
    /// the same user can be read.
    nonisolated static func bytes(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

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
            NSLog("Luna: %@ is not in this WebKit; the extension size cap is off", what)
        }
        return nil
    }
}
