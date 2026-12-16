pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    property bool openMode: false
    property var notifications: []
    implicitHeight: browser.active && browser.item ? (browser.item as Item).implicitHeight : 0

    Loader {
        id: browser
        objectName: "notification-browser-loader"
        width: parent.width
        active: root.openMode
        sourceComponent: Column {
            id: content
            width: browser.width
            spacing: 8
            property int currentIndex: 0
            readonly property var entries: Array.isArray(root.notifications) ? root.notifications.slice(0, 50) : []
            readonly property int index: Math.max(0, Math.min(currentIndex, entries.length - 1))
            readonly property var entry: root.openMode && entries.length ? entries[index] : null

            function plain(value, limit) {
                return String(value || "").replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, "").slice(0, limit)
            }

            Text {
                objectName: "notification-app"
                width: parent.width
                text: content.entry ? content.plain(content.entry.appName, 120) : ""
                visible: text !== ""
                textFormat: Text.PlainText
                color: "#a5aaa8"; font.pixelSize: 12; elide: Text.ElideRight
            }
            Text {
                objectName: "notification-summary"
                width: parent.width
                text: content.entry ? content.plain(content.entry.summary, 300) : ""
                visible: text !== ""
                textFormat: Text.PlainText
                color: "white"; font.pixelSize: 16; wrapMode: Text.Wrap
            }
            Text {
                objectName: "notification-body"
                width: parent.width
                text: content.entry ? content.plain(content.entry.body, 2000) : ""
                visible: text !== ""
                textFormat: Text.PlainText
                color: "#c5c9c5"; font.pixelSize: 13; wrapMode: Text.Wrap
            }
            RowLayout {
                id: navigation
                width: parent.width
                visible: content.entries.length > 0
                Button {
                    objectName: "notification-previous"
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: Math.min(32, Math.max(0, (navigation.width - navigation.spacing * 2) / 3))
                    Layout.maximumWidth: Layout.preferredWidth
                    text: "\u2190"
                    Accessible.name: "Previous notification"
                    enabled: content.index > 0
                    onClicked: content.currentIndex = content.index - 1
                }
                Text {
                    objectName: "notification-position"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: (content.index + 1) + " / " + content.entries.length
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: "#c5c9c5"; font.pixelSize: 12
                }
                Button {
                    objectName: "notification-next"
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: Math.min(32, Math.max(0, (navigation.width - navigation.spacing * 2) / 3))
                    Layout.maximumWidth: Layout.preferredWidth
                    text: "\u2192"
                    Accessible.name: "Next notification"
                    enabled: content.index + 1 < content.entries.length
                    onClicked: content.currentIndex = content.index + 1
                }
            }
        }
    }
}