# Luna performance — measured, not assumed

§19.1's budgets are stated as law. Before 2026-09-17 nobody had measured a single one of
them. This file is the record: what was measured, how, on what, and what the number was —
including where the number is bad or where the measurement cannot reach.

Re-run everything with:

```sh
Tools/perf/run.sh            # all of it, appends a dated block below
Tools/perf/run.sh tabs       # the 40-tab memory budget only
Tools/perf/run.sh launch     # cold launch, to interactive, + the idle cost of a restore
Tools/perf/run.sh page       # what Luna's own stack adds to a page load
Tools/perf/run.sh blocking   # §17.1's fetch-convert-compile, against a heartbeat
Tools/perf/run.sh ui         # command bar, a keystroke in it, sidebar frame cost (the opt-in XCTests)
Tools/perf/run.sh soak       # extensions + 6 live pages for 10 min; fails on anything growing > 20 MB/min
Tools/ranking-check.sh       # §9.3's 30-page ranking check, against this Mac's history, read-only
make instruments             # §19.5: Time Profiler, Allocations, Leaks over `page`, appends a dated block
```

## Scoreboard

Debug builds throughout, but **not one machine**: the 2026-09-17 rows were taken on a
Mac mini (Mac16,10), Apple M4, 10 cores, **16 GB**, macOS 26.5.2, and the 2026-09-19
rows on a MacBook Pro (MacBookPro18,3), Apple M1 Pro, **16 GB**, macOS 27.0. Two
machines two macOS versions apart do not subtract, so each row says which one it is
from rather than pretending to a trend.

| §19.1 budget | Measured | Verdict |
|---|---|---|
| Cold launch to interactive < 800 ms | 09-19, M1 Pro: **356 ms** median of 7 under load, **~275 ms** idle, 40 tabs to restore | **PASS, 2.2× headroom** |
| Cold launch to first window | 09-17, M4: **242 ms** · 09-19, M1 Pro: **245 ms** | a lower bound — see *Launch* |
| Luna's own cost per page load | 09-19, M1 Pro: **+5.9 ms** over one frame, **+7.9 ms** over eleven, all in `TabController.attach` | no budget; stated |
| §17.1's list refresh | 09-19, M1 Pro: **13.0 s**, worst stall **166 ms**, 0.6 s of main thread — now once a day rather than most launches | no budget; stated |
| New-tab command bar < 100 ms | 09-17, M4: **54.7 ms** first, **8.8 ms** median | **PASS** |
| §9.3 the page meant is first after 2 characters, ≥ 90 % | 10-03, the owner's history: **70 %** (its site: **90 %**, by 3 characters 93 %) | **FAIL for the page, PASS for the site** — see *§9.3's ranking* |
| §9.7 keystroke to local rows ≤ 16 ms | 10-01, M1 Pro, under load: **8.6–13.4 ms** median, **17.5–23.2 ms** p95 | **PASS at the median**; p95 held to 33 ms — see *Command bar* |
| **40 tabs / 3 Spaces / 6 live < 3.5 GB RSS** | 09-17, M4: **165–310 MB RSS, 785–842 MB footprint** | **PASS, ~4× headroom** |
| Sidebar frame ≤ 8.33 ms (120 fps) | 09-17, M4: **0.05 ms** median, **0.97 ms** p95 | **PASS, 8× headroom** |
| §19.4: no web view for an unselected tab | both days: **0 WebKit processes** with 40 tabs restored | **PASS, on the real app** |
| §19.5 Instruments: leaks, hangs, web views left behind | 10-11, M4: **0** leak stacks through Luna's code, **0** hangs, **0** `WKWebView` alive after the scenario | stated; see *§19.5 Instruments pass* |
| §19.2: a cold tab holds no `WKWebView` | 09-17, M4: **0 of 5 alive**, 5 WebContent processes gone | **PASS, verified under load** |

**Every budget passes, comfortably, and §19.2's mechanism does what it claims.** Hibernating
five of six live tabs returns 86 % of the footprint and ends five WebContent processes
within ten seconds.

## The headline: 40 tabs, 3 Spaces, 6 live

`Tools/perf/tabs` builds the real thing: three identified `WKWebsiteDataStore`s (one per
Space, as `SpaceJarStore` does), six real `TabController`s loading six real sites, one of
them in a window and five awake off-screen — which is exactly Luna's shape — and 34 cold
tabs held as `Tab` values carrying real `interactionState` blobs.

Four runs over an hour, same six pages (Wikipedia, Hacker News, MDN, apple.com, GitHub,
The Verge):

| | RSS | phys_footprint | processes |
|---|---|---|---|
| run 1 | 165 MB | 785 MB | 9 |
| run 2 | 249 MB | 842 MB | 9 |
| run 3 | 180 MB | 817 MB | 9 |
| run 4 | 293 MB | 808 MB | 9 |

**The budget is met with roughly four times the headroom it asks for**, and RSS varies by
±40 % run to run while footprint holds within ±4 % — another reason to state the budget in
footprint. The nine processes
are Luna + six WebContent + one Networking + one GPU. Worth noting for §19.3: three
separate data stores produced **one** shared Networking and **one** shared GPU process, not
three — WebKit shares them across stores.

The 34 cold tabs cost **19 KB in total** — the session blobs, and nothing else. §19.4 holds:
a tab the user has not selected has no controller, no web view and no process.

### Caveats, stated rather than buried

- Both numbers are **engine cost**, not whole-app cost: the harness has no sidebar, no
  command bar and no AppKit chrome. Add the *Launch* section's idle figure for the app's
  own half. Even generously, the sum is nowhere near 3.5 GB.
- Six ordinary pages. Six of Figma, Google Docs, YouTube and Slack would be several times
  this. The budget is not in danger, but this is not the worst case.
- `footprint` (what Activity Monitor calls "Memory") is the number that matters and it is
  consistently **3–5× the RSS**, because RSS does not count compressed pages. §19.1 states
  its budget in RSS; see *Corrections to §19*.

## What hibernation actually gets back

Hibernating five of the six live tabs, then sampling:

| after | RSS | footprint | WebKit helper processes |
|---|---|---|---|
| live | 293 MB | 808 MB | 8 |
| +10 s | 136 MB | 115 MB | 3 |
| +30 s | 138 MB | 109 MB | 3 |
| +60 s | 117 MB | 108 MB | 3 |

**§19.2 works.** Five WebContent processes are gone within ten seconds, and **86 % of the
footprint comes back** — 808 MB → 115 MB. The three survivors are the one live tab plus the
shared Networking and GPU services. The check the harness makes every run:

