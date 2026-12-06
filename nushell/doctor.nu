#!/usr/bin/env nu
# Doctor for the TJJ NSS, Homebrew glibc, Nushell, and systemd user stack.
# Run as the affected user:
#   nu nushell/doctor.nu [--fix]
# --fix creates or replaces the Homebrew glibc NSS symlink.

def first-line [s: string] {
    let xs = ($s | lines)
    if ($xs | is-empty) { "" } else { $xs | first | str trim }
}

def append-check [results: list, name: string, status: string, detail: string] {
    $results | append {name: $name, status: $status, detail: $detail}
}

def main [--fix] {
    let idu = (^id -u | complete)
    let idun = (^id -un | complete)
    let uid = if $idu.exit_code == 0 { $idu.stdout | str trim } else { "?" }
    let user = if $idun.exit_code == 0 { $idun.stdout | str trim } else { "" }
    let home = ($env.HOME? | default "")
    let target = "/usr/lib64/libnss_tjj.so.2"
    let prefix = if (($env.HOMEBREW_PREFIX? | default "") | is-not-empty) {
        $env.HOMEBREW_PREFIX
    } else {
        try { ^brew --prefix | str trim } catch { "" }
    }
    let link = if ($prefix | is-empty) { "" } else { $"($prefix)/lib/libnss_tjj.so.2" }

    mut results = []

    if $idu.exit_code == 0 {
        $results = (append-check $results "id -u" "PASS" $uid)
    } else {
        $results = (append-check $results "id -u" "FAIL" (first-line $idu.stderr))
    }
    if $idun.exit_code == 0 {
        $results = (append-check $results "id -un" "PASS" $user)
    } else {
        $results = (append-check $results "id -un" "FAIL" (first-line $idun.stderr))
    }

    if $uid != "?" {
        let g = (^getent passwd $uid | complete)
        if $g.exit_code == 0 {
            $results = (append-check $results "getent passwd" "PASS" (first-line $g.stdout))
        } else {
            $results = (append-check $results "getent passwd" "FAIL" (first-line $g.stderr))
        }
    }

    if ($user | is-not-empty) {
        let pw = (^grep -E $"^($user):|:($uid):" /etc/passwd | complete)
        if $pw.exit_code == 0 {
            $results = (append-check $results "local /etc/passwd" "PASS" (first-line $pw.stdout))
        } else {
            $results = (append-check $results "local /etc/passwd" "WARN" "no entry; TJJ is non-local (static /etc/passwd readers fail; Go static Current may use USER/HOME for this user only)")
        }
    }

    let nss = (^grep -E "^passwd:" /etc/nsswitch.conf | complete)
    if $nss.exit_code == 0 and (($nss.stdout | str contains "tjj")) {
        $results = (append-check $results "nsswitch" "PASS" ($nss.stdout | str trim))
    } else if $nss.exit_code == 0 {
        $results = (append-check $results "nsswitch" "WARN" ($nss.stdout | str trim))
    } else {
        $results = (append-check $results "nsswitch" "WARN" "cannot read /etc/nsswitch.conf")
    }

    let target_ok = ($target | path exists)
    $results = (append-check $results "nss module target" (if $target_ok { "PASS" } else { "FAIL" }) $target)

    if ("/etc/tjj.json" | path exists) {
        $results = (append-check $results "tjj config" "PASS" "/etc/tjj.json exists (mode 600 root is expected)")
    } else {
        $results = (append-check $results "tjj config" "WARN" "/etc/tjj.json not found")
    }

    if ($prefix | is-empty) {
        $results = (append-check $results "homebrew nss link" "SKIP" "Homebrew prefix not found")
    } else {
        let link_is_link = ((^test -L $link | complete).exit_code == 0)
        let link_resolves = ($link | path exists)
        let direct = if $link_is_link { try { ^readlink $link | str trim } catch { "" } } else { "" }
        let resolved = if $link_is_link { try { ^readlink -f $link | str trim } catch { "" } } else { "" }
        let target_resolved = try { ^readlink -f $target | str trim } catch { $target }
        let link_ok = $link_is_link and $link_resolves and (($direct == $target) or (($resolved | is-not-empty) and ($resolved == $target_resolved)))
        if $link_ok {
            $results = (append-check $results "homebrew nss link" "PASS" $"($link) -> ($target)")
        } else if $fix {
            if not $target_ok {
                $results = (append-check $results "homebrew nss link" "FAIL" "target missing; cannot fix")
            } else if ($link | path exists) and (not $link_is_link) {
                $results = (append-check $results "homebrew nss link" "WARN" "exists but is not a symlink; not replaced")
            } else {
                let mk = (^mkdir -p $"($prefix)/lib" | complete)
                let ln = (^ln -sfn $target $link | complete)
                if $ln.exit_code == 0 {
                    $results = (append-check $results "homebrew nss link" "PASS" $"set ($link) -> ($target)")
                } else {
                    $results = (append-check $results "homebrew nss link" "FAIL" (first-line $ln.stderr))
                }
            }
        } else if $link_is_link {
            $results = (append-check $results "homebrew nss link" "WARN" $"points to ($direct); rerun with --fix")
        } else if ($link | path exists) {
            $results = (append-check $results "homebrew nss link" "WARN" "exists but is not a symlink; inspect manually")
        } else {
            $results = (append-check $results "homebrew nss link" "FAIL" "missing; rerun with --fix")
        }
    }

    if ($prefix | is-not-empty) {
        let bg = (^brew list --versions glibc | complete)
        if $bg.exit_code == 0 and (($bg.stdout | str trim) | is-not-empty) {
            $results = (append-check $results "homebrew glibc" "PASS" ($bg.stdout | str trim))
        } else {
            $results = (append-check $results "homebrew glibc" "SKIP" "not installed via Homebrew")
        }
    }

    let nu_exe = $nu.current-exe
    let nu_who = (run-external $nu_exe "--no-config-file" "-c" "whoami" | complete)
    if $nu_who.exit_code == 0 and (($nu_who.stdout | str trim) == $user) {
        $results = (append-check $results "nushell whoami" "PASS" ($nu_who.stdout | str trim))
    } else {
        $results = (append-check $results "nushell whoami" "FAIL" (first-line $nu_who.stderr))
    }

    if ($user | is-not-empty) {
        let lc = (^loginctl show-user $user | complete)
        if $lc.exit_code == 0 {
            $results = (append-check $results "loginctl (name)" "PASS" (first-line $lc.stdout))
        } else {
            $results = (append-check $results "loginctl (name)" "WARN" (first-line $lc.stderr))
        }
        let lcu = (^loginctl show-user $uid | complete)
        if $lcu.exit_code == 0 {
            $results = (append-check $results "loginctl (uid)" "PASS" (first-line $lcu.stdout))
        } else {
            $results = (append-check $results "loginctl (uid)" "WARN" (first-line $lcu.stderr))
        }
    }

    let default_xdg = $"/run/user/($uid)"
    let env_xdg = ($env.XDG_RUNTIME_DIR? | default "")
    let env_xdg_ok = if (($env_xdg | is-not-empty) and (($env_xdg | path exists))) {
        let owner = (^stat -c %u $env_xdg | complete)
        ($owner.exit_code == 0) and (($owner.stdout | str trim) == $uid)
    } else {
        false
    }
    if (($env_xdg | is-not-empty) and (not $env_xdg_ok)) {
        $results = (append-check $results "XDG_RUNTIME_DIR" "WARN" $"inherited ($env_xdg) is not owned by ($user); using ($default_xdg)")
    }
    let xdg = if $env_xdg_ok { $env_xdg } else { $default_xdg }
    if not ($xdg | path exists) {
        $results = (append-check $results "systemd --user" "WARN" $"($xdg) missing; no user manager session")
    } else {
        let sc = (with-env { XDG_RUNTIME_DIR: $xdg } { ^systemctl --user is-system-running | complete })
        let out = ($sc.stdout | str trim)
        if $out == "running" {
            $results = (append-check $results "systemd --user" "PASS" $"($out) XDG_RUNTIME_DIR=($xdg)")
        } else if $out == "degraded" {
            $results = (append-check $results "systemd --user" "WARN" $"degraded XDG_RUNTIME_DIR=($xdg)")
        } else {
            $results = (append-check $results "systemd --user" "WARN" (first-line $sc.stderr))
        }
    }

    if (which git | is-empty) {
        $results = (append-check $results "git identity" "SKIP" "git not found")
    } else {
        let g = (^git var GIT_AUTHOR_IDENT | complete)
        if $g.exit_code == 0 {
            $results = (append-check $results "git identity" "PASS" (first-line $g.stdout))
        } else {
            $results = (append-check $results "git identity" "WARN" "no identity; set user.name/user.email (global or repo-local)")
        }
    }

    let rex_path = if (which rex | is-not-empty) { "rex" } else if ("/usr/local/bin/rex" | path exists) { "/usr/local/bin/rex" } else { "" }
    if ($rex_path | is-empty) {
        $results = (append-check $results "rex" "SKIP" "rex not found")
    } else {
        let rv = (run-external $rex_path "version" | complete)
        if $rv.exit_code == 0 {
            $results = (append-check $results "rex version" "PASS" (first-line $rv.stdout))
        } else {
            $results = (append-check $results "rex version" "WARN" (first-line $rv.stderr))
        }
        let rs = (run-external $rex_path "server" "status" | complete)
        if $rs.exit_code == 0 {
            $results = (append-check $results "rex server" "PASS" (first-line $rs.stdout))
        } else {
            $results = (append-check $results "rex server" "WARN" (first-line $rs.stderr))
        }
    }

    if $uid == "0" {
        $results = (append-check $results "program resume" "WARN" "root server: program resume is disabled")
    } else {
        $results = (append-check $results "program resume" "PASS" "non-root server: program resume supported")
    }

    if ($home | is-empty) {
        $results = (append-check $results "home" "WARN" "HOME is not set")
    } else {
        let hw = (^test -w $home | complete)
        if $hw.exit_code == 0 {
            $results = (append-check $results "home" "PASS" $home)
        } else {
            $results = (append-check $results "home" "WARN" $"($home) is not writable")
        }
    }

    let ldd = (^ldd --version | complete)
    if $ldd.exit_code == 0 {
        $results = (append-check $results "system glibc" "PASS" (first-line $ldd.stdout))
    } else {
        $results = (append-check $results "system glibc" "SKIP" "ldd not found")
    }

    let nv = (run-external $nu_exe "--version" | complete)
    if $nv.exit_code == 0 {
        $results = (append-check $results "nushell version" "PASS" ($nv.stdout | str trim))
    } else {
        $results = (append-check $results "nushell version" "WARN" (first-line $nv.stderr))
    }

    print "TJJ / Nushell doctor"
    print $"user=($user) uid=($uid) home=($home)"
    print ""
    for r in $results {
        print $"($r.status)  ($r.name): ($r.detail)"
    }
    print ""
    let passed = ($results | where status == "PASS" | length)
    let warned = ($results | where status == "WARN" | length)
    let failed = ($results | where status == "FAIL" | length)
    let skipped = ($results | where status == "SKIP" | length)
    print $"summary: ($passed) passed, ($warned) warnings, ($failed) failed, ($skipped) skipped"
    if $failed > 0 { exit 1 }
}
