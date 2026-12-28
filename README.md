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

- The default endpoint is `http://127.0.0.1:5572`. Use one VFS per endpoint. The local path (default `~/Cloud`) controls capacity, optional gateway matching and **Open folder**. Multiple displays share one poller.
- Polling defaults to 1 second during transfers or write-back and 4 seconds when idle. Offline retries wait at least 10 seconds. Settings include both intervals, display mode and language (automatic, English or simplified Chinese).
- Uploads in `vfs/queue` and `core/stats` are matched by full name. Direction uses queue membership and local filesystem hints. Unmatched streams with no filesystem information are treated as reads. Remote-to-remote transfers appear separately. Progress is weighted by known active sizes. Queued countdowns indicate write-back eligibility, not completion time.
- Without a local activity collector the panel shows the latest 15 transfers reported by `core/transferred`, excluding checks. Last known records may remain visible offline. RC-only history stays in memory and is cleared on endpoint changes.
- A later full transfer with the same path, source, destination and size clears the earlier failure alert. **Mark failures as read** silences the listed failures for this widget session. It preserves history, rclone counters and live warnings for retries, cache issues and fatal errors.
- Capacity uses `df -B1` at most once every 30 seconds. Select the exact mount point. Totals of 500 TiB or more hide the gauge because some backends return placeholder totals. Very large real quotas are also hidden.
- **Refresh cache** calls `vfs/forget`. Directory entries reload on subsequent access. The speed button sets `core/bwlimit` to the preset (default `5M`) or `off`. Turning it off clears the current process limit, including a limit set by another client.

Remove the widget and disable the plugin before uninstalling. For the symlink installation above, run `unlink ~/.config/dms/plugins/rclone` and rescan. Removing the widget leaves the mount and current bandwidth limit unchanged.

## 中文说明

在仓库根目录运行上方安装命令，进入 **设置 → 插件** 启用 **Rclone Monitor**，再到 **设置 → 顶栏** 添加组件。点击云朵即可查看上传队列、下载流、存储空间和最近传输记录（默认 15 条）。设置页可选简体中文、英文或跟随系统，支持调节传输与空闲轮询间隔、顶栏模式及限速预设。

每个 RC 地址应只对应一个 VFS。默认地址为 `http://127.0.0.1:5572`，挂载点为 `~/Cloud`。请使用实际挂载目录，避免读取其他文件系统的容量。大于等于 500 TiB 的容量会按不可靠配额隐藏。队列倒计时表示最早可写回的时间，方向与进度依据 RC 提供的字段推断。

在插件设置中分别填写地址和可选认证信息，点击**应用连接设置**。DMS 会明文保存凭据。共享主机建议配置认证，远程访问请使用 HTTPS。**刷新缓存**会清除 VFS 目录缓存，下次访问时重新读取。限速开关影响整个 RC 进程，关闭时会清除现有限速。移除插件不会停止挂载或恢复先前限速。

在主挂载的 RC 记录中，若同路径、同来源、同目标且大小一致的文件随后完整传输成功，先前的失败会显示为“后续传输成功”，顶栏自动解除对应警告。点击**失败记录标为已读**可在本次插件会话内解除其余历史提醒，保留记录和 rclone 统计。新的失败、正在重试的写回、缓存异常和严重错误仍会提示。

## 本机直挂

连接地址支持 `unix:///绝对路径`。套接字模式请留空用户名和密码，并使用仅当前用户可访问的运行目录。挂载服务可在下面的快照中设置 `direct: true`、`provider: "google-drive"` 和绝对路径 `mount`。未手动配置连接且目录匹配时，插件自动连接 `$XDG_RUNTIME_DIR/rclone-monitor/rc.sock`，容量直接读取挂载点。启用直挂后不再显示第二段网关队列。

## 可选的二级写回监控

外部采集器可在 `$XDG_RUNTIME_DIR/rclone-monitor.json` 原子写入仅当前用户可读的汇总。插件只读该文件，不运行远程命令。挂载点绝对路径与 RC 地址须同时匹配。下例中的时间为示意，实际使用 Unix 秒，队列字节数包含临时对象。没有采集器时保留本机监控。

```json
{
  "mount": "/example/cloud", "endpoint": "http://localhost:8080/example",
  "available": true, "at": 1700000000, "alarm": "retry",
  "waiting": 2, "active": 0, "bytes": 4096, "temporary": 1, "retries": 3,
  "provider": "google-drive",
  "quota": { "at": 1700000000, "total": 65536, "used": 16384, "free": 49152 }
}
```

`alarm` 可用空字符串、`rate`、`retry`、`error` 或 `full`。超过 240 秒或采集失败的状态显示未知。配额可省略，超过一小时后隐藏。仅 Google Drive 提供网页入口。队列空闲不证明远端文件内容已校验。

## 目录任务

直连模式可从同一份快照读取可选的 `folders` 数组。例如 `[{"name":"Example","mode":"sync","stage":"ok","last":1700000000}]`。模式为 `sync`、`backup` 或 `mount`，阶段为 `pending`、`seed`、`verify`、`sync`、`backup`、`ok`、`error`、`mounted`、`deferred` 或 `writing`。任务可附带 `transfers`、`totalTransfers`、`bytes`、`totalBytes`、`speed`（字节每秒）、`waiting` 与 `last`（上次成功的 Unix 秒）。快照过期后状态显示未知。弹窗按字节显示进度条，并单列文件数量和速度。顶栏的同步图标数字表示活动目录数，限速和缓存操作只作用于主挂载。插件不启动同步或删除文件。

## 本机传输历史

直挂时，可选的本机采集器可向 `$XDG_RUNTIME_DIR/rclone-activity.json` 原子写入用户私有快照。挂载目录须匹配，快照满 20 秒后回退到主挂载 RC。插件合并其他来源的实时进度和主挂载的队列，今日完成量、最近 30 条传输和最近 30 条失败由采集器提供。失败可单独筛选和标为已读。示例使用合成数据。

```json
{
  "mount": "/example/cloud", "at": 1700000000, "since": 1699999000,
  "today": {"upload": 1024, "download": 0, "count": 1},
  "live": [{"folder":"Example","name":"b.txt","kind":"download","bytes":512,"size":2048,"speed":128}],
  "recent": [{"id":"example","folder":"Example","name":"a.txt","kind":"upload","size":1024,"time":1699999999000,"failed":false}],
  "failures": [], "missing": []
}
```

`at` 和 `since` 是 Unix 秒，记录的 `time` 是 Unix 毫秒。字节数和字节每秒分别用于大小与速度。`live` 不应包含主挂载，`recent` 与 `today` 则涵盖所有来源。失败记录可携带 `recovered` 和匿名目标标识 `target`。`missing` 非空时标明来源不全。采集器只应提供显示所需的文件名，避免附带目录路径、原始日志或认证信息。

## Tests

Run the unit tests with Node.js 22 or newer. For the optional Quickshell integration test, pass the installed DMS directory containing `shell.qml` from a Wayland session. The test uses temporary settings and a synthetic loopback RC server, including for control requests.

```sh
node --test tests/logic.test.mjs
node tests/smoke.mjs "$DMS_ROOT"
node tests/smoke.mjs "$DMS_ROOT" --socket
```

[MIT](LICENSE) · DotRedstone