> `tabs still holding a WKWebView: 0` · **`WKWebViews still alive after release: 0 of 5`**

The harness holds a **weak** box on each web view before hibernating, because
`controller.webView == nil` only proves the controller let go, not that the object died.

### How this was nearly reported as a failure

The first three runs said the opposite: *5 of 5 web views still alive, not one WebContent
process exits, phys_footprint 785 MB → 782 MB over two minutes.* It was a convincing,
specific, completely wrong finding — **and the bug was in the measurement**.

Top-level code in a command-line tool has **no autorelease pool that ever drains**. The
load poll —

```swift
pump(seconds: 60) { controllers.contains { $0.webView?.isLoading ?? false } }
```

— reads `controller.webView` from top-level code, which parks every one of those web views
in the process-lifetime pool. The harness was holding them, and the WebContent processes
stayed alive because of the harness, not because of Luna. Wrapping the whole live-tab
section in an explicit `autoreleasepool` changed 5-of-5-alive to 0-of-5 and 782 MB retained
to 108 MB.

Two things caught it, and both are worth keeping:

- **`LunaPerf leak`**, which drives one real `TabController` per site and always had a
  pool, reported every one of the same six sites released in **≤ 5 s**. Two instruments
  disagreeing is the signal.
- A separate probe tore down a plain `WKWebView` three ways — with
  `closeAllMediaPresentations { _ = view }` exactly as `TabController.detach()` writes it,
  with a completion capturing nothing, and without the call at all — and it deallocated
  cleanly every time. So the strong capture of `view` in that completion handler, which
  looks like a leak, is not one, and the comment defending it is correct.

The lesson for anyone extending this harness: **any code path that reads a `WKWebView` must
sit inside an `autoreleasepool`**, or it will invent a leak and blame the browser.

## Launch

Two instruments now, because the old one could only see half of it.

**From outside**, as before: `posix_spawn` of `Luna.app/Contents/MacOS/Luna` to the
first on-screen window owned by that pid, polled at 1 ms through
`CGWindowListCopyWindowInfo`, with a database seeded to 40 tabs across 3 Spaces.

**From inside**, new: `Luna/App/LaunchTrace` writes a file the moment the window has the
restored session in it, and the harness polls for that file exactly as it polls for
the window. That is "to interactive", which is the budget §19.1 actually states and
which nothing was measuring — the previous version of this file asked for "one line
in the app, a signpost or a timestamp written at the end of `startSession`", and this
is it. The elapsed times in the tape are taken from the kernel's own record of when
the process was `exec`ed (`kinfo_proc.p_starttime`), so dyld, the Swift runtime and
the ObjC class registry are on the budget too — a stopwatch started in `main()` would
miss all of it.

Tracing is off unless `LUNA_PERF_READY` names a file, and nothing else can turn it
on: a launch measurement that a stray default could switch on is not one to trust.

### 2026-09-19 — Apple M1 Pro, 16 GB, macOS 27.0, Debug build

| | ms |
|---|---|
| to first window, median of 7 | **245** |
| **to interactive, median of 7** | **356** (min 313, max 561) |
| to interactive, on an idle machine | **~275** |

**356 ms against a budget of 800 ms**, with a 40-tab, 3-Space session waiting in the
database — and that was taken at a load average of 8, with a second Luna and a
browser full of tabs running beside it. The same build on an idle machine lands at
275 ms. Either way the budget is met with room.

### The window poll is not reliable. The ready file is.

Four runs out of five once reported "no window within 20 s" for a process whose own
tape said it had been interactive since 316 ms. The window was there; the window
server would not list it. `CGWindowListCopyWindowInfo([.optionOnScreenOnly])` asks
for windows that are *on screen*, and a background app spawned by a harness may have
none — under Stage Manager a window belonging to anything but the frontmost app is
off to the side, and this call cannot see it.

So `launch` no longer requires a window before it will report a run: both ends are
polled in one loop, the ready file is what the run waits for, and a window that is
never reported costs the run its first-window number and nothing else. **If the two
disagree, the tape is right.**

### Where a launch goes

Milestone deltas, in ms since `exec`, from a representative run:

| phase | ms | what happens |
|---|---|---|
| `main` | 12–20 | dyld, the Swift runtime, the ObjC class registry |
| `appkit` | 60–87 | `NSApplication.shared` and `run()` up to `willFinishLaunching` |
| `menu` | 6–9 | `SettingsDefaults.register`, `MainMenu.install`, §3.6's observer |
| `didFinish` | 36–42 | **AppKit's**, between its two launch notifications |
| `tokens` | 3 | `TokenCheck.run()` — Debug only |
| `window` | 47–74 | `BrowserWindowController()`, `showWindow`, `activate` |
| `store` | 10–31 | awaiting the store, which opened on another thread |
| `session` | 4–8 | `BrowserSession.restored` — 3 Spaces, 40 tabs |
| `chrome` | 65–72 | sidebar, top bar, install, wiring, first full layout |
| `ready` | 2–3 | `render()` |

**Over 40 % of a Luna launch is gone before any Luna code runs**, and another 40 %
is AppKit building an `NSWindow` and laying a view tree out once. `main` + `appkit` +
`didFinish` is ~130 ms of dyld and `-[NSApplication finishLaunching]`; the window and
the one forced `layoutSubtreeIfNeeded` behind `chrome` are ~120 ms of AppKit doing
what it does. Luna's own share — the store, the restore, building the chrome objects
— is under 40 ms of it.

Two consequences worth stating plainly:

- **There is no launch problem to fix.** The remaining headroom is in AppKit, not in
  Luna, and the things that would buy it back are not things worth doing: the
  `layoutSubtreeIfNeeded` at the end can be dropped, but AppKit then does the same
  layout on the next display pass and the first frame the user sees arrives at the
  same time. Moving a cost past the finish line is not making it faster.
- **Measure phases, not lines.** `TokenCheck.run()` was read as 40–55 ms of every
  Debug launch for most of an afternoon, because it was the first statement after the
  last milestone. It is 3 ms. The 40 ms in front of it belongs to AppKit, and it has
  its own milestone now so that nobody reads it as ours again.

### What was changed, and what it bought

- `BrowserStore` is opened on a detached task started before the window, rather than
  synchronously on the main actor after it (`AppDelegate.openStore`). It takes 10–20 ms
  of disk work off the main thread. **It did not move the launch total**, measured by
  alternating two builds run-for-run: base 300 ms median, optimised 291 ms, across 16
  interleaved runs — inside the noise. It is still the right place for the work.
