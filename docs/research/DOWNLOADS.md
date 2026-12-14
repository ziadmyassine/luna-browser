# Open-source download managers: adopt one, port one, or grow our own

**Status: research, nothing built yet.** Researched 2026-12-14 against `3023c5a`.
Three parallel investigations: the engines (aria2, libcurl, Gopeed, Surge,
libtorrent, libtransmission, axel, wget2, URLSession), the full download-manager
apps, and how other browsers do it (WebKit's public API, DuckDuckGo's macOS
browser, Chromium, Firefox). Repo numbers come from the GitHub API on that day.
Anything not confirmed from a primary source is marked *unverified*.

---

## The answer

**Do not embed an engine. Keep `WKDownload`, and copy DuckDuckGo's download
code ideas (Apache-2.0, a Swift/WebKit browser with the same constraints as ours).
Add an optional URLSession fast path later, and only behind a measurement.**

Why, in four lines:

1. **The browser's own request is the one that works.** Re-fetching a download
   outside WebKit breaks on POST-form downloads, `blob:` URLs, one-time signed
   links, HTTP auth/client certs, partitioned cookies and bot checks keyed on
   the TLS fingerprint. Every external manager suffers from this. It is why
   their browser extensions "sometimes don't catch the download".
2. **No engine is a clean fit on macOS.** aria2 has every feature, but its last
   release was 1.37.0 (2023-11). It has an unpatched certificate-check CVE
   (CVE-2026-8367), no macOS binary, and TLS through deprecated SecureTransport.
   curl dropped SecureTransport in 8.15.0, so it would mean bundling OpenSSL.
   Gopeed brings a Go runtime into the process.
3. **The speed promise is weak.** Chromium ships parallel downloading on by
   default only on Android, and keeps it off on desktop. The evidence for
   segmented downloads is "helps on servers that throttle each connection,
   hurts or does nothing elsewhere".
4. **The gaps users notice are not speed.** In Luna today they are: resume is
   lost on quit, there is no Finder progress, and there is no queue. All three
   are solvable on `WKDownload` with public API.

Licensing blocks nothing (every candidate is GPL-3-compatible). It is not the
deciding factor.

---

## What Luna has today

`Luna/Features/Downloads/` (about 2,200 lines) on public `WKDownload`:

- One connection per file. Progress comes from KVO on `download.progress`.
- Retry from `resumeData` through any live web view of the same Space.
- Quarantine record (`quarantineProperties`), plus a confirmation for files
  that run when opened.
- A per-Space Downloads list, a progress line, and a completion popover.

**Gap found:** `resumeData` lives only on the in-memory `DownloadItem`.
Nothing persists it, so quitting Luna throws away every partial download.

---

## Engines (could sit under Luna)

| Engine | Licence | Health (2026-12) | What it gives | macOS catch |
|---|---|---|---|---|
| aria2 | GPL-2+ w/ OpenSSL exc. | 1.37.0 from 2023-11. Upstream is mostly dependabot | Segmenting (≤16/server), session survives restart, speed limits, mirrors, checksums, FTP, BitTorrent, Metalink. HTTP/1.1 only, no HLS | No mac binary. SecureTransport TLS. CVE-2026-8367 unpatched. RPC needs `--rpc-secret` |
| libcurl | MIT-style | 8.24.0 (2026-12-09), daily commits | Transfer primitives only (Range, rate cap, HTTP/3). The manager is all our code | Needs bundled OpenSSL/wolfSSL since 8.15.0 |
| Gopeed core | GPL-3.0 | v2.0.0 (2026-11-25), active | HTTP segmenting, HLS, BitTorrent, ed2k, checksums. Already exports a C ABI | Go runtime + GC inside our process; size unverified (tens of MB) |
| Surge | MIT | v0.13.1, repo created 2025-10 | Fast HTTP segmenting (up to 64 connections), rate limits | Young. API binds 0.0.0.0 by default |
| libtorrent-rasterbar | BSD-3 | v2.1.3 (2026-11-23), active | BitTorrent/magnet only | C++/Boost + OpenSSL behind an ObjC++ shim |
| libtransmission | GPL-2/3 | 4.1.5 (2026-12-08) | BitTorrent only, CommonCrypto possible | No stable public library API (unverified) |
| wget2/libwget | GPL-3+/LGPL-3+ | v2.3.0 (2026-09) | Chunked download, Metalink | GnuTLS/OpenSSL/wolfSSL only |
| axel | GPL-2 | Last release 2024-04 | CLI segmenting | Not a candidate |
| **URLSession** | system | — | Range requests, `resumeData`, background sessions, HTTP/2+3, Apple TLS, system proxy | No rate-limit API: throttle ourselves |

## Apps (what we could hand off to or learn from)

