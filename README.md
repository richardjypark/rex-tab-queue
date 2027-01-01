# rex-tab-queue

[![Test](https://github.com/richardjypark/rex-tab-queue/actions/workflows/test.yml/badge.svg)](https://github.com/richardjypark/rex-tab-queue/actions/workflows/test.yml)

Numbers the [Rex](https://www.superlogical.com/rex/docs/) tabs that are waiting for
you, in the order they started waiting, so you know which coding agent to answer
first.

<img src="docs/demo.gif" width="800" alt="Three agents finish or ask a question, and their tabs get the numbers 1, 2, and 3 in that order. Pressing a key opens tab 1, and the others move up.">

<sub>Drawn from the tab names of a real run. Your tabs keep the look of your Rex theme.</sub>

- Numbers appear while two or more tabs are waiting, and count across all sessions.
- Opening a tab removes its number, and so does its agent going back to work.
- It works with every program that reports its status through
  [OSC 7501](https://www.superlogical.com/rex/docs/build/program-status), such as
  Claude Code and Codex. [Are we OSC 7501 yet?](https://areweosc7501yet.com) lists
  more.

## Install

You need Rex 1.1 or later, on Linux or macOS. Run this on the machine where the Rex
server runs:

```sh
git clone https://github.com/richardjypark/rex-tab-queue ~/.config/rex/plugins/rex-tab-queue
~/.config/rex/plugins/rex-tab-queue/install.sh
```

This starts a small background service (systemd or launchd). Or paste this into your
coding agent:

```text
Install rex-tab-queue on the machine that runs my Rex server.
Follow https://github.com/richardjypark/rex-tab-queue/blob/main/README.md#install
Then check that its service is running. Ask me before you change my Rex init.lua.
```

> [!NOTE]
> Some parts are tested only with stand-ins so far: the macOS installer without Rex, and
> the key and the check for which session is on your screen without the Rex app. If one
> fails for you, please [open an issue](https://github.com/richardjypark/rex-tab-queue/issues).

### Add a key that opens the first waiting tab

Add this to `~/.config/rex/init.lua` on the machine where the Rex **app** runs, with
any key you like, then run `rex config reload`:

```lua
require("plugins.rex-tab-queue").setup({ key = "cmd+shift+j" })
```

If that isn't the machine with the server, clone the repository there too, without
running `install.sh`. The command palette lists the action as "Go to First Waiting
Tab".

### Update or remove

```sh
cd ~/.config/rex/plugins/rex-tab-queue
git pull && ./install.sh   # update
./install.sh remove        # stop, and put every tab's own name back
```

After removing it, delete the folder and the line in `init.lua`.

## Is this the right plugin?

| If you want | Use |
| --- | --- |
| The order in the tabs you already look at | rex-tab-queue |
| A board of all agents on all hosts, and how long each has waited | [rexboard](https://github.com/vanducng/rexboard) |
| Lights on your Mac's screen, and answering without switching windows | [Rex Lights](https://github.com/rampagege/rex-lights) |

[awesome-rex](https://github.com/beejmaxx/awesome-rex) and the
[Rex plugin marketplace](https://rexpluginmarketplace.com) list many more.

## Learn more

- [Troubleshooting and limits](docs/troubleshooting.md)
- [How it works, and what it touches](docs/how-it-works.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)

This is a community project. It isn't affiliated with or endorsed by Superlogical, who
make Rex. [MIT license](LICENSE).
