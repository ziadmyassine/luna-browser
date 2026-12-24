# Split view: plan

Status: decided 2026-12-14 (section 4). The issues already filed are #64 (§10.1 Up to 4 panes),
#65 (§10.2 Entry points), #66 (§10.3 Each pane is a real tab), #67 (§10.4 Persist split
layouts), #68 (§10.5 Focus model) and #180 (§30.10 Divider handle). This plan orders them
into phases and settles how each one is built.

## 1. What other browsers do (Dec 2026)

| Browser | Panes | Sidebar or strip | Toolbar | Notes |
|---|---|---|---|---|
| Chrome 145+ | 2 | two adjacent tabs that share a `splitViewId` | one, follows the active pane | Thicker border on the active pane. The inactive pane shows its URL bottom-right and scrolls without taking focus. Accidental splits drew complaints. |
| Firefox 149+ | 2 | two linked tabs | one | The empty pane shows a picker of open tabs. ⌥-click a tab. Reverse and Close Both. |
| Edge | 2 | one tab | one | "Link tabs": a link clicked on the left opens on the right. |
| Arc | 4 | one joined sidebar row | per pane (Windows; Mac unverified) | Drag a tab onto a tab, or ⌥-click. Closing a pane archives that tab. |
| Zen 1.26b | 4 | one row | per pane, since Dec 2026 | Drag a sidebar tab to the page's edge. A hover header has a `:::` handle and an unsplit button. Bug: splits break when switching workspace. |
| Opera One R3 | 4 | tabs drawn joined | one | Grid appears when a 4th pane is added. |
| Vivaldi | unlimited | a tab stack | one | Most flexible and hardest to discover. |
| Dia | unverified | one row | per pane (since Feb 2026) | Freezes idle panes. ⌥-click a link. |
| Safari, Orion | none | | | |

What most of them share, and what Luna takes from it:

