#!/usr/bin/env nu
#
# brew/sync.nu — declarative Homebrew sync for multiple machines.
#
# The Brewfile is the desired set of explicitly installed packages. Dependencies
# are left to Homebrew and are never recorded or pruned.
#
# Commands:
#   sync             Pull, record new installs, apply, prune explicit removals,
#                    clean up old versions, and update the local baseline.
#   sync --dry-run   Read-only plan: show additions and prune candidates.
#   record-uninstall Remove Brewfile entries that were explicitly uninstalled
#                    since the last successful sync (used by the Nu override).
#
# State lives under $XDG_STATE_HOME/brew-sync (or ~/.local/state/brew-sync):
#   state.json  last installed_on_request formula set, cask set, and applied set
#   lock/       per-machine lock directory
#
# New formulae go to the shared Brewfile unless brew reports a macOS/Linux OS
# requirement, in which case they go to the matching platform file. Casks go to
# the platform file (macOS). Brewfile.ignore lists manual-only entries; sync
# excludes them from recording, bundle, prune, and record-uninstall.
#
# The data worktree defaults to $XDG_DATA_HOME/brew-sync/repo. When it is
# missing, sync and timer install create it from origin/brew-state;
# BREW_SYNC_REPO overrides the path.

use std/log

const SCRIPT_DIR = (path self | path dirname)
const DEFAULT_REPO = ($SCRIPT_DIR | path dirname)
const MANAGED_MARKER = "# --- brew-sync managed entries ---"

# Never prompt for git credentials in a timer or an interactive sync.
$env.GIT_TERMINAL_PROMPT = "0"

# --- paths -----------------------------------------------------------------

def state-dir [] {
    let base = ($env.XDG_STATE_HOME? | default ($env.HOME | path join ".local" "state"))
    $base | path join "brew-sync"
}

def data-worktree [] {
    let base = ($env.XDG_DATA_HOME? | default ($env.HOME | path join ".local" "share"))
    $base | path join "brew-sync" "repo"
}

# Create the data worktree from origin/brew-state when it is missing.
def ensure-data-worktree [] {
    let worktree = (data-worktree)
    if ($worktree | path exists) {
        let check = (^git -C $worktree rev-parse --abbrev-ref HEAD | complete)
        if $check.exit_code != 0 {
            error make {msg: $"($worktree) exists but is not a git worktree"}
        }
        return $worktree
    }

    let repo = $DEFAULT_REPO
    let fetched = (^git -C $repo fetch origin brew-state | complete)
    if $fetched.exit_code != 0 {
        error make {msg: $"cannot fetch origin/brew-state in ($repo):\n($fetched.stderr | str trim)"}
    }
    let remote = (^git -C $repo rev-parse --verify "origin/brew-state" | complete)
    if $remote.exit_code != 0 {
        error make {msg: "origin/brew-state not found; initialize the first machine per brew/README.md"}
    }

    mkdir ($worktree | path dirname)
    let local = (^git -C $repo show-ref --verify --quiet "refs/heads/brew-state" | complete)
    let add = if $local.exit_code == 0 {
        ^git -C $repo worktree add $worktree brew-state | complete
    } else {
        ^git -C $repo worktree add --track -b brew-state $worktree origin/brew-state | complete
    }
    if $add.exit_code != 0 {
        error make {msg: $"cannot create brew-state worktree at ($worktree):\n($add.stderr | str trim)"}
    }
    print $"created brew-state worktree: ($worktree)"
    $worktree
}

def repo-root [repo?: string, auto_init: bool = false] {
    let explicit = ($repo | default ($env.BREW_SYNC_REPO?))
    if $explicit != null { return ($explicit | path expand) }

    let worktree = (data-worktree)
    if ($worktree | path exists) { return $worktree }
    if $auto_init { return (ensure-data-worktree) }
    error make {msg: $"missing brew-state worktree at ($worktree); run `brew sync --install-timer` or create it"}
}

def brew-dir [repo: path] {
    if (($repo | path join "Brewfile") | path exists) { $repo } else { $repo | path join "brew" }
}

def os-name [] { $nu.os-info.name }

def platform-file [dir: path] { $dir | path join $"Brewfile.(os-name)" }

def shared-brewfile [dir: path] { $dir | path join "Brewfile" }

def existing-brewfiles [dir: path] {
    [ (shared-brewfile $dir) (platform-file $dir) ] | where {|f| $f | path exists }
}

