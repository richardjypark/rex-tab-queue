#!/usr/bin/env bash
# Usage: ./install.sh [remove]
# Runs tab-queue.lua as a systemd user service that starts and stops with Rex.
set -euo pipefail
name=rex-tab-queue.service
dir=$(cd "$(dirname "$0")" && pwd)
units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

case "${1:-install}" in
  install)
    systemctl --user cat rex.service >/dev/null
    mkdir -p "$units"
    unit=$(<"$dir/$name.in")
    printf '%s\n' "${unit//@DIR@/$dir}" >"$units/$name"
    systemctl --user daemon-reload
    systemctl --user enable "$name"
    systemctl --user restart "$name"
    ;;
  remove)
    systemctl --user disable --now "$name"
    rm "$units/$name"
    systemctl --user daemon-reload
    ;;
  *) echo "usage: $0 [remove]" >&2; exit 2 ;;
esac
