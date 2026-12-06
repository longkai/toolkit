# Agent Instructions

## Before every commit

1. Review the staged diff, the unstaged diff, and every untracked file for
   secrets: API keys, tokens, private keys, passwords, internal hostnames or
   IPs, and personal data.
2. Run a secret scan when a scanner is available.
3. If a secret is found, stop. Report the file and line, but never print the
   secret value. Do not commit.

## Pre-commit secret scan

This repository uses a gitleaks pre-commit hook. Enable it once per clone:

```sh
brew install gitleaks
git config --local core.hooksPath .githooks
```

The hook scans staged content and blocks the commit when a secret is found.
`git commit --no-verify` bypasses it; use that only for a false positive you
have checked. New machines restored with `bootstrap.nu` enable the hook
automatically when `gitleaks` is installed.
