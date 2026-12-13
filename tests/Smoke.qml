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
        function loadPluginData(id, key, fallback) { return fallback; }
        function savePluginData(id, key, value) {}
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
        widget.pluginData = { connection: { url: url + "/mock", user: "example", password: "synthetic" }, language: "en" };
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
            if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(test.url) || !m.connection.url.startsWith(test.url + "/mock"))
                throw new Error("Expected the isolated test server");
            if (m.busy)
                return;
            if (step === 0 && m.online) {
                test.layout(container);
                if (m.instances.length !== 2 || test.secondary.monitor !== m || m.live.active !== 2 || m.live.waiting !== 1 || m.recent.length !== 2 || m.interval !== 1000
                    || test.panel.implicitHeight < 450 || test.settings.implicitHeight < 400
                    || test.horizontal.width <= test.widget.iconSize || test.vertical.height <= test.widget.iconSize)
                    throw new Error("Unexpected layout or RC snapshot");
                console.info("SMOKE layout", test.panel.implicitHeight, test.settings.implicitHeight,
                    test.horizontal.width, test.vertical.height);
                m.request("limit");
                step++;
            } else if (step === 1 && m.bandwidth?.active) {
                m.request("limit");
                step++;
            } else if (step === 2 && m.bandwidth && !m.bandwidth.active) {
                m.request("forget");
                step++;
            } else if (step === 3 && m.notice === "forgotten") {
                test.widget.pluginData = { connection: { url: test.url + "/mock" }, language: "zh_CN" };
                step++;
            } else if (step === 4 && m.state === "auth") {
                test.widget.pluginData = { connection: { url: test.url + "/mock/offline" } };
                step++;
            } else if (step === 5 && m.state === "offline" && m.interval >= 10000) {
                console.info("SMOKE PASS");
                stop.start();
                running = false;
            }
        }
    }
}
