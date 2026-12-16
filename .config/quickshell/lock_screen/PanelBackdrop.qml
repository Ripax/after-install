import QtQuick

Item {
    id: backdrop
    required property var screen
    anchors.fill: parent
    z: -1
    clip: true
    readonly property point screenPoint: {
        const panelX = parent.x
        const panelY = parent.y
        const offset = screen.dashboardOffset
        const horizontalOffset = screen.dashboardHorizontalOffset
        return mapToItem(screen, 0, 0)
    }
    ShaderEffectSource {
        objectName: "panel-blur"
        anchors.fill: parent
        sourceItem: backdrop.screen.blurredPanelWallpaper
        sourceRect: Qt.rect(backdrop.screenPoint.x, backdrop.screenPoint.y, width, height)
        live: true
        visible: backdrop.screen.panelBlur > 0 && backdrop.screen.blurredPanelWallpaper !== null
    }
    Rectangle {
        anchors.fill: parent
        visible: backdrop.screen.panelBlur > 0 && backdrop.screen.blurredPanelWallpaper !== null
        color: Qt.rgba(0, 0, 0, Math.max(0, Math.min(1, backdrop.screen.wallpaperDim)))
    }
    Rectangle {
        objectName: "panel-background"
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, Math.max(0, Math.min(1, backdrop.screen.panelOpacity)))
    }
}