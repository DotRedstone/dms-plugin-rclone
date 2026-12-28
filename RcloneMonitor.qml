pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "Remote.js" as Remote
import "RcloneLogic.js" as Logic

Item {
    id: monitor

    // 多个屏幕共享一个轮询器。最后一个实例卸载后停止访问 RC。
    property var instances: []
    readonly property var settings: instances[0]?.pluginData ?? ({})
    readonly property var suggested: Remote.defaultConnection(upstream, mount, Quickshell.env("XDG_RUNTIME_DIR"))
    property var secrets: ({})
    readonly property var book: Remote.profiles(settings.connection, settings.mount)
    readonly property var selected: book.items[book.index]
    readonly property var connection: Remote.resolve(selected, suggested, secrets)
    function selectProfile(index) {
        if (busy || index === book.index || !book.items[index]) return;
        instances[0]?.pluginService?.savePluginData("rclone", "connection", Remote.cleanBook(book.items, index));
    }
    readonly property bool direct: !!connection.url && connection.url.startsWith("unix://")
        && connection.url === suggested.url && upstream?.provider === "google-drive"
    readonly property string endpointKey: JSON.stringify([connection, mount])
    readonly property string mount: Logic.mountPath(selected.mount, Quickshell.env("HOME"))
    readonly property string preset: String(settings.preset || "5M").trim()
    readonly property bool online: state === "online"
    readonly property bool busy: action !== "" || pending !== ""
    readonly property int interval: !online ? Math.max(10000, Logic.interval(settings.idle, 4))
        : live.active || live.waiting ? Logic.interval(settings.active, 1) : Logic.interval(settings.idle, 4)
    property string state: "connecting"
    property string notice: ""
    property var mountStats: null
    property var mountQueue: null
    property var mountRecent: []
    property var ledger: null
    readonly property var activity: Logic.activity(ledger, direct, mount, now)
    readonly property var live: Logic.transfers(mountQueue, mountStats, activity?.live)
    readonly property var recent: activity ? activity.recent : mountRecent
    readonly property var failedRows: activity ? activity.failures : recent.filter(row => row.failed)
    property var samples: []
    property var days: ({})
    property string period: "today"
    readonly property var total: Logic.totals(days, period, now * 1000)
    function sourceKey(combined) {
        return "stats_" + Qt.md5(JSON.stringify([connection.url, connection.user || "", mount, combined]));
    }
    function countTransfers(history) {
        const service = instances[0]?.pluginService;
        if (!service?.loadPluginState || (!history && !activity)) return;
        const seriesKey = sourceKey(!!activity);
        const old = service.loadPluginState("rclone", seriesKey, {});
        const next = Logic.accumulate(old, history, activity, now * 1000);
        if (JSON.stringify(days) !== JSON.stringify(next.days)) days = next.days;
        if (JSON.stringify(old) !== JSON.stringify(next))
            service.savePluginState("rclone", seriesKey, next);
    }
    readonly property bool combined: !!activity
    onCombinedChanged: days = ({})
    // 等待同一轮的挂载点、地址和采集器状态全部更新，避免将汇总写给切换前的来源。
    function updateCollector() {
        if (activity && instances.length) countTransfers(null);
    }
    onActivityChanged: Qt.callLater(updateCollector)
    function retry(entry) {
        if (!entry || entry.retryId == null || client.running || busy || !online) return;
        const found = live.upload.some(e => e.retryId === entry.retryId && e.name === entry.name);
        if (found) request("retry:" + entry.retryId);
    }
    readonly property bool polling: client.running
    FileView {
        id: activityFile
        path: monitor.instances.length && monitor.direct && Quickshell.env("XDG_RUNTIME_DIR")
            ? Quickshell.env("XDG_RUNTIME_DIR") + "/rclone-activity.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: monitor.ledger = null
        onLoaded: {
            monitor.now = Date.now() / 1000;
            try {
                monitor.ledger = JSON.parse(text());
            } catch (_) {
                monitor.ledger = null;
            }
        }
    }
    property var quota: null
    property var cacheBytes: null
    property var upstream: null
    property double now: Date.now() / 1000
    readonly property var gateway: direct ? null : Logic.gateway(upstream, mount, connection.url, now)

    FileView {
        id: snapshot
        path: monitor.instances.length && Quickshell.env("XDG_RUNTIME_DIR")
            ? Quickshell.env("XDG_RUNTIME_DIR") + "/rclone-monitor.json" : ""
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            monitor.now = Date.now() / 1000;
            try {
                monitor.upstream = JSON.parse(text());
            } catch (_) {
                monitor.upstream = null;
            }
        }
        onLoadFailed: monitor.upstream = null
    }
    readonly property var folders: Logic.folderRows(upstream, direct, now)
    readonly property bool folderError: folders.some(row => row.stage === "error")
    readonly property int workingFolders: folders.filter(row => row.active).length
    property var bandwidth: null
    property bool queueAvailable: false
    property bool historyAvailable: false
    property string currentIssue: ""
    property var acknowledged: []
    readonly property var failures: failedRows.filter(row => row.failureId).map(row => row.failureId)
    readonly property bool unread: failures.some(id => !acknowledged.includes(id))
    readonly property bool problem: !!currentIssue || unread
    property string action: ""
    property string pending: ""
    property int revision: 0

    function attach(widget) {
        if (instances.indexOf(widget) < 0)
            instances = instances.concat([widget]);
    }

    function detach(widget) {
        instances = instances.filter(item => item && item !== widget);
    }

    function reset() {
        revision++;
        samples = [];
        days = ({});
        cacheBytes = null;
        pending = "";
        state = "connecting";
        notice = "";
        queueAvailable = false;
        historyAvailable = false;
        mountRecent = [];
        bandwidth = null;
        currentIssue = "";
        acknowledged = [];
        mountQueue = mountStats = null;
        poll.stop();
        if (instances.length)
            Qt.callLater(refresh);
    }

    onEndpointKeyChanged: reset()
    onInstancesChanged: {
        if (instances.length === 0) {
            quota = null;
            disk.last = 0;
        }
        if (instances.length <= 1)
            reset();
    }
    onMountChanged: {
        quota = null;
        Qt.callLater(checkSpace);
    }

    function refresh() {
        if (!instances.length)
            return;
        now = Date.now() / 1000;
        checkSpace();
        if (!client.running)
            request("");
    }

    function request(command) {
        if (!instances.length || (command && (!online || busy)))
            return;
        if (client.running) {
            if (command.startsWith("retry:")) return;
            pending = command;
            return;
        }
        // DMS 重启后等待重新输入，避免反复发送空密码。
        if (selected.needsPassword && !connection.password) {
            state = "auth";
            return;
        }
        const input = Remote.batch(connection, command, bandwidth?.active ? "off" : preset);
        if (!input) {
            state = "invalid";
            return;
        }
        poll.stop();
        action = command;
        client.version = revision;
        client.input = input;
        client.stdinEnabled = true;
        client.running = true;
    }

    function receive(replies) {
        const stats = replies[0]?.body;
        if (action) {
            notice = stats ? (action === "limit" ? "limitChanged" : action === "forget" ? "forgotten" : "retried") : "failed";
            if (action === "limit" && stats)
                bandwidth = Logic.limit(stats);
            clearNotice.restart();
            return;
        }
        if (!stats || !(typeof stats.bytes === "number" || Array.isArray(stats.transferring))) {
            state = [401, 403].includes(replies[0]?.status) ? "auth" : "offline";
            samples = [];
            mountQueue = mountStats = null;
            bandwidth = null;
            return;
        }
        const queue = replies[1]?.body;
        const history = replies[2]?.body;
        queueAvailable = !!queue;
        historyAvailable = !!history;
        bandwidth = Logic.limit(replies[3]?.body);
        const diskCache = replies[4]?.body?.diskCache;
        const size = diskCache?.bytesUsed;
        cacheBytes = Number.isSafeInteger(size) && size >= 0 ? size : null;
        mountQueue = queue;
        mountStats = stats;
        if (historyAvailable)
            mountRecent = Logic.history(history);
        currentIssue = Logic.currentIssue(stats, queue, diskCache);
        state = "online";
        now = Date.now() / 1000;
        if (live.up || live.down || samples.length) {
            const recentSamples = samples.filter(x => x.at >= now - 60);
            samples = live.up || live.down || recentSamples.some(x => x.up || x.down)
                ? recentSamples.concat([{at:now, up:live.up, down:live.down}]) : [];
        }
        countTransfers(history);
    }

    function acknowledgeFailures() {
        // 只标记当前显示的失败，保留 rclone 统计和其他客户端的记录。
        acknowledged = failures.slice();
    }

    Timer {
        id: poll
        interval: monitor.interval
        onTriggered: monitor.refresh()
    }

    Timer {
        id: clearNotice
        interval: 4000
        onTriggered: monitor.notice = ""
    }

    Process {
        id: client
        property int version
        property string input
        command: ["timeout", "8s", "curl", "-q", "--config", "-"]
        stdout: StdioCollector { id: response }
        stderr: StdioCollector {}
        onStarted: {
            write(input);
            input = "";
            stdinEnabled = false;
        }
        onExited: {
            const stale = version !== monitor.revision;
            if (!stale)
                monitor.receive(Remote.parse(response.text));
            const again = stale || monitor.busy;
            monitor.action = "";
            const next = monitor.pending;
            monitor.pending = "";
            if (monitor.instances.length) {
                if (again)
                    Qt.callLater(monitor.request, monitor.online ? next : "");
                else
                    poll.restart();
            }
        }
    }

    function checkSpace() {
        if (!instances.length || !mount || disk.running)
            return;
        if (disk.path === mount && Date.now() - disk.last < 30000)
            return;
        snapshot.reload();
        if (direct)
            activityFile.reload();
        disk.path = mount;
        disk.last = Date.now();
        disk.running = true;
    }

    Process {
        id: disk
        property string path
        property double last: 0
        command: ["timeout", "4s", "df", "-B1", "--output=size,used,avail,target", "--", path]
        stdout: StdioCollector { id: space }
        stderr: StdioCollector {}
        onExited: code => {
            if (path === monitor.mount)
                monitor.quota = code === 0 ? Logic.capacity(space.text, path) : null;
            else
                Qt.callLater(monitor.checkSpace);
        }
    }

    function openFolder() {
        if (mount && !opener.running)
            opener.running = true;
    }

    Process {
        id: opener
        command: ["xdg-open", monitor.mount]
        stderr: StdioCollector {}
        onExited: code => {
            if (code !== 0) {
                monitor.notice = "failed";
                clearNotice.restart();
            }
        }
    }
}
