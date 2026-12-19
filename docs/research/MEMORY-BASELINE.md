# Where Luna's memory goes: baseline, 2026-12-18

Mac mini M4, 16 GB, macOS 26.5. Installed Luna 0.4.7, the owner's real session:
74 tabs, 2 Spaces, 6 extensions. Metric: `phys_footprint` from `footprint(1)`.
Every process was attributed to its app with `launchctl print pid/N` (bundle ID).

## 1. The whole browser, about 15 minutes after launch

| Process | Footprint | What it is |
|---|---|---|
| Extension host, Space 1 | 1,068 MB, growing | extension background content |
| Extension host, Space 2 | 1,055 MB, growing | the same, second Space |
| Extension host, Space 1 | 228 MB | 1Password's background |
| Extension host, Space 2 | 193 MB | the same, second Space |
| Gmail tab | 689 MB | a live page |
| Luna (UI process) | 173 MB (peak 513 MB) | Luna's own code |
| WebKit Networking + GPU | ~54 MB | shared services |
| Spare web view | 22 MB | prewarmed blank page |
| Total | ~3.5 GB | |

Launch +2 min: ~1.4 GB. About 70 % is extensions, not tabs.

Extension hosts were identified by their mapped files: each maps only
`WebExtensions/<store>/aeblfdkh…/DeclarativeNetRequestContentRuleList.data` and none of
Luna's `ContentRuleList-luna-*` files, which every real tab maps. The two store UUIDs
are the two Spaces.

## 2. The leak: Bitwarden

The large host per Space grew in lockstep: 315 → 419 → 917 → 1,068 MB (13:24 → 13:35),
about 50–60 MB/min with no interaction, almost all of it `WebKit malloc`. At ~1.07 GB
WebKit replaced the process; the extension pages came back in a new process that
regrew 267 → 320 MB in two minutes.

A windowless harness driving BrowserKit's real `ExtensionManager` with copies of the
extensions (8 min each, 30 s samples):

| Run | Start → end | MB/min |
|---|---|---|
| all 6 | 269 → 660 MB | 52 |
| Bitwarden alone | 278 → 428 MB | 35 |
| Bitwarden alone, empty storage | 267 → 606 MB | 57 |
| all but Bitwarden | flat, ≤ 192 MB | 0 |
| each other extension alone | flat or exits | 0 |

No native-messaging host was reachable in any run, so neither stored state nor native
messaging is needed for the growth. Not yet known: whether Bitwarden leaks the same way
in Chrome, or only in Luna.

Why it lives forever:
- every enabled extension loads its background content eagerly at launch, in every
  Space (`ExtensionHost.swift:131`, `ExtensionManager.swift:78-97`). WebKit would
  otherwise load it on demand (`WKWebExtensionContext.h:542-548`);
- "recovery" reloads background content at most every 60 s, forever;
- extension hosts are not tabs, so hibernation and the memory-pressure handler never
  touch them.

Installed: 1Password, Bitwarden, Proton Pass, Darkroom, Price Peek, Docta. All MV3.

## 3. Same six pages: Chrome vs Luna's engine

Wikipedia, Hacker News, MDN, apple.com, GitHub, The Verge. Chrome 159, fresh temporary
profile, background launch. Luna via `Tools/perf tabs 40 3 6`.

| | Footprint |
|---|---|
| Chrome, 14 processes | 736 / 758 / 756 MB |
| Luna engine, 9 processes | 836 / 821 MB |

Luna's engine is ~10 % heavier than Chrome on ordinary pages. The Verge: 335–343 MB in
the harness, 324 MB in the real Luna, so per-tab extension content scripts and Luna's
injected scripts add roughly nothing.

## 4. Luna's own process

- 151 MB at +2 min, 165–195 MB at +12–15 min, peak 513 MB in the first minutes.
- PERF.md's idle figure is 28–31 MB (seeded session, no extensions). Unexplained 5–6×.
- At +2 min: 65 MB `MALLOC_SMALL`, 52 MB "owned physical footprint (unmapped)" (usually
  GPU memory the process owns), 17 MB WebKit malloc.
- Unbounded: `SidebarIcons.cache`. Cold `TabController`s stay in `session.controllers`
  with `markdownHistory` after hibernation.

## 5. Policy choices that cost memory

- Up to 8 tabs awake, each kept 30 min after leaving it. An awake tab measured 9–700 MB.
- Luna Control's `wakeForControl` and tab open skip the live-tab budget. One read woke
  a Gmail tab: 80 → 716 MB in 3 minutes.
- One spare web view always loaded (22 MB); top-hit preload loads a hidden tab while
  typing.

## 6. Measurement gaps

- Luna has no memory telemetry: no footprint, no per-tab attribution, no log line.
  WebKit itself logs `Memory usage info dump` per WebContent process under
  `com.apple.WebKit:PerformanceLogging`.
- `Tools/perf` counts every new WebKit process on the machine as Luna's
  (`Measure.webKitHelpers`, path match only). A Raycast process (156 MB) landed in its
  after-hibernation numbers today.
- `Tools/perf` has no extensions and no real web apps.

## 7. What "100×" can and cannot mean

Today ~3.5 GB, so 100× lighter = 35 MB. Chrome on six pages ~750 MB, so 100× better =
7.5 MB.

Not reachable for the whole browser with a live page on system WebKit:
- one blank WebKit page process (Luna's spare, empty document): 9 MB measured;
- WebKit's Networking process: 25 MB measured idle; the sandboxed page process has no
  network access of its own, so every WKWebView needs it;
- a bare AppKit app with a window (TextEdit): 13 MB;
- sum 47 MB > 35 MB. 7.5 MB is below one blank page process. These floors are Apple's
  code; lowering them means shipping our own WebKit.
- A live page cannot go below what its own code writes (Gmail: 400 MB of WebKit malloc).

Reachable, part by part:

| Part | Today | Floor | 100×? |
|---|---|---|---|
| Extension hosts | 2.5 GB, growing | 0 when idle (MV3 workers load on demand) | yes |
| Cold tabs | 19 KB for 34 tabs | already there | done |
| Awake background tabs | up to 8 × 9–700 MB | 0 (hibernate) | yes, trading switch speed |
| Luna's UI process | 173 MB, 513 peak | ~13 MB (bare AppKit) | no; ~13× max |
| The visible page | 300–700 MB | what the page writes | no |

## Side findings

- 2 Luna crashes (12-16, 12-17): SIGSEGV in `NSFileHandle.write` from
  `WebExtensionMessagePort.receiveMessage`: native messaging writes to a dead handle.
- 2 WebContent crashes: `WorkerOrWorkletGlobalScope::vm()` null.
- WebKit logs "tabsForWebExtensionContext: does not contain the active tab" for Luna.
