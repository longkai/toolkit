# 升级 Rex Server

Mac app 的 **Update Server** 只更新本机 bundled server，不会升级远程 Linux host。
远程 server 通过 SSH 用下面的方式升级。

有 Rex 包时优先用包管理器；包会同时更新 binary 和 systemd/login 服务。只有在发行版
没有 Rex 包、系统是镜像/容器，或需要固定某个 binary 时才用 tarball。同一台机器不要
混装两种方式。

## 1. 确认安装方式

包安装的 binary 通常在 `/usr/bin`；tarball 是 `/usr/local/bin/rex`。

```sh
readlink -f "$(command -v rex)"
dpkg-query -s rex 2>/dev/null | grep '^Status:'
rpm -q rex 2>/dev/null
```

如果包管理器拥有 Rex，就走包流程；如果只有 `/usr/local/bin/rex`，就走 tarball。
从 tarball 切到 package 后，确认包可用再删除 `/usr/local/bin/rex` 和
`/usr/local/bin/rex-open`，避免 PATH 混装。

## 2. 检查通道

Rex 发布 stable、preview、snapshot 三条通道。可以在 host 或工作站上查：

```sh
for channel in stable preview snapshot; do
  curl -4 -fsSL "https://blob.superlogical.com/api/releases/rex/$channel" |
    jq -r '"\(.channel) \(.version) \(.commit) \(.createdAt)"'
done
```

2026-12-06 查询结果：

| Channel | Version | Published |
| --- | --- | --- |
| stable | 1.0.1 | 2026-12-03 |
| preview | 1.0.2-preview.1 | 2026-12-04 |
| snapshot | 1.0.2-snapshot.3035 | 2026-12-05 |

preview 和 Mac preview client 对齐；不要把 preview client 和 snapshot server 混用。
除非测试 preview，否则用 stable。

## 3. 升级

### 包管理器（优先）

```sh
curl -fsSL https://pkgs.superlogical.com/rex/install.sh |
  sh -s -- --channel stable
```

脚本会识别 apt、dnf、zypper、pacman、apk 或 pkg，添加 Rex 仓库并升级包；unit 文件
也会随包更新。然后 reload 并重启用户级服务：

```sh
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
systemctl --user daemon-reload
systemctl --user restart rex.socket rex.service
```

没有 user systemd 的系统（容器、部分镜像）直接停启 server：

```sh
rex server stop
rex server start
```

FreeBSD 用包里自带的 rc.d 服务。

### Tarball

```sh
curl -fsSL https://pkgs.superlogical.com/rex/install.sh |
  sh -s -- --tarball --channel stable
```

只安装 `/usr/local/bin/rex`，不会更新系统服务。如果有 system 服务启动 Rex，需要把
服务指向 tarball，或者改用包安装。

手动安装固定版本：

```sh
# 从 release JSON 下载 rex-linux-amd64.tar.gz。
sha256sum rex-linux-amd64.tar.gz
# 和 release JSON 里的 sha256 对比。
tar -xzf rex-linux-amd64.tar.gz

cp -a /usr/local/bin/rex "/root/rex.$(rex version | awk 'NR==1{print $2}')"
install -m 0755 rex /usr/local/bin/rex
```

运行中的 server 会继续用旧 binary，直到停止。

### Nushell helper

在有本仓库 Nushell 配置的机器上：

```nu
rex server-upgrade <ssh-host> --dry-run
rex server-upgrade <ssh-host> --channel stable
rex server-upgrade <ssh-host> --method package
rex server-upgrade <ssh-host> --method tarball
rex server-upgrade <ssh-host> --no-restart
rex server-restart <ssh-host>
```

`--method auto` 优先检测包安装，否则回退 tarball。helper 走 SSH，不走 Rex client
连接，所以可以在还没装 Rex 的机器上安装，也能在 server 挂掉时救场。默认备份
`~/.local/state/rex/servers`，重启后对比 binary 和运行中 server 的版本。

## 4. 备份并重启

重启会恢复 session、tab、pane 布局及其工作目录；终端 scrollback 不会重放。
Rex Server 1.0 起，程序如果上报了 resume 记录或命中 resume 规则，会被重新拉起；
其他程序只会恢复成原目录下的普通 shell。root server 禁用 program resume。规则见
[Resume rules](https://www.superlogical.com/rex/docs/customize/resume-rules.md) 和
[Claude Code auto-resume](../claude/rex-resume.md)。

大版本升级前先备份 state。

systemd user 的 root personal server：

```sh
stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/rex-backups
systemctl --user stop rex.socket rex.service
tar -czf "/root/rex-backups/root-$stamp.tgz" -C /root/.local/state/rex servers
systemctl --user start rex.socket rex.service
```

用 `rex server start` 启动的非 root personal server：

```sh
stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /root/rex-backups
sudo -u <user> env HOME=<home> XDG_RUNTIME_DIR=/run/user/<uid> rex server stop
tar -czf "/root/rex-backups/<user>-$stamp.tgz" \
  -C <home>/.local/state/rex servers
sudo -u <user> env HOME=<home> XDG_RUNTIME_DIR=/run/user/<uid> rex server start
```

从外部 SSH 会话或 transient systemd unit 执行重启。在目标 server 自己的 pane 里执行，
重启会杀掉发起命令的进程。

## 5. 验证

```sh
rex version
rex server status
rex server status --json | jq -r '.rex_version, .api_revision, .pid'
readlink -f "/proc/$(pgrep -f 'rex server run' | head -1)/exe"
rex client ls
rex config check
```

CLI 和运行中的 server 版本应一致。Mac client 的版本可以不同；client 和 server 不要求
同号。

## 记录

### 2026-12-06：package host

- 用官方安装脚本把 Rex 包从 `0.1.0~preview.25` 升级到 `1.0.1`。
- 重启用户级 systemd socket/service 后，`rex server status` 报告
  `version: 1.0.1`、API revision 31。
- 删除了遗留的 `/usr/local/bin/rex` tarball，避免它遮蔽包安装的 binary。

### 2026-12-03：DevCloud

- 从 `0.1.0-preview.27` 升级到 `1.0.0-preview.2`。
- root server：systemd user `rex.service`，state 在 `/root/.local/state/rex`。
- 非 root server：自己 `rex server stop/start`，state 在该账号的 `~/.local/state/rex`。
- binary 备份：`/root/rex.preview.27`、`/root/rex.preview.23`。
- state 备份：`/root/rex-backups/root-20261203-151629.tgz`、
  `/root/rex-backups/kennylong-20261203-151629.tgz`。
- 升级脚本和日志：`/root/rex-upgrade-1.0.sh`、`/tmp/rex-upgrade-1.0.log`。
- 结果：CLI、两台 server 和 Mac client 都是 `1.0.0-preview.2`。
- 非 root server 的 Claude Code wrapper detect rule 重启后仍能恢复会话；root server 以 root
  运行，不能恢复程序。
