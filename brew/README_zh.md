# Homebrew 跨平台同步

在多台 macOS / Linux 机器之间同步**显式安装**的 Homebrew 软件。Brewfile 是唯一真源；依赖由 Homebrew 自动解析，既不记录也不删除；不锁定版本。

[English](README.md)

## 工作方式

`brew sync` 五步：

1. 在任何会改动环境的 `brew` 命令之前，快照 `brew list --installed-on-request`（macOS 还包括 `brew list --cask`）。
2. `git pull --rebase` 拉取 Brewfile 分支。
3. 把上次同步后新装的包追加到对应 Brewfile（共享或平台专属），commit/push。只记录显式安装的包，依赖不记录。
4. `brew bundle install`（安装 + 升级），然后只卸载“上次 Brewfile 有、这次被显式删除”的包。
5. `brew cleanup` 清理旧版本/缓存，更新本机 baseline。

本机状态在 `$XDG_STATE_HOME/brew-sync`（默认 `~/.local/state/brew-sync`），不是仓库文件。

明确不使用：`brew bundle cleanup`（会删除 Brewfile 补集）、记录依赖、版本锁定、按“包不存在”自动删除。

## 源文件布局

Brewfile 放在独立的 `brew-state` 分支，用单独 worktree 检出：

```sh
git fetch origin brew-state
git worktree add ~/.local/share/brew-sync/repo brew-state
```

如果分支还不存在（第一台机器）：

```sh
mkdir -p ~/.local/share/brew-sync
git worktree add --orphan -b brew-state ~/.local/share/brew-sync/repo
cp brew/Brewfile brew/Brewfile.macos brew/Brewfile.linux ~/.local/share/brew-sync/repo/
git -C ~/.local/share/brew-sync/repo add .
git -C ~/.local/share/brew-sync/repo commit -m 'init brew-state'
git -C ~/.local/share/brew-sync/repo push -u origin brew-state
```

`brew/sync.nu` 在真实 sync 或安装 timer 时，如果 worktree 不存在，会从
`origin/brew-state` 自动创建；`brew plan` 仍然只读，只报告缺失。只有需要换路径时才设置 `BREW_SYNC_REPO`。

`main` 上的这些 Brewfile 只作为首次 bootstrap 的种子。worktree 建好后，编辑 worktree；`main` 下 `brew/` 的副本不被 `brew sync` 使用，不要改。

## 平台文件

| 文件 | 内容 | 生效平台 |
|------|------|----------|
| `Brewfile` | 共享 formula + 按平台加载子文件 | macOS 和 Linux |
| `Brewfile.macos` | macOS 专属 formula + cask | macOS |
| `Brewfile.linux` | Linux 专属 formula | Linux |

`Brewfile` 是 Ruby，只加载当前平台文件。cask 仅 macOS；Linux 完全看不到 `Brewfile.macos`。

`brew sync` 收录新 formula 时会读取 `brew info --json=v2` 的 OS requirements：要求 `macos` 或 `linux` 的 formula 写入对应平台文件；没有 OS 要求的写入共享 `Brewfile`。新 cask 总是写入 `Brewfile.macos`。

## 手动管理的条目

在 `Brewfile` 旁边放一个 `Brewfile.ignore`，语法和 Brewfile 一样：

```ruby
# Manual-only packages: never install, upgrade, prune, or record them.
cask "wireshark-app"
# brew "some-tool"
```

ignored 条目不会自动收录、不会由 `brew bundle install` 安装/升级、不会 prune，也不会被 `record-uninstall` 处理。条目可以继续留在 Brewfile 里；脚本会给 bundle 设置 `HOMEBREW_BUNDLE_BREW_SKIP` / `HOMEBREW_BUNDLE_CASK_SKIP`。ignored 包不会因为“不在 Brewfile 里”或出现在 ignore 文件里而被删除。

ignore 文件放在 `brew-state` 分支，是共享文件，不是 per-machine 文件。修改后要 commit/push；ignored 包请手动升级。