| App | Licence | Stack / engine | Best at | Worst at |
|---|---|---|---|---|
| Motrix | MIT | Electron + forked aria2 | Cleanest UI. JSON-RPC protocol paired over native messaging | Electron; years without updates in the past |
| Gopeed | GPL-3.0 | Own Go engine | Widest protocols, JS resolver extensions, REST API | Its extension misses downloads |
| AB Download Manager | Apache-2.0 | Kotlin/Compose, own engine | IDM-style queues, schedules, checksums, HLS | JVM. Unauthenticated localhost port 15151 |
| XDM | GPL-3.0 | Kotlin/JVM, own engine | HLS/DASH detection, quality/audio pick, MP4 mux without ffmpeg | Extensions pulled from stores; contributions frozen |
| Persepolis | GPL-3.0 | Python over aria2 | Simple scheduler | No release since 2025-07 |
| Harbor | GPL-3.0 | Swift, bundles aria2-next + yt-dlp + ffmpeg | Only native mac one | Glue around binaries; young |
| JDownloader 2 | partly closed | Java | Host plugins, link crawling | Licence ambiguous, legal history |

Free Download Manager is proprietary since 5.x. Hitomi Downloader is gone
(DMCA, 2026-03).

**Nothing here is a Swift library.** The only Swift one (Harbor) shells out to
binaries. What is reusable is design and algorithms, not code we can link.

---

## The reference to copy: DuckDuckGo's macOS browser

`github.com/duckduckgo/apple-browsers`, `macOS/DuckDuckGo/FileDownload/`,
Apache-2.0 (compatible with GPL-3). They never leave `WKDownload`:

| Idea | File | What it does |
|---|---|---|
| Resume survives quit | `DownloadResumeData.swift`, `DownloadListStore.swift` | Persists `resumeData`. Before resuming, it rewrites the two keys that hold the partial file's path (`NSURLSessionResumeInfoLocalPath`, `…TempFileName`). Those keys are undocumented, so this can break in a future macOS. |
| Quit with active downloads | `ActiveDownloadsAppTerminationDecider.swift` | Shows an alert. Quitting cancels the download and keeps its `resumeData`. |
| Partial file beside the destination | `WebKitDownloadTask.swift` | An empty placeholder at the final name plus `name.duckload`, both under `NSFilePresenter`. A rename in Finder follows through, and the placeholder is swapped in under `NSFileCoordinator` when the download finishes. |
| Finder + Dock progress | `FileProgressPresenter.swift` | Mirrors the WKDownload progress into a published `Progress` (`fileURL`, `flyToImage`, `fileIcon`). Cancelling from Finder reaches the download. |
| Retry without resume data | `DownloadListCoordinator.swift` | `webView.startDownload(using:)` with the Referer set, so WebKit's cookies still apply. |

All of it is public API. `NSProgress.publish()`, `NSProgressFileURLKey` and
the fly-to keys are in the 26.5 SDK. The placeholder APIs on `WKDownload` are
iOS/visionOS only.

---

## Proposed order of work

Each step is a GitHub issue when started. The estimates are rough.

1. **Resume survives quit and crash.** Persist `resumeData` and the partial
   file in GRDB, add the quit alert, and auto-offer resume on launch. Follow
   Chromium's rule: no strong validator (ETag/Last-Modified) means restart,
   not resume. *About 1 day.*
2. **Finder and Dock progress.** Publish an `NSProgress` on the destination
   file. *Half a day.*
3. **Queue.** A parallel cap (say 3), pause = cancel-keeping-resumeData, and
   errors grouped the way Chromium groups interrupt reasons (file / network /
   server / user). *About 1 day.*
4. **Measure before segmenting.** Add an opt-in URLSession path for
   large GET downloads only, using Chromium's own gates: Range support, a
   strong validator, more than 2 s left, 3 requests. Keep it only if it is
   measurably faster on real downloads. Rate limiting is only possible on
   this path (a token bucket over data tasks). *2–3 days, then a measurement.*
5. **Later, if wanted:** HLS/DASH media grab (XDM's idea, DRM excluded), a
   "download all links of type X" picker, and "Send to…" an external manager
   over a token-protected localhost API (covers torrent without Luna owning
   it).

**Not recommended:** bundling aria2, curl+OpenSSL or Gopeed; BitTorrent/ed2k
in-process; site extractors in the yt-dlp style (legal and maintenance
exposure, see the Hitomi and JDownloader history). If torrent becomes a
must-have, libtorrent-rasterbar (BSD, active) behind a shim is the one to use.

---

## Sources

- aria2: github.com/aria2/aria2 (`COPYING`, `OptionHandlerFactory.cc`), CVE-2026-8367 / Tenable TRA-2026-38, issues #2355, #2402
- curl: github.com/curl/curl `docs/DEPRECATE.md`
- Gopeed: github.com/GopeedLab/gopeed `bind/desktop/main.go`
- Surge: github.com/SurgeDM/Surge · libtorrent: github.com/arvidn/libtorrent · Transmission: github.com/transmission/transmission
- Chromium: `components/download/public/common/download_features.cc`, `components/download/internal/common/parallel_download_utils.cc`, `download_interrupt_reason_values.h`
- Eric Lawrence, "Parallel downloading", textslashplain.com/2024/11/22/parallel-downloading
- DuckDuckGo: github.com/duckduckgo/apple-browsers `macOS/DuckDuckGo/FileDownload/`
- Apps: github.com/agalwood/Motrix, github.com/amir1376/ab-download-manager, github.com/subhra74/xdm, github.com/persepolisdm/persepolis, github.com/thsnkhn/harbor
- SDK: MacOSX26.5 `WKDownload.h`, `WKDownloadDelegate.h`, `NSProgress.h`, `LSQuarantine.h`
