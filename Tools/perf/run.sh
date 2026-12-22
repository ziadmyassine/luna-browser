#!/bin/sh
#
# Tools/perf/run.sh — the §19.1 measurement pass.
#
#   ./Tools/perf/run.sh            everything
#   ./Tools/perf/run.sh tabs       the 40-tab memory budget only
#   ./Tools/perf/run.sh launch     cold launch + idle cost only
#   ./Tools/perf/run.sh page       what Luna's stack adds to a page load
#   ./Tools/perf/run.sh blocking   §17.1's fetch-convert-compile, against a heartbeat
#   ./Tools/perf/run.sh ui         the command bar and sidebar budgets only
#   ./Tools/perf/run.sh soak       extensions + live pages for 10 min: does anything grow?
#                                  (SOAK_FROM, SOAK_PAGES, SOAK_MINUTES, SOAK_SHOWN; see run_soak)
#
# Every run appends its summary lines to docs/PERF.md with the date and the
# machine, which is the whole point: one number is a reading, two are a trend
# (§19.5).
#
# Notes on what this can and cannot do:
#  · "Cold launch" here is a warm-file-cache launch. Emptying the page cache
#    needs `purge`, which needs root, so the number is the best case for disk
#    and the honest case for everything else.
#  · The launch scenario never touches your real session. `CFFIXED_USER_HOME`
#    moves Luna's whole Application Support directory into a scratch home for
#    the duration, so the seeded 40-tab database lives there and the real one is
#    not moved, copied or opened. It used to `mv` the real directory aside and
#    put it back, which is a data-loss window for every second the script runs —
#    and it cannot run at all while you have Luna open.
#
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PERF="$ROOT/Tools/perf"
APP="$ROOT/DerivedData/Build/Products/Debug/Luna.app/Contents/MacOS/Luna"
PERFHOME=$(mktemp -d -t luna-perf-home)
SUPPORT="$PERFHOME/Library/Application Support/dev.novapps.luna"
LOG=$(mktemp -t luna-perf)
WHAT=${1:-all}

cd "$PERF"
swift build -c release >/dev/null 2>&1 && BIN="$PERF/.build/release/LunaPerf" || {
    swift build >/dev/null
    BIN="$PERF/.build/debug/LunaPerf"
}
echo "harness: $BIN"

run_tabs() {
    echo "== §19.1 memory: 40 tabs, 3 Spaces, 6 live (budget 3.5 GB) =="
    "$BIN" tabs 40 3 6 2>/dev/null | tee -a "$LOG"
}

run_launch() {
    [ -x "$APP" ] || { echo "no build at $APP — run 'make build' first"; return 0; }
    echo "== §19.1 cold launch (budget 800 ms), with a seeded 40-tab session =="
    # The seeded session lives in a scratch home. Luna's real one is never
    # opened, and the instances launched here cannot collide with a Luna you
    # already have running.
    "$BIN" seed "$SUPPORT/luna.sqlite" 3 40
    CFFIXED_USER_HOME="$PERFHOME" "$BIN" launch "$APP" 5 2>/dev/null | tee -a "$LOG"
    rm -rf "$PERFHOME"
    return 0
}

run_page() {
    echo "== what Luna's own stack adds to a page load =="
    "$BIN" page 15 2>/dev/null | tee -a "$LOG"
}

run_blocking() {
    echo "== §17.1 the once-a-day filter-list refresh, and what it costs the main thread =="
    # Forced, because the point is to time the compile. It fetches ~1.8 MB and
    # compiles ~187,000 rules into this tool's own rule store, never Luna's.
    "$BIN" blocking 2>/dev/null | tee -a "$LOG"
}

run_ui() {
    echo "== §19.1 command bar (budget 100 ms), a keystroke in it (§9.7) and sidebar frame cost (budget 8.33 ms) =="
    cd "$ROOT"
    # The opt-in is a marker file: `xcodebuild test` does not hand its
    # environment to a hosted unit test's host app, so an env var never arrives
    # and the tests skip themselves in silence. See BudgetTests.
    : > /tmp/luna-perf-ui.txt
    touch /tmp/luna-perf-enabled
    xcodebuild -project Luna.xcodeproj -scheme Luna -configuration Debug \
        -derivedDataPath ./DerivedData test -only-testing:LunaTests/BudgetTests \
        >/dev/null 2>&1 || echo "  (a budget assertion failed — see the numbers below)"
    rm -f /tmp/luna-perf-enabled
    tee -a "$LOG" < /tmp/luna-perf-ui.txt
}

