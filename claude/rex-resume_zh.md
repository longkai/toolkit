# Rex 自动恢复 Claude Code Wrapper 会话

Rex server 重启后，Rex 可以恢复 Claude Code 会话。通过 wrapper 启动 Claude Code 时，内层
`claude` 的 resume record 会被标记为 `wrapped`，Rex 不会自动恢复。用一条 Rex detect rule
恢复 wrapper，就能保留它的 gateway 和模型。

本文用 “wrapper” 指代这个启动器；示例里的 `<wrapper>` 是它的绝对路径，按实际安装替换。

## 前提

- Rex server 以非 root 用户运行；root server 会关闭 program resume。
- Rex 支持 detect rule（有 `program_resume_records`）。
- server 上安装了 Claude Code wrapper。

## 原理

- wrapper 是前台进程，内层 `claude` 跑在它下面。
- Rex 的 SessionStart hook 可能上报内层 `claude`；Rex 把这条 record 标成 `wrapped`。
- detect rule 匹配无参数 wrapper，为 wrapper 生成 trusted record。Rex 优先使用 wrapper
  record，忽略内层 wrapped record。
- 重启时 Rex 在同一个 pane、同一个目录执行 `<wrapper> --continue`。

这条路径不依赖 hook；hook 由 `rex skill setup` 安装，detect rule 不依赖它。

## 配置

加到运行 wrapper 的账号的 Rex 配置，例如 `~/.config/rex/init.lua`：

```lua
rex.set("resume.trust.claude-wrapper", {
  command = { "node", "<wrapper>" },
  flags = { ["--continue"] = "drop" },
  run = { "<wrapper>", "--continue" },
  detect = true,
})
```

- `command` 是进程在进程列表里的样子。如果 wrapper 是 Node 脚本，第一个词是 `node`。
  用下面的命令查看实际值：

  ```sh
  rex block call -b <block> process
  ```

  读 `foreground.name`、`foreground.argv0` 和 `foreground.script`，把同样的值写进
  `command`，并把 `<wrapper>` 换成 wrapper 的绝对路径。
- `run` 是重启后 Rex 执行的固定命令，不能从旧命令行复制参数。`--continue` 恢复当前目录
  最近的会话。
- `flags` 把 `--continue` 设为 `drop`。rule 的 `command` 不含它，所以要列出才能匹配恢复
  后的命令行；`run` 已经带了它。设为 `keep` 会警告。
- reload 并检查：

  ```sh
  rex config reload
  rex config check
  ```

  `config check` 会列出 `claude-wrapper (init.lua:...)` 以及 command/run。

## 信任工作区

Claude Code 恢复时会询问是否信任目录。未信任时，恢复出来的 wrapper 会停在 trust 对话框。
以运行 wrapper 的账号，在目标工作区执行：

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

在启动该工作区的 agent 之前执行。如果 wrapper 设置了 `CLAUDE_CONFIG_DIR`，变量会指向它的
配置目录。也可以手动点一次 Yes，但状态要能保留到恢复后的会话。

## 验证

在 Rex pane 里正常启动 wrapper。在另一个 pane 查看这个 block 的 record：

```sh
rex block call -b <block> program_resume_records
```

trusted wrapper record 类似：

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

内层 `claude` 的 record 可能同时出现，带 `"untrusted_reason": "wrapped"`。Rex 会忽略它，
因为 wrapper record 是 trusted。

重启 server：

```sh
rex server stop
rex server start
```

wrapper 应回到同一个 pane、同一个目录，并继续最近的会话。

## 限制

- 只匹配无参数 wrapper。带 flag 启动时要把 flag 加进 `flags`；`run` 不能复制参数值。
- `--continue` 恢复当前目录最近的会话；一个目录/worktree 放一个 agent。
- 恢复的是程序，不恢复终端 scrollback。
- root server 会关闭 program resume；需要非 root server。
- 2026-12-03 在 Linux 上用 Rex preview.27 和 Node-based Claude Code wrapper 验证。
