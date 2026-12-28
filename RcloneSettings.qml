import QtQuick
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
        id: connection
        width: parent.width
        spacing: Theme.spacingS
        property string saved: ""
        readonly property var draft: ({ url: address.text.trim(), user: user.text, password: password.text })

        // 连接信息整体提交，避免编辑地址时把已有凭据发给新主机。
        function loadValue() {
            if (!root.pluginService)
                return;
            const value = root.loadValue("connection", RcloneMonitor.suggested);
            if (saved === JSON.stringify(value))
                return;
            saved = JSON.stringify(value);
            address.text = value.url;
            user.text = value.user || "";
            password.text = value.password || "";
        }

        Component.onCompleted: Qt.callLater(loadValue)
        Connections {
            target: RcloneMonitor
            function onSuggestedChanged() {
                if (!address.activeFocus && !user.activeFocus && !password.activeFocus
                    && !user.text && !password.text && (!address.text || address.text === Remote.defaultUrl))
                    connection.loadValue();
            }
        }

        DTextField {
            id: address
            width: parent.width
            labelText: root.t("endpoint")
            placeholderText: Remote.defaultUrl
            onTextEdited: password.text = ""
        }
        DTextField {
            id: user
            width: parent.width
            labelText: root.t("user")
        }
        DTextField {
            id: password
            width: parent.width
            labelText: root.t("password")
            echoMode: TextInput.Password
            showPasswordToggle: true
        }
        StyledText {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Remote.valid(connection.draft) ? root.t("security") : root.t("invalid")
            font.pixelSize: Theme.fontSizeSmall
            color: Remote.valid(connection.draft) ? Theme.surfaceVariantText : Theme.error
        }
        DButton {
            text: root.t("apply")
            enabled: Remote.valid(connection.draft) && connection.saved !== JSON.stringify(connection.draft)
            onClicked: root.saveValue("connection", connection.draft)
        }
    }

    StringSetting {
        settingKey: "mount"
        label: root.t("mount")
        description: root.t("mountHint")
        defaultValue: "~/Cloud"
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