# Extensions and live pages for minutes, every process sampled every 30 s;
# any process growing faster than 20 MB/min fails it. It copies the extensions
# and database of SOAK_FROM (default: your installed Luna's, read only) into a
# scratch home, and the copy is all it opens.
#
# It is an app, not this script's child, because that is what keeps it off the
# screen and out of your profile: an ad-hoc signed LSUIElement bundle with a
# bundle ID of its own, opened in the background with CFFIXED_USER_HOME.
# cfprefsd does not honour CFFIXED_USER_HOME, so the bundle ID is also what
# keeps its defaults apart from Luna's, and that domain is deleted afterwards.
run_soak() {
    FROM=${SOAK_FROM:-"$HOME/Library/Application Support/dev.novapps.luna"}
    PAGES=${SOAK_PAGES:-6}
    MINUTES=${SOAK_MINUTES:-10}
    ID="dev.novapps.luna.perf.soak.$$"
    WORK=$(mktemp -d -t luna-perf-soak)
    SOAKSUPPORT="$WORK/home/Library/Application Support/dev.novapps.luna"
    BUNDLE="$WORK/LunaPerfSoak.app"
    LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    echo "== soak: extensions from $FROM, $PAGES live pages, $MINUTES min =="

    mkdir -p "$SOAKSUPPORT" "$BUNDLE/Contents/MacOS"
    [ -d "$FROM/Extensions" ] && cp -R "$FROM/Extensions" "$SOAKSUPPORT/"
    # The database and its WAL, copied rather than opened: a reader still
    # writes the -shm, and the live one belongs to the running Luna.
    for file in luna.sqlite luna.sqlite-wal luna.sqlite-shm; do
        [ -f "$FROM/$file" ] && cp "$FROM/$file" "$SOAKSUPPORT/"
    done
    defaults export "${SOAK_DEFAULTS:-dev.novapps.luna}" "$SOAKSUPPORT/defaults.plist" 2>/dev/null || true

    cp "$BIN" "$BUNDLE/Contents/MacOS/LunaPerf"
    cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>LunaPerf</string>
<key>CFBundleName</key><string>LunaPerf Soak</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
PLIST
    codesign -s - --force "$BUNDLE" 2>/dev/null

    cleanup_soak() {
        pkill -f "$BUNDLE/Contents/MacOS/LunaPerf" 2>/dev/null || true
        defaults delete "$ID" 2>/dev/null || true
        "$LSREGISTER" -u "$BUNDLE" 2>/dev/null || true
        # Anything WebKit or Foundation put under the real home despite the
        # scratch one is keyed by the bundle ID, so it is this run's alone.
        rm -rf "$HOME/Library/WebKit/$ID" "$HOME/Library/Caches/$ID" "$HOME/Library/HTTPStorages/$ID" \
            "$HOME/Library/Preferences/$ID.plist" "$HOME/Library/Saved Application State/$ID.savedState"
        rm -rf "$WORK"
    }
    trap cleanup_soak EXIT INT TERM

    open -g -n -j --env CFFIXED_USER_HOME="$WORK/home" --stdout "$WORK/soak.log" --stderr "$WORK/soak.err" \
        "$BUNDLE" --args soak "$SOAKSUPPORT" "$PAGES" "$MINUTES" 30 ${SOAK_SHOWN:-all}
    # `open` returns at once; the run is over when the app is.
    sleep 5
    while pgrep -f "$BUNDLE/Contents/MacOS/LunaPerf" >/dev/null; do sleep 10; done
    grep -v "^SOAKSAMPLE" "$WORK/soak.log" | tee -a "$LOG"
    [ -n "$SOAK_SAMPLES" ] && grep "^SOAKSAMPLE" "$WORK/soak.log" > "$SOAK_SAMPLES"
    cleanup_soak
    trap - EXIT INT TERM
}

case "$WHAT" in
    tabs) run_tabs ;;
    launch) run_launch ;;
    page) run_page ;;
    blocking) run_blocking ;;
    ui) run_ui ;;
    soak) run_soak ;;
    *) run_tabs; run_launch; run_page; run_blocking; run_ui ;;
esac

rm -rf "$PERFHOME"

{
    echo ""
    echo "### $(date '+%Y-%m-%d %H:%M') — $(sysctl -n machdep.cpu.brand_string), \
$(( $(sysctl -n hw.memsize) / 1073741824 )) GB, macOS $(sw_vers -productVersion)"
    echo ""
    echo '```'
    grep -E "^(LAUNCH|INTERACTIVE|PHASES|IDLE|TABS|HIBERNATED|PAGE|BLOCKING|PERF|SOAK) |^\|" "$LOG" \
        || echo "(no summary lines — see the run output)"
    echo '```'
} >> "$ROOT/docs/PERF.md"

echo ""
echo "appended to docs/PERF.md"
