#!/usr/bin/env bash
# End-to-end smoke tests against the real Countdown.app bundle.
#
# Each case launches a separate instance with a throwaway in-memory store seeded
# with fixture events (--in-memory --seed-base64) and checks, through the
# Accessibility API, that it stays up with its menu-bar status item.
# Your real data and any running copy of Countdown are not touched.
#
# Needs: Xcode, and Accessibility permission for the terminal running this
# (System Settings › Privacy & Security › Accessibility).
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "${SKIP_BUILD:-0}" == 1 ]] || scripts/build-app.sh >/dev/null
APP="$PWD/build/Countdown.app"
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

alive_with_status_item() { # $1 = pid
  sleep 2
  kill -0 "$1" 2>/dev/null || { echo "exited"; return; }
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $1) to get role description of menu bar item 1 of menu bar 2" 2>/dev/null || echo "no status item"
}

check() { # name, fixture
  local pid got; pid=$(launch "$2"); got=$(alive_with_status_item "$pid")
  if [[ "$got" == "status menu" ]]; then echo "PASS  $1"; PASS=$((PASS+1))
  else echo "FAIL  $1  →  $got"; FAIL=$((FAIL+1)); fi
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
check "E2 empty state" "$(fixture "[]")"
check "E2 nearest upcoming + far" "$(fixture "[('E2E Far', 30*86400, False, 'countdown'), ('E2E Near', 2*3600, False, 'countdown')]")"
check "E3 pinned event" "$(fixture "[('E2E Soon', 3600, False, 'countdown'), ('E2E Pinned', 10*86400, True, 'countdown')]")"
check "E4 days-since event" "$(fixture "[('E2E Anniversary', -40*86400, False, 'daysSince')]")"
check "E4 past and today events" "$(fixture "[('E2E Done', -3*86400, False, 'countdown'), ('E2E Now', -600, False, 'countdown')]")"
check "E4 many events" "$(fixture "[('E2E %d' % i, i*3600, False, 'countdown') for i in range(-50, 150)]")"

# E5: no crashes or faults from any instance during the run.
faults=$(/usr/bin/log show --start "$START" --style compact --predicate 'process == "Countdown" AND messageType == fault' 2>/dev/null | grep -c "Countdown\[" || true)
crashes=$(find ~/Library/Logs/DiagnosticReports -name "Countdown*" -newermt "$START" 2>/dev/null | wc -l | tr -d ' ')
if [[ "$faults" == 0 && "$crashes" == 0 ]]; then echo "PASS  E5 no faults or crash reports"; PASS=$((PASS+1))
else echo "FAIL  E5 faults=$faults crashes=$crashes"; FAIL=$((FAIL+1)); fi

echo "E2E: $PASS passed, $FAIL failed"
[[ $FAIL == 0 ]]
