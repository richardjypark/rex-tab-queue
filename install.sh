#!/usr/bin/env bash
# Keeps tab-queue.lua running in the background, from this folder: as a systemd
# user service on Linux, or a launchd agent on macOS.
#
#   ./install.sh           start now, and whenever Rex starts
#   ./install.sh remove    stop, and put every tab's own name back
set -euo pipefail

name="rex-tab-queue"
dir=$(cd "$(dirname "$0")" && pwd)
script="$dir/tab-queue.lua"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/$name"
state="$state_dir/state.json"

die() { echo "$name: $*" >&2; exit 1; }

action="${1:-install}"
case "$action" in
  install | remove) ;;
  *) echo "usage: $0 [remove]" >&2; exit 2 ;;
esac
# Removing still has to stop the service when Rex is already gone.
rex=$(command -v rex) || [[ $action == remove ]] ||
  die "can't find the rex command. Install Rex first: https://www.superlogical.com/rex"

# --- Linux -------------------------------------------------------------------

unit="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$name.service"

# Quotes one word of an ExecStart line.
word() { printf '"%s"' "$(printf '%s' "$1" | sed -e 's/[\\"]/\\&/g' -e 's/[%$]/&&/g')"; }

install_linux() {
  systemctl --user is-active --quiet rex.service rex.socket ||
    die "Rex isn't running as a systemd user service. Run 'rex server install', then try again."
  mkdir -p "$(dirname "$unit")"
  cat >"$unit" <<UNIT
# Written by $dir/install.sh
[Unit]
Description=Number the Rex tabs that are waiting for you
Documentation=https://github.com/richardjypark/rex-tab-queue
After=rex.service
PartOf=rex.service

[Service]
ExecStart=$(word "$rex") --autostart=false do $(word "$script") --all $(word "state=$state")
ExecStopPost=-$(word "$rex") --autostart=false do $(word "$script") restore=true $(word "state=$state")
Restart=always
RestartSec=2
SuccessExitStatus=130

[Install]
WantedBy=rex.service
UNIT
  systemctl --user daemon-reload
  systemctl --user enable "$name.service"
  systemctl --user restart "$name.service"
  sleep 1 # long enough for a script that can't start to have failed
  systemctl --user is-active --quiet "$name.service" ||
    die "it didn't start. See: journalctl --user -u $name"
}

stop_linux() {
  [[ -e $unit ]] || return 0
  systemctl --user disable --now "$name.service"
  rm "$unit"
  systemctl --user daemon-reload
}

# --- macOS -------------------------------------------------------------------

label="io.github.richardjypark.$name"
plist="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/$name.log"
domain="gui/$(id -u)"

# launchd can't tie an agent to Rex, so it retries while Rex is closed. Checking
# for Rex first keeps those retries out of the log.
# shellcheck disable=SC2016 # sh expands these, not this script
agent='"$0" --autostart=false whoami >/dev/null 2>&1 || exit 1
exec "$0" --autostart=false do "$1" --all "$2"'

xml() { printf '<string>%s</string>' "$(printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g')"; }

install_macos() {
  "$rex" --autostart=false whoami >/dev/null 2>&1 || die "Rex isn't running. Open Rex, then try again."
  stop_macos
  mkdir -p "$(dirname "$plist")" "$(dirname "$log")"
  cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>$(xml "$label")
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>-c</string>
    $(xml "$agent")
    $(xml "$rex")
    $(xml "$script")
    $(xml "state=$state")
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key>$(xml "$log")
  <key>StandardErrorPath</key>$(xml "$log")
</dict>
</plist>
PLIST
  : >"$log"
  launchctl bootstrap "$domain" "$plist"
  for _ in $(seq 20); do
    grep -q '^listening' "$log" && return
    sleep 0.5
  done
  die "it didn't start. See: $log"
}

stop_macos() {
  [[ -e $plist ]] || return 0
  launchctl bootout "$domain/$label" 2>/dev/null || true
  # bootout returns early, and bootstrap fails until the agent is gone.
  for _ in $(seq 20); do
    launchctl print "$domain/$label" >/dev/null 2>&1 || break
    sleep 0.25
  done
  rm -f "$plist" "$log"
}

# -----------------------------------------------------------------------------

case "$(uname)" in
  Linux) os=linux ;;
  Darwin) os=macos ;;
  *) die "only Linux and macOS have an installer. You can still run: rex do \"$script\" --all" ;;
esac

if [[ $action == install ]]; then
  "install_$os"
  echo "$name is running. Tabs are numbered while two or more are waiting."
else
  "stop_$os"
  # The state holds the tabs' own names, so it goes only once they are back.
  if [[ -z $rex ]] || ! "$rex" --autostart=false "do" "$script" restore=true "state=$state"; then
    die "stopped, but couldn't put the tabs' names back. Start Rex, then run this again."
  fi
  rm -f "$state" "$state.new"
  rmdir "$state_dir" 2>/dev/null || true
  echo "$name is removed. You can delete $dir."
fi