- `BrowserStore.seedIfEmpty` asks with a read before it opens a write transaction.
  Every launch called it and every launch but the first had nothing to do, and a
  `write` block that decides to do nothing has still taken SQLite's write lock.

Both are changes to where work happens rather than to how much of it there is, which
is all that was available: see the table above.

### Release is not faster to launch than Debug

Worth knowing before anyone suggests it: a full `-configuration Release` build of the
same commit, measured the same way in the same minute, lands at **358 ms** median
against Debug's **356 ms**. There is nothing wrong with the optimiser — there is
simply almost no Swift of ours on the launch path to optimise. Launch is AppKit,
dyld and one view-tree layout, and `-O` has no opinion about any of them.

`make run` can stay Debug.

### Still true from the previous pass

The same run measures what a restored Luna costs before the user touches anything:
**105 MB RSS / 35 MB phys_footprint, and zero WebKit helper processes.** §19.4 is
real, on the real app: 40 restored tabs spawn no WebContent process at all, because
nothing is selected and nothing selected means no web view.

It is a **warm-file-cache** launch. Emptying the page cache needs `purge`, which needs
root. The disk half of the number is therefore the best case.

## Page load

`Tools/perf/run.sh page` loads the same local document four ways, rotating the order
every round so no arm always pays for the WebContent and GPU processes the next one
finds warm. Three documents, because Luna's document-end script is injected into **every
frame**: a plain page says what a document costs, and the same page wrapped around
ten and then thirty same-origin iframes says what that costs on a page shaped like a
real one.

| | 1 frame | 11 frames | 31 frames |
|---|---|---|---|
| bare `WKWebView` | 65.6 ms | 69.3 ms | ~75 ms |
| `WebViewFactory.makeWebView` | +3.2 | +1.4 | ~+0 |
| `TabController`, §14 off | +1.6 | +5.5 | — |
| `TabController` | +1.2 | +1.0 | — |
| **Luna, total** | **+5.9 ms** | **+7.9 ms** | **+14 ms** |

And the same thing with no page in it at all — `activate()` builds the web view,
registers four message handlers, adds the scripts and installs the KVO observations,
and loads nothing:

**building a web view: bare 2.42 ms, Luna 2.62 ms (+0.20 ms).**

Three things follow, and the third is the one worth acting on:

- **Luna's configuration is free.** The scheme handler, the user agent, the
  preferences and `ContentBlocker.apply` are inside the noise.
- **Building the web view is free.** +0.2 ms. Whatever the rest costs, it is not
  setup — it is work that happens while the page loads.
- **The cost is the document-end scripts, and it scales with frame count.** 2.8 ms
  over one frame, 6.5 ms over eleven — about **0.37 ms per extra frame**, because
  `mediaScript`, `ContentBlocker.blockedCountScript` and §14's form detection are all
  injected `forMainFrameOnly: false`. A news site with thirty ad frames pays ten
  times what this page does. §14's share is flat at ~1 ms however many frames there
  are, so it is not the one to chase.

A local file on purpose: against a real site the answer is buried under several
hundred milliseconds of network that varies by more than the thing being measured.
The page is deliberately ordinary — 300 list items, a stylesheet, a script, an image
and a `theme-color`.

Read the totals as **per tab wake, not per navigation**. This is the cost of building
a web view and dressing it, which Luna pays when a cold tab is selected (§19.2) and
not when a live tab goes to another page.

### Counting messages, because the clock could not see them

`mediaScript` is injected into every frame on the page — `forMainFrameOnly: false`,
because an embedded player lives in a subframe — and it used to post from every one
of them at document end. Eleven frames was eleven messages across the process
boundary and eleven `publishState()` calls, each reading eight properties off the web
view and converting two colours, all to say that silence is still silent.

It now latches: it posts when the answer *changes*, and `false` is what the tab
already is. `BrowserKitTests/MediaScriptTests` runs the script in a `JSContext` and
asserts the count rather than the clock — a silent frame posts **nothing**, an
autoplaying one posts **once**, twenty `volumechange` events during a volume drag
post **once**, and every real change still gets through. `handleMediaMessage` carries
the other half of the guard, because a count is only as good as the page reporting it.

**This is a count, not a time.** Interleaved runs of two harness binaries could not
resolve it: base +9.4, +9.2, +9.8, +10.4 ms against opt +9.3, +12.6, +9.6, +18.2 ms,
on a machine too busy to see a millisecond. Eleven fewer process hops and eleven
fewer publishes is work that is not being done; it is not a number this bench can
put on the page.

### Merging the per-frame scripts: measured, and a dead heat

The obvious next move was to stop injecting three `WKUserScript`s into every frame
where one would do — `mediaScript`, `ContentBlocker.blockedCountScript` and §14's form
detection, all `forMainFrameOnly: false`. On a thirty-iframe page that is ninety
injections against thirty.

It buys nothing. Two harness binaries, interleaved, ten rounds each on a 31-frame
page, Luna's delta over a bare `WKWebView`:

| | median | mean |
|---|---|---|
| three scripts | +14.0 ms | +14.35 ms |
| one script | +15.2 ms | +14.53 ms |

A dead heat, and if anything the merged one is nominally behind. **Three
`WKUserScript`s are not three compiles per frame**: WebKit compiles a source once and
evaluates it per frame, and what the frame pays for is the evaluating — the same code
either way. That also corrects what the 0.37 ms per frame above means. It is not the
*number* of scripts; it is the work they do when they run, which is a `querySelectorAll`,
a MutationObserver and a handful of listeners, and none of that goes away by
concatenating the sources.

It is merged anyway, for the one thing it does buy: a single place that decides what
every frame gets, tested by `UserScriptsTests`. The join wraps each source in its own
`try`/`catch`, because three separate scripts fail separately — one throwing left the
other two installed — and one script would have taken that away; the test throws from
the middle of three and checks the third still ran. **Nothing here is a speed claim,
and nothing else should be merged hoping for one.**

What is actually left on a page load, then, is the work those scripts do in each
frame, and every bit of it is a feature: the speaker badge, the blocked count and
autofill. Removing the cost means removing one of those, which is a product decision
and not a performance one.

## §17.1 The filter-list refresh

`Tools/perf/run.sh blocking` forces a full fetch-convert-compile of all three lists
with a 10 ms heartbeat timer running, because a compile does not block the main
thread outright — it stalls it in bursts, and the number that matters is how long the
app went without answering.

**13.0 s wall, worst main-thread stall 166 ms, two stalls over 100 ms, 0.6 s of main
thread lost in total.**

