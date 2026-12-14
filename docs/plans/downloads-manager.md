# Downloads manager — five-step plan

Implements `docs/research/DOWNLOADS.md`'s approved order under D17 (`WKDownload`
stays the engine). Every step obeys CLAUDE.md: tokens only, new buttons in
`Tests/Design/ButtonFeedbackTests.swift`, news as a `PageToast` static, motion
≤ 0.35 s and instant under Reduce Motion, `make gen` after adding files, `make
lint` clean. No private SPI (D10). DuckDuckGo's code (Apache-2.0) is read for
ideas; we write our own code and credit it in comments where an idea is theirs.
APIs below were checked against the MacOSX26.5 SDK headers.

**Bug found while planning:** `DownloadManager.retry` resumes through
`session.activeTabID` — the active Space's web view. Spaces own separate cookie
jars (`BrowserSession.dataStore(forSpace:)`), so retrying a download from
another Space sends the wrong Space's cookies. Fixed in step 1.

## Step 1 — Resume survives quit and crash (~1.5 days)

- **Store.** BrowserKit `Store/Schema+Downloads.swift` (migration `v19`) and
  `Store/BrowserStore+Downloads.swift`. `DownloadRecord` (`Codable`,
  `Sendable`): id, spaceID (FK `spaces`, `ON DELETE CASCADE`), url, pageURL,
  method, referer, requestedName, destinationPath, partialPath, state, reason,
  resumeData BLOB, bytesReceived, totalBytes, etag, lastModified, startedAt.
  Excluded from sync triggers (`Schema+Sync`): local paths mean nothing on
  another Mac. Private sessions never write a record.
- **`DownloadResumeData`** rewrites `NSURLSessionResumeInfoLocalPath` and
  `NSURLSessionResumeInfoTempFileName` (undocumented; a decode failure falls back
  to restart).
- **`ResumePolicy.decide(response:) -> .resume | .restart`**: no strong
  validator (ETag not `W/`, or Last-Modified) → restart, as Chromium.
- **Partial file.** WebKit writes to `name.ext.lunadownload`; on finish it moves
  to the unique final name under `NSFileCoordinator`, then quarantine is written.
  Nothing truncated ever sits under the real name.
- **Quit.** `flush()` cancels every live download with `WKDownload.cancel(_:)`
  (WKDownload.h:63), persists the resumeData, then replies to
  `applicationShouldTerminate`; time-boxed at 2 s. The existing quit sheet
  caption says Luna picks them up next time. No new alert.
- **Launch.** Rows reload per Space as `.paused`; one
  `PageToast.downloadsPaused(count, resume:)` with Resume. Resume goes through
  `resumeDownload(fromResumeData:)` / `startDownload(using:)` (WKWebView.h:529/522)
  on a web view whose store is `dataStore(forSpace: item.spaceID)` — an
  off-screen one if that Space has no live tab.
- **Crash.** No resumeData exists (WebKit only makes it on cancel): row survives
  as interrupted, Retry restarts. Step 4 replaces this with a Range append.
- **Tests first:** `StoreMigrationTests.testV19CreatesDownloadsAndCascadesOnSpaceDelete`;
  `DownloadResumeDataTests.testRewritesLocalPathAndTempName`, `testCorruptDataThrows`;
  `ResumePolicyTests.testWeakETagRestarts`, `testNoValidatorRestarts`,
  `testLastModifiedResumes`; `DownloadPersistenceTests.testPrivateItemsAreNeverWritten`;
  `testQuitCancelsLiveDownloadsKeepingResumeData` (local `NWListener` server,
  pattern in `ErrorPageReloadTests`, slow 20 MB body with ETag);
  `testResumeAfterRelaunchSendsRangeFromBytesOnDisk`;
  `testRetryUsesTheItemsSpaceStore`.
- **Risks:** resume keys changing in a future macOS; quit gets longer; WebKit
  refusing a rewritten LocalPath (the Range test catches it).

## Step 2 — Finder and Dock progress (~0.5 day)

- New `FileProgressPublisher.swift`. NSProgress.h: `publish()`/`unpublish()`
  (218/222), `NSProgressFileURLKey`, `kind = .file`, `fileOperationKind =
  .downloading`, file icon, fly-to image + original rect, `cancellationHandler`
  (hop to MainActor before touching `WKDownload`). `fileURL` is the
  `.lunadownload` partial.
- If the in-app flight and the Dock fly-to together look doubled, drop the
  fly-to image.
- **Tests first:** `FileProgressPublisherTests.testPublishedProgressIsVisibleToASubscriber`
  (`Progress.addSubscriber(forFileURL:)`), `testCancellingTheSubscribersProxyCancelsTheDownload`,
  `testFinishedOrFailedUnpublishes`. One manual Finder check noted in the PR.

## Step 3 — Queue, pause, error groups (~1 day)

- New `DownloadQueue.swift`, `DownloadInterruptReason.swift`. States `.queued`,
  `.paused`, `.failed(DownloadInterruptReason)`.
- Cap 3: a 4th download gets its destination, then is cancelled keeping
  resumeData and becomes `.queued`; resumed when a slot frees. A download with
  no strong validator cannot be parked and runs over the cap (soft cap).
- Pause = cancel keeping resumeData; Resume = step 1's path. A row whose server
  rejects Range says "will restart" before the user pauses.
- `DownloadInterruptReason`: `.file`, `.network`, `.server(status)`, `.user`,
  `.crash`, mapped from `NSURLErrorDomain`, Cocoa/POSIX (ENOSPC, EACCES) and the
  status code. One short status line each, written with `my-copy`.
