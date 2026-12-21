//
//  ControlService+Surface.swift
//  Luna
//
//  What `ControlSurfaceView` shows of the agents: a pill per session at
//  work, the one on the page in front carrying Take Over, and the agent's
//  pointer where it acts on a page the user can see.
//

import AppKit
import LunaControl
import WebKit

extension ControlService {

    /// The front window's layer over the page.
    var surface: ControlSurfaceView? {
        (session?.hostWindow?.windowController as? BrowserWindowController)?.controlSurface
    }

    /// The pills, and the pointer while an agent is on the tab in front.
    func refreshSurface() {
        guard let surface, let session else { return }
        surface.onToggleWorking = { [weak self] in self?.toggleTakeover() }
        surface.onPillPickedUp = { [weak self] in self?.activityList.dismiss() }
        let page = session.activeTabID.flatMap { session.controller(for: $0)?.state.pageBackground }
        surface.setPageColour(page.map(NSColor.init))
        if sessionInFront() == nil { surface.hidePointer() }
        surface.showActivity(shownActivity) { [weak self] agent, pill in
            self?.toggleActivityList(of: agent, from: pill)
        }
    }

    /// The session acting on the tab in front now, or paused on it. Only
    /// while it acts (`BrowserSession.controlledTabs`, which outlives each
    /// call by `tabLinger`): Take Over that stayed as long as the client was
    /// connected said "working" over a page it had finished with. Paused, it
    /// stays, so the page can be handed back.
    func sessionInFront() -> (agent: String, state: ControlActivity.Front)? {
        guard let session, let id = session.activeTabID, let agent = actingOn[id], connectedSessions.contains(agent),
              !stoppedAll, holds[agent] != .stopped else { return nil }
        if holds[agent] == .paused { return (agent, .paused) }
        return session.controlledTabs[id] != nil ? (agent, .working) : nil
    }

    /// Take Over pauses the agent working on the page in front; Hand Back
    /// gives it the page again.
    func toggleTakeover() {
        guard let id = session?.activeTabID, let agent = actingOn[id] else { return }
        if holds[agent] == .paused { resume(client: agent) } else { pause(client: agent) }
        refreshSurface()
    }

    /// Moves the agent's pointer to where `command` acts, when the page is
    /// one the user can see. A tab in no window, or on the stage, has nobody
    /// to show it to.
    func showPointer(for command: ControlCommand, on webView: WKWebView, by client: ControlClient) async {
        guard let surface, let window = webView.window, window === surface.window,
              let point = await points(for: command, in: webView).last else { return }
        let zoom = webView.pageZoom
        let top = webView.obscuredContentInsets.top + point.y * zoom
        let local = NSPoint(x: point.x * zoom, y: webView.isFlipped ? top : webView.bounds.height - top)
        let clicks = if case .click = command { true } else { false }
        surface.point(
            at: surface.convert(local, from: webView), client: client.shownName,
            tint: Tokens.Agent.tint(forApp: appID(of: client.session)),
            clicks: clicks
        )
    }
}