# Formula requirements use OS names such as "macos" and "linux".
def formula-requirements [name: string] {
    let r = (^brew info --json=v2 --formula $name | complete)
    if $r.exit_code != 0 {
        log warning $"could not read OS requirements for ($name); using the shared Brewfile"
        return []
    }
    let data = (try {
        $r.stdout | from json
    } catch {
        log warning $"could not parse brew info for ($name); using the shared Brewfile"
        null
    })
    if $data == null { return [] }
    if not (($data | describe) | str starts-with "record") {
        log warning $"unexpected brew info for ($name); using the shared Brewfile"
        return []
    }
    let formula = ($data.formulae? | default [] | where name == $name | get 0?)
    if $formula == null { return [] }
    (
        $formula.requirements?
        | default []
        | each {|req| $req.name? }
        | compact
        | uniq
    )
}

def formula-target [dir: path, name: string] {
    let reqs = (formula-requirements $name)
    let has_macos = ($reqs | any {|r| $r == "macos" })
    let has_linux = ($reqs | any {|r| $r == "linux" })
    if $has_macos and not $has_linux {
        $dir | path join "Brewfile.macos"
    } else if $has_linux and not $has_macos {
        $dir | path join "Brewfile.linux"
    } else {
        shared-brewfile $dir
    }
}

# --- Brewfile parsing ------------------------------------------------------

def line-entry [line: string] {
    let formula = ($line | parse --regex '^\s*brew\s+"(?<name>[^"]+)"')
    if ($formula | is-not-empty) {
        return { kind: "formula", name: ($formula | get 0.name) }
    }
    let cask = ($line | parse --regex '^\s*cask\s+"(?<name>[^"]+)"')
    if ($cask | is-not-empty) {
        return { kind: "cask", name: ($cask | get 0.name) }
    }
    null
}

def parse-entries [file: path] {
    if not ($file | path exists) { return [] }
    open $file
    | lines
    | each {|line| line-entry $line }
    | compact
    | uniq
}

def ignored-file [dir: path] { $dir | path join "Brewfile.ignore" }

def ignored-entries [dir: path] { parse-entries (ignored-file $dir) }

def entry-in [entries: list, entry: record] {
    $entries | any {|e| $e.kind == $entry.kind and $e.name == $entry.name }
}

def desired-entries [dir: path, ignored?: list] {
    let ignored = ($ignored | default (ignored-entries $dir))
    let entries = (
        existing-brewfiles $dir
        | each {|f| parse-entries $f }
        | flatten
        | uniq
    )
    if ($ignored | is-empty) {
        $entries
    } else {
        $entries | where {|e| not (entry-in $ignored $e) }
    }
}

def entry-names [entries: list, kind: string] {
    $entries | where {|e| $e.kind == $kind } | get name | sort
}

def effective-desired [desired: list<string>, ignored: list<string>] {
    $desired | append $ignored | uniq | sort
}

def bundle-skip-env [formulae: list<string>, casks: list<string>] {
    mut skip_env = {}
    let formulae = (
        [ ...(($env.HOMEBREW_BUNDLE_BREW_SKIP? | default "") | split words) ...$formulae ]
        | compact
        | uniq
        | sort
    )
    let casks = (
        [ ...(($env.HOMEBREW_BUNDLE_CASK_SKIP? | default "") | split words) ...$casks ]
        | compact
        | uniq
        | sort
    )
    if not ($formulae | is-empty) {
        $skip_env = ($skip_env | insert HOMEBREW_BUNDLE_BREW_SKIP ($formulae | str join " "))
    }
    if not ($casks | is-empty) {
        $skip_env = ($skip_env | insert HOMEBREW_BUNDLE_CASK_SKIP ($casks | str join " "))
    }
    $skip_env
}

# --- installed sets --------------------------------------------------------

def check-brew [] {
    if (which brew | is-empty) {
        error make {msg: 'brew not found in PATH. On Linux run: eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"'}
    }
    if (is-admin) {
        error make {msg: 'refusing to run as root; Homebrew must run as a normal user.'}
    }
}

def check-branch [repo: path] {
    let r = (^git -C $repo rev-parse --abbrev-ref HEAD | complete)
    if $r.exit_code != 0 {
        error make {msg: $"cannot read the current branch in ($repo):\n($r.stderr | str trim)"}
    }
    let branch = ($r.stdout | str trim)
    let allow = ($env.BREW_SYNC_ALLOW_BRANCH? | default "0")
    if $branch != "brew-state" and $allow != "1" {
        error make {msg: $"refusing to write Brewfiles on branch ($branch); use the brew-state worktree or set BREW_SYNC_ALLOW_BRANCH=1"}
    }
}

