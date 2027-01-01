# Changelog

Versions follow [Semantic Versioning](https://semver.org).

## 0.1.0 - 2026-12-31

The first release.

- Numbers the tabs that are waiting for you, in the order they started waiting, across
  all sessions of a Rex server.
- Numbers an agent that finishes in the selected tab of a session you aren't looking at.
- Adds an optional key and command palette action, "Go to First Waiting Tab".
- Installs as a systemd user service on Linux or a launchd agent on macOS, and puts every
  tab's own name back when you remove it.
