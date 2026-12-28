//@ pragma UseQApplication
import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Common as DC

ShellRoot {
    id: test
    Timer { id: stop; interval: 200; onTriggered: Qt.quit() }
    readonly property string url: Quickshell.env("MOCK_URL")
    readonly property bool socketMode: url === "unix://" + Quickshell.env("XDG_RUNTIME_DIR") + "/rclone-monitor/rc.sock"
    property var widget
    property var secondary
    property var settings
    property var panel
    property var vertical
    property var horizontal
    property string base: "file://" + Quickshell.env("PLUGIN_ROOT") + "/"

    QtObject {
        id: service
        signal pluginDataChanged(string changedPluginId)
        function getPluginVariants(id) { return []; }
        function loadPluginData(id, key, fallback) { return data[key] ?? fallback; }
        property var data: ({})
        property var state: ({})
        function savePluginData(id, key, value) {
            data[key] = value;
            pluginDataChanged(id);
            test.widget.pluginData = Object.assign({}, test.widget.pluginData, data);
        }
        function loadPluginState(id,key,fallback) { return state[key] || fallback; }
        function savePluginState(id,key,value) {
            const m = test.widget.monitor;
            if (key !== m.sourceKey(value.cursor === undefined)) throw Error("wrong statistics source");
            state[key] = value;
        }
    }

    Item {
        id: container
        width: 456
        height: 800
    }

    function layout(item) {
        for (const child of item.children) layout(child);
        if (item.forceLayout) item.forceLayout();
    }

    function checkWarnings(m) {
        const failure = { name: "demo", srcFs: "/cache", dstFs: "remote:", size: 99, bytes: 1,
            error: "cancelled", completed_at: "2025-01-01T10:05:00.123456789+08:00" };
        const success = Object.assign({}, failure, { error: "", bytes: 99, completed_at: "2025-01-01T10:05:01.123456789+08:00" });
        function update(rows, queued) {
            m.receive([{ body: { bytes: 99, retryError: true, errors: 1 } },
                { body: { queue: queued || [] } }, { body: { transferred: rows } },
                { body: { rate: "off" } }, { body: { diskCache: { erroredFiles: 0 } } }]);
        }
        if (test.socketMode) {
            if (m.folders[0].fraction !== 0.75 || m.workingFolders !== 1)
                throw new Error("Incorrect folder transfer progress");
            test.layout(container);
            if (m.live.active !== 3 || m.recent.length !== 1 || m.activity.upload !== 300
                || !m.unread || m.failedRows[0].name !== "Sample/issue.txt")
                throw new Error("Missing activity or warning");
            test.panel.failuresOnly = true;
            if (test.panel.historyRows.length !== 1)
                throw new Error("Failed to filter history");
            test.panel.failuresOnly = false;
            const original = m.ledger;
            m.ledger = null;
            m.ledger = original;
            m.updateCollector();
            if (m.total.upload !== 300 || service.state[m.sourceKey(false)]?.days && service.state[m.sourceKey(false)].cursor === undefined)
                throw Error("collector crossed into RC totals");
            m.ledger = null;
            m.upstream = Object.assign({}, m.upstream, {folders: [{name:"Sample", mode:"sync", stage:"ok"}]});
        }
        update([failure, success]);
        if (m.problem || !m.recent[1].recovered || (test.socketMode && test.widget.symbol !== "cloud"))
            throw new Error("A successful retry left an alert");
        update([failure]);
        if (!m.unread || !test.widget.warning)
            throw new Error("An unresolved failure should warn");
        m.acknowledgeFailures();
        update([failure]);
        if (m.problem || !m.recent[0].error || (!test.socketMode && !test.widget.warning))
            throw new Error("Acknowledging history changed the wrong warning");
        update([failure], [{ name: "demo", tries: 2 }]);
        if (!m.problem || m.currentIssue !== "retrying")
            throw new Error("Acknowledgment hid a live retry");
        update([Object.assign({}, failure, { completed_at: "2025-01-01T10:06:00Z" })]);
        if (!m.unread)
            throw new Error("New failure was not reported");
    }
    function create(name, props) {
        const component = Qt.createComponent(base + name + ".qml");
        if (component.status !== Component.Ready)
            throw new Error(component.errorString());
        return component.createObject(container, props);
    }

    Component.onCompleted: {
        DC.Style.theme = Theme;
        DC.Style.settings = SettingsData;
        DC.I18n.backend = I18n;
        DC.Paths.backend = Paths;
        DC.Log.backend = Log;
        widget = create("RcloneWidget", { pluginId: "rclone", pluginService: service });
        widget.pluginData = socketMode ? { connection: { url: url }, language: "zh_CN" } : { connection: { url: url + "/mock", user: "example", password: "synthetic" }, language: "en" };
        secondary = create("RcloneWidget", { pluginId: "rclone", pluginService: service });
        secondary.pluginData = widget.pluginData;
        settings = create("RcloneSettings", { width: 456, pluginId: "rclone", pluginService: service });
        panel = widget.popoutContent.createObject(container, { width: 432 });
        vertical = widget.verticalBarPill.createObject(container);
        horizontal = widget.horizontalBarPill.createObject(container);
    }

    Timer {
        property int step: 0
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            const m = test.widget.monitor;
            if (test.socketMode ? m.connection.url !== test.url : !/^http:\/\/127\.0\.0\.1:\d+$/.test(test.url) || !m.connection.url.startsWith(test.url + "/mock"))
                throw new Error("Expected the isolated test server");
            if (m.busy)
                return;
            if (step === 0 && m.online && (!test.socketMode || m.activity)) {
                test.layout(container);
                if (m.folders.length !== (test.socketMode ? 2 : 0) || (test.socketMode ? (!m.direct || !!m.gateway)
                        : (m.gateway?.alarm !== "rate" || m.gateway.quota?.fraction !== 0.25)) || m.cacheBytes !== 123
                    || m.instances.length !== 2 || test.secondary.monitor !== m || m.live.active !== (test.socketMode ? 3 : 2) || m.live.waiting !== 1 || m.recent.length !== (test.socketMode ? 1 : 2) || m.interval !== 1000
                    || test.panel.implicitHeight < 450 || test.settings.implicitHeight < 400
                    || test.horizontal.width <= test.widget.iconSize || test.vertical.height <= test.widget.iconSize)
                    throw new Error("Unexpected layout or RC snapshot");
                console.info("SMOKE layout", test.panel.implicitHeight, test.settings.implicitHeight,
                    test.horizontal.width, test.vertical.height);
                if (!m.samples.length || m.total.count !== (test.socketMode ? 2 : 1))
                    throw Error("speed or totals");
                test.checkWarnings(m);
                m.request("limit");
                step++;
            } else if (step === 1 && m.bandwidth?.active) {
                m.request("limit");
                step++;
            } else if (step === 2 && m.bandwidth && !m.bandwidth.active) {
                m.request("forget");
                step++;
            } else if (step === 3 && m.notice === "forgotten" && !m.polling && m.live.waiting) {
                const entry = m.live.upload.find(x => x.retryId === 42);
                if (!entry) throw Error("missing retry");
                m.retry({name:"stale",retryId:42});
                if (m.busy) throw Error("stale retry accepted");
                m.retry(entry);
                step++;
            } else if (step === 4 && m.notice === "retried") {
                if (test.socketMode) {
                    console.info("SMOKE PASS unix");
                    stop.start();
                    running = false;
                    return;
                }
                const editor = test.settings.content.find(x => x.objectName === "connections");
                service.data.connection = test.widget.pluginData.connection;
                editor.loadValue();
                editor.edit(-1);
                const field = key => editor.children.find(x => x.objectName === key);
                field("profileLabel").text = "Demo";
                field("mountPath").text = "~/Sample";
                field("endpoint").text = test.url + "/mock";
                editor.apply(false);
                if (m.book.index !== 1 || m.book.items.length !== 2 || m.connection.password || m.samples.length
                        || JSON.stringify(service.data).includes("synthetic")) throw Error("profile save");
                m.selectProfile(0);
                if (m.connection.password !== "synthetic") throw Error("lost session password");
                m.selectProfile(1);
                if (m.connection.password || m.book.index !== 1) throw Error("profile isolation");
                step++;
            } else if (step === 5 && m.state === "auth") {
                test.widget.pluginData = { connection: { url: test.url + "/mock/offline" } };
                step++;
            } else if (step === 6 && m.state === "offline" && m.interval >= 10000) {
                console.info("SMOKE PASS");
                stop.start();
                running = false;
            }
        }
    }
}