That is the once-a-day job, and until 2026-09-19 it was not once a day.

`refreshInterval` picked the *delay* and nothing else: a launch inside the 24 hours
slept 60 s and then re-fetched all three lists anyway. Only an **unchanged** list
skipped its compile — and the lists upstream are rebuilt several times a day
(`last-modified` moves hourly), so a launch a few minutes after the last refresh
routinely paid the fetch, the convert and the compile again. On a machine that
relaunches Luna twenty times an afternoon, which is every machine Luna is built on,
that is 1.8 MB down and 13 s of this, over and over.

It is now an interval: `ContentBlocker.refreshDelay` returns the launch grace when a
refresh is genuinely due and the remainder of the interval when it is not, so a
session that lives a day still gets its update and a relaunch does not. The grace
itself went from **5 s to 30 s** — 5 s is not "after launch", it is during the first
page the user asked for, and nothing about a refresh is urgent when the cached lists
are already attached. **Unless they are not**: a machine with nothing compiled keeps
the old 5 s, because there the wait is not a day of staleness, it is unfiltered
browsing, and D14 keeps the lists out of the bundle so a first run genuinely has
nothing. And a compile that did happen now leaves a second before the
next one starts: it does not make the stalls smaller, it puts a responsive second
between them instead of running three of them together.

## Command bar

`Tests/Perf/BudgetTests.testCommandBarPresentation` times
`CommandBarController.present(.newTab:in:)` against a session with 40 open tabs, twenty
times, and reports the first and the median. The first present is the one the user
notices, so it is asserted separately.

**First present 54.7 ms, median 8.8 ms, against a budget of 100 ms.** The first is ~6× the
rest — that is AppKit loading the panel's views and the field editor once — and it is still
comfortably inside budget, which is the number that matters because it is the one the user
feels on the first `⌘T` of a session.

### A keystroke, to rows on screen (§9.7)

`Tests/Perf/BudgetTests.testCommandBarKeystroke` opens the real bar over a store of 3,000
visited pages (60 sites, one to four visits each over four months, about one in seven
typed) with 40 open tabs, and types seven words into it a key at a time through
`NSWindow.sendEvent`. Two clocks start at the key-down:

- **local rows**: until the synchronous half (§9.7's in-memory merge) has run and the window
  has laid out and drawn the rows it put up;
- **with the store's rows**: until the store's answer for that exact query has been merged
  (`CommandBarController.historyAnswered`) and laid out and drawn in turn — the moment the
  list stops changing under the hand.

The first word is the session's first typing and is reported apart; the budget is for the
other six words, 42 keys. 2026-10-01, MacBook Pro M1 Pro, 16 GB, macOS 27.0, Debug, **with
a load average of 12–27 from other builds running beside it**, so read these as a busy Mac:

| | local rows, median | p95 | with the store's rows, median | p95 | first word, worst key |
|---|---|---|---|---|---|
| rows built anew per key (before) | 10.4–11.3 ms | 25.5–29.1 ms | 33.0–35.9 ms | 52–69 ms | 33–56 ms |
| rows refilled in place (now) | **8.6–13.4 ms** | **17.5–23.2 ms** | **31.4–37.4 ms** | **41–55 ms** | 20–24 ms, once 108 ms |

**Budgets: local rows 16 ms at the median and 33 ms at p95; with the store's rows 50 ms at
the median and 100 ms at p95.** One frame is §9.7's figure for a typical key; the p95 gets
two because the slow keys are not ours to make faster (below). The store's half is the
FTS5 prefix query plus §9.3's ranking — about 20 ms over these 3,000 pages — and a second
refill of the rows when it lands.

Where a key's time went, timed inside `runQuery`: the merge is **0.3–1 ms**. Rebuilding the
eight row views was **3–15 ms**, and it happened twice per key, once for the local rows and
once when the store answered, so `CommandBarResultsView` now keeps its rows and refills
them; that took about 2 ms off the median and 6 off the p95. What is left of a slow key is
not in the controller: the first two or three keys after the bar opens spend 15–40 ms inside
`sendEvent`, of which `inputDidChange` — merge, rows and all — is 2–9 ms, and the rest is
AppKit's on either side of it, which this test cannot divide further. The keys after them
cost 5–9 ms in all.

### §9.3's ranking, against a real history

§9.3's acceptance: after a week of use, the page meant is the first row for at least 90 % of
2-character queries. `Tools/ranking-check.sh [luna.sqlite]` checks it on a real database
without writing to it (a read-only SQLite backup, copied again before the store opens it).
`Tests/CommandBar/RankingCheckTests` takes the 30 newest pages the user typed or chose their
way to, less search results pages, and types each one's host without `www.`, cut to 2, 3 and
4 characters, into the real ranking: `BrowserStore.searchHistory` and
`CommandBarRanking.merge` over the Space's tabs, adaptive lessons, commands and settings,
without the network's suggestions. The pages and the misses are printed on the Mac it runs on
and recorded nowhere; these are the counts.

2026-10-01, the owner's history: 29,055 pages, 72,610 visits, 3,444 of them typed, 33
adaptive lessons, 22 open tabs and 333 closed ones.

| first row is | at 2 characters | by 3 | by 4 |
|---|---|---|---|
| the page | **8 / 30 (27 %)** | 12 / 30 (40 %) | 13 / 30 (43 %) |
| a page of its site | 12 / 30 (40 %) | 21 / 30 (70 %) | 24 / 30 (80 %) |

**It fails the 90 %.** The 22 misses at two characters:

- **16: the search row led.** It leads unless §9.4 can complete the query from the top row
  (§32a), and in 14 of the 16 the top row was an open or closed tab that holds the two
  letters anywhere in its title or address — `fa` inside a path, `uo` inside a Drive file
  id — so there was nothing to complete from. Tabs are matched by substring and rank above
  history, and with 333 closed tabs two letters match most of them. In the other
  two the best history page matched the letters somewhere other than its host.
- **5: an adaptive lesson led**: four to another page of the same site (`gi` has learned one
  GitHub repository and three misses wanted other GitHub pages; `it` learned a site's front
  page and the miss wanted its sign-in page), one to another site.
- **1: an open tab of another site led.**

On this history a query's sources, store search and merge take **14 ms** at the median.

#### 2026-10-03: a visited site leads

The fix is the rule Firefox's address bar and Safari's top hit use. When what was typed begins
the host of a site the Space has been to, that site is the first row, its address is completed
in the field, and the search row is second (`CommandBarRanking+Lead`). The sites come from
`BrowserStore.visitedSites`: one row per host, its front page when it has been visited and
its best page otherwise, ordered by the points of typed and bookmarked visits first. The bar
reads the list when it opens and matches it on the keystroke itself, so the completion no
longer waits for the history search, which could not have found it anyway: its two dozen best
pages for `lo` were `login` pages. A page the adaptive table learned for exactly the typed
letters still leads; a lesson learned for a longer string no longer does. A tab that holds the
letters only inside a word (`gi` in `Digital`) now ranks below the closed tabs.

The same check, two days on, so 30 newer typed pages (the newest 30 change as the history
grows). Before and after on the same day and the same database:

| first row is | at 2 characters | by 3 | by 4 |
|---|---|---|---|
| the page, before | 9 / 30 (30 %) | 13 / 30 (43 %) | 15 / 30 (50 %) |
| the page, after | **21 / 30 (70 %)** | 21 / 30 (70 %) | 22 / 30 (73 %) |
| a page of its site, before | 15 / 30 (50 %) | 22 / 30 (73 %) | 25 / 30 (83 %) |
| a page of its site, after | **27 / 30 (90 %)** | **28 / 30 (93 %)** | **29 / 30 (97 %)** |

Ordering the sites by every visit instead of typed visits first gave 21 / 30, 26 / 30 and
27 / 30 for the site: a site reached by links all day is not the one the user types. Letting
a lesson learned for a longer string pick the site gave 21 / 30 at two characters — the table
holds one-off choices for longer strings that outvote a site typed every day.

What is left at two characters is two sites the user types that begin with the same letters,
where the more frecent one leads (3 of 30); the other page misses are the right site
opening its front page or its best page when another page of it was meant (6). Both are what
a frecency ranking does.

The list costs nothing on the keystroke: 69 sites in the checked Space, read in **4–11 ms**,
once per opening, off the main thread. On a synthetic Space of 29,000 pages, 3,000 sites and
about 72,000 visits the read takes **130 ms**, still off the main thread, while the previous
list answers. Scanning 5,000 sites none of which match stays under 5 ms per keystroke
(`CommandBarLeadTests`). The keystroke budget, same session, load average 7–30 from other
builds (`BudgetTests.testCommandBarKeystroke`, three runs after, one before):

| | local rows, median | p95 | with the store's rows, median | p95 |
|---|---|---|---|---|
| before | 13.4 ms | 18.1 ms | 33.1 ms | 47.5 ms |
| after | **11.7–15.4 ms** | **18.6–24.6 ms** | **32.3–35.0 ms** | **40.9–51.3 ms** |

Inside the 16 / 33 and 50 / 100 ms budgets. A key now also completes the field, which it
seldom did before.

## Sidebar

`Tests/Perf/BudgetTests.testSidebarScrollFrameCost` drives `TabListController` with 40
rows through 120 scroll steps and times layout + a synchronous `display()` per step. A
frame over **8.33 ms** cannot be delivered at 120 Hz.

This is a **ceiling test, not a frame-rate reading**: it sees main-thread work, not the
compositor, and a test host has no ProMotion display. Passing it means 120 fps is possible;
§19.5's Animation Hitches instrument is what confirms it happens.

**Median 0.05 ms per frame, p95 0.97 ms, against a ceiling of 8.33 ms.** Eight times the
headroom. `NSTableView` row recycling with a fixed row height is doing exactly what
`TabListController`'s header claims it does.

Note the opt-in is a **file**, `/tmp/luna-perf-enabled`, not an environment variable.
`xcodebuild test` does not pass its environment to a hosted unit test's host app — verified
with `LUNA_PERF=1` in the environment *and* `TEST_RUNNER_LUNA_PERF=1` on the command line;
the host saw neither and skipped both tests while reporting `** TEST SUCCEEDED **`. A perf
test that silently skips is worse than none, so `run.sh` touches the marker and reads the
numbers back from a file the test writes.

## Hiding the sidebar

Not a §19 budget; measured because it was the most visibly expensive thing the chrome did.
`⌘S` changes the page's width by 280 pt over 0.20 s, and a web view handed a new width
re-flows the document — so the question is how many times it is handed one.

Measured on the real app against a page that counts its own `resize` events, 1400 pt window,
M1 Pro, macOS 27:

| | before | after |
|---|---|---|
| hiding the sidebar | **13 re-flows** | **1** |
| showing it again | **10 re-flows** | **1** |

`ContentCardView.beginGeometryTransition` was already meant to make it one, and did not:
it swapped the page onto a fixed-width constraint but left the layout pass to the animated
transaction that followed, so AppKit animated the page's width like any other frame change.
The fix is a `Tokens.Motion.immediately` layout at the moment the constraint changes, and
holding the page at the **wider** of the two widths for the whole slide — the final width
when hiding, the current one when showing — so the card's edge does the moving and the page
is never resized while anything is animating. `Tests/Window/ChromeTransitionTests` asserts
both halves.

**What is left is WebKit's, not Luna's.** The one re-flow is asynchronous: the web process
repaints at the new width a frame or three into the slide, whenever it is ready. A 240 fps
capture of the transition shows the page's text re-wrapping exactly once, in one frame.
Removing that last step would mean holding a snapshot over the live view and cross-fading,
which buys a jump-free slide at the cost of showing a stale page during it.

## §19.6 energy

- Nothing in Luna calls `ProcessInfo.beginActivity`, `disableSuddenTermination` or
  `IOPMAssertion`, so App Nap is not prevented. (`grep -r beginActivity .` — no hits.)
- `applicationShouldTerminateAfterLastWindowClosed` returns `true`, so there is no
  window-less state for a timer to run in: closing the last window quits.
- The lifecycle sweep is a single 60 s `Timer` with **30 s tolerance**, so it coalesces
  with other wake-ups instead of demanding one of its own.

## Page loads: what a WebKit browser can still start early

Measured 2026-10-01 on an Apple M1 Pro, macOS 27.0, against the real web, with a
throwaway harness that builds every web view from `WebViewFactory` and gives each round a
fresh `nonPersistent()` store. Medians of 7 to 11 rounds, arms rotated per round.

**Luna's own stack is not the cost.** On local pages its configuration, scripts and
observers add about 7 ms to a load (the `page` scenario above).

**What did nothing in a `WKWebView`:**

- **`<link rel=preconnect>`** 250 ms before navigating, standing in for a pointer resting on
  a link: commit within noise of no preconnect on Wikipedia, BBC, Hacker News and GitHub.
- **Speculation rules.** `HTMLScriptElement.supports('speculationrules')` answers `true`,
  but neither `prefetch` nor `prerender` changed the next click: Wikipedia 268 → 247 ms,
  BBC 204 → 198 ms, MDN 75 → 102 ms. `relList.supports('prefetch')` is `false`.

**What works:**

Return to loaded, in ms:

| Page | Cold | Preloaded at page size | Preloaded at no size |
|---|---|---|---|
| Wikipedia, WebKit | 360 | 3 | 1,758 |
| Wikipedia, Safari | 383 | 6 | 19,219 |
| Apple | 548 | 3 | 3 |
| The Verge | 1,841 | 1,128 | 1,151 |
| BBC (earlier run) | 513 | — | 5 |
| GitHub (earlier run) | 349 | — | 5 |

- **Loading the command bar's top hit before Return** (`TopHitPreload`), started 0.6 s
  before Return, as typing gives it. **It has to load at the size it will be shown at**:
  a zero-size web view stalls some sites (the Wikipedia rows above). Its
  `inactiveSchedulingPolicy` made no difference either way.
- **One spare web view** (`WebViewFactory+Spare`) that has loaded an empty document:
  commit 20–35 ms sooner, finish 25–60 ms sooner (Wikipedia, The Verge, BBC, Apple). A
  view that is built but loads nothing gained nothing, and was slower on three of four
  sites. The empty document leaves no back-list entry.

**Tab switching.** A hibernated tab reloads its page, so §19.2's budget went from 4 live tabs
to 8 and its idle threshold from 5 to 30 minutes, measured from when the tab was left. At
the 808 MB measured for 6 live tabs, eight is about 1.1 GB, inside §19.1's 3.5 GB.
Under memory pressure (from a macOS warning until it reports normal) the sweep goes back to
3 live tabs and 5 minutes: `HibernationPolicy.tight`.

## §19.5 Instruments pass

`make instruments` (`Tools/perf/instruments.sh`) records **Time Profiler**, **Allocations** and
**Leaks** with `xcrun xctrace` over the harness's `page` scenario, five rounds by default:
three local documents (1, 11 and 31 frames) loaded through a bare `WKWebView`, Luna's
configuration, and the full `TabController`, plus building a web view with nothing in it.
The traces stay in `Tools/perf/.build/instruments/<date>/` (ignored; Allocations alone is
~370 MB) for Instruments.app, and the headline lines go to the run log below.

What it profiles is the harness process: BrowserKit, linked in and built `-O`, driving real
web views. WebContent, GPU and Networking processes are not in these numbers, and neither is
Luna's chrome.

### 2026-10-11 — Mac mini (Mac16,10), Apple M4, 10 cores, 16 GB, macOS 26.5.2 (25F84), xctrace 16.0 (17F113)

Three passes in one hour, the last of them logged. The range is all three.

| | logged pass | range over 3 | regression if |
|---|---|---|---|
| on-CPU samples (1 ms) | 2,508 | 2,508–3,937 | — (load-dependent) |
| hangs over 250 ms | **0** | 0 | any |
| `TabController.load(_:into:)`, inclusive | **16.9 %** | 13.5–16.9 % | it climbs well past the range |
| `WebViewFactory.makeWebView`, inclusive | 3.8 % | 3.2–3.8 % | |
| `TabController.ensureWebView`, inclusive | 3.2 % | 2.8–3.2 % | |
| live heap after the scenario | **44,524 nodes, 5,949 KB** | 40,237–44,524 nodes, 5.5–5.8 MB | it grows with rounds |
| phys_footprint after / peak | 39.1 MB / 39.9 MB | 34.9–39.1 / 38.1–39.9 MB | |
| `WKWebView` / `WKNavigation` / `WKWebViewConfiguration` alive | **0 / 0 / 0** | 0 (configuration: last 2 passes) | any |
| leaks | 288, 18,816 bytes | 208–288, 14.7–18.8 KB | a new root type |
| leak stacks with a frame of Luna's code | **0** | 0 | any |

Reading it:

- **The hottest Luna frame is WebKit's work.** `TabController.load(_:into:)` is a two-branch
  function, and 424 of its 425 samples are in `-[WKWebView loadFileURL:allowingReadAccessToURL:]`,
  whose leaf frames are CFURL and `WTF::URLParser` parsing and CFString accessors.
  Nothing of ours to trim there, and the same goes for `WKWebView.init` under
  `makeWebView`.
- **No leaks are Luna's.** Every leak is one of three `NSXPCConnection` root cycles that
  AppIntents' `LNProcessInstanceRegistryClient` creates; no
  leak stack has a frame in BrowserKit. Each pass had three; how many nodes hang off each
  varies, and that is the 208–288 spread.
- **§19.2 holds under Allocations.** With the scenario finished and every tab hibernated, no
  `WKWebView`, navigation or configuration is alive. A snapshot taken as the process exits
  instead finds three to six still there — WebKit lets them go asynchronously, and the
  process was already on its way out. That is why Leaks attaches to a harness that lingers.
- **Not extracted:** total (cumulative) allocations. `xctrace export` has no table for the
  Allocations or Leaks instruments, so the live-heap and leak numbers come from `leaks` and
  `heap` run against the same lingering process. The cumulative figures are in
  `Allocations.trace`, in Instruments.app.

### Animation Hitches: not recorded

Hitches are frames that missed their display deadline, so the instrument needs Luna's window
on a display, animating. The harness has no window, and `Luna.app` cannot be profiled out of
sight today: it sets `.regular`, calls `NSApp.activate()` and shows its window
(`AppDelegate.applicationDidFinishLaunching`), hands a second copy off to a running Luna with
`activates = true`, and `CFFIXED_USER_HOME` does not move `UserDefaults` — measured: a write
under it lands in `~/Library/Preferences`.

It needs a foreground session the owner schedules (unverified, not run):
`xcrun xctrace record --template 'Animation Hitches' --launch -- DerivedData/Build/Products/Debug/Luna.app/Contents/MacOS/Luna`
with no other Luna running, then a fixed sequence by hand: open and close the sidebar,
swipe between Spaces, open the command bar, raise a toast. A separate macOS user account
keeps the session and preferences out of it.

### Running it

- The harness binary is copied to a temporary directory first. Run from under `~/Desktop`, a
  process launched by xctrace blocked in dyld opening its own executable and never started;
  the likeliest reason is the Desktop folder's privacy protection, not confirmed.
- The copy is ad-hoc signed with `get-task-allow`, as Xcode signs a Debug build. Without it,
  Allocations left the target suspended until the time limit.
- If xctrace says *could not lock kperf*, or sits after *Target app exited* with nothing
  moving, a `DTServiceHub` from an earlier recording is holding on: `pkill -9 DTServiceHub`
  and run it again. A `spindump` in progress holds kperf too.

## Soak: extensions and live pages over ten minutes

`Tools/perf/run.sh soak` is the run that would have caught 2026-12-18's findings before the
owner's Activity Monitor did. Every other scenario here measures a moment; this one
measures a slope.

What it runs: the installed extensions, loaded through BrowserKit's real
`ExtensionManager` into every Space that has them on, and six live tabs (the six pages
above) on those Spaces' extension controllers. No window, no activation, no Luna UI.
Every process of the run is sampled every 30 s for 10 minutes (`phys_footprint` from
`proc_pid_rusage`), labelled harness, tab, extension host, Networking or GPU, and the
run **fails if any process grows faster than 20 MB/min** (least-squares slope over at
least three samples). Pages and every extension but one measured 0 MB/min; the leaking
host 35–57 MB/min in the 2026-12-18 bisect, so 20 sits between them.

How it stays off the owner's screen and profile: the harness is wrapped in an ad-hoc
signed `LSUIElement` app with a bundle ID of its own (`dev.novapps.luna.perf.soak.<pid>`),
opened with `open -g -n -j` and `CFFIXED_USER_HOME` pointing at a scratch home. It copies
`Extensions/`, `luna.sqlite` (+ WAL) and the `luna.extensions.*` defaults from
`SOAK_FROM` (default: the installed Luna's folder, read only) and opens only the copies.
cfprefsd ignores `CFFIXED_USER_HOME`, which is why the bundle ID is unique: its defaults
domain is deleted afterwards, along with the scratch home and the app's LaunchServices
record. Knobs: `SOAK_FROM`, `SOAK_PAGES`, `SOAK_MINUTES`, `SOAK_SHOWN` (how many Spaces, in sidebar order, a window stands in; the rest never load their extensions), `SOAK_DEFAULTS`, and
`SOAK_SAMPLES=<file>` to keep the raw samples.

Attribution is by owner, not by path. Every WebKit helper is matched to the harness by
its resource coalition from `launchctl print pid/N` (Outlook, Raycast and Safari run
WebContent processes on this Mac too; one of Raycast's, 156 MB, landed in `tabs`'
after-hibernation total before this). The coalition, not the bundle ID, because a Luna
built from the checkout and the installed one share `dev.novapps.luna`. `tabs` and
`launch` use the same attribution now.

### 2026-12-18 — Mac mini M4, 16 GB, macOS 26.5.2, origin/main at 421e638, the owner's 6 extensions in 2 Spaces

Copies of the owner's extensions with their `extensionSpaces` rows and empty extension
storage; release build of the harness.

| Role | pid | Start | End | Peak | MB/min | |
|---|---|---|---|---|---|---|
| GPU | 41192 | 11 MB | 10 MB | 11 MB | -0.0 | |
| Networking | 41191 | 38 MB | 28 MB | 38 MB | -1.4 | |
| extension host (1Password) | 19 processes, each too short to judge | 153–190 MB | | | | |
| extension host (Bitwarden) | 41259 | 254 MB | 796 MB | 797 MB | +59.6 | **over** |
| extension host (Bitwarden) | 41476 | 266 MB | 795 MB | 795 MB | +58.4 | **over** |
| extension host (Darkroom) | 2 processes, each too short to judge | 16 MB | | | | |
| extension host (Docta) | 4 processes, each too short to judge | 19–22 MB | | | | |
| extension host (Price Peek) | 1 process, too short to judge | 16 MB | | | | |
| extension host (Proton Pass) | 2 processes, each too short to judge | 46–57 MB | | | | |
| harness | 41184 | 219 MB | 121 MB | 219 MB | -2.5 | |
| tab developer.mozilla.org | 41208 | 170 MB | 169 MB | 170 MB | -0.0 | |
| tab en.wikipedia.org | 41193 | 56 MB | 56 MB | 57 MB | +0.0 | |
| tab github.com | 41222 | 126 MB | 126 MB | 127 MB | -0.1 | |
| tab news.ycombinator.com | 41201 | 35 MB | 35 MB | 35 MB | -0.1 | |
| tab www.apple.com | 41215 | 67 MB | 66 MB | 67 MB | -0.0 | |
| tab www.theverge.com | 41227 | 312 MB | 301 MB | 312 MB | -0.6 | |

**FAIL: Bitwarden's background, one per Space, +58–60 MB/min**, 254 → 796 MB in ten
minutes. Every tab, Networking, GPU and the harness are flat or shrinking.

Also visible in the samples:
- 1Password's background is a new process in each Space at every 60 s sample (t = 0, 60,
  120 … 540), never seen twice. That matches the extension host's at-most-once-a-minute
  background reload; the cause is not confirmed here. Not a leak either way.
- Darkroom, Price Peek and Proton Pass are seen at t = 0 and never again.
- In an earlier 10-minute run of the same setup, WebKit replaced each Bitwarden host
  well short of the 1 GB seen in the real session (gone at 374 MB and 546 MB), and each
  replacement grew again at 56–60 MB/min. The verdict was the same.

## Corrections to §19

- **§19.1 states its memory budget in RSS.** RSS is the wrong unit for a multi-process
  browser: it counts the dyld shared cache once per process and excludes compressed pages,
  and here it is 3–5× smaller than `phys_footprint`. Worse, it *falls* while the memory is
  still charged to us. The budget should be stated in `phys_footprint` — what Activity
  Monitor shows and what the kernel's memory limits use. Both are recorded here meanwhile.
- **§19.2's "~0 by dropping the webview" holds** — measured, 86 % of footprint returned and
  five WebContent processes ended within ten seconds. Worth writing the measured number
  into §19.2 next to the "~39 MB in mainstream browsers" reference point it currently
  compares itself to, so the claim stops being a target and starts being a result.
- **§19.1's "40 tabs, 6 live" is easy.** With 3.5 GB of budget and ~800 MB of reality, the
  interesting number is not 40 tabs — it is what happens at 6 *heavy* live tabs, or at 200
  tabs. Suggest re-stating the budget against a worse case, since as written it will pass
  forever without telling anyone anything.
- **§19.3's "one Networking process per profile" assumption**: measured, three data stores
  share one Networking and one GPU process.

---

# Run log

Everything below is appended by `Tools/perf/run.sh`, newest last.

### 2026-09-17 23:32 — Apple M4, 16 GB, macOS 26.5.2

```
PERF command-bar first 38.0 ms, median 7.7 ms (budget 100 ms)
PERF sidebar frame median 0.02 ms, p95 0.19 ms (budget 8.33 ms)
```

### 2026-09-17 23:35 — Apple M4, 16 GB, macOS 26.5.2

```
TABS 310 MB RSS / 837 MB footprint  (budget 3.5 GB = 3584 MB)
HIBERNATED 61 MB RSS / 111 MB footprint, WebKit processes 8 → 3, tabs still holding a WKWebView: 0 (must be 0), WKWebViews still alive after release: 0 of 5 (must be 0)
LAUNCH median 247 ms  (budget 800 ms)  min 186 max 672
IDLE 81 MB RSS / 31 MB footprint, 0 WebKit helper processes (§19.4 expects 0)
PERF command-bar first 27.7 ms, median 7.8 ms (budget 100 ms)
PERF sidebar frame median 0.02 ms, p95 0.20 ms (budget 8.33 ms)
```

### 2026-09-18 00:05 — Apple M4, 16 GB, macOS 26.5.2

```
TABS 295 MB RSS / 809 MB footprint  (budget 3.5 GB = 3584 MB)
HIBERNATED 111 MB RSS / 112 MB footprint, WebKit processes 8 → 3, tabs still holding a WKWebView: 0 (must be 0), WKWebViews still alive after release: 0 of 5 (must be 0)
LAUNCH median 268 ms  (budget 800 ms)  min 182 max 421
IDLE 69 MB RSS / 28 MB footprint, 0 WebKit helper processes (§19.4 expects 0)
PERF command-bar first 26.3 ms, median 9.6 ms (budget 100 ms)
PERF sidebar frame median 0.02 ms, p95 0.52 ms (budget 8.33 ms)
```

### 2026-09-19 22:38 — Apple M1 Pro, 16 GB, macOS 27.0

```
PAGE bare 66.3 ms, -0.2 ms configuration, +6.8 ms scripts and observers, Luna 73.0 ms (+6.6 ms)
```

### 2026-10-11 14:58 — Instruments, Apple M4, 16 GB, macOS 26.5.2, Xcode 16.0 (17F113)

```
TIME page x5: 2508 1 ms samples of the harness process on CPU, 0 hangs over 250 ms
TIME   ours   16.9 %  static TabController.load(_:into:)
TIME   ours    3.8 %  static WebViewFactory.makeWebView(configuration:)
TIME   ours    3.2 %  TabController.ensureWebView(restoringSession:loadingFallback:)
TIME   ours    2.9 %  @nonobjc WKWebView.init(frame:configuration:)
TIME   ours    0.8 %  TabController.decidePolicy(for:in:decisionHandler:)
TIME   ours    0.7 %  TabController.activate()
TIME   self    7.3 %  start_wqthread
TIME   self    6.4 %  mach_msg2_trap
TIME   self    5.3 %  __CF_IS_OBJC
TIME   self    2.8 %  CFStringGetLength
TIME   self    2.5 %  _CFStringGetCStringPtrInternal
ALLOC page x5, after the scenario: 44524 nodes, 5949 KB live; footprint 39.1M, peak 39.9M
ALLOC   WKWebView: none live
ALLOC   WKNavigation: none live
ALLOC   WKWebViewConfiguration: none live
LEAKS page x5: 288 leaks, 18816 bytes; roots: 3x ROOT CYCLE: <NSXPCConnection>; frames of Luna's code in leak stacks: 0
HITCHES not recorded: Animation Hitches needs Luna's window on a display (docs/PERF.md, §19.5)
```

### 2026-12-18 15:28 — Apple M4, 16 GB, macOS 26.5.2

```
SOAK start: 2 Space(s), 6 page(s), 11 extension context(s) [Darkroom, Docta, 1Password – Password Manager, Bitwarden Password Manager, Proton Pass: Free Password Manager, Proton Pass: Free Password Manager, Darkroom, Docta, Bitwarden Password Manager, Price Peek, 1Password – Password Manager], 10 min every 30 s, pid 41184
| Role | pid | Start | End | Peak | MB/min | |
|---|---|---|---|---|---|---|
| GPU | 41192 | 11 MB | 10 MB | 11 MB | -0.0 |  |
| Networking | 41191 | 38 MB | 28 MB | 38 MB | -1.4 |  |
| extension host (1Password – Password Manager) | 19 processes, each too short to judge | 153–190 MB | | | | |
| extension host (Bitwarden Password Manager) | 41259 | 254 MB | 796 MB | 797 MB | +59.6 | **over** |
| extension host (Bitwarden Password Manager) | 41476 | 266 MB | 795 MB | 795 MB | +58.4 | **over** |
| extension host (Darkroom) | 2 processes, each too short to judge | 16–16 MB | | | | |
| extension host (Docta) | 4 processes, each too short to judge | 19–22 MB | | | | |
| extension host (Price Peek) | 1 process, too short to judge | 16–16 MB | | | |  |
| extension host (Proton Pass: Free Password Manager) | 2 processes, each too short to judge | 46–57 MB | | | | |
| harness | 41184 | 219 MB | 121 MB | 219 MB | -2.5 |  |
| tab developer.mozilla.org | 41208 | 170 MB | 169 MB | 170 MB | -0.0 |  |
| tab en.wikipedia.org | 41193 | 56 MB | 56 MB | 57 MB | +0.0 |  |
| tab github.com | 41222 | 126 MB | 126 MB | 127 MB | -0.1 |  |
| tab news.ycombinator.com | 41201 | 35 MB | 35 MB | 35 MB | -0.1 |  |
| tab www.apple.com | 41215 | 67 MB | 66 MB | 67 MB | -0.0 |  |
| tab www.theverge.com | 41227 | 312 MB | 301 MB | 312 MB | -0.6 |  |
SOAK FAIL 6 page(s), 11 extension context(s), 10 min: worst extension host (Bitwarden Password Manager) +59.6 MB/min (limit 20), 2 process(es) over
```

### 2026-12-21 — a Space's extensions load when it is first shown

`run.sh soak` with `SOAK_PAGES=0 SOAK_MINUTES=5`, copies of Bitwarden and 1Password on in
two Spaces, empty extension storage, no copied defaults. `SOAK_SHOWN=all` is how every
Space loaded before; `SOAK_SHOWN=1` is the owner's case, one Space in use.

| | Extension host processes | Their footprint |
|---|---|---|
| Both Spaces shown | 4 | 595–598 MB |
| One Space shown | 2 | 296–317 MB |

In both runs the hosts were up at the samples on the minute and gone at those on the
half minute, a new pid each time; the figures are the samples with hosts up.
