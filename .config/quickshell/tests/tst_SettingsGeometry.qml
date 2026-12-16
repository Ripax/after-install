import QtQuick
import QtTest

TestCase {
    id: testCase
    name: "SettingsGeometry"
    when: windowShown
    visible: true
    width: 900
    height: 700

    QtObject {
        id: testTheme
        property color paper: "white"
        property color pillBorder: "gray"
        property color ink: "black"
        property color sumi: "gray"
        property color sumiHi: "gray"
        property color seal: "red"
        property color fillActive: "gray"
        property color fillHover: "gray"
        property color fillIdle: "white"
        property color sep: "gray"
        property string mono: "monospace"
        property string barPosition: "top"
        property string workspaceMode: "10"
        property string workspaceStyle: "default"
        property real barOpacity: 1
        property real pillOpacity: 1
        property bool styleFrost: false
        property bool styleBorder: false
        property bool styleShadow: false
        property bool styleRadiusSmall: false
        property var barColorOptions: []
        property string barColor: ""
        property bool hasBacklight: true
        property bool modCpu: true
        property bool modMemory: true
        property bool modBrightness: true
        property bool modBluetooth: true
        property bool modNetwork: true
        property bool modVolume: true
        property bool modMpris: true
        property bool modClaude: true
        property bool modPower: true
        property bool modStatus: true
        property bool modQuick: true
        property string networkMode: ""
        property string currentThemeName: "Test"
        property string pickerStyle: "carousel"
        property bool clock12h: false
        property bool weatherImperial: false
        property string lockOutput: ""
        property int lockSecondaryMode: 0
        property string lockPhotoDirectory: ""
        property int lockPhotoInterval: 60
        property real lockBlur: 0
        property real lockPanelOpacity: 0
        property real lockPanelBlur: 0
        property real lockDim: 0
        property bool lockShowAvatar: true
        property bool lockClock12h: false
        property var lockAuthLayout: []
        property var lockWidgetLayout: []
        property string lockWidgetLayoutMode: "manual"
        property string lockNotificationMode: "privacy"
        property string lockNewsUrl: ""
        property string lockGoldUrl: ""
        property string lockStockUrl: ""
    }
    QtObject {
        id: panel
        property var theme: testTheme
        property int page: 0
        property string batchMessage: "A status message that can wrap on narrow screens."
        property bool batchError: false
        property bool closed: false
        function close() { closed = true }
        function lockOutputOptions() { return [{label: "Automatic", value: ""}] }
    }
    QtObject {
        id: windowSettingsController
        property var draft: null
        property string message: ""
        property bool failed: false
        function update(value) {}
    }

    property var surface

    function initTestCase() {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../panels/SettingsPanel.qml"), false)
        request.send()
        compare(request.status, 200)
        const source = request.responseText
        const start = source.indexOf("        Rectangle {\n            id: surface")
        const end = source.lastIndexOf("\n    }\n}")
        verify(start >= 0 && end > start)
        const imports = 'import QtQuick\nimport QtQuick.Controls\nimport QtQuick.Layouts\nimport "../panels"\n'
        surface = Qt.createQmlObject(imports + source.slice(start, end), testCase, "settingsSurfaceUnderTest")
        verify(surface !== null)
    }

    function cleanupTestCase() { surface.destroy() }

    function init() {
        panel.closed = false
        surface.visible = true
        surface.forceActiveFocus()
        wait(0)
    }

    function test_header_and_viewport_data() {
        const rows = []
        const widths = [860, 600, 599, 400, 260, 200]
        for (let page = 0; page < 6; page++) {
            for (let index = 0; index < widths.length; index++)
                rows.push({tag: "page-" + page + "-width-" + widths[index], page: page, width: widths[index]})
        }
        return rows
    }

    function test_header_and_viewport(data) {
        panel.page = data.page
        surface.width = data.width
        surface.height = 300
        wait(30)
        const nav = findChild(surface, "settingsNavigation")
        const header = findChild(surface, "settingsHeader")
        const heading = findChild(surface, "settingsHeading")
        const close = findChild(surface, "settingsClose")
        const scroll = findChild(surface, "settingsScroll")
        const navPos = nav.mapToItem(surface, 0, 0)
        const headerPos = header.mapToItem(surface, 0, 0)
        const headingPos = heading.mapToItem(surface, 0, 0)
        const closePos = close.mapToItem(surface, 0, 0)
        const scrollPos = scroll.mapToItem(surface, 0, 0)
        verify(navPos.x + nav.width <= headerPos.x)
        verify(headingPos.x + heading.width <= closePos.x)
        verify(closePos.x >= 0 && closePos.x + close.width <= surface.width)
        verify(closePos.y + close.height <= scrollPos.y)
        verify(scroll.width >= 0 && scrollPos.x + scroll.width <= surface.width)
        verify(scroll.clip)
        if (scroll.contentItem.contentHeight > scroll.height) {
            scroll.contentItem.contentY = scroll.contentItem.contentHeight - scroll.height
            wait(0)
            verify(scroll.contentItem.contentY > 0)
            verify(closePos.y + close.height <= scroll.mapToItem(surface, 0, 0).y)
        }
    }

    function test_close_after_scrolling() {
        panel.page = 5
        surface.width = 400
        surface.height = 300
        wait(30)
        const scroll = findChild(surface, "settingsScroll")
        const close = findChild(surface, "settingsClose")
        scroll.contentItem.contentY = scroll.contentItem.contentHeight - scroll.height
        verify(scroll.contentItem.contentY > 0)
        mouseClick(close)
        verify(panel.closed)
    }

    function test_transparent_lock_panels_action() {
        panel.page = 4
        testTheme.lockSecondaryMode = 1
        testTheme.lockPanelOpacity = 0.9
        testTheme.lockPanelBlur = 0.9
        testTheme.lockDim = 0.45
        wait(30)
        const action = findChild(surface, "transparent-lock-panels")
        verify(action.enabled)
        action.clicked()
        compare(testTheme.lockPanelOpacity, 0)
        compare(testTheme.lockPanelBlur, 0)
        compare(testTheme.lockDim, 0.45)
        verify(!action.enabled)
    }

    function test_lock_panel_sliders() {
        panel.page = 4
        testTheme.lockSecondaryMode = 1
        testTheme.lockPanelOpacity = 0.5
        testTheme.lockPanelBlur = 0.5
        testTheme.lockDim = 0.45
        wait(30)
        const opacity = findChild(surface, "opacity-lockPanelOpacity")
        const blur = findChild(surface, "opacity-lockPanelBlur")
        opacity.forceActiveFocus()
        keyClick(Qt.Key_Right)
        fuzzyCompare(testTheme.lockPanelOpacity, 0.51, 0.001)
        blur.forceActiveFocus()
        keyClick(Qt.Key_Left)
        fuzzyCompare(testTheme.lockPanelBlur, 0.49, 0.001)
        compare(testTheme.lockDim, 0.45)
    }

    function test_escape_from_real_surface() {
        panel.page = 5
        surface.forceActiveFocus()
        verify(surface.activeFocus)
        keyClick(Qt.Key_Escape)
        verify(panel.closed)
    }
}