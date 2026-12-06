# Rex Auto-Resume for a Claude Code Wrapper

Rex can restore a Claude Code session after a Rex server restart. A wrapper that starts
Claude Code as a child process is marked `wrapped`; Rex does not resume the inner `claude`
record. A Rex detect rule can resume the wrapper instead and keep its gateway and model.

This page uses "wrapper" for the launcher. The examples use `<wrapper>` for its absolute
path; replace it with the path on your server.

## Requirements

- A non-root Rex server. Rex disables program resume when the server runs as root.
- Rex with detect rules (`program_resume_records` is available).
- The Claude Code wrapper installed on the server.

## How it works

- The wrapper is the foreground process. The inner `claude` runs under it.
- The Rex SessionStart hook may report the inner `claude`; Rex marks that record `wrapped`.
- The detect rule matches the no-argument wrapper command and gives the wrapper a trusted
  record. Rex prefers the wrapper record over the wrapped inner record.
- On restart, Rex runs `<wrapper> --continue` in the same pane and directory.

The hook is optional for this path. The hook comes from `rex skill setup`; the detect rule
does not rely on a report.

## Configure

Add this to the Rex config of the account that runs the wrapper, such as
`~/.config/rex/init.lua`:

```lua
rex.set("resume.trust.claude-wrapper", {
  command = { "node", "<wrapper>" },
  flags = { ["--continue"] = "drop" },
  run = { "<wrapper>", "--continue" },
  detect = true,
})
```

- `command` is how the process appears. If the wrapper is a Node script, the first word is
  `node`. Check a running agent block with:

  ```sh
  rex block call -b <block> process
  ```

  Read `foreground.name`, `foreground.argv0`, and `foreground.script`. Use the same values
  in `command`, with the wrapper's absolute path in place of `<wrapper>`.
- `run` is what Rex starts after a restart. It is fixed; it cannot copy arguments from the
  old command. `--continue` resumes the most recent conversation in the directory.
- `flags` lists `--continue` as `drop`. The rule command omits it, so the flag must be
  listed to match the resumed command line. `run` already contains it. `keep` produces a
  warning for a rule with `run`.
- Reload and check:

  ```sh
  rex config reload
  rex config check
  ```

  `config check` lists `claude-wrapper (init.lua:...)` with the command and run line.

## Trust the workspace

Claude Code asks for folder trust when a session resumes. Without trust, the resumed
wrapper stops at the trust dialog. Add the workspace to the wrapper's Claude Code state, as
the account that runs the wrapper:

```sh
f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.claude.json"
[ -f "$f" ] || echo '{}' > "$f"
tmp=$(mktemp)
if jq -e --arg p "$PWD" '.projects[$p].hasTrustDialogAccepted = true' "$f" > "$tmp"; then
  install -m 600 "$tmp" "$f"
else
  echo "failed to update $f; left unchanged" >&2
fi
rm -f "$tmp"
```

Run this in the workspace before you start the agent. If the wrapper sets
`CLAUDE_CONFIG_DIR`, the variable already points at its config directory. You can also
accept the trust dialog once; the state must survive into the resumed session.

## Verify

Start the wrapper normally in a Rex pane. In another pane, list the block's resume records:

```sh
rex block call -b <block> program_resume_records
```

A trusted wrapper record looks like this:

```json
{
  "program": "<wrapper-name>",
  "source": "detected",
  "chosen": true,
  "trusted": true,
  "rule": "claude-wrapper",
  "command": ["<wrapper>", "--continue"]
}
```

The inner `claude` record may also appear with `"untrusted_reason": "wrapped"`. Rex ignores
it because the wrapper record is trusted.

Restart the server:

```sh
rex server stop
rex server start
```

The wrapper should return in the same pane and directory and continue the latest
conversation.

## Limits

- Only a no-argument wrapper matches. If you start it with flags, list them in `flags`;
  `run` cannot copy values from the old command line.
- `--continue` resumes the latest conversation in the directory. Use one agent session per
  directory or worktree.
- Rex restores the program, not the terminal scrollback.
- A root server disables program resume. This setup needs a non-root server.
- Tested on 2026-12-03 with Rex preview.27 and a Node-based Claude Code wrapper on Linux.
