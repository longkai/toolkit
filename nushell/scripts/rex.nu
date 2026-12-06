# Host-only helpers for installing, upgrading, and restarting a remote Rex
# server over SSH. Package installs use the official install script and the
# systemd units it manages; tarball installs use /usr/local/bin/rex.

const CHANNELS = [stable preview snapshot]
const METHODS = [auto package tarball]
const REX_BIN = "/usr/local/bin/rex"

def warn [message: string] { print -e $"rex: warning: ($message)" }

def "nu-complete rex-channels" [] { $CHANNELS }
def "nu-complete rex-methods" [] { $METHODS }

def "read-lines" [file: path] {
    if not ($file | path exists) { return [] }
    try { open $file | lines } catch { [] }
}

def "tail-lines" [file: path, count: int] {
    if not ($file | path exists) { return [] }
    try { ^tail -n $count $file | lines } catch { [] }
}

def "ssh-config-hosts" [file: path] {
    let lines = (read-lines $file)
    if ($lines | is-empty) { return [] }
    $lines
    | parse --regex '^\s*Host\s+(?<hosts>.+)$'
    | get hosts
    | split row " "
    | where {|host| ($host | is-not-empty) and not ($host | str contains "*") and not ($host | str contains "?") and not ($host | str contains "!") }
    | uniq
}

def "known-hosts-hosts" [file: path] {
    let lines = (read-lines $file)
    if ($lines | is-empty) { return [] }
    $lines
    | where {|line| ($line | is-not-empty) and not ($line | str starts-with "#") and not ($line | str starts-with "@") and not ($line | str starts-with "|1|") }
    | each {|line| $line | split row " " | first }
    | each {|hosts| $hosts | split row "," }
    | flatten
    | each {|host| $host | str replace --regex '^\[([^\]]+)\]:[0-9]+$' '$1' }
    | where {|host| ($host | is-not-empty) and not ($host | str contains "*") and not ($host | str contains "?") and not ($host | str contains "!") }
    | uniq
}

def "ssh-history-host" [line: string] {
    let line = ($line | str trim)
    if ($line | is-empty) { return null }
    let line = if ($line | str starts-with ": ") {
        $line | str replace --regex '^: [0-9]+:[0-9]+;' ''
    } else {
        $line
    }
    let tokens = ($line | split row " ")
    let idx = ($tokens | enumerate | where {|item| ($item.item == "ssh") or ($item.item | str ends-with "/ssh") } | get index? | first)
    if ($idx == null) { return null }
    let args = ($tokens | skip ($idx + 1))
    let value_flags = ["-b" "-c" "-D" "-E" "-e" "-F" "-I" "-i" "-J" "-L" "-l" "-m" "-O" "-o" "-p" "-Q" "-R" "-S" "-W" "-w"]
    mut i = 0
    mut host = ""
    while $i < ($args | length) {
        let token = ($args | get $i)
        if ($token | str starts-with "-") {
            if (($token | str contains "=") == false) and ($token in $value_flags) {
                $i = $i + 2
            } else {
                $i = $i + 1
            }
        } else {
            $host = $token
            break
        }
    }
    if ($host | is-empty) { return null }
    let host = ($host | str replace --regex '^([^:]+):.*$' '$1')
    if ($host | is-empty) or ($host | str starts-with "-") { return null }
    $host
}

def "ssh-history-hosts" [] {
    let home = ($env.HOME? | default "")
    if ($home | is-empty) { return [] }
    let lines = (
        (tail-lines ($nu.data-dir | path join "history.txt") 2000)
        ++ (tail-lines ($home | path join ".zsh_history") 2000)
        ++ (tail-lines ($home | path join ".bash_history") 2000)
    )
    $lines
    | each {|line| ssh-history-host $line }
    | compact
    | uniq
}

def "nu-complete ssh-hosts" [] {
    let home = ($env.HOME? | default "")
    if ($home | is-empty) { return [] }
    [
        (ssh-config-hosts ($home | path join ".ssh" "config"))
        (known-hosts-hosts ($home | path join ".ssh" "known_hosts"))
        (ssh-history-hosts)
    ]
    | flatten
    | where {|host| ($host | is-not-empty) }
    | uniq
    | sort
}

def check-channel [channel: string] {
    if not ($channel in $CHANNELS) {
        error make {msg: $"unknown channel: ($channel); choose from: ($CHANNELS | str join ', ')"}
    }
}

def check-method [method: string] {
    if not ($method in $METHODS) {
        error make {msg: $"unknown method: ($method); choose from: ($METHODS | str join ', ')"}
    }
}

def ssh-command [host: string, command: string, dry: bool] {
    if $dry {
        print $"ssh -o ConnectTimeout=15 -t ($host) '($command)'"
        return 0
    }
    run-external "ssh" "-o" "ConnectTimeout=15" "-t" $host $command
    $env.LAST_EXIT_CODE
}

