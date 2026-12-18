import Foundation
import WebKit

extension TabController {

    /// The pid of the WebContent process this tab's page runs in, for memory
    /// telemetry. Nil while hibernated, before the first load has started a
    /// process, and on a WebKit without the property.
    ///
    /// WKWebView has no public process id, so this reads WebKit's private
    /// `_webProcessIdentifier` (D10's exception of 2026-12-18, docs/DECISIONS.md).
    /// Checked first, so a WebKit that drops it loses the reading, not the app.
    public var webContentPID: pid_t? {
        guard let webView,
              webView.responds(to: NSSelectorFromString("_webProcessIdentifier")),
              let pid = (webView.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value,
              pid > 0
        else { return nil }
        return pid
    }
}
