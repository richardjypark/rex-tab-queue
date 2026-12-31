# rex-tab-queue

A plugin for [Rex](https://www.superlogical.com/rex/docs/), the terminal
multiplexer. It numbers the tabs that are waiting for you, in the order they
started waiting:

```
● 1️⃣ api        waiting longest
● 2️⃣ web
  docs
```

When several coding agents finish or get stuck while you are elsewhere, Rex puts
the same dot on each of their tabs. The numbers tell you which one to open first.

- Numbers appear only while two or more tabs are waiting.
- A tab waits when a program in it reports that it is done, blocked, or failed.
- Opening a tab removes its number, and the rest move up. So does the program
  going back to work.
- Every session on the server shares one queue.

It works with any program that reports its status to the terminal through
[OSC 7501](https://www.superlogical.com/rex/docs/build/program-status), such as
Claude Code and Codex. [Are we OSC 7501 yet?](https://areweosc7501yet.com) lists
the others.

## Install

You need Rex 1.1 or later. Run this on the machine where the Rex server runs:

```sh
git clone https://github.com/richardjypark/rex-tab-queue ~/.config/rex/plugins/rex-tab-queue
~/.config/rex/plugins/rex-tab-queue/install.sh
```

There is nothing to add to `init.lua`. The installer sets up a small background
service that starts with Rex:

| System | Runs as | Log |
| --- | --- | --- |
| Linux | systemd user service `rex-tab-queue` | `journalctl --user -u rex-tab-queue` |
| macOS | launchd agent `io.github.richardjypark.rex-tab-queue` | `~/Library/Logs/rex-tab-queue.log` |

On Linux, Rex itself has to run as a systemd user service, which
`rex server install` sets up.

> [!NOTE]
> The macOS installer is new. It is tested on a real Mac, but only with a stand-in
> for Rex. If it fails for you, please
> [open an issue](https://github.com/richardjypark/rex-tab-queue/issues) with the
> log.

On any other system, or to try it before you install the service, run it in a
terminal until you press Ctrl+C. The second command then puts the tabs' own names
back:

```sh
cd ~/.config/rex/plugins/rex-tab-queue
rex do tab-queue.lua --all
rex do tab-queue.lua restore=true
```

Don't do this while the service is running, because two copies would rename the
same tabs.

### Update

```sh
cd ~/.config/rex/plugins/rex-tab-queue && git pull && ./install.sh
```

### Remove

This stops the service and puts every tab's own name back:

```sh
~/.config/rex/plugins/rex-tab-queue/install.sh remove
rm -rf ~/.config/rex/plugins/rex-tab-queue
```

## How it works

1. **A program reports its status.** When Claude Code finishes, it prints an
   invisible OSC 7501 sequence that says `state=done`. Rex draws the dot and
   sends out an event.
2. **The script gives that terminal a ticket.** `tab-queue.lua` listens for
   events from every session. The first time a terminal becomes done, blocked, or
   failed, it gets the next ticket number. It keeps that ticket if its status
   changes again before you look, so it doesn't lose its place.
3. **Tickets become places in the queue.** The script drops the tickets of tabs
   you have opened, sorts the rest, and numbers them 1, 2, 3. A tab with several
   waiting panes uses its earliest ticket.
4. **The script renames the tabs whose number changed.** Rex has no setting for
   what the dot looks like, so the number goes in the tab's name, next to the dot.

Each tab's own name is saved before it is changed, so a crash can't lose it.

It runs in the background because Rex sends events only to
[running scripts](https://www.superlogical.com/rex/docs/automate/lua-events), never
to `init.lua`. Between events it does nothing.

| File | What it does |
| --- | --- |
| `tab-queue.lua` | Listens to Rex, reads the tabs, and renames them |
| `lib/queue.lua` | The numbering rules, which never call Rex |
| `install.sh` | Sets up and removes the background service |

### What it touches

It makes no network requests of its own, and it doesn't read what is on your
screen. It uses only tab names, terminal titles, and reported statuses, through
the `rex` command. Outside its own folder it writes the service file, the log on
macOS, and the saved names in `~/.local/state/rex-tab-queue/`.

## Limits

- Numbers are part of the tab's name, so every device connected to this server
  shows them.
- Rex doesn't tell scripts which dots you have cleared, so opening a tab counts
  as reading it. "Mark as Unread" doesn't bring a number back.
- The selected tab of each session counts as open, even while you look at a
  different session.
- A tab without a name of its own shows the program's title, fixed, while it has
  a number.
- Tabs that were already waiting when the script started aren't numbered.
- Only tabs on this server are numbered. Install it on other hosts separately.
- It hasn't been tested alongside other plugins that rename tabs. Two of them
  could keep rewriting each other's names.

## Development

The service runs the files in this folder, wherever you cloned it. After changing
the code, run `./install.sh` again to restart it. Do the same if you move the
folder.

```sh
lua5.1 tests/queue_test.lua   # the numbering rules
tests/install_test.sh         # the installer, with stand-ins for Rex and the system
tests/live_test.sh            # the script against a temporary Rex server
```

The last two need Python 3. None of them touch your own service, server, or tabs.
GitHub runs the first two on every push. Run the live test yourself, because it
needs Rex.

## More for Rex

- [Rex plugin marketplace](https://rexpluginmarketplace.com) and the
  [registry](https://github.com/bedirhangull/rex-plugin-registry) behind it
- [awesome-rex](https://github.com/beejmaxx/awesome-rex), a list of tools, plugins,
  and integrations
- [Rex documentation](https://www.superlogical.com/rex/docs/)

This is a community project. It isn't affiliated with or endorsed by
Superlogical, who make Rex.

## License

[MIT](LICENSE)
