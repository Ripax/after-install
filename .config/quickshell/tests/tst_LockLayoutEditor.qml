import QtQuick
import QtTest
import "../panels" as Panels

TestCase {
    id: testCase
    name: "LockLayoutEditor"
    when: windowShown
    visible: true
    width: 500
    height: 1200

    QtObject {
        id: theme
        property var lockAuthLayout: []
        property var lockWidgetLayout: []
        property string lockWidgetLayoutMode: "manual"
        property bool lockShowAvatar: true
        property real lockPanelOpacity: 0
        property real lockPanelBlur: 0
        property real lockBlur: 0
        property real lockDim: 0
        property color fillHover: "#444444"
        property color fillIdle: "#222222"
        property color seal: "#ff4444"
        property color sep: "#777777"
        property color sumiHi: "white"
        property color ink: "white"
        property string mono: "monospace"
    }
    Panels.LockLayoutEditor {
        id: editor
        width: 450
        theme: theme
    }

    function init() {
        theme.lockAuthLayout = []
        theme.lockWidgetLayout = []
        theme.lockWidgetLayoutMode = "manual"
        theme.lockShowAvatar = true
        editor.kind = "auth"
        wait(50)
    }

    function test_password_is_required() {
        const password = findChild(editor, "show-password")
        verify(password.checked)
        verify(!password.enabled)
        editor.setVisible("password", false)
        verify(editor.entries[1].visible)
        editor.reset()
        verify(theme.lockShowAvatar)
    }

    function test_drag_and_buttons() {
        const handle = findChild(editor, "drag-clock")
        mousePress(handle, 16, 20)
        mouseMove(handle, 16, 64, 20)
        mouseRelease(handle, 16, 64)
        compare(editor.entries[0].id, "password")
        compare(editor.entries[1].id, "clock")
        mouseClick(findChild(editor, "up-clock"))
        compare(editor.entries[0].id, "clock")
        compare(editor.entries[1].id, "password")
        verify(editor.entries[1].visible)
    }

    function test_widgets() {
        editor.kind = "widgets"
        wait(50)
        mouseClick(findChild(editor, "show-calendar"))
        verify(editor.entries.find(function(entry) { return entry.id === "calendar" }).visible)
        wait(30)
        const calendarIndex = editor.entries.findIndex(function(entry) { return entry.id === "calendar" })
        const target = editor.targetIndex(calendarIndex, calendarIndex - 1)
        findChild(editor, "up-calendar").clicked()
        compare(editor.entries[target].id, "calendar")
        verify(editor.entries[target].visible)
        verify(!findChild(editor, "drag-weather").enabled)
        verify(!findChild(editor, "up-weather").enabled)
        verify(!findChild(editor, "down-notification").enabled)
        verify(!findChild(editor, "drag-player").enabled)
        verify(!findChild(editor, "up-player").enabled)
        verify(!findChild(editor, "down-player").enabled)
        verify(!findChild(editor, "drag-gold").enabled)
        verify(!findChild(editor, "up-gold").visible)
        verify(!findChild(editor, "down-gold").visible)
        compare(editor.title("gold"), "Gold")
        compare(editor.title("player"), "Player")
        wait(30)
        mouseClick(findChild(editor, "show-weather"))
        verify(!editor.entries.find(function(entry) { return entry.id === "weather" }).visible)
        editor.reset()
        verify(!editor.entries.find(function(entry) { return entry.id === "calendar" }).visible)
        compare(editor.entries[0].id, "news")
        verify(editor.entries.find(function(entry) { return entry.id === "weather" }).visible)
    }

    function test_fixed_gold_reordering() {
        editor.kind = "widgets"
        theme.lockWidgetLayout = [{ id: "news", visible: true }, { id: "gold", visible: false },
                                  { id: "calendar", visible: true }, { id: "power", visible: true }]
        wait(30)
        const original = JSON.stringify(editor.entries)
        editor.move(1, 0)
        compare(JSON.stringify(editor.entries), original)
        editor.move(2, 1)
        compare(editor.entries[0].id, "calendar")
        compare(editor.entries[1].id, "news")
        compare(editor.entries[2].id, "gold")
        verify(!editor.entries[2].visible)
        const saved = JSON.parse(JSON.stringify(theme.lockWidgetLayout))
        theme.lockWidgetLayout = []
        theme.lockWidgetLayout = saved
        compare(JSON.stringify(theme.lockWidgetLayout), JSON.stringify(saved))
        editor.setVisible("gold", true)
        verify(editor.entries[2].visible)
    }

    function test_preview_drag_and_keyboard() {
        editor.kind = "widgets"
        for (const id of ["news", "usd", "weather", "notification"]) editor.setVisible(id, false)
        wait(50)
        const handle = findChild(editor, "preview-drag-gold")
        verify(handle !== null)
        mousePress(handle, 40, 30)
        mouseMove(handle, 190, 130, 50)
        mouseRelease(handle, 190, 130)
        let entry = editor.entries.find(function(item) { return item.id === "gold" })
        verify(entry.x > 0 && entry.x <= 1)
        verify(entry.y > 0 && entry.y <= 1)
        const saved = JSON.parse(JSON.stringify(theme.lockWidgetLayout))
        theme.lockWidgetLayout = []
        theme.lockWidgetLayout = saved
        entry = editor.entries.find(function(item) { return item.id === "gold" })
        compare(entry.x, saved.find(function(item) { return item.id === "gold" }).x)
        editor.setVisible("gold", false)
        compare(editor.entries.find(function(item) { return item.id === "gold" }).x, entry.x)
        verify(!findChild(editor, "preview-gold").visible)
        editor.setVisible("gold", true)
        const preview = findChild(editor, "preview-gold")
        preview.forceActiveFocus()
        const previousX = editor.entries.find(function(item) { return item.id === "gold" }).x
        keyClick(Qt.Key_Left)
        verify(editor.entries.find(function(item) { return item.id === "gold" }).x < previousX)
        editor.reset()
        verify(editor.entries.find(function(item) { return item.id === "gold" }).x === undefined)
    }

    function test_notification_preview_without_notifications() {
        editor.kind = "widgets"
        for (const id of ["news", "gold", "usd", "weather"]) editor.setVisible(id, false)
        wait(50)
        const previewScreen = findChild(editor, "preview-screen")
        const panel = findChild(previewScreen, "panel-notification")
        const handle = findChild(editor, "preview-notification")
        const drag = findChild(editor, "preview-drag-notification")
        verify(panel.visible)
        verify(handle.visible && drag.enabled)
        mousePress(drag, 40, 20)
        mouseMove(drag, 150, -60, 50)
        mouseRelease(drag, 150, -60)
        const entry = editor.entries.find(function(item) { return item.id === "notification" })
        verify(entry.x > 0 && entry.x <= 1)
        verify(entry.y >= 0 && entry.y < 1)
        const saved = JSON.parse(JSON.stringify(theme.lockWidgetLayout))
        theme.lockWidgetLayout = []
        theme.lockWidgetLayout = saved
        compare(JSON.stringify(theme.lockWidgetLayout), JSON.stringify(saved))
        verify(findChild(editor, "preview-notification").visible)
    }

    function test_grid_mode_size_controls_and_manual_restoration() {
        editor.kind = "widgets"
        editor.setPosition("gold", 0.4, 0.6)
        editor.selectedPanel = "gold"
        const mode = findChild(editor, "widget-layout-mode")
        mode.currentIndex = 1
        mode.activated(1)
        compare(theme.lockWidgetLayoutMode, "grid")
        wait(50)
        const preview = findChild(editor, "preview-screen")
        const panel = preview.panelFor("gold")
        const handle = findChild(editor, "preview-gold")
        fuzzyCompare(handle.width, panel.width, 0.01)
        fuzzyCompare(handle.height, panel.height, 0.01)
        const widthControl = findChild(editor, "panel-width")
        const heightControl = findChild(editor, "panel-height")
        widthControl.forceActiveFocus()
        keyClick(Qt.Key_Down)
        verify(editor.selectedEntry.width > 0 && editor.selectedEntry.width < 1)
        heightControl.forceActiveFocus()
        keyClick(Qt.Key_Down)
        verify(editor.selectedEntry.height > 0 && editor.selectedEntry.height < 1)
        compare(editor.selectedEntry.x, 0.4)
        compare(editor.selectedEntry.y, 0.6)
        const saved = JSON.parse(JSON.stringify(theme.lockWidgetLayout))
        theme.lockWidgetLayout = []
        theme.lockWidgetLayout = saved
        compare(editor.selectedEntry.width, saved.find(function(item) { return item.id === "gold" }).width)
        mode.currentIndex = 0
        mode.activated(0)
        compare(theme.lockWidgetLayoutMode, "manual")
        compare(editor.selectedEntry.x, 0.4)
        compare(editor.selectedEntry.y, 0.6)
        fuzzyCompare(panel.x, 0.4 * (preview.width - panel.width), 0.01)
        fuzzyCompare(panel.y, 0.6 * (preview.height - panel.height), 0.01)
        findChild(editor, "panel-size-reset").clicked()
        verify(editor.selectedEntry.width === undefined)
        compare(editor.selectedEntry.x, 0.4)
    }
}