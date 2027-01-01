#!/usr/bin/env bash
# Runs tab-queue.lua against its own temporary Rex server. Your server and tabs
# are not touched.
set -euo pipefail
unset REX_BLOCK REX_SERVER REX_CONFIG
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
sock="$tmp/s.sock"
server_pid=""
script_pid=""
app_pid=""
rx() { rex -S "unix://$sock" --autostart=false "$@"; }

start_server() {
  rex server run --listen "unix://$sock" --state-dir "$tmp/server" --config "$tmp/init.lua" \
    >>"$tmp/server.log" 2>&1 &
  server_pid=$!
  for _ in $(seq 100); do rx whoami >/dev/null 2>&1 && return; sleep 0.1; done
  echo "the test server didn't start"; cat "$tmp/server.log"; exit 1
}
start_script() {
  : >"$tmp/script.log"
  # Not through rx: $! would be a subshell, and killing it leaves rex running.
  rex -S "unix://$sock" --autostart=false "do" "$root/tab-queue.lua" --all \
    "state=$tmp/state.json" >"$tmp/script.log" 2>&1 &
  script_pid=$!
  for _ in $(seq 100); do grep -q listening "$tmp/script.log" && return; sleep 0.05; done
  echo "the script didn't start"; cat "$tmp/script.log"; exit 1
}
start_app() { # start_app SESSION: a stand-in for the Rex app, showing SESSION
  : >"$tmp/app.log"
  rex -S "unix://$sock" --autostart=false "do" "$root/tests/app.lua" --all "show=$1" \
    >"$tmp/app.log" 2>&1 &
  app_pid=$!
  for _ in $(seq 100); do grep -q listening "$tmp/app.log" && return; sleep 0.05; done
  echo "the stand-in app didn't start"; cat "$tmp/app.log"; exit 1
}
jump() { rx -C test-app "do" tab_queue_next >/dev/null; }
shown() { tail -n 1 "$tmp/app.log"; }
stop() { kill "$1" 2>/dev/null || true; wait "$1" 2>/dev/null || true; }
cleanup() {
  [[ -n $app_pid ]] && stop "$app_pid"
  [[ -n $script_pid ]] && stop "$script_pid"
  [[ -n $server_pid ]] && stop "$server_pid"
  rm -rf "$tmp"
}
trap cleanup EXIT

labels() {
  for s in "$@"; do rx session inspect "$s" --json; done |
    python3 -c '
import json, sys
text, at, out, dec = sys.stdin.read(), 0, [], json.JSONDecoder()
while text[at:].strip():
    at += len(text[at:]) - len(text[at:].lstrip())
    view, at = dec.raw_decode(text, at)
    out += [w["label"] for w in view["windows"]]
print("|".join(out))'
}
expect() { # expect WHAT WANT [SESSION...]
  local what=$1 want=$2 got; shift 2
  for _ in $(seq 60); do
    got=$(labels "${@:-one}")
    [[ $got == "$want" ]] && { echo "ok    $what"; return; }
    sleep 0.05
  done
  printf 'FAIL  %s\n      got  %s\n      want %s\n' "$what" "$got" "$want"
  cat "$tmp/script.log"; exit 1
}
tab() { # tab SESSION [NAME]: prints the new block's ID
  rx window new -s "$1" ${2:+"$2"} --focus=false --json -- sh |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["block_ids"][0])'
}
block() { # block SESSION TAB: prints the ID of the tab's first block
  rx api call session.view -s "$1" | python3 -c '
import json, sys
print(json.load(sys.stdin)["windows"][int(sys.argv[1]) - 1]["layers"][0]["blocks"][0]["block_id"])' "$2"
}
status() { # status BLOCK STATE: reports STATE and waits until Rex has it
  rx send -b "$1" --submit "printf '\\033]7501;state=$2:app=test\\033\\\\'" >/dev/null
  for _ in $(seq 100); do
    rx "do" -b "$1" com.superlogical.terminal.program_status --json |
      grep -q "\"state\": \"$2\"" && return
    sleep 0.05
  done
  echo "FAIL  block $1 never reported $2"; exit 1
}
open_tab() { rx window focus -s one "$1" >/dev/null; }

