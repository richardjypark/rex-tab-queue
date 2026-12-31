#!/usr/bin/env bash
# Runs install.sh as Linux and as macOS, in a temporary home folder, with
# stand-ins for rex, uname, systemctl, and launchctl. Your own service is not
# touched.
#
#   tests/install_test.sh             both systems
#   tests/install_test.sh launchctl   macOS only, with the real launchctl. This
#                                     removes a rex-tab-queue you have installed.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
real=${1:-}
tmp=$(mktemp -d)
label=io.github.richardjypark.rex-tab-queue
# Found before HOME changes, which breaks the python3 of some version managers.
python=$(python3 -c 'import sys; print(sys.executable)')
cleanup() { # stops whatever a failed check left running
  [[ -z $real ]] || launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  [[ ! -e $tmp/agent.pid ]] || kill "$(cat "$tmp/agent.pid")" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

export HOME="$tmp/home 100% & <co>"
unset XDG_CONFIG_HOME XDG_STATE_HOME
clone="$HOME/rex-tab-queue"
state="$HOME/.local/state/rex-tab-queue/state.json"
mkdir -p "$clone" "$tmp/bin"
cp -R "$root/install.sh" "$root/tab-queue.lua" "$root/lib" "$clone"
export PATH="$tmp/bin:$PATH"

# The commands install.sh needs, in a folder that can't also have rex in it.
mkdir "$tmp/tools"
for tool in bash cat dirname env grep id launchctl mkdir rm rmdir sed seq sh sleep; do
  path=$(type -P "$tool") && ln -s "$path" "$tmp/tools/$tool"
done

stub() { cat >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
# Records each call on a line of its own, with every argument in brackets.
stub rex <<STUB
#!/bin/sh
[ -e "$tmp/rex-closed" ] && exit 4
{ printf '[%s]' "\$@"; echo; } >>"$tmp/rex.calls"
case "\$*" in *" --all "*) echo "listening: stand-in"; exec sleep 300 ;; esac
STUB
stub systemctl <<STUB
#!/bin/sh
case "\$*" in *is-active*) [ ! -e "$tmp/rex-closed" ] ;; esac
STUB
[[ -n $real ]] || stub launchctl <<STUB
#!$python
import os, plistlib, signal, subprocess, sys
pid, cmd = "$tmp/agent.pid", sys.argv[1]
if cmd == "bootstrap":
    agent = plistlib.load(open(sys.argv[3], "rb"))
    log = open(agent["StandardOutPath"], "ab")
    child = subprocess.Popen(agent["ProgramArguments"], stdout=log, stderr=log)
    open(pid, "w").write(str(child.pid))
elif not os.path.exists(pid):
    sys.exit(113)
elif cmd == "bootout":
    os.kill(int(open(pid).read()), signal.SIGTERM)
    os.remove(pid)
STUB

fail() { echo "FAIL  $system: $*"; cat "$tmp/out"; exit 1; }
run() { # run WANTED_STATUS [ARGUMENT]
  local want=$1 got=0; shift
  "$clone/install.sh" "$@" >"$tmp/out" 2>&1 || got=$?
  [[ $got == "$want" ]] || fail "install.sh $* exited with $got, not $want"
}
called() { grep -qxF -- "$1" "$tmp/rex.calls" || fail "rex wasn't called with $1"; }
ok() { echo "ok    $system: $*"; }

check() { # check SYSTEM SERVICE_FILE
  system=$1; local service=$2
  stub uname <<<"#!/bin/sh
echo $system"
  : >"$tmp/rex.calls"

  run 2 nonsense
  ok "an unknown argument is refused"

  touch "$tmp/rex-closed"; run 1; rm "$tmp/rex-closed"
  [[ ! -e $service ]] || fail "it left a service behind"
  ok "installing while Rex is closed changes nothing"

  run 0; run 0
  [[ -e $service ]] || fail "there is no service file"
  if [[ $system == Darwin ]]; then
    called "[--autostart=false][do][$clone/tab-queue.lua][--all][state=$state]"
  else
    grep -qF "\"${clone//%/%%}/tab-queue.lua\" --all \"state=${state//%/%%}\"" "$service" ||
      fail "ExecStart is wrong: $(cat "$service")"
  fi
  ok "installing twice works, from a folder with unusual characters"

  mkdir -p "$(dirname "$state")"; echo '{}' >"$state"
  touch "$tmp/rex-closed"; run 1 remove; rm "$tmp/rex-closed"
  [[ ! -e $service ]] || fail "the service is still there"
  [[ -e $state ]] || fail "it deleted names it couldn't put back"
  ok "removing while Rex is closed stops the service and keeps the saved names"

  run 0 remove
  called "[--autostart=false][do][$clone/tab-queue.lua][restore=true][state=$state]"
  [[ ! -e $(dirname "$state") ]] || fail "the saved names are still there"
  ok "removing again puts the names back and deletes the saved copy"

  run 0
  mv "$tmp/bin/rex" "$tmp/rex"
  PATH="$tmp/bin:$tmp/tools" run 1 remove
  mv "$tmp/rex" "$tmp/bin/rex"
  [[ ! -e $service ]] || fail "the service is still there"
  ok "removing stops the service even after Rex is uninstalled"
  run 0 remove
}

[[ -n $real ]] || check Linux "$HOME/.config/systemd/user/rex-tab-queue.service"
check Darwin "$HOME/Library/LaunchAgents/$label.plist"
echo "all installer tests passed"
