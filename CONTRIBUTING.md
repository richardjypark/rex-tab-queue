# Contributing

Issues and pull requests are welcome. For a bug, please add your system, the output of
`rex version`, and the log (see [Troubleshooting](docs/troubleshooting.md)).

| File | What it does |
| --- | --- |
| `tab-queue.lua` | Listens to Rex, reads the tabs, and renames them |
| `lib/queue.lua` | The numbering rules, which never call Rex |
| `init.lua` | The optional action and key, loaded by Rex's own `init.lua` |
| `install.sh` | Sets up and removes the background service |

The service runs the files in this folder, wherever you cloned it. After changing the
code, run `./install.sh` again to restart it. Do the same if you move the folder.

## Tests

```sh
lua5.1 tests/queue_test.lua   # the numbering rules
tests/install_test.sh         # the installer, with stand-ins for Rex and the system
tests/live_test.sh            # the script and the key, against a temporary Rex server
shellcheck install.sh tests/*.sh
```

The installer and live tests need Python 3. None of them touch your own service, server,
or tabs. GitHub runs all but the live test on every push. Run that one yourself, because
it needs Rex.

## Releases

Add the changes to [CHANGELOG.md](CHANGELOG.md), then tag the commit `vX.Y.Z` and
publish a GitHub release with the same notes.