## 命令

```nu
brew sync                   # 应用 Brewfile
brew plan                   # 只读计划（brew sync --dry-run）
brew sync --install-timer   # 安装/更新用户定时器后退出
brew sync --uninstall-timer # 卸载用户定时器后退出
brew uninstall PKG          # 卸载 + 删除 Brewfile 条目 + commit/push
```

`help brew sync`、`help brew plan`、`help brew record-uninstall` 会列出完整参数、默认值和示例；这些帮助来自 `nushell/scripts/brew.nu` 和 `brew/sync.nu` 里的 Nushell 文档注释。

- `brew install X`：下一次 `brew sync` 自动收录。
- `brew uninstall X`、`brew remove X`、`brew rm X`：在 Nu 中被拦截；先执行真正的卸载，成功后删除声明并推送。其他 `brew` 子命令仍走外部 Homebrew。用 `^brew uninstall X` 可绕过记录。
- 删除会传播：其他机器看到条目从 Brewfile 消失，只 prune 这个显式管理的条目。

临时包：不特殊处理。如果只想安装、不想记录，用 Homebrew 原生 `brew install --as-dependency X`；它不是 `installed_on_request`，`brew sync` 会忽略。

## cask

cask 只在 macOS 管理，写在 `Brewfile.macos`；新增 cask 用同样的快照/baseline 逻辑自动收录。cask 安装可能弹 sudo 或 GUI 交互；失败会让 `brew bundle install` 非零退出，本轮在 prune/state 保存前中止，下次重试。`mas` 不管理。

## 定时器

两个定时器都执行 `brew/sync.nu sync`，日常不需要手动跑。

在任一平台安装/卸载用户级定时器：

```nu
brew sync --install-timer
brew sync --install-timer --timer-interval 6hr
brew sync --uninstall-timer
```

不传 `--timer-interval` 时默认 1hr 一次；timer 按 interval 重复运行：Linux 激活后 5 分钟先跑一次，macOS 在第一个 interval 后运行。最小 `1min`。Linux 用 `OnActiveSec` + `OnUnitActiveSec`，带 10 分钟 jitter（更短的 interval 会按比例缩小）；macOS 用 `StartInterval`，没有原生 jitter。

timer 操作不会顺带执行 sync；安装是幂等的，卸载只删除 systemd unit / LaunchAgent，不动本地状态和 Brewfile。下面的手工步骤等价，便于检查或定制。

### Linux（systemd user timer）

```sh
# 1. 复制后在“已安装副本”里替换 __REPO__（不要改 tracked 文件）
mkdir -p ~/.config/systemd/user
cp brew/systemd/brew-sync.service brew/systemd/brew-sync.timer ~/.config/systemd/user/
$EDITOR ~/.config/systemd/user/brew-sync.service

# 2. 启用
systemctl --user daemon-reload
systemctl --user enable --now brew-sync.timer

# 3. 无头 / 无登录会话：
loginctl enable-linger "$USER"

# 日志
journalctl --user -u brew-sync -f
systemctl --user list-timers brew-sync.timer
```

service 有 30 分钟超时，日志进 user journal；脚本自己默认使用数据 worktree，并设置 `GIT_TERMINAL_PROMPT=0`；timer 有 10 分钟随机延迟，避免多台机器同时 push。

### macOS（launchd agent）

```sh
# 1. 复制后在已安装副本里替换 __NU__、__REPO__、__HOME__
cp brew/launchd/io.kennylong.brew-sync.plist ~/Library/LaunchAgents/
$EDITOR ~/Library/LaunchAgents/io.kennylong.brew-sync.plist

# 2. 加载
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.kennylong.brew-sync.plist

# 查看 / 日志
launchctl print gui/$(id -u)/io.kennylong.brew-sync | grep -i state
tail -f ~/Library/Logs/brew-sync.log
```