def prepare-repo [repo: path, dir: path] {
    check-branch $repo
    ensure-clean $repo $dir
}

def run-brew [args: list<string>] {
    let r = (^brew ...$args | complete)
    if $r.exit_code != 0 {
        error make {msg: $"brew ($args | str join ' ') failed:\n($r.stderr | str trim)"}
    }
    $r.stdout
}

def brew-list [...args: string] {
    run-brew $args
    | lines
    | each {|l| $l | str trim }
    | where {|l| $l != "" }
    | sort
}

def installed-formulae [] { brew-list "list" "--installed-on-request" }

def installed-casks [] {
    if (os-name) != "macos" { return [] }
    brew-list "list" "--cask"
}

def all-formulae [] { brew-list "list" "--formula" }

# --- local state -----------------------------------------------------------

def load-state [dir: path] {
    let file = ($dir | path join "state.json")
    if ($file | path exists) { open $file } else { null }
}

def save-atomic [file: path, content: string] {
    let tmp = ($file + ".tmp")
    $content | save -f $tmp
    ^mv -f $tmp $file
}

def save-state [dir: path, state: record] {
    mkdir $dir
    save-atomic (($dir | path join "state.json")) ($state | to json)
}

def with-lock [state_dir: path, body: closure] {
    mkdir $state_dir
    let lock = ($state_dir | path join "lock")
    let created = (^mkdir $lock | complete)
    if $created.exit_code != 0 {
        if ($lock | path exists) {
            error make {msg: $"another brew sync is running ($lock). Remove it only if no sync is active."}
        } else {
            error make {msg: $"cannot create lock ($lock): ($created.stderr | str trim)"}
        }
    }
    try {
        do $body
    } catch {|err|
        rm -rf $lock
        error make $err
    }
    rm -rf $lock
}

# --- git -------------------------------------------------------------------

def ensure-clean [repo: path, dir: path] {
    let r = (^git -C $repo status --porcelain | complete)
    if $r.exit_code != 0 {
        error make {msg: $"git status failed in ($repo):\n($r.stderr | str trim)"}
    }
    let rel = if ($dir | path expand) == ($repo | path expand) {
        ""
    } else {
        $dir | path relative-to $repo
    }
    let dirty = (
        $r.stdout
        | lines
        | where {|l| $l != "" }
        | where {|l|
            let p = ($l | str substring 3..)
            if $rel == "" {
                not ($p == "Brewfile" or ($p | str starts-with "Brewfile."))
            } else {
                not ($p == $rel or ($p | str starts-with ($rel + "/")))
            }
        }
    )
    if ($dirty | is-not-empty) {
        error make {msg: $"worktree has changes outside ($dir); use a dedicated worktree.\n($dirty | str join (char nl))"}
    }
}

def git-pull [repo: path] {
    let upstream = (^git -C $repo rev-parse --abbrev-ref --symbolic-full-name "@{u}" | complete)
    if $upstream.exit_code != 0 {
        log info 'no upstream branch; skipping pull'
        return
    }
    let r = (^git -C $repo pull --rebase --autostash | complete)
    if $r.exit_code != 0 {
        error make {msg: $"git pull failed in ($repo):\n($r.stderr | str trim)"}
    }
}

# Recover a commit left behind by an earlier failed push.
def push-pending [repo: path] {
    let head = (^git -C $repo rev-parse --verify HEAD | complete)
    if $head.exit_code != 0 { return false }

    let upstream = (^git -C $repo rev-parse --abbrev-ref --symbolic-full-name "@{u}" | complete)
    if $upstream.exit_code != 0 {
        let origin = (^git -C $repo remote get-url origin | complete)
        if $origin.exit_code != 0 {
            log warning 'no origin remote; skipping push'
            return false
        }
        let first = (^git -C $repo push -u origin HEAD | complete)
        if $first.exit_code != 0 {
            error make {msg: $"git push -u origin HEAD failed:\n($first.stderr | str trim)"}
        }
        return true
    }

    let ahead = (^git -C $repo rev-list --count "@{u}..HEAD" | complete)
    if $ahead.exit_code != 0 {
        error make {msg: $"cannot compare with upstream in ($repo):\n($ahead.stderr | str trim)"}
    }
    if (($ahead.stdout | str trim | into int) == 0) { return false }

    let push = (^git -C $repo push | complete)
    if $push.exit_code != 0 {
        error make {msg: $"git push failed:\n($push.stderr | str trim)"}
    }
    true
}

