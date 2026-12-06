#!/usr/bin/env nu
#
# bootstrap.nu - restore this repository's dotfiles on a new machine.
#
# Install Homebrew and Nushell first. Then run from the repository root:
#   nu --no-config-file bootstrap.nu --dry-run
#   nu --no-config-file bootstrap.nu
#
# Components: packages, nushell, git, vim, ghostty, rex, claude, ssh, hooks
# ghostty, rex, and ssh are macOS-only and are skipped automatically elsewhere.
# Skip any component with a comma-separated list:
#   nu --no-config-file bootstrap.nu --skip rex,claude,ssh,git

const REPO = (path self | path expand | path dirname)
const COMPONENTS = [packages nushell git vim ghostty rex claude ssh hooks]
const MACOS_ONLY = [ghostty rex ssh]
const LINK_ORDER = [nushell git vim ghostty rex claude ssh]

def home [] {
    let value = ($env.HOME? | default "")
    if ($value | is-empty) { error make {msg: "HOME is not set"} }
    $value
}

def xdg-config [] {
    let value = ($env.XDG_CONFIG_HOME? | default "")
    if ($value | is-not-empty) {
        $value | path expand
    } else {
        (home) | path join ".config"
    }
}

def nu-config-dir [] {
    let value = ($env.XDG_CONFIG_HOME? | default "")
    if ($value | is-not-empty) {
        return ($value | path expand | path join "nushell")
    }
    if $nu.os-info.name == "macos" {
        (home) | path join "Library" "Application Support" "nushell"
    } else {
        (home) | path join ".config" "nushell"
    }
}

def claude-dir [] {
    let value = ($env.CLAUDE_CONFIG_DIR? | default "")
    if ($value | is-not-empty) {
        $value | path expand
    } else {
        (home) | path join ".claude"
    }
}

def log [message: string] { print $"bootstrap: ($message)" }
def warn [message: string] { print -e $"bootstrap: warning: ($message)" }

def timestamp [] { date now | format date "%Y%m%d-%H%M%S" }

def dotlink [src: path, dst: path, dry: bool] {
    let src = ($src | path expand)
    if not ($src | path exists) {
        error make {msg: $"source not found: ($src)"}
    }

    let kind = (($dst | path type) | default "")
    if $kind == "symlink" and (($dst | path expand) == $src) {
        log $"ok ($dst)"
        return
    }
    if $dry {
        log $"would link ($dst) -> ($src)"
        return
    }

    mkdir ($dst | path dirname)
    if $kind == "symlink" {
        log $"replace ($dst) -> ($src)"
    } else if $kind != "" {
        let backup = $"($dst).bak.((timestamp))"
        log $"backup ($dst) -> ($backup)"
        mv $dst $backup
    } else {
        log $"link ($dst) -> ($src)"
    }
    ^ln -sfn $src $dst
}

def parse-skip [value: string] {
    let names = (
        $value
        | split row ","
        | each {|name| $name | str trim }
        | where {|name| $name != "" }
    )
    let unknown = ($names | where {|name| not ($name in $COMPONENTS) })
    if not ($unknown | is-empty) {
        error make {
            msg: $"unknown components: ($unknown | str join ', '); choose from: ($COMPONENTS | str join ', ')"
        }
    }
    $names
}

def sync-packages [dry: bool] {
    let script = ($REPO | path join "brew" "sync.nu")
    if $dry {
        log $"would run: nu --no-config-file ($script) sync"
        return
    }
    if (which brew | is-empty) {
        error make {msg: "Homebrew not found in PATH. Install it from https://brew.sh first."}
    }
    if (which git | is-empty) {
        error make {msg: "git not found in PATH."}
    }

    log "syncing Homebrew packages"
    run-external $nu.current-exe "--no-config-file" $script "sync"
    if $env.LAST_EXIT_CODE != 0 {
        error make {msg: $"brew sync failed with exit code ($env.LAST_EXIT_CODE)"}
    }
}

def link-nushell [dry: bool] {
    if not $dry and (which starship | is-empty) {
        warn "starship not found; skipping the nushell config. Install starship, then rerun bootstrap."
        return
    }
    dotlink ($REPO | path join "nushell") (nu-config-dir) $dry
}

def link-git [dry: bool] {
    let dst = ((xdg-config) | path join "git" "config")
    let gitconfig = ((home) | path join ".gitconfig")
    dotlink ($REPO | path join "git" "config") $dst $dry
    if $dry {
        log $"would ensure ($gitconfig) exists with mode 600"
        return
    }
    if ($gitconfig | path type) == "dir" {
        warn $"($gitconfig) is a directory; set its mode manually"
    } else {
        if not ($gitconfig | path exists) { touch $gitconfig }
        ^chmod 600 $gitconfig
    }
    log "set the Git identity separately: git config --global user.name/user.email"
}

