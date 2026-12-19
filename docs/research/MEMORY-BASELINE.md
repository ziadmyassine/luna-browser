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

## After the fixes (2026-12-19)

Same Mac, the owner's real session, one footprint sample a minute per process,
attributed by bundle ID; extension hosts found as in §1. The same replay each run via
Luna Control: launch, wake the Gmail tab at +3¾ min, open The Verge at +11 min for 2 min,
17 min in all.

| Launch + | 0.4.8 total | 0.4.8 ext. hosts | 0.4.9 total | 0.4.9 ext. hosts |
|---|---|---|---|---|
| 3 min | 1,400 MB | 1,255 MB | 1,256 MB | 1,125 MB |
| 8 min | 2,769 MB | 1,854 MB | 1,853 MB | 1,083 MB |
| 13 min | 3,866 MB | 2,619 MB | 1,898 MB | 1,151 MB |
| 17 min | 2,933 MB | 2,016 MB | 1,893 MB | 1,144 MB |
| 14–17 min | 2.8–3.7 GB | 1.9–2.8 GB | 1.82–1.89 GB | 1.07–1.15 GB |

Baseline (0.4.7): ~3.5 GB at ~15 min, extension hosts ~2.5 GB.

- 0.4.8 matched the baseline: its size cap never ran in the real app. It found an
  extension's process only through `_backgroundWebView`, which WebKit had already
  unloaded. The drop at +16 min is WebKit replacing a 1.2 GB host, as in §2. Fixed in
  #282.
- 0.4.9: the log shows Bitwarden (`nngceckbapebfimnlniiiahkandclblb`) cycled at
  421–428 MB, about every 4 minutes per Space. Its hosts peak at 420–450 MB in the
  samples, then a new one is first sampled at 260–330 MB.
- From +7 min, 0.4.9's extension hosts stay at 1.06–1.17 GB while 0.4.8's grow to
  2.76 GB; at +14–17 min the total is 1.8–1.9 GB against 2.8–3.7 GB.

Not exercised by this replay: memory pressure (none occurred, so the adaptive tight
policy is untested here) and filter-list updates (none were due).
