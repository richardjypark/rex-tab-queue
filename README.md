# rex-tab-order

Numbers the [Rex](https://www.superlogical.com/rex/docs/) tabs that are waiting
for you, in the order they started waiting:

```
● 1️⃣ api        waiting longest
● 2️⃣ web
  docs
```

Rex's apps draw the notification dot themselves and have no setting for what it
looks like, so the number goes in the tab's name, next to the dot.

- Numbers appear only while two or more tabs are waiting.
- A tab waits when a program in it reports that it is done, blocked, or failed
  ([OSC 7501](https://www.superlogical.com/rex/docs/build/program-status), which
  Claude Code sends).
- Opening a tab removes its number, and the rest move up. So does the program
  going back to work.
- Every session on the server shares one sequence.

## Install

Needs Rex 1.1 running as the systemd user service `rex.service`.

```sh
./install.sh           # start now, and whenever Rex starts
./install.sh remove    # stop, and put every tab's own name back
journalctl --user -u rex-tab-order
```

After changing the code, run `systemctl --user restart rex-tab-order`. The
service runs the files in this folder, so run `./install.sh` again if you move
it. Don't run a second copy by hand while the service is running.

## Limits

- Numbers are part of the tab's name, so every device connected to this server
  shows them.
- Rex doesn't tell scripts which dots you have cleared, so opening a tab counts
  as reading it. "Mark as Unread" doesn't bring a number back.
- The selected tab of each session counts as open, even while you look at a
  different session.
- A tab without a name of its own shows the program's title, fixed, while it has
  a number.
- Only tabs on this server are numbered. Install it on other hosts separately.

## How it works

`tab-order.lua` runs under `rex do --all`. It listens for status and tab events,
reads the current tabs, and renames the ones whose number changed.
`lib/order.lua` holds the numbering rules and never calls Rex.

The original names are saved in `~/.local/state/rex-tab-order/state.json` before
each rename, so a crash can't lose one.

## Tests

```sh
lua5.1 tests/order_test.lua   # the numbering rules
tests/live_test.sh            # the script against a temporary Rex server
```
