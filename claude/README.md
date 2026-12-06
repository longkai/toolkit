# Claude Code Footer Mod (context-footer)

> This file covers the two mods. See [settings.json](settings.json), [navigation](navigation.md), and [Rex auto-resume](rex-resume.md) for the rest of the setup.

Shows the current model, context usage, and cache hit rate in the Claude Code prompt footer:

```text
auto mode on · 🤖 deepseek · ☂️ 61% · 🎯 98% · ⚡️ 52t/s
```

- The weather emoji tracks context usage: <25% ☀️, 25–49% ☁️, 50–74% ☂️, 75–89% ⛈️, ≥90% 🚨.
- `🎯` appears only when the session has at least 100k input tokens and its cache hit rate falls below 90%; a healthy session hides it.
- `⚡️` shows the last main turn's average output speed: its output tokens over the turn's wall-clock time.
- Colors use Claude Code theme keys (`success`, `warning`, `error`, `suggestion`) and follow the active theme.
- The footer shows every item while one row has room, mode labels included. When one row is too tight, it sheds the mode labels and then the context percentage; after that it tightens the emoji spacing and drops the robot icon, then the cache rate, and only then folds onto two rows or drops more items. At 100 columns or fewer the row starts at the left edge, under the prompt hint.

## Requirements

- Claude Code ≥ 2.1.287 (mods).
- The terminal or Desktop surface; wrappers that forward arguments work too.

## Install

If you symlink `settings.json` (see [See also](#see-also)), it already declares the GitHub marketplace and enables the plugins. Claude Code registers the marketplace from the root `.claude-plugin/marketplace.json` and downloads the enabled plugins on first launch; skip this manual setup.

The commands below add the repository root as a local directory marketplace for development. Do not register a second marketplace with the same name.

From the repository root:

```bash
CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
ln -sfn "$PWD" "$CONFIG_DIR/mods"
claude plugin marketplace add "$CONFIG_DIR/mods"
claude plugin install context-footer@kennylong-mods --scope user
claude plugin install model-effort@kennylong-mods --scope user
```

Substitute your wrapper for `claude` in the commands above.

To try it without installing:

```bash
claude --plugin-dir "$PWD/claude/mods/context-footer"
```

Restart Claude Code or run `/reload-plugins` in a session after installing.

## Load directly from the repo (development)

For mod development, load the repository directory directly so saved edits apply without reinstalling:

```bash
export CLAUDE_CODE_PLUGIN_DIRS="$PWD/claude/mods/context-footer"
```

Or set it in `$CONFIG_DIR/settings.json`:

```json
{
  "env": {
    "CLAUDE_CODE_PLUGIN_DIRS": "/absolute/path/to/toolkit/claude/mods/context-footer"
  }
}
```

This is an absolute path; update it if the repository moves. Separate multiple directories with `:`. The environment change requires restarting Claude Code. Plugins loaded through `--plugin-dir` reload their hooks module when you save; if that does not happen, run `/reload-plugins`.

Use the `settings.json` variant only for a bare Claude Code development session. If your wrapper sets `CLAUDE_CODE_PLUGIN_DIRS`, prefer the marketplace install: a value in `settings.json` replaces the wrapper's own value.

## Data sources

- `$.session.usage()`: context tokens, window, and percentage.
- The `usage` field of `turn.complete`: cache read, cache creation, and input tokens.
- `$.session.model()`: the current model name.
- Cache totals persist per session in `$.store`; the first load seeds them from the transcript (last 4 MiB).
- No network requests; the transcript is read-only.

## Customize

Edit `hooks/context-footer.mjs`:

- `weatherIcon(percent)`: weather thresholds and emoji.
- `ctxColor` / `cacheColor`: color thresholds.
- `footerSegments(...)`: emoji, order, and fields; `footerLayout(...)`: what a narrow terminal drops.
- `SHOW_TOKENS`: set it to `true` to show the `🎟️ used/window` counts again (off by default).
- `shortModel` / `short`: model and token formatting.

Run `/reload-plugins` after editing. A plugin installed from a directory marketplace loads in place from this repository, so edits apply at the next session start or `/reload-plugins`. Run the tests with `claude plugin test claude/mods/context-footer`.

# Effort Mod (model-effort)

Sends `max` for every `deepseek` model, subagent requests included. Other models use the level `/effort` picked for them, or Claude Code's own default (for example `medium` for Opus 5.5, `high` for Opus 5).

Settings cannot hold `max`: `effortLevel` and `modelSettings.<model>.effortLevel` accept `xhigh` at most, so the mod sets it on the request instead.

Edit `RULES` in `hooks/model-effort.mjs` to change the models or the level. The first matching rule wins. Run the tests with `claude plugin test claude/mods/model-effort`.

The footer shows the level of each model's last main request, kept across sessions. A model's first session shows it after its first request.

## See also

- [settings.json](settings.json): full personal settings. Model/plugin keys are environment-specific; it also enables gopls-lsp, code-simplifier, and feature-dev. Back up or merge an existing settings file, then symlink it to `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`.
- [CLAUDE.md](CLAUDE.md): global user instructions. Symlink it to
  `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/CLAUDE.md`:

  ```sh
  ln -sfn "$PWD/claude/CLAUDE.md" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/CLAUDE.md"
  ```
- [Claude Code navigation](navigation.md): transcript, rewind, and session shortcuts.
- [Rex auto-resume for a Claude Code wrapper](rex-resume.md): resume a wrapped Claude Code session after a Rex server restart.
