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
    readonly property var connection: settings.connection || ({ url: Remote.defaultUrl })
    readonly property string endpointKey: JSON.stringify(connection)
    readonly property string mount: Logic.mountPath(settings.mount, Quickshell.env("HOME"))
    readonly property string preset: String(settings.preset || "5M").trim()
    readonly property bool online: state === "online"
    readonly property bool busy: action !== "" || pending !== ""
    readonly property int interval: !online ? Math.max(10000, Logic.interval(settings.idle, 4))
        : live.active || live.waiting ? Logic.interval(settings.active, 1) : Logic.interval(settings.idle, 4)
    property string state: "connecting"
    property string notice: ""
    property var live: Logic.transfers(null, null)
    property var recent: []
    property var quota: null
    property var bandwidth: null
    property bool queueAvailable: false
    property bool historyAvailable: false
    property bool problem: false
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
        pending = "";
        state = "connecting";
        notice = "";
        queueAvailable = false;
        historyAvailable = false;
        recent = [];
        bandwidth = null;
        problem = false;
        live = Logic.transfers(null, null);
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
        checkSpace();
        if (!client.running)
            request("");
    }

    function request(command) {
        if (!instances.length || (command && (!online || busy)))
            return;
        if (client.running) {
            pending = command;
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
            notice = stats ? (action === "limit" ? "limitChanged" : "forgotten") : "failed";
            if (action === "limit" && stats)
                bandwidth = Logic.limit(stats);
            clearNotice.restart();
            return;
        }
        if (!stats || !(typeof stats.bytes === "number" || Array.isArray(stats.transferring))) {
            state = [401, 403].includes(replies[0]?.status) ? "auth" : "offline";
            live = Logic.transfers(null, null);
            bandwidth = null;
            return;
        }
        const queue = replies[1]?.body;
        const history = replies[2]?.body;
        queueAvailable = !!queue;
        historyAvailable = !!history;
        bandwidth = Logic.limit(replies[3]?.body);
        live = Logic.transfers(queue, stats);
        if (historyAvailable)
            recent = Logic.history(history);
        problem = !!stats.fatalError || !!stats.retryError || !!recent[0]?.error;
        state = "online";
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
