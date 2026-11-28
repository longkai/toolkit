# SSH 配置

两台 Mac 和 iPhone 上的 Rex 共用一把 Ed25519 key。私钥和共享配置放在
iCloud 云盘，本仓库只放公开的恢复步骤。

文中 `<alias>` 指 `~/.ssh/config` 里的 `Host` 名。

## iCloud 目录

```
iCloud Drive/ssh/
├── config          # 软链到 ~/.ssh/config
├── id_ed25519      # 带 passphrase 的私钥，拷贝到 ~/.ssh
├── id_ed25519.pub  # 可选，方便在手机上复制
└── devices.md      # 安装记录，只放 iCloud
```

在 Finder 中对 `iCloud Drive/ssh` 选择“始终下载”，防止 `config` 变成
`.icloud` 占位符后 ssh 读不到配置。

## 规则

- 私钥不提交、不分享。
- 私钥必须带 passphrase。passphrase 存 Apple Passwords app，不放 iCloud。
- 不同步 `known_hosts` 和 `agent/`，它们属于机器本地。
- `~/.ssh/config` 含主机地址、端口、用户名；真实主机配置不要进公开 repo。
- 只备份 `id_ed25519`。公钥可以随时从私钥重新导出。

## 新 Mac 恢复

以下命令在同一个 shell 中执行。已有 `config` 或 `id_ed25519` 时先备份。

1. 定义 iCloud 路径。

   ```sh
   ICLOUD="$HOME/Library/Mobile Documents/com~apple~CloudDocs/ssh"
   ```

2. 软链配置，拷贝私钥。

   ```sh
   mkdir -p ~/.ssh && chmod 700 ~/.ssh
   ln -sfn "$ICLOUD/config" ~/.ssh/config
   install -m 600 "$ICLOUD/id_ed25519" ~/.ssh/id_ed25519
   ```

3. 加载到 agent 和 Keychain。

   ```sh
   ssh-add --apple-use-keychain ~/.ssh/id_ed25519
   ```

4. 验证指纹和连接。

   ```sh
   ssh-keygen -lf ~/.ssh/id_ed25519
   ssh -T git@github.com
   ssh -v <alias> exit 2>&1 | grep 'Server accepts key'
   ```

## 公钥导出与免密登录

`.pub` 丢失或不在手边时，从私钥重新导出：

```sh
ssh-keygen -y -f ~/.ssh/id_ed25519 > ~/.ssh/id_ed25519.pub
```

装到 GitHub：

```sh
gh ssh-key add ~/.ssh/id_ed25519.pub --title "kennylong@unified"
```

装到服务器：

```sh
ssh-copy-id -i ~/.ssh/id_ed25519.pub <alias>
```

没有 alias 时，把 `<alias>` 换成 `-p <port> <user>@<host>`。
`ssh-copy-id` 不可用，或只能用现有 key 登录时：

```sh
cat ~/.ssh/id_ed25519.pub | ssh <alias> \
  'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys'
```

装完后按“新 Mac 恢复”第 4 步验证实际使用的 key。

注意：

- 只上传 `.pub`，私钥不上传、不粘贴。
- `ssh-copy-id` 会追加内容，重复执行可能产生重复行；先检查 `authorized_keys`。

## iPhone（Rex）

打开 **Remote Hosts → SSH Key → Import**，选择
`iCloud Drive/ssh/id_ed25519`。输入一次 passphrase，开启 Face ID。

## 轮换 key

1. 生成新 key：

   ```sh
   ssh-keygen -t ed25519 -a 100 -C "kennylong@unified" -f ~/.ssh/id_ed25519_new
   ```

2. 按“公钥导出与免密登录”把新公钥装到 GitHub 和所有服务器（对照
   `devices.md`）。
3. 用新 key 替换 iCloud 中的 `id_ed25519`，在每台 Mac 上重做“新 Mac
   恢复”第 2–4 步，Rex 重新导入。
4. 所有设备验证通过后，从 GitHub 和各服务器删除旧公钥。
5. 更新 `devices.md` 中的指纹。

## 排障

- **ssh 卡住**：`ssh -G <alias>` 查看实际 hostname 和 port；端口错误会静默挂起。
- **配置不生效**：ssh 取第一个读到的值，具体 `Host` 块要放在 `Host *` 前面。
- **配置读不到**：确认 iCloud 的 `ssh/` 已下载，`config` 不是 `.icloud` 占位符。
- **Agent**：`ssh-add -l` 查看已加载 key；`ssh-add -D` 清空。
- **服务器端**：`journalctl -u ssh` 或 `/var/log/auth.log` 的 `Accepted publickey`
  行包含实际使用的指纹。