def link-vim [dry: bool] {
    dotlink ($REPO | path join "vim" "vimrc") ((home) | path join ".vimrc") $dry
}

def link-ghostty [dry: bool] {
    dotlink ($REPO | path join "ghostty" "config") ((xdg-config) | path join "ghostty" "config") $dry
}

def link-rex [dry: bool] {
    dotlink ($REPO | path join "rex" "init.lua") ((xdg-config) | path join "rex" "init.lua") $dry
    if not $dry { log "Rex app and server installation is separate; see rex/README.md." }
}

def link-claude [dry: bool] {
    let dir = (claude-dir)
    dotlink ($REPO | path join "claude" "CLAUDE.md") ($dir | path join "CLAUDE.md") $dry
    dotlink ($REPO | path join "claude" "settings.json") ($dir | path join "settings.json") $dry
    if not $dry {
        log "merge any backed-up settings; install Claude Code/tclaude separately."
    }
}

def link-ssh [dry: bool] {
    let icloud = ((home) | path join "Library" "Mobile Documents" "com~apple~CloudDocs" "ssh")
    if not ($icloud | path exists) {
        warn $"iCloud SSH directory not found: ($icloud); skipped"
        return
    }

    let ssh_dir = ((home) | path join ".ssh")
    let config_src = ($icloud | path join "config")
    let config_dst = ($ssh_dir | path join "config")
    let key_src = ($icloud | path join "id_ed25519")
    let key_dst = ($ssh_dir | path join "id_ed25519")

    if not ($config_src | path exists) {
        warn $"SSH config not found: ($config_src); skipped"
        return
    }

    if $dry {
        log $"would link ($config_dst) -> ($config_src)"
        log "would print the private key restore command; the key is not copied"
        return
    }

    mkdir $ssh_dir
    ^chmod 700 $ssh_dir
    dotlink $config_src $config_dst $dry
    if ($key_dst | path exists) {
        log "load the key with: ssh-add --apple-use-keychain ~/.ssh/id_ed25519"
    } else if ($key_src | path exists) {
        warn $"private key is not copied automatically; restore it with: install -m 600 '($key_src)' ~/.ssh/id_ed25519"
        log "then run: ssh-add --apple-use-keychain ~/.ssh/id_ed25519"
    } else {
        warn $"private key not found in iCloud: ($key_src)"
    }
}

def setup-hooks [dry: bool] {
    let hook = ($REPO | path join ".githooks" "pre-commit")
    if not ($hook | path exists) {
        warn "no .githooks/pre-commit; skipping repository hook setup"
        return
    }
    if not (($REPO | path join ".git") | path exists) {
        warn "not a Git checkout; skipping repository hook setup"
        return
    }
    if (which git | is-empty) {
        warn "git not found; skipping repository hook setup"
        return
    }
    if $dry {
        log "would set core.hooksPath=.githooks"
        return
    }
    if (which gitleaks | is-empty) {
        warn "gitleaks not found; install it with: brew install gitleaks, then run: git config --local core.hooksPath .githooks"
        return
    }
    run-external "git" "-C" $REPO "config" "--local" "core.hooksPath" ".githooks"
    if $env.LAST_EXIT_CODE != 0 {
        error make {msg: $"could not set core.hooksPath (exit ($env.LAST_EXIT_CODE))"}
    }
    log "enabled repository hooks (core.hooksPath=.githooks)"
}

def main [
    --dry-run # Show planned actions without changing anything
    --skip: string = "" # Comma-separated components to skip
] {
    let os = $nu.os-info.name
    if not ($os in ["macos" "linux"]) {
        error make {msg: $"unsupported OS: ($os); this bootstrap supports macOS and Linux"}
    }

    log $"repo: ($REPO)"
    log $"os: ($os)"

    mut skipped = (parse-skip $skip)
    if $os != "macos" {
        for component in $MACOS_ONLY {
            if not ($component in $skipped) {
                $skipped = ($skipped | append $component)
            }
        }
    }
    if not ($skipped | is-empty) {
        log $"skip: ($skipped | str join ', ')"
    }

    if "packages" in $skipped {
        log "skip packages"
    } else {
        sync-packages $dry_run
    }

    for component in $LINK_ORDER {
        if $component in $skipped {
            log $"skip ($component)"
            continue
        }
        if $component == "nushell" { link-nushell $dry_run }
        if $component == "git" { link-git $dry_run }
        if $component == "vim" { link-vim $dry_run }
        if $component == "ghostty" { link-ghostty $dry_run }
        if $component == "rex" { link-rex $dry_run }
        if $component == "claude" { link-claude $dry_run }
        if $component == "ssh" { link-ssh $dry_run }
    }

    if "hooks" in $skipped {
        log "skip hooks"
    } else {
        setup-hooks $dry_run
    }

    if $dry_run {
        log "dry run complete; no changes made"
    } else {
        log "done; open a new shell to load the configuration"
    }
}
