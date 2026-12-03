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

launch() { # $1 = base64 fixture, $2 = optional menu-bar style; prints pid of the new instance
  if [[ -n "${2:-}" ]]; then open -n -g "$APP" --args --in-memory --seed-base64 "$1" --menubar-style "$2"
  else open -n -g "$APP" --args --in-memory --seed-base64 "$1"; fi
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
  if [[ "${MENUBAR_AX:-1}" == 0 ]]; then echo "SKIP  $1"; SKIP=$((SKIP+1)); return; fi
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
SKIP=0

# macOS 27.2+ no longer exposes third-party menu-bar items to the Accessibility
# API. Probe once; if they're hidden, menu-bar checks are reported as SKIPPED
# (never as passed).
probe_pid() { open -n -g "$APP" --args --in-memory; sleep 2; pgrep -n -f "$BIN" || true; }
pp=$(probe_pid)
if [[ -z "$pp" ]]; then
  echo "FAIL  probe: the app did not launch"; exit 1
fi
if osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pp) to get title of menu bar item 1 of menu bar 2" >/dev/null 2>&1; then
  MENUBAR_AX=1
elif osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pp) to get name of menu bar item 1 of menu bar 1" >/dev/null 2>&1; then
  # Accessibility works (the app's own menus are readable) but the status item isn't exposed.
  MENUBAR_AX=0
  echo "NOTE  menu-bar items are not exposed to Accessibility on this macOS ($(sw_vers -productVersion)); menu-bar checks will be SKIPPED"
else
  echo "FAIL  Accessibility access is not available to this terminal (System Settings › Privacy & Security › Accessibility)"
  kill "$pp" 2>/dev/null || true; exit 1
fi
kill "$pp" 2>/dev/null || true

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
check "E2 upcoming shown, stale past left out" "$(fixture "[('E2E Old', -30*86400, False, 'countdown'), ('E2E Near', 2*3600-30, False, 'countdown')]")" "E2E Near 2h"
check "E3 pinned overrides nearest" "$(fixture "[('E2E Soon', 3600, False, 'countdown'), ('E2E Pinned', 10*86400-30, True, 'countdown')]")" "E2E Pinned 10d"
check "E4 days-since event" "$(fixture "[('E2E Anniversary', -40*86400, False, 'daysSince')]")" "E2E Anniversary 40d"
check "E4 past event" "$(fixture "[('E2E Done', -3*86400, False, 'countdown')]")" "E2E Done 3d ago"
check "E4 under an hour" "$(fixture "[('E2E Soon', 42*60-30, False, 'countdown')]")" "E2E Soon 42m"
check_prefix() { # name, fixture, expected title prefix
  if [[ "${MENUBAR_AX:-1}" == 0 ]]; then echo "SKIP  $1"; SKIP=$((SKIP+1)); return; fi
  local pid got; pid=$(launch "$2"); got=$(menu_bar_title "$pid")
  if [[ "$got" == "$3"* ]]; then echo "PASS  $1  →  \"$got\""; PASS=$((PASS+1))
  else echo "FAIL  $1  →  got \"$got\", expected to start with \"$3\""; FAIL=$((FAIL+1)); fi
  stop "$pid"
}
check_prefix "E4 many events (rotating)" "$(fixture "[('E2E %d' % i, i*3600-30, False, 'countdown') for i in range(1, 200)]")" "E2E "

if [[ "${MENUBAR_AX:-1}" == 0 ]]; then
  for n in "E6 colored pill drawn" "E7 menu bar rotates" "E7 width stays put while rotating" "E7c minimal style keeps width while rotating"; do
    echo "SKIP  $n"; SKIP=$((SKIP+1))
  done
else
# E6: the default colored pill is drawn (title + countdown), not just text.
item_width() { # $1 = fixture; width of the menu-bar item
  local pid w; pid=$(launch "$1"); sleep 2
  w=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
  stop "$pid"; echo "$w"
}
pill=$(item_width "$(fixture "[('Anna recital', 4*3600+30*60-30, False, 'countdown')]")")
icon=$(item_width "$(fixture "[]")")
if (( pill >= 90 && pill <= 200 && icon < 50 )); then echo "PASS  E6 colored pill drawn (${pill}pt wide; icon ${icon}pt)"; PASS=$((PASS+1))
else echo "FAIL  E6 pill width=$pill icon=$icon"; FAIL=$((FAIL+1)); fi

# E7: with several events, the menu bar takes turns (default every 10 s).
pid=$(launch "$(fixture "[('Rot A', 1*86400-30, False, 'countdown'), ('Rot Bee longer title', 2*86400-30, False, 'countdown'), ('Rot C', 3*86400-30, False, 'countdown')]")")
first=$(menu_bar_title "$pid")
w1=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
sleep 11
second=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get title of menu bar item 1 of menu bar 2" 2>/dev/null || echo "?")
w2=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
stop "$pid"
if [[ "$first" == Rot* && "$second" == Rot* && "$first" != "$second" ]]; then echo "PASS  E7 menu bar rotates  →  \"$first\" then \"$second\""; PASS=$((PASS+1))
else echo "FAIL  E7 menu bar rotates  →  \"$first\" then \"$second\""; FAIL=$((FAIL+1)); fi
if [[ "$w1" == "$w2" && "$w1" -gt 0 ]]; then echo "PASS  E7 width stays put while rotating (${w1}pt)"; PASS=$((PASS+1))
else echo "FAIL  E7 width changed while rotating ($w1 → $w2)"; FAIL=$((FAIL+1)); fi

# E7c: the minimal style also keeps its width while rotating.
pid=$(launch "$(fixture "[('Short', 30*60-30, False, 'countdown'), ('Long', 3*86400+5*3600-30, False, 'countdown')]")" minimal)
sleep 2
t1=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get title of menu bar item 1 of menu bar 2" 2>/dev/null || echo "?")
w1=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
sleep 10
t2=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get title of menu bar item 1 of menu bar 2" 2>/dev/null || echo "?")
w2=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get item 1 of (get size of menu bar item 1 of menu bar 2)" 2>/dev/null || echo 0)
stop "$pid"
if [[ "$t1" != "$t2" && "$w1" == "$w2" && "$w1" -gt 0 ]]; then echo "PASS  E7c minimal style keeps width while rotating  →  \"$t1\" ${w1}pt / \"$t2\" ${w2}pt"; PASS=$((PASS+1))
else echo "FAIL  E7c minimal style  →  \"$t1\" ${w1}pt / \"$t2\" ${w2}pt"; FAIL=$((FAIL+1)); fi

fi

# E5: no crashes or faults from any instance during the run.
faults=$(/usr/bin/log show --start "$START" --style compact --predicate 'process == "Countdown" AND messageType == fault' 2>/dev/null | grep -c "Countdown\[" || true)
crashes=$(find ~/Library/Logs/DiagnosticReports -name "Countdown*" -newermt "$START" 2>/dev/null | wc -l | tr -d ' ')
if [[ "$faults" == 0 && "$crashes" == 0 ]]; then echo "PASS  E5 no faults or crash reports"; PASS=$((PASS+1))
else echo "FAIL  E5 faults=$faults crashes=$crashes"; FAIL=$((FAIL+1)); fi

echo "E2E: $PASS passed, $FAIL failed, $SKIP skipped"
(( SKIP > 0 )) && echo "WARNING: $SKIP checks were skipped; they did not run, so they are not covered."
[[ $FAIL == 0 ]]
