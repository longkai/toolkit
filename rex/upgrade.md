# Upgrading the Rex Server

The Mac app's **Update Server** only updates its local bundled server. It does not
update a remote Linux host. Upgrade a remote server over SSH with one of the
methods below.

Prefer the package manager when the host has a Rex package. The package updates
the binary together with the systemd/login services. Use the tarball only when
the distribution has no Rex package, the host is image-based or containerized,
or you need a pinned binary. Do not mix both methods on one host.

## 1. Check the install method

Package binaries are usually under `/usr/bin`; the tarball is
`/usr/local/bin/rex`.

```sh
readlink -f "$(command -v rex)"
dpkg-query -s rex 2>/dev/null | grep '^Status:'
rpm -q rex 2>/dev/null
```

If a package owns Rex, use the package flow. If `/usr/local/bin/rex` is the only
binary, use the tarball flow. When switching from tarball to package, remove
`/usr/local/bin/rex` and `/usr/local/bin/rex-open` after the package works.

## 2. Check the channels

Rex publishes stable, preview, and snapshot channels. Check them on the host or
from a workstation:

```sh
for channel in stable preview snapshot; do
  curl -4 -fsSL "https://blob.superlogical.com/api/releases/rex/$channel" |
    jq -r '"\(.channel) \(.version) \(.commit) \(.createdAt)"'
done
```

Checked on 2026-12-06:

| Channel | Version | Published |
| --- | --- | --- |
| stable | 1.0.1 | 2026-12-03 |
| preview | 1.0.2-preview.1 | 2026-12-04 |
| snapshot | 1.0.2-snapshot.3035 | 2026-12-05 |

The preview channel tracks the Mac preview client; do not pair a preview client
with a snapshot server. Use stable unless you are testing preview builds.

## 3. Upgrade

### Package (preferred)

```sh
curl -fsSL https://pkgs.superlogical.com/rex/install.sh |
  sh -s -- --channel stable
```

The script detects apt, dnf, zypper, pacman, apk, or pkg, adds the Rex
repository, and upgrades the package. It also brings the unit files from the
package. Reload and restart the user service:

```sh
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
systemctl --user daemon-reload
systemctl --user restart rex.socket rex.service
```

On systems without user systemd (containers, some images), stop and start the
server directly:

```sh
rex server stop
rex server start
```

FreeBSD uses its own rc.d services from the package.

### Tarball

```sh
curl -fsSL https://pkgs.superlogical.com/rex/install.sh |
  sh -s -- --tarball --channel stable
```

This installs only `/usr/local/bin/rex`; it does not update system services. If a
system service starts Rex, point it at the tarball or switch to the package.

To install a pinned artifact manually:

```sh
# Download rex-linux-amd64.tar.gz from the release JSON.
sha256sum rex-linux-amd64.tar.gz
# Compare the output with the sha256 in the release JSON.
tar -xzf rex-linux-amd64.tar.gz

cp -a /usr/local/bin/rex "/root/rex.$(rex version | awk 'NR==1{print $2}')"
install -m 0755 rex /usr/local/bin/rex
```

The running server keeps the old binary until it stops.

### Nushell helper

From a machine with this repository's Nushell config:

```nu
rex server-upgrade <ssh-host> --dry-run
rex server-upgrade <ssh-host> --channel stable
rex server-upgrade <ssh-host> --method package
rex server-upgrade <ssh-host> --method tarball
rex server-upgrade <ssh-host> --no-restart
rex server-restart <ssh-host>
```

`--method auto` prefers a detected package and falls back to the tarball. The
helper uses SSH, not the Rex client connection, so it can install on a host that
has no Rex yet and can recover a server that is down. It backs up
`~/.local/state/rex/servers` by default and compares the binary and running
server versions after the restart.

## 4. Back up and restart

A server restart restores session, tab, and pane layouts and their working
directories. Terminal scrollback is not replayed. Rex Server 1.0 and later
resumes programs that reported a resume record or match a resume rule; other
programs come back as a plain shell in the saved directory. A root server
disables program resume. See
[Resume rules](https://www.superlogical.com/rex/docs/customize/resume-rules.md)
and [Claude Code auto-resume](../claude/rex-resume.md).

Back up the state before a major upgrade.

For a systemd user server (root personal server):

```sh
stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/rex-backups
systemctl --user stop rex.socket rex.service
tar -czf "/root/rex-backups/root-$stamp.tgz" -C /root/.local/state/rex servers
systemctl --user start rex.socket rex.service
```

For a personal server started with `rex server start` (non-root account):

```sh
stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/rex-backups
sudo -u <user> env HOME=<home> XDG_RUNTIME_DIR=/run/user/<uid> rex server stop
tar -czf "/root/rex-backups/<user>-$stamp.tgz" \
  -C <home>/.local/state/rex servers
sudo -u <user> env HOME=<home> XDG_RUNTIME_DIR=/run/user/<uid> rex server start
```

Run the restart from an external SSH session or a transient systemd unit. A
restart issued from a pane of the target server kills the command that issues it.

## 5. Verify

```sh
rex version
rex server status
rex server status --json | jq -r '.rex_version, .api_revision, .pid'
readlink -f "/proc/$(pgrep -f 'rex server run' | head -1)/exe"
rex client ls
rex config check
```

The CLI and the running server should report the same version. The Mac client
may use a different version; they do not need the same number.

## Log

### 2026-12-06: package host

- Rex package `0.1.0~preview.25` upgraded to `1.0.1` with the official installer.
- The user systemd socket/service restarted; `rex server status` reports
  `version: 1.0.1`, API revision 31.
- A leftover tarball at `/usr/local/bin/rex` was removed so it would not shadow
  the package.

### 2026-12-03: DevCloud

- Upgraded from `0.1.0-preview.27` to `1.0.0-preview.2`.
- Root server: systemd user `rex.service`, state under `/root/.local/state/rex`.
- Non-root server: own `rex server stop/start`, state under that account's
  `~/.local/state/rex`.
- Binary backups: `/root/rex.preview.27` and `/root/rex.preview.23`.
- State backups: `/root/rex-backups/root-20261203-151629.tgz` and
  `/root/rex-backups/kennylong-20261203-151629.tgz`.
- Upgrade script and log: `/root/rex-upgrade-1.0.sh`, `/tmp/rex-upgrade-1.0.log`.
- Result: CLI, both servers, and the Mac client report `1.0.0-preview.2`.
- The non-root server's Claude Code wrapper detect rule still resumes the session after the
  restart. The root server cannot resume programs because it runs as root.