- The split is one unit in the sidebar. Close, move, pin and moving it to another Space all act on the whole split.
- Most have one toolbar that follows the focused pane. Dia and Zen, the newest, moved to a bar per pane, and Luna does the same (section 4, B). Chrome's clear focus cue is still worth copying.
- There are several ways in, and the main one is dragging a sidebar tab onto the page. Every way in is deliberate, so a split never happens by accident (Chrome's mistake).
- Edge's "Link tabs" is the best single idea in the field, so it gets a later phase.
- The common failures are splits lost on restart, splits broken by switching workspaces, and unclear targets for find, zoom and fullscreen. Each one gets a test below.

## 2. Where Luna stands

- No split code exists yet. `TabMenu.swift:8` and `UI-SPEC.md:1281` list Split as declined, and `UI-SPEC.md:2858` marks it out of scope. All three change when this ships.
- The seam that makes this cheap: `activeTabID` (per window, through `WindowFocus`) is the only notion of "current". The top bar, find, zoom, reload, the Command Bar, comments and Luna Control all read it. **If `activeTabID` means "the focused pane's tab", all of them follow focus with no change.**
- The swap is one line: `BrowserWindow.render()` calls `controller.setContent(webView)`. `ContentCardView` holds a single `content` view.
- Web views belong to tabs (`session.webView(for:)`), so a tab can only be visible in one place. That is fine, because a tab sits in at most one split.
- Hibernation keeps only `activeTabID` live (`HibernationPolicy`, budget 8). A visible second pane would be put to sleep, so this must be fixed in Phase 1.
- `⌘⌥←/→` is already previous and next tab. The shortcut in #65 conflicts with it, so the split needs other keys.
- `BrowserWindowController` and `SidebarViewController` are at SwiftLint's `file_length` limit, so all new code goes in new files.

## 3. Design

### Model (BrowserKit, no AppKit)
```swift
public struct Split: Codable, Identifiable {
    public var id: UUID
    public var spaceID: UUID
    public var tabIDs: [UUID]        // 2...4, in reading order
    public var axis: Axis            // .horizontal (side by side) | .vertical
    public var fractions: [Double]   // one per pane, sums to 1
}
```
- Each pane stays a real `Tab` (#66), with its own history and its own row in the database.
- A tab is in at most one split. The split sits in the list where its first tab sat.
- Store: migration v21 adds a `split` table, with an `upsert` and a delete. Closing a tab
  removes it from its split, and a split left with one tab dissolves.

### Focus (#68)
- `WindowFocus` gains nothing new. Selecting a split sets `activeTabID` to its focused pane.
  A click inside a pane, or `⌘⌥]` / `⌘⌥[` (unverified as free, check `BrowserCommand.all`),
  moves `activeTabID` to that pane.
- Focus cue: the focused pane's bar is at full ink and the other bar is dimmed, plus a
  hairline ring from `Tokens.Line`. Scrolling the other pane does not move focus.
- Find, zoom, print, ⌘L and Luna Control act on the focused pane. That comes from the seam
  above. ⌘L puts the caret in the focused pane's own bar.

### Pane bars (decided 2026-12-14: a bar per pane)
- In a split, each pane gets a slim `PaneBar` (its own file) above its page:
  `NavCluster` (back/forward), a URL field, reload/stop, and on the trailing side a `:::`
  drag handle, Swap and Close pane. Each bar reads its own tab, not `activeTabID`.
- The window's own URL field (sidebar URL pill, or the top bar's address) would repeat
  the focused pane's URL. Recommendation: hide it while a split is selected. Check this
  in the running app before settling it.
- `NavCluster` already hands its press up to its capsule, so the bar's back/forward can
  reuse it. Every new control goes into `ButtonFeedbackTests` with hover and press.
- Each pane's load line sits under its own bar, not the window's.
- The bar's height and type come from existing tokens. Measure before adding any.

### Rendering
- New `SplitContentView` (own file): N web views, dividers, minimum pane width, live
  resize. `render()` passes it in place of a lone web view, so `ContentCardView` still
  holds one `content`.
- Divider: a 1 pt line, with a grab area wider than the line. On hover it shows the `◁|▷`
  handle from #180. Double-click evens the panes out. It snaps on the existing token
  "Split divider snap 0.12 s" (`UI-SPEC.md:2675`).
- Fullscreen video fills the window, not the pane. This needs checking against WebKit's
  element fullscreen (unverified).
- Hibernation: the keep set becomes every tab visible in any window's split.

### Sidebar (#66)
- A split is one row, cut into halves (or quarters): favicon and short title for each
  pane. Clicking a half selects the split with that pane focused. The selection pill
  covers the whole row, and the focused half is marked inside it.
- Dragging the row moves the whole split. Its context menu has Separate, Swap, Close All,
  and the usual Move to Space.

### Ways in and out (#65)
1. Drag a sidebar tab onto the page. Drop zones are the left, right, top and bottom thirds,
   shown as a placeholder only after a short hover. This hooks into the drop on the content
   area that tear-off already decides (`AppDelegate+TearOff.swift:48`).
2. ⌥-click a tab row: split with the current tab.
3. ⌥-click a link: open it in the other pane. A free modifier today
   (`TabController+Delegates.swift:27`).
4. Tab menu: "Split with Current Tab", kept away from the Close and New Window items.
5. Command: "New Split View" opens the empty pane as a searchable picker of open tabs
   (Firefox). Shortcut to be decided. ⌘⌥←/→ is taken.

Out: Close pane (its tab closes and the other becomes a normal tab), Separate (both stay,
as two rows), and ⌘W, which closes the focused pane only.

### Persistence and Spaces (#67)
- Splits are saved with their fractions and axis and come back after a relaunch.
- Switching Spaces and back keeps the split (Zen's bug). A split moves to another Space as
  one unit. Tearing off a split tab separates it first.
- Several windows: a split shows in one window at a time, the same rule a tab follows now.

## 4. Decisions (2026-12-14, logged in `docs/DECISIONS.md` §32)
- A. The sidebar shows one joined row.
- B. Each pane gets its own bar.
- C. The first release has 2 panes (phases 1–5).

## 5. Phases

Estimates assume agent work plus the usual tests.

| # | Ships | Size | Status |
|---|---|---|---|
| 1 | `Split` model, migration v21 and store, with BrowserKit tests. Hibernation keep set. | ~half a day | Done |
| 2 | `SplitContentView` with 2 panes side by side, focus that follows clicks, divider resize. Reached by the tab menu item only. | ~1 day | Done |
| 3 | `PaneBar` for each pane: nav, URL field, reload, its own load line, Swap and Close. The window's URL field hides during a split. | ~1 day | Done |
| 4 | Sidebar split row, drag onto the page, ⌥-click tab and link, Separate. | ~1 day | Done |
| 5 | Relaunch restore, Spaces and multi-window tests, Luna Control ("in split" in `tabs_list`), UI-SPEC and TabMenu updated, CHANGELOG. | ~half a day | Done |
| 6 | Up to 4 panes, vertical and grid layouts, the #180 handle, "Link panes" (Edge's link toggle). | ~1–1.5 days | |

Phases 1–5 close #65, #66, #67 and #68 (about 4 days). Phase 6 closes #64 and #180.

## 6. Checks that must exist
- Store: a split survives a write and a read, and dissolves when one of its tabs closes.
- Session: `activeTabID` follows the pane that was clicked. Find and zoom hit that pane.
- Hibernation: no visible pane is ever hibernated.
- Restore: relaunch, and the split, fractions and axis come back.
- Spaces: switch away and back, and the split is intact.
- Buttons: every pane-bar control and the divider handle are in `ButtonFeedbackTests`.
- Pane bars: each bar shows its own tab's URL and back/forward state, and stays correct when the other pane navigates.

## 7. Parallel build (2026-12-15)

Phases 2–6 are not independent: phases 3–6 all hang off the session state and the
content view that phase 2 builds. So three tracks run at once, each owning its own files,
and are joined afterwards.

| Track | Owns (new files unless noted) | Must not touch |
|---|---|---|
| Core (phase 2) | `Luna/UI/Browser/BrowserSession+Splits.swift`, `Luna/UI/Split/SplitContentView.swift`, `BrowserKit/.../Model/SplitLayout.swift` (pane frames for 2–4 panes, both axes, min widths, divider drag), `BrowserWindow.render()` (edit), `TabMenu.swift` (edit, "Split with Current Tab") | `Luna/UI/Split/PaneBar*`, `Luna/UI/Sidebar/SidebarSplitRow*`, `Tests/Design/ButtonFeedbackTests.swift` |
| Pane bar (phase 3, view only) | `Luna/UI/Split/PaneBar*.swift`, its tests, `ButtonFeedbackTests.swift` (edit) | Session, window, sidebar code |
| Sidebar row (phase 4, views only) | `Luna/UI/Sidebar/SidebarSplitRow*.swift`, `Luna/UI/Split/SplitDropZone.swift`, their tests | `TabListController*`, session, window code |

Contracts the tracks agree on:
- `PaneBarModel` is a value: `url: URL?`, `title: String`, `canGoBack`, `canGoForward`,
  `isLoading: Bool`, `progress: Double`, `isFocused: Bool`. `PaneBar` reports through
  closures: `onBack`, `onForward`, `onReload`, `onStop`, `onCommit(String)`, `onSwap`,
  `onClose`, `onFocusRequest`. It owns no tab and reads no session.
- `SidebarSplitRow` draws `[SidebarRowContent]` (one per pane) plus `focusedIndex`, and
  reports `onSelectPane(Int)`. It reuses `SidebarRowView`'s metrics, not new ones.
- `SplitDropZone.zone(for: CGPoint, in: CGRect) -> Edge?` (thirds; nil in the middle)
  plus the hover delay before a placeholder shows.

After the three land: join them here, wire the pane bar and the row in, then phase 5
(restore, Spaces, windows, Luna Control, docs) and phase 6 (4 panes, grid, #180 handle,
linked panes).
