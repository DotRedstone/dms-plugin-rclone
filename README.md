# Rclone Monitor for DMS 2

A DankBar widget for Dux Shell 2.0 or newer. Track VFS write-back, current uploads and downloads, recent successes and failures, and local mount capacity. The same [rclone RC API](https://rclone.org/rc/) works across Google Drive, OneDrive, S3, WebDAV, SFTP and other backends.

## Install

Linux with DMS 2, curl, GNU coreutils (`df`, `timeout`) and `xdg-open` is required. The plugin monitors an existing rclone process. It does not start a mount or read rclone configuration files.

From this repository's root, install a development link under the default DMS configuration directory.

```sh
mkdir -p ~/.config/dms/plugins
ln -sT "$PWD" ~/.config/dms/plugins/rclone
dms ipc call plugin-scan scan
```

Enable **Rclone Monitor** in **Settings → Plugins**, then add it in **Settings → Bar**. Click the cloud to open the panel. For a dedicated mount, a sample command with a previously configured example remote is

```sh
mkdir -p ~/Cloud
rclone mount example: ~/Cloud --vfs-cache-mode writes --rc --rc-addr 127.0.0.1:5572
```

Keep RC on a trusted host. Its controls apply to the rclone process, and other local users may also reach a loopback listener. Use authentication on shared systems and HTTPS for remote access. See [rclone's RC options](https://rclone.org/rc/#rc). Enter the URL, optional Basic Auth username and password separately, then choose **Apply connection**. **DMS saves these values in plain text** in its plugin settings. The plugin sends credentials to curl on stdin, skips proxies and does not follow redirects.

## Reading the panel

- The default endpoint is `http://127.0.0.1:5572`. Use one VFS per endpoint. The local path (default `~/Cloud`) controls capacity and **Open folder** only. Multiple displays share one poller.
- Polling defaults to 1 second during transfers or write-back and 4 seconds when idle. Offline retries wait at least 10 seconds. Settings include both intervals, display mode and language (automatic, English or simplified Chinese).
- Uploads in `vfs/queue` and `core/stats` are matched by full name. Direction uses queue membership and local filesystem hints. Unmatched streams with no filesystem information are treated as reads. Remote-to-remote transfers appear separately. Progress is weighted by known active sizes. Queued countdowns indicate write-back eligibility, not completion time.
- The panel shows the latest 15 transfers reported by `core/transferred`, excluding checks. Last known records may remain visible offline. History stays in memory and is cleared on endpoint changes.
- Capacity uses `df -B1` at most once every 30 seconds. Select the exact mount point. Totals of 500 TiB or more hide the gauge because some backends return placeholder totals. Very large real quotas are also hidden.
- **Refresh cache** calls `vfs/forget`. Directory entries reload on subsequent access. The speed button sets `core/bwlimit` to the preset (default `5M`) or `off`. Turning it off clears the current process limit, including a limit set by another client.

Remove the widget and disable the plugin before uninstalling. For the symlink installation above, run `unlink ~/.config/dms/plugins/rclone` and rescan. Removing the widget leaves the mount and current bandwidth limit unchanged.

## 中文说明

在仓库根目录运行上方安装命令，进入 **设置 → 插件** 启用 **Rclone Monitor**，再到 **设置 → 顶栏** 添加组件。点击云朵即可查看上传队列、下载流、存储空间和最近 15 条传输记录。设置页可选简体中文、英文或跟随系统，支持调节传输与空闲轮询间隔、顶栏模式及限速预设。

每个 RC 地址应只对应一个 VFS。默认地址为 `http://127.0.0.1:5572`，挂载点为 `~/Cloud`。请使用实际挂载目录，避免读取其他文件系统的容量。大于等于 500 TiB 的容量会按不可靠配额隐藏。队列倒计时表示最早可写回的时间，方向与进度依据 RC 提供的字段推断。

在插件设置中分别填写地址和可选认证信息，点击**应用连接设置**。DMS 会明文保存凭据。共享主机建议配置认证，远程访问请使用 HTTPS。**刷新缓存**会清除 VFS 目录缓存，下次访问时重新读取。限速开关影响整个 RC 进程，关闭时会清除现有限速。移除插件不会停止挂载或恢复先前限速。

## Tests

Run the unit tests with Node.js 22 or newer. For the optional Quickshell integration test, pass the installed DMS directory containing `shell.qml` from a Wayland session. The test uses temporary settings and a synthetic loopback RC server, including for control requests.

```sh
node --test tests/logic.test.mjs
node tests/smoke.mjs "$DMS_ROOT"
```

[MIT](LICENSE) · DotRedstone
