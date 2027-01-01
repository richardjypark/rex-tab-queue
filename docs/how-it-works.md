# How it works

1. **A program reports its status.** When Claude Code finishes, it prints an invisible
   OSC 7501 sequence that says `state=done`. Rex draws the dot and sends out an event.
2. **The script gives that terminal a ticket.** `tab-queue.lua` listens for events from
   every session. The first time a terminal becomes done, blocked, or failed, it gets
   the next ticket number. It keeps that ticket if its status changes again before you
   look, so it doesn't lose its place.
3. **Tickets become places in the queue.** The script drops the tickets of tabs you have
   seen, sorts the rest, and numbers them 1, 2, 3. A tab with several waiting panes uses
   its earliest ticket.
4. **The script renames the tabs whose number changed.** Rex has no setting for what the
   dot looks like, so the number goes in the tab's name, next to the dot.

Each tab's own name is saved before it is changed, so a crash can't lose it.

It runs in the background because Rex sends events only to
[running scripts](https://www.superlogical.com/rex/docs/automate/lua-events), never to
`init.lua`. While no tab is waiting, it does next to nothing.

## What counts as seen

A tab is seen when you open it, and while it is on your screen: it is the selected tab
of the session your Rex app shows. Every session has a selected tab, and the script
tells which session is on screen from the terminal sizes that the app asks for each time
it shows a tab. When the app is closed or loses its connection, no tab counts as on
screen.

## The key

The action in `init.lua` runs in the Rex server of the machine your app is on, which
may not be the one that has the tabs. So it asks the script, which is connected to the
right server under the label `rex-tab-queue`, for the tab that has waited longest. Then
it tells the app to open that tab.

## What it touches

It makes no network requests of its own, and it doesn't read what is on your screen. It
uses only tab names, terminal titles and sizes, reported statuses, and the list of
connected clients, through the `rex` command.

Outside its own folder it writes:

| What | Linux | macOS |
| --- | --- | --- |
| The service | `~/.config/systemd/user/rex-tab-queue.service` | `~/Library/LaunchAgents/io.github.richardjypark.rex-tab-queue.plist` |
| The log | the systemd journal | `~/Library/Logs/rex-tab-queue.log` |
| The saved names | `~/.local/state/rex-tab-queue/` | `~/.local/state/rex-tab-queue/` |
