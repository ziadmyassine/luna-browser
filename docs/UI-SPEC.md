# Luna — UI specification

> **Status:** agreed 2026-09-17. This is the build contract for the visual layer.
> Derived from `inspiration/` by measurement, plus the decisions in §32 (`docs/DECISIONS.md`).
> **Where this conflicts with plan issues §7, §8 or §30, this document wins** — it is measured from
> Martin's actual reference, and §30 itself says the reference outranks the written sections.

## 0. Scope

Everything visible in `main-tab-bar-and-ui.png`, `non-side-bar-tab-ui.png` and `downloads-ui.png`,
built 1:1. That spans what the milestone list calls M1, all of M2's §5 Spaces work, and §15 downloads.

**Two layouts, one model.** Sidebar layout and top-bar layout are separate layout controllers over a
shared tab/space model (D13). Neither is a special case of the other.

---

## 1. Scale and geometry

> **Re-measured 2026-09-17, and the scale it was measured at was wrong.** The first pass read
> `main-tab-bar-and-ui.png` assuming the reference's sidebar was the 280 pt default, giving 2.725 px/pt.
> The reference's sidebar is not 280 — it is a resized 268. The capture's real scale comes from the one
> thing in the frame the app does not control: **the system traffic lights are 23 pt apart** (AppKit lays
> them out at x = 9 / 32 / 55, verified with a runtime probe) and measure **65.5 px** apart in the file,
> so the capture is **2.848 px/pt**. Every row below is re-derived at that scale; the ones that moved are
> marked. The reference is Dia, which uses the system window buttons untouched.

All sizes derive from measured ratios against sidebar width, normalised to a **280 pt** default sidebar.
Ratios are the source of truth; if the sidebar is resized, chrome metrics do **not** rescale — only the
sidebar's own content reflows. The ratios exist to fix proportions once, not to drive live layout.

