import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import "../lock_screen/LockLayout.js" as LockLayout
import "../lock_screen" as Lock

ColumnLayout {
    id: editor
    required property var theme
    property string kind: "auth"
    readonly property string setting: kind === "auth" ? "lockAuthLayout" : "lockWidgetLayout"
    readonly property var entries: kind === "auth"
        ? LockLayout.setVisible(LockLayout.normalize(kind, theme[setting], theme.lockShowAvatar), "avatar", theme.lockShowAvatar)
        : LockLayout.normalize(kind, theme[setting])
    property int dragIndex: -1
    property int dropIndex: -1
    property string selectedPanel: ""
    readonly property var selectedEntry: entries.find(function(item) { return item.id === selectedPanel }) || null
    readonly property var selectedPreviewPanel: previewLoader.item && selectedEntry ? previewLoader.item.screen.panelFor(selectedPanel) : null
    spacing: 4

    function fixed(id) {
        return kind === "widgets" && theme.lockWidgetLayoutMode !== "grid" && (id === "weather" || id === "notification" || id === "player" || id === "gold")
    }
    function targetIndex(from, to) {
        if (from < 0 || from >= entries.length || to < 0 || to >= entries.length || fixed(entries[from].id)) return -1
        const direction = to > from ? 1 : -1
        while (to >= 0 && to < entries.length && fixed(entries[to].id)) to += direction
        return to >= 0 && to < entries.length ? to : -1
    }
    function title(id) {
        return ({ clock: "Clock and date", avatar: "Avatar", password: "Password and errors",
                  stock: "Stock", gold: "Gold", usd: "EUR / USD", news: "News",
                  calendar: "Calendar panel", cpu: "CPU panel", memory: "Memory panel",
                  power: "Power panel", weather: "Weather", player: "Player",
                  notification: "Notifications" })[id] || id
    }
    function move(from, to) {
        if (from === to) return
        const target = targetIndex(from, to)
        if (target >= 0) theme[setting] = LockLayout.move(entries, from, target)
    }
    function setVisible(id, visible) {
        if (id === "avatar") theme.lockShowAvatar = visible
        else if (id !== "password") theme[setting] = LockLayout.setVisible(entries, id, visible)
    }
    function setPosition(id, x, y) {
        theme[setting] = LockLayout.setPosition(entries, id, x, y)
    }
    function positionedWidth(item) {
        return typeof item.width === "number" ? Math.min(960, item.width * 960)
            : Math.min(fixed(item.id) ? 360 : 600, 960)
    }
    function positionedHeight(item, panel) {
        return typeof item.height === "number" ? Math.min(540, item.height * 540) : panel.height
    }
    function setSize(id, width, height) {
        theme[setting] = LockLayout.setSize(entries, id, width, height)
    }
    function clearSize(id) {
        theme[setting] = entries.map(function(item) {
            if (item.id !== id) return item
            const result = Object.assign({}, item)
            delete result.width
            delete result.height
            return result
        })
    }
    function reset() {
        if (kind === "auth") theme.lockShowAvatar = true
        theme[setting] = LockLayout.defaults(kind, true)
    }

    QtObject {
        id: previewData
        property var snapshots: ({})
        property var failures: ({})
        property string stockUrl: ""
        property string goldUrl: ""
        property string newsUrl: ""
        function status(name, age) { return "Preview" }
        function timeText(value) { return "" }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: editor.kind === "widgets"
        Label { text: "Layout"; color: editor.theme.ink }
        ComboBox {
            objectName: "widget-layout-mode"
            Layout.fillWidth: true
            model: ["Manual", "Auto grid"]
            currentIndex: editor.theme.lockWidgetLayoutMode === "grid" ? 1 : 0
            onActivated: editor.theme.lockWidgetLayoutMode = currentIndex === 1 ? "grid" : "manual"
            Accessible.name: "Panel layout mode"
        }
    }

    Loader {
        id: previewLoader
        Layout.fillWidth: true
        Layout.preferredHeight: active ? width * 9 / 16 : 0
        active: editor.kind === "widgets"
        sourceComponent: Component {
            Rectangle {
                id: preview
                property alias screen: previewScreen
                objectName: "widget-preview"
                color: "#242b29"
                border.color: editor.theme.sep
                clip: true

                Item {
                    id: previewCanvas
                    width: 960
                    height: 540
                    scale: preview.width / width
                    transformOrigin: Item.TopLeft

                    Rectangle {
                        id: previewWallpaper
                        anchors.fill: parent
                        color: "#789985"
                        visible: false
                        Repeater {
                            model: 12
                            Rectangle {
                                required property int index
                                x: index * 80
                                width: 40
                                height: previewWallpaper.height
                                color: "#b0c7ba"
                            }
                        }
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: previewWallpaper
                        blurEnabled: true
                        blur: editor.theme.lockBlur
                        blurMax: 32
                    }
                    MultiEffect {
                        id: previewPanelWallpaper
                        anchors.fill: parent
                        source: previewWallpaper
                        blurEnabled: true
                        blur: editor.theme.lockPanelBlur
                        blurMax: 32
                        visible: false
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "black"
                        opacity: editor.theme.lockDim
                    }
                    Lock.SecondaryScreen {
                        id: previewScreen
                        objectName: "preview-screen"
                        anchors.fill: parent
                        mode: 1
                        enabled: false
                        dataService: previewData
                        widgetLayout: editor.entries
                        widgetLayoutMode: editor.theme.lockWidgetLayoutMode
                        panelOpacity: editor.theme.lockPanelOpacity
                        panelBlur: editor.theme.lockPanelBlur
                        wallpaperDim: editor.theme.lockDim
                        blurredPanelWallpaper: previewPanelWallpaper
                    }

                    Repeater {
                        id: previewHandles
                        model: editor.entries
                        delegate: Rectangle {
                            id: handle
                            required property var modelData
                            readonly property var panel: previewScreen.panelFor(modelData.id)
                            readonly property point panelPoint: {
                                if (!panel) return Qt.point(0, 0)
                                const panelX = panel.x
                                const panelY = panel.y
                                const offset = previewScreen.dashboardOffset
                                const position = panel.mapToItem(previewScreen, 0, 0)
                                return Qt.point(position.x, position.y)
                            }
                            objectName: "preview-" + modelData.id
                            visible: modelData.visible && panel !== null
                            width: panel ? Math.min(previewCanvas.width, panel.width) : 0
                            height: panel ? Math.min(previewCanvas.height, panel.height) : 0
                            x: dragArea.dragging ? dragArea.dragX : Math.max(0, Math.min(previewCanvas.width - width, panelPoint.x))
                            y: dragArea.dragging ? dragArea.dragY : Math.max(0, Math.min(previewCanvas.height - height, panelPoint.y))
                            color: "transparent"
                            border.color: editor.theme.seal
                            border.width: dragArea.dragging || activeFocus ? 3 : 1
                            radius: 4
                            z: dragArea.dragging || activeFocus ? 10 : editor.selectedPanel === modelData.id ? 5 : 1
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: "Position " + editor.title(modelData.id)
                            Keys.onPressed: function(event) {
                                if (editor.theme.lockWidgetLayoutMode === "grid") return
                                const dx = event.key === Qt.Key_Left ? -0.02 : event.key === Qt.Key_Right ? 0.02 : 0
                                const dy = event.key === Qt.Key_Up ? -0.02 : event.key === Qt.Key_Down ? 0.02 : 0
                                if (dx === 0 && dy === 0) return
                                const targetWidth = editor.positionedWidth(modelData)
                                const handles = previewHandles
                                const selectedId = modelData.id
                                editor.setPosition(modelData.id,
                                    Math.max(0, panelPoint.x) / Math.max(1, previewCanvas.width - targetWidth) + dx,
                                    Math.max(0, panelPoint.y) / Math.max(1, previewCanvas.height - editor.positionedHeight(modelData, panel)) + dy)
                                Qt.callLater(function() {
                                    if (!handles) return
                                    for (let index = 0; index < handles.count; index++) {
                                        const item = handles.itemAt(index)
                                        if (item && item.modelData.id === selectedId) {
                                            item.forceActiveFocus()
                                            break
                                        }
                                    }
                                })
                                event.accepted = true
                            }
                            Text {
                                anchors.centerIn: parent
                                width: parent.width - 8
                                text: editor.title(handle.modelData.id)
                                color: "white"
                                font.pixelSize: 22
                                font.bold: true
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }
                            MouseArea {
                                id: dragArea
                                objectName: "preview-drag-" + handle.modelData.id
                                anchors.fill: parent
                                cursorShape: editor.theme.lockWidgetLayoutMode === "grid" ? Qt.PointingHandCursor : Qt.SizeAllCursor
                                preventStealing: true
                                property real dragX: 0
                                property real dragY: 0
                                property bool dragging: false
                                property point startPoint
                                property point startPosition
                                onPressed: function(mouse) {
                                    editor.selectedPanel = handle.modelData.id
                                    handle.forceActiveFocus()
                                    if (editor.theme.lockWidgetLayoutMode === "grid") return
                                    startPoint = mapToItem(previewCanvas, mouse.x, mouse.y)
                                    startPosition = Qt.point(Math.max(0, Math.min(previewCanvas.width - handle.width, handle.panelPoint.x)),
                                        Math.max(0, Math.min(previewCanvas.height - handle.height, handle.panelPoint.y)))
                                    dragX = startPosition.x
                                    dragY = startPosition.y
                                    dragging = true
                                }
                                onPositionChanged: function(mouse) {
                                    if (!pressed || !dragging) return
                                    const point = mapToItem(previewCanvas, mouse.x, mouse.y)
                                    dragX = Math.max(0, Math.min(previewCanvas.width - handle.width, startPosition.x + point.x - startPoint.x))
                                    dragY = Math.max(0, Math.min(previewCanvas.height - handle.height, startPosition.y + point.y - startPoint.y))
                                }
                                onReleased: {
                                    if (!dragging) return
                                    const actualWidth = editor.positionedWidth(handle.modelData)
                                    const actualHeight = editor.positionedHeight(handle.modelData, handle.panel)
                                    editor.setPosition(handle.modelData.id,
                                        dragX / Math.max(1, previewCanvas.width - actualWidth),
                                        dragY / Math.max(1, previewCanvas.height - actualHeight))
                                    dragging = false
                                }
                                onCanceled: dragging = false
                            }
                        }
                    }
                }
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: editor.kind === "widgets" && editor.selectedEntry !== null
        text: editor.selectedEntry ? editor.title(editor.selectedPanel) : ""
        color: editor.theme.ink
        elide: Text.ElideRight
    }
    RowLayout {
        Layout.fillWidth: true
        visible: editor.kind === "widgets" && editor.selectedEntry !== null
        Label { text: "W %"; color: editor.theme.ink }
        SpinBox {
            id: widthControl
            objectName: "panel-width"
            Layout.fillWidth: true
            Layout.minimumWidth: 60
            Layout.maximumWidth: 120
            from: 1; to: 100; editable: true
            value: editor.selectedEntry && typeof editor.selectedEntry.width === "number" ? Math.round(editor.selectedEntry.width * 100) : editor.selectedPreviewPanel ? Math.max(1, Math.round(editor.selectedPreviewPanel.width / 960 * 100)) : 100
            Accessible.name: "Panel width percent of screen"
            onValueModified: editor.setSize(editor.selectedPanel, value / 100, heightControl.value / 100)
        }
        Label { text: "H %"; color: editor.theme.ink }
        SpinBox {
            id: heightControl
            objectName: "panel-height"
            Layout.fillWidth: true
            Layout.minimumWidth: 60
            Layout.maximumWidth: 120
            from: 1; to: 100; editable: true
            value: editor.selectedEntry && typeof editor.selectedEntry.height === "number" ? Math.round(editor.selectedEntry.height * 100) : editor.selectedPreviewPanel ? Math.max(1, Math.round(editor.selectedPreviewPanel.height / 540 * 100)) : 100
            Accessible.name: "Panel height percent of screen"
            onValueModified: editor.setSize(editor.selectedPanel, widthControl.value / 100, value / 100)
        }
    }
    Button {
        objectName: "panel-size-reset"
        visible: editor.kind === "widgets" && editor.selectedEntry !== null
        text: "Auto size"
        enabled: editor.selectedEntry !== null && typeof editor.selectedEntry.width === "number"
        onClicked: editor.clearSize(editor.selectedPanel)
    }

    Column {
        id: list
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: editor.entries
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                objectName: "layout-" + modelData.id
                width: list.width
                height: 40
                radius: 4
                color: editor.dropIndex === index ? editor.theme.fillHover : editor.theme.fillIdle
                border.color: editor.dropIndex === index ? editor.theme.seal : editor.theme.sep

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 6
                    spacing: 4

                    Item {
                        Layout.preferredWidth: 32
                        Layout.fillHeight: true
                        Text {
                            anchors.centerIn: parent
                            text: editor.fixed(row.modelData.id) ? "" : "\u2630"
                            color: editor.theme.sumiHi
                            font.pixelSize: 16
                        }
                        MouseArea {
                            id: dragHandle
                            objectName: "drag-" + row.modelData.id
                            anchors.fill: parent
                            enabled: !editor.fixed(row.modelData.id)
                            cursorShape: Qt.SizeVerCursor
                            preventStealing: true
                            onPressed: { editor.dragIndex = row.index; editor.dropIndex = row.index }
                            onPositionChanged: function(mouse) {
                                if (!pressed) return
                                var point = dragHandle.mapToItem(list, mouse.x, mouse.y)
                                editor.dropIndex = Math.max(0, Math.min(editor.entries.length - 1, Math.floor(point.y / 44)))
                            }
                            onReleased: {
                                var from = editor.dragIndex
                                var to = editor.dropIndex
                                editor.dragIndex = -1
                                editor.dropIndex = -1
                                editor.move(from, to)
                            }
                            onCanceled: { editor.dragIndex = -1; editor.dropIndex = -1 }
                            ToolTip.visible: containsMouse
                            ToolTip.text: "Drag to reorder"
                            hoverEnabled: true
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: editor.title(row.modelData.id)
                        color: editor.theme.ink
                        font.family: editor.theme.mono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                    Button {
                        objectName: "select-" + row.modelData.id
                        text: "\u25ce"
                        visible: editor.kind === "widgets"
                        enabled: row.modelData.visible
                        implicitWidth: 30; implicitHeight: 30
                        Accessible.name: "Select " + editor.title(row.modelData.id) + " in preview"
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.name
                        onClicked: editor.selectedPanel = row.modelData.id
                    }
                    Button {
                        objectName: "up-" + row.modelData.id
                        text: "\u2191"
                        visible: !editor.fixed(row.modelData.id)
                        enabled: editor.targetIndex(row.index, row.index - 1) >= 0
                        implicitWidth: 30; implicitHeight: 30
                        Accessible.name: "Move " + editor.title(row.modelData.id) + " up"
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.name
                        onClicked: editor.move(row.index, row.index - 1)
                    }
                    Button {
                        objectName: "down-" + row.modelData.id
                        text: "\u2193"
                        visible: !editor.fixed(row.modelData.id)
                        enabled: editor.targetIndex(row.index, row.index + 1) >= 0
                        implicitWidth: 30; implicitHeight: 30
                        Accessible.name: "Move " + editor.title(row.modelData.id) + " down"
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.name
                        onClicked: editor.move(row.index, row.index + 1)
                    }
                    CheckBox {
                        objectName: "show-" + row.modelData.id
                        checked: row.modelData.visible
                        enabled: row.modelData.id !== "password"
                        implicitWidth: 30; implicitHeight: 30
                        Accessible.name: "Show " + editor.title(row.modelData.id)
                        ToolTip.visible: hovered
                        ToolTip.text: enabled ? Accessible.name : "Password is always shown"
                        onToggled: editor.setVisible(row.modelData.id, checked)
                    }
                }
            }
        }
    }
    Button {
        text: "Reset layout"
        Accessible.name: "Reset " + (editor.kind === "auth" ? "authentication" : "widget") + " layout"
        onClicked: editor.reset()
    }
}