def ssh-capture [host: string, command: string] {
    run-external "ssh" "-o" "ConnectTimeout=15" $host $command | complete
}

def print-capture [result: record] {
    if ($result.stdout | is-not-empty) { print ($result.stdout | str trim) }
    if ($result.exit_code != 0) and ($result.stderr | is-not-empty) {
        print -e ($result.stderr | str trim)
    }
}

def parse-rex-version [output: string] {
    let line = ($output | lines | where {|line| $line | str starts-with "rex " } | first | default "")
    if ($line | is-empty) { return "" }
    $line | str replace "rex " "" | str trim
}

def parse-server-version [output: string] {
    let line = ($output | lines | where {|line| $line | str starts-with "version: " } | first | default "")
    if ($line | is-empty) { return "" }
    $line | str replace "version: " "" | str trim
}

def detect-method [host: string] {
    let script = 'if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -s rex 2>/dev/null | grep -q "^Status: install ok installed"; then echo package; elif command -v rpm >/dev/null 2>&1 && rpm -q rex >/dev/null 2>&1; then echo package; elif command -v apk >/dev/null 2>&1 && apk info -e rex >/dev/null 2>&1; then echo package; elif command -v pacman >/dev/null 2>&1 && pacman -Q rex >/dev/null 2>&1; then echo package; elif command -v pkg >/dev/null 2>&1 && pkg info -e rex >/dev/null 2>&1; then echo package; elif command -v rex >/dev/null 2>&1; then case "$(command -v rex)" in /usr/local/bin/rex) echo tarball ;; *) echo package ;; esac; else echo none; fi'
    let result = (ssh-capture $host $script)
    if $result.exit_code != 0 { return "none" }
    let value = ($result.stdout | str trim)
    if ($value in ["package" "tarball"]) { $value } else { "none" }
}

def resolve-method [host: string, method: string, dry: bool] {
    if $method != "auto" { return $method }
    let detected = (detect-method $host)
    if $detected in ["package" "tarball"] { return $detected }
    if $dry { warn "could not detect the install method; assuming tarball" }
    "tarball"
}

def method-rex [method: string] {
    if $method == "package" { "rex" } else { $REX_BIN }
}

def user-systemd-enabled [host: string] {
    let runtime_env = 'XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"'
    let socket = (ssh-capture $host $"export ($runtime_env); systemctl --user is-enabled rex.socket 2>/dev/null")
    if ($socket.exit_code == 0) and (($socket.stdout | str trim) in ["enabled" "static"]) { return true }
    let service = (ssh-capture $host $"export ($runtime_env); systemctl --user is-enabled rex.service 2>/dev/null")
    ($service.exit_code == 0) and (($service.stdout | str trim) in ["enabled" "static"])
}

def confirm-restart [host: string, yes: bool] {
    if $yes { return }
    if not (is-terminal --stdin) {
        error make {msg: "restart needs --yes when stdin is not a terminal"}
    }
    let answer = (input $"Restart the Rex server on ($host)? Running programs will stop. [y/N] ")
    if not (($answer | str trim | str lowercase) in ["y" "yes"]) {
        error make {msg: "aborted"}
    }
}

def restart-command [method: string, systemd: bool] {
    let runtime_env = 'XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"'
    if $method == "package" {
        if $systemd {
            $"export ($runtime_env); systemctl --user daemon-reload; systemctl --user stop rex.socket rex.service; systemctl --user start rex.socket rex.service; sleep 1; rex server status"
        } else {
            "rex server stop; rex server start; sleep 1; rex server status"
        }
    } else if $systemd {
        $"export ($runtime_env); systemctl --user stop rex.socket rex.service; systemctl --user start rex.socket rex.service; sleep 1; ($REX_BIN) server status"
    } else {
        $"($REX_BIN) server stop; ($REX_BIN) server start; sleep 1; ($REX_BIN) server status"
    }
}

def restart-server [host: string, method: string, systemd: bool, dry: bool, yes: bool] {
    if not $dry { confirm-restart $host $yes }
    let command = (restart-command $method $systemd)
    let code = (ssh-command $host $command $dry)
    if $code != 0 {
        error make {msg: $"restart failed with exit code ($code)"}
    }
}