| Token | Value | Was |
|---|---|---|
| `sidebarWidth` default / min / max | 280 / **250** / 420 pt | min was 180, then 160, then 220 |
| `sidebarFootFloor` — the min where §3.1's head is not in the column | **220** pt | — |
| `sidebarFootWidth` — what §3.5's foot occupies, derived | 190 pt | — |
| `rowHeight` (pitch) | 38 pt | 40 |
| `rowGap` / `rowPillHeight` (the drawn pill) | 3 / 35 pt | 4 / — |
| `tabRowHeight` / `tabRowPillInset` — the sidebar's tab list and Settings' section list | **39** / 2 pt, so 4 pt between tabs | 38 / 1.5 |
| `rowInset` (pill inset from sidebar edge) | 8 pt | — |
| `faviconSize` | 16 pt | 18 |
| `rowCornerRadius` | 12 pt | 10 |
| `rowFaviconInset` / `rowTitleInset` | 17.5 / 45.5 pt | 15 / 41 |
| `rowIconGap` (favicon → title) | 12 pt | — |
| `separatorRowHeight` | 12 pt | 8 |
| `urlPill` | 266 × 34 pt, radius 17 (full) | × 32, radius 16 |
| `essentialsTile` | 128 × 42 pt, radius 12 | — |
| `essentialsTileGap` / `essentialsRowGap` / `essentialsInset` / `essentialsVerticalInset` | 5 / 6 / 8 / 6 pt | 8 / 8 / 8, and 12 / 10 before that |
| `essentialsIcon` | 16 pt (`= faviconSize`) | 22 |
| `controlCircle` (top bar: capsule items) | 28 pt | 35, and before that a squircle for the toggle |
| `sidebarCircle` (**toggle**, back, reload) | 34 pt (`= urlPill.height`) | 28 |
| `controlPairGap` (back ↔ reload) | 5 pt | 8 |
| `trafficLightInset` (leading **and** top) | 18 pt | 8 leading, 18 top |
| `controlSquircle` (its radius plus the capsule's 4 pt padding is §4's plate and kept tile: 36 pt, radius 13) | 28 pt, radius 9 | — |
| `bottomCircle` (Space pill height, history) | 34 pt (`= sidebarCircle`) | — |
| `spaceDotsPill` / `spaceDotChip` | 56 × 22 pt, radius 11 / 14 pt (= `spaceDotPitch`) | — |
| `spaceDot` | 6 pt | — |
| `glyphSize` (chrome SF Symbols) | 16 pt | 17, and 18 before that |
| `windowCornerRadius` (the default) | 25 pt | 18 |
| `windowCornerRadiusSystem` (macOS's own corner for this window, measured on macOS 27; Settings ▸ Appearance ▸ Match macOS corners, §3.6) | 16 pt | — |
| `panelCornerRadius` (Command Bar, pop-outs, tab switcher, quit sheet) | 25 pt (`= windowCornerRadius`) | `contentCardRadius`, 16 before that |
| `contentCardGap` | **gone** — the page is flush (§3.6) | 8 pt |
| `panelInset` (Command Bar, downloads list) | 8 pt | was `contentCardGap` |
| `topBarHeight` | 52 pt | — |
| `sidebarPeekEdge` (§3.8 hover-peek trigger strip) | 4 pt, and 1 pt in fullscreen (`sidebarPeekEdgeFullScreen`) | 44, 24, and 4 before that |
| `dragThreshold` (§6.6, press → lift) | 4 pt | — |
| `historyPanel` (§3.5's History **pop-out**) | 320 × 420 (a ceiling) | 640 × 520 |
| `downloadsPanel` (§15.3's list, the same pop-out) | 360 × 340 (a ceiling) | was an `NSPanel` |
| `historyPopoutGap` (pop-out ↔ its button) | 5 pt (`= controlPairGap`) | — |
| `scrimStrength` | **gone**, with the scrim itself — see §9.1 | 0.55 |
| `settingsListWidth` / `settingsWindow` | 230 pt / 720 × 520 pt | 196, and a 420 × 160 box before that |
| §2's section row | **the sidebar's own**: `rowHeight` 38 / `rowPillHeight` 35 / `rowCornerRadius` 12 | `settingsSectionRow` 34 with a 24 pt icon tile |
| `settingsCardRow` / `settingsGroupGap` | 52 / 26 pt | 36 / 3 |
| `hairline` | 1 pt @ 10 % white / 8 % black | — |

**Colour rules.** `Accent.tint` and `Accent.danger` are **fill and ring only** — as text they measure
4.02:1 and 3.57:1 and fail §21.4. Ask for a dedicated token before colouring any text.
Secondary and tertiary text are separated by **size and weight, not alpha**: §21.4's floor compresses them
to ~0.04 alpha apart, which is invisible.

**Typography.** Sidebar rows **13 pt**, URL pill **13 pt**, top-bar URL **13 pt**, section labels 12 pt
semibold. System font throughout, monospaced digits for any **numeric** face — not for titles.
> **Corrected.** This said 15 / 17 pt, on the strength of the same bad scale as §1's table. Re-measured,
> the reference's row titles and its URL pill have the **same** 20 px x-height and 25 px cap height, which
> at 2.848 px/pt is a 13 pt system font — §8.6's original number, which was right.
> Titles also drop `monospacedDigitSystemFont`: §1 asks for tabular digits "wherever a number is shown",
> and a page title is not a number. Monospaced digits visibly widen a title like "iPhone 18 Pro".

---

## 2. Materials and tint

**Decided:** the chrome is a **native macOS 26 Liquid Glass surface sampling what is behind the window**
(wallpaper, other windows). It is **not tinted by the page**, anywhere. The URL pill used to be the one
exception and is not one any more — see the wash note below.

This is why the same chrome reads violet over a violet wallpaper and pink over a pink one while the pages
are near-black and white respectively. The OS does the expensive part for free.

| Surface | Material |
|---|---|
| Sidebar | Liquid Glass, regular |
| Top bar | Liquid Glass, regular |
| Action capsule, control buttons, Essentials tiles | Liquid Glass, clear, over the bar |
| Content card | Opaque `Surface.base` — never translucent; a web page behind glass is unreadable |
| URL pill | `Surface.well` at rest, `.control` glass when hovered or open for editing. **No page tint** |
| History pop-out | Liquid Glass `.regular` + `Shadow.popover`, standing on the §3.5 button |
| Downloads pop-out | The same surface, standing on whichever Downloads button the layout shows |
| Command Bar backdrop | **None.** The bar floats over the page as it is — see §9.1 |

**A dormant control is a well, not a plate.** §3.2's URL pill and §3.3's pinned tiles rest on
`Surface.well` — **black in both themes** — with a `Line.border` hairline catching the edge, so they read
as cut *into* the sidebar. They were `Surface.hover`, which is ink and therefore white on dark, so they
came out lighter than the plane around them and read as raised: the opposite of
`inspiration/main-tab-bar-and-ui.png`. `Surface.well` is the only token built with `recessInkColor`.

**Density is frost, not tint.** `Ink.glassTint` stays at 0.32/0.34 — it is what stops untinted
`.regular` glass reading as a pane of wallpaper — and the chrome's *opacity* is a second, separate token:
`Surface.frost`, which is `glassFallback` at 0.46/0.50, painted **behind** the glass in every window
state. Raising the tint instead was tried and is wrong: the tint is *black* in dark mode by construction
(`surfaceTintColor`), so more of it is a dimmer sidebar rather than a thicker one, which is "darker", not
"more opaque". Frost separates the two — the material still samples and refracts the desktop, but through
a surface rather than through a hole.

**The tint survives the window going inactive, and Luna is what makes it.**
`NSGlassEffectView` drops `tintColor` the moment its window stops being the active one, and
there is no `NSVisualEffectView.state` to ask it not to. Measured on the sidebar, dark mode:
the plane went from 0.166/0.110/0.293 to 0.259/0.180/0.420 — half again as bright — every
time the user clicked into another app, and the difference was §2's tint exactly, black at
`Ink.glassTint`. So `GlassBackingView` paints the same tint over the material for the length
of an inactive window: the colour is the same in both states and only the layer carrying it
changes. Inactive now measures 0.172/0.118/0.278 against the active 0.166/0.110/0.293. It is
off in fullscreen and under Reduce Transparency for the reason the tint itself is — there is
no material there to have lost one.

> **Tried and reverted 2026-09-24: the plate in every state.** Measured at 120 fps on macOS 27, the
> sidebar still came up lighter when Luna lost focus (29.4 → 42.2 dark), and Stage Manager showed it
> as a flash leaving and entering the stage. Painting the plate at all times (0.46 light / 0.54 dark,
> tuned to the focused look) removed the lightening, but the flicker in Stage Manager looked the same,
> so it was reverted. One flat frame about 0.4 s after the window returns from Stage Manager is
> macOS's own: a bare `NSGlassEffectView` in a clear window shows it too, and an opaque one does not.

### 2a. Clear only

**The chrome is Clear, and there is no setting.** A *Material: Clear / Opaque* row in Settings ▸
Appearance ▸ Glass was removed on 2026-09-24; everything above is the one material. Opaque swapped
`Surface.frost` for the same plane at 0.62 light / 0.66 dark and gave the popovers a plane of their own.

> **If it comes back, the alpha is measured by contrast, not by mean.** Comparing means off the
> reference gave 0.86, a different kind of surface rather than a denser one. A flat plane over a blurred
> backdrop compresses contrast by exactly the amount of plane there is — `sd(composite) = (1 − a) ·
> sd(blurred backdrop)` — and the reference's panel (sd 10.3 against the blurred wallpaper's ~28) gives
> a ≈ 0.63, which the mean confirms independently. It must stay short of 1.0: at full strength the frost
> is the Reduce Transparency plane and "more opaque" becomes "off".

The tint is dropped wherever the opaque backdrop is up (fullscreen, §3.8's peek): there the glass is
sampling a plate rather than a bright desktop, and darkening that plane by a third takes the sidebar
under the content pane's own colour. In fullscreen the material is hidden outright — see **Fullscreen**
below — so there is nothing left to tint there at all.

**Glass is the highlight, and nothing in the chrome is ever accent-blue.** A selected pinned tile, a
selected row, the pill you are typing in, the section you are looking at in Settings: all of them say so
by carrying the material, and all of them are a bordered plate when they do not. The accent ring, the
accent border and `NSSegmentedControl`'s solid blue block are gone from every one of them. The unread dot
is `Text.primary`; an internal page's focus ring is `--luna-text-primary`; `--luna-accent` is no longer
part of the internal-page palette at all.

**The Command Bar has no backdrop, and that is the third answer to the question.** §9.1 asked for a
"blurred backdrop scrim" and Luna built one twice, because Liquid Glass cannot be it: glass composites
what is behind the *window*, so over a live page in the same window it does not blur the page, it
replaces it, and in fullscreen — no desktop left to sample — the page disappeared behind a near-black
plate. `NSVisualEffectView` at `.withinWindow` is the only API that blurs in-window content, so the
backdrop was the one surface in Luna deliberately not made of glass.

> **Two versions of it, and the second is what Martin actually saw.** The first was built at
> `alphaValue = 0.55`, and `CommandBarPanel` carried a comment saying exactly why that cannot work:
> `alphaValue` on an `NSVisualEffectView` does not thin a material, it cross-fades the blurred result
> back over the sharp original — so every step below 1.0 bought a flat grey film over a page that was
> still perfectly legible. Two files disagreed and the code was the one that was wrong. The second went
> to full strength and painted `Surface.frost` over it, borrowing §3.8's peeked-sidebar recipe on the
> argument that a blur wants a *surface* to be rather than a hole — and that plane followed the Clear /
> Opaque setting §2a has since dropped, so at Opaque it was `Ink.frostOpaque`: **0.66 in dark mode**. Measured off a capture over
> apple.com: the page's shapes do survive the blur, and are then flattened under a sheet two thirds of
> the way to solid. What read was the sheet.
>
> **Why the peek's recipe never transferred.** That plane stands over the *desktop*, which glass
> refracts at full brightness, and the frost is what stops the wallpaper reading as the chrome. This one
> stood over a page the blur had already softened, at a setting whose whole subject is how much desktop
> comes through — a question this surface does not ask. So that setting moved the chrome and had no
> business here.

Shown the blur on its own, with the plane gone, Martin's answer was that the backdrop is not wanted at
all: *"just remove the blur around it completely, it is not needed."* So there is no scrim, no
`Glass.scrim()` and no `GlassScrim.swift`. `CommandBarPanel` still covers the window — that is what stops
a click reaching the page and what carries §9.1's dismissal — and simply draws nothing while doing it.
The finding about what glass composites is kept where it still decides something, in `Glass.peekPlane`.

Five materials had been tried on screen before the surface was dropped, and the record is worth keeping
for the next thing that wants an in-window blur. `.hudWindow` and `.fullScreenUI` blur beautifully and
then flatten everything above them into one dark wall. `.menu` and `.underWindowBackground` take the page
away completely. `.selection` barely registers. `.sidebar` is the one that blurs while leaving the page
visible underneath, and it is what the backdrop used until it was removed.

**Desaturation was the material's, and there was no dial for it.** Every in-window material desaturates
what it blurs, and the material's own tint is not tunable — a `CIColorControls` saturation boost on the
layer collapses the backdrop group into an opaque plate. What `alphaValue` looked like a dial for, it was
not: see the note above. The bar itself keeps §2's **untinted** `.popover` glass for the same reason the
chrome's tint exists — a bar floating over a page should look like a pane of the desktop, not like more
chrome.

**Its type is a step above the chrome's.** The query is 13 → **15 pt** (`TypeScale.commandBarQuery`) and
a result row's title and subtitle 13 → **14** (`commandBarRow`). §1's 13 pt is measured off the reference
and is right for a column of two dozen sidebar rows you scan; the Command Bar is a single modal surface
in the middle of the window that you look *at* while you type into it, and set at the sidebar's size it
read as a chrome field that had floated loose. §3.4's 38 pt row has the room.

**The Command Bar's query starts where its rows do.** Indenting it by a favicon's width lined it up
with the *titles* it filters and left a visible notch out of the panel's top-left corner. The list's
leading edge is the panel's left margin, and that is where the query starts.

**Its rows carry real favicons** (§4.7): the live session's icon for a tab that is open, the on-disk
cache by host for everything else, and the row's own symbol only when there is neither. A column of
identical grey glyphs is not a list you can scan. A favicon is never a template — a site's icon is its
own colours, not chrome ink — so selection brightens the title and leaves the icon alone.

**Page-derived pill wash — withdrawn.** The rule was: blend `themeColor` into the URL pill fill at
12–18 %, animated over 0.25 s, clamped so the pill's text still clears 4.5:1 (§21.4). It was built, it
was correct, and on screen it was wrong: the one fixed landmark in the sidebar changed shade with every
navigation. getroosta.app and YouTube lifted it, Apple's pages left it where it was, and a control that
is a different colour on every site is not a control you stop noticing. The pill is `Surface.well` in
every state and on every page — the same recess a pinned tile rests in, so the head of the sidebar is
one surface rather than two that agree only sometimes.

**Fullscreen.** Glass composites what is behind the *window*, and in macOS fullscreen there is nothing
behind it — the sidebar rendered very nearly black in dark mode. The chrome planes (sidebar, top bar)
therefore paint `Surface.fullScreenChrome` — **#202020 dark**, `glassFallback`'s grey in light — whenever
the window is fullscreen. Only in fullscreen: painting it always would be sampled by the glass in every
window state and the wallpaper would stop coming through, which is the whole look.
> **And the material stands down while it is up.** The plane used to be painted *behind* the glass, with
> the material still on top. But a material with nothing to sample is not refracting anything — it is a
> film that lifts the plane a few steps and makes its colour un-nameable, which is why the fullscreen
> sidebar read as a lighter grey than the token said. In fullscreen the glass is hidden and the plate is
> the colour, exactly: sampled on screen at #202020 across the sidebar. Controls keep their glass — a
> control's job is to read as raised above whatever the plane became.
> **The peeked sidebar is exempt.** §7.2's floating plane is fullscreen's one un-flattened chrome
> surface. A sidebar that is *always* showing in fullscreen is the window's own edge and should be the
> plate; a sidebar that slid out over the page for a glance is a panel floating in front of it, and
> flattening that to the same #202020 made it read as a hole cut in the page rather than as something
> on top of it. It keeps `Surface.frost`, §2's tint and its rim in every window state. Measured: the
> windowed peek samples #2A2419 over a gold wallpaper — the desktop refracting through — and the
> fullscreen peek #252525, the same construction with nothing behind the window to sample. That gap is
> physics, not a token; what matters is that it is a floating plane in both, and not the plate.
> **The plane goes up on `willEnterFullScreen`, not on `did`.** `styleMask` does not carry `.fullScreen`
> until the transition finishes, so reading it on `didEnterFullScreen` left the sidebar black for the
> whole half-second zoom and only grey once the window had landed. Leaving is driven by
> `didExitFullScreen` for the mirror-image reason: the plane has to survive the zoom back out.

**Reduce Transparency.** Every glass surface falls back to solid **`Surface.glassFallback`**.
> **Corrected in M1:** this originally said `Surface.base`. But the content card is also `Surface.base`,
> so obeying it literally made the sidebar and the card the same colour and the card vanished. There is a
> dedicated `Surface.glassFallback` token for exactly this.

> **Expect this to look like a bug (M1).** Because the chrome genuinely samples what is behind the window,
> another app's window sitting under Luna shows through the sidebar as a hard-edged translucent panel with
> its own corner radius. It was investigated as a rendering defect and reproduced 1:1 with a Finder window;
> the "artifact" was that window. It stops at the content card because the card is opaque, which is also
> why top-bar mode looks clean — the card is full-bleed there. Nothing to fix; this is §2 working.

**Verified API (M1).** macOS 26.5 provides `NSGlassEffectView` (`contentView`, `cornerRadius`, `tintColor`,
`style`) with `Style.regular` / `.clear`, plus `NSGlassEffectContainerView` for merging adjacent glass.
There is **no heavy or thick style** — weight comes from shadow, not material. There is no `NSLiquidGlass*`
type. Since the deployment target is macOS 26, the `NSVisualEffectView` fallback §8.4 imagined is dead code
and is not built; the path that actually runs is Reduce Transparency → solid colour. **Increase Contrast** promotes every hairline to 20 % and
adds a visible border to each control.

---

## 3. Sidebar layout

Vertical order, top to bottom:

### 3.1 Control row — height 52 pt, top-aligned
`[traffic lights] [sidebar toggle 28] ·············· [back 28] [reload 28]`
> **Corrected in M1** against `inspiration/main-tab-bar-and-ui.png`: the toggle sits beside the traffic
> lights, and back/reload are pinned to the **trailing** edge, not grouped after the toggle. The row must
> also *measure* the traffic lights rather than assume a width.
> **Corrected again:** the toggle is the **same circle** as its two neighbours, not a squircle. Back and
> reload are 5 pt apart, not 8, and the whole trio sits on the traffic lights' centre line rather than
> centred in the 52 pt row (the two are 1 pt apart, and the row asks the window for the line rather than
> guessing).
> **Corrected a third time — the circle is 28 pt, not 35.** 35 is what the reference measures, but the
> reference's sidebar is 268 pt of a 2146 px capture, and at Luna's scale a 35 pt circle is a control as
> tall as the row pill beneath it. 28 is the top-bar capsule item, so both layouts now agree on one
> diameter. The glyph came down with it, 17 → 16.
> **Corrected a fourth time — and it is 34 here, 28 on the bar.** 28 read as three small buttons
> floating above a bigger one: the URL pill directly beneath them is 34, and so is §3.5's bottom row, so
> the sidebar's head was the only thing in the column that did not line up. `sidebarCircle` is
> `urlPill.height`, derived rather than written down again. The **top bar keeps 28**, because its back
> button has to match the capsule items at the other end of the same bar.
> **The three were also drawn one point taller than wide.** They are centred on the traffic lights'
> midpoint, which is fractional, and `NSRect.integral` rounds the origin down and the far edge *up* — a
> 28 × 28 circle placed at a fractional y comes out 28 × 29 and reads as an egg. Chrome controls snap
> their **origin** only (`NSRect.pixelAligned`); a size that came from a token is not the layout's to
> round.
> **The lights coming and going is not a layout change, and has to be made into one.** `⌘S` takes the
> traffic lights away with the sidebar and §3.8's peek lends them back; neither changes any view's
> bounds, so nothing in AppKit marks this row — which lays its toggle out *against* the lights — as
> needing another pass. Hiding the sidebar and showing it again therefore left the toggle where a row
> with no lights to clear correctly puts it: at the row inset, under the close button. Every view that
> places itself against the lights is a `TrafficLightNeighbour` (this row and §3.2b's bar), and both the
> peek and every chrome-state change mark all of them for layout.
> **Hover is a fill again, and a press is a shape** (M1). §3.1 has always said hover lifts the *fill*,
> and for a long time only the glyph could be lifted, because there was no translucent wash to lift a
> surface with. There is now: the three circles carry `Surface.hover` over their material under the
> pointer, `Surface.selected` under a press, and the press also swells the material 5 % and springs it
> back (§6). Back and forward are the exception that proves it — they are bare glyphs in the history
> capsule's material, so the *capsule* takes the swell.
> **And then they were squircles.** A `.continuous` corner curve at `radius == side / 2` is a
> superellipse, with straight flanks — which is the "still a bit longer than wide" left after the
> rounding was fixed. Apple's continuous curve is defined for radii *below* half the side; at or above
> it the only right answer is a real arc. `RoundedMetric.cornerCurve` returns `.circular` exactly when
> the shape is a circle, the button's layer and its focus ring follow it, and `GlassBackingView` masks
> to it — `NSGlassEffectView` has no corner curve of its own, so clipping is the only lever there is.
> Everything that really is a squircle (the §3.3 tiles, the §3.6 pane, the window) is unchanged.

- **The lights change without changing anyone's bounds.** macOS takes them away entering fullscreen and
  puts them back on the way out, and the row is 52 pt and exactly as wide either way — so nothing marks
  it dirty and it kept whichever placement it last computed, which is the toggle sitting on top of the
  green light after a return to windowed. Both fullscreen edges mark the chrome for layout, and again on
  the next runloop turn, because AppKit restores the buttons *after* it posts the notification.
- Traffic lights are **system-drawn**, inset into the sidebar **18 pt from the window's leading edge and
  18 pt from its top — one number, both axes**. They were 8 pt in and 18 pt down, which is unequal
  padding into a corner and the first thing the eye catches. A single `TrafficLightLayoutManager` owns
  their frame for all six window states (§7.7 — this is the #1 bug source in Arc-style browsers).
  - **They move with the sidebar.** `⌘S` and a peek both park them where the sidebar is pushed to and
    slide them in and out on its `sidebarCollapse`; hiding keeps them up until the slide has run.
  - **Fullscreen, they live in a strip** along the window's top. Anything AppKit rebuilds the titlebar
    for — a new title, a theme change — takes them back out of it, and the strip puts them back.
    AppKit's own titlebar band is hidden, not just transparent: transparent, it slid down with the
    menu bar over the lights and took their hover and clicks.
  - **Fullscreen, the yellow light stays yellow** and does nothing (`LunaWindow` declines the
    minimise). AppKit greys it because a fullscreen window cannot be minimised, and a grey light
    between two coloured ones read as broken. The fullscreen strip also stays in front of anything
    opened after it — a pop-out, the command bar — as the titlebar does in a window.
  - **Fullscreen, Escape takes two presses to leave** (2026-09-30). `NSWindow.cancelOperation` leaves
    fullscreen on any Escape nothing else took, so one stray press meant for a page or a pop-out that
    had already closed threw the window out. The first press shows §5c's toast, "Press Esc again to
    exit full screen"; a second while it is down (`toastDwell`, 1.6 s) leaves (`LunaWindow`,
    `DoubleEscape`). A video in fullscreen is WebKit's own window, and one Escape still ends it.
    Hiding mode comes first: one Escape ends it wherever the keyboard is, in fullscreen or not. The
    picker hears Escape only while the page has focus, and from the sidebar or a pop-out the press
    reached the window and was taken for the first of the two.
  - **Fading out, they take no press.** A shield covers the three until the fade has run, so a close
    button on its way out cannot close the window. Their actions are left alone: AppKit greys a
    window button whose action it did not set.
- Back and reload are circular glass with a hairline border; **hover lifts the fill** (not the border).
- **All three carry their glass at rest.** The toggle spent one build as a bare glyph that only took
  its material on hover; that made the single control which brings a hidden sidebar back invisible until
  the pointer happened to find it, which is the wrong trade for the one button on this row that is not
  reachable any other way.
- Back is disabled-dimmed at 35 % when `canGoBack` is false. Reload becomes a **stop** glyph while loading.
- **Forward appears; it does not dim.** Back and forward are not the same answer to the same question.
  Back is on every page and is dimmed on the first one, so the eye learns where it is. Forward is
  unreachable on the great majority of pages — nothing has been gone back from — so a permanently
  dimmed chevron beside a live one would be a control that spends its whole life saying no. Once
  `canGoForward` is true the circle grows a second half and the two share **one capsule divided by a
  hairline**, which is the reference. One plate, two bare glyphs: a backing per chevron is what made
  §4's action capsule read as separate bright discs. `NavCluster`, used by §3.1 and §3.2b alike.
- **And the column's minimum width is the price of it.** The cluster is pinned to the trailing edge, so
  every point the second half adds is a point its leading end travels towards the toggle: at the old
  220 pt minimum the two overlapped by 22 pt the moment there was a forward to go to. `sidebarWidth.min`
  is 250 — the measured touching point is 243, and Martin asked for the smallest that does not overlap
  rather than the smallest that keeps a full `chromeGap`. `SidebarHeadRoomTests` runs that sum against
  the real row.
- **And 250 is only the price where that head is in the column**, which is one of the four cases
  §3.2b's placement and the sidebar's edge make between them. §3.2b takes the pill and these three
  circles onto the page, leaving a row holding nothing but the traffic lights' corner; and a trailing
  column does not contain the lights at all — macOS keeps them at the window's top-left — so its
  toggle starts at `rowInset` instead of 78 pt in, which is 86 pt off the 243. Either one puts the
  head under §3.5's foot, and then `sidebarFootFloor` answers: **220**. The foot itself occupies
  `sidebarFootWidth` — 190, derived from the tokens it is made of, the width at which the Space pill (at
  its one-circle minimum), the Space strip and the Downloads/History cylinder close to exactly one `chromeGap` apart — and 220
  stands off it for the reason 250 stands off 243, plus the Essentials grid, which is the one thing in
  the column that keeps shrinking rather than stopping: a tile is 47 pt wide at 220 against 40 at 190.
  `Settings.sidebarWidth` is the single reader that resolves the two, and `SidebarWidthFloorTests`
  runs both sums against the real bar.
- **The morph stands still.** Nothing inside the capsule is laid out against its bounds — all three are
  placed off the leading edge at fixed distances — so the trailing edge is the only thing that travels
  and back never moves under the pointer. Measured against the bounds, a *shrink* re-reads them at the
  final width on its first frame: the divider jumps into the middle of back and the forward chevron
  slides left across it while fading. The fade is 0.20 s arriving, against an edge moving away from it,
  and 0.10 s leaving, against an edge coming at it — otherwise the chevron is at half opacity on the
  frame the edge sweeps through it and hangs outside a capsule that has already passed.

### 3.2 URL pill — full width less 8 pt each side, 34 pt tall, full radius, flush under the control row
> **Corrected:** not "12 pt below the control row". The 52 pt row already carries clear space below its
> buttons, and that *is* the gap the reference measures between reload and the pill. A second gap on top
> of it doubles a space that is already right.
- **Domain only**: `apple.com`, not the full URL (§30.3). eTLD+1 plus subdomain when meaningful.
- **A new tab shows the placeholder, not a name.** `Search or enter website name`, with nothing in the
  field and nothing selected when it opens for editing. `New Tab` is a label for a *row* in a list of
  tabs; in an address bar it reads as the name of a site you are on, and it stood where the one line
  saying what the bar is for should be. Luna's other pages keep their names — `History` is somewhere
  you actually are. "Website name" rather than "URL" because that is what people type: `apple.com`,
  not a scheme.
- Left-aligned text at 12 pt inset; trailing **sliders glyph** (site settings) at the same 12 pt from the
  right edge. It was 10 — a glyph is optically smaller than its box and can afford to sit closer in —
  and on §3.2b's 420 pt capsule that reads as intended, but in a 240 pt column, with the capsule's
  corner curving away right behind it, it read as site settings falling off the end of the pill.
  Whatever is at either end of a pill now stands as far in as the address does.
- **One affordance goes on the trailing edge; a second takes the other end.** That is where §3.2 has
  always drawn the sliders and where §3.4's rows draw theirs. A pill that also carries a reload —
  §3.2b's, which has 420 pt to put one in — moves site settings to the leading edge and keeps reload
  trailing; site settings is the one that says what the address *is*, so it leads. The sidebar's pill
  has no reload inside it: §3.1's circle is directly above, and this column is 200 pt wide with a
  domain already in it.
- **And the glyph is sized to the pill it is in, not to what stands beside it.** `barPillGlyphSize`
  (14) on §3.2b's bar and `pillGlyphSize` (13) in the column — and `glyphSize` (16) on neither. 16 is
  the size of a glyph that *is* its own button, which is what the toggle and the history cluster beside
  the bar's pill are; a glyph inside a capsule is measured against the address it shares the capsule
  with, and at 16 it was the loudest mark on the bar. The column takes the step further: the ink there
  is a finger's width from text set at 13. Hover **lifts the ink** rather than drawing
  §3.4's chip: a chip says "this mark you are reading is also a button", which is right on a tab row and
  wrong for a control plainly standing in a row of controls — and a rounded rectangle inside a capsule
  is two shapes.
- **The sliders glyph is an SF Symbol now** — `slider.horizontal.3`, the same family, weight and size as
  everything else in the chrome. It was drawn (see below) at a heavier stroke than its neighbours, which
  read as a different set of controls on a bar that has four of them.
- **The two reserved slots are gone.** §3.2 held two further glyph-sized places open beside the sliders
  for AI and extension actions, which §16.4 puts in §4's action capsule anyway. They cost 42 pt, and in a
  column barely 200 pt wide — with a real control at the end of it — that was most of the line: the short
  placeholder itself truncated, to `Search the…`.
- **No leading mark.** The pill wore one for a while — a magnifier while what was in it read as a search,
  a globe or the site's favicon while it read as an address. Martin's verdict was that an address bar is
  not where it belongs: a favicon at the head of the one line saying what page you are on is a second
  thing to read, on both surfaces and in both of §3.2b's forms. The rule survives in §9.1's field, which
  is answering a question as it is being typed rather than labelling a page you are already on.
- **Neither pill is a field. A click opens §9.1, standing on the pill.** Both surfaces hand the whole
  job over — the field, the history, the ranking, the autofill and the list are all the Command Bar's —
  and the bar opens *on the pill that handed it over*: same line, same corner, a little wider, with the
  glass growing downwards to hold the list. The click and `⌘L` both open it on the current URL
  (`.editCurrentURL`), and the pill is hidden for the duration, because the bar's own input row is
  showing what the pill was showing.
  - The sidebar's pill has handed off since there was nowhere in a 250 pt column to put a list of
    completions. §3.2b's used to edit in place with §3.4's search phrases under it, which was a second
    and much thinner answer to a question §9.1 answers completely: it knew nothing of open tabs,
    history or commands, had no autofill, and made the page bar the one place in Luna where typing an
    address got you a different set of suggestions. It is gone, and so is editing in place.
  - **The bar is wider than the pill it grew from** — a `chromeGapWide` at each end, and never less
    than `commandBarMinWidth` (360). A result row spends about 140 pt on its icon, its insets and
    §21.2's Profile badge whatever is left over, so a bar exactly as wide as a 244 pt sidebar pill was
    a column of `OpenAI | Rese…`. It keeps the pill's centre line where the window's edge allows and is
    clamped inside it where it does not, which in the column means leading-aligned with the pill and
    overhanging the page — which is what a panel floating over a page is entitled to do.
  - **What opens is the height, and only the height.** The input row is already on the line the address
    was on and the extra width is there on the first frame; the glass grows from the pill's height to
    the bar's on §6's `commandBarIn`. Two earlier versions were worse: masking the body put an
    offscreen pass around a live glass panel over a live web page, and fading `alphaValue` on the panel
    — which covers the whole window — put every pixel of the page showing through it into a
    transparency layer for the length of the animation. Both stuttered.
  - **The bar is drawn before it opens, at the pill's size** (M1), and there is no fade left in the
    anchored case at all. A Command Bar's first frame costs about 65 ms — a fresh glass backdrop over a
    live page, eight rows of text, and a field taking the window's first responder with it, measured —
    and wherever that lands, four frames are dropped. So it lands on a bar the size of a pill, in the
    pill's place, in the same commit that hides the pill: what the user sees is the address bar they
    clicked becoming a field. The reveal then has nothing left to build, and the spring is a height.
  - **And it closes the way it opened.** The anchored bar's glass runs back down to the pill's height
    on the same `commandBarIn`, and the pill is unhidden at the end of that rather than the start — a
    frame earlier and the address is on screen twice on the same 34 pt, which is the whole thing
    hiding it was for. The floating bar, which grew out of nothing, shrinks to 0.96 and fades the way
    it arrived. Before this the bar was `removeFromSuperview()`: there, and then not. On the floating
    panel that reads as a window being shut rather than a summoned thing going away; on the anchored
    one it is worse, because what that bar is saying is "I am the pill you clicked, opened up" — and a
    bar that vanishes to reveal the pill underneath was never the pill at all. The way out has to make
    the same claim the way in made, or it withdraws it. Two things go with it: the bar stops
    hit-testing on the first closing frame, since it covers the window and the pill it is folding into
    is underneath it; and a bar that never opened — one still standing at the pill's height waiting for
    the store — closes at once, because folding a height onto itself is 0.18 s of nothing.
  - **And it waits for the store before it opens.** The opening query's history lands about 9 ms after
    that first composite, and opening without it meant the morph grew around one list and settled on
    another — rows re-ranking under the pointer a quarter-second after the click, which is what Martin
    saw twice. The bar holds at the pill's size until the query lands, the user types, or 100 ms have
    passed, whichever comes first. On a warm store the deadline never fires.
- **`⌘L` belongs to whichever address bar is on screen**, and all three now answer it the same way:
  §3.2's pill, §3.2b's and §4's each hand the address to §9.1 standing on themselves. The claim is
  chained rather than assigned — each layout answers only for itself and passes the command on — and
  the page bar and the column are asked last, because they are the two that can be hidden by a setting
  rather than by a layout. Before this, `⌘L` in the sidebar layout did **nothing at all**: the top
  bar's claim was the whole chain, it answered "not my layout", and the fallback that would have opened
  §9.1 was never reached, because the closure it tests for was not nil.
- **The corner is re-cut on every layout pass.** `cornerRadius` is half the pill's height and
  `updateLayer` is where it lands, and nothing marks a view for display merely because it was resized —
  so the radius was whatever the height happened to be the last time something else asked for a redraw.
  In the sidebar that was a pass during the column's first layout, at a fraction of the final height,
  and the pill stayed a visibly rounded *rectangle* for the rest of the session.
- **The sliders glyph is drawn, not an SF Symbol.** The family ships `slider.horizontal.3` (three bars)
  and `slider.horizontal.2.square` (two, in a box); the bare pair the reference shows exists under no
  name — checked against all 9,524 in `CoreGlyphs.bundle`. `SiteMenuGlyph` draws it as a template image
  with real holes punched in the knobs, so it takes its colour from `contentTintColor` and this stays
  the one glyph in Luna that is drawn rather than named.
- **It is 13 pt, not `glyphSize`'s 16.** 16 is the size of a glyph that is its own button — the three
  §3.1 circles, the §3.5 bar — and this one is not: it sits inside a control that is already a landmark,
  beside text set at 13. At 16 it was the loudest mark in a pill whose whole job is to be quiet.
- **It takes §3.4's close-button chip on hover**, out of the same two tokens: an 18 pt `rowTrailingChip`
  hit target with the glyph centred in it, drawn only while the pointer is on the glyph itself. In the
  pill the chip is **a capsule, not the row's rounded square**, for hover and press alike
  (`RowGlyphView.isRound`): the pill is a capsule, and a square chip in its round end was a second shape
  against its edge. The chip stands as far in from the pill's end as from its top and bottom, so its
  round end is concentric with the pill's, which makes it a few points wider than tall (24 × 21 in the
  column, 26 × 22 on the page bar); a circle there was a second curve inside the pill's. The
  pill's own glass says the *pill* is live; the chip says the glyph is a button rather than a badge
  printed on one. `pillGlyphInset` is measured to the mark the eye sees, so the chip is placed by
  centring it on where the glyph would have been rather than being inset itself — insetting the chip
  would shift the glyph 2.5 pt inwards the moment it gained a background it only shows on hover.
- Two further icon slots are **reserved and sized** to the left of the sliders glyph but render nothing.
  AI and extension actions live in the top-bar action capsule, not here.
- **A leading mark says what a *query* is** — in §9.1's field, not here. A **magnifier** while what is
  typed reads as a search, the site's **favicon** when it reads as an address Luna already has a mark
  for, and a **globe** when it reads as an address and no mark has arrived. It answers while you type, before
  Return decides anything: the same string can be either, and which one it is is a rule rather than
  something the user should have to hold in their head — `apple.com` is a place, `apple news` is a
  question, and the mark is the pill saying which it read. It asks `CommandBarURL.direct`, exactly as
  the commit path does, so a pill showing a globe cannot then run a search. Luna's own pages are a
  search, not a globe: `luna://` is a scheme the bar accepts, and a globe over a page that is nowhere
  on the web is the one answer here that is untrue. Sized `faviconSize` rather than `pillGlyphSize`,
  because it is §3.4's favicon slot in a pill — a slot that shows a site's own mark most of the time
  is a favicon box that sometimes draws a symbol.
  > **It sits in §9.1's result rows' own icon column**, so the query sits above the rows' titles and
  > the bar reads as one column with the list it filters. That is a change from "flush with the rows":
  > flush with their *icons* is what it was, and the query was a favicon's width to the left of
  > everything it was finding.
  > **It was tried in the address bar and taken back out** — twice, on both pills and in both of
  > §3.2b's forms. See §3.2's "No leading mark": the glyph answers a question being typed, and an
  > address bar showing a page you are already on is not asking one.
- Click or `⌘L` → expands to the full URL, selected, in edit mode. `Esc` reverts.
- **Dormant at rest.** The pill is a bordered plate on the sidebar's plane until it is hovered or opened
  for editing, and it takes its glass then. Constant glass made it the brightest thing in the column — a
  second lit surface directly under three lit circles, pulling the eye to an address the user already
  knows. **No accent ring while editing**: the material is what says the pill is live.
- **It does not take the page's colour.** See §2: the wash is withdrawn, and the pill is the same
  `Surface.well` on every site.

#### 3.2a Site settings
The sliders glyph opens a **pop-out** (`SiteSettingsPanel`), the shape History and Downloads already
have: glass standing `historyPopoutGap` off the thing that was pressed, a hairline between bands, §3.4's
row pitch and one pill that follows the pointer. It is the same pop-out from every place the glyph is —
the sidebar's pill, the page bar's, and §4's selected tab — so there is one design for it in the app.

It was an `NSMenu`. A menu cannot hold a switch, so every per-site answer was a checkmark you could not
see until you opened it, and it was the one glyph in the chrome that dropped a system menu where the
others stand a pop-out on their button.

Three bands, top to bottom:

| Row | Scope | Wired to |
|---|---|---|
| **Header:** Connection is Secure / Not Secure | page | scheme plus `WKWebView.hasOnlySecureContent`; a page that is not http(s) shows its host |
| Block Ads & Trackers — switch | **per site** | `ContentBlocker.isDisabled(forHost:)` / `setDisabled(_:forHost:)` |
| Automatic Picture-in-Picture — switch | **per site**, default on | `SitePermissions` → `TabController.enterAutomaticPictureInPicture` |
| Local Network — switch | **per site**, default off | `SitePermissions` → a `WKContentRuleList` that refuses private-network loads |
| Camera, Microphone, Location, Clipboard — switches | **per site, per Space**; shown only once the site has been answered | `SitePermissions`; the camera's toast asks first (§17.8, and §18.8 for a page reading the clipboard) |
| User Agent — popup: Default · Luna · Safari · Chrome · Custom | **per site**, every Space; Default follows Settings ▸ Advanced | `SitePermissions.userAgentMode` → `WKWebView.customUserAgent`, set in `decidePolicyFor` so the page's own request carries it; choosing reloads. The one control row in the switches' band (`SiteSettingsContent.toggleControls`), Settings' bare `NSPopUpButton` |
| "12 blocked on this page" — a band of one row, only when blocking is on here and caught something | page, reset by each new page | `ContentBlocker.blockedCount(tab:)`, §17.4's heuristic. Choosing it puts the sites up in the same pop-out (`blockedHosts(tab:)`), most often blocked first, eight at most and a row for the rest. Nothing on the address pill |
| Share… | page | `NSSharingServicePicker.show(relativeTo:of:preferredEdge:)`, from the sliders glyph |
| Copy Link | page | `NSPasteboard` — URL **and** string, so a plain text field gets the address |
| Clear Website Data | **per site**, in the tab's Space | every type in `WKWebsiteDataStore.allWebsiteDataTypes()` (cookies, storage, caches, service workers) for the records of this site's registrable domain; reloads the page and says so in a toast. One action, replacing Clear Cache and Clear Cookies (#108). Tracking prevention is WebKit's own and always on; the pop-out does not say so |
| More Settings… | app | opens Settings ▸ Privacy & Passwords, where blocking, its exceptions and site data are (was Advanced, which became a group on General) |

- **It stands centred across its glyph**, not hung from the glyph's leading edge, and is kept inside
  the window like every pop-out (`PopoutPanelView.centresOnAnchor`). Hung from the edge, a panel from a
  glyph at a tab's trailing end read as belonging to whatever was to the right of it.
- **A switch keeps the pop-out up; an action closes it.** The next question after one per-site answer
  is usually the one beside it. An action is done with the pop-out the way a menu item is, and it runs
  after the pop-out has started to fold, so a share sheet or the Settings window does not open under it.
- **A click anywhere on a switch row moves the switch**, not only a click on the switch. Return and
  Space do the same for the row the pill is on; ↑ and ↓ move the pill.
- **The switches are the Mac's own** (`SystemSwitch`, an `NSSwitch`), which on macOS 26 is the Liquid
  Glass switch — the same one Settings uses. It is 54 × 24 whatever it is asked, and the row is built
  around that: inset from the pill's trailing end by what centres it top to bottom.
- **Green means secure.** `Accent.secure` for the padlock in both themes; the words take the same green
  only in dark, where it measures 7.3:1 — 1.9:1 in light is not text, so there the words stay
  `Text.primary` (`Accent.secureText`).
- **Measured off the reference:** the rows' glyphs stand 1/16 of the panel's width in and their titles
  3/16, which at `rowFaviconInset`'s 17.5 makes the panel 280 wide. Its height is its rows.
- **A page that is not a site keeps its actions (2026-09-30).** `luna:new-tab`, `about:blank` and a file
  on this Mac have no host and so no switches, and the pop-out was its heading alone, "No site settings
  for this page". That is a 52 pt strip of glass, and `NSGlassEffectView` draws small glass thinner and
  lighter: measured at this width, 161 → 134 brightness over one background from 44 to 107 pt tall and
  134 from there up — the difference that was plain beside the Extensions pop-out. It now keeps what
  needs no site: Show Reader and Hide Something… where they work, Share… and Copy Link for a file, and
  More Settings…, which with the heading is 107 pt.

- **Per-site is the whole point.** "Block ads" as a global preference is a decision made once and then
  fought with on the four sites it breaks. These answers are taken about *this* site, where the problem
  was noticed, and they are the only place those answers can be given — SETTINGS-SPEC §3.3 has given up
  its copy of the exemption list rather than keep a second one a window away.
- **A switch that is on means the thing is on for this site**, not that an exemption is: Block Ads &
  Trackers is on when blocking is running here.
- **Automatic Picture-In-Picture is JavaScript because WebKit gives no other door.** `WKWebView` can
  *close* every media presentation and there is no matching call to open one; `webkitSetPresentationMode`
  is what Safari's own automatic PiP drives. The video must be playing, unmuted and at least 320 px wide
  — a muted background autoplay banner popping out over the screen is the feature at its worst. Coming
  back to the tab always puts the video back in the page, permission or not.
  > **None of it works unless WebKit's PiP is on**, and in a third-party `WKWebView` it is off: every
  > video reports it cannot float. `WebViewFactory` turns it on under D10's PiP exception (`docs/DECISIONS.md`).
  > View ▸ Picture in Picture (⇧⌘P) floats the page's video by hand through the same door, muted or
  > paused videos included, with no site permission — that switch is about the automatic path.
  > Both reach a video in an embedded player: each subframe with a video reports itself, and the
  > scripts run there too (`callAsyncJavaScript` with the frame), in a world the page cannot see.
  > The floating window's "back to tab" selects the tab the video came from — in a window already
  > showing it, else the front window, moved to the tab's Space — and brings Luna forward. It is
  > read as the video leaving Picture in Picture still playing; the window's close button pauses it.
- **Mute All Tabs / Unmute All Tabs** (View menu and the Command Bar) mute every awake tab in every
  window, private ones too, or let every muted one speak; a cold tab wakes unmuted, as a mute does
  not survive a relaunch either. A toast says which.
- **The play/pause keys and Now Playing are WebKit's**: the last page to play audibly registers with
  the system for Luna, and a key press goes to that page's process. Luna keeps that page there to
  answer — the tab that last played is not hibernated, paused or not, short of critical memory
  pressure — and every web view is created throttled rather than suspended in the background
  (`WebViewFactory`), because a suspended page had nothing to answer the key with (measured
  2026-10-01: a paused page out of the window stopped running ~25 s after the pause).
- **Local Network is a content rule list, and a page served *from* the local network is exempt.** macOS
  asks an app once whether it may reach the LAN; a browser has to ask per site, and WebKit exposes no
  per-origin hook. What a rule list does well is refuse the loads: a page that has not been given the
  permission cannot fetch `192.168.1.1`, `printer.local` or `localhost`. `unless-top-url` carries the
  same patterns as the trigger, so `localhost:3000` may load its own assets and reach the rest of the
  LAN without being asked — the difference between a permission and a firewall.
  > **No `|` anywhere in those patterns.** WebKit's URL-filter engine takes a documented subset of
  > regular expressions and it is smaller than it looks: `Disjunctions are not supported yet` is what
  > `([:/]|$)` came back with. Alternation is spelled out as separate patterns, `172.16–172.31` is three
  > character classes, and `\d` is not available either. A test hands the JSON to WebKit, because the
  > compile is a fire-and-forget `Task` and a refused pattern fails completely silently.
- **`SiteMenu.Glyph` names every symbol the pop-out draws in one place, and a test walks it**: a misspelt
  SF Symbol is not an error, it is a row drawn without its glyph.
- **Share is Luna's own item, not `standardShareMenuItem`.** The system's item draws a share glyph that
  nothing on the item controls: `image` is nil before the menu opens and still nil after `menu.update()`
  — probed — and AppKit draws one anyway, a size under this menu's glyphs and in the column they stand
  in. Dressed like every other row it came out as two share marks side by side, with the word pushed a
  glyph's width past every other word; left undressed it is AppKit's smaller mark and a title 4 pt short
  of the column. An ordinary item showing the same picker from the same glyph has one mark, in the
  column, and gives up nothing but AppKit assembling the row. Still not a submenu: the reference's
  chevron is `sharingServices(forItems:)`, deprecated since macOS 13 with Apple's own note pointing at
  the picker.
- **§4's Reload row is dressed by the same helper.** That layout has no reload button, so its copy of
  this menu grows a row at the top — the only item here that one layout adds, and the one that would
  otherwise be the single glyph-less line in a menu of glyphs.
- **A disabled caption needs no quieter ink.** AppKit dims the whole item, attached glyph included;
  applying secondary ink on top of that reads as faded rather than quiet. Measured, both ways.

##### 3.2a.i Reading — the Aa pop-out (TODO §18.3, §18.9)

How a reading page is set. Same `SiteSettingsPanel`, row for row, so everything above about the
panel's material, 280 pt width, 52 pt header, 38 pt rows, 17.5 pt glyph column and 45.5 pt title
inset holds here; `Luna/UI/Popout/ReadingMenu.swift` supplies the content.

- **The glyph.** `textformat.size`, a `RowGlyphView` on the URL pill between the address and reload
  (sliders < address < Aa < reload, measured by minX). It shows only where its settings change the
  page: on a Markdown document and with Reader on (`URLPillView.showsReading(for:)`). It used to show
  on any page Reader would find an article on too (`TabController.probeForArticle`), and an Aa on an
  ordinary site whose font and page it cannot change read as broken (2026-09-30). Reader on such a
  page is ⇧⌘R and site settings' Show Reader; the article probe still decides whether those offer it.
- **Rows.** Markdown: View (Read · Source, plus Edit for a local UTF-8 file), then Font, Text Size,
  Width, Page; Outline and Wrap Long Lines switches; Show in Finder / Open With… for a local file, Save
  to Downloads / Copy Markdown for a web one. Reader on: the four style rows only. Article page with
  Reader off: the four style rows and Show Reader, so the choice is made before the page changes.
- **Font** labels are set in their own face (serif, system, mono). **Text Size** is A− · size · A+,
  clamped 14…28. **Page** is `SpaceSwatchChip`s — Match (Paper running into Night), Paper, Sepia,
  Night — answering with their ring, per §6.
- **Width segments are pictures**, `rectangle.portrait` · `square` · `rectangle`, not words:
  "Narrow · Medium · Wide" measured about 211 pt against about 180 pt of room beside the row title.
  The words stay as each segment's accessibility label.
- **Mutual close.** Opening this pop-out dismisses site settings, and site settings dismiss this; both
  stand on the same pill and only one is ever up.
- **Every control writes `ReadingPreferences` at once** and restyles the tab; other reading tabs and
  other Macs (through `SyncedDefaults`) follow the stored defaults.
- **Edit.** Switching views never reloads — every rendering is in the document. Typing updates the
  preview and marks the tab edited; it autosaves 1 s after the last keystroke, on leaving Edit, and on
  close, quit or navigate. ⌘S saves in Edit, whatever the sidebar toggle is bound to, and keeps its
  usual meaning outside Edit. ⌘Z / ⇧⌘Z walk the editor's own undo list, which survives an autosave, a
  ⌘S and a Read↔Edit round trip, and never reach the session's list (a hidden element, a closed tab).
  CRLF line endings are kept; a change on disk is detected and never overwritten.

#### 3.2b Page bar — the pill and §3.1's three circles, on a bar over the page
`Settings ▸ Appearance ▸ Search bar` (SETTINGS-SPEC §3.2) moves the pill out of the sidebar and onto a
bar across the top of the content pane, taking the sidebar toggle and the back/forward cluster with it —
and reload, which moves *inside* the capsule where there is 420 pt to hold it. The sidebar
keeps its tabs, its Essentials and its bottom bar — and its top 52 pt, because that row is what keeps
the traffic lights' corner clear; with its buttons gone it shrinks to `sidebarHeadlessRow` and the
column closes up over the pill's own 34 pt.

| | |
|---|---|
| band | `pageBar` (52) |
| controls | toggle · back(·forward), on the traffic lights' centre line |
| pill | `pageBarPillWidth` (420) wide, `sidebarCircle` tall, `.glass` |
| glyphs | site settings **leading**, reload **trailing**, both inside the capsule; address centred between them |
| extensions | the button and its pins in **one** cylinder in the trailing corner, growing leftwards a button per pin |

> **One state since 2026-09-30.** The bar used to collapse to a 30 pt strip of site colour with a bare
> 22 pt capsule once the page scrolled, and open again on the way back up. The change lagged on every
> turn of direction, so it was taken out with everything that served it (`PageBarScroll`,
> `pageBarCollapsed`, the `.bare` pill surface). The bar stays open however far the page scrolls.

- **The bar is a plane in the page's own colour**, from `TabState.pageBackground` — WebKit's
  `underPageBackgroundColor`, which is the colour the document is actually painted on. Not
  `themeColor`: that is a decoration a site may offer and most do not, while this is measured from the
  document and is always there. **Observed, never read back.** `publishState` used to hand WebKit the
  site's `theme-color` and read the property in the same statement, and nil hands the question *back*
  to WebKit, which answers it off the next paint — so the read returned the document that had just
  gone away, and nothing re-read it afterwards. Measured on two documents, `#0a0a14` then `#3a0a0a`:
  `didFinish` for the second reported the first's `10,10,20`, and Back to the first reported
  `58,10,10`. It has its own KVO now, and the only two writes are the `themeColor` observation and
  `resetPerDocumentState`'s clear — a pinned colour belongs to the document that offered it. A side
  effect worth having: a site that repaints itself (its own dark-mode toggle) changes no URL, no title
  and no loading flag, and the bar follows it now where before nothing carried the news out.
- **And the plane follows the page down.** `pageBackground` is one answer for a whole document, so a
  bar wearing it stayed white all the way down a site whose second section is black — the plane stopped
  being the page's top edge the moment the page moved. What is under the bar is a question only the page
  can answer, so the scroll script answers it too: three points across the top of the viewport, each
  taking everything painted at that pixel — `elementsFromPoint`, front to back — and stopping at the
  first opaque background. **Down the z-order, not up the DOM**: an ancestor walk was tried and is
  wrong in the ordinary case, because a site with a sticky transparent header over a dark section
  answers *white* — the header is what is under the point, its ancestors are the body, and the dark
  section is a sibling painted behind it. Measured on `getroosta.app`: the ancestor walk said
  `255,255,255` where the stack says `12,12,13`. The three have to **agree** — the bar is one colour
  across the whole pane, so a top edge that is two colours has no right answer, and the sample says
  nothing rather than picking one. Nothing means the document's own
  background, which is what a centred card on a tinted page wanted anyway. **Layers that are not
  opaque are mixed over the first opaque one behind them**, the way the screen mixes them: a
  translucent colour, and a gradient running straight down or up, read where the sample line crosses
  its box; an element's own `opacity` scales its layers too. Netflix is why (2026-09-30): its header is
  a black shadow, `linear-gradient(rgba(0,0,0,.8), transparent)` 80 pt tall, over a body at
  `20,20,20`, and stepping over the shadow gave a dark-grey bar over a header the screen shows near
  black. Mixed, the sample reads `5,5,5`. Any other background **image** — a photo, a gradient at an
  angle, a radial one — cannot be read off one line, so the walk **steps over it** and keeps going
  down the stack. It used to end the sample there, and that is the "the bar goes white over a black
  page" bug: `getroosta.app` lays a hard-edged `linear-gradient` (`div.horizon`) over `footer.night`,
  so from roughly 6500 pt down every sample came back empty and the bar fell to the document's white.
  That gradient is now read as well, so the bar is white over its white part and dark below the
  edge — measured against the screen in a real `WKWebView`, where stepping over it had been answering
  dark over white at six points in a hundred. **Behind a JPEG or a video nothing is mixed**, since
  neither can be see-through: Netflix's signed-out page lays a red glow behind its hero photo, and
  mixed in, the bar went red over a dark photo. Any other picture may be see-through —
  `getroosta.app`'s footer is a full-width `.webp` over the horizon — so it hides nothing.
  **A page that cannot be hit keeps the last colour.** Netflix switches hit testing off while it
  scrolls and for a moment after, so `elementsFromPoint` finds only `<html>`: 1331 of 1496 samples in
  one measured scroll answered the document's grey under its black header. A `<body>` that covers the
  point but is not in the stack is that state; the sample keeps what it had and asks again every
  250 ms, for up to 5 s, until the page can be hit.
  **A page still being built is asked again.** Document end is before most sites have painted their
  header, so a single sample there left the bar in the unstyled page's colour until the first scroll.
  The script asks again at `load`, 0.25, 1 and 2.5 s after document end and after `load`, and whenever
  the document's size changes, at most every 0.3 s.
  The change crosses on
  `Motion.themeWash`, the same 0.25 s a navigation changes it on. The hit tests are the cost, so the
  sample is skipped for moves under 4 pt and re-taken on a resize — the viewport's top edge moves
  without a scroll when the bar itself changes height.
- **A page coming back out of the cache says so itself.** Back and Forward are served from WebKit's
  page cache, which restores a document **without re-running user scripts** — so nothing posted,
  `resetPerDocumentState` had already cleared the colour, and the bar went on wearing the page that
  had just been left until the next scroll. The listeners survive the restore, so the script also
  listens for `pageshow`, drops the 4 pt cache and asks again. Measured: from a page at `#3a0a0a`
  back to one at `#0a0a14`, the bar stayed red until the page was scrolled.
- **It had to be a plane, and the reason is measured.** Floating controls over the page were tried
  first. No material in Luna can react to a page — `NSGlassEffectView` composites what is behind the
  *window*, and `NSVisualEffectView` will not sample a `WKWebView`'s out-of-process layer (§2,
  `Glass.peekPlane`) — so over a white site the glass showed a light desktop and three white circles
  disappeared into a white page. A plane taken from the page reads as the site's own top edge and, more
  to the point, is a *known* surface for the controls to stand on.
- **The bar wears the appearance its plane calls for.** Everything drawn on it resolves from an
  `NSAppearance`, so `NSColor.wantsLightInk(in:)` picks one for the whole subtree and the domain, the
  glyph ink and the glass fallbacks all follow. A dark app over a white site gets dark glyphs on the
  bar and light ones everywhere else: the bar is the one surface in Luna whose background is not
  Luna's.
- **The page runs under the bar, and WebKit is told how much of it is covered.** The web view fills
  the pane and `obscuredContentInsets` (macOS 26) shrinks its viewport to start below the band, so
  the document's top edge is never hidden and nothing is laid on top of it. The page used to start
  below the band as a frame instead, and animating that frame resized the page a frame at a time: it
  redrew late and bobbed, and the pane's grey showed between the bar and a page that had not caught up
  (2026-09-24). A change of inset still moves the content by the difference, so the page is scrolled by
  the same amount in the same turn and stays still — except at the top of a document, where the bar
  pushing the page down is the page making room. Anything that places itself from page coordinates adds the
  covered height back: the password picker does.
- **Behind a peek, the bar ignores the lights.** With the sidebar hidden off the leading edge, the
  lights only show on §7.2's peek, and then they stand on the sidebar that has slid out over the bar,
  not beside the bar's buttons. The bar used to clear them anyway, so the toggle and history cluster
  stepped 78 pt right under the sidebar every time it came out and back when it went
  (`PageChromeBarPeekTests`). A trailing sidebar peeks on the far side and leaves the lights over the
  page, so there they are still cleared. The manager marks every `TrafficLightNeighbour` for layout
  when the lights are shown or hidden as well as when they move: in fullscreen the strip moves and
  the lights do not, so a peek's lights leaving at the end of its fade used to tell nobody.
- **The bar hears about the traffic lights itself.** Its controls are laid out *against* the lights, and
  macOS takes them out of the window on the way into fullscreen and hands them back on the way out —
  without resizing anything, so nothing marks the bar dirty and it keeps a placement measured against
  lights that have moved. In fullscreen that put the buttons a light's width off wherever the pane is
  the whole window and the pill off the centre line. §3.1's control row has the same dependency and is fixed by
  `BrowserWindowController.relayoutChrome` — but that pass walks the **chrome host's** subviews and this
  bar is not one of them: it is an overlay on the content card, so it observes
  `didEnter`/`didExitFullScreen` itself (`PageBarLights.swift`), twice per edge, because AppKit restores
  the buttons after posting. **The general rule is in §21 / item 8: fullscreen keeps the same views, so
  a chrome fix reads as already applying there — and the things it moves out from under them are the
  material and the lights.**
- **The colour under the bar comes from the page itself.** `WKWebView` publishes no scroll position on macOS — no
  `scrollView`, no KVO-able offset — so a passive, frame-coalesced listener posts `window.scrollY`
  through `TabController.scrollMessageName`. It is main-frame only: an ad iframe scrolling itself is
  not the page moving.
- **Only the band takes clicks.** `PageChromeBar.hitTest` gives everything outside the band back to
  the page, so a link there stays clickable.

##### 3.2b.i Suggestions under the pill — **removed 2026-09-20**
Typing in the pill used to drop §3.4's search completions below it on `.popover` material, the same
width as the pill and lining up with it rather than with the bar.

It is gone, with the in-place editing it belonged to. Both address pills now hand the whole job to §9.1,
which grows out of the pill (§3.2) — so the completions under a page bar's address are the same ranked
list of tabs, history, commands and suggestions that `⌘T` shows, drawn by the same rows, instead of a
second and thinner list that knew only about search phrases. Two things the list got right were worth
keeping and are now §9.1's problem alone: one moving `.control` glass pill for the selection rather than
a fill per row, and a row geometry taken from `CommandBarResultRow` rather than from §3.4's tab rows,
whose insets are derived from a tab pill's height.

### 3.2c Load line — a 2 pt line on the bottom of the address bar, wherever the address bar is
Transcribed from the reference Martin sent, measured at that capture's 2x: a **2 pt** accent line lying
**on the inside of the pill's bottom edge**, running the capsule's whole width from the leading end,
with **both ends cut by the capsule itself**.

**It is the pill filling up, not a rule drawn inside one.** A line held clear of the bottom edge, with
its own rounded caps, is a second object floating in the capsule; a line lying on the edge and ending
where the corner takes it away is the bottom of the capsule turning blue. The reference measures the
second, to the pixel: the blue run ends exactly where the capsule's bottom stroke begins, and its
leading end is the corner's curve rather than a cap. (The first draft of this section had it 4 pt up
and 12 pt in from each end; Martin sent the reference back.)

| | Value | Why |
|---|---|---|
| thickness | `loadLineHeight` = 2 | measured (4 px at 2x); the thickness §7 already wrote down for a progress line |
| above the bottom edge | `loadLineFloor` = `hairline` = 1 | the pill's own border, and nothing more: the line lies on the inside of the well. `hairline` rather than 0 so the geometry does not move when §3.2's pill swaps between its bordered plate and glass |
| run | the pill's full width | so a finished load reaches the end of the address bar rather than stopping a text inset short |
| ends | the capsule, as a mask | `LoadProgressLine.capsule(inPill:cornerRadius:)` — the well's shape, in the line's own coordinates, so the strip is cut by the corner instead of being held clear of it |
| colour | `Accent.tint` | §1 allows the accent as **fill**, which is all this is — never text, never a border |

**One line, three pills.** §3.2's in the column, §3.2b's on the page and §4's active tab all place it
through `LoadProgressLine.place(inPill:cornerRadius:)`, because a line lying on the edge of one surface
and floating inside another is two lines. §3.2b's collapsed capsule keeps it: the bar is 22 pt of the
page's own colour with a domain in it, and the line is the only thing left that can say the page is
still arriving. A consequence worth naming: below roughly 4 % the fill is still inside the corner's
curve and nothing shows, which is the reference's own behaviour — the line emerges from the corner.

**With no address bar on screen, the window's top edge takes it.** That is the sidebar layout with the
sidebar hidden (`⌘S`) and the search bar still in the column — the pill is parked off screen — and page
fullscreen, which takes the chrome with it. `ChromeState.loadProgressHost(searchBarOnPage:)` is the
whole rule, pure and tested the way `cardInsets` is; the window controller only ever asks whether the
answer is `.windowTop`. The fallback line is fed **whether or not it is the host**, so `⌘S` half way
through a load moves a line that is already at the right fraction rather than one starting again from
nothing. It is added above the chrome, because §3.8's peek slides a sidebar over that exact corner.

**Three rules, and all three are about not drawing.** They are what separates a progress bar from
decoration:
1. **A load under `reloadSkipThreshold` (0.15 s) plays nothing.** §7 wrote that rule for the bloom and it
   is the same rule here — a cached reload is over before a bar could say anything true about it, and a
   line flashing on every back-navigation is noise on the most common navigation there is. The reveal is
   *armed* rather than shown, and a load that finishes first cancels it.
2. **It never retreats.** `estimatedProgress` falls when a load commits a new document; a redirect two
   thirds of the way through a page is not the page getting further away.
3. **It finishes before it leaves.** The fill runs to full on `loadLineAdvance` and only then fades on
   `loadLineFade`, so the last thing seen is a full line and not a bar that vanished at four fifths.

A tab switch is not progress: the line carries the tab's id and starts over when it changes, because §4's
pill is literally the same view across a switch. Reduce Motion needs no special path — every step goes
through `Tokens.Motion`, which degrades each to an instant change (§21.2). It is decorative to
VoiceOver: loading is announced by §3.4's rows and by the reload glyph becoming a stop, not by 2 pt of
ink.

### 3.3 Essentials grid — reshapes around how many tiles are in it
- Tiles 128 × 42, radius 12. **The sides are an alignment; the top, the bottom and the gutter are
  gaps, and they are not the same number.** The grid is inset `rowInset` (8) from the sidebar's leading
  and trailing edges, because the tiles have to agree with the URL pill above and the row pills below.
  Its gutter between two tiles side by side is **5**; the gap between one row of tiles and the next, and
  the margin above the first row and below the last, are both **6**. A full row-inset between two tiles
  read as two separate controls that happened to be side by side, and the same number above them pushed
  the block a visible step away from the pill it belongs under. Across and down are different distances
  even at the same length — a horizontal neighbour is a hand's width away, a vertical one is directly
  underneath — so they are separate numbers. **Tile width flexes:** the grid must survive the
  160–420 pt resize range.
- **Two across was a fixed number, and a fixed number is wrong at both ends.** One pinned tab sat in a
  half-width tile with a hole beside it; eight made four rows of the narrowest column on screen. The
  shape is derived instead — `EssentialsGridView.shape(for:)`, static and pure for the same reason
  `ChromeState.cardInsets` is: **as few rows as will hold them, then as evenly as they divide.** Four
  across is the ceiling, so `rows = ⌈n/4⌉` and `columns = ⌈n/rows⌉`. That gives 1, 2, 3 and 4 across in
  one row, then 3 + 2 for five, 3 + 3 for six, 4 + 3 for seven and 4 + 4 for eight. Five spreads to 3
  and not 4 because the columns come from the row count, which is what makes it read as 3 + 2 rather
  than as 4 + 1. A short last row is **left-aligned** — the grid fills in reading order, and a centred
  orphan breaks the column the tiles above it stand in. The tiles change width to fill the row; height,
  radius, gutter and icon stay the tokens they were.
- **The shape counts the slot a live drag is holding open**, so carrying a fifth tile up reshapes the
  grid to 3 + 2 while the lift is still in the air rather than after the drop.
- **A live drag holds a slot open.** `dropIndex` is the slot §6.6's lift is over: the tiles step round
  it, the grid grows by a row when it needs to, and the outline is drawn there rather than only in an
  empty grid. The tile being carried is taken *out* of the grid (`draggedID`) for the length of the
  gesture, so the slot index under the pointer is already the index the tab lands at.
- **A tile moves on the same gesture a row does, and stays a tile up here.** Picking one up lifts it as
  a tile, and it is the one place in the sidebar where a lift moves sideways: two columns are two
  positions, and which one you are over is a question only the pointer's `x` can answer. **It is not
  snapped to a slot while it is in the air** — jumping between two positions as the pointer crosses the
  gutter reads as the tile being taken off you and put somewhere. It goes where the hand goes, bounded by
  the grid, while the grid's own outline says where it will land; letting go is the movement that puts
  it there, and the tile it is standing in for stays hidden until the lift has come to rest on top of
  it.
  > **The move is committed before anything is revealed, and the revealed tile is placed first.** The
  > row and the tile the lift stands in for are hidden, not gone, and they are hidden where the tab came
  > *from* — so putting them back before the model has moved shows the tab in the place it just left.
  > A hidden tile is also not laid out, so it still carries the frame it had when it was picked up, and
  > the pass that reveals it is an animated one: it reappeared at its old slot and slid to the new one
  > under the lift that had just settled there. Commit, place, then reveal.

- **Pinning the tab you are looking at keeps its page.** Pinning drops a tab's web view to save a
  WebContent process (§19.2), which is right for a tab you are filing away and wrong for the one on
  screen: the pane went blank under the pointer, mid-gesture, and the site you had just dragged up there
  had to be re-loaded by clicking the tile you had only just made. The current tab keeps its page; the
  live-tab budget reclaims it on the way out like any other. Carried down
  into the list it becomes a row — the tab is unpinned and behaves like any other — and carried back up
  it becomes a tile again. Dropping one on a slot it already occupies is a reorder inside the Essentials
  section; dropping a *row* there is a pin, which also puts the page away (§19.2).
- **A tile remembers the link it was pinned at, and closing it goes back there.** `Tab.pinnedURL`
  (schema `v3`) is set when the tab is pinned and cleared when it is unpinned — the address the user was
  looking at when they decided to keep it, not wherever the site walked afterwards. That is what makes
  the two ways a tile's page goes away different things:
  > **Filed away** — pinning a tab that is not on screen, or §19.2's budget reclaiming a cold one.
  > Nothing was decided about the page; it simply costs a WebContent process to keep. The blob stays, and
  > clicking the tile lands where you left off.
  > **Closed** — `⌘W` on the tile. That *is* a decision, and it is "I am finished with this page". The
  > tile stays, because a tile is a place you keep; the page does not, so `url` returns to `pinnedURL`
  > and `interactionState` is dropped — top of the page, no back/forward history.
  >
  > Both end in the same visible state, which is why they used to be one call and looked right until you
  > closed a tile and clicked it again. Order matters inside the closing one: `discardController` caches
  > the blob it captured onto the row on its way out, so clearing `interactionState` first would put the
  > closed page's history straight back on the tab it had just been taken off. A tile from before `v3`'s
  > backfill has no home and is filed away instead — nil means "no home", and inventing one out of the
  > current address is a worse answer than the behaviour that was already there.
- **Icon only, centred, 16 pt.** No label. Visually distinct from the text rows below (§30.5).
- **Dormant, and glass when it is the tab you are on.** A tile at rest is `Surface.hover` plus a
  hairline; the material arrives when the tile is selected or hovered and leaves with the pointer.
  There is **no accent ring** — glass is Luna's highlight, everywhere, and nothing in the chrome turns
  blue to say "this one".
- **The tile you are on glows, in that site's own colour.** A lit ring just outside the tile's hairline
  (`essentialsGlowRim`, 1.5) with a bloom carrying past it (`essentialsGlowReach`, 7), 5 % of the same
  colour inside the glass, and it **appears with a pop** — opacity and a 1.06 → 1 scale together on
  `essentialGlow`, from the tile's own centre. It **flares out and settles**, it does not grow in:
  rendered at 0.88, 0.94, 1.00 and 1.06 over a real tile, anything under 1 puts the lit ring *inside*
  the tile's hairline with the grey line still outside it, which reads as a second smaller box drawn on
  the tile rather than as light. Reference: `inspiration/pinned-tab-glow-*.png`, at about half their gauge,
  which is what "not too thick" asked for. **On click, never on hover** — hover is already answered by
  the material arriving, and a glow that followed the pointer round the grid would be four answers to
  one question.
  > **The colour comes out of the favicon, not out of `theme-color`.** A pinned tab's page is closed
  > until you click it, so there is no `TabState` to read a theme colour from and the glow would arrive
  > a second after the click that asked for it. `FaviconTint` weights the icon's pixels by **chroma,
  > squared**, which is how X's black-and-white mark with one red notification dot comes out red rather
  > than grey. An icon with no colour in it — or one whose colours cancel — glows in `Text.secondary`
  > instead: the chrome's own ink, white on a dark sidebar and near-black on a light one. Not
  > `Accent.tint`, which would put the system's blue highlight back on the one surface this is about.
  > A dark mark is lifted to a brightness that can emit (floors of 0.55 saturation and 0.70 brightness,
  > ceiling of 0.95 saturation), because a favicon's colour was chosen to be *read* at 16 pt and not to
  > be given off at the edge of a tile.
  > **One glow for the grid, and it lies over the tiles.** Only one tile can be the tab you are on, and
  > `EssentialsGridView`'s header has what a backing view per tile cost the sidebar last time. Over
  > rather than under, because a selected tile carries `NSGlassEffectView` and the material composites
  > what is behind the *window* — under it the 5 % inside the glass simply vanished. Over it, the view
  > answers no hit test at all, or it would swallow every click on the pinned tab you are on.
  > **The light never travels.** It is one view moved between tiles, so the animated pass that a pin,
  > an unpin or a click's reload brings with it slid the glow across the grid from the tile you left to
  > the tile you pressed — the "morph between" Martin rejected. Its frame is set **immediately** in
  > every pass, animated or not, and it is set *before* the appear starts rather than by the layout pass
  > that follows: placed late, the pop played at the tile you came from and the light teleported after
  > it. It goes out where it was and appears where it now is, in one frame.
  > **The ring is layers with a continuous corner, not a stroked `CGPath`.** There is no public API for
  > a squircle's outline, so a path round a §3.3 tile pinches at the corners where the tile does not; a
  > `CALayer` with `cornerCurve` and a border draws the real curve, and the bloom is that border's own
  > shadow rather than a `shadowPath`, so it follows the ring instead of the box.
- **Pinning and unpinning animate.** Tiles are keyed by tab, so one survives a pin, an unpin or a
  reorder and travels to its new slot on §6's `tabInsert` spring; a new tile fades up, a removed one
  fades out where it stood, and the list below slides with the grid's height instead of snapping.
  > **A tile that has just been made does not travel, because it has nowhere to travel from.** It is a
  > fresh view, so its frame is the grid's own origin until something places it, and the pass that
  > places it is the animated one — so a pin ended with the lift coming to rest in the right slot and a
  > second tile then flying up to it out of the foot of the leading edge. It lands in its slot and fades
  > up there; the tiles that were already in the grid still travel, because they have somewhere to come
  > from. Same rule as the hidden tile above, and the same symptom that gave it away.
- **Pinning** (§6.6's other half): right-click a row → *Pin* (§3.4a), or drag it up into the grid. Pinning
  moves the tab into the Essentials section **and puts its page away** — the tile is the tab, so the page
  costs no WebContent process until it is clicked again (§19.2). A pinned tab cannot be closed, only
  unpinned (right-click → *Unpin*, or drag it back down); `⌘W` on one puts the page away and leaves
  the tile.
  > **Putting a page away silences it, explicitly.** Every teardown — this one, §19.2's budget, a
  > closed tab, a deleted Space — went through `TabController.detach`, which unhooked the view and let
  > go of it on the reasoning that a deallocated `WKWebView` closes its page and a closed page makes no
  > sound. That is true of the *last* reference and says nothing about the one before it: WebKit's own
  > async completions, a floating Picture-in-Picture window, element fullscreen and a snapshot in
  > flight each outlive the call by an unbounded amount, and for as long as one does, the page is still
  > playing. Reported as **closing a pinned tab with a video running and still hearing it in the
  > background**, with nothing left on screen to stop it. Audio is the one leak a user can *hear*, so
  > `detach` now suspends all media playback first and whichever reference goes last no longer decides.
  > **A tab dragged across the grid's edge is selected by the drop.** Carrying a tab up into the grid or
  > back down out of it is a decision about *that* tab, taken with it under the hand, and a drop that
  > left the previous page on screen made the tile you had just made look like it belonged to something
  > else. So the drop selects it, and selecting it is also what loads it — unpinning does not wake a page
  > on its own (§19.2). A reorder *within* a section is not that: shuffling the list is housekeeping, and
  > it leaves the selection alone.
  > **Selection is taken before the pin, not after.** `pinTab` puts a cold tile's page away and spares
  > only the tab that is already current, so pinning first would tear the live page down and rebuild it
  > from `interactionState` a moment later — under the pointer, mid-gesture. `pinTab(selecting:)` moves
  > the selection first and the existing "except the page you are looking at" branch does the rest.
  > **This was half-implemented and looked broken.** `pinTab` put the page away and never changed the
  > tab's kind, so the row left the list, no tile appeared, and the command did nothing visible.

#### 3.3a Empty wells — what a Space with nothing pinned shows instead

A Space that has pinned no tabs and made no folders draws two dashed wells where the pinned
things would be: a **block** in §3.3's grid, under the URL pill, with a `pin` glyph over
"Drag a tab here to pin it"; and a **row pill** under it, where §3.4b's first folder will
stand, with a `folder` glyph beside "Drag a folder here to pin it".

- **Each well appears only for the tier it describes.** Pin one tab and the block goes; make
  one folder and the row goes. They are independent — a Space with four tiles and no folders
  draws the row well alone.
- **Each well is drawn as the thing that is missing, not as a notice about it.** The block well
  **is one empty tile** — `essentialsTile`'s height and corner, standing in `slotRect(at: 0)` —
  and the row well is a §3.4 pill. **Inside, both are a §3.4 row**: a `faviconSize` glyph at
  `rowFaviconInset`, the line at `rowTitleInset` in `TypeScale.sidebarRow`, the cross in the
  trailing slot every tab row keeps. So the two wells and every row under them put their glyphs
  on one column and start their words on another.
  > **The glyphs were a folder's `groupIconSize` and the block centred its pair.** That put the
  > two wells' glyphs and the rows' in three different places, and made the biggest thing in an
  > empty grid a 20 pt pin next to a 13 pt line. Centring also defeated itself in a narrow
  > column: the pair was clamped against the cross's slot, which left the line exactly its own
  > width and one rounding short of fitting — "Drag a tab here to pi…" in a box with room.
  > **There is no `TypeScale.sidebarHint`.** It forwarded to `sidebarRow`, and a token whose
  > whole body is another token's name is a way for the two to drift. Before that it was 12 pt
  > semibold — a section label's weight on a sentence, the only bold type in §3.
- **A line longer than its column dissolves; it is never cut with an ellipsis.** Laid out at its
  natural width inside a clipping box carrying `rowTitleFade`, exactly as §3.4 ends an over-long
  title. And it keeps the cross's slot until the cross is in it — §3.4's other rule for a row
  with no trailing glyph — which is 22 pt, and in a narrow column the difference between a
  sentence and most of one.
  > It was two dashed boxes of 12 pt semibold grey, centred, which would have been the only bold
  > type in §3 — a poster about an empty column rather than the column's own voice. Centring the
  > row well also cost it the room: at the default width its line came out as
  > "Drag a folder here to pi…".
  > **The block was 70 pt and stacked, chosen to be taller than a tile so it could not be
  > mistaken for one.** Being mistaken for one is the point. At 70 the grid also dropped 16 pt
  > the moment the first tab was pinned — the column jumping in answer to a drop that had
  > already landed — and `EssentialsGridView.height(forTiles:hinting:)` now returns the
  > one-tile height for a grid giving advice, so nothing moves at all.
- **Advice taken is advice finished.** Pinning a tab, or putting a folder in §3.4b's tier, puts
  the matching flag away for good — a well that came back when the last tile was unpinned would
  be the app teaching a user what that user has just taught it. The cross is the other way to
  finish a piece of advice, and there is no third: nothing sets either flag back to true.
- **Dismissed by the cross, which is revealed on hover** exactly as §3.4's close is — a tip is
  mostly read, not dismissed, and a cross standing in the well at rest took a quarter of the
  line's room. It stands in the row's own trailing slot in both wells, one
  `rowInset` inside the well in both. The cross is `rowTrailingChip`, so it answers a hover and
  a press like every other glyph in the column (§6).
- **One answer for the whole app, not one per Space.** `Settings.showsPinnedTabHint` and its
  pair store the *dismissal*, so a key nobody has written reads as "show it". Advice already
  taken does not need repeating in the Space next door — where, by definition, the user is now
  doing the thing it describes.
- **Neither well carries a fill at rest.** Nothing else in §3 does — an unselected row has no
  background at all (§30.7) — and empty is drawn here the way §3.3 draws its own empty slot: a
  dashed `Line.border` and nothing behind it. `Surface.hover` is what a lift arriving over one
  looks like, which is the same lift every other target in the column takes.
  > **They were `Surface.well`**, a dark recess cut into the plane, sitting a few points from
  > the grid's own dashed drop outline, which has never had a fill. A well answering the pointer
  > then meant swapping one material for another rather than lifting the one it has.
- **The block stands where the first tile stands, and stays there under a lift.** §3.3's grid is
  zero points tall until something is pinned and opens to a tile's height for the length of a
  drag; the well has already made that movement, so `isAwaitingDrop` adds nothing and nothing
  jumps when a §6.6 lift comes into the air — or when it lands. The well's own dashed line is
  the drop outline, so the grid draws no second one inside it.
- **Neither well is a drop target of its own.** §6.6 already resolves both zones: the grid's
  region is the block's, and a point above the list's first row is §3.4b's tier, which is what
  the row well stands on. So a tab dropped on the row well gets a folder made round it, which
  is §3.4b's rule and not a second one.
- **§30.9's still draws both**, for the reason it is built from `SidebarList.rows` — a picture
  that leaves them out is a column whose rows stand a hundred points too high, and that
  correction lands inside the cross-fade that exists to hide one.

The reference for both is a browser that draws a star-marked box for its favourites and a
pin-marked capsule under it. Luna's copy differs — both lines name what you *drag* rather than
what the tier is called — and Luna draws no section label over either well, because §3 has no
section labels anywhere else.

### 3.4 List rows — 38 pt of pitch around a 35 pt pill
> **The sidebar's tab list is 1 pt looser (2026-09-28).** Its rows are `tabRowHeight`, 39 pt, round
> the same 35 pt pill, so two tabs stand 4 pt apart rather than 3. Asked for as a very small
> increase and kept to the tab list and Settings' section list, which is the same list with sections
> where the tabs are (since 2026-09-29): History, the Command Bar and the pop-outs keep 38.
Order: §3.4b's pinned folders → **separator** → `New Tab` row → tabs.
> **The rule moved and the command moved with it.** It used to close off a leading command
> group: `New Tab`, rule, tabs. §3.4b gave the space above it a job — the pinned folders — so the
> rule now marks the bottom of that tier and `New Tab` sits under it, at the head of the tabs
> it opens into. With nothing saved there is no tier and no rule, and the list starts at
> `New Tab` exactly as it always did.
> **It was `+ Add Tab` and it made a blank tab.** That is the one tab nobody wants: the next thing
> anybody does with one is reach for the address bar. The row asks the question instead — it opens §9.1
> in `.newTab`, so what it lands on is still a new tab, and closing the bar without choosing leaves the
> list exactly as it was rather than one empty page longer.
> **`Archive` is no longer a row here.** It was a second door to the page §3.5's bottom-bar button
> already opens, sitting directly under the pinned tiles where the eye lands first — a history button at
> the top of a list of live tabs. History belongs with the other standing destinations at the foot of the
> sidebar, and that is the only place it is now.
> The rule stays and still closes off the command group. It spans the sidebar edge to edge, not inset
> like a row pill, and its row is 12 pt tall — 6 pt of clear space either side of the hairline.

- `[status dot 6] [favicon 16] [title 13 pt, single line, **faded**, never ellipsised] [trailing affordance]`
- **The favicon is square-inset inside the pill**: the same 9.5 pt of padding on its leading edge as
  above and below it, which lands it 17.5 pt from the sidebar's edge. The title clears it by 12 pt, so it
  starts 45.5 pt in, and stops 8 pt short of the pill's trailing edge.
- **A title that does not fit fades out over the last 24 pt.** No `…`: the reference lets the last glyph
  dissolve rather than spending three characters saying the obvious.
- **Selected row:** filled translucent pill spanning sidebar width minus 8 pt each side, radius 10,
  **visible hairline border**, brighter text. **Unselected rows have no background at all** (§30.7),
  bar the plate round a hovered folder (§3.4b).
  > **And no focus ring on a click.** AppKit makes a clicked control that accepts first responder the
  > window's first responder and draws the accent ring round it — a blue halo on a pinned tile, which is
  > the one colour Luna's chrome never uses. A press already says which control you are on, because the
  > material lights up under it; the ring is restored the moment focus arrives from the key loop, which
  > is the case §20.2 is about.
  > **No accent anywhere on it.** The pill used to take an `Accent.tint` border while the list had focus.
  > A blue ring around the current tab is a system list; Luna's selection is the glass plus §3.4's wash,
  > and the hairline is `Line.border` in every focus state.
- **The selected row shows how far its page has been read.** A band of `Surface.readBand` (6 %) lies
  over the selected wash from the pill's leading edge, as wide as the fraction scrolled; its trailing
  end is square, because that edge is the reading position. None at the top of a page, the whole pill
  at the end, and none at all for a page with nothing below the fold. It follows the page on every
  frame, with no animation. Only the selected pill carries it; the hover pill never does. §4's top bar
  draws it the same way on its selected tab — the same `RowPillView` — and a kept tile, which has no pill,
  carries none. The session holds each page's progress callback and hands it to both layouts
  (`addScrollProgressObserver`), because both stay alive across a switch and one callback was theirs in
  turn.
  > **Not the hover wash, although it is the same 6 %.** Hover doubles under Increase Contrast, and
  > 22 % selected plus 12 % put the title at 4.22:1 over `raised` in dark. `readBand` stays at 6 %
  > there, which leaves 4.83:1. `TokenCheck.checkReadBand` keeps it honest.
  > The page reports the fraction through the same script as §3.2b's offset. When the document itself
  > does not scroll, it uses the last element that scrolled, if that element is at least half the viewport
  > tall. That covers app-shell sites without a dropdown list driving the band.
- **Status dot** leads the row only when the tab has unread/updated content (the Discord row in the
  reference). Audio gets a **trailing** speaker glyph, click-to-mute.
- **Hover** reveals a trailing close affordance and lifts the row fill to 6 %. It is an 11 pt `xmark`
  inside an **18 pt hit target**, inset a full `rowInset` inside the pill's trailing edge. The
  rounded-square **chip is drawn only while the pointer is on the chip itself**, together with a
  *Close Tab* tip: the square is that control's own affordance, and painting it for the whole row put a
  grey tile on every row the pointer merely crossed. Pressing it closes the tab (§6.3 — archived, and
  undoable).
  > **The chip is every glyph button's, not just this one's** (M1). §3.2's two glyphs inside the URL
  > pill lifted their ink instead, on the argument that a rounded rectangle inside a capsule is two
  > shapes; Martin's macOS 26 reference for a plain button is that chip, and he asked for it on the
  > site-settings glyph by name. One class draws it for all of them (`RowGlyphView`): hover is
  > `Surface.hover`, a press is `Surface.selected` and a 5 % swell, and both cross-fade on §6's
  > `controlHover`.
  > **Whatever is drawn is what is hit, and the row is resolved when you press.** The speaker and the
  > `xmark` share one slot, so the affordance reports the glyph it was actually showing rather than the
  > list re-deriving it from hover — a second chance to disagree. And the row a press belongs to is
  > looked up from the view at that moment: the table builds a row view once and then moves it up the
  > list as tabs are closed above it, so a row index captured when the view was made goes stale, and
  > pressing close on a tab used to mute the tab underneath it.
- **Today's tabs stack newest-first.** A new tab goes to the *top* of the section, not the bottom: the
  list is a record of what you are doing and it is read from the top, and a tab appended to the end of a
  long day's browsing opens off the bottom of the scroll — the one tab you certainly want to see is the
  one you cannot. Pinned tiles and Favorites are the opposite and still join the end, because those are
  slots the user placed deliberately and a new one must not push the arrangement down.
- **The list scrolls with no scroller.** Not a hidden one, not an overlay one — none. An overlay
  scroller is drawn *over* the content, and the content here is a pill inset 8 pt from the sidebar's
  trailing edge with the close affordance a `rowInset` inside that, so it lands on the one strip of the
  row the pointer is already on: narrow while it fades in, then knob-and-track wide the moment the
  pointer comes near, which over this list is nearly always, because the pointer is over the list in
  order to use the list. A scroller is a place to drag and a read-out of position; the first is the
  wheel, the trackpad, the arrow keys and `scrollRowToVisible`, all of which work with no scroller
  present, and the second the rows say better — a row cut off at the edge is the list telling you there
  is more, in the list's own terms.
- **Selected and hover fills are `Surface.selected` / `Surface.hover`.** Clear glass alone is very nearly
  the sidebar's own glass, and a selected row read as unselected until these were asked for.
- Loading shows a shimmer sweep across the title, not a spinner.
- `+ New Tab` is a first-class row with identical metrics to a tab (§30.6).
- **The unread dot is ink, not accent.** It was `Accent.tint`; it is `Text.primary` now, and it reads
  because it is bright rather than because it is a different hue.
- **Reordering is a tracked gesture, not a dragging session** (§6.6). A press past `dragThreshold`
  lifts the row: the pill, the favicon and the title travel as one view, locked to the sidebar's own `x`
  and following the pointer's `y`, while the rows between the tab's old slot and its new one slide by
  exactly one row to open the gap under it. Carried up into §3.3's grid the lift **becomes a tile** —
  the same view, a tile's geometry, §6's `tabInsert` between the two — and the grid opens a slot to
  receive it; carried back down it becomes a row again.
  > **Why not `NSTableView`'s own drag and drop.** AppKit hands the pointer a snapshot that floats free
  > in two dimensions, can be carried out of the window, and leaves the list static behind it. A sidebar
  > tab has one degree of freedom. None of "lock it to the column", "carry the row's own highlight" or
  > "morph into a tile" is something a dragging session exposes, so the gesture is tracked by hand and
  > the table is a drag *destination* only.
  > **Nothing is committed until the mouse comes up.** The gap is drawn by offsetting row views, which
  > costs nothing and is thrown away by the reload that follows the drop; a reorder committed per row
  > crossed would be a SQLite write and an undo entry each time.
  > **A lift arriving from the grid opens the same gap.** An Essentials tab is not a row in the list at
  > all, so there was no dragged row to measure the gap from and the list sat still while a tile was
  > carried down over it. The incoming gap is the simpler of the two — the landing row and everything
  > under it step down by one row, and nothing closes up behind — and the list's two row pills are parked
  > either way, because the lift is carrying §3.4's pill itself.
  > **There is no drag and drop left in the sidebar.** With the §3.3 tiles on this gesture too, nothing
  > in the column is an `NSDraggingSource` or an `NSDraggingDestination`, and `SidebarDrag`'s pasteboard
  > type is gone. A §3.5 Space dot is the lift's third landing place, beside the list and the grid.
  > **The lift travels to where it lands, then hands over.** Every landing the lift can reach is
  > somewhere on screen — a slot in §3.3's grid, the gap it has opened in §3.4's list, or a folded
  > §3.4b folder's own header — so it goes there on `tabInsert` and the move is committed when it
  > arrives, not when the hand lets go. Only the grid did this; every other drop faded the lift out
  > wherever the pointer happened to be, which for a drop into a folder was the whole of the
  > movement: the tab vanished in mid-air and the folder was one row longer the next time you
  > looked at it. A drop on a §3.5 Space dot still fades where it stands, because the tab is
  > leaving this column rather than landing in it.
  > **A folder taking a drop is boxed, whole.** A dashed box in `Line.border` filled with
  > `Surface.selected` closes round the folder's entire extent — its name, the tabs already in it,
  > and the row the list has just opened for the one arriving — so the tab is seen to be going
  > *inside* something rather than merely stepping in by `groupIndent`. It is one view for the
  > list, like §3.4's two pills and for the same reason, and it lies under the rows and answers
  > no hit test (`SidebarGroupDropView`). The dash is §3.3's: the grid's empty slot, §3.3a's two
  > wells and this are one mark. The wash is the heavier of §3.4's two, and that is the
  > distinction those two carry — `hover` says the pointer is over this, and a folder taking a
  > drop is the chosen destination for the thing in the air.
  > **A shut folder makes the same movement an open one does.** A row opens under its header,
  > the box holds that row, and the lift settles into it — so a folded folder's box is two rows
  > tall, which is what the folder itself will be a moment later. The gap used to be suppressed
  > here, because a list making room under a shut folder read as "the tab lands next to it"
  > while the box said "inside it". It no longer reads that way: the drop opens the folder, so
  > that row *is* where the tab is about to be.
  > **A folder's header is not split down the middle.** Every other row divides at its midpoint,
  > because its two halves mean the same kind of thing — before this row, after this row. A
  > folder's header does not: the lower part is the one gesture that puts a tab *inside* the
  > folder and the upper part only puts it above, which the row overhead has already offered.
  > So `groupDropEdge` gives the folder everything below the top 10 pt of its 38, and the
  > boundary above it keeps twice `dragThreshold`.
  > **A shut folder opens on the drop.** The drop is the one moment the user is asking where
  > that tab has gone, and a folder that swallows it and stays shut answers by making the row
  > disappear. `setGroupCollapsed(false, …)` runs before the reorder, so the list arrives at its
  > new shape once instead of opening a step after the row lands.
  > **An expanded folder used to say nothing at all.** The indent the lift already carried was
  > the whole of the feedback, and a 16 pt step is not an answer to "where is this going". The
  > outline a folded header wore was the only mark either state had, and a hairline round one row
  > is not much of a target for a tab about to disappear into it.
  > **Every step is a haptic tick.** The pointer moves continuously and the list does not — it *steps*,
  > as the lift changes places with one neighbour — and that step is `Tokens.Haptics.step()`, fired the
  > once per crossing, in §3.3's grid and §3.4's list alike. The pattern is `.alignment`, which is what
  > the system itself uses when something snaps into a position: a shape onto a guide, a window onto a
  > screen edge. The first target of a gesture is not a step — nothing has been passed yet — so it is
  > silent. It is also silent on any Mac without a Force Touch trackpad, and that is correct rather than
  > broken: `NSHapticFeedbackManager.defaultPerformer` already honours System Settings ▸ Trackpad, so
  > there is no Luna setting for it and nothing to check before calling.

#### 3.4a Tab context menu — right-click a row, or a §3.3 tile
`[Pin] · [Duplicate | Split with Current Tab] · [Copy Link] · [Rename… | Change Icon… | Mute Site] · [Close]`

Seven items in five groups, taken from `inspiration/tab-context-menu.png`, and an eighth, *Split with
Current Tab* (§5e), on a tab that can go beside the one showing: another tab of the same Space, not
a §3.3 tile, and not already in a split with it. It sits beside Duplicate, away from Close: both
open the page somewhere new. A plain `NSMenu`, for the
reason §3.2a gives: on macOS 26 that **is** the liquid-glass menu — AppKit draws its own material,
its own blur, its own submenu chevrons — and a hand-rolled panel would be a worse copy that also had
to reimplement keyboard navigation, VoiceOver and Reduce Transparency.

> **The glyphs are in the titles, because `NSMenuItem.image` draws nothing on this macOS.** §3.2a
> recorded that as a dead end; it is a dead *property*, not a dead requirement. Re-measured with a
> five-way probe in a bare AppKit app — a plain system symbol, one through
> `withSymbolConfiguration`, one explicitly sized with `isTemplate` on, a hand-drawn red square and
> a named AppKit template — and **none of the five appeared**. An `NSTextAttachment` in
> `attributedTitle` is drawn, because it is text rather than a menu image, and it keeps everything a
> custom `NSMenuItem.view` would have cost: the native highlight, arrow-key navigation, the
> key-equivalent column on the right, and the plain `title` underneath for VoiceOver and type-select.
> A **tab stop** at `menuGlyph + rowIconGap` is what lines the words up in a column instead of each
> one starting after its own glyph — the same two tokens §3.4's rows use for the same relationship.
> The symbol is tinted by hand rather than left as a template: the thing drawing it is a text run,
> which tints nothing, so an untinted template comes out black on a dark menu.
> **`menuGlyph` is 12 pt, two under the `menuSwatch` beside it.** A swatch is a solid disc and reads
> at any size; a symbol is a line drawing, and at 14 it was heavier than the word next to it and
> pulled the eye off the text. 12 sits just under the menu font's cap height, which is where a glyph
> introduces a label instead of competing with it.

> **The reference has seventeen items and this has eight, and the nine missing are declined rather
> than deferred.** Chat With This Tab, the three Group commands, Move to Profile, Move to
> Window and both Bookmarks rows are features Luna either does not have or reaches another way, and a
> menu that lists what an app cannot do teaches the user to stop reading it. *Copy Link as Markdown*
> becomes plain **Copy Link**, which is the same pasteboard §3.2a's site settings write — copying a link
> from the row and copying it from the pill must not produce two different answers.
> **The groups stay even though most hold one or two items.** The grouping is what makes eight items
> scannable at a glance: the one that files the tab away, the one that copies it, the three that
> change what it *is*, the one that ends it.

- **Every item has a command too (§20.2)**, for the tab in front: File ▸ Rename Tab…, Mute Site
  (`⌃M`, Firefox's key; it reads Unmute Site when it will unmute), Move to Folder… and New Folder
  (`⌥⌘N`), and View ▸ Site Settings…. They are `BrowserCommand`s, so Settings ▸ Shortcuts and the
  Command Bar list them, and the three without a key take one there. Each runs the menu's own verb:
  Rename opens the row's name field (the dialog only where the tab has no row on screen), Move to
  Folder… pops the folder submenu up on its own, and Site Settings… opens §3.2a's pop-out on whichever
  address bar is on screen and is dimmed when none is. Pin is `⌘D`, Add to Favorites, which the
  Command Bar also finds as "pin".
- **One menu, both halves of the sidebar.** A §3.3 tile is a tab, so a tile gets this menu too, with
  *Pin* reading **Unpin** — which is the item §3.3 has promised since the grid was built and never
  had. A shorter, second answer to the same right-click would be two menus, not one.
- **Every item closes over a `UUID`, never a row index.** The table recycles row views and moves them
  between rows, so an index captured when the menu was built is stale as soon as a tab is inserted
  above it — the bug that once made pressing close on one tab mute the tab underneath (§3.4).
- **Duplicate carries the session, not just the address** (`interactionState`, read off the live
  controller where there is one — the row's copy is only as fresh as the last settled load, §6.2).
  You duplicate a tab to keep the trail you are on and go somewhere else from it. The copy lands
  directly below the original; a duplicate of a *tile* is an ordinary tab, because a tile is a place
  the user put something and it is capped at twelve per Profile.
- **Rename and Change Icon persist; Mute does not.** `Tab.customTitle` and `Tab.customSymbolName`
  (schema `v4`, two nullable columns, no backfill) outrank the page's own title and the site's
  favicon everywhere a tab is drawn — the row, the tile, §6.6's lift, and §9.2's switch-to-tab rows,
  which also *search* by the name the user gave. A mute is a decision about the noise a page is
  making now: a tab that came back silent after a relaunch, with nothing on screen to say why, is a
  bug report, not a feature.
  > **Nil is not the empty string, in both columns.** Nil means "the user has not named this tab" and
  > the page's title answers; a stored `""` would look identical in the sidebar and keep overriding
  > the page's title with nothing forever. So a rename to blank normalises to nil, which is also the
  > way back — the dialog says so, and puts the page's own title in as the placeholder.
  > Both are picked, not typed: the icon comes from a curated list for the reason §3.7's Space icon
  > row gives (a symbol name that does not resolve draws *nothing*, and a text field cannot say which
  > of the six thousand names it is), and it is its own list rather than the Spaces one — a Space icon
  > names a mode and a tab icon names a page, so the two vocabularies barely overlap.
- **Mute is per tab and it really mutes.** There is no public WebKit API for it: Safari's rides on
  `_setPageMuted:`, which is SPI, and the two public calls that come close are the wrong shape —
  `pauseAllMediaPlayback()` stops the picture too and `setAllMediaPlaybackSuspended(true)` refuses to
  let it start again. Mute means *keep playing, quietly*, which is a property of the media elements,
  so it is set on the media elements and kept there by three things: a `volumechange` listener in the
  **capture** phase (media events do not bubble — the same finding §4.3's audible-tab badge is built
  on), a `MutationObserver` for the players every modern site builds in JavaScript, and a re-assert on
  `didCommit` rather than `didFinish`, because an autoplaying page is making noise long before the
  load settles. Its one honest limit: `evaluateJavaScript` does not reach subframes, so an embedded
  player in an iframe keeps playing and the row's speaker badge — which *is* injected into every
  frame — is right to keep showing.
  > **The mute lives on `BrowserSession`, not on the `TabController`.** A controller is thrown away
  > every time a tab goes cold (§19.2), so a mute held there would evaporate and the tab would come
  > back making noise; `ensureController` re-asserts it on the way up. §3.4's speaker glyph reads the
  > same set, which is what stops the row and the sound disagreeing.
- **`Close` shows `⌘W` and does not install it.** A context menu's key equivalents are live only
  while it is open; the rest of the time §20.1's responder chain has the command. On a tile, Close is
  still §3.3's "send the tile home".

#### 3.4b Folders, and the tier that holds them

The list has two tiers, divided by §3.4's rule:

```
§3.3 grid          ░ pinned tiles ░
pinned folders      ▸ Research  (3)      ← a folder, folded
                    ▸ Invoices  (1)      ← and another
────────────────────────────────────     ← the rule
                    + New Tab
today               ▾ Trip
                        flights.example
                        hotel.example
                      news.example
```

**The tier under the tiles holds folders and nothing else.** There is no such thing as a
loose kept tab any more, and that is the whole shape of this section: §3.3's grid is the
pages you reach in one click, the tier under it is the *work* you keep, and work has a name.
A run of loose rows up there was a second today's-tabs with no name on any of it, and the
first thing every user did with it was wish for folders.

So a tab dropped in that tier gets a folder made around it, at the slot it was dropped in,
with its name field already open — one gesture, and the thing that arrives is the thing the
tier is made of. `BrowserSession.reorderTab` is where that happens, and it is deliberately
one rule in one place: there are four ways a tab can land there — the drop, the menu, an
import, an undo — and a rule enforced at four gestures is a rule with three holes in it.

**And "Saved" is gone from the vocabulary.** The tab menu has no *Save Tab*: putting a tab up
there and putting it in a folder are now one act with one name, and *Add to Folder ▸* is it.
The folder menu says *Pin Folder* / *Unpin Folder*, which is the tier the user can see —
pinned tiles above, pinned folders under them. A database written before this rule has loose
rows in that tier; they are gathered into one folder per Space called *Saved*, which is what
the tier used to be called, rather than demoted to today's tabs. The user put them up there
deliberately.

**Nothing changes for a tab inside a folder.** It closes in two presses, dims rather than
leaving, goes back to the address it was kept at, and wakes when it is clicked — exactly as
a kept row always did. What changed is where the row is allowed to stand, not what it does.

**Luna never opens a page the user closed.** A dimmed row and a §3.3 tile are places rather
than pages, and only a click on one loads it. Three paths used to load one without being
asked, and all three are the same bug: the selection moving to the row under a tab being
closed, the selection Luna picks when it walks into a Space with nothing open in it, and
§9.2's bar offering a dimmed row as *Switch to tab* — that last one put the site straight
back in the folder the moment the user searched for it again, where what they wanted was a
new tab, and history's own row is what gives them one. Closing the page of the last open row
therefore leaves the Space with nothing selected, and §3.4's pill leaves with it: a fill
still lying on the row is the next `⌘W` aimed at the row itself.

**And the bar hands back a page, not the filing it was in.** A fourth path did the same thing
from the other end: a tab closed out of a folder is archived *with its `groupID`*, and §9.2's
*Reopen* put it back into the folder — dimmed, two levels in, one press from being let go,
which is the state the user had just finished putting it in. `⌘⇧T` and §11's list still mean
undo and still put a tab back exactly where it was taken from; the bar's rows are places, so
one chosen there comes back the way any other address from the bar does — a tab of the day, on
its own, at the top of its page.

**A group is one row with its tabs under it.** It has a name and an icon the user picked, a
chevron that says which way it is folded, and a §3.4-shaped row exactly like a tab's — same
pitch, same pill, same selection fill. Its tabs step in by `groupIndent` (16 pt, a favicon's own
width); the indent alone says what is inside, with no line drawn down it.

**The pointer on a folder lights the folder, not the header.** Over its header or any
tab in it, one plate closes round the whole folder — header through its last visible tab —
standing exactly where the row pills it holds stand, with a row pill's 12 pt corners. Its
sides are a loose tab's pill's, `rowInset` in from the column like every row and tile, and a
folded folder's plate is exactly a tab's hover pill. It used to stand 4 pt out past the pills
on every side, with 16 pt corners; that read as a heavier, taller block than the row it was
lighting, and wider than the list. The folder's own tabs end their pills, glyphs and titles
`groupMemberTrailingInset` (8 pt, `rowInset`) sooner: a folder's tab stands off the folder's plate
exactly as a loose tab stands off the sidebar's edge. At 4 pt the lit tab looked pressed against the
plate.
It is the pinned tiles' own resting surface: `Surface.well` with a `Line.border` hairline. A
hovered tab still takes §3.4's hover pill on top, and the three step in order in both themes
— plate, hover, selected-with-hairline. **This is the one named exception to §30.7**: rows
that are not hovered or selected carry a fill while the pointer is inside their folder.

- **Folded, a folder still shows the tab you are on** (Dia's and Arc's rule). Folding a folder
  while on one of its tabs leaves that tab showing under the header, the chevron pointing right.
  Going to a tab inside a folded folder — from §9.1, a link, anywhere — shows it there too and does
  not open the folder. A tab shown this way stays when you move on; `⌘W` takes it away, and so does
  opening the folder and folding it again, which starts over with only the tab you are on then.
  `BrowserSession.folderPeeks` holds them for the session, not on the row; §4's bar shows the same
  tabs on the folded folder's plate.
- **No folder header takes a hover pill**, open or folded. The plate is a header's answer,
  and a lit header on top of it was two. A folded folder's plate is its header's pill box,
  with no foot: the same sides, top, corners and style as the open one, only shorter. The chevron's ink does not lift under the pointer, as a title's does
  not. Selection on a header is unchanged.
- **Folding moves only the bottom edge.** Folded or unfolded with the pointer on it, the plate
  stretches in step with the rows sliding — `Motion.tabInsert`, the clock `NSTableView` slides
  them on (0.22 s ease-out, measured off the row views' own animations) — and its sides, top
  and corners hold. Any height change within the same folder (a fold, a tab closing) stretches
  rather than travelling on `rowHover`; a width change such as a live resize lands. Instant
  under Reduce Motion, like the rows.
- **One plate for the list**, a third `RowPillView`, placed on every pass the pills are
  (`movePills`): moving straight from one folder to another it travels on `Motion.rowHover`
  like the hover pill, arriving from nothing it lands and fades in, and it fades out on the
  same spec. Reduce Motion makes all of it instant.
- **Parked for the whole of a §6.6 lift**, with the pills, so it never lies under the dashed
  drop box. Both measure the folder with one function (`groupExtent`), so they cannot
  disagree about where it ends.
- **The same room under the last tab as beside it.** The plate reaches `groupPlateFoot` below the
  last tab's pill — `groupMemberTrailingInset`, 8 pt, the room it keeps at the tab's side. It was
  7.5 pt, the header icon's margin, which matched the room above the folder rather than the room
  round the tab. To give it that room, an open folder with tabs in it is followed by a
  `groupEndGap` row of the whole 8 pt, so the plate ends `tabRowPillInset` short of the next row
  and that row's pill clears it by the same 4 pt one tab's pill clears the next. It was 6.5 pt,
  which ended the plate where the next row began and left 1.5 pt under an open folder against 3
  between two tabs, and two open folders read as one block. A folded or empty folder
  has no such row. The row is furniture — not selectable, no hover pill; the pointer over it
  keeps the folder's plate up; a drop on its upper half lands at the end of the folder, on its
  lower half just after it. §6.6's dashed box takes the same foot, since both share `groupExtent`.
- **Never cut off at the top of the list.** The plate reaches no higher than its header's own
  pill, so a folder first in the list has its top edge in view.
- It is not a button — no press, and not in §6's register.

**The chevron is a mark, not a button.** The whole header folds, so the glyph takes no press,
no hover and no place in the row's hit test — it is a plain image view (§6's register of
buttons excludes it on purpose). It was a `RowGlyphView` and lit its own chip and swelled
under its own press, which put a second target inside a row that has one: aiming at a 16 pt
glyph to do the thing the whole 38 pt row already does is a smaller target for no more reach,
and a chip appearing inside the heading read as a control the heading did not have.

**The chevron follows the name.** It stands one `groupChevronGap` after the folder's own title,
not in front of its icon. Leading the row it took the column every other row draws a favicon
in and pushed the folder's icon out of it, so a list of folders and tabs had two icon columns
instead of one; behind the name it costs nothing, because the name is the only thing on the
row that is ever short. The folder's header therefore starts at the column's own left edge
like every other top-level row, and the indent under it is the whole of what says a tab is
inside.

- **Called a folder everywhere the user can read it.** "Group" is what the code calls the
  type; the menus say *New Folder*, *Add to Folder*, *Pin Folder*. A folder is what the thing
  already looks like — a named row with an icon and items under it — and it is the word the
  feature was asked for in.
- **Made empty, and named on its own row.** Right-click the column's empty plane for
  *New Folder*, or `Add to Folder ▸ New Folder` on a tab to make one around it. Either way
  the folder appears immediately and its name field opens on the row with the placeholder
  name selected, so the first keystroke is the name. No dialog: a sheet for this puts a
  window in front of the list the folder has just appeared in and asks about a row the user
  can no longer see. Escape leaves it called *New Folder* — a name nobody chose still beats
  a row that cannot be told from any other.
- **A folder goes with its last tab** (2026-09-30). When the last tab leaves — closed, dragged
  out, pinned, moved to another Space — the folder is removed too, the agents' folders included.
  A saved folder's tab closed once is still in it, dimmed, so that folder stays until the row
  itself is let go. Undo, and ⌘⇧T on the tab, bring the folder back with the tab in it. The one
  empty folder is a new one from *New Folder*, waiting for its first tab.
- **Renamed the same way, and re-iconned from a submenu.** The folder menu's *Rename* opens
  that same field; *Change Icon ▸* lists the sixteen with the current one ticked. Neither
  carries an ellipsis, because neither opens anything before it commits.
- **The icon can be an emoji.** Sixteen symbols is a vocabulary; a folder for a trip wants the
  flag of the country it is to. *Change Icon ▸ Emoji…* opens macOS's own palette over the
  row's icon slot — its search, its recents and its skin tones, none of which is worth
  rebuilding badly — and the first character it inserts is the icon. It is the one item in
  either folder menu that carries an ellipsis, because it is the one that opens something
  before it commits. `TabGroup.symbolName` holds either a symbol's name or the emoji itself,
  and `RowEmoji` is the one place that asks which.
- **A folder's icon is drawn at `groupIconSize`, and an emoji is fitted to it.** A favicon is
  a picture and fills its 16 pt square; a symbol drawn at the same point size puts about two
  thirds of that on the row, so a folder measured the same as the tabs under it and did not
  look it. The larger box is centred on the favicon's own column, so the list still reads as
  one column of icons and the title inset does not move. An emoji goes the other way — Apple
  Color Emoji at 16 pt draws 20 pt of picture, so one set at the slot's own size was cropped
  on all four edges. `RowEmoji` measures the ink and picks the font size that fills the slot
  exactly, then centres the picture on that ink rather than on the line's box.
- **A folder's header can be dragged as well as folded.** The two are told apart by whether
  the hand moved: still, it folds; moved, it lifts. A folder is a slot in this tier like any
  other and an arrangement you cannot rearrange is not an arrangement.
- **A tab in the column is renamed on its row too.** §3.4a's *Rename* opens the same field,
  on the name the row is showing. Emptying it — or typing the page's own title back — is how
  a tab goes back to being named by its page. §3.3's tiles and §4's strip keep the dialog and
  keep the ellipsis with it: neither draws the name as a line of text there is room to type
  on.
- **The trailing glyphs stand aside while a name is typed**, on the column's rows and §4's tabs alike.
  The field runs out to the pill's inner edge, which is where the close and site settings glyphs stand,
  so left up they sat on the name being typed. They come back when the field closes.
- **The fold is persisted.** A group the user put away and found open again the next morning
  has lost the only thing folding it was for. Folding is a row diff like any other, so the
  tabs fade over §6's `tabInsert` rather than blinking out.
- **A group may never be pinned.** §3.3's grid is one tile per tab and a group is a list of
  them, so there is no tile for one to be. The grid is simply not offered while a group is in
  the air, and neither is a §3.5 Space dot — a group belongs to the Space it was made in, and
  a tab carried out of that Space leaves the group behind rather than dragging the name away
  from the rest of its tabs. Both boundaries that could write a pinned group repair it
  instead of refusing, the way `Profile` guards its data-store identifier.
- **Groups and loose tabs share one run of indices**, so a group can stand between two tabs.
  That is what makes moving either of them renumber both — a `[Tab]` return from the ordering
  layer would have left a group's index behind on disk and the arrangement after a relaunch
  would not have been the one on screen.

**The rule and `New Tab` are one block.** Nothing can be dropped between them: both rows
mean the pinned tier at both halves and both open their gap above the rule, so the command
row never drifts off the line it belongs to while a lift goes past. It also makes the saved
tier's drop target the whole block rather than a hairline — the difference between aiming at
a row and aiming at a line — and the head of today's tabs is reached from the top half of
the first of them instead.

**The rule appears with the tier, not with the list.** With nothing saved there is no bottom
to mark, so there is no rule and the column starts at `New Tab`. A drag is the exception: it
comes out for the length of one, because a zone you cannot see is a zone you cannot aim at.
The §30.9 Space-swipe still is built from `SidebarList.rows` for exactly this reason — a
still with its own idea of the head drew a rule that was both in the wrong place and always
there, appearing for the length of a swipe and vanishing when the real column arrived.

**The Space past the last one is drawn as nothing, and drawn deliberately.** A swipe off the
end of the strip is not arriving somewhere; it is making somewhere. So the still carries no
tiles and no rows — not even §30.6's `New Tab`, which an empty Space does have — and the only
thing standing on that plane is the `+` and its ring. It has to be *built* as nothing rather
than left alone: the still is rebuilt only when the answer to "which Space" changes, and while
that answer was an optional id the blank case shared nil with "nothing has been shown yet", so
the guard held and the plane kept whichever Space the previous stroke had drawn on it —
pinned tiles and all.

**The pinned tier is the run above the rule, and what makes a tab in it kept is what closing
does.** A tab in a pinned folder takes **two presses** to let go:

| press | what happens |
|---|---|
| first | the page closes, the row stays, **dimmed**, back at the address it was saved at |
| second | there is no page left to close, so it means the row: archived, and undoable |

Clicking a dimmed row opens it again and takes the second press back off it. So does dragging
it below the rule: a tab on the ordinary side is an ordinary tab, never one press from
disappearing.

- **Dimmed is `Text.tertiary` plus a favicon at `dormantIconOpacity`**, which is what a
  loading row wears — both are rows with no page behind them right now, and both come back at
  full strength the moment there is one. Deliberately *not* `Text.disabled`, which is the tier
  for a control that cannot be operated; this row is one click from being open again.
- **It is a stored column (`Tab.isDormant`, schema `v6`), not something inferred.** "Has no
  web view" is true of every tab after a relaunch and of every cold one §19.2 has reclaimed,
  and neither of those is a page anybody closed. A tab that came back from lunch one press
  from deletion would be a data-loss bug wearing a feature's clothes.
- **`.pinned` is the tier**, and it needed no new column: it already meant "the run above
  today's tabs" and §3.4b only gives it the behaviour its name always claimed.
- **A folder's tier is its tabs' tier.** Carry a folder across the rule and its tabs go with
  it; drop a tab into a pinned folder and it is kept, whichever side it came from. So "is this
  tab kept" has one answer wherever it is asked, and `closeTab` never has to look at a folder
  to decide what a press means.

**The rule is only drawn when there is a tier to close off — or when a drag is up.** With
nothing saved there is no bottom to mark. But the space above it is somewhere a tab can be
put, and a zone that is invisible until you have already used it is one nobody finds, so the
rule comes out for the length of every §6.6 lift and goes away again on the drop.

**Where a drop lands is read from the two halves of a row, not from the gap between two.**
That is the whole reason a group can be dropped into at its end: the gap under a group's last
tab and the gap over the next slot are the *same* boundary and mean two different things —
the end of the group, and after it. A pointer knows which half of which row it is on, so the
destination table is keyed the same way. A folded group has no tabs on screen to drop between,
so the lower half of its header means "into it, at the end", and its header is outlined while
a lift is aimed there — the only feedback a folded group can give.

**§3.4a's menu gained one item, and folders have a menu of their own.** A tab gets an
`Add to Folder ▸` submenu (`New Folder`, then every existing folder, then `Remove from
Folder`) — a submenu because the number of entries is the user's rather than the design's, and
a menu that grows by one every time somebody makes a folder stops being scannable at about the
fourth. It is the only route a menu offers into the pinned tier, and that is the point: there
is nothing up there but folders. It does not appear on a §3.3 tile, where the grid is one tile
per page and has no folders in it. A folder header's own menu is seven items —
`Rename · Change Icon ▸ | Copy Links · Paste Links | Pin Folder | Remove Folder, Keep Tabs · Close Folder and Tabs` —
rather than a longer §3.4a,
because half of that menu has no meaning on a group: no one address to copy, nothing to duplicate,
no sound to mute. **Removing a folder removes a name and never a page**; *Close Folder and
Tabs* is the one that ends the tabs, and it ends them one at a time through `closeTab` so each
lands in §6.3's archive with its own undo — and so a *saved* folder dims its tabs on the first
Close Folder and lets them go on the second, exactly as pressing close on each of them would.
**A folder's links go on the clipboard, and links on the clipboard come back as tabs.**
*Copy Links* (left out of an empty folder) writes every page in the folder, in drawn order, as one
pasteboard item per link carrying URL and text, so a text field pastes them one per line; ⌥ turns
it into *Copy Links as Markdown*, one `[title](url)` per line as plain text. *Paste Links* opens
what is on the clipboard after the folder's last tab, and ⌘V with the list focused opens it below
the selected row — inside its folder if it is in one — or at the head of Today with nothing
selected. Both keep the clipboard's order, and both read it (`LunaServices.links`) one link per
line, an address or a Markdown link, falling back to the links found in prose. More than 15
(Chrome's `kNumBookmarkUrlsBeforePrompting`) opens nothing until §5c's toast, "N links on the
clipboard", is answered with *Open All*. The clipboard's contents are read only inside the paste:
Paste Links is always in the menu, and ⌘V validates on the types alone, because reading it
anywhere else is macOS's "Allow Paste" prompt. A page that takes focus as it loads takes ⌘V with
it; the list does not guard against that. Text dragged onto the window — the sidebar, a folder,
the bar or an empty card — opens the links in it the same way (`WindowDrop`), without the 15-link
question: a drag is deliberate.
> **The user's word is folder; `group` is the model's.** `TabGroup`, `groupID` and
> `SidebarDestination.groupID` keep their names, and nothing a user reads says "group" —
> including the Edit menu, where the undo entries are `New Folder`, `Rename Folder`,
> `Move Folder` and `Remove Folder`.

### 3.5 Bottom utility bar — 52 pt, pinned
`[Space pill 34 tall, left] ··· [space dots 56 × 22, centred, no glass] ··· [downloads | history, right]`,
all three on one bottom edge.

> **The Space pill replaced the Profile avatar (2026-09-24).** It is the active Space's name in a capsule
> of `.control` glass, `bottomCircle` tall — the same cylinder the Space has at the end of §4's bar — set
> in `TypeScale.topBarSpaceName` with `sidebarSpacePillPad` either side. The pill is sized to its whole
> name as §4's is, with the same `nameCeiling`, and is never narrower than one `bottomCircle`. The dots
> stay centred while that leaves them room and move along when it does not; only a name that would leave
> the dots no room at all fades, on `sidebarSpaceNameFade`. **Capping the pill at the centred dots was
> tried first and read as squashed:** at the 220 pt floor it cut "Personal", the one name a new user has. It is a
> `GlassButton`, so hover and press are that button's, and a press opens the menu the avatar opened
> (the name, then Manage Spaces…). The caption that used to name the Space over the dots is gone — the
> pill names it now.
> **The dots are bare, on the buttons' bottom edge.** Their pill of glass came off the same day the Space
> pill arrived: three pieces of glass in the foot read as three buttons. Centring them on the buttons'
> line was tried and reverted the same day. The strip still clips to its own bounds, which the pill's
> edge used to do, so the dots outside §30.9's window of three stay hidden.

> **Downloads and History are one cylinder, not two circles.** They are the same kind of thing — the
> shelf of what you already have, glanced at rather than worked in, both opening as a pop-out that stands
> on its own button — and §4's action capsule pairs the same two at the other end of the window. Two
> glass discs 5 pt apart read as two controls that happen to be near each other, each with its own
> specular rim catching the light at a different angle; the material is applied **once**, at
> `bottomCircle.height / 2`, and the two buttons inside it are bare glyphs. Same finding, same fix, as
> the action capsule's. The cylinder is exactly one `bottomCircle` tall — two of them fused, not a new
> size — so the foot stays one row of equal-height controls.
> **The other home considered was §3.1's control row**, and it is the wrong one: that row is where
> *actions on this page* live, and a finished download is not one of those.
> **The pill is centred in the bar while it fits, and in what is left when it does not.** The dots widen
> by 8 pt per Space beyond three, so "does it fit" is not a question §1's minimum can settle once:
> clamping to one side would slide the pill under one cluster and leave clear air under the other, so the
> overflow is centred instead and stays symmetrical.

> **It is called History and it carries a clock, and since 2026-09-28 it is history.** It lists the
> pages the Space has visited, one row per page, newest first, like any browser's history; typing
> searches every page's title and address through §11.2's index (`BrowserStore.browsingHistory`). It
> was §6.3's archive of closed tabs under the name "History", which is a different list: a page that
> had only ever been open in a tab, never closed, was in history and not in the panel, and searching
> the panel for it found nothing. Closed tabs are still kept — the Command Bar offers them as
> "Reopen tab" and `luna://archive` still lists them. The glyph is `clock.arrow.circlepath`, because a
> box means storage and a clock means "earlier".
> **It opens a pop-out from the button, not a tab and not a panel over the page.** Looking something up
> in your history is a glance, and a glance should not leave a tab behind to close afterwards — and a web
> page cannot be Liquid Glass, so the one surface in the app that is *about* the tabs looked like a
> website. `HistoryPanel` is an untinted `.popover` body **standing on the History button**: 320 × 420
> (a ceiling), leading edge aligned to the button, foot a `historyPopoutGap` above its head, growing
> upward because up and across is where the window is. `esc` or a click outside dismisses it. Title and
> filter share one line, the filter is §3.2's `Surface.well` pill, and the rows are §3.4's — favicon,
> title, a quieter host · when it was last visited, a fill that lifts on hover. Choosing one opens the
> page: in the tab that already has it if one does, and in a new tab otherwise.
> `luna://history` still resolves and still renders, because a URL someone has bookmarked should not stop
> working; nothing in the chrome navigates to it any more. `luna://archive` was its address before the
> page took the name the user reads, and it still routes here for the same reason.
> **It was the Command Bar's shell, and that was the same mistake one size smaller.** Scrim, a 640 pt
> body, centred over the pane: a glance at a shelf took the whole page away and put a window-sized panel
> where the user was not looking. The Command Bar earns that — you summon it, and it is the thing you are
> doing. History is opened *from a button*, and a surface opened from a button belongs on it. What is
> left of the overlay is a transparent sheet that catches the click that dismisses it, which is exactly
> what an `NSMenu` puts up and for the same reason. **The shadow does what the scrim used to:** with no
> backdrop behind it the panel has only its own edge, so it carries `Shadow.popover` — the token §6.6's
> drag lift already uses. It grows out of the button on §6's `commandBarIn`, anchored at the corner
> standing on it rather than at its own centre — **and folds back into that same corner when it closes**,
> which is the same spring, the same 0.96 and the same pivot, run the other way. It used to be
> `removeFromSuperview()`: on screen one frame and gone the next, which reads as a window being closed
> rather than as a glance ending, and it took the button's ownership of the surface with it. The
> controller counts the pop-out as gone the moment it is dismissed — `esc`, the button, a click outside —
> so the next one may open immediately; the view fading is nobody's business but its own, and it stops
> hit-testing on the first frame so the click that closed it is not eaten by the sheet that is leaving.
> **Every row is one width, and it is the list's.** A pill measured off each row inherits whatever that
> row's own stack negotiated, so a long title and a short one highlighted differently — and a row wider
> than the list put glass over the panel's own rounded edge. The pill takes `x` and width from the list,
> inset `rowInset`, and only `y` and height from the row. The stack is `.width`-aligned rather than
> `.leading`, so the stack itself is the width every row has; the scroller is `.overlay`, because a
> legacy one is laid out *beside* the document and would take a scroller's width off the rows; and the
> scroll view carries a `panelInset` at each end, so the first and last rows are whole rather than sliced
> by the header above them and the panel's edge below.
> **The highlight is §9.1's, exactly.** One `.control` glass pill that *moves* on `selectedRowMove`,
> not a fill per row — the two lists are the same list of the same things over the same page, and a
> history panel that highlighted differently from the Command Bar would be two designs in one app. The
> pointer and `↓`/`↑` drive the same selection; the filter field owns the keystrokes, because it is what
> has focus, and hands them down.

- **Space dots** are the Space switcher: one 6 pt dot per Space, active dot 100 % white, inactive 35 %.
  Click a dot to switch; the pill widens by 8 pt per Space beyond three.
  > **A dot answers the pointer like every other button** (§3.4, §6). It wears §3.4's washes on a chip
  > the size of its own slot — `spaceDotChip`, which is `spaceDotPitch`, because a 6 pt hover target is
  > no target — and hands its **press to the strip**, which swells as a whole (it was the strip's pill of
  > glass until 2026-09-24; the strip is bare now, as it is on §4's bar). That is `NavCluster`'s rule: a control with no material of its own does not swell, the one
  > holding it does. Before this the dots were the only controls in the chrome that said nothing at all
  > until the Space had already changed. Measured on screen: hover changes exactly 14 × 14 pt, a press
  > changes the whole 42 × 22 pt pill.
  > **The page is the ruler.** One page of hand is one page of column, at whatever width the §3.7
  > handle has left the sidebar — so there is no "points per Space" number, and there should never have
  > been one. Every value it held was a *fraction* of a page, which meant the column moved a multiple
  > of the fingers pushing it: 120 pt against a 280 pt sidebar was two and a third points of column per
  > point of hand. That is the "it multiplies my swipe" this gesture was reported for twice, and
  > damping the trackpad's acceleration never touched it because the acceleration was not where it came
  > from. Half a page commits.
  > **A flick commits too, and that is what pays for the ruler being a page wide.** Half of a 280 pt
  > column is 140 pt of finger, which no reflex performed dozens of times a day can cost — so a release
  > still moving at `spaceFlickSpeed` turns the page however far it got. A short stroke still going is
  > a page turn; a long one that has come to rest is a page turn; a short one that has come to rest is
  > a look, and it springs back.
  > **The `+`'s ring is the threshold, not a read-out of one.** Past the last Space the same two
  > fingers make a new one, and the circle closing is the whole of what it costs: full ring, let go,
  > Space; short of full, let go, nothing; pan back and it empties under the hand, which is how a
  > create is called off. `Haptics.latch` ticks as it closes and again if the hand retreats past
  > `ringReArm` and pushes out afresh. The *disc* keeps its own faster clock — it is in from the edge
  > and standing still after `spaceCreateEntrance` of the sweep — because the gesture is a thing that
  > appears and then a thing that fills.
  > **Both create defects were this one distance being two.** The first asked for three pages and
  > closed the ring after one, which could not be performed at all: against the damping ceiling three
  > pages needs longer than a trackpad stroke lasts, so the ring closed and the release made nothing,
  > every time. The second brought the distance down to a page a hand can cover and left the ring
  > closing a third of the way in, on the reasoning that a ring should promise rather than receipt —
  > which is true of a ring that is promising something. This one promised and did not deliver, so all
  > the early close bought was a more convincing way of being told the wrong thing. **A read-out that
  > is not the threshold is a read-out of nothing.**
  > **The resistance is distance and stiffness.** A page is twice what a switch costs, which is the
  > asymmetry `TokenCheck` holds — against the **widest** the column gets, since a create that cannot
  > be finished in one stroke is a dead end rather than resistance. And the column does not follow the
  > hand out there: past the last Space its travel bends over against `spaceCreateGive`, 1:1 under the
  > fingers at first and stiffer with every point of push, so a whole page of hand leaves it a little
  > under half way out and the last third of the ring is paid against a column that has all but
  > stopped. A flick is no longer excluded by how the gesture *ended*, and that is not a relaxation: a
  > rule that makes a closed circle mean nothing in some releases is the same lie in a different place.
  > **The release is a hand that kept going.** Its duration is the distance left over the speed the
  > fingers let go at (`Motion.spaceSettle`), not one fixed number — released a tenth of a page from
  > home the column used to crawl the last 28 pt over the same 0.18 s it took to cross a whole page
  > from a flick. And the *whole* read-out travels on one clock: the column, the still, §8.2a's wash
  > and this strip are all functions of one number, but only the first two are layer properties, so
  > animating those and setting the rest outright made the dots snap to the Space they were heading for
  > while the column was still a third of the way there. `SpaceSwipeSettle` tweens the number instead,
  > and every frame of the gesture — finger down or not — is drawn the one way.
- The Space pill names the active Space; click opens its menu (the name, then Manage Spaces…).

### 3.6 Content pane
Opaque, **flush** to the window's top and bottom, flush to the window edge the sidebar is *not* on, and
flush against the sidebar. Only the two corners on the edge it **shares with the sidebar** are rounded —
under §4's bar, the two top corners, against the bar (`CardEdge.top`, 2026-09-24) —
at the window's own corner (`WindowCorner.radius`), so they nest with the window's own corners instead
of leaving a crescent of glass inside each one. With the sidebar on the right (§3.9) the whole thing
mirrors, corner fill and all.

> **The window's corner is the reference's 25 pt by default.** Settings ▸ Appearance ▸ *Match macOS
> corners* gives the 16 pt macOS draws for its own windows instead — measured on macOS 27 for a
> titled, full-size-content window with or without a toolbar — and the pane's corners follow either
> way. The floating panels keep 25 pt (`panelCornerRadius`) whichever corner the window wears. The
> flicker on focus is not the corner (§2).
> **Corrected.** This said "inset 8 pt from the sidebar and from the window's top, right and bottom
> edges", and called the gap "what makes the whole thing read as floating". The reference has no gap on
> any edge — the page runs to the glass. The floating read comes from the window's glass and its shadow
> against the wallpaper, not from a moat around the page.

**The pane carries the glass edge.** It is opaque, so the chrome's material stops dead at its leading
edge and the two planes met with nothing between them. A `Line.border` hairline runs down that edge,
following the rounded leading corners and nothing else — the same edge every other glass surface has.

**Hiding the sidebar gives the page the whole window — traffic lights included.** They used to keep
their place in the titlebar and float over the page, which meant the one piece of chrome that did *not*
go away was sitting on top of the site's own navigation. `⌘S` means "give the page the window", so the
lights are hidden with everything else and come back the moment there is a sidebar to put them in —
including §3.8's peek.

**The sidebar's plane is a window drag handle — and only the plane.** Pressing anywhere that is not a
control moves the window: the control row, the grid's background, the rule under `+ New Tab`, the empty
list below the last tab. `NSTableView` swallows that press by default, which left the top 52 pt as the
only place in a 280 pt column you could pick the window up by.

> **One window, one handle** (M1). §3.2b's page bar is chrome too, and it used to move the window as
> well — so with the sidebar out there were two drag surfaces, one of them the band the user is aiming
> at for the pill, the toggle and the history cluster. It is over the *page*, inside the card, clipped
> to the page's corners, and it no longer moves anything. The exception is a hidden sidebar: with the
> column put away that bar is the only chrome above the page, and a window whose only handle has been
> put away is one you cannot move. Asked at mouse-down rather than stored, so it cannot be a copy of a
> chrome state that has since changed.

> **Every control has to say so, one at a time.** `NSView.mouseDownCanMoveWindow` answers `true` for any
> view that draws no background of its own, which is every glass surface in Luna — so on a window that
> moves by its background, the press that should have picked a pinned tile up picked the *window* up
> instead, and the tile never saw it. `GlassButton`, the URL pill, a Space dot and the resize handle all
> answer `false`, and a `GlassBackingView` hit-tests to nil: it is decoration filling its host edge to
> edge, so wherever the host has no glyph it was the deepest view under the pointer.

**The page is revealed, not resized.** For the length of a chrome transition its width is a constraint of
its own, set to the *destination* width before the chrome starts moving, with the page anchored to the
card's trailing edge. So a sidebar collapse costs WebKit **one** relayout instead of one per frame of a
0.20 s slide, nothing under the pointer shifts, and a heavy site stops stuttering on `⌘S`.

> **That width is never the resting state.** It was, and a constant carries no relationship, so it had to
> be re-derived from `bounds` on every layout pass — and a constraint constant written from inside
> `layout()` is not reliably picked up, because the pass that would read it has already run. A window
> resized in one jump (the zoom button, or a hidden sidebar) left the page at its old width with the
> pane's own grey showing beside it. At rest the page is pinned on all four edges and Auto Layout keeps
> it right for free; the width constraint is swapped in for the transition and swapped back out at the
> end, with a watchdog on the duration so a dropped completion handler cannot strand it.

Entering page fullscreen animates the pane to fill the window over 0.3 s.

### 3.7 Sidebar resize handle
An invisible 8 pt grab strip on the sidebar/content divider — whichever of the sidebar's two vertical
edges is the one the page is on. Drag resizes within 220–420 pt, double-click resets to 280. With the
sidebar on the right the pointer's meaning inverts: the width asked for is measured back from the
column's far edge.
> **Nothing is drawn.** §3.7 asked for a `◁|▷` glyph to fade in on hover, and on screen it read as a
> piece of UI that had come loose: a small mark floating over the page, attached to neither surface,
> appearing for no reason the user had asked for. The resize cursor already says the divider is
> draggable, which is what every native split view relies on.
> **This was drawn, hovered, dragged — and did nothing.** `SidebarViewController` reports the width out
> through `onWidthChange`, and nothing was ever connected to it; the same was true of the sidebar toggle
> and of committing text in the URL pill. `AppDelegate.wireSidebar` is where all three now land. A live
> drag applies the width **unanimated** — the pointer is the animation, and a 0.20 s spring per drag
> event leaves the divider permanently behind the mouse.

---

### 3.9 Which side, and where the tabs go
**Only the sidebar has a side.** `Settings.tabsPosition` is Left or Right — Settings ▸ Appearance ▸
**Sidebar side**, a row that exists only under the sidebar layout. §4's tabs always start at the strip's
leading edge: the top bar offered Left / Centre / Right until 2026-09-25, and the choice was removed. A
stored `centre` from then no longer decodes and reads as the left. **The default is Left.**

> **The traffic lights do not follow the sidebar.** macOS puts them at the window's top-left and offers
> no API that says otherwise, so a right-hand sidebar leaves them floating over the page's top-left
> corner — which is what every browser that offers this does. §3.1's control row therefore stops
> reserving their space when it is not the thing they are on, and closes up around it.

### 3.8 Hover-peek — the hidden sidebar

With the sidebar hidden, pushing the pointer into the window's leading **4 pt**, or anywhere past that
edge outside the window, brings it back **over** the page after §6's 0.10 s intent delay, and lets it
go again 0.10 s after the pointer leaves the strip, the space past it, and the sidebar itself. In
fullscreen the strip is the screen's edge (1 pt), and going up to the menu bar brings it out too.

**The strip starts below §3.2b's band.** The top `pageBar` points of that edge do not peek, because with
the sidebar hidden that corner is where §3.2b puts the sidebar toggle — and a strip that ran the full
height pulled the sidebar out from under the pointer on its way to that button. The button then moved a
column's width to the right, the pointer followed it off the strip, the peek closed, and the button went
back: it could not be hit at all.

> **Dia's reach, measured 2026-09-24.** It was 4 pt, then 24, then 44, because a strip inside a
> window edge has to be aimed at. 44 slid the sidebar out over controls near the page's edge. Hovering
> Dia with its sidebar hidden showed it opens within 3.5 pt of its window's edge and anywhere past it,
> outside the window — so shoving the mouse left cannot overshoot, and the strip can be narrow. The
> window's edge is watched as well as the strip, because a quick move steps over 4 pt without landing
> in it. The menu bar in fullscreen is read from the pointer every 0.10 s, only while fullscreen with
> the sidebar hidden: macOS's own menu bar slides over any strip of Luna's at the top.

- **A pop-out keeps it out.** The Downloads and History lists stand on buttons at the sidebar's foot
  and reach past it, so the pointer has to leave the sidebar to use them — and the peek closed under
  the list. While either list is open, a peeked sidebar stays until the list is closed. A list never
  brings a hidden sidebar out by itself: one that a download opens stays in the corner.
- **The page does not move.** Only the chrome's leading constraint and its opacity animate; the card's
  insets stay collapsed, so nothing reflows for a glance at the tab list.
- The hidden sidebar parks at `-width` rather than collapsing to zero width: it keeps its layout, and it
  is one constraint away from coming back.
- The traffic lights come back with it, and go again with it — **on its clock, not ahead of it.** Shown
  and hidden outright they arrived before the sidebar had and were gone before it had left. They now
  change inside the sidebar's own `sidebarCollapse` transaction: parked, they stand where the sidebar is
  parked (off by its width on a leading sidebar; in place on a trailing one), transparent and hidden;
  a peek slides and fades them in with it, and a closing peek slides and fades them out and hides them
  only once the fade has run, since a light at alpha 0 still takes clicks. Windowed and fullscreen alike.
- **In fullscreen the lights still show their symbols under the pointer.** A window button draws its
  ×, − and + only when its superview says the pointer is in its group (`_mouseInGroup:`, measured on
  macOS 26: the button asks its own superview). AppKit's titlebar answers that; fullscreen moves the
  three into `TrafficLightStrip`, which answered nothing, so they were blank circles. The strip now
  tracks the pointer over the three and answers for them, as the titlebar does.
- **The peeked sidebar stands on a plane of its own** (`Glass.peekPlane()`). The window's glass is
  behind the content pane, not in front of it, so a sidebar floating over the page had no background at
  all and the page read straight through the gaps between its rows. The plane is the same `.sidebar`
  material the window is made of, a sibling of the chrome so the host's clipping is not between the
  material and what it samples, sharing the chrome's four edges so it slides with it.
- **It is rounded on its trailing edge, and nowhere else** — §3.6's seam read the other way round. When
  the sidebar is on, the pane rounds the edge it shares with it; when the sidebar is floating in front
  of a flush pane, the corner belongs to the sidebar. `Glass.backing` takes a `maskedCorners` set and
  clips to it, because `NSGlassEffectView` has one radius and no corner set of its own.
- **And it carries the edge itself** (`rimmed`). §3.6's hairline is drawn by the *page*, on the side
  where the page meets the sidebar; a sidebar floating over a flush pane has no page edge to draw it, so
  the plane takes the same `Line.border` hairline round its own rounded edge. A material with no edge on
  it reads as a smudge rather than as a surface.
- **Nothing blurs the page.** Liquid Glass composites what is behind the *window*, and
  `NSVisualEffectView` at `.withinWindow` will not sample a `WKWebView`'s out-of-process layer — a
  hand-built plane of scrim + frost + tint was tried and the page came through it perfectly sharp. What
  the material gives instead is the right *surface*, which is what "floating" meant: over a website the
  peeked sidebar wears exactly the finish it wears over the wallpaper.
- The asymmetry is deliberate: the same delay guards both edges, because the pointer leaves the trigger
  strip the instant the sidebar arrives over it, and a zero-delay close would flicker.

---

## 4. Top-bar layout

One 50 pt bar spanning the window, and **nothing under it**: the page starts below the bar, with its two
top corners rounded at `WindowCorner.radius` the way §3.6 rounds the corners against the sidebar.
> **50 pt, not the sidebar's 52 (2026-09-24).** `TopBarMetrics.barHeight` is twice the traffic lights'
> centre line, so the bar's middle is the lights' line and a 36 pt tab has 7 pt above and 7 pt below it.
> At `topBarHeight` the tabs stood 7 pt from the window's top and 9 pt from the page.
> **History and Downloads open `historyPopoutGap` (5 pt) off the capsule's glass**, as §3.5's do off
> theirs. The gap was measured from the button, which sits `capsuleInset` inside the capsule, so the list
> stood 9 pt off it (`PopoutShelf`).
> **A Space switch morphs the bar (2026-09-24).** The Space capsule grows or shrinks to the new name frame
> by frame (`TopBarSpaceName.widthMorph`), and the Downloads capsule, the separator and the tabs' edge
> move with it; the kept tabs' plate does the same between the two Spaces' widths
> (`TopBarPlate.frameMorph`). Glass only changes shape on screen when its frame really changes, so both
> are laid out on every frame rather than animated as layers. After a swipe they take the swipe's spec;
> otherwise `Motion.spaceSettleSlowest`. A click switch also fades the old Space's tabs out where they
> stood and the new ones in; a swipe has already carried the run out, so its old tabs go at once.
> **A Space swipe moves the tabs (2026-09-24).** §30.9's two-finger swipe over the Space capsule moves
> the whole run of tabs with the fingers — one point per point of the Space's swipe span, fading as it
> goes — and a release carries it the rest of the way at the hand's speed (`Motion.spaceSettle`, one
> clock through `SpaceSwipeSettle`), switches, and slides the next Space's run in from the other side on
> the same spec. It used to move only the name, then snap back and swap every tab in one frame. The
> Space's name goes with the tabs, out of its capsule and in from the other side after them (a click on a
> dot still pops it). No haptic: one was tried at the half-page crossing and taken out.
> **An opened Command Bar stays inside the window.** Its glass rises above the tab only as far as the
> window's top edge allows (`CommandBarMetrics.edgeClearance`); the field stays on the tab's line. The
> same holds for §3.1's and §3.2b's pills, which also sit closer to the top than the bar's margin.
> **A new tab is kept wholly in view.** It is scrolled in when it opens, and the strip follows the tab on
> screen through any change of size until the user scrolls the strip themselves. It was cut off because
> tabs were sized to their titles and widened when the page's title arrived; they are one width now.
> **The bar has no glass of its own (2026-09-24).** It stands on the window's plane, as the sidebar does.
> It carried a `.topBar` sheet over that plane, and the sheet's bottom edge read as a separator line
> between the bar and the page; with the page's top corners rounded, the notches also showed the plane
> rather than the bar.

`[lights] [back · forward] [kept tabs · kept folders] [open tabs …] [open folders] [|] [capsule] [Space]`
> **The bar has no address, and no page bar under it (changed 2026-09-24).** A click on the tab on
> screen opens §9.1's Command Bar on its address, as `⌘L` does; a click on another tab only switches to
> it. **The bar grows out of the tab** the way it grows out of §3.2's pill (`CommandBarAnchor`): it takes
> the tab's place, opens down out of it and folds back into it, and the tab and its selected pill are
> hidden while it is up. Its `span` is the tab strip, so a bar wider than the tab widens along the strip
> and never over the traffic lights or back and forward. It opens at once and morphs out of the tab's own
> frame and corner — width, place, height and corner together on `commandBarMorph` — and folds back the
> same way. A **double-click renames the tab in place**: the second click lands on the bar standing where
> the tab was, which closes **at once** and hands over to the rename on that same click
> (`CommandBarAnchor.onDoubleClick`). It used to fold back first, and the rename waited out the fold; the
> page was also handed the keyboard on the way, which could take it straight back off the name field.
> Waiting out the double-click interval before opening made every single click half a second late. The
> rename uses the column's own name field on the tab's row.
> Back and forward are §3.1's `NavCluster`
> before the tabs — back alone until there is a forward — reload is `⌘R`, and the sidebar layout comes
> back from Settings ▸ Appearance ▸ Layout. §3.2c's load line runs along the window's top edge, as it
> does whenever no address is on screen.
> **Both ends of the bar are the same object at the same height**: the plate holding the Space's kept
> tabs on the left, the action capsule and the Space's own cylinder on the right, one piece of `.control`
> glass each, 36 pt tall (`TopBarMetrics.lineHeight`). The open tabs stand at that height too.
> **One gap between any two things on the bar** — 8 pt (`TopBarMetrics.gap`) between the plate and the
> first tab, between two tabs, before the hairline and the capsule; 12 pt (`lightsGap`) after the green
> light, which has no edge of its own and at 8 read as touching the plate. It used to be three numbers
> and read as uneven even where each had its reason.
>
> A folder is a tab: its header is `tabWidth`, and folded with nothing showing it is exactly a tab's
> shape. Open, its plate keeps `folderPadding` past its first and last tab — the column's
> `groupMemberTrailingInset`, 8 pt, so a folder holds its tabs alike in both layouts — and
> its tabs stand `folderLift` (1.5 pt, the column's gap between rows) in from its top and bottom. Flush,
> a lit tab lay on the plate's ends; at the column's 4 pt it still looked pressed against the rounded end.
>
> The room after the lights is worked out against the window, before the bar's constraints are solved.
> Worked out after, it waited for a layout pass nothing asked for: switched to from a hidden sidebar,
> whose lights were hidden, the back button and pinned tabs stayed under the lights
> (`TopBarLightsTests`).

- **The strip draws everything §3.4's list draws**, in one line: §3.3's tiles, §3.4b's kept tier and its
  folders, then a hairline, then the day's tabs and folders.
  > This supersedes §30.12's claim that tabs are invisible in this mode.
- **The bar is built from the sidebar's own parts, not look-alikes.** One tab, one class, in both layouts.
  - **Kept tabs are §3.3's tiles, on the plate** — `GlassButton`, dormant, with the hover wash and press
    swell — edge to edge from the plate's head. Each is a box as tall as the plate with the plate's own
    corner, and at rest it is only its icon on the plate (`showsWell` off): the plate is the shelf. The
    pointer or the selection brings the glass out, so the lit one fills the plate top to bottom and its
    ends meet the plate's exactly. It was the grid's 42 pt, then the row pill's 35, then a padded 28 —
    which read as a box floating in a box.
  - **The kept tile you are on carries §3.3's light** — the same `EssentialGlowView`, in `FaviconTint`'s
    colour for that site, blooming on a click and never sliding between tiles. Its ring stands on the
    plate's edge.
  - **Open tabs and folders' headers are §3.4's rows** — `SidebarRowView` itself, configured from the
    same `SidebarRowContent`: the favicon at the column's inset, the title faded rather than cut, the
    unread dot, the loading shimmer, the speaker, the close glyph on the row the pointer is on, a
    folder's chevron. **Every tab is `tabWidth`, 172 pt, whatever its title** — Dia's width, measured off
    its tab strip on 2026-09-24 ("New Tab" and "Roosta Deck Board" both 172 pt, 176 pt apart); a longer
    title fades. Tabs sized to their titles, between 120 and 180 pt, made a row of different lengths that
    shifted whenever a page's title arrived. A folder's header is still as long as its name. Two open
    tabs stand `tabGap`, 4 pt, apart — Dia's 176 pt pitch less its 172 pt tab — not the bar's 8 pt gap. Rows draw no fill: the
    bar keeps the column's **two `RowPillView`s**, one selected and one hover, and moves them between
    rows on §6's `selectedRowMove` and `rowHover` — so the selection slides rather than blinks. Rows do
    not swell; they are rows, not buttons (CLAUDE.md).
  - **An open folder is one object on the bar**: its name, a hairline divider with the bar's gap either
    side, then its tabs edge to edge, sized as any tab is, all on a plate of its own — the
    Space's plate's glass and height. No chevron: the plate is what says the folder is open. The pointer
    anywhere on a folder — its name, its tabs, the room between them — lights its plate the way the
    column's plate closes round a folder: §3.4's hover wash with the column plate's `Line.border` hairline,
    on `controlHover`, and the folder's name takes no hover pill of its own. The Space's plate does not
    light; it is the bar's shelf, not a thing the pointer is in. A kept folder
    is the same, on a plate of its own beside the Space's — the Space's plate holds §3.3's tiles and
    nothing else. A folder's tabs are rows with their titles in either tier; a kept folder drew them as
    bare tiles for one build, and read as a second grid.
  - **Arriving and leaving are the column's too**: a new tab fades up into its place on `tabInsert`, a
    closed one fades out where it stood, and everything already on the bar slides. A view is placed with
    animation off the first time it is placed — Luna's recurring "spawns at the left and flies there" bug
    — and only its fade arrives. Glass does not follow an implicit frame animation, so opening, the plate
    is at its full width at once and the tabs fade in on it while the run slides. Shutting is one movement:
    the run slides and the plate morphs down to the name on `tabInsert` (`TopBarPlate.morph`, the Space
    plate's reshape), and the tabs fade on the quicker `folderShutFade` — on the full 0.22 s the titles
    were still readable as the plate slid out from under them. Held at full width until the fade was over and then
    snapped to the name, it read as the bar lagging a beat behind the click; snapped first, the tabs
    flashed out on the bare bar.
- **There is no address bar on the bar itself.** The active tab used to swell into a 266 pt URL pill in
  the middle of the run; with tabs that carry their own titles that was a fourth shape among three, and
  the whole run jumped a pill's width every time the selection moved. The page bar under it holds the
  address, and `⌘L` hands it to §9.1 there.
- **A folder opens along the bar**: folded it is its header on its plate, open it is that header, the
  divider and its tabs. Pressing the header folds and unfolds it and does nothing else — it is
  not a tab, so it cannot take the window anywhere — and a press that moves carries the folder instead,
  the column's rule. `isCollapsed` is the column's own flag, so a folder is open in both layouts or shut
  in both.
- **Each tier keeps the column's slot order.** The bar drew loose tabs before folders for one build; that
  was fine while the run was read-only and wrong the moment it could be dragged, because an order the bar
  imposes is an order a drop cannot express — a tab carried past a folder went back in front of it.
  Folders still land after the tabs in practice, because that is the order they were made in.
- **A hairline divides the pinned section from today's tabs** — the Space's plate and any kept folders
  on one side, the open tabs on the other — the bar's own separator, a gap either side. It only comes
  out when there is something on both sides of it.
- **No reload button** in this layout — the reference omits it. Reload is `⌘R`.
- **The selected tab carries §3.2a's sliders glyph**, one chip before its close glyph, because the bar
  has no address pill to put it on. Only the selected tab: the site settings are about the page on
  screen, and a glyph on every tab would take title room from all of them for a page you are not on.
  The selected tab keeps its close glyph when the pointer is elsewhere, so the sliders always have the
  same neighbour and nothing moves under a hand on its way to them. The pop-out stands off the tab's
  edge, not the glyph's (`PopoutShelf`). The column's rows never draw it — the sidebar's URL pill has
  it a row above.
- **A kept tile's right-click has *Site Settings…***, because a tile is an icon with no room for the
  glyph. Chosen on a tab that is not on screen, it selects that tab first — the settings are the page
  on screen's — and the pop-out stands on the tile. Rows have the item too.
- **The two glyphs at a tab's end stand on one line by their ink.** SF Symbols centre their boxes, and
  the boxes carry different margins: the sliders stood 0.75 pt below the close glyph. `RowGlyphView`
  redraws each symbol with its ink centred, measured once per symbol and size.
- The strip scrolls horizontally when it overflows; the active tab is always scrolled into view.
- **Right-clicking a tile or a row opens the same menu the column opens** — §3.4a on a tab, §3.4b on a
  folder. The one difference is where a name is typed: the column types it on the row, and a bar row is
  as wide as its title with no room past it to type a longer one, so the bar's *Rename…* asks in a
  dialog. Same items, same order, same verbs on `BrowserSession`.
- **The run starts at the strip's leading edge**, and the plate starts with it. Where it sits is not a
  setting (§3.9).
- **The Space is a cylinder of its own at the trailing end**, after the action capsule
  (`TopBarSpaceCapsule`). It headed the plate of kept tabs until 2026-09-24; the switcher is about where
  the window is rather than what is in it, so it stands with the controls, where the profile button was.
  > **Under the pointer the name steps up and §3.5's dots come out beneath it**, one per Space — the
  > column's own `SpaceDotsView`, without its pill and a size down (a 5 pt dot, a 12 pt name). A click on
  > a dot goes there. At rest they are hidden: a bar has words and no room, and six dots say less than
  > the one name they stand for until the hand is asking which of the others it can reach. There are no
  > arrows; the name and the dots are the whole control.
  > **The name pops when it changes**, flaring from 1.08 and settling on §6's `tabInsert`, because it is
  > the only thing on the bar that says the whole window has moved.
  > **§30.9's two-finger swipe over the name** changes Space, with the name as its ruler. While the
  > fingers are down the dots read the gesture out and the name is pushed the way they are going. Past
  > the last Space it still makes one.
  > **Right-click is §8.2's colour menu**, the same one §3.5's dot carries — `SidebarMenu.colours`.
- **Only the empty bar moves the window.** The plate, the name, every tab and the capsule keep their
  press. In the titlebar the window server decides whether a press moves the window before the app sees
  it, from AppKit's private `_opaqueRectForWindowMoveWhenInTitlebar` — empty for every plain `NSView`
  whatever its `mouseDownCanMoveWindow` says, the bounds for an `NSControl` — so a tab row dragged the
  window as well as itself. The row, the name and the plate are `NSControl`s for that reason.
- **Right-clicking the empty bar offers New Folder**, the column's menu for its own empty part.
- **Action capsule**: its own rounded glass capsule, separated by a vertical hairline, holding
  `[+ new tab] [history] [downloads]`. Extension action buttons dock here when extensions ship
  (v2) — build the capsule to host a variable number of items now.
  > **History is here because there is no sidebar to put it in**, and it sits beside Downloads because
  > §3.5 pairs the same two at the other end of the window. The profile button left on 2026-09-24 — it
  > was wired to nothing — and the Space's cylinder took its place after the capsule.
  > **Corrected: the capsule is one glass surface, not three merged ones.** It gave each item its own
  > `.control` backing and handed them to `NSGlassEffectContainerView`, on the theory that Liquid Glass
  > unions neighbours within `spacing`. On screen it did not: three separate bright circles, each with
  > its own specular rim, and the white `+` and `↓` washed out against those rims. The glass is applied
  > once, to the capsule, at full radius; the items inside it are bare glyphs.

### 4.0a Dragging on the bar (§6.6)
The column's gesture turned on its side: press a tile or a row and move, and it lifts off the bar and
follows the pointer's `x` along the bar's line, with the run opening a gap under it. The lift is the
column's own `SidebarDragLiftView`, and it morphs between §3.4's row and §3.3's tile as it moves onto the
plate exactly as it does crossing the column's grid boundary. Tracked by hand, not by AppKit's drag
session, for §6.6's reason — a session's snapshot floats free in two dimensions and the run stays still
under it.
- **The run holds still under the hand.** A centred run would otherwise re-centre the moment its lifted
  tab left it, sliding every tab half that tab's width under the pointer, so the drop landed one place
  off from where it was aimed. The start is frozen for the length of the drag.
- **The run is read at the lift's leading edge**, not at the hand: a tab passes its neighbour once its
  edge is past the neighbour's middle, the same distance either way. Read at the hand, a tab held by its
  right half and put straight back down found the neighbour that had closed up under it and moved one
  place along.
- **Along the run** is a reorder inside its own tier.
- **Past a folder's header is inside it**, at the front when it is open and at the end when it is shut —
  the column's rule. While it is the target the folder's plate grows round the room the lift is opening
  in it and lifts with §3.4's hover wash, so the drop reads as going in. A shut folder opens on the drop
  so the tab is not swallowed out of sight.
- **Onto the plate or off it** changes what the tab is: among §3.3's tiles it is pinned (and refused past
  the Favorites cap, as the grid refuses), inside a kept folder it joins that. §3.3's dashed slot marks
  where a tile is about to land.
- **Brought to the plate, a lift opens the column's two wells (§3.3a) on it**: §3.3's empty tile when
  nothing is pinned yet, and a dashed row with a folder glyph at the end of §3.4b's tier. A tab dropped
  in the row starts a new kept folder with the tab inside (`reorderTab` makes it). They open only when
  the lift comes within a tile's reach of the pinned section: opened the moment a tab left the ground, they pushed
  every tab after the plate a hundred points along, out from under the hand. Not in a §5.6 window, which
  keeps nothing.
- **Over the Space's name**, the dots come out and a tab held on one goes to that Space. The rest of the
  name is not a landing.
- **A folder can be carried too**, as its header, and lands beside other folders rather than in them.
- Nothing is committed until the mouse comes up — one `reorderTab`, one undo entry. Escape cancels. The
  lift settles into the gap before it hands over, and the tab it stood in for is out of the run until the
  model has moved it, so it is never seen back where it came from.

### 4.1 Switching layouts
**The switch is a setting, not a button.** `Settings.chromeLayout` (`⌘,`) chooses the layout; the sidebar
toggle and `⌘S` only hide and show the sidebar within it. The two are different decisions taken at
different rates — one is a reflex, several times a minute, the other a preference taken once — and a
control that did both meant the reflex silently changed the preference.

When the layout does change, sidebar width collapses to 0 while the top bar's height animates 0 → 52 and
its contents stagger in at 20 ms intervals. Total 0.3 s. Traffic lights re-anchor in the same transaction
— never as a second step, or they visibly jump.

> **A layout pass must never be caught in that transaction.** The switch calls `layoutSubtreeIfNeeded()`
> with `allowsImplicitAnimation` on, and any `layout()` that sets subview frames from `bounds` then has
> every assignment routed through the animator instead of landing. Coming back from top-bar layout, the
> sidebar drew its control buttons 1001 pt to the right and its list 1070 pt wide — the frames the pass
> computed were correct and were never applied, and the sidebar looked empty. Bounds-derived frames are a
> consequence of the layout, not a change to animate: they go through `Motion.immediately`. The animation
> belongs to whatever moved `bounds`.

> **`NSTableView` does not survive being hidden.** While the top bar shows, the sidebar is `isHidden`
> inside a 52 pt host, so the list has no visible rect and AppKit releases the row views it was
> recycling. The list reloads when its layout comes back on screen.

---

## 5. Downloads — the list, and how a file gets to it

**One surface, in both chromes.** Everything downloaded — open, reveal, retry, clear — is §3.5's
pop-out at `downloadsPanel`, standing on whichever Downloads button the layout shows: down from §4's
capsule, up from §3.5's cylinder, and `⌘⌥L` opens the same thing. It also puts itself up when a
download starts (§5.0) and when one lands, and counts itself down after **4 s** unless the pointer is
on it.

> **A §5.6 window's downloads are its own.** The one list asks the window it stands in which Space to
> show, so an ordinary window never lists a private one's rows. A retry goes through the session the file
> came from. Closing the private window drops its rows and stops what is still coming in — files already
> in `~/Downloads` stay — and its quarantine record keeps the flag but not the page or file URL.

- Row: `[file-type icon 34] [filename, middle-truncated, 14 pt] [size or state]`, with §3.2c's line
  under it while the bytes are moving — see §5.0, item 4.
- Middle truncation is required — `97103328759-202…01-2026-08-31.pdf` keeps both the prefix and the
  extension, which head- or tail-truncation would each destroy.
- **Completion is announced on the button the file was thrown at**, in both layouts, by
  `AppDelegate.announceCompletion` → `downloadsSite()`. A list already standing open is showing that
  row finish and is left exactly as it is.

**The list is a pop-out, not a panel.** §15.3's list was an `NSPanel`: a standard titled utility window
with a table and a row of push buttons. Pressing a button in Liquid Glass chrome and being handed that
is a different application answering; it takes focus off the page, it has to be closed rather than
glanced away from, and it was the only surface in Luna that looked like it was built in 2012.

> `PopoutPanelView` is the shared surface: sheet, glass body, `Shadow.popover`, the two clamps and the
> spring. The only thing that differs between History and Downloads is **which way it grows** out of its
> button, so the caller says `.above` or `.below` and nothing else changes.
> **Gotcha (crashed the app, found by runtime bisect):** **never set `frameCenterRotation` on a view that
> contains a `Glass` backing.** `Glass.backing` puts an `NSGlassEffectView` inside, which lays its own
> `contentView` out with constraints — and Auto Layout cannot express a rotation, so the engine returns
> **NaN** and AppKit traps in `_NSViewValidateGeometry` ("Invalid view geometry: y is NaN") on the next
> layout pass, with no frames of ours in the stack. It was a rotated square being used as a pointer
> tail, and the answer was a `CAShapeLayer` mask on an unrotated view of the same bounding box.

#### The completion popover — **removed 2026-09-21**

A download landing used to put up a second surface: an `NSPanel` floating **outside** the window above
the top edge, ~330 × 58 at radius 14, with a pointer tail down into §4's Downloads button, a
middle-truncated filename, a confirm button and a 4 s timer. It was built as §30.15's primary surface,
with the list behind it as secondary.

It was aimed at one chrome and redundant in the other. A body that floats above the window's top edge
with its tail pointing *down* is a shape that only exists for a button at the top: hung off §3.5's
cylinder in the bottom-left it appeared in the opposite corner of the screen with its tail in the
sidebar toggle, answering the right event at the wrong end of the window. And in the top bar, where it
was at least aimed correctly, it was a card repeating what the list underneath it already said — two
answers to one question with one floating over the other.

So there is one answer now, and §5.0 is why it can be: a file that has just been *thrown* at a button
should be found at that button. `DownloadManager` no longer knows what the announcement looks like; it
fires `onFinish` and the host puts the list up on `downloadsSite()`'s anchor.

### 5.0 Arrival — the file goes to the button

A download **starting** was the event with nowhere to happen. Everything §5 had was about a download
*finishing*; until then the only thing that had changed was a number inside a panel nobody had open.
So:

1. **The file's own icon leaves the page on an arc** and lands on the Downloads button — the real
   file-type icon at `downloadsFileIcon`, carrying `Shadow.popover` because it crosses an arbitrary
   page, shrinking to `glyphSize` on the way, solid until the last sixth and then gone.
   `downloadFlight`: 0.30 s, **linear**, and the linearity is the point — see 2.
2. **It is a thrown object, and the physics is in the path.** The quadratic's control point is the
   **corner** of the box the two ends make, nudged away from the landing by one icon, so
   `x(t) = origin.x(1−t)² + landing.x(1−(1−t)²)` and `y(t) = origin.y(1−t²) + landing.y·t²`:
   horizontal speed decaying, vertical accelerating as the square. It covers the ground first and
   turns into the button at the end, in both layouts, and it arrives with pace for the catch to
   answer. A timing curve on top of this is a second acceleration fighting the first.
   > **What this replaced, and why.** The first build lifted the *midpoint* straight up, on the
   > reasoning that a lob goes up before it comes down. It does — but a lob to a button in the
   > **bottom** corner leaves the page in the wrong direction and then comes back, and the eye
   > follows that as a detour rather than as a throw. `easeInOut` made it worse at the other end:
   > the icon *slowed down* into the button, which is the one moment it should be arriving with
   > pace, so the catch was answering nothing.
3. **The button's glass catches it**: `downloadCatchSwell` (18 %) springing back to rest on
   `downloadCatch`. It is the **capsule** that bulges, never the glyph inside it — §6's hand-up rule,
   for the same reason presses use it. The swell is bigger than a press's 5 % because a press is the
   user doing something to the button and this happens in a corner they are not looking at.
4. **Then §15.3's list opens underneath, with the bar running** — `[filename] [4.2 MB of 18 MB]` and
   §3.2c's line, `loadLineHeight` of `Accent.tint` **over a `Surface.hover` track**. The track is the
   one difference from the address bar's line: a pill is its own track and a row is not, so without
   one the line says how far the bytes have come and nothing about how far they have to go.
   It counts itself down after §5's 4 s, and hovering it stops the clock.

**Both chromes, one animation.** §3.5 puts Downloads at the bottom-left of the window and §4 at the
top-right; the arc is drawn between two points and knows nothing else, so the layout decides where the
file goes and not what happens to it. `AppDelegate.downloadsSite()` is the single place that answers
"which button", for the flight, for the list and for `⌘⌥L` alike.

**It leaves from the pointer.** WebKit does not say which element started a download or where that
element was drawn, and asking the page would be Luna running script on every site to decorate an
animation. The pointer is where the link the user just clicked was, which is almost every download;
the centre of the content is the fallback for the rest, and a file appearing to leave from the middle
of the page is a thing that came from the page.

**A download the user declined never flies.** The flight fires when the destination is settled, not
when `WKDownload` arrives — §15.4's confirmation sits between the two, and a file thrown across the
window behind a modal sheet is a flight nobody sees for a download that did not happen.

- **Reduce Motion: nothing flies and nothing bulges.** The list still opens — that is information,
  not motion.

---

### 5.1 Completion animation — the particle sweep — **removed 2026-09-21**

The filename in the completion popover dissolved into ~1200 particles and reassembled: a directional
left → right dissolve over **0.22 s**, a settle back into place over **0.18 s** with a 0.04 s
per-particle stagger, **0.40 s** total, drawn as **one composited node** rather than 1200 `CALayer`s
(`CAEmitterLayer` could not do it — a simulation gives no handle on an individual particle, so
"settle back into place with a stagger" is unreachable, and one `emitterPosition` cannot sample glyph
shape). It cost ~0.3 ms of an 8.3 ms frame at 120 Hz.

It drew the popover's filename and nothing else, so it went when the popover did. The motion §5 has
now is §5.0's, at the other end of the download: the arrival is the thing worth animating, because it
is the thing the user has no other way to find out about.

---

### 5.3 First run — the installer, and the screen after it

Two surfaces a user sees before Luna has done anything for them, and the only
two that have to work on a Mac with no Luna data on it at all.

**The disk image** (`Tools/make-dmg.sh`, `Tools/dmg-background.swift`). Luna.app,
an Applications alias, and an arrow between them, on the moon used as a light
source: an enormous crescent bleeding off the top-right corner, soft enough to
read as where the light is coming from rather than as a logo printed twice.
The plane is artwork (`assets/dmg/dmg-background-*.jpg`); the arrow and the one
line of type — "Drag Luna into Applications" — are drawn over it at build time,
because type that has been through a resampler is the one thing on this page a
reader looks at closely.

It is **dark, with a light chip under each icon label**. Finder draws those two
labels itself and takes no colour, so the ground under them is the only lever
there is. Measured on macOS 26, each plane opened fresh under each appearance:

| | light system | dark system |
|---|---|---|
| light plane | black labels | black labels |
| bare dark plane | **black labels — on near-black** | white labels |
| dark plane, chipped | black labels | black labels |

A dark system picks the label colour from what is behind it; a light system
draws black whatever is there — so a light ground under the name is black text
on both, which is what lets the dark plane ship. The chip is a capsule sized to
the name and centred on the icon's column: a diffuse pool of light does the
same job and reads as a smudge. A disk image stores **one** background picture,
in the volume's `.DS_Store`, and nothing re-reads it when the appearance
changes, so one plane has to serve both kinds of Mac;
`Tools/make-dmg.sh … --light` builds the other. The window is 640 × 400 with
its toolbar and status bar off; the icons sit on the line the arrow is drawn
between.

**The backdrop cannot follow the appearance, and three probes say why.** A
picture with an alpha channel is composited — but onto a fixed white, measured
identical under both appearances, so a translucent plane is a white page on a
dark Mac. A volume with no background picture at all gets Finder's own icon
view background, which *does* react (near-black with white labels in dark, white
with black labels in light) — and has no artwork, no arrow and no instruction
on it. And `backgroundImageAlias` is a single alias: one picture, resolved once.
So the choice is art or reaction, and art wins: one image ships, the dark one,
because the chips keep it legible on a light Mac and it is what the app looks
like. `--light` builds the other for anyone who wants it.

**The app icon on that page is not ours to switch.** macOS 26 has an icon
appearance of its own — System Settings ▸ Appearance ▸ *Icon & widget style* —
and pinning it to Dark renders every app's icon dark in light mode, Luna's with
the rest. Luna ships both renditions (`Assets.car` carries the icon under
`NSAppearanceNameAqua` and `NSAppearanceNameDarkAqua`), and with the style left
on Default the light tile appears in light mode. A dark tile on a light Mac is
that setting, not a missing variant.

**First run** (`Luna/Features/Onboarding/`, §30.17–30.18) comes before the
browser: on a fresh install it is the only window, and the browser window — its
session, its pages, any link that launched Luna — opens once it closes, so the
browser's first frame already wears the theme and the Spaces first run settled.
Closing it is an answer like its last page, the browser opens either way, and
it never asks twice on its own (`OnboardingState.hasRun`);
Help ▸ **Welcome to Luna** (a `BrowserCommand`, so the Command Bar has it too)
puts it up again from the first page.

| | |
|---|---|
| Size | `commandBarMinWidth` of prose beside a pane as wide as Settings' detail side, at Settings' height |
| Left | Opaque `Surface.base`: the page's title at `pageTitle`, one sentence at `pageBody`, two answers at the foot |
| Right | The sidebar's own material — `Glass.sidebar` under a `SpaceWashView` set to neutral, so it paints nothing and the material is the colour |
| Answers | `Back` over the preferred one, both the column's width, in the same place on every page |
| Lights | `TrafficLightLayoutManager(pinningLightsIn:)`, all three, two of them dim — §7.7's one owner, so they land where every other Luna window's do |

- **Four pages**: welcome, theme, transfer, done. There is no page for Spaces —
  a new Luna starts with one, Personal, in no colour — and none for the default
  browser.
- **The theme page is Settings ▸ Appearance's Theme**, the same `SettingsChoice`
  (Auto · Light · Dark) writing the same key through `AppearanceSection.setTheme`,
  under the mark. The mark is drawn for the appearance it is on, so the choice
  shows itself as it is made, and nothing else on the page needs to.
- **Finishing asks macOS to make Luna the default browser**, once, as the last
  page's button closes the window — the system's own question, the one Settings ▸
  General's button asks (`GeneralSection.askToBeDefault`), and not asked when Luna
  already is. The close button is "not now" to that too.
- The words live in `OnboardingPage`
  and nowhere else, because §30.18's copy warning — the reference promises
  "bookmarks, history, and **extensions**" and Luna can import none of the
  third — is a promise that gets broken in a string literal nobody is looking
  at. `OnboardingCopyTests` asserts every string the screen can show.
- **The transfer page lists the browsers that are on this Mac**, and only
  those. §30.18 asked for the rest greyed out with a reason; on a real Mac that
  is eight rows of "isn't installed" around the two that are, which is a wall
  with the answer hidden in it. An installed browser Luna cannot read yet keeps
  its place and says why — Safari, which needs Full Disk Access — because that
  one is a thing the user can fix.
- **Where the reason has an answer, the row carries the answer.** A
  `DetectedSource` with an `ImportRemedy` shows a button in place of the
  sentence — `Grant Luna Full Disk Access`, which opens that pane rather than
  the top of Privacy & Security. Two lines describing where a switch is, when
  the switch can be one press away, is the paragraph earning its keep by
  being long.
- **A card, not a row.** Two chrome capsules tall, the app's own icon at
  `capsuleHeight + rowInset`, the name at `pageBody`, and a tick that fills
  with the accent. It answers the pointer and the finger like every other
  control (§6), because it is one. It stands `margin * 3` in from both sides
  of its pane — a plate the full width of its half is a table row, and flush
  to the scroll view it came back from a press with its corner sliced off by
  the clip.
- **The chosen card is `Glass.control`; every other card is a plate.** The
  pointer's own wash is already `Surface.selected`, so a chosen card drawn
  with the same wash was indistinguishable from the one under the pointer.
  Picked is the brighter material, not the same material with a mark on it.
- **The whole card is the target.** Its name and its reason are
  `NSTextField`s, and a label answers `hitTest` for its own rectangle — so a
  pointer aimed at the browser's name, which is the middle of the card, landed
  on a control that is not one. `OnboardingButton` had the same hole.
  Everything inside either is decoration.
- **The browser the Mac opens links with starts ticked**, or the first Luna
  can read. The screen's answer is "yes, bring it", and a column of empty
  circles asks the user to work that out from the button — and the one they
  would pick is the one they are switching from. It unticks like any other.
  The machine's answer is supplied by the window controller rather than read
  by the view, so the rule is provable without the test depending on the Mac
  it runs on.
- **The mark is the app's own icon at the appearance it is drawn on**, from
  `assets/icon/mark/Mark.xcassets`. Neither `NSApp.applicationIconImage` nor
  `NSImage(named: CFBundleIconName)` will do it: the `.icon` document carries
  an Aqua rendition and a DarkAqua one, and both of those hand back a single
  flattened rendering — measured as identical pixels under either appearance
  — so the white tile sat on a dark page. An imageset with a dark variant is
  the thing AppKit resolves, and `OnboardingScreenTests` measures the two.
- **The rows arrive staggered** on §6's `tabInsert`, 20 ms apart — the same
  stagger a layout switch gives its contents. Each one carries its own progress
  while the import runs; a bar under a list of five browsers says less than the
  five of them ticking off one at a time.
- **The import is §23.2's engine, unchanged**, one source at a time, and a
  failure marks its own row and lets the rest run. What it writes goes straight
  to the store, so the live session is told to pick it up
  (`BrowserSession.adoptSpacesWrittenElsewhere`) — additive only, so no open
  tab is replaced by a refresh it had nothing to do with.

---

### 5.2 Quit sheet — ⌘Q asks first

A glass panel in the browser window, not an `NSAlert`: the app icon at `topBarHeight`, the question
at `TypeScale.pageTitle`, one sentence of what is actually at stake, and three answers in a row.

| | |
|---|---|
| Surface | `Glass.popover` + `Shadow.popover`, `panelCornerRadius`, half a chrome bar above centre |
| Width | the **answers'** width, floored at three quarters of `windowMinWidth` |
| Answers | `Quit, and don't ask again` — gap — `Cancel` `esc` — `Quit` `↩` |
| Backdrop | **none** — §9.1's finding, and it holds here |

- **The caption is the point.** Luna restores the session, so the honest line is the tab and Space
  count plus the promise. A download in flight replaces it: that is the one thing quitting destroys
  rather than parks, and a warning that overstates what it guards is one you learn to click through.
- **The two groups are held apart.** *Quit, and don't ask again* changes a setting; the other two
  answer this press. Evenly spaced, the permanent one is picked by muscle memory aiming at the
  temporary.
- **The recommended answer is filled with the accent**, and it is the only control in Luna that is —
  §2's "no system blue anywhere" survives everywhere else. Its two other states are AppKit's own
  `withSystemEffect` variants, so the hover and press match every stock control in whichever accent
  the user picked. `Tokens.Accent.onTint` carries the whole argument.
- **The key hint is the button's end cap**, full height and flush with the trailing edge, with the
  glyph dead centre of it. Inset from the edge, the capsule's own fill came back in the last four
  points and read as a chip that had come loose.
- **Escape and a click that missed both mean stay**, and an answer arrives exactly once.
- `applicationShouldTerminate` answers `.terminateCancel` while the question is up and the answer
  re-enters it — **not** `.terminateLater`, which parks the app in a nested modal loop.
- **It only asks where it can be answered.** The `.terminateCancel` above is a quit the user has
  already asked for, so every yes owes them a sheet they can see: with the browser window closed and
  §23.1's Settings window keeping the app alive, ⌘Q put the sheet on a window nobody could see and
  cancelled the quit waiting for it — an app that would not quit, with nothing on screen to say why.
  A closed window is still the window controller's window, so the test is `isVisible` and not
  existence. With no window to ask in the quit goes straight through: the tabs the question protects
  were put away when the window closed. `QuitConfirmation.isNeeded` is the rule, apart from the app
  it is about, because a wrong answer there is unquittable rather than merely quiet.
- **With Settings in front, it asks over Settings.** Settings is a child of the browser window, centred
  on it, so a sheet on the browser window came up behind Settings and could not be reached. It goes on
  Settings when Settings is key or stands over the browser window that would have held it
  (`QuitConfirmation.asksOverSettings`); whether to ask at all is still the browser window's question.

---

## 5a. The Space pop-out — a press on the Space's name, in both layouts

§3.5's Space pill in the sidebar's foot and §4's Space name on the bar open one pop-out
(`SpacePanel`, `SpacePopout.present`) — a left click and, on the bar, a right click too. They were
two native menus: a name and *Manage Spaces…* in the column, and thirteen colour names on the bar's
right-click, the one place in Luna a Space's colour was chosen by reading. It is built like §3.2's
site settings pop-out: the same width, header, hairline bands and one pill sliding between rows.

- **Header:** *Spaces*, with Settings' Spaces symbol. Not the Space's name, which the list under it
  already names and ticks.
- **The Spaces:** one row each, its own symbol and name, a tick on the one the window is in.
  Choosing one closes the pop-out and switches.
- **Colours** for the Space the window is in: the palette, No Colour and Custom Colour…, as §3.7's
  `SpaceSwatchChip`s, seven to a line, the chosen one ringed. The way back out of a colour is always
  there, not only once one has been chosen.
  > **Custom (§8.2a)** is the last swatch in every colour grid (here, Settings' appearance popover,
  > the new-Space form). It opens `NSColorPanel` (`SpaceColourPanel`); the pick is the first stop and
  > `Tokens.Gradient.custom(from:)` derives the second — `customSweep` round the hue wheel at the
  > first stop's luminance, how the twelve are built, so one ink fits both. One colour, not two wells:
  > two stops picked by eye can straddle §13.6's ink line. Until the Space wears a pair of its own
  > the swatch shows the palette's first stops round a cone; after, that pair.
- **Verbs:** *Edit "Name"…* (Settings ▸ Spaces) and *New Space*.
- **Lined up, in the sidebar.** Opened from the Space pill, its leading edge is the pill's; so are
  §3.2's site settings and §16.4's extensions opened from the sidebar's search bar — the bar's
  leading edge, not the glyph's (`PopoutController.alignsLeadingEdgeTo`). The column is narrow and a
  pop-out fills most of it, so one edge shared with the control reads as coming out of it; centred
  on a glyph at the bar's end, it hung off to one side. Everywhere else a pop-out keeps its own rule.
  The pill and the bar stand 8 pt in from the window's side, nearer than a pop-out's 16 pt window
  clamp, so a lined-up pop-out is only held inside the window: held to 16 pt it stood 8 pt right of
  the edge it was lined up with.

The right-click on the sidebar's foot keeps its two-line menu, and a dot's right-click keeps its own
(§8.2's colours for that Space): they are about the strip, not the name.

## 5b. Extensions — the button, the pins and the pop-out (TODO §16.4)

One extensions button per window, in the place each layout keeps its controls, and the extensions
the user has pinned beside it. The pop-out it opens lists every extension running in the window's
Space. All three surfaces read one model (`ExtensionsCenter`), so a pin, a badge or an extension
switched off shows up on every surface at once. A private window runs no extensions and shows none
of this.

- **Sidebar, search bar in the column (§3.2).** The extensions button takes the pill's trailing slot
  and site settings move to the leading end, as they do on §3.2b's pill. Pins stand to the button's
  left, one chip each, touching: only one is ever lit, and a gap would be a dead strip between two
  controls. They are §3.2's own chips — `RowGlyphView`, the capsule concentric with the pill's end —
  so the row reads as the pill's controls, not a toolbar parked inside it. **Cap:** the address keeps
  half the pill (`pinnedExtensionsAddressShare`); a 232 pt pill shows two pins, a 340 pt one four.
- **Sidebar, search bar on the page (§3.2b).** A glass cylinder in the bar's trailing corner, on the
  pill's line but not on the pill (`PageBarExtensionShelf`). It is built exactly as `NavCluster` is at
  the other end: one piece of glass, and `GlassButton`s of `sidebarCircle` with none of their own,
  touching, filling it edge to edge. Alone, the extensions button is the sidebar toggle's circle to
  the point — the wash across the whole circle under the pointer, the ink lifting from secondary to
  primary, the glass swelling on a press. It first used §4's capsule, whose 28 pt buttons sat 3 pt
  inside the glass and lit a smaller circle than the toggle beside it. Pins grow it leftwards, with a
  hairline before the button as `NavCluster` has between back and forward. The pill ends
  `chromeGapWide` before it. **Cap:** the pill keeps half of `pageBarPillWidth`. The cylinder fades
  and hides with the bar's other controls when the bar collapses.
- **Top bar (§4).** The extensions button is the capsule's last item, after Downloads; pins are its
  first, before New Tab. **Cap:** the tab strip keeps two tabs' width (`pinnedExtensionsStripFloor`).
  The fit is re-checked after every layout, so resizing the window adds or drops pins.
- **Pins past the cap** are not lost: every running extension is in the pop-out, pinned or not.
- **Badges** (an extension's count or word) are drawn onto the icon's lower trailing corner at
  `TypeScale.extensionBadge` (7 pt bold) in a `extensionBadgeHeight` capsule of the accent, with a
  1 pt ring cut out of the icon so the badge reads as lying on it. At 8 pt a two-digit count covered
  two thirds of a 16 pt icon. In the pop-out the badge is a capsule beside the name instead.
- **Pressing a pin** runs the extension's action; its popup is WebKit's own popover, on the button
  that was pressed. A popup no button asked for opens on the extensions button of the key window.

**The pop-out** (`ExtensionsPanel`) is built like §3.2's site settings pop-out and stands beside it on
every surface: the same width (`siteSettingsPanel`), header, switches and one pill sliding between
rows. It lists every installed extension in install order — a row does not move when its switch is
flipped. A hairline stands under the header and
over the footer, with a band's padding inside each, rule for rule as site settings has them.
A row is the extension's icon, name and badge, a pin, and the switch that turns it on or off in this
Space, where §3.2's site settings keep theirs. The pin stands before the switch: `pin.fill` at full
ink while pinned, and when not, it comes out only under the pointer, so a list of switches is not
also a column of grey pins. Off, a row dims its icon as a closed tab does and has no pin. Choosing a
row that is on closes the pop-out and runs the extension, so its popup opens on the same button;
choosing one that is off turns it on. Right-click offers Pin or Unpin, Turn On or Off, and
Remove…, which asks first; a pinned button on any bar offers Pin or Unpin and Remove… the same
way (`ExtensionMenu`, one menu for every surface). A new
install is not pinned: the bar is the user's to fill. The list scrolls
past `extensionsPanelRows` (8, §9.1's count). The footer is **Manage Extensions…**, or **Add
Extensions…** when the Space has none, over a two-line empty state. Both open Settings ▸ Extensions.

**Settings ▸ Extensions** (SETTINGS-SPEC §3.8): a card to add one — a field for a Chrome Web Store
link that says under itself what happened, and Choose… for a folder, `.zip` or `.crx` — then the
extensions as small cards two to a row, each headed by its icon at `extensionCardIcon` (32 pt), with
what it can reach, and on its foot Details, its pin and Remove. A new install
runs in the Space the front window shows, and is not pinned. Each card also carries a switch for the
Space the front window shows, the pop-out's switch; Details has a switch for every Space, with the
whole description and everything it may do (SETTINGS-SPEC §3.8). An extension known not to work in
Luna says so on its card, in red, where the access line would be, and why in Details
(`ExtensionCompatibility`): Apple's iCloud Passwords needs a helper macOS only lets approved browsers
start, and the card stops saying so once Luna is signed with Apple's web-browser entitlement.

**On the Chrome Web Store** (2026-09-30), an extension's page brings §5c's toast down: "Add this
extension to Luna?" with **Add**, once per extension per tab, and not for one already installed
(`WebStoreOffer`). The store's own button says Add to Chrome and does nothing here; the address is
what Settings' link field takes, so Add hands it there and the install prompt below asks as it always
does. Only Luna's toast starts it, so a page still cannot install anything.

**Prompts** are the system's alert with the extension's icon, because consent is not the place to be
novel. The install prompt lists what the extension can do in Chrome's words, where it will run, and
what Luna does not support. A runtime request is Allow or Don't Allow for the whole request.

## 5c. Toasts — one pill for news over the page

**Luna has one toast: `PageToast`** (`Luna/UI/Toast/PageToast.swift`). Anything that tells the user
something happened, over the page, is one of these — never a panel, chip or banner of its own.

- **Shape.** A glass pill (`Glass.popover`), `Tokens.Agent.capsuleHeight` tall, fully round, centred
  on the page. It drops from under the bar on `Motion.agentSheet`, stays, and goes back up the way it
  came. A second toast rewrites the one that is down; toasts never stack.
- **Content.** One line: an SF Symbol, the news at `Text.primary`, and optionally a `detail` at
  `Text.secondary` (a host, a name) that truncates in the middle before the news gives way.
- **Words.** News that offers an answer carries it as `actions`: `PopoutTextButton`s on the same
  pill, at the news's own ink and size (at secondary ink they read as disabled). Only the words take
  the pointer; the rest of the pill leaves clicks to the page. Using a word takes the toast up.
- **Dwell.** `Motion.toastDwell` (1.6 s) for news; `Motion.toastActionDwell` (12 s) when it has
  words, and it waits while the pointer is on it — a pointer that moved there, not one the pill
  dropped under. A count going up (`keepsDeadline`) keeps the first toast's deadline, or a page
  that blocks a pop-up every few seconds keeps its toast down for good. An instruction for a mode (`hidingStarted`) stays
  until the mode ends and puts it away.
- **VoiceOver** hears every toast as a high-priority announcement.
- **Adding one** is a `static` on `PageToast` and a `.show(in:)` call. Current ones: link and markdown
  copied, zoom, Favorites, archived tabs, JavaScript and user agent (Develop menu), caches emptied,
  Picture in Picture, Reader, hiding parts of a page, a page Luna reloaded because its web
  process died (§19.3, front tab only), and §17's blocked pop-ups
  (`PageToast.popupBlocked`, Open and Always Allow; it was a floating chip with a placement setting
  until 2026-09-29), Mute All / Unmute All, a tab opened behind the one in front (`PageToast.openedInBackground`, Show), and §15.5's slow PDF (`PageToast.openingPDF`, Download: a PDF of 10 MB or more
  as it starts, or one of unknown size still arriving after 3 s), and §14.4's offer to save a
  password (`PageToast.savePassword`: the account and site as detail, Save and Never; leaving it
  unanswered is Not Now — it was a three-button chip in the window's corner until 2026-10-03), and
  §3.4b's folder links (`linksCopied`, `noLinksToPaste`, and `openLinks` with Open All for a paste
  of more than 15), Help ▸ Report a Bug's `screenshotCopied` (what was copied, "⌘V to attach it"
  as detail) and `screenRecordingNeeded` (Open Settings; no form opens), and comment mode's export
  (`commentsExported`: "Prompt copied", the copied site's count and any other site written as
  detail, Reveal; `commentsNotExported`: "Couldn’t export comments" with the reason as detail;
  `commentNotCaptured`: "Couldn’t capture that element" when a pick cannot be pictured;
  `areaNotCaptured`: "Couldn’t capture that area" when a drag's region cannot).
- **Not a toast:** a question that needs reading and more than two answers — Luna Control's
  approval card. That is a prompt, and keeps its own surface.

## 5d. Find in page — ⌘F (§18.1)

`⌘F` opens a find field over the page in front (`FindBarView`, run by the window's `FindController`).

- **Shape.** The toast's glass (`Glass.popover`, `capsuleHeight`, fully round, the page's appearance)
  in the page's top trailing corner: `pageBarInset` from the trailing edge, `chromeGap` under the bar,
  so under §3.2b's bar it hangs below the extensions cylinder. `findBarWidth` (340 pt) wide; a pane
  narrower than that squeezes the field, never the capsule off the page. It drops in and goes back up
  on `Motion.agentSheet`, as a toast does. A toast that would land on it drops under it instead.
- **Content.** A magnifier, the query at `TypeScale.urlPill` with *Find on Page* as its placeholder,
  the count at `TypeScale.findCount` and `Text.secondary` ("3 of 12", "3 of 1000+", "No matches"), and
  three `controlCircle` `GlassButton`s touching, as `NavCluster`'s halves do: up (previous), down
  (next), close. They have no glass of their own, so the capsule swells for their press. Up and down
  dim when nothing was found.
- **Keys.** Typing searches as it goes. Return is next, Shift-Return previous, `⌘G` / `⇧⌘G` the same
  from anywhere in the window, Escape closes — in the field, or in the page while the field is open.
  `⌘F` on an open field puts the keyboard back in it with the query selected. `⌘E` makes the
  selection the query and opens the field on it without taking the keyboard. Closing gives the page
  the keyboard back if the field had it; the last match stays selected, as in every Mac find.
- **Which page.** The field belongs to the page it was opened over: switching tabs closes it. The
  query stays, so `⌘F` on the next tab starts from it. A new page under an open field keeps the
  query and drops the count, and Return searches the new page — searching on arrival would scroll a
  page nobody has looked at yet.
- **The engine.** WebKit's public `find(_:configuration:)`: it selects the match and scrolls to it, and
  says only found or not. There is no public highlight on every match and no public count; the count
  is a read-only script (`TabController.findCountScript`) that is only shown when it agrees with the
  match WebKit selected.
- **The menu.** Edit ▸ Find: Find…, Find Next, Find Previous, Use Selection for Find — the Mac's
  keys, fixed like Cut and Copy. `⌘F` is also the Settings window's search; Find… owns the key and
  the Settings window answers it while it is key. Window ▸ Settings ▸ Search Settings has no key.
- **The find pasteboard.** The query is written to the Mac's shared find pasteboard, so `⌘G` in
  another app finds the same words; a private window reads it and never writes it.

## 5e. Split view — two tabs in one window (§10)

Two tabs on one page, each still a real tab with its own row in the store and its own history.
The plan and the decisions behind it are `docs/SPLIT-VIEW-PLAN.md`; the code is `Luna/UI/Split/`
and `Luna/UI/Sidebar/SidebarSplitRow*.swift`.

- **Ways in.** Drag a sidebar tab onto the page; ⌥-click a tab row; the tab menu's *Split with
  Current Tab* (§3.4a); ⌥-click a link. Each puts the new tab beside the one showing and focuses it.
  ⌥-click on a link in a split loads the link in the other pane instead of making a new tab.
- **Focus is `activeTabID`.** The focused pane is the window's selected tab, so find, zoom, ⌘L and
  Luna Control follow it with no code of their own. A click anywhere in a pane focuses it (a local
  event monitor, since the page takes the click); scrolling the other pane does not.
- **Focus cue.** The focused pane's address is at `Text.primary` and the other's at `Text.secondary`.
  The focused pane also wears a `Line.border` hairline ring, cross-faded on `Motion.controlHover`.
  In the sidebar the selection pill covers the whole split row and only the focused half takes the
  selected row's bright title.

### 5e.1 Pane bar — 52 pt, one per pane

`PaneBar`, `Metric.pageBar` (52 pt) tall, over its own pane's page. It is §3.2b's page bar cut down
to one pane and built from the same parts: `NavCluster` (back, and forward when there is somewhere
to go), the `URLPillView` with reload or stop and §3.2c's load line, and a two-button
`SidebarActionCapsule` with Swap Panes and Close Pane. History sits at `pageBarInset` on the leading
side, the capsule at `pageBarInset` on the trailing side, and the pill between them, at most
`pageBarPillWidth` and centred where it fits.

- Each bar reads its own pane's tab, not `activeTabID`, and acts on that tab. A press anywhere on
  the bar focuses its pane first, so a click on the address hands it to §9.1 for that pane's tab.
- The pill's site settings glyph is hidden: its pop-out acts on the active tab and has no anchor
  on this bar yet.
- *Swap Panes* reverses the panes, each keeping its width. *Close Pane* closes that pane's tab; the
  other becomes an ordinary tab.
- **The window's own address hides during a split.** The sidebar's URL pill and §3.2b's page bar go
  away while a split is selected, the window's load line stays off, and ⌘L opens the focused pane's
  bar. Both would otherwise repeat the focused pane's address and load.

### 5e.2 Divider

A `Metric.hairline` (1 pt) `Line.hairline` line between the panes, with an invisible grab strip
`resizeHandleHitWidth` (8 pt) wide centred on it, as §3.7's handle. Dragging resizes live and saves
the new widths when the mouse comes up. A double-click evens the panes out on `Motion.splitDividerSnap`
(0.12 s). A pane keeps at least 320 pt where the window has room for two of them
(`SplitContentView.minimumPaneLength`); with less, the divider does not move. The 320 is not yet
measured against the pane bar's narrowest legible width.

### 5e.3 Dropping a tab on the page

The page's outer thirds are four drop zones: left and right put the panes side by side, top and
bottom stack them, and the dropped tab takes that side. The middle third splits nothing. A corner
goes to the nearer edge as a fraction of the page's width or height, and a dead-even corner goes to
the side. The placeholder is the half of the page the new pane will take, drawn as §6.6's dashed
drop box inset by `rowInset`. It shows only after the pointer rests in one zone for
`Motion.hoverPeekDelay` (0.10 s), and a zone change hides it and restarts the wait, so a tab passing
over the page on its way to its own window draws nothing. No zone is offered over a page that is
already a split, or for a tab that cannot go beside the one showing (a §3.3 tile, or another Space).

### 5e.4 Sidebar row

A split is one row in §3.4's list, cut into equal segments, one per pane, with a hairline at the
cut. Each segment is a tab row's favicon and title, with its own loading and unread state; the
trailing chips and the site settings glyph belong to a whole row and are left off. A press on a
segment focuses that pane. The hover pill stands on one segment. The row does not swell, as no list
row does. Its right-click menu is Separate, Swap Panes, Move to Space and Close All. A split comes
back after a relaunch with its widths and axis.

## 6. Motion

Nothing exceeds **0.35 s** except the cases marked, which are not discrete transitions: §7's
reload bloom is bound to real load progress, and §3.4's row shimmer repeats for as long as the tab is
loading, so its duration is a rate and not a delay. Luna Control's settings sky is the third: its
moonrise, moonset, beam and launch picture a change that has already happened, and nothing waits on
them ([LUNA-CONTROL.md](LUNA-CONTROL.md), "The Settings pane"). The spark round a Luna Control folder's
rim is the fourth, a rate like the shimmer, for as long as the agent works. Every entry degrades to
instant under Reduce Motion.

| Interaction | Animation |
|---|---|
| Space switch | spring, response 0.30, damping 0.70; sidebar content cross-fades 0.18 s |
| Sidebar collapse / expand | 0.20 s ease-out width + 0.12 s opacity |
| Layout switch (sidebar ↔ top bar) | 0.30 s, contents stagger 20 ms |
| Hover-peek reveal | 0.10 s intent delay → 0.15 s ease-out slide |
| Command Bar in / out | 0.18 s spring, scale 0.96 ↔ 1.0 + fade, anchored 20 % from window top |
| Command Bar in / out, on a pill | the same 0.18 s spent on the glass's height, pill ↔ list (§9.1) |
| Pop-out in / out (§6.4) | the same spring, 0.96 ↔ 1.0 + fade, pivoting on the button's corner both ways |
| Panel fade in / out (§14.3) | `popoverIn`, and the same fade backwards on the way out |
| Tab insert / remove | 0.22 s spring height + fade, no list jump |
| Top-bar folder shutting (§4) | tabs fade in 0.10 s ease-out while the plate morphs down on the 0.22 s tab spring |
| Row hover fill | 0.12 s ease-out |
| Control button hover lift | 0.10 s ease-out |
| Control button press | fill one step up, + 5 % swell on a 0.16 s spring, damping 0.62 |
| Selected-row pill move | 0.20 s spring, response 0.28, damping 0.80 |
| URL pill theme wash | **withdrawn** — see §2 |
| Split divider snap | 0.12 s |
| Download flight (§5.0) | 0.30 s **linear** along the arc — the acceleration is the path's (§5.0) |
| Download catch (§5.0) | spring, response 0.24, damping 0.55; the capsule bulges 18 % and springs back |
| Row loading shimmer (§3.4) | **1.10 s** linear, repeating for as long as the load runs |
| Luna Control folder spark | **2.60 s** a lap, linear, for as long as the agent works; Reduce Motion brightens the rim instead |
| Page reload bloom | **tied to load duration** (see §7) |
| Content card → fullscreen | 0.30 s ease-in-out |

> **The selected-row pill moves for ↓ and ↑, and for nothing else.** A list that has just been rebuilt
> has no continuity for a slide to describe, and one that has not changed has nowhere to slide — so the
> highlight is always *placed* from `layout()`, and animated only when the selection moved inside a list
> that stood still. Moving it from the method that replaces the list instead measured rows that had not
> been laid out at their new size yet: while somebody typed fast in the Command Bar, the pill slid to
> somewhere slightly wrong on every re-rank and the next layout pass pulled it back.
>
> **The Command Bar's own opening is 0.18 s of that same thread**, so nothing replaces its list while it
> is opening: asynchronous results that land inside that window are held, and applied *append-only* the
> moment it closes — a row the bar opened with never moves. The bar also waits, standing at the pill's
> own size, until the store has answered the query it is opening with (100 ms at the outside), so what
> the morph grows around is the list it is going to keep. See §9.7.

> **Hover and press are a fill and a shape, on every button Luna draws.** Hover is `Surface.hover`
> over whatever the control is made of; a press is `Surface.selected` — the same wash at twice the lift
> — plus a 5 % swell that springs back when the button is let go. `GlassButton` washes above its
> material, `RowGlyphView` paints the chip on its own layer under the glyph, `TopBarButton` lifts the
> fill it already had. A button with no material of its own (`GlassMode.none`, the two chevrons inside
> §3.1's history capsule, an item inside §4's action capsule) hands the press to the surface that
> *has* one, because half a capsule swelling inside the other half is not a press.
>
> **"Every button" is a register now, not a sentence.** This rule was written when the sidebar got it
> and was then read as describing the app: the top bar, both action capsules, Settings' chevrons, its
> push button, the two appearance chips and the palette button all shipped with a hover and nothing
> under the finger. `Tests/Design/ButtonFeedbackTests.swift` is the list, and a new button that does
> not answer fails it.
>
> **Where a wash is the wrong answer, the control answers some other way — it does not skip it.** A
> colour swatch cannot take a 6 % white without showing a different colour, so `SpaceSwatchChip`
> answers the pointer with its ring; a control drawn as a well is black ink, so lifting it with white
> would flip a recess into a plate, and `SettingsShortcutRecorder` brightens its ink instead. Both
> still swell, because the swell is the one part of the answer that costs a control nothing.
>
> **A list row is not a button.** Its highlight is one pill that slides between rows (§3.4), and a
> full-width plate growing 5 % is the list jumping rather than a control being pressed.
>
> Measured against the macOS 26 controls Martin captured for the reference: theirs lift about 10.7 %
> on hover and 12.8 % under a press; Luna's are §3.4's own 6 % and 12 %, because those are the two
> steps the rest of the app is built from.

---

## 7. Reload / refresh animation — **DEFERRED 2026-09-17**

> **Not in scope. Do not wire this up, and do not spend time on it.**
> **Two defects were found by running it before it was set aside — fix these first if it is revived:**
> 1. `updateLayer()` never runs, because AppKit skips the display pass for a hidden view, so
>    `arcLayer.colors` stays nil and **the bloom plays with no arc at all**. Set `needsDisplay = true`
>    in `begin()`.
> 2. `layoutBands`' `contentsRect` comment has the axis backwards — it is **y-up**, so `y: index/count`
>    composites the five snapshot strips in reverse vertical order.
> With both fixed the arc measured correctly over a flat grey page (white 164 → amber → mint → lavender
> over base 138), and a sub-0.15 s reload correctly drew nothing.
> `Luna/Features/Reload/` is built, tested and deliberately left **unreferenced** — it is dead code by choice,
> not by oversight, so a future view-hierarchy audit does not "fix" it back in. The spec below is kept
> because the transcription work is done and the arc colours were sampled from the reference video; it is
> a record, not a task. Reviving it is wiring, not rebuilding.


Transcribed from `refresh-animation-ui.mov`, which is an **iPhone pull-to-refresh** at 120 fps — not a
desktop reload. What it shows:

1. The page blurs heavily (illegible) and desaturates toward the surface colour.
2. A **prismatic arc** sweeps down from the top: a concave-up crescent, horizontally centred, banded
   **white → amber → mint → lavender** from inner to outer edge, soft-edged and heavily blurred.
   > **Corrected in M1.** This originally read "white → amber → lavender → mint". The clip was sampled at
   > t = 1.40/1.55/1.70 s by ridge-tracking hue and chroma: amber sits at hue 56°, mint at 194°, lavender at
   > 277°, composites `#EEECCA` / `#E1EBEF` / `#E2D0EE`. Mint and lavender were transposed. Values live in
   > `Tokens.Bloom`.
3. The arc descends and dissipates; the screen reaches near-flat surface colour.
4. Content returns as a **staggered de-blur**: title first, then body, then chrome icons.

Total in the clip: **~2.3 s**, which is a gesture-driven mobile interaction.

**Adaptation for Luna.** A 2.3 s full-page blur on every desktop reload would be obnoxious and breaks the
0.35 s budget. The animation is therefore **bound to real load progress**, not to a fixed duration:

- **The frozen snapshot is released at `progress >= 0.5`**, not only at `didFinish` — otherwise a ten-second
  load sits under a stale picture of the previous page.
- **Arc in:** 0.25 s ease-out on reload commit. Blur is **light (8 pt), not illegible** — the page stays
  readable throughout.
- **Arc hold:** persists while loading, drifting slowly downward. Honest progress, not theatre.
- **Arc out + de-blur:** 0.30 s on `didFinish`, staggered 40 ms across the viewport top-to-bottom.
- A load finishing under 0.15 s plays **nothing** — no flash on cached reloads.
- Implemented as a `CAGradientLayer` arc over the content card with a `CIGaussianBlur` on the snapshot,
  never on the live webview. **It must be `webView.takeSnapshot`, not a layer capture:** a `WKWebView` renders
  out-of-process, so its local layer is a remote proxy with no backing store and `CALayer.render(in:)` returns
  blank for page content. The snapshot is blurred **once** into a `CGImage` — measured 6.8 ms for 3200×2000 at
  sigma 16 — after which steady state is six composited quads and zero CPU.
- **Reduce Motion: no blur, no arc.** A 2 pt progress line at the top of the content card instead.

---

## 8. Behaviour

- **Keyboard:** the §20.1 default map applies. `⌘S` **hides and shows the sidebar**; `⌘,` opens Settings.
  `⌘W` closes the tab on screen, and **closes the window when no tab is open** — a window showing
  nothing has nothing else for `⌘W` to close, and a dimmed Close Tab swallowed the keystroke.
  > **Corrected.** `⌘S` used to swap sidebar layout for top-bar layout, so a reflex the user performs
  > several times a minute silently changed a preference they set once. Which layout the window wears is
  > now `Settings.chromeLayout`, and `⌘S` is only a reveal. In top-bar layout it is dimmed.
- **Every chrome control is keyboard reachable** with a visible focus ring (§21.1, §20.2).
- **Settings is shaped like the browser** (§3, §3.6): a glass column of sections and an opaque
  `Surface.base` pane beside it, rounded on its leading edge. Sections live in `SettingsPane.all` — one
  struct and one view each — so adding one touches no window, list or selection code. It replaced a
  420 × 160 box with a segmented control in it, which read as a different app.
  > **The window is `isOpaque = false` with a clear background, like the browser's.** The column is
  > `.sidebar` glass, and glass composites what is behind the *window* — so on an opaque window it had
  > nothing to sample and came out as a flat plate beside a browser sidebar that is a pane of the
  > desktop. The pane on the right is opaque in its own right, exactly as §3.6's content card is.
- **Drag and drop:** rows reorder within a section, move between sections, and drop onto a Space dot to
  move to that Space.
- **VoiceOver:** Essentials tiles are icon-only, so each needs an explicit label — the site name, not the
  URL. Space dots are a tab list with position and count.
- **Differentiate Without Colour:** Spaces must be distinguishable by icon and label, never by gradient
  alone (§21.2). The dots therefore carry a tooltip and an accessible label with the Space name.

### 8.1 Windows (§22.6, §5.6)

- **`⌘N` opens a second window onto the same browser.** The same Spaces, the same tab list, the same
  pages — and its own idea of which tab it is on, and which Space it is showing. There is one
  `BrowserSession` behind every ordinary window, because the tab list is a database and a second
  in-memory copy of it would be two answers to one question racing each other onto disk. What a window
  owns is only where it is standing.
  > A background window's column therefore does **not** follow the selection in the window you moved to.
  > Chrome asks the session by window name (`WindowScoped`); only the app's own commands ask flatly, and
  > a command is always about the window the user is in.
- **A new window opens where the front one is standing:** the same Space, nothing selected. That is the
  state a cold launch leaves too (§19.4) — Luna has no New Tab page to put in a window nobody has asked
  a question of yet, and §3.4's New Tab row and §3.3a's wells already say what to do with an empty one.
  It lands `windowCascadeStep` down and across from the window it came out of, clamped to that screen.
- **Each window's frame is remembered per screen setup** (`WindowFrameMemory`). A window holds a slot,
  the lowest number no other open window has; the first is 0. Its frame is saved under the slot and
  the setup — the displays' frames, so the same desk with the same monitors is the same setup — and put
  back when that setup is in use again: at launch, at `⌘N` (in place of the cascade), or when a display
  is plugged back in. A frame whose display has gone is moved onto the main screen at its own size,
  shrunk only to fit; no window is ever placed off screen. Nothing is saved in fullscreen, or for the
  moves AppKit makes while it rehouses windows from a display that has just gone.
- **A tab that goes away is released in every window.** Closing, unpinning or carrying a tab into another
  Space moves the selection off it wherever it was selected — a window behind this one would otherwise
  keep pointing at a row that is no longer there, and put its page back on screen the moment it came
  forward.
- **The window's title follows the page it is showing**, falling back to the Space name. §30.1 hides it,
  but the Window menu, Mission Control and the app switcher all read it — and two windows both called
  "Luna" is a menu that cannot be used.
- **`⌘⇧N` opens a private window (§5.6).** It is private by being *separate*, not by being filtered: its
  own session over its own database in a throwaway directory, and one non-persistent
  `WKWebsiteDataStore` shared by every Space in it. So no code path has to remember to skip a write —
  history, tabs, Spaces and §9.3's use counts all land in a file that does not outlive the window, and
  `SpaceJarStore` is never asked for a jar. The directory is deleted when the window closes; anything a
  crash leaves behind is swept at the next launch.
  > **It is told apart by §8.2a's wash**, like any other Space: its one Space is named *Private* and wears
  > a fixed gradient from §8.2's palette. Nothing is added to the chrome to say so — the column already
  > has a surface whose job is "which Space am I in", and a private window is a Space you cannot keep.
  >
  > **Nothing in it can be kept.** Neither §3.3's tiles nor §3.4b's folder tier is offered: no *Pin* item
  > in either menu, no *Add to Favorites* on `⌘D`, §3.3's grid is not one of §6.6's landing places, the
  > tier's rule never comes out under a lift, and §3.3a's two wells stay away. The database this window
  > writes to is deleted when it closes, so a tile pinned here would be a place the user was told to put
  > things and then lost — and one they would reasonably expect back in their real Spaces, where it never
  > was. `BrowserSession.allowsPinning` is the single answer everything above reads.
  >
  > **Links lose their tracking parameters**, as in Safari's Private Browsing. A main-frame GET whose
  > query carries a known click ID or campaign tag (`utm_*`, `fbclid`, `gclid`, `msclkid` and the rest
  > of `NavigationPolicy.trackingParameters`) is cancelled and loaded again without them; the other
  > parameters keep their order and the fragment stays. `decidePolicyFor` is the one place it happens,
  > so typed URLs, clicked links and new-tab opens are all covered, and it keys on the data store not
  > being persistent. Sub-frames, POSTs, back/forward, reloads and fragment jumps are left alone, and a
  > server that redirects straight back to the tracked URL is let through rather than bounced forever.
  > The list is deliberately short: stripping a parameter a page needs breaks the page.

---

## 9. Out of scope here

Peek (§13), Boosts (§18.7), reader mode (§18.3), extensions (§16, v2), AI surfaces
(§25.6) and the import screen (§30.17). Each gets its own pass.

§30.19's New Tab page is not on that list any more: it is gone. Every way into it already
opened §9.1's Command Bar — `⌘T`, §3.4's New Tab row, §4's `+`, and the page's own pill, which
handed off rather than taking a second line of input — so what was left was a page whose only
job was to be somewhere to stand while the bar was open. A tab with no address is `about:blank`,
an empty Space opens no tab at all, and the two wells in §3.3a are what the column says instead.