def commit-push [repo: path, dir: path, message: string] {
    let files = (existing-brewfiles $dir | each {|f| $f | path relative-to $repo })
    ^git -C $repo add ...$files
    let diff = (^git -C $repo diff --cached --quiet | complete)
    if $diff.exit_code == 0 { return (push-pending $repo) }

    let commit = (^git -C $repo commit -m $message | complete)
    if $commit.exit_code != 0 {
        error make {msg: $"git commit failed:\n($commit.stderr | str trim)"}
    }

    let upstream = (^git -C $repo rev-parse --abbrev-ref --symbolic-full-name "@{u}" | complete)
    if $upstream.exit_code != 0 {
        let first = (^git -C $repo push -u origin HEAD | complete)
        if $first.exit_code != 0 {
            error make {msg: $"git push -u origin HEAD failed:\n($first.stderr | str trim)"}
        }
        return true
    }

    let push = (^git -C $repo push | complete)
    if $push.exit_code != 0 {
        let pull = (^git -C $repo pull --rebase --autostash | complete)
        if $pull.exit_code != 0 {
            error make {msg: $"git push failed and pull --rebase could not recover:\n($push.stderr | str trim)\n($pull.stderr | str trim)"}
        }
        let retry = (^git -C $repo push | complete)
        if $retry.exit_code != 0 {
            error make {msg: $"git push failed:\n($retry.stderr | str trim)"}
        }
    }
    true
}

# --- Brewfile updates ------------------------------------------------------

def quote-entry [entry: record] {
    if $entry.kind == "formula" {
        $"brew \"($entry.name)\""
    } else {
        $"cask \"($entry.name)\""
    }
}

def append-entries [file: path, entries: list] {
    if ($entries | is-empty) { return false }
    let existing = (parse-entries $file)
    let fresh = (
        $entries
        | where {|e| not (entry-in $existing $e) }
        | sort-by name
    )
    if ($fresh | is-empty) { return false }

    let current = (if ($file | path exists) { open $file | lines } else { [] })
    let has_marker = ($current | any {|l| $l | str contains $MANAGED_MARKER })
    let prefix = if $has_marker { [] } else { ["" $MANAGED_MARKER] }
    let additions = ($fresh | each {|e| quote-entry $e })
    let out = ($current | append $prefix | append $additions)
    save-atomic $file (($out | str join (char nl)) + (char nl))
    true
}

def remove-entries [dir: path, formulae: list<string>, casks: list<string>] {
    if (($formulae | is-empty) and ($casks | is-empty)) { return false }
    let changed = (
        existing-brewfiles $dir
        | each {|file|
            let lines = (open $file | lines)
            let kept = ($lines | where {|line|
                let entry = (line-entry $line)
                if $entry == null {
                    true
                } else {
                    not (
                        ($entry.kind == "formula" and ($formulae | any {|n| $n == $entry.name }))
                        or ($entry.kind == "cask" and ($casks | any {|n| $n == $entry.name }))
                    )
                }
            })
            if ($kept | length) == ($lines | length) {
                false
            } else {
                save-atomic $file (($kept | str join (char nl)) + (char nl))
                true
            }
        }
        | collect
    )
    ($changed | any {|x| $x })
}

# --- operations ------------------------------------------------------------

def additions [snapshot: list<string>, baseline: list<string>, desired: list<string>] {
    $snapshot | difference $baseline | difference $desired
}

def prune-entries [applied: list<string>, desired: list<string>, installed: list<string>] {
    $applied | difference $desired | intersect $installed
}

def removed-names [desired: list, baseline: list<string>, installed: list<string>, kind: string] {
    entry-names $desired $kind | intersect $baseline | difference $installed
}

def state-view [
    state: any,
    snapshot_f: list<string>,
    snapshot_c: list<string>,
    desired_f: list<string>,
    desired_c: list<string>,
] {
    {
        baseline_f: (if $state == null { $snapshot_f } else { $state.formulae? | default $snapshot_f })
        baseline_c: (if $state == null { $snapshot_c } else { $state.casks? | default $snapshot_c })
        applied_f: (if $state == null { $desired_f } else { $state.applied_formulae? | default $desired_f })
        applied_c: (if $state == null { $desired_c } else { $state.applied_casks? | default $desired_c })
    }
}

