# Rex 配置

本仓库维护的 [Rex](https://www.superlogical.com/rex/) 配置。`init.lua` 是唯一来源，软链到 Rex 的默认配置路径。

[English](README.md)

## 安装

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
mkdir -p "$config_dir"
ln -sfn <repo>/rex/init.lua "$config_dir/init.lua"
```

修改后校验并重载：

```sh
REX_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua" rex config check
rex config reload
```

如果运行中的 app 还在用旧 keymap，在命令面板里执行 **Reload Config**（`Cmd+Shift+P`），或重启 Rex。

## 升级

server 可能是包管理器安装，也可能是 `/usr/local/bin/rex` 的 tarball 安装。
Mac app 的 **Update Server** 只更新本机 bundled server，不会升级远程 host。
检查通道、备份和重启步骤见 [升级 Rex Server](upgrade_zh.md)。

在有本仓库 Nushell 配置的机器上，可以通过 SSH 安装、升级或重启远程 server：

```nu
rex server-upgrade <ssh-host> --dry-run      # 自动检测 package 或 tarball
rex server-upgrade <ssh-host>                # stable 通道并重启
rex server-upgrade <ssh-host> --method package
rex server-upgrade <ssh-host> --method tarball
rex server-upgrade <ssh-host> --no-restart   # 只升级，不重启
rex server-restart <ssh-host>                # 只重启
```

`--method auto`（默认）检测到包安装时走包升级，否则回退到 tarball。package 模式
运行官方 install.sh 时不加 `--tarball`，并重启用户级 systemd unit；tarball 模式
使用 `/usr/local/bin/rex`。同一台机器不要混装：切到 package 后删除
`/usr/local/bin/rex` 和 `rex-open`。

这些命令走 SSH，不走 Rex client 连接：可以在还没装 Rex 的机器上直接安装，也能在
远程 server 挂掉时使用；Mac app 的 Add Remote Host 仍然要求 server 已经在运行。
升级命令默认会把 `~/.local/state/rex/servers` 备份到 `~/rex-backups`。
重启会终止所有 session 里的程序，Rex 会按 resume 记录/规则恢复其中的程序；
非交互执行加 `--yes`。请在目标 server 之外的普通终端里运行，不要在该 server 的
Rex pane 里运行。这些命令不经过 Mac app 的 **Update Server**。

## 配置说明

`init.lua` 只补充 Rex 默认值之外、且实际需要的绑定：

```lua
rex.bind("ctrl+cmd+=", "pane.balance")
```

- `Ctrl+Cmd+=`：均分分屏。Rex 的 `pane.balance` 没有默认键，这个组合与 Ghostty 上游默认一致；
  本仓库的 `ghostty/config` 另外绑了 `Cmd+Shift+E`；Ghostty 的 keybind 是叠加的，两个都能用。
- `Cmd+K` 保持 Rex 默认的 session picker，不改成清屏。
- 命令间跳转用 Rex 默认的 `Cmd+Up` / `Cmd+Down`；`Shift+Cmd+Up/Down` 保留给上/下分屏。

## 快捷键速查

### 分屏 / Pane

| 快捷键 | 作用 |
|---|---|
| `Cmd+D` | 向右分屏 |
| `Shift+Cmd+Up` | 向上分屏 |
| `Shift+Cmd+D`、`Shift+Cmd+Down` | 向下分屏 |
| `Shift+Cmd+Left/Right` | 向左/右分屏 |
| `Cmd+Enter` | 自动选择方向分屏 |
| `Shift+Cmd+Enter` | Zoom 当前 pane |
| `Alt+Cmd+Enter` | 当前 pane 浮动 |
| `Alt+Cmd+M` | 最小化浮动 pane |
| `Alt+Shift+Cmd+Enter` | 最小化所有浮动 pane |
| `Alt+Shift+Cmd+Arrows` | 移动 pane |
| `Cmd+W` | 关闭 pane → tab → 窗口 |
| `Ctrl+Cmd+=` | 均分分屏（本仓库配置） |

### Tab / Session / Window

| 快捷键 | 作用 |
|---|---|
| `Cmd+T` | 新建 tab |
| `Alt+Cmd+W` | 关闭 tab |
| `Cmd+1` … `Cmd+9` | 跳到第 N 个 tab |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | 下一个 / 上一个 tab |
| `Shift+Cmd+]` / `Shift+Cmd+[` | 下一个 / 上一个 tab |
| `Alt+Cmd+[` / `Alt+Cmd+]` | 在 pane/tab 历史中后退 / 前进 |
| `Cmd+N` | 新建窗口 |
| `Shift+Cmd+W` | 关闭窗口 |
| `Ctrl+Cmd+F` | 全屏切换 |
| `Shift+Cmd+N` | 新建 session |
| `Cmd+K` | Session picker |
| `Cmd+R` | 刷新 sessions |
| `Alt+Shift+Cmd+N` | 在指定 host 上新建 session |

`Navigate Back`（`client.navigate.back`）回到之前所在的 pane，可跨 tab / session，连按可继续后退；
`Navigate Forward`（`client.navigate.forward`）反向操作。preview.34 用这两个动作取代了旧的
“Go to Recent”（`Cmd+'`）命令，当前版本没有两个最近 tab 之间的单键切换；需要先看清目标再跳时，
用 `Cmd+P`（Go to Anything）。

### 滚动 / 查找 / 复制

| 快捷键 | 作用 |
|---|---|
| `Cmd+Up` / `Cmd+Down` | 上一条 / 下一条 shell 提示符 |
| `Shift+Cmd+C` | 进入 copy mode |
| `/` | 在 copy mode 中搜索 |
| `y` | 复制选区并退出 copy mode |
| `Esc` / `q` | 退出 copy mode |
| `Cmd+F` | 打开查找 |
| `Cmd+G` / `Shift+Cmd+G` | 下一个 / 上一个匹配（仅查找栏内） |
| `Cmd+Y` | Quick Look 预览 |

Copy mode 是 vi 风格，不是完整 Vim：`y` 只复制当前选区，所以要先选。
`Shift+V` 再 `y` 等价于 Vim 的 `yy`，`Shift+D` 等价于 `y$`。

| 按键 | 作用 |
|---|---|
| `v` / `Shift+V` / `Ctrl+V` | 字符 / 行 / 块选择 |
| `Shift+D` | 从光标复制到行尾，不需要选区 |
| `/pattern` 回车 | 光标跳到匹配处，不会自动选中 |
| `y` / `Enter` | 复制选区并退出 copy mode |

yank 写入客户端的系统剪贴板。Rex 没有默认粘贴键，用命令面板的 **Paste into Pane**，
或把 `cmd+v` 绑到 `pane.paste`。

### App

| 快捷键 | 作用 |
|---|---|
| `Shift+Cmd+P` | 命令面板 |
| `Cmd+P` | Go to Anything |
| `Shift+Cmd+G` | Go to Directory |
| `Ctrl+Cmd+I` | Insert Path… |
| `Cmd+,` | Settings |
| `Cmd+/` | 侧栏开关 |
| `Cmd+.` | Activity 开关 |
| `Cmd+=` / `Cmd+-` / `Cmd+0` | 字号增大 / 减小 / 重置 |

`Insert Path`（`Ctrl+Cmd+I`）从当前 pane 的目录开始，列表以文件为主；要插入目录路径就直接键入。
`Go to Directory`（`Shift+Cmd+G`）是在新 tab 打开目录，不插入路径。

全局 show/hide 用 app 自己的快捷键：`Cmd+Shift+P` → **Change Shortcut…** → **Toggle Visibility**。它不在 `init.lua` 里，因为 `rex.bind` 只在 Rex 前台时生效。

### Hosts

`Switch Host`（`client.host.switch`）**没有默认快捷键**。如果经常在本地/远程 host 之间切换，可以自己绑一个：

```lua
rex.bind("ctrl+cmd+h", "client.host.switch")
```

`Alt+Shift+Cmd+N` 是在指定 host 上新建 session；`Cmd+K` 切换的是 session，不是 host。

### 可选自定义绑定（当前未启用）

```lua
rex.bind("ctrl+cmd+r", "client.config.reload")
rex.bind("cmd+a", "pane.select_all")
```

## 重启前的历史

Rex server 重启会恢复 session 布局和工作目录；终端 scrollback 不会回放。
Rex 1.0+ 会按 resume 记录/规则恢复程序，其他程序只回来一个 shell。
用本目录的脚本保存和回放历史（需要 `bash` 和 `jq`）：

```sh
rex/history-capture.sh [SESSION]         # 重启前
rex/history-replay.sh <dir> [SESSION]    # 重启后
```

`history-capture.sh` 会在 `${XDG_STATE_HOME:-~/.local/state}/rex/history` 下生成带时间戳的目录：

- 每个 block 都有 `.txt` 和 `.html` 快照；
- primary screen 上的 block（普通 shell、普通命令输出）额外生成 `.vt`，回放时能恢复完整
  scrollback 和颜色；
- alternate screen 的程序（vim、htop、Claude Code）不生成 `.vt`，因为把它们的转义序列
  `cat` 回新 pane 会串屏。

`history-replay.sh` 会为每个 capture 在后台开一个 tab，把内容 `cat` 进去。TUI 只回放文本快照；
完整上下文用 `.html` 或 `claude --resume`。运行中的程序不会重启。

## 设备间传文件

**client → server**

- 把 Finder 里的文件直接拖到 Rex pane 上，Rex 会传到 server，并把路径打进当前光标。
- 或用命令面板（`Shift+Cmd+P`）里的 **Insert File…** / **Insert Photo…**；没有默认快捷键。
- 文件落在 server 的 uploads 临时目录，会被清理；要保留就 `mv` 到项目目录。

**server → client**

- Quick Look（`Cmd+Y`）预览鼠标下的文件或 URL。如果能拉取远端路径，用 Quick Look 的分享按钮
  保存；远端路径是否支持取决于 Rex app 和 server 版本。
- 当前 app 没有通用的 **Download** action；可靠/批量传输用 `scp` / `rsync`：

```sh
scp devcloud:/path/to/file ~/Downloads/
rsync -avP devcloud:/path/to/dir/ ~/Downloads/dir/
```

- 手机/浏览器：server 上 `python3 -m http.server 8000`，client 上 `rex forward open 8000`。

## 设置备份（macOS）

`init.lua` 跟着 repo 走；GUI 设置不在里面。Rex 把它们存在二进制的
`~/Library/Preferences/com.superlogical.rex.plist`（domain
`com.superlogical.rex`）。

旧机器备份（放在仓库外）：

```sh
defaults export com.superlogical.rex ~/rex-settings.plist
```

新机器先退出 Rex，再恢复：

```sh
defaults import com.superlogical.rex ~/rex-settings.plist
# 重新打开 Rex；如果还是旧值，再跑：
killall cfprefsd
```

以文本方式查看：

```sh
defaults read com.superlogical.rex
plutil -p ~/Library/Preferences/com.superlogical.rex.plist
```

不要把完整的 plist 提交到公开仓库：里面可能有 Tailscale、SSH agent、remote host、账号等信息。放在私有位置，或者只提取外观相关的 key 用 `defaults write`。不想搬 plist 的话，就按下面对照表手动重设。

## Ghostty 外观在 Rex 里的位置

Rex 不读 Ghostty 配置，外观在 Settings 里：

| Ghostty | Rex Settings |
|---|---|
| `theme` | Themes > Light Mode / Dark Mode；Interface > Appearance > Color scheme |
| `font-family`、`font-size` | Terminal > Typography |
| fallback fonts、ligatures、smoothing | Terminal > Advanced Font Settings |
| `adjust-cell-height` | Terminal > Typography > Line height |
| `window-padding-x/y` | Interface > Padding |
| `background-opacity`、`background-blur` | Interface > Appearance > Use glass for panes |
| `window-colorspace = display-p3` | Terminal > Colors > Use Display P3 color space |
| `minimum-contrast` | Terminal > Colors > Improve text contrast |
| `macos-option-as-alt` | Terminal > Keyboard > Option key |
| `cursor-style`、`cursor-style-blink` | Terminal > Cursor |
| `copy-on-select` | Terminal > Selection > Copy on selection |
| `command` | Terminal > Shell > Startup command |
| `notify-on-command-finish` | Notifications > Program Activity（需要 OSC 7501） |
| `unfocused-split-opacity` | Interface > Active Pane > Fade inactive panes |
| `equalize_splits` | `init.lua` 里的 `Ctrl+Cmd+=` |

Rex 没有对应项：

- 数值化的背景透明度、`background-opacity-cells`、`alpha-blending`
- `macos-titlebar-style`、`macos-window-shadow`、`resize-overlay-position`
- `window-padding-balance`、`middle-click-action`、`clipboard-trim-trailing-spaces`
- `mouse-hide-while-typing`、`confirm-close-surface`
- `window-save-state`、`window-inherit-working-directory`、`window-inherit-font-size`

通知使用 OSC 7501 program status 协议；Claude Code 集成在 **Settings > Integrations > Coding Agents** 里开启。
