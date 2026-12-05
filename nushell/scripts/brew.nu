# Host-only Homebrew sync helper.
#
# The implementation stays in <repo>/brew/sync.nu so the systemd/launchd
# timers and docs keep working. config.nu auto-loads this module through
# mod.nu and defines the `brew uninstall/remove/rm` overrides.
#
# Run `help brew sync`, `help brew plan`, or `help brew record-uninstall`
# for flags and examples.

const SELF = (path self)

def sync-script [] {
    # $SELF is the symlinked module path; expand it to the real repository.
    let real = ($SELF | path expand)
    let repo = ($real | path dirname | path dirname | path dirname)
    $repo | path join "brew" "sync.nu"
}

def --wrapped run-sync [...args: string] {
    let script = (sync-script)
    if not ($script | path exists) {
        error make { msg: $"brew sync script not found: ($script)" }
    }
    ^$nu.current-exe --no-config-file $script ...$args
}

# Synchronize Homebrew packages declared in the Brewfile.
#
# Pulls the brew-state branch, records new installs, applies the Brewfile,
# prunes explicit removals, and runs brew cleanup. The timer actions install
# or remove the user-level timer and exit without syncing.
@example "Show pending changes without modifying packages" { brew sync --dry-run }
@example "Apply the Brewfile" { brew sync }
@example "Install or update the user timer" { brew sync --install-timer }
@example "Install a timer that runs every 6 hours" { brew sync --install-timer --timer-interval 6hr }
@example "Remove the user timer" { brew sync --uninstall-timer }
export def sync [
    --dry-run # Show formula/cask additions and prune candidates only
    --no-prune # Do not uninstall packages removed from the Brewfile
    --no-cleanup # Do not run brew cleanup
    --repo: path # Brewfile repo/worktree; default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo
    --install-timer # Install/update the user-level timer and exit
    --uninstall-timer # Remove the user-level timer and exit
    --timer-interval: duration # With --install-timer: run every interval; default: 1hr
] {
    mut args = ["sync"]
    if $dry_run { $args = ($args | append "--dry-run") }
    if $no_prune { $args = ($args | append "--no-prune") }
    if $no_cleanup { $args = ($args | append "--no-cleanup") }
    if $repo != null { $args = ($args | append "--repo" $repo) }
    if $install_timer { $args = ($args | append "--install-timer") }
    if $uninstall_timer { $args = ($args | append "--uninstall-timer") }
    if $timer_interval != null {
        $args = ($args | append "--timer-interval" ($timer_interval | into string))
    }
    run-sync ...$args
}

# Show a read-only plan of formula/cask additions and prune candidates.
@example "Show pending changes" { brew plan }
export def plan [
    --repo: path # Brewfile repo/worktree; default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo
] {
    mut args = ["sync" "--dry-run"]
    if $repo != null { $args = ($args | append "--repo" $repo) }
    run-sync ...$args
}

# Remove Brewfile entries for packages uninstalled since the last sync.
@example "Record an explicit uninstall" { brew record-uninstall }
export def record-uninstall [
    --repo: path # Brewfile repo/worktree; default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo
] {
    mut args = ["record-uninstall"]
    if $repo != null { $args = ($args | append "--repo" $repo) }
    run-sync ...$args
}
