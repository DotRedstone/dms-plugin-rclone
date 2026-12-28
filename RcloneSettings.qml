import QtQuick
import Quickshell
import Quickshell.Io
import "RcloneLogic.js" as Logic
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "Remote.js" as Remote
import "UiText.js" as UiText

PluginSettings {
    id: root
    pluginId: "rclone"

    readonly property string lang: UiText.language(languageChoice.value, Qt.locale().name)
    function t(key) { return UiText.tr(lang, key); }

    SelectionSetting {
        id: languageChoice
        settingKey: "language"
        label: root.t("language")
        defaultValue: "auto"
        options: [
            { label: root.t("auto"), value: "auto" },
            { label: "简体中文", value: "zh_CN" },
            { label: "English", value: "en" }
        ]
    }

    Column {
        id: editor
        objectName: "connections"
        width: parent.width
        spacing: Theme.spacingS
        property var book: ({index:0, items:[]})
        property int editing: -1
        property bool confirming: false
        property var discovered: []
        property bool searched: false
        readonly property var draft: ({label: labelField.text.trim(), mount: folder.text.trim(),
            url: address.text.trim(), user: user.text, password: password.text})
        readonly property bool valid: !!draft.mount && !!Logic.mountPath(draft.mount, Quickshell.env("HOME"))
            && (draft.url ? Remote.valid(draft) : !draft.user && !draft.password)
            && !/[<>\r\n]/.test(draft.label) && draft.label.length <= 40
            && !book.items.some((entry, i) => i !== editing && entry.label === draft.label)
        function loadValue() {
            if (!root.pluginService) return;
            const next = Remote.profiles(root.loadValue("connection", null), root.loadValue("mount", "~/Cloud"));
            if (JSON.stringify(book) === JSON.stringify(next)) return;
            book = next;
            edit(next.index);
        }
        function edit(index) {
            editing = index;
            confirming = false;
            const p = book.items[index] || {};
            labelField.text = p.label || "";
            folder.text = p.mount || "";
            address.text = p.url || "";
            user.text = p.user || "";
            password.text = RcloneMonitor.secrets[Remote.secretKey(p)] ?? p.password ?? "";
        }
        function apply(remove) {
            if (remove ? (!confirming || editing < 0 || book.items.length < 2) : !valid) return;
            const items = book.items.slice();
            let index = editing < 0 ? items.length : editing;
            if (remove) {
                items.splice(index, 1);
                index = book.index === editing ? 0 : book.index - (editing < book.index ? 1 : 0);
            } else items[index] = draft;
            const secrets = {};
            for (const entry of items) {
                const key = Remote.secretKey(entry);
                const value = entry.password ?? RcloneMonitor.secrets[key];
                if (value) secrets[key] = value;
            }
            RcloneMonitor.secrets = secrets;
            const clean = Remote.cleanBook(items, index);
            root.saveValue("connection", clean);
            book = clean;
            edit(index);
        }
        Component.onCompleted: Qt.callLater(loadValue)
        StyledText {
            text: root.t("profiles")
            font.weight: Font.DemiBold
            color: Theme.surfaceText
        }
        Flow {
            width: parent.width
            spacing: Theme.spacingXS
            Repeater {
                model: editor.book.items
                DButton {
                    required property var modelData
                    required property int index
                    text: modelData.label || root.t("defaultProfile")
                    maximumWidth: editor.width
                    iconName: index === editor.editing ? "edit" : ""
                    onClicked: editor.edit(index)
                }
            }
            DButton {
                iconName: "add"
                text: root.t("addProfile")
                onClicked: editor.edit(-1)
            }
        }
        DTextField {
            id: labelField
            objectName: "profileLabel"
            width: parent.width
            labelText: root.t("label")
            placeholderText: root.t("defaultProfile")
        }
        DTextField {
            id: folder
            objectName: "mountPath"
            width: parent.width
            labelText: root.t("mount")
            placeholderText: "~/Cloud"
        }
        Flow {
            width: parent.width
            spacing: Theme.spacingXS
            DButton {
                text: root.t("discover")
                iconName: "search"
                enabled: !scan.running
                onClicked: scan.running = true
            }
            Repeater {
                model: editor.discovered
                DButton {
                    required property string modelData
                    text: modelData
                    maximumWidth: editor.width
                    onClicked: folder.text = modelData
                }
            }
        }
        Process {
            id: scan
            command: ["findmnt", "-J", "-t", "fuse.rclone", "-o", "TARGET"]
            stdout: StdioCollector { id: found }
            stderr: StdioCollector {}
            onExited: code => {
                editor.discovered = code === 0 ? Remote.mountChoices(found.text) : [];
                editor.searched = true;
            }
        }
        StyledText {
            width: parent.width
            wrapMode: Text.Wrap
            text: editor.searched && !editor.discovered.length ? root.t("noTargets") : root.t("mountHint")
            color: Theme.surfaceVariantText
            font.pixelSize: Theme.fontSizeSmall
        }
        DTextField {
            id: address
            objectName: "endpoint"
            width: parent.width
            labelText: root.t("endpoint")
            placeholderText: root.t("autoEndpoint")
            onTextEdited: password.text = ""
        }
        DTextField {
            id: user
            objectName: "username"
            width: parent.width
            labelText: root.t("user")
            onTextEdited: password.text = ""
        }
        DTextField {
            id: password
            objectName: "passphrase"
            width: parent.width
            labelText: root.t("password")
            echoMode: TextInput.Password
            showPasswordToggle: true
        }
        StyledText {
            width: parent.width
            wrapMode: Text.Wrap
            text: editor.valid ? root.t("security") : root.t("invalidProfile")
            font.pixelSize: Theme.fontSizeSmall
            color: editor.valid ? Theme.surfaceVariantText : Theme.error
        }
        Flow {
            width: parent.width
            spacing: Theme.spacingXS
            DButton {
                text: root.t("apply")
                enabled: editor.valid
                onClicked: editor.apply(false)
            }
            DButton {
                visible: editor.editing >= 0 && editor.book.items.length > 1
                text: root.t(editor.confirming ? "confirmRemove" : "removeProfile")
                onClicked: editor.confirming ? editor.apply(true) : editor.confirming = true
            }
            DButton {
                visible: editor.confirming
                text: root.t("cancel")
                onClicked: editor.confirming = false
            }
        }
    }

    ToggleSetting {
        settingKey: "mask"
        label: root.t("mask")
    }

    StringSetting {
        settingKey: "preset"
        label: root.t("preset")
        description: root.t("presetHint")
        defaultValue: "5M"
    }

    SelectionSetting {
        settingKey: "display"
        label: root.t("display")
        defaultValue: "adaptive"
        options: [
            { label: root.t("adaptive"), value: "adaptive" },
            { label: root.t("always"), value: "always" },
            { label: root.t("icon"), value: "icon" }
        ]
    }

    SliderSetting {
        settingKey: "active"
        label: root.t("active")
        minimum: 1
        maximum: 60
        defaultValue: 1
        unit: "s"
    }

    SliderSetting {
        settingKey: "idle"
        label: root.t("idle")
        minimum: 1
        maximum: 60
        defaultValue: 4
        unit: "s"
    }
}
