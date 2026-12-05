# Homebrew Cross-Platform Sync

Keep the same set of **explicitly installed** Homebrew packages across macOS and
Linux. The Brewfile is the single source of truth; Homebrew resolves dependencies
and they are never recorded or pruned. Versions are not pinned.

[中文文档](README_zh.md)

## How it works

`brew sync` runs five steps:

1. Snapshot `brew list --installed-on-request` (and `brew list --cask` on macOS)
   before any mutating `brew` command.
2. Pull the Brewfile branch with `git pull --rebase`.
3. Append packages installed since the last sync to the matching Brewfile
   (shared or platform-specific) and commit/push. Only explicit packages are
   recorded; dependencies are not.
4. `brew bundle install` (install + upgrade), then uninstall only packages that
   were in the previous Brewfile and were explicitly removed.
5. `brew cleanup` old versions/caches, then save the local baseline.

Local state lives in `$XDG_STATE_HOME/brew-sync` (default
`~/.local/state/brew-sync`). It is not a repository file.

Never used: `brew bundle cleanup` (deletes the complement of the Brewfile),
dependency recording, version pinning, or automatic deletion based on a package
being absent.

## Source layout

The Brewfiles live on a dedicated `brew-state` branch, checked out in a separate
worktree:

```sh
git fetch origin brew-state
git worktree add ~/.local/share/brew-sync/repo brew-state
```

First machine, if the branch does not exist yet:

```sh
mkdir -p ~/.local/share/brew-sync
git worktree add --orphan -b brew-state ~/.local/share/brew-sync/repo
cp brew/Brewfile brew/Brewfile.macos brew/Brewfile.linux ~/.local/share/brew-sync/repo/
git -C ~/.local/share/brew-sync/repo add .
git -C ~/.local/share/brew-sync/repo commit -m 'init brew-state'
git -C ~/.local/share/brew-sync/repo push -u origin brew-state
```

`brew/sync.nu` creates that worktree from `origin/brew-state` when it is
missing during a real sync or timer install. `brew plan` stays read-only and
reports the missing worktree. Set `BREW_SYNC_REPO` only to use a different path.

The main checkout keeps these Brewfiles only as bootstrap seeds. After the
worktree is initialized, edit the worktree; the copies under `brew/` on `main`
are not used by `brew sync` and must not be edited.

## Platform files

| File | Contents | Loaded on |
|------|----------|-----------|
| `Brewfile` | Shared formulae + conditional include | macOS & Linux |
| `Brewfile.macos` | macOS-only formulae + casks | macOS |
| `Brewfile.linux` | Linux-only formulae | Linux |

`Brewfile` is evaluated as Ruby and includes only the current platform's file.
Casks are macOS-only; Linuxbrew ignores `Brewfile.macos` entirely.

When `brew sync` records a new formula, it reads `brew info --json=v2` and
checks the formula's OS requirements. A formula that requires `macos` or `linux`
goes to that platform file; a formula without an OS requirement goes to the
shared `Brewfile`. New casks always go to `Brewfile.macos`.

## Manual-only entries

Create `Brewfile.ignore` next to the `Brewfile` for packages managed by hand. It
uses the same entry syntax as a Brewfile:

```ruby
# Manual-only packages: never install, upgrade, prune, or record them.
cask "wireshark-app"
# brew "some-tool"
```

Ignored entries are excluded from automatic recording, `brew bundle install`,
prune, and `record-uninstall`. The entry may stay in a Brewfile; the bundle
command receives `HOMEBREW_BUNDLE_BREW_SKIP` / `HOMEBREW_BUNDLE_CASK_SKIP` for
ignored names. An ignored package is never removed just because it is absent
from a Brewfile or listed in the ignore file.

The ignore file is shared on the `brew-state` branch, not a per-machine file.
Commit and push it when you change it. Upgrade ignored packages manually.

## Commands

```nu
brew sync                   # apply the Brewfile
brew plan                   # read-only plan (brew sync --dry-run)
brew sync --install-timer   # install/update the user timer and exit
brew sync --uninstall-timer # remove the user timer and exit
brew uninstall PKG          # uninstall + remove the Brewfile entry + commit/push
```

Run `help brew sync`, `help brew plan`, and `help brew record-uninstall` for
flags, defaults, and examples. Those help pages are generated from the Nushell
doc comments in `nushell/scripts/brew.nu` and `brew/sync.nu`.

- `brew install X` is recorded automatically at the next `brew sync`.
- `brew uninstall X`, `brew remove X`, and `brew rm X` are intercepted inside
  Nushell: the real uninstall runs first, then the declaration is removed and
  pushed. Other `brew` subcommands stay external. Use `^brew uninstall X` to
  bypass recording.
- Deletions propagate because other machines see the entry disappear from the
  Brewfile and prune only that explicitly managed entry.

Temporary packages: no special mechanism. If a package should be installed but
not recorded, use Homebrew's native `brew install --as-dependency X`; it is not
`installed_on_request`, so `brew sync` ignores it.

## Casks

Casks are managed on macOS only, in `Brewfile.macos`. New casks are recorded by
the same snapshot/baseline logic. Cask installs may prompt for sudo or GUI
interaction. A failed cask makes `brew bundle install` exit nonzero, so the sync
stops before prune and state save; the next run retries. `mas` is not managed.

## Timers

Both timers run `brew/sync.nu sync`; no manual sync is needed.

Install or remove the user timer on either OS with:

```nu
brew sync --install-timer
brew sync --install-timer --timer-interval 6hr
brew sync --uninstall-timer
```

