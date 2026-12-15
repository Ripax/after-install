import QtQuick
import Quickshell
import Quickshell.Wayland
import "../modules"
import "../lock_screen"

PanelWindow {
    id: menu
    required property var root

    screen: root.activePopupScreen
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "qs-power-menu"
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: presented && root.powerMenuVisible

    property bool presented: false
    property int presentationSerial: 0
    property int selectedIndex: -1
    property int pendingIndex: -1
    property bool confirmSelected: false
    readonly property var actions: [
        { label: "Lock", icon: "\uf023", command: "" },
        { label: "Suspend", icon: "\uf186", command: "suspend" },
        { label: "Reboot", icon: "\uf021", command: "reboot" },
        { label: "Shutdown", icon: "\uf011", command: "poweroff" }
    ]

    function resetSelection() {
        selectedIndex = -1
        pendingIndex = -1
        confirmSelected = false
    }

    function navigate(delta) {
        if (pendingIndex >= 0) {
            confirmSelected = !confirmSelected
        } else if (selectedIndex < 0) {
            selectedIndex = delta > 0 ? 0 : actions.length - 1
        } else {
            selectedIndex = (selectedIndex + delta + actions.length) % actions.length
        }
    }

    function activate(index) {
        if (index < 0 || index >= actions.length) return
        if (actions[index].command === "") {
            root.powerMenuVisible = false
            LockScreenState.lock()
        } else {
            pendingIndex = index
            confirmSelected = false
        }
    }

    function confirmAction() {
        if (pendingIndex < 0 || pendingIndex >= actions.length) return
        var command = actions[pendingIndex].command
        if (command === "") return
        root.powerMenuVisible = false
        Quickshell.execDetached(["systemctl", command])
    }

    Connections {
        target: menu.root
        function onPowerMenuVisibleChanged() {
            menu.presentationSerial++
            menu.presented = false
            menu.resetSelection()
            if (menu.root.powerMenuVisible) {
                var serial = menu.presentationSerial
                Qt.callLater(function() {
                    if (menu.root.powerMenuVisible && serial === menu.presentationSerial) {
                        menu.presented = true
                        card.forceActiveFocus()
                    }
                })
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.powerMenuVisible = false
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.max(0, Math.min(320, parent.width - 24))
        height: Math.max(0, Math.min(280, parent.height - 24))
        radius: Math.min(root.pillRadius, 8)
        color: root.bg
        border.color: root.pillBorder
        border.width: root.pillBorderW
        clip: true
        focus: true

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                root.powerMenuVisible = false
            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                menu.navigate(1)
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                menu.navigate(-1)
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                if (menu.pendingIndex >= 0) {
                    if (menu.confirmSelected) menu.confirmAction()
                    else menu.pendingIndex = -1
                } else {
                    menu.activate(menu.selectedIndex)
                }
            } else {
                return
            }
            event.accepted = true
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 8

            UiText {
                width: parent.width
                height: 24
                verticalAlignment: Text.AlignVCenter
                text: menu.pendingIndex >= 0 ? "Confirm " + menu.actions[menu.pendingIndex].label : "Power"
                color: root.ink
                font.family: root.mono
                font.pixelSize: 14
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Rectangle { width: parent.width; height: 1; color: root.sep }

            Item {
                width: parent.width
                height: Math.max(0, parent.height - 41)

                Column {
                    anchors.fill: parent
                    spacing: 6
                    visible: menu.pendingIndex < 0

                    Repeater {
                        model: menu.actions
                        delegate: Rectangle {
                            id: actionTile
                            required property var modelData
                            required property int index
                            readonly property bool highlighted: menu.selectedIndex === index || actionMouse.containsMouse
                            width: parent.width
                            height: Math.max(0, (parent.height - 18) / 4)
                            radius: root.tileRadius
                            color: highlighted ? root.fillHover : root.fillIdle
                            border.color: highlighted ? root.seal : root.sep
                            border.width: 1
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.label

                            UiText {
                                anchors.left: parent.left
                                anchors.leftMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24
                                text: actionTile.modelData.icon
                                color: actionTile.highlighted ? root.seal : root.sumi
                                font.family: root.mono
                                font.pixelSize: 15
                            }
                            UiText {
                                anchors.left: parent.left
                                anchors.leftMargin: 48
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: actionTile.modelData.label
                                color: actionTile.highlighted ? root.seal : root.ink
                                font.family: root.mono
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                            MouseArea {
                                id: actionMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: menu.activate(actionTile.index)
                            }
                        }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    width: parent.width
                    spacing: 18
                    visible: menu.pendingIndex >= 0

                    UiText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: menu.pendingIndex >= 0 ? menu.actions[menu.pendingIndex].label + " the system?" : ""
                        color: root.sumiHi
                        font.family: root.mono
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                    }

                    Row {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: ["Cancel", "Confirm"]
                            delegate: Rectangle {
                                id: confirmationTile
                                required property string modelData
                                required property int index
                                readonly property bool highlighted: (index === 1) === menu.confirmSelected || confirmMouse.containsMouse
                                width: (parent.width - parent.spacing) / 2
                                height: 38
                                radius: root.tileRadius
                                color: highlighted ? root.fillHover : root.fillIdle
                                border.color: highlighted ? root.seal : root.sep
                                border.width: 1
                                Accessible.role: Accessible.Button
                                Accessible.name: modelData

                                UiText {
                                    anchors.centerIn: parent
                                    text: confirmationTile.modelData
                                    color: confirmationTile.highlighted ? root.seal : root.ink
                                    font.family: root.mono
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    id: confirmMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (confirmationTile.index === 0) menu.pendingIndex = -1
                                        else menu.confirmAction()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}