def plan [repo: path, dir: path] {
    let snapshot_f = (installed-formulae)
    let snapshot_c = (installed-casks)
    let state = (load-state (state-dir))
    let ignored = (ignored-entries $dir)
    let desired = (desired-entries $dir $ignored)
    let ignored_f = (entry-names $ignored "formula")
    let ignored_c = (entry-names $ignored "cask")
    let desired_f = (entry-names $desired "formula")
    let desired_c = (entry-names $desired "cask")
    let effective_f = (effective-desired $desired_f $ignored_f)
    let effective_c = (effective-desired $desired_c $ignored_c)
    let view = (state-view $state $snapshot_f $snapshot_c $effective_f $effective_c)
    let add_f = (additions $snapshot_f $view.baseline_f $effective_f)
    let add_c = (additions $snapshot_c $view.baseline_c $effective_c)
    let candidates_f = ($view.applied_f | difference $effective_f)
    let prune_f = if ($candidates_f | is-empty) {
        []
    } else {
        prune-entries $view.applied_f $effective_f (all-formulae)
    }
    let prune_c = (prune-entries $view.applied_c $effective_c $snapshot_c)

    print $"repo:    ($repo)"
    print $"brewdir: ($dir)"
    print $"ignored:  formulae ($ignored_f | to json -r), casks ($ignored_c | to json -r)"
    print $"formula additions: ($add_f | to json -r)"
    print $"cask additions:    ($add_c | to json -r)"
    print $"formula prune:     ($prune_f | to json -r)"
    print $"cask prune:        ($prune_c | to json -r)"
}

def sync [repo: path, dir: path, dry_run: bool, no_prune: bool, no_cleanup: bool] {
    check-brew
    if $dry_run {
        plan $repo $dir
        return
    }

    prepare-repo $repo $dir
    git-pull $repo
    push-pending $repo

    # Snapshot before any mutating brew command. This is the local intent.
    let snapshot_f = (installed-formulae)
    let snapshot_c = (installed-casks)
    let state = (load-state (state-dir))
    let ignored = (ignored-entries $dir)
    let desired_before = (desired-entries $dir $ignored)
    let ignored_f = (entry-names $ignored "formula")
    let ignored_c = (entry-names $ignored "cask")
    let desired_before_f = (entry-names $desired_before "formula")
    let desired_before_c = (entry-names $desired_before "cask")
    let effective_before_f = (effective-desired $desired_before_f $ignored_f)
    let effective_before_c = (effective-desired $desired_before_c $ignored_c)
    let view = (state-view $state $snapshot_f $snapshot_c $effective_before_f $effective_before_c)

    let add_f = (additions $snapshot_f $view.baseline_f $effective_before_f)
    let add_c = (additions $snapshot_c $view.baseline_c $effective_before_c)

    let additions_entries = (
        ($add_f | each {|name|
            {kind: "formula", name: $name, target: (formula-target $dir $name)}
        })
        | append ($add_c | each {|name|
            {kind: "cask", name: $name, target: (platform-file $dir)}
        })
    )
    let changed = if ($additions_entries | is-empty) {
        false
    } else {
        $additions_entries
        | group-by target
        | transpose target entries
        | each {|group|
            append-entries $group.target ($group.entries | each {|e| {kind: $e.kind, name: $e.name} })
        }
        | collect
        | any {|changed| $changed }
    }
    if $changed {
        let host = (^hostname | str trim)
        log info $"recording new packages: (($add_f | append $add_c) | str join ', ')"
        commit-push $repo $dir $"brew-sync: record new packages on ($host)"
    }

    log info 'applying Brewfile (install + upgrade)'
    with-env (bundle-skip-env $ignored_f $ignored_c) {
        run-brew ["bundle" "install" "--file" (shared-brewfile $dir)] | ignore
    }

    let desired_after = if (($add_f | is-empty) and ($add_c | is-empty)) {
        $desired_before
    } else {
        desired-entries $dir $ignored
    }
    let desired_f = (entry-names $desired_after "formula")
    let desired_c = (entry-names $desired_after "cask")
    let effective_f = (effective-desired $desired_f $ignored_f)
    let effective_c = (effective-desired $desired_c $ignored_c)

    let after_f = (installed-formulae)
    let after_c = (installed-casks)

    let prune_f = if $no_prune {
        []
    } else {
        let candidates = ($view.applied_f | difference $effective_f)
        if ($candidates | is-empty) { [] } else { $candidates | intersect (all-formulae) }
    }
    let prune_c = if $no_prune {
        []
    } else {
        $view.applied_c | difference $effective_c | intersect $after_c
    }
    let pruned_f = (
        $prune_f
        | each {|name|
            log info $"pruning formula ($name)"
            try {
                run-brew ["uninstall" $name] | ignore
                $name
            } catch {|err|
                log warning $"could not prune formula ($name): ($err.msg? | default 'unknown error')"
                null
            }
        }
        | compact
    )
    let pruned_c = (
        $prune_c
        | each {|name|
            log info $"pruning cask ($name)"
            try {
                run-brew ["uninstall" "--cask" $name] | ignore
                $name
            } catch {|err|
                log warning $"could not prune cask ($name): ($err.msg? | default 'unknown error')"
                null
            }
        }
        | compact
    )

    if not $no_cleanup {
        let cleanup = (^brew cleanup | complete)
        if $cleanup.exit_code != 0 {
            log warning $"brew cleanup failed: ($cleanup.stderr | str trim)"
        }
    }

    save-state (state-dir) {
        formulae: ($after_f | difference $pruned_f)
        casks: ($after_c | difference $pruned_c)
        applied_formulae: $desired_f
        applied_casks: $desired_c
    }
    log info 'done.'
}