Without `--timer-interval`, the default interval is 1 hour. The timer repeats
every interval: Linux runs 5 minutes after activation, macOS after the first
interval. The minimum is `1min`. Linux uses `OnActiveSec` + `OnUnitActiveSec`
with 10-minute jitter (scaled down for shorter intervals); macOS uses
`StartInterval` and has no native jitter.

The timer action does not run a sync. Installation is idempotent; uninstall
removes only the systemd units or LaunchAgent, not local state or Brewfiles.
The manual steps below are equivalent and useful for inspection or customization.

### Linux (systemd user timer)

```sh
# 1. Copy, then replace __REPO__ in the installed copy (not the tracked file).
mkdir -p ~/.config/systemd/user
cp brew/systemd/brew-sync.service brew/systemd/brew-sync.timer ~/.config/systemd/user/
$EDITOR ~/.config/systemd/user/brew-sync.service

# 2. Enable
systemctl --user daemon-reload
systemctl --user enable --now brew-sync.timer

# 3. Headless / no login session:
loginctl enable-linger "$USER"

# Logs
journalctl --user -u brew-sync -f
systemctl --user list-timers brew-sync.timer
```

The service has a 30-minute timeout and logs to the user journal; the script
defaults to the data worktree and sets `GIT_TERMINAL_PROMPT=0` itself. The
timer adds a 10-minute randomized delay so machines do not push at the same
moment.

### macOS (launchd agent)

```sh
# 1. Copy, then replace __NU__, __REPO__, and __HOME__ in the installed copy.
cp brew/launchd/io.kennylong.brew-sync.plist ~/Library/LaunchAgents/
$EDITOR ~/Library/LaunchAgents/io.kennylong.brew-sync.plist

# 2. Load
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.kennylong.brew-sync.plist

# Check / logs
launchctl print gui/$(id -u)/io.kennylong.brew-sync | grep -i state
tail -f ~/Library/Logs/brew-sync.log
```

`__NU__` must be an absolute path (`/opt/homebrew/bin/nu` on Apple Silicon,
`/usr/local/bin/nu` on Intel); launchd does not resolve `argv[0]` through the
job's `PATH`.

Never run either timer as root: Homebrew refuses to run as root.

## Limitations

- `brew list --installed-on-request` ignores formulae from untrusted taps (for
  example `buf`, `dagger`, `kubelogin` on this machine). Trust the tap or add
  those entries manually.
- Automatic platform classification depends on explicit formula OS
  requirements. A formula without one that only works on one OS is recorded in
  the shared Brewfile; move it to the platform file manually.
- Casks are macOS-only and may prompt for sudo/GUI interaction. Failed cask
  installs are reported but do not advance the baseline.
- `mas` is not managed: App Store operations require an Apple ID session and are
  not suitable for unattended sync.
- Versions are not pinned; each machine converges to the latest available
  version of the declared package set.

## State and health

Local state is `${XDG_STATE_HOME:-$HOME/.local/state}/brew-sync/state.json`.
It is per machine and is not stored in Git.

- `formulae` / `casks`: installed-on-request baseline from the last successful sync
- `applied_formulae` / `applied_casks`: Brewfile set applied at that sync

A missing or stale `state.json` means the last sync did not complete; check the
logs before editing it. `brew plan` is the safe way to see the next changes.

Logs:

```sh
# Linux
journalctl --user -u brew-sync -f
# If the user journal is unavailable:
systemctl --user status brew-sync.service

# macOS
tail -f ~/Library/Logs/brew-sync.log
launchctl print gui/$(id -u)/io.kennylong.brew-sync | grep -iE 'state|last exit'
```

A healthy run ends with `last exit code = 0` (or `Result=success`), an
`INF|done.` log line, and a new `state.json` mtime.

## Troubleshooting

- `refusing to write Brewfiles on branch main`: the `brew-state` worktree is
  missing or on the wrong branch. A real sync or `--install-timer` creates it
  from `origin/brew-state`; `brew plan` stays read-only and reports the missing
  worktree. Check `git -C <repo> worktree list`.
- `brew bundle` fails on a cask that needs sudo or GUI approval: add the cask
  to `Brewfile.ignore`, keep or remove its Brewfile entry, and upgrade it
  manually. The timer will not touch it.
- The timer does not fire on Linux: check `systemctl --user list-timers` and
  enable linger on headless hosts with `loginctl enable-linger "$USER"`.
- The timer does not fire on macOS: LaunchAgents require a GUI login session;
  check `launchctl print` and the log file.
- Two machines record different packages at the same time: a push/rebase
  conflict can stop sync. Resolve it like a normal Git conflict; automatic
  retry/recompute is not implemented.
- `casks` is larger than `applied_casks`: the extra casks are installed
  manually or not declared in the Brewfile. `brew sync` leaves them alone.
- `brew cleanup` reports permission warnings: Homebrew-owned cache cleanup can
  be nonfatal; the sync continues and reports success.

## Failure behavior

- A local commit left by a failed push is retried at the start of the next sync.
- A failed `git pull` or `brew bundle install` stops the run before the baseline
  is advanced; the next run retries. A failed explicit prune is logged and does
  not block the rest of the run.
- Conflicts stop the sync; resolve them like normal Git conflicts.
- The worktree must be clean outside the Brewfiles. Use the dedicated worktree.
- A per-machine lock prevents concurrent syncs on the same host.

## Files

```
brew/
├── sync.nu           # five-step sync + record-uninstall (Nushell)
├── launchd/          # macOS LaunchAgent
└── systemd/          # Linux user service + timer
```

The live `Brewfile`, `Brewfile.macos`, `Brewfile.linux`, and optional
`Brewfile.ignore` files live on the `brew-state` branch worktree. The copies
under `brew/` on `main` are bootstrap seeds only; do not edit them after the
worktree is initialized.