`__NU__` 必须是绝对路径（Apple Silicon `/opt/homebrew/bin/nu`，Intel `/usr/local/bin/nu`）；launchd 不会用 job 的 `PATH` 解析 `argv[0]`。

两个定时器都不能用 root 运行，Homebrew 拒绝 root。

## 限制

- `brew list --installed-on-request` 看不到来自未信任 tap 的 formula（例如本机的 `buf`、`dagger`、`kubelogin`）。需要时信任该 tap，或手动加入这些条目。
- 平台自动分类依赖 formula 显式声明 OS requirements。没有声明但实际只支持一个平台的 formula 会进共享 Brewfile；需要手动移到平台文件。
- cask 仅 macOS，可能弹 sudo/GUI 交互；安装失败会报告，但不会推进 baseline。
- `mas` 不管理：App Store 操作需要 Apple ID 登录，不适合无人值守同步。
- 不锁定版本；每台机器对齐到当前可用的最新版本。

## 状态与健康检查

本机状态在 `${XDG_STATE_HOME:-$HOME/.local/state}/brew-sync/state.json`，每台机器一份，不进 Git。

- `formulae` / `casks`：上一次成功同步时的 installed-on-request baseline
- `applied_formulae` / `applied_casks`：那次同步应用的 Brewfile 集合

`state.json` 缺失或过旧，通常说明上一次同步没有完整跑完；先看日志，不要手改。想看下一步会做什么，用只读的 `brew plan`。

日志：

```sh
# Linux
journalctl --user -u brew-sync -f
# user journal 不可用时：
systemctl --user status brew-sync.service

# macOS
tail -f ~/Library/Logs/brew-sync.log
launchctl print gui/$(id -u)/io.kennylong.brew-sync | grep -iE 'state|last exit'
```

一次健康的运行会以 `last exit code = 0`（或 `Result=success`）、日志里的 `INF|done.`、以及 `state.json` mtime 更新结束。

## 排查

- `refusing to write Brewfiles on branch main`：`brew-state` worktree 缺失或分支不对。真实 sync 或 `--install-timer` 会从 `origin/brew-state` 自动创建；`brew plan` 只读，只提示缺失。检查 `git -C <repo> worktree list`。
- `brew bundle` 卡在需要 sudo/GUI 的 cask：把它加入 `Brewfile.ignore`，Brewfile 条目可留可删，然后手动升级。timer 不会再碰它。
- Linux timer 不触发：看 `systemctl --user list-timers`；无头机器执行 `loginctl enable-linger "$USER"`。
- macOS timer 不触发：LaunchAgent 需要 GUI 登录会话；看 `launchctl print` 和日志文件。
- 两台机器同时记录不同包导致 push/rebase 冲突：按普通 Git 冲突处理；目前没有自动 retry/recompute。
- `casks` 比 `applied_casks` 多：多出来的是手动安装或未声明的 cask，`brew sync` 不会动它们。
- `brew cleanup` 报权限 warning：Homebrew 拥有的缓存可能清理失败，属于非致命问题，同步会继续并成功结束。

## 失败行为

- push 失败留下的本地 commit，会在下一次 sync 开始时补推。
- `git pull` 或 `brew bundle install` 失败时，本轮停止且不推进 baseline；下次重试。显式 prune 失败只记录警告，不阻塞本轮后续步骤。
- 冲突停止同步，按普通 Git 冲突解决。
- worktree 除 Brewfile 外必须干净；请使用独立 worktree。
- 每台机器有本地锁，避免同机并发 sync。

## 文件说明

```
brew/
├── sync.nu           # 五步同步 + record-uninstall（Nushell）
├── launchd/          # macOS LaunchAgent
└── systemd/          # Linux user service + timer
```

`Brewfile`、`Brewfile.macos`、`Brewfile.linux` 和可选的 `Brewfile.ignore` 的实时版本位于 `brew-state` 分支的 worktree。`main` 下 `brew/` 的副本只用于首次 bootstrap；worktree 建好后不要改。
