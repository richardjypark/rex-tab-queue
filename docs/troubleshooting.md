# Troubleshooting and limits

## No numbers appear

1. Are two or more tabs waiting? A single one gets no number.
2. Is the service running?

   ```sh
   systemctl --user status rex-tab-queue                                  # Linux
   launchctl print gui/$(id -u)/io.github.richardjypark.rex-tab-queue     # macOS
   ```

   Its log is in `journalctl --user -u rex-tab-queue` on Linux, and in
   `~/Library/Logs/rex-tab-queue.log` on macOS.
3. Does your agent report its status? Run this on the server, then let an agent finish.
   It should print a line:

   ```sh
   rex events --all --json | grep program_status_changed
   ```

Tabs that were already waiting when the service started aren't numbered, because there
is no telling whether you have read them.

## The installer says that Rex isn't running as a systemd user service

On Linux, run `rex server install` first. On other systems, or to try the plugin before
you install the service, run it in a terminal until you press Ctrl+C. The second command
then puts the tabs' own names back:

```sh
cd ~/.config/rex/plugins/rex-tab-queue
rex do tab-queue.lua --all
rex do tab-queue.lua restore=true
```

Don't do this while the service is running, because two copies would rename the same
tabs.

## The key does nothing, or fails

- "rex-tab-queue isn't running on this server" means the server of the session you are
  in. Install it on that machine.
- If the action isn't in the command palette, `rex config check` tells what is wrong in
  `init.lua`. Use the one on the machine where the Rex app runs.
- It does nothing when no tab is waiting.

## With other plugins that rename tabs

These two were tested, and their names stay intact:

- [rex-auto-title](https://github.com/ziyics/rex-auto-title) leaves a tab alone while it
  has a number. If its name for the tab would have changed in that time, such as after a
  branch switch, the tab keeps the old name. Clear the tab's name to hand it back.
- [rex-git-tab-status](https://github.com/czekaj/rex-git-tab-status) keeps updating its
  counts next to the number. A tab without a name of its own can keep its title as a
  fixed name afterwards.

Others may behave differently. Please
[open an issue](https://github.com/richardjypark/rex-tab-queue/issues) if you find one
that does.

## Limits

- Numbers are part of the tab's name, so every device connected to the server shows
  them.
- Rex doesn't tell scripts which dots you have cleared. Clearing a dot without opening
  its tab doesn't remove the number, and "Mark as Unread" doesn't bring one back.
- If your app shows two sessions in two windows, only the one where you last opened a tab
  counts as on your screen. An agent that finishes in the other one can get a number,
  which goes away when it works again or when you switch tabs there.
- A tab without a name of its own shows the program's title, fixed, while it has a
  number.
- Each server has its own queue. Install the plugin on other hosts separately.
