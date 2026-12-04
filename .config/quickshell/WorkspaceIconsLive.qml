import QtQuick
import Quickshell.Hyprland
import "modules" as V1
import "variants/V2/modules" as V2

Item {
    id: test

    property string workspaceStyle: "magic"
    property string workspaceMode: "active"
    property bool workspaceVisible: false
    property bool styleRadiusSmall: false
    property bool styleShadow: false
    property string barPosition: "top"
    property string mono: "monospace"
    property color seal: "white"
    property color pill: "black"
    property color pillBorder: "transparent"
    property color pillShadow: "transparent"
    property int wsPillPad: 0
    property int pillH: 28
    property int pillRadius: 4
    property int pillBorderW: 0
    property int panelButtonRadius: 4

    function widgetHasBorder(name) { return false }
    function widgetContentColor(name, fallback) { return fallback }
    function gotoWorkspace(id) {}

    V1.WorkspaceWidget { id: v1; root: test }
    V2.WorkspaceWidget { id: v2; root: test }

    function cells(item, result) {
        if (item.wsId !== undefined) result.push(item)
        for (var i = 0; i < item.children.length; i++) cells(item.children[i], result)
        return result
    }

    function verify(widget, enabled) {
        var delegates = cells(widget, [])
        var occupied = 0
        var loadedIcons = 0
        for (var i = 0; i < delegates.length; i++) {
            var cell = delegates[i]
            var windows = cell.workspace ? cell.workspace.toplevels.values : []
            if (!enabled) {
                if (cell.appWindow !== null) return false
                continue
            }
            if (windows.length === 0) {
                if (cell.appWindow !== null || cell.appIcon !== "") return false
                continue
            }
            occupied++
            if (windows.indexOf(cell.appWindow) === -1) return false
            for (var j = 0; j < windows.length; j++)
                if (windows[j].activated && cell.appWindow !== windows[j]) return false
            for (var k = 0; k < cell.children.length; k++) {
                var child = cell.children[k]
                if (child.status === Image.Ready && child.source.toString() === cell.appIcon)
                    loadedIcons++
            }
        }
        return !enabled || (occupied > 0 && loadedIcons > 0)
    }

    Timer {
        interval: 1500
        running: true
        onTriggered: {
            if (!test.verify(v1, true) || !test.verify(v2, true)) {
                console.error("Workspace app window selection failed")
                Qt.exit(1)
                return
            }
            test.workspaceStyle = "default"
            if (!test.verify(v1, false) || !test.verify(v2, false)) {
                console.error("Workspace app window selection remained active")
                Qt.exit(1)
                return
            }
            Qt.quit()
        }
    }
}