# Install or upgrade a Rex server on a remote host and restart it.
#
# The command uses SSH, not the Rex client connection, so it works on a host that
# does not have Rex yet and on a host whose server is down. The Mac app's Add
# Remote Host still requires a running server.
#
# --method auto (the default) prefers a package install when one is detected and
# falls back to the tarball at /usr/local/bin/rex. Package mode runs the official
# install script without --tarball and restarts the user systemd units when they
# are enabled. --dry-run may make a read-only SSH connection to detect the method.
#
# Restarting stops every program in every session. Run this from a regular
# terminal outside the target server, not from a Rex pane on that server.
@example "Install or upgrade a remote server" { rex server-upgrade devcloud }
@example "Use the preview channel" { rex server-upgrade devcloud --channel preview }
@example "Force a package upgrade" { rex server-upgrade devcloud --method package }
@example "Force a tarball install" { rex server-upgrade devcloud --method tarball }
@example "Upgrade without restarting" { rex server-upgrade devcloud --no-restart }
@example "Show the commands only" { rex server-upgrade devcloud --dry-run }
export def "server-upgrade" [
    host: string@"nu-complete ssh-hosts" # SSH host alias or user@host
    --channel: string@"nu-complete rex-channels" = "stable" # stable, preview, or snapshot
    --method: string@"nu-complete rex-methods" = "auto" # auto, package, or tarball
    --systemd # Force a systemd restart instead of rex server stop/start
    --no-restart # Install the binary and leave the running server alone
    --no-backup # Do not archive ~/.local/state/rex/servers before the upgrade
    --dry-run # Print the SSH commands without changing anything
    --yes # Skip the restart confirmation
] {
    check-channel $channel
    check-method $method

    let resolved = (resolve-method $host $method $dry_run)
    let rex = (method-rex $resolved)
    print $"method: ($resolved)"

    if $dry_run {
        print $"ssh -o ConnectTimeout=15 -t ($host) '($rex) version'"
    } else {
        let probe = (ssh-capture $host "true")
        if $probe.exit_code != 0 {
            error make {msg: $"cannot connect to ($host): ($probe.stderr | str trim)"}
        }
        let current = (ssh-capture $host $"($rex) version")
        print-capture $current
        if $current.exit_code != 0 {
            print -e "rex version failed; installing as a new server"
        }
    }

    let backup = 'if [ -d "$HOME/.local/state/rex/servers" ]; then mkdir -p "$HOME/rex-backups"; tar -czf "$HOME/rex-backups/rex-$(date +%Y%m%d-%H%M%S).tgz" -C "$HOME/.local/state/rex" servers; fi'
    if not $no_backup {
        let code = (ssh-command $host $backup $dry_run)
        if $code != 0 {
            error make {msg: $"state backup failed with exit code ($code)"}
        }
    }

    let install = if $resolved == "tarball" {
        $"curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh -s -- --tarball --channel ($channel)"
    } else {
        $"curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh -s -- --channel ($channel)"
    }
    let code = (ssh-command $host $install $dry_run)
    if $code != 0 {
        error make {msg: $"install failed with exit code ($code)"}
    }

    if not $dry_run {
        let found = (ssh-capture $host "command -v rex")
        let found_path = ($found.stdout | str trim)
        if ($found.exit_code == 0) {
            if ($resolved == "tarball") and ($found_path != $REX_BIN) {
                warn $"command -v rex is ($found_path), not ($REX_BIN); the running server may use a different binary"
            }
            if ($resolved == "package") and ($found_path == $REX_BIN) {
                warn $"($REX_BIN) is present; if it is a tarball, remove it and rex-open to avoid mixed installs"
            }
        }
    }

    if $no_restart {
        print "binary upgraded; the running server keeps the old version until it restarts"
        return
    }

    let systemd = if $systemd {
        true
    } else if $resolved == "package" {
        user-systemd-enabled $host
    } else {
        false
    }

    if not $dry_run and not $systemd and $resolved == "tarball" {
        let service = (ssh-capture $host 'XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" systemctl --user is-enabled rex.socket rex.service 2>/dev/null')
        if ($service.stdout | str contains "enabled") {
            warn "systemd user units are enabled; pass --systemd to restart them"
        }
    }

    restart-server $host $resolved $systemd $dry_run $yes

    if $dry_run {
        print $"ssh -o ConnectTimeout=15 -t ($host) '($rex) version; ($rex) server status'"
    } else {
        let status = (ssh-capture $host $"($rex) version; ($rex) server status")
        print-capture $status
        let binary = (parse-rex-version $status.stdout)
        let running = (parse-server-version $status.stdout)
        if ($binary | is-not-empty) and ($running | is-not-empty) and ($binary != $running) {
            warn $"binary is ($binary) but the running server is ($running); the server did not restart from the new binary"
        }
    }
}

# Restart a remote Rex server without upgrading it.
@example "Restart a remote server" { rex server-restart devcloud }
@example "Restart a package-managed server" { rex server-restart devcloud --method package }
@example "Show the command only" { rex server-restart devcloud --dry-run }
export def "server-restart" [
    host: string@"nu-complete ssh-hosts" # SSH host alias or user@host
    --method: string@"nu-complete rex-methods" = "auto" # auto, package, or tarball
    --systemd # Force a systemd restart instead of rex server stop/start
    --dry-run # Print the SSH command without running it
    --yes # Skip the confirmation
] {
    check-method $method
    let resolved = (resolve-method $host $method $dry_run)
    let systemd = if $systemd {
        true
    } else if $resolved == "package" {
        user-systemd-enabled $host
    } else {
        false
    }
    print $"method: ($resolved)"
    restart-server $host $resolved $systemd $dry_run $yes
}