# Remove Brewfile entries for packages that were installed at the last sync and
# are now gone. Used by the Nu `brew uninstall` override.
def record-uninstall [repo: path, dir: path] {
    check-brew
    prepare-repo $repo $dir

    let state = (load-state (state-dir))
    if $state == null {
        log warning 'no brew-sync state; run brew sync once before recording removals'
        return
    }

    let baseline_f = ($state.formulae? | default [])
    let baseline_c = ($state.casks? | default [])
    let installed_f = (installed-formulae)
    let installed_c = (installed-casks)
    let desired = (desired-entries $dir)
    let remove_f = (removed-names $desired $baseline_f $installed_f "formula")
    let remove_c = (removed-names $desired $baseline_c $installed_c "cask")
    if (($remove_f | is-empty) and ($remove_c | is-empty)) { return }

    # Pull only after a removal is known, and re-read the Brewfile before editing.
    git-pull $repo
    push-pending $repo
    let desired_after = (desired-entries $dir)
    let remove_f = (removed-names $desired_after $baseline_f $installed_f "formula")
    let remove_c = (removed-names $desired_after $baseline_c $installed_c "cask")

    if (remove-entries $dir $remove_f $remove_c) {
        let host = (^hostname | str trim)
        log info $"recording removals: (($remove_f | append $remove_c) | str join ', ')"
        commit-push $repo $dir $"brew-sync: record removals on ($host)"
    }

    # Keep the baseline in step with the Brewfile, but preserve packages that
    # were installed since the last sync so the next sync can still record them.
    save-state (state-dir) {
        formulae: (($state.formulae? | default []) | difference $remove_f)
        casks: (($state.casks? | default []) | difference $remove_c)
        applied_formulae: (($state.applied_formulae? | default []) | difference $remove_f)
        applied_casks: (($state.applied_casks? | default []) | difference $remove_c)
    }
}

def with-repo [repo: any, auto_init: bool, body: closure] {
    let root = (repo-root $repo $auto_init)
    let dir = (brew-dir $root)
    if not ((shared-brewfile $dir) | path exists) {
        error make {msg: $"missing Brewfile under ($dir)"}
    }
    with-lock (state-dir) {
        do $body $root $dir
    }
}

# --- timer lifecycle --------------------------------------------------------

def timer-label [] { "io.kennylong.brew-sync" }

def systemd-user-dir [] {
    let base = ($env.XDG_CONFIG_HOME? | default ($env.HOME | path join ".config"))
    $base | path join "systemd" "user"
}

def run-systemctl [args: list<string>] {
    let r = (^systemctl --user ...$args | complete)
    if $r.exit_code != 0 {
        error make {msg: $"systemctl --user ($args | str join ' ') failed:\n($r.stderr | str trim)"}
    }
    $r.stdout
}

