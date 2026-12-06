# Rex Config

[Rex](https://www.superlogical.com/rex/) configuration for this repo. `init.lua` is the
single source of truth; link it to Rex's default config path.

[中文文档](README_zh.md)

## Install

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
mkdir -p "$config_dir"
ln -sfn <repo>/rex/init.lua "$config_dir/init.lua"
```

Check and reload after editing:

```sh
REX_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua" rex config check
rex config reload
```

If the running app keeps the old keymap, run **Reload Config** from the command palette
(`Cmd+Shift+P`) or restart Rex.

## Upgrade

The server may be a package-managed install or a tarball at `/usr/local/bin/rex`.
The Mac app's **Update Server** only updates its local bundled server, not a remote
host. See [Upgrading the server](upgrade.md) for channel, backup, and restart steps.

From a machine with this Nushell config loaded, install, upgrade, or restart a
remote server over SSH:

```nu
rex server-upgrade <ssh-host> --dry-run      # auto-detect package or tarball
rex server-upgrade <ssh-host>                # stable channel + restart
rex server-upgrade <ssh-host> --method package
rex server-upgrade <ssh-host> --method tarball
rex server-upgrade <ssh-host> --no-restart   # upgrade only
rex server-restart <ssh-host>                # restart without upgrading
```

`--method auto` (the default) uses the package when one is detected and falls
back to the tarball. Package mode runs the official install script without
`--tarball` and restarts the user systemd units; tarball mode uses
`/usr/local/bin/rex`. Do not mix both on one host: remove `/usr/local/bin/rex` and
`rex-open` after switching to a package.

The helper uses SSH, not the Rex client connection. It can install Rex on a host
that does not have it yet, and it works when the remote server is down; the Mac
app's Add Remote Host still requires a running server. The upgrade command
archives `~/.local/state/rex/servers` by default. Restarting stops every program
in every session; Rex resumes programs that have a resume record or rule. Use
`--yes` for non-interactive runs. Run these commands from a regular terminal
outside the target server, not from a Rex pane on that server. They do not use the
Mac app's **Update Server**.

## Configuration

`init.lua` only adds bindings that are not Rex defaults:

```lua
rex.bind("ctrl+cmd+=", "pane.balance")
```

- `Ctrl+Cmd+=`: equalize split sizes. `pane.balance` has no Rex default; this matches
  Ghostty's upstream default. This repo's `ghostty/config` also binds `equalize_splits` to
  `Cmd+Shift+E`; Ghostty keybindings are additive, so both work.
- `Cmd+K` stays Rex's session picker (not bound to clear).
- Prompt jumping uses Rex defaults: `Cmd+Up` / `Cmd+Down`. `Shift+Cmd+Up/Down` remains
  split up/down.

## Keyboard cheat sheet

### Panes

| Shortcut | Action |
|---|---|
| `Cmd+D` | Split right |
| `Shift+Cmd+Up` | Split up |
| `Shift+Cmd+D`, `Shift+Cmd+Down` | Split down |
| `Shift+Cmd+Left/Right` | Split left/right |
| `Cmd+Enter` | Split best fit |
| `Shift+Cmd+Enter` | Zoom pane |
| `Alt+Cmd+Enter` | Float pane |
| `Alt+Cmd+M` | Minimize floating pane |
| `Alt+Shift+Cmd+Enter` | Minimize all floating panes |
| `Alt+Shift+Cmd+Arrows` | Move pane |
| `Cmd+W` | Close pane, then tab, then window |
| `Ctrl+Cmd+=` | Balance splits (this repo) |

### Tabs, sessions, windows

| Shortcut | Action |
|---|---|
| `Cmd+T` | New tab |
| `Alt+Cmd+W` | Close tab |
| `Cmd+1` … `Cmd+9` | Go to tab N |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Next / previous tab |
| `Shift+Cmd+]` / `Shift+Cmd+[` | Next / previous tab |
| `Alt+Cmd+[` / `Alt+Cmd+]` | Navigate back / forward through pane and tab history |
| `Cmd+N` | New window |
| `Shift+Cmd+W` | Close window |
| `Ctrl+Cmd+F` | Toggle full screen |
| `Shift+Cmd+N` | New session |
| `Cmd+K` | Session picker |
| `Cmd+R` | Refresh sessions |
| `Alt+Shift+Cmd+N` | New session on a chosen host |

`Navigate Back` (`client.navigate.back`) returns to the pane you were in before, in any
tab or session; repeat to keep going back. `Navigate Forward` (`client.navigate.forward`)
undoes it. Rex preview.34 replaced the old "Go to Recent" commands (`Cmd+'`) with these,
so the current version has no one-key toggle between the two most recent tabs. Use
`Cmd+P` (Go to Anything) when you must see the destination before jumping.

### Scrollback, find, copy

| Shortcut | Action |
|---|---|
| `Cmd+Up` / `Cmd+Down` | Previous / next shell prompt |
| `Shift+Cmd+C` | Enter copy mode |
| `/` | Search in copy mode |
| `y` | Yank selection and leave copy mode |
| `Esc` / `q` | Leave copy mode |
| `Cmd+F` | Open find |
| `Cmd+G` / `Shift+Cmd+G` | Next / previous match (find bar only) |
| `Cmd+Y` | Quick Look |

Copy mode is vi-like, not full Vim: `y` copies the current selection, so select first.
`Shift+V` then `y` is the `yy` equivalent; `Shift+D` is `y$`.

| Key | Action |
|---|---|
| `v` / `Shift+V` / `Ctrl+V` | Character / line / block selection |
| `Shift+D` | Yank from the cursor to the end of the line, without selecting |
| `/pattern` then `Enter` | Move the cursor to a match; this does not select |
| `y` / `Enter` | Yank the selection and leave copy mode |

Yank writes to the client's system clipboard. Rex has no default paste shortcut; use
**Paste into Pane** from the command palette, or bind `cmd+v` to `pane.paste`.

### App

| Shortcut | Action |
|---|---|
| `Shift+Cmd+P` | Command palette |
| `Cmd+P` | Go to Anything |
| `Shift+Cmd+G` | Go to Directory |
| `Ctrl+Cmd+I` | Insert Path… |
| `Cmd+,` | Settings |
| `Cmd+/` | Toggle sidebar |
| `Cmd+.` | Toggle activity |
| `Cmd+=` / `Cmd+-` / `Cmd+0` | Font bigger / smaller / reset |

`Insert Path` (`Ctrl+Cmd+I`) starts from the focused pane's current directory and lists
files; to insert a directory path, type it directly. `Go to Directory` (`Shift+Cmd+G`)
opens a folder in a new tab instead of inserting its path.

Global show/hide is an app-level shortcut: `Cmd+Shift+P` → **Change Shortcut…** →
**Toggle Visibility**. It is not configured in `init.lua`, because `rex.bind` only runs
while Rex is focused.

### Hosts

`Switch Host` (`client.host.switch`) has **no default shortcut**. Bind one if you switch
between local and remote hosts often:

```lua
rex.bind("ctrl+cmd+h", "client.host.switch")
```

`Alt+Shift+Cmd+N` creates a session on a chosen host. `Cmd+K` switches sessions, not
hosts.

### Optional custom bindings (not enabled)

```lua
rex.bind("ctrl+cmd+r", "client.config.reload")
rex.bind("cmd+a", "pane.select_all")
```

## Restart history

A Rex server restart restores session layouts and working directories. It does
not replay terminal scrollback. Rex 1.0+ resumes programs that have a resume
record or rule; other programs return as a shell. Use the scripts in this
directory to save and replay history (they need `bash` and `jq`):

```sh
rex/history-capture.sh [SESSION]         # before the restart
rex/history-replay.sh <dir> [SESSION]    # after the restart
```

`history-capture.sh` writes a timestamped directory under
`${XDG_STATE_HOME:-~/.local/state}/rex/history`:

- `.txt` and `.html` snapshots for every block;
- a `.vt` stream for blocks on the primary screen (plain shells and normal
  command output), which restores full scrollback and colors when replayed;
- no `.vt` for alternate-screen programs (vim, htop, Claude Code), because
  replaying their escape sequences would corrupt the new pane.

`history-replay.sh` creates one background tab per captured block and `cat`s
the capture into it. TUI blocks replay their text snapshot; use `.html` or
`claude --resume` for the full context. Running programs are not restarted.

## Files between devices

**Client → server**

- Drag a file from Finder onto a Rex pane. Rex uploads it to the server and types
  its path at the cursor.
- Or use **Insert File…** / **Insert Photo…** from the command palette
  (`Shift+Cmd+P`). They have no default shortcuts.
- Uploads land in the server's temporary uploads directory and are cleaned up;
  move the file out if you want to keep it.

**Server → client**

- Quick Look (`Cmd+Y`) previews the file or URL under the pointer. If it can fetch
  a remote path, use Quick Look's share button to save it. Remote-path support
  depends on the Rex app and server versions.
- The current app has no generic **Download** action. For reliable or bulk
  transfers, use `scp` / `rsync`:

```sh
scp devcloud:/path/to/file ~/Downloads/
rsync -avP devcloud:/path/to/dir/ ~/Downloads/dir/
```

- For a phone or browser, serve the directory and tunnel it:

```sh
python3 -m http.server 8000   # on the server
rex forward open 8000         # on the client
```

## Settings backup (macOS)

`init.lua` travels with this repo. GUI settings do not: Rex stores them in a binary
plist at `~/Library/Preferences/com.superlogical.rex.plist` (domain
`com.superlogical.rex`).

Back up on the old Mac (outside the repo):

```sh
defaults export com.superlogical.rex ~/rex-settings.plist
```

Restore on a new Mac after quitting Rex:

```sh
defaults import com.superlogical.rex ~/rex-settings.plist
# relaunch Rex; if old values persist, run:
killall cfprefsd
```

Inspect the settings as text:

```sh
defaults read com.superlogical.rex
plutil -p ~/Library/Preferences/com.superlogical.rex.plist
```

Do **not** commit the full plist to a public repository. It can contain Tailscale, SSH
agent, remote-host, or account data. Keep it private, or extract only the appearance
keys with `defaults write`. If you do not want to move the plist, reapply the values
from the table below.

## Ghostty look in Rex Settings

Rex does not read the Ghostty config. Appearance lives in Settings:

| Ghostty | Rex Settings |
|---|---|
| `theme` | Themes > Light Mode / Dark Mode; Interface > Appearance > Color scheme |
| `font-family`, `font-size` | Terminal > Typography |
| fallback fonts, ligatures, smoothing | Terminal > Advanced Font Settings |
| `adjust-cell-height` | Terminal > Typography > Line height |
| `window-padding-x/y` | Interface > Padding |
| `background-opacity`, `background-blur` | Interface > Appearance > Use glass for panes |
| `window-colorspace = display-p3` | Terminal > Colors > Use Display P3 color space |
| `minimum-contrast` | Terminal > Colors > Improve text contrast |
| `macos-option-as-alt` | Terminal > Keyboard > Option key |
| `cursor-style`, `cursor-style-blink` | Terminal > Cursor |
| `copy-on-select` | Terminal > Selection > Copy on selection |
| `command` | Terminal > Shell > Startup command |
| `notify-on-command-finish` | Notifications > Program Activity (needs OSC 7501) |
| `unfocused-split-opacity` | Interface > Active Pane > Fade inactive panes |
| `equalize_splits` | `Ctrl+Cmd+=` in `init.lua` |

Not available in Rex:

- numeric background opacity, `background-opacity-cells`, `alpha-blending`
- `macos-titlebar-style`, `macos-window-shadow`, `resize-overlay-position`
- `window-padding-balance`, `middle-click-action`, `clipboard-trim-trailing-spaces`
- `mouse-hide-while-typing`, `confirm-close-surface`
- `window-save-state`, `window-inherit-working-directory`, `window-inherit-font-size`

Notifications use the OSC 7501 program status protocol. Enable
**Settings > Integrations > Coding Agents** for Claude Code integration.