mkdir "$tmp/plugins"; ln -s "$root" "$tmp/plugins/rex-tab-queue"
echo 'require("plugins.rex-tab-queue").setup({ key = "cmd+shift+j" })' >"$tmp/init.lua"
start_server
rx new one --json >/dev/null
rx window rename -s one 1 home >/dev/null
a=$(tab one a); b=$(tab one b); c=$(tab one)
c_name=$(labels one | cut -d'|' -f4)
status "$c" "done"
start_script

expect "a status from before the start isn't numbered" "home|a|b|$c_name"
status "$b" "done"; sleep 0.3
expect "one waiting tab isn't numbered" "home|a|b|$c_name"
status "$a" blocked
expect "two waiting tabs are numbered by arrival" "home|2️⃣ a|1️⃣ b|$c_name"
rx send -b "$c" --submit "printf '\\033]2;my title\\007'" >/dev/null
status "$c" working; status "$c" error
expect "an unnamed tab shows its title" "home|2️⃣ a|1️⃣ b|3️⃣ my title"
rx window rename -s one 2 renamed >/dev/null
expect "a rename keeps the number" "home|2️⃣ renamed|1️⃣ b|3️⃣ my title"

kill -9 "$script_pid"; wait "$script_pid" 2>/dev/null || true
start_script
open_tab 3
expect "numbers survive a crash, and opening a tab moves the rest up" \
  "home|1️⃣ renamed|b|2️⃣ my title"

rx new two --json >/dev/null
rx window rename -s two 1 base >/dev/null
d=$(tab two d); status "$d" "done"
expect "numbers count across sessions" "home|1️⃣ renamed|b|2️⃣ my title|base|3️⃣ d" one two

stop "$server_pid"
for _ in $(seq 100); do kill -0 "$script_pid" 2>/dev/null || break; sleep 0.1; done
if kill -0 "$script_pid" 2>/dev/null; then
  echo "FAIL  the script exits when the server stops, so that systemd can restart it"; exit 1
fi
echo "ok    the script exits when the server stops"
start_server; start_script
expect "after a server restart, names left with a number are put back" \
  "home|renamed|b|$c_name|base|d" one two

status "$a" "done"; status "$d" "done"
expect "new notifications are numbered again" "home|1️⃣ renamed|b|$c_name|base|2️⃣ d" one two

# From here on an app is connected, and shows one session at a time.
start_app one
status "$a" working; status "$d" working
expect "nothing waits" "home|renamed|b|$c_name|base|d" one two
two=$(block two 1)
rx window focus -s two 1 >/dev/null
status "$two" "done"; status "$a" "done"
expect "the selected tab of a session you aren't looking at is numbered" \
  "home|2️⃣ renamed|b|$c_name|1️⃣ base|d" one two
home=$(block one 1)
rx window focus -s one 1 >/dev/null
status "$home" "done"
expect "the tab you are looking at isn't" \
  "home|2️⃣ renamed|b|$c_name|1️⃣ base|d" one two
jump
expect "the jump action opens the tab that waited longest, in its session" \
  "home|renamed|b|$c_name|base|d" one two
[[ $(shown) == "showing two: base" ]] || { echo "FAIL  the app is $(shown)"; exit 1; }
status "$home" working; status "$home" "done"; status "$d" "done"
expect "the session you left is numbered too" \
  "2️⃣ home|1️⃣ renamed|b|$c_name|base|3️⃣ d" one two
jump
[[ $(shown) == "showing one: renamed" ]] || { echo "FAIL  the app is $(shown)"; exit 1; }
expect "jumping again opens the next one" "1️⃣ home|renamed|b|$c_name|base|2️⃣ d" one two
stop "$app_pid"; app_pid=""
status "$a" working; status "$a" "done"
expect "no tab counts as looked at once the app is gone" \
  "1️⃣ home|3️⃣ renamed|b|$c_name|base|2️⃣ d" one two

stop "$script_pid"; script_pid=""
if jump 2>"$tmp/jump.log"; then echo "FAIL  jumping without the script should fail"; exit 1; fi
grep -q "isn't running" "$tmp/jump.log" || { echo "FAIL  $(cat "$tmp/jump.log")"; exit 1; }
echo "ok    jumping says so when the script isn't running"
rx "do" "$root/tab-queue.lua" restore=true "state=$tmp/state.json"
expect "restore puts every name back" "home|renamed|b|$c_name|base|d" one two
echo "all live tests passed"