def timer-install-linux [interval?: duration] {
    let src_dir = ($DEFAULT_REPO | path join "brew" "systemd")
    let service_src = ($src_dir | path join "brew-sync.service")
    let timer_src = ($src_dir | path join "brew-sync.timer")
    for file in [$service_src $timer_src] {
        if not ($file | path exists) {
            error make {msg: $"missing timer template: ($file)"}
        }
    }

    let dest_dir = (systemd-user-dir)
    mkdir $dest_dir
    let service = (
        open $service_src
        | str replace --all "__REPO__" ($DEFAULT_REPO | path expand)
    )

    let timer_content = if $interval == null {
        open $timer_src
    } else {
        let secs = ($interval / 1sec | into int)
        let raw_jitter = (($secs / 6) | math floor | into int)
        let jitter_secs = if $raw_jitter < 10 { 10 } else if $raw_jitter > 600 { 600 } else { $raw_jitter }
        let content = (
            open $timer_src
            | str replace "# Run every hour after the previous run, with jitter so machines do not push at once." "# Run every interval after the previous run, with jitter so machines do not push at once."
            | str replace "OnUnitActiveSec=3600s" $"OnUnitActiveSec=($secs)s"
            | str replace "RandomizedDelaySec=10m" $"RandomizedDelaySec=($jitter_secs)s"
        )
        if not ($content | str contains "OnUnitActiveSec=") {
            error make {msg: "could not replace the systemd timer schedule; update the template"}
        }
        $content
    }

    $service | save -f ($dest_dir | path join "brew-sync.service")
    $timer_content | save -f ($dest_dir | path join "brew-sync.timer")

    run-systemctl ["daemon-reload"]
    run-systemctl ["enable" "brew-sync.timer"]
    run-systemctl ["restart" "brew-sync.timer"]
    print $"installed ($dest_dir | path join "brew-sync.timer")"

    let user = (^id -un | str trim)
    let linger = (^loginctl show-user $user -p Linger | complete)
    if $linger.exit_code == 0 and (($linger.stdout | str trim) != "Linger=yes") {
        print "hint: run `loginctl enable-linger $USER` so the timer runs without a login session."
    }
}

def timer-uninstall-linux [] {
    let dest_dir = (systemd-user-dir)
    let service = ($dest_dir | path join "brew-sync.service")
    let timer = ($dest_dir | path join "brew-sync.timer")
    if not (($service | path exists) or ($timer | path exists)) {
        print "brew-sync systemd timer is not installed"
        return
    }

    let disabled = (^systemctl --user disable --now brew-sync.timer | complete)
    if $disabled.exit_code != 0 {
        log warning $"could not disable brew-sync.timer: ($disabled.stderr | str trim)"
    }
    rm -f $service $timer
    let reload = (^systemctl --user daemon-reload | complete)
    if $reload.exit_code != 0 {
        log warning $"systemctl --user daemon-reload failed: ($reload.stderr | str trim)"
    }
    print "removed brew-sync systemd user timer"
}

def timer-install-macos [interval?: duration] {
    let plist_src = ($DEFAULT_REPO | path join "brew" "launchd" "io.kennylong.brew-sync.plist")
    if not ($plist_src | path exists) {
        error make {msg: $"missing timer template: ($plist_src)"}
    }
    let nu_cmd = (which nu | get 0?)
    if $nu_cmd == null {
        error make {msg: "nu not found in PATH"}
    }
    let dest_dir = ($env.HOME | path join "Library" "LaunchAgents")
    let dest = ($dest_dir | path join "io.kennylong.brew-sync.plist")
    mkdir $dest_dir
    mkdir ($env.HOME | path join "Library" "Logs")

    let content = (
        open $plist_src
        | str replace --all "__NU__" $nu_cmd.path
        | str replace --all "__REPO__" ($DEFAULT_REPO | path expand)
        | str replace --all "__HOME__" $env.HOME
    )
    let content = if $interval == null {
        $content
    } else {
        let secs = ($interval / 1sec | into int)
        let content = (
            $content
            | str replace "    <!-- Run every hour. -->" $"    <!-- Run every ($secs) seconds. -->"
            | str replace "    <integer>3600</integer>" $"    <integer>($secs)</integer>"
        )
        if not ($content | str contains "StartInterval") or ($content | str contains "StartCalendarInterval") {
            error make {msg: "could not replace the launchd schedule; update the template"}
        }
        $content
    }
    $content | save -f $dest

    let lint = (^plutil -lint $dest | complete)
    if $lint.exit_code != 0 {
        error make {msg: $"plutil rejected ($dest):\n($lint.stderr | str trim)"}
    }

    let uid = (^id -u | str trim)
    let domain = $"gui/($uid)"
    let label = (timer-label)
    let _ = (^launchctl bootout $"($domain)/($label)" | complete)
    let boot = (^launchctl bootstrap $domain $dest | complete)
    if $boot.exit_code != 0 {
        error make {msg: $"launchctl bootstrap failed:\n($boot.stderr | str trim)"}
    }
    print $"installed ($dest)"
}

def timer-uninstall-macos [] {
    let dest = ($env.HOME | path join "Library" "LaunchAgents" "io.kennylong.brew-sync.plist")
    let uid = (^id -u | str trim)
    let domain = $"gui/($uid)"
    let label = (timer-label)
    let _ = (^launchctl bootout $"($domain)/($label)" | complete)
    if ($dest | path exists) {
        rm -f $dest
        print $"removed ($dest)"
    } else {
        print "brew-sync launchd timer is not installed"
    }
}

