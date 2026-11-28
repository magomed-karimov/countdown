#!/usr/bin/env bash
# End-to-end smoke tests against the real Countdown.app bundle.
#
# Each case launches a separate instance with a throwaway in-memory store seeded
# with fixture events (--in-memory --seed-base64), then reads the menu-bar item's
# title through the Accessibility API: the same text VoiceOver reads.
# Your real data and any running copy of Countdown are not touched.
#
# Needs: Xcode, and Accessibility permission for the terminal running this
# (System Settings › Privacy & Security › Accessibility).
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "${SKIP_BUILD:-0}" == 1 ]] || scripts/build-app.sh >/dev/null
APP="${COUNTDOWN_BUILD_DIR:-$HOME/Library/Caches/countdown-build}/Countdown.app"
BIN="$APP/Contents/MacOS/Countdown"
PASS=0; FAIL=0

fixture() { # $1 = python list of (title, offset_seconds, pinned, mode)
  python3 -I -c "
import json, uuid, datetime as dt, sys
now = dt.datetime.now(dt.timezone.utc)
iso = lambda d: d.strftime('%Y-%m-%dT%H:%M:%S.000Z')
events = [dict(id=str(uuid.uuid4()).upper(), title=t, emoji='🧪', targetDate=iso(now + dt.timedelta(seconds=o)),
               timeZoneID='UTC', isPinned=p, mode=m, createdAt=iso(now - dt.timedelta(days=1)),
               updatedAt=iso(now)) for (t, o, p, m) in $1]
print(json.dumps(dict(version=1, exportedAt=iso(now), events=events)))
" | base64 | tr -d '\n'
}

launch() { # $1 = base64 fixture; prints pid of the new instance
  open -n -g "$APP" --args --in-memory --seed-base64 "$1"
  for _ in $(seq 1 20); do
    local p; p=$(pgrep -n -f "$BIN" || true)
    if [[ -n "$p" && "$p" != "${LAST_PID:-}" ]]; then LAST_PID=$p; echo "$p"; return; fi
    sleep 0.25
  done
  echo "launch failed" >&2; exit 1
}

menu_bar_title() { # $1 = pid; the status item's title, which is what VoiceOver reads
  sleep 2
  kill -0 "$1" 2>/dev/null || { echo "<exited>"; return; }
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $1) to get title of menu bar item 1 of menu bar 2" 2>/dev/null || echo "<no status item>"
}

check() { # name, fixture, expected menu-bar title (exact)
  local pid got; pid=$(launch "$2"); got=$(menu_bar_title "$pid")
  if [[ "$got" == "$3" ]]; then echo "PASS  $1  →  \"$got\""; PASS=$((PASS+1))
  else echo "FAIL  $1  →  got \"$got\", expected \"$3\""; FAIL=$((FAIL+1)); fi
  stop "$pid"
}

stop() { # $1 = pid; waits on that pid only
  kill "$1" 2>/dev/null || true
  for _ in $(seq 1 20); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.25; done
}

START=$(date "+%Y-%m-%d %H:%M:%S")

# E1: menu-bar only app (no Dock icon).
pid=$(launch "$(fixture "[]")")
sleep 2
info=$(lsappinfo info "$(lsappinfo find pid=$pid)" 2>/dev/null || true)
type=$(echo "$info" | grep -o 'type="[A-Za-z]*"' | head -1)
if [[ "$info" == *in.berns.countdown* && "$type" == 'type="UIElement"' ]]; then echo "PASS  E1 no Dock icon ($type)"; PASS=$((PASS+1))
else echo "FAIL  E1 no Dock icon  →  $type"; FAIL=$((FAIL+1)); fi
stop "$pid"

# E2-E4: the app renders each kind of data and keeps its status item.
# Offsets are whole units minus 30s, so rounding up to the minute gives a clean label.
check "E2 empty state shows the icon" "$(fixture "[]")" "Countdown"
check "E2 nearest upcoming wins" "$(fixture "[('E2E Far', 30*86400, False, 'countdown'), ('E2E Near', 2*3600-30, False, 'countdown')]")" "🧪 2h"
check "E3 pinned overrides nearest" "$(fixture "[('E2E Soon', 3600, False, 'countdown'), ('E2E Pinned', 10*86400-30, True, 'countdown')]")" "🧪 10d"
check "E4 days-since event" "$(fixture "[('E2E Anniversary', -40*86400, False, 'daysSince')]")" "🧪 40d"
check "E4 past event" "$(fixture "[('E2E Done', -3*86400, False, 'countdown')]")" "🧪 3d ago"
check "E4 under an hour" "$(fixture "[('E2E Soon', 42*60-30, False, 'countdown')]")" "🧪 42m"
check "E4 many events" "$(fixture "[('E2E %d' % i, i*3600-30, False, 'countdown') for i in range(1, 200)]")" "🧪 1h"

# E6: the mini progress bar is drawn beside upcoming countdowns (not days-since).
item_width() { # $1 = fixture; width of the menu-bar item
  local pid w; pid=$(launch "$1"); sleep 2
  w=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
  stop "$pid"; echo "$w"
}
with_bar=$(item_width "$(fixture "[('E2E Bar', 10*86400-30, False, 'countdown')]")")
without_bar=$(item_width "$(fixture "[('E2E NoBar', -40*86400, False, 'daysSince')]")")
diff=$(( with_bar - without_bar ))
if (( diff >= 18 && diff <= 30 )); then echo "PASS  E6 menu-bar progress bar drawn (+${diff}pt)"; PASS=$((PASS+1))
else echo "FAIL  E6 menu-bar progress bar  →  width with=$with_bar without=$without_bar"; FAIL=$((FAIL+1)); fi

# E5: no crashes or faults from any instance during the run.
faults=$(/usr/bin/log show --start "$START" --style compact --predicate 'process == "Countdown" AND messageType == fault' 2>/dev/null | grep -c "Countdown\[" || true)
crashes=$(find ~/Library/Logs/DiagnosticReports -name "Countdown*" -newermt "$START" 2>/dev/null | wc -l | tr -d ' ')
if [[ "$faults" == 0 && "$crashes" == 0 ]]; then echo "PASS  E5 no faults or crash reports"; PASS=$((PASS+1))
else echo "FAIL  E5 faults=$faults crashes=$crashes"; FAIL=$((FAIL+1)); fi

echo "E2E: $PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