- Trailing `RowGlyphView` gains pause/resume; `ButtonFeedbackTests` gains the
  pause configuration; `my-design` audit on the list.
- **Tests first:** `DownloadQueueTests.testFourthDownloadIsQueuedWithResumeData`,
  `testFinishingOnePromotesTheOldestQueued`, `testUnresumableDownloadRunsOverTheCap`,
  `testPauseThenResumeContinuesFromTheSameByte`; `DownloadInterruptReasonTests`
  (error table, `testHTTP403IsServer`).

## Step 4 — Opt-in segmented path + speed limit (2–3 days + measurement)

- New `Segmented/SegmentGate.swift`, `SegmentedDownload.swift`,
  `TokenBucket.swift`, `Tests/Downloads/Bench/DownloadBenchTests.swift`.
- Gate (pure): setting on, GET, http(s), not private, `Accept-Ranges: bytes`,
  strong validator, Content-Length ≥ 5 MB, > 2 s estimated left. 3 requests,
  slices ≥ 1 MB.
- Flow: `decideDestinationUsing` returns nil, 3 `URLSessionDataTask`s with
  `Range` + `If-Range`, cookies from the Space's store (`getAllCookies`, via
  BrowserKit's `WKWebsiteDataStore+Cookies.swift`), same UA and Referer. Any 200
  or 4xx falls back to `webView.startDownload(using:)`. Step 1's crash append
  reuses this with one slice.
- Speed limit: `TokenBucket` via `suspend()`/`resume()`; only on this path.
- Bench: `LUNA_BENCH=1` only; 5 real URLs × 5 alternating runs, single vs
  segmented, median/p90 MB/s, SHA-256 verified; results appended to
  `docs/research/DOWNLOADS.md`. Setting stays off and hidden until medians win.
- **Tests first:** `SegmentGateTests` (each gate fails alone),
  `SegmentedDownloadTests.testThreeSlicesReassembleByteIdentical`,
  `testA200ToARangeFallsBackToWebKit`, `testCookiesComeFromTheItemsSpace`,
  `TokenBucketTests.testThroughputStaysWithin10PercentOfTheLimit`.

## Step 5 — later items

- **(a) HLS grab — 1-day spike first; DASH cut** (AVFoundation has no DASH).
  `AVAssetDownloadURLSession` (macOS 10.15+), `assetDownloadTaskWithConfiguration:`
  (12+), `AVURLAssetHTTPCookiesKey`/`UserAgentKey`; `.movpkg` → `.mp4` via
  `AVAssetExportSession` passthrough — whether that works on macOS 26 is what
  the spike tests. Detection: isolated-world script over
  `performance.getEntriesByType('resource')`. Refuse any playlist with
  `EXT-X-KEY` other than `METHOD=NONE`. 3–4 days if the spike passes.
  **Spike result (2026-12-14, macOS 26.5.2):** `AVAssetDownloadURLSession` is
  out — it needs a background session, its segment requests go out from
  nsurlsessiond as `AppleCoreMedia` with no cookie, and the `.movpkg` it writes
  fails passthrough export (-11838). Exporting a remote m3u8 fails the same way.
  What works: our own URLSession fetches the playlist, variant (by `BANDWIDTH`),
  init and media segments with the Space's cookies and UA; segments are
  concatenated into one fMP4 or `.ts` (audio rendition separately); an
  `AVMutableComposition` passthrough `export(to:as: .mp4)` produces a valid mp4
  (measured: 634.6 s Mux stream, 19.8 MB, 9.1 s export). `EXT-X-KEY` detection by
  string check works.
- **(b) "Download all links of type X"** (~1.5 days, after step 3):
  isolated-world link harvest, started via `startDownload(using:)` with Referer;
  picker is a pop-out built from the Downloads list, not a toast.
  `LinkHarvestTests.testFiltersByExtensionAndDeduplicates`.
- **(c) "Send to…" aria2 JSON-RPC only** (~1 day): covers Motrix and aria2c;
  needs `--rpc-secret`, 127.0.0.1 only, cookies as a `header` option. AB
  Download Manager dropped (unauthenticated port); Gopeed deferred.
  **Built (2026-12-14):** the link menu's Send Link to Motrix / aria2, behind
  a Settings toggle (off by default). `aria2.addUri` with `"token:<secret>"`
  first and Cookie, User-Agent and Referer in `header` (a custom header
  replaces aria2's built-in one of the same name, `src/HttpRequest.cc`).
  Ports: aria2 6800 (manual), Motrix 16800 (`engine-settings.ts`; Motrix
  seeds a random secret at first launch, shown in Settings › Advanced).
  Redirects (fixed 2026-12-14): aria2 sends `header` after a redirect to
  another host too, so Luna walks the chain first (HEAD, or a one-byte GET
  where HEAD is refused, each hop with its own cookies, UA and Referer) and
  hands aria2 the final URL with only that URL's cookies; a chain that ends
  outside http(s) or runs past 20 hops is refused. aria2 has no per-download
  option to stop following redirects: the limit is the constant
  `Request::MAX_REDIRECT = 20` (src/Request.h), with no `max-redirect` in
  src/prefs.cc or the manual. Still open: a server that answers Luna directly
  but redirects aria2 elsewhere gets the final host's cookies forwarded. Not
  offered in private windows.

## Order

1 → 2 → 3 → 4 is the critical path (2 needs 1's partial file, 3 needs 1's
resume path, 4 extends 1's crash path). 5a and 5c touch nothing beyond one
`begin` hook and can run beside step 4; 5b waits for step 3.