def timer-install [interval?: duration] {
    if (is-admin) {
        error make {msg: 'do not install the user timer as root; run it as your normal user.'}
    }
    if $interval != null {
        let secs = ($interval / 1sec | into int)
        if $secs < 60 {
            error make {msg: 'timer interval must be at least 1min'}
        }
    }
    let os = (os-name)
    if $os == "linux" {
        if $interval == null { timer-install-linux } else { timer-install-linux $interval }
    } else if $os == "macos" {
        if $interval == null { timer-install-macos } else { timer-install-macos $interval }
    } else {
        error make {msg: $"timer install is unsupported on ($os)"}
    }
}

def timer-uninstall [] {
    if (is-admin) {
        error make {msg: 'do not remove the user timer as root; run it as your normal user.'}
    }
    let os = (os-name)
    if $os == "linux" {
        timer-uninstall-linux
    } else if $os == "macos" {
        timer-uninstall-macos
    } else {
        error make {msg: $"timer uninstall is unsupported on ($os)"}
    }
}

# --- entry point -----------------------------------------------------------

export def main [] {
    print 'Usage: nu brew/sync.nu <command> [options]

Commands:
  sync                    Pull, record new packages, apply, prune explicit removals, cleanup
  sync --dry-run          Show formula/cask additions and prune candidates only
  sync --install-timer    Install/update the user timer for this OS and exit
  sync --uninstall-timer  Remove the user timer and exit
  record-uninstall        Remove Brewfile entries for packages uninstalled since last sync

Options:
  --repo PATH       Brewfile repo/worktree (default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo)
  --dry-run         Read-only plan; no pull, install, commit, prune, or cleanup
  --no-prune        Do not uninstall packages removed from the Brewfile
  --no-cleanup      Do not run brew cleanup
  --install-timer   Install/update the systemd user timer or launchd agent
  --uninstall-timer Remove the systemd user timer or launchd agent
  --timer-interval DURATION  With --install-timer: run every duration (default: 1hr)'
}

# Synchronize Homebrew packages declared in the Brewfile.
#
# Pulls the brew-state branch, records new installs, applies the Brewfile,
# prunes explicit removals, and runs brew cleanup. Timer actions install or
# remove the user-level timer and exit without syncing.
@example "Show pending changes without modifying packages" { nu brew/sync.nu sync --dry-run }
@example "Apply the Brewfile" { nu brew/sync.nu sync }
@example "Install or update the user timer" { nu brew/sync.nu sync --install-timer }
@example "Install a timer that runs every 6 hours" { nu brew/sync.nu sync --install-timer --timer-interval 6hr }
@example "Remove the user timer" { nu brew/sync.nu sync --uninstall-timer }
export def "main sync" [
    --repo: string # Brewfile repo/worktree; default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo
    --dry-run # Show formula/cask additions and prune candidates only
    --no-prune # Do not uninstall packages removed from the Brewfile
    --no-cleanup # Do not run brew cleanup
    --install-timer # Install/update the user-level timer and exit
    --uninstall-timer # Remove the user-level timer and exit
    --timer-interval: duration # With --install-timer: run every interval; default: 1hr
] {
    if $install_timer and $uninstall_timer {
        error make {msg: 'choose --install-timer or --uninstall-timer, not both'}
    }
    if $timer_interval != null and not $install_timer {
        error make {msg: '--timer-interval requires --install-timer'}
    }
    if $install_timer or $uninstall_timer {
        if $dry_run {
            error make {msg: 'timer actions do not support --dry-run'}
        }
        if $repo != null {
            error make {msg: 'timer actions use the script repository; do not pass --repo'}
        }
        if $install_timer {
            let _ = (ensure-data-worktree)
            if $timer_interval == null { timer-install } else { timer-install $timer_interval }
        } else {
            timer-uninstall
        }
        return
    }

    with-repo $repo (not $dry_run) {|root, dir|
        sync $root $dir $dry_run $no_prune $no_cleanup
    }
}

# Remove Brewfile entries for packages uninstalled since the last sync.
@example "Record an explicit uninstall" { nu brew/sync.nu record-uninstall }
export def "main record-uninstall" [
    --repo: string # Brewfile repo/worktree; default: BREW_SYNC_REPO or ~/.local/share/brew-sync/repo
] {
    with-repo $repo true {|root, dir|
        record-uninstall $root $dir
    }
}
