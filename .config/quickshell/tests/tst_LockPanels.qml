import QtQuick
import QtQuick.Effects
import QtTest
import "../lock_screen" as Lock
import "../panels" as Panels
import "../services" as Services

TestCase {
    id: testCase
    name: "LockPanels"
    when: windowShown
    visible: true
    width: 800
    height: 1400

    Services.LockDashboardState { id: dashboardData }
    QtObject {
        id: longGoldData
        property var snapshots: ({ gold: { value: 3000, asOf: "2026-12-15T12:00:00Z" } })
        property string stockUrl: ""
        property string goldUrl: ""
        property string newsUrl: ""
        property var failures: ({})
        function status(name, age) { return "Long status ".repeat(200) }
        function timeText(value) { return "Time" }
    }
    QtObject {
        id: fixture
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
        property int systemCpuPercent: 37
        property int systemMemPercent: 50
        property int systemMemUsedMiB: 4096
        property int systemMemTotalMiB: 8192
        property bool weatherImperial: false
        property int notifCount: 0
    }
    QtObject { id: battery; property bool isLaptopBattery: true; property real percentage: 0.42 }
    QtObject { id: power; property var device: battery; property string status: "Charging" }
    QtObject {
        id: weather
        property bool reportLoaded: false
        property bool reportUnavailable: false
        property string temp: ""
        property string desc: ""
        property string location: ""
    }
    QtObject { id: track; property string trackTitle: ""; property string trackArtist: "" }
    Rectangle { id: testWallpaper; width: 400; height: 800; visible: false; color: "red" }
    Rectangle {
        id: stripedWallpaper
        width: 200; height: 150; visible: false; color: "black"
        Repeater {
            model: 20
            Rectangle {
                required property int index
                x: index * 10; width: 5; height: 150; color: "white"
            }
        }
    }
    MultiEffect {
        id: testBlurredWallpaper
        width: stripedWallpaper.width; height: stripedWallpaper.height
        visible: false
        source: stripedWallpaper
        blurEnabled: true
        blurMax: 32
        blur: screen.panelBlur
    }
    Item {
        id: pixelScene
        y: 900
        width: 200
        height: 150
        visible: false
        Rectangle { anchors.fill: parent; color: "#80c080" }
        Rectangle { anchors.fill: parent; color: "black"; opacity: pixelScreen.wallpaperDim }
        Lock.SecondaryScreen {
            id: pixelScreen
            anchors.fill: parent
            mode: 1
            dataService: dashboardData
            systemData: fixture
            widgetLayout: [{ id: "notification", visible: true, x: 0, y: 0, width: 1, height: 1 }]
        }
    }
    QtObject { id: media; property var player: null; property bool playing: false }
    QtObject {
        id: notifications
        property bool countAvailable: false
        property bool detailsAvailable: false
        property var pending: []
        property int actionCount: 0
        function openNotification(entry) { actionCount++ }
        function dismissOne(entry) { actionCount++ }
        function dismissAll() { actionCount++ }
    }
    Lock.SecondaryScreen {
        id: screen
        width: 400
        height: 800
        mode: 1
        dataService: dashboardData
        systemData: fixture
        powerData: power
        weatherData: weather
        mediaData: media
        notificationData: notifications
        widgetLayout: fixture.lockWidgetLayout
        widgetLayoutMode: fixture.lockWidgetLayoutMode
    }
    Lock.SecondaryScreen {
        id: secondScreen
        width: 400; height: 800; visible: false; mode: 1
        dataService: dashboardData
        systemData: fixture
        powerData: power; weatherData: weather; mediaData: media; notificationData: notifications
        widgetLayout: fixture.lockWidgetLayout
        widgetLayoutMode: fixture.lockWidgetLayoutMode
    }
    Panels.LockLayoutEditor {
        id: editor
        x: 420
        width: 360
        theme: fixture
        kind: "widgets"
    }
    Panels.CalendarGrid {
        id: popupGrid
        x: 420
        y: 400
        width: 280
        interactive: true
        cells: [{ day: 1, today: false }]
        onDaySelected: function(day) { selectedDay = day }
    }

    function init() {
        fixture.lockWidgetLayout = []
        fixture.lockWidgetLayoutMode = "manual"
        fixture.lockPanelOpacity = 0
        fixture.lockPanelBlur = 0
        fixture.lockBlur = 0
        fixture.lockDim = 0
        pixelScene.visible = false
        pixelScreen.panelOpacity = 0
        pixelScreen.panelBlur = 0
        pixelScreen.wallpaperDim = 0
        pixelScreen.widgetLayout = [{ id: "notification", visible: true, x: 0, y: 0, width: 1, height: 1 }]
        screen.width = 400
        screen.height = 800
        screen.mode = 1
        screen.panelOpacity = 0
        screen.panelBlur = 0
        screen.blurredPanelWallpaper = null
        fixture.notifCount = 0
        fixture.weatherImperial = false
        power.device = battery
        battery.isLaptopBattery = true
        battery.percentage = 0.42
        power.status = "Charging"
        weather.reportLoaded = false
        weather.reportUnavailable = false
        weather.temp = ""
        weather.desc = ""
        weather.location = ""
        media.player = null
        media.playing = false
        notifications.countAvailable = false
        notifications.detailsAvailable = false
        notifications.pending = []
        notifications.actionCount = 0
        screen.notificationMode = "privacy"
        secondScreen.notificationMode = "privacy"
        wait(30)
    }

    function test_headerless_transparent_dashboard() {
        fixture.lockWidgetLayout = [
            { id: "calendar", visible: true }, { id: "cpu", visible: true },
            { id: "power", visible: true, x: 0.25, y: 0.75, width: 0.4, height: 0.2 },
            { id: "news", visible: false }, { id: "gold", visible: false },
            { id: "usd", visible: false }, { id: "weather", visible: false },
            { id: "notification", visible: false }
        ]
        screen.width = 960
        screen.height = 540
        screen.panelOpacity = 0.6
        screen.panelBlur = 0.7
        screen.blurredPanelWallpaper = testWallpaper
        wait(30)

        const dashboard = findChild(screen, "lock-dashboard")
        const calendar = screen.panelFor("calendar")
        const cpu = screen.panelFor("cpu")
        const powerPanel = screen.panelFor("power")
        function containsText(item, text) {
            if (item.text === text) return true
            return item.children && item.children.some(function(child) { return containsText(child, text) })
        }
        compare(screen.color, Qt.rgba(0, 0, 0, 0))
        verify(!containsText(dashboard, "Dashboard"))
        verify(!containsText(dashboard, "Indicative quotes, not trading prices"))
        compare(calendar.y, 0)
        compare(calendar.mapToItem(screen, 0, 0).y, 32)
        compare(cpu.y, calendar.y + calendar.height + 20)
        fuzzyCompare(powerPanel.x, 0.25 * (screen.width - powerPanel.width), 0.01)
        fuzzyCompare(powerPanel.y, 0.75 * (screen.height - powerPanel.height), 0.01)
        fuzzyCompare(findChild(calendar, "panel-background").color.a, 0.6, 0.01)
        verify(findChild(calendar, "panel-blur").visible)

        const preview = findChild(editor, "preview-screen")
        for (const id of ["calendar", "cpu", "power"]) {
            const actual = screen.panelFor(id), sample = preview.panelFor(id)
            fuzzyCompare(actual.mapToItem(screen, 0, 0).x, sample.mapToItem(preview, 0, 0).x, 0.01)
            fuzzyCompare(actual.mapToItem(screen, 0, 0).y, sample.mapToItem(preview, 0, 0).y, 0.01)
        }
    }

    function test_position_resize_visibility_and_appearance() {
        fixture.lockWidgetLayout = [{ id: "notification", visible: true, x: 0.25, y: 0.75 },
                                    { id: "news", visible: true, x: 0.8, y: 0.1 },
                                    { id: "calendar", visible: true, x: 1, y: 1 }]
        const notification = findChild(screen, "panel-notification")
        const news = findChild(screen, "widget-news")
        const calendar = findChild(screen, "panel-calendar")
        for (const size of [[1920, 1080], [800, 600], [200, 150]]) {
            screen.width = size[0]; screen.height = size[1]
            wait(20)
            fuzzyCompare(notification.x, 0.25 * (screen.width - notification.width), 0.01)
            fuzzyCompare(notification.y, 0.75 * (screen.height - notification.height), 0.01)
            for (const item of [notification, news, calendar]) {
                verify(item.x >= 0 && item.y >= 0)
                verify(item.x + item.width <= screen.width + 0.01)
                verify(item.y + item.height <= screen.height + 0.01)
            }
        }
        const background = findChild(notification, "panel-background")
        const blur = findChild(notification, "panel-blur")
        compare(background.color, Qt.rgba(0, 0, 0, 0))
        verify(!blur.visible)
        screen.blurredPanelWallpaper = testWallpaper
        screen.panelOpacity = 0.6
        screen.panelBlur = 0.7
        fuzzyCompare(background.color.a, 0.6, 0.01)
        verify(blur.visible)
        compare(blur.sourceItem, testWallpaper)
        fuzzyCompare(blur.sourceRect.x, notification.x, 0.01)
        fuzzyCompare(blur.sourceRect.y, notification.y, 0.01)
        screen.mode = 0
        verify(!notification.visible && !news.visible && !calendar.visible)
        screen.mode = 1
        editor.setVisible("notification", false)
        verify(!notification.visible)
        compare(editor.entries.find(function(item) { return item.id === "notification" }).x, 0.25)
    }

    function test_grid_geometry_visibility_and_scrolling() {
        fixture.lockWidgetLayout = [
            { id: "news", visible: true, x: 0.8, y: 0.2 }, { id: "gold", visible: true },
            { id: "usd", visible: true }, { id: "stock", visible: true }, { id: "calendar", visible: true },
            { id: "cpu", visible: true }, { id: "memory", visible: true }, { id: "power", visible: true },
            { id: "weather", visible: true }, { id: "player", visible: true }, { id: "notification", visible: true }
        ]
        const saved = JSON.stringify(fixture.lockWidgetLayout)
        fixture.lockWidgetLayoutMode = "grid"
        const ids = ["news", "gold", "usd", "stock", "calendar", "cpu", "memory", "power", "weather", "player", "notification"]
        for (const size of [[1920, 1080], [800, 600], [400, 300], [200, 150]]) {
            screen.width = size[0]; screen.height = size[1]
            wait(30)
            const panels = ids.map(function(id) { return screen.panelFor(id) })
            for (const panel of panels) {
                verify(panel.visible)
                verify(panel.x >= 0 && panel.y >= 0 && panel.width > 0 && panel.height > 0)
                verify(panel.x + panel.width <= screen.width + 0.01 && panel.y + panel.height <= screen.gridContentHeight + 0.01)
            }
            for (let first = 0; first < panels.length; first++) for (let second = first + 1; second < panels.length; second++) {
                const a = panels[first], b = panels[second]
                verify(a.x + a.width <= b.x + 0.01 || b.x + b.width <= a.x + 0.01 ||
                    a.y + a.height <= b.y + 0.01 || b.y + b.height <= a.y + 0.01)
            }
        }
        const gridDashboard = findChild(screen, "lock-dashboard")
        verify(gridDashboard.contentHeight > gridDashboard.height)
        gridDashboard.contentY = gridDashboard.contentHeight - gridDashboard.height
        verify(gridDashboard.contentY > 0)
        const lastPoint = screen.panelFor("notification").mapToItem(screen, 0, 0)
        verify(lastPoint.y < screen.height)
        screen.blurredPanelWallpaper = testWallpaper
        screen.panelBlur = 0.5
        const gridBlur = findChild(screen.panelFor("notification"), "panel-blur")
        fuzzyCompare(gridBlur.sourceRect.y, lastPoint.y, 0.01)
        gridDashboard.contentY = 0
        notifications.countAvailable = true
        fixture.notifCount = 0
        verify(!screen.panelFor("notification").visible)
        verify(screen.gridLayout.notification === undefined)
        fixture.notifCount = 1
        verify(screen.panelFor("notification").visible)
        screen.notificationMode = "open"
        notifications.detailsAvailable = true
        notifications.pending = [{ appName: "Mail", summary: "Private", body: "Long message\n".repeat(100) }]
        wait(30)
        const viewport = findChild(screen.panelFor("notification"), "panel-viewport-notification")
        verify(viewport.contentHeight > viewport.height && viewport.interactive)
        screen.notificationMode = "privacy"
        verify(!findChild(screen, "lock-notification-browser").openMode)
        compare(JSON.stringify(fixture.lockWidgetLayout), saved)
        fixture.lockWidgetLayoutMode = "manual"
        fuzzyCompare(screen.panelFor("news").x, 0.8 * (screen.width - screen.panelFor("news").width), 0.01)
    }

    function test_custom_size_across_output_and_modes() {
        dashboardData.snapshots = ({ news: { stories: [{ title: "Long story ".repeat(100), published: "2026-12-15T12:00:00Z" }] } })
        fixture.lockWidgetLayout = [{ id: "news", visible: true, x: 0.5, y: 0.5, width: 0.4, height: 0.25 },
                                    { id: "gold", visible: false }, { id: "usd", visible: false },
                                    { id: "weather", visible: false }, { id: "notification", visible: false }]
        const panel = screen.panelFor("news")
        for (const size of [[800, 600], [400, 300]]) {
            screen.width = size[0]; screen.height = size[1]
            wait(20)
            fuzzyCompare(panel.width, screen.width * 0.4, 0.01)
            fuzzyCompare(panel.height, screen.height * 0.25, 0.01)
            fuzzyCompare(panel.x, (screen.width - panel.width) * 0.5, 0.01)
            fuzzyCompare(panel.y, (screen.height - panel.height) * 0.5, 0.01)
            verify(panel.contentHeight > panel.height && panel.interactive)
        }
        const saved = JSON.stringify(fixture.lockWidgetLayout)
        fixture.lockWidgetLayoutMode = "grid"
        wait(20)
        fuzzyCompare(panel.width, screen.width * 0.4, 0.01)
        fuzzyCompare(panel.height, screen.height * 0.25, 0.01)
        fixture.lockWidgetLayoutMode = "manual"
        compare(JSON.stringify(fixture.lockWidgetLayout), saved)
        fuzzyCompare(panel.x, (screen.width - panel.width) * 0.5, 0.01)
        dashboardData.snapshots = ({})
    }

    function test_grid_preview_matches_screen_at_same_size() {
        fixture.lockWidgetLayout = [{ id: "news", visible: true, x: 0.3, y: 0.4, width: 0.2, height: 0.25 },
                                    { id: "gold", visible: true }, { id: "weather", visible: true },
                                    { id: "notification", visible: true }]
        fixture.lockWidgetLayoutMode = "grid"
        screen.width = 960; screen.height = 540
        wait(30)
        const preview = findChild(editor, "preview-screen")
        for (const id of ["news", "gold", "weather", "notification"]) {
            const actual = screen.panelFor(id), sample = preview.panelFor(id)
            fuzzyCompare(actual.x, sample.x, 0.01)
            fuzzyCompare(actual.y, sample.y, 0.01)
            fuzzyCompare(actual.width, sample.width, 0.01)
            fuzzyCompare(actual.height, sample.height, 0.01)
        }
    }

    function test_wallpaper_blur_pixels() {
        if (screen.GraphicsInfo.api === GraphicsInfo.Software)
            skip("Panel blur requires a GPU-backed Qt Quick renderer")
        screen.width = 200; screen.height = 150
        fixture.lockWidgetLayout = [{ id: "notification", visible: true, x: 0, y: 0 }]
        screen.blurredPanelWallpaper = testBlurredWallpaper
        screen.panelBlur = 0.01
        wait(100)
        const sharp = grabImage(screen).pixel(2, 2)
        screen.panelBlur = 1
        wait(100)
        const blurred = grabImage(screen).pixel(2, 2)
        verify(sharp.r > blurred.r + 0.05, "Expected blur to soften the white stripe: " + sharp + " versus " + blurred)
    }

    function test_live_panel_opacity_pixels() {
        verify(pixelScreen.GraphicsInfo.api !== GraphicsInfo.Software, "GPU renderer required")
        pixelScene.visible = true
        wait(100)
        const clear = grabImage(pixelScene).pixel(3, 3)
        fuzzyCompare(clear.r, 128 / 255, 0.03)
        fuzzyCompare(clear.g, 192 / 255, 0.03)
        pixelScreen.panelOpacity = 0.5
        wait(100)
        const half = grabImage(pixelScene).pixel(3, 3)
        fuzzyCompare(half.r, clear.r * 0.5, 0.03)
        fuzzyCompare(half.g, clear.g * 0.5, 0.03)
        pixelScreen.panelOpacity = 1
        wait(100)
        const opaque = grabImage(pixelScene).pixel(3, 3)
        verify(opaque.r < 0.03 && opaque.g < 0.03 && opaque.b < 0.03)
        pixelScreen.panelOpacity = 0
        pixelScreen.wallpaperDim = 0.4
        wait(100)
        const dimmed = grabImage(pixelScene).pixel(3, 3)
        fuzzyCompare(dimmed.g, clear.g * 0.6, 0.03)
    }

    function test_each_panel_transparent_pixels() {
        verify(pixelScreen.GraphicsInfo.api !== GraphicsInfo.Software, "GPU renderer required")
        const ids = ["news", "gold", "usd", "stock", "calendar", "cpu", "memory", "power", "weather", "player", "notification"]
        pixelScene.visible = true
        for (const id of ids) {
            pixelScreen.widgetLayout = ids.map(function(entry) {
                return { id: entry, visible: entry === id, x: 0, y: 0, width: 1, height: 1 }
            })
            pixelScreen.panelOpacity = 0
            wait(50)
            verify(pixelScreen.panelFor(id).visible, id + " should be visible")
            const clear = grabImage(pixelScene).pixel(2, 2)
            fuzzyCompare(clear.r, 128 / 255, 0.03, id + " red")
            fuzzyCompare(clear.g, 192 / 255, 0.03, id + " green")
            pixelScreen.panelOpacity = 0.9
            wait(50)
            const dark = grabImage(pixelScene).pixel(2, 2)
            verify(dark.g < clear.g * 0.15, id + " should honor panel opacity")
        }
    }

    function test_preview_panel_opacity_pixels() {
        const preview = findChild(editor, "widget-preview")
        const previewScreen = findChild(editor, "preview-screen")
        verify(previewScreen.GraphicsInfo.api !== GraphicsInfo.Software, "GPU renderer required")
        fixture.lockWidgetLayout = [{ id: "notification", visible: true, x: 0, y: 0, width: 0.5, height: 0.5 }]
        wait(100)
            const point = previewScreen.mapToItem(testCase, 10, 240)
            const clear = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
            verify(clear.g > 0.3, "Transparent preview should show the sample wallpaper: " + clear)
        fixture.lockPanelOpacity = 0.5
        wait(100)
        const half = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
        verify(Math.abs(half.g - clear.g * 0.5) < 0.04,
            "Preview sample " + point + " in " + preview.width + "x" + preview.height + ": " + clear + " -> " + half
            + "; opacity " + previewScreen.panelOpacity + "; panel visible " + previewScreen.panelFor("notification").visible)
        fixture.lockPanelOpacity = 1
        wait(100)
        const opaque = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
        verify(opaque.r < 0.04 && opaque.g < 0.04 && opaque.b < 0.04)
        fixture.lockPanelOpacity = 0
        fixture.lockDim = 0.4
        wait(100)
        const dimmed = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
        fuzzyCompare(dimmed.g, clear.g * 0.6, 0.04)
    }

    function test_preview_panel_blur_pixels() {
        const previewScreen = findChild(editor, "preview-screen")
        verify(previewScreen.GraphicsInfo.api !== GraphicsInfo.Software, "GPU renderer required")
        fixture.lockWidgetLayout = [{ id: "notification", visible: true, x: 0, y: 0, width: 0.5, height: 0.5 }]
        fixture.lockPanelBlur = 0.01
        wait(150)
        const point = previewScreen.mapToItem(testCase, 35, 240)
        const sharp = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
        fixture.lockPanelBlur = 1
        wait(150)
        const blurred = grabImage(testCase).pixel(Math.round(point.x), Math.round(point.y))
        verify(sharp.g > blurred.g + 0.01, "Preview blur should soften the wallpaper stripe: " + sharp + " versus " + blurred)
    }

    function test_blur_alignment_on_resize_and_scroll() {
        fixture.lockWidgetLayout = [{ id: "calendar", visible: true }, { id: "news", visible: false },
                                    { id: "gold", visible: false }, { id: "weather", visible: false },
                                    { id: "notification", visible: false }]
        screen.width = 1200
        screen.height = 200
        screen.panelBlur = 0.5
        screen.blurredPanelWallpaper = testWallpaper
        wait(30)
        const calendar = findChild(screen, "panel-calendar")
        const blur = findChild(calendar, "panel-blur")
        const dashboard = findChild(screen, "lock-dashboard")
        fuzzyCompare(blur.sourceRect.x, calendar.mapToItem(screen, 0, 0).x, 0.01)
        screen.width = 1000
        wait(30)
        fuzzyCompare(blur.sourceRect.x, calendar.mapToItem(screen, 0, 0).x, 0.01)
        verify(dashboard.contentHeight > dashboard.height)
        dashboard.contentY = 30
        wait(30)
        fuzzyCompare(blur.sourceRect.y, calendar.mapToItem(screen, 0, 0).y, 0.01)
    }

    function test_panel_backgrounds_and_content() {
        dashboardData.snapshots = ({
            stock: { value: 123 }, gold: { value: 456 }, usd: { value: 1.25 },
            news: { stories: [{ title: "Test story", published: "2026-12-15T12:00:00Z" }] }
        })
        for (const id of ["calendar", "power", "weather", "notification", "player"])
            editor.setVisible(id, true)

        for (const id of ["calendar", "power", "weather", "notification", "player", "cpu", "memory"]) {
            const panel = findChild(screen, "panel-" + id)
            verify(panel !== null, id)
            compare(panel.color, Qt.rgba(0, 0, 0, 0), id + " fill")
            compare(panel.border.width, 0, id + " border")
        }
        for (const id of ["stock", "gold", "usd"]) {
            const quote = findChild(screen, "quote-" + id)
            verify(quote !== null, id)
            compare(quote.color, Qt.rgba(0, 0, 0, 0), id + " fill")
            compare(quote.border.width, 0, id + " border")
            verify(findChild(quote, "quoteTitle").text.length > 0)
            verify(findChild(quote, "quoteValue").text !== "--")
        }
        verify(findChild(screen, "lock-calendar-grid") !== null)
        compare(findChild(screen, "panel-value-power").text, "42%  /  Charging")
        compare(findChild(screen, "panel-value-cpu").text, "CPU  /  37%")
        compare(findChild(screen, "panel-value-memory").text, "Memory  /  50%")
        for (const id of ["weather", "notification", "player"])
            verify(findChild(screen, "panel-value-" + id).text.length > 0)

        const news = findChild(screen, "widget-news")
        verify(news.visible)
        verify(news.background === undefined)
        const newsContent = findChild(news, "news-content")
        verify(newsContent.children.some(function(child) { return child.text === "Top stories" }))
        verify(newsContent.children.some(function(child) {
            return child.children && child.children.some(function(item) { return item.text === "1.  Test story" })
        }))
        dashboardData.snapshots = ({})
    }

    function test_chooser_order_and_persistence() {
        const ids = ["power", "weather", "player", "notification"]
        for (const id of ids) {
            const defaultVisible = id === "weather" || id === "notification"
            compare(findChild(screen, "panel-" + id).visible, defaultVisible)
            compare(findChild(editor, "show-" + id).checked, defaultVisible)
            editor.setVisible(id, true)
        }
        const notificationIndex = editor.entries.findIndex(function(entry) { return entry.id === "notification" })
        editor.move(notificationIndex, 0)
        wait(30)
        const notification = findChild(screen, "panel-notification")
        const powerPanel = findChild(screen, "panel-power")
        const weatherPanel = findChild(screen, "panel-weather")
        const playerPanel = findChild(screen, "panel-player")
        const stock = findChild(screen, "quote-stock")
        verify(notification.visible && powerPanel.visible && weatherPanel.visible && playerPanel.visible)
        compare(editor.entries[notificationIndex].id, "notification")
        verify(!findChild(editor, "up-notification").enabled)
        verify(!findChild(editor, "down-weather").enabled)
        verify(!findChild(editor, "drag-player").enabled)
        compare(playerPanel.x + playerPanel.width / 2, screen.width / 2)
        const saved = JSON.parse(JSON.stringify(fixture.lockWidgetLayout))
        fixture.lockWidgetLayout = []
        fixture.lockWidgetLayout = saved
        compare(editor.entries[notificationIndex].id, "notification")
        verify(notification.visible)
        verify(playerPanel.visible)
        compare(JSON.stringify(fixture.lockWidgetLayout), JSON.stringify(saved))
        editor.reset()
        for (const id of ids) compare(findChild(screen, "panel-" + id).visible, id === "weather" || id === "notification")
    }

    function test_notification_browsing_is_private_and_read_only() {
        notifications.countAvailable = true
        notifications.detailsAvailable = true
        notifications.pending = [{ appName: "Mail", summary: "Private", body: "First" },
                                 { appName: "Chat", summary: "Other", body: "Second" }]
        fixture.notifCount = 2
        const panel = findChild(screen, "panel-notification")
        const browser = findChild(panel, "lock-notification-browser")
        verify(!browser.openMode)
        verify(!findChild(browser, "notification-summary"))
        screen.notificationMode = "open"
        verify(browser.openMode)
        compare(findChild(browser, "notification-summary").text, "Private")
        findChild(browser, "notification-next").clicked()
        compare(findChild(browser, "notification-summary").text, "Other")
        notifications.pending = [{ appName: "Mail", summary: "Updated", body: "Live" }]
        compare(findChild(browser, "notification-summary").text, "Updated")
        notifications.pending = [{ appName: "Mail", summary: "Long", body: "Long message\n".repeat(100) }]
        wait(30)
        const viewport = findChild(panel, "panel-viewport-notification")
        verify(viewport.contentHeight > viewport.height)
        viewport.contentY = viewport.contentHeight - viewport.height
        verify(viewport.contentY > 0)
        verify(browser.height > 100)
        mouseClick(findChild(browser, "notification-summary"))
        compare(notifications.actionCount, 0)
        screen.notificationMode = "privacy"
        verify(!browser.openMode)
        compare(findChild(browser, "notification-browser-loader").item, null)
        screen.notificationMode = "open"
        notifications.detailsAvailable = false
        verify(!browser.openMode)
        compare(findChild(browser, "notification-browser-loader").item, null)
        notifications.detailsAvailable = true
        verify(browser.openMode)
        editor.setVisible("notification", false)
        verify(!browser.openMode)
        compare(findChild(browser, "notification-browser-loader").item, null)
        compare(notifications.actionCount, 0)
    }

    function test_notification_visibility_tracks_reliable_count_data() {
        return [{ tag: "privacy", mode: "privacy" }, { tag: "open", mode: "open" }]
    }

    function test_notification_visibility_tracks_reliable_count(data) {
        screen.notificationMode = data.mode
        fixture.lockWidgetLayout = [{ id: "notification", visible: true },
                                    { id: "weather", visible: false }, { id: "player", visible: false },
                                    { id: "gold", visible: false }]
        const saved = JSON.stringify(fixture.lockWidgetLayout)
        const panel = findChild(screen, "panel-notification")
        const background = findChild(panel, "panel-background")
        const browser = findChild(panel, "lock-notification-browser")
        const dashboard = findChild(screen, "lock-dashboard")
        notifications.detailsAvailable = true
        notifications.pending = [{ appName: "Mail", summary: "Private", body: "Message" }]
        notifications.countAvailable = true
        verify(!panel.visible)
        verify(!background.visible)
        verify(!browser.openMode)
        compare(screen.bottomReserve, 0)
        compare(dashboard.y + dashboard.height, screen.height)

        fixture.notifCount = 1
        verify(panel.visible)
        verify(background.visible)
        verify(screen.bottomReserve > 0)
        compare(browser.openMode, data.mode === "open")
        notifications.pending = []
        verify(panel.visible)
        notifications.detailsAvailable = false
        verify(panel.visible)
        verify(!browser.openMode)
        compare(findChild(panel, "panel-value-notification").text, "1 notification")
        fixture.notifCount = 0
        verify(!panel.visible)
        verify(!background.visible)
        verify(!browser.openMode)
        compare(screen.bottomReserve, 0)
        compare(JSON.stringify(fixture.lockWidgetLayout), saved)

        notifications.countAvailable = false
        verify(panel.visible)
        compare(findChild(panel, "panel-value-notification").text, "Notifications unavailable")
        notifications.countAvailable = true
        verify(!panel.visible)
        screen.systemData = null
        verify(panel.visible)
        compare(findChild(panel, "panel-value-notification").text, "Notifications unavailable")
        screen.systemData = fixture
        verify(!panel.visible)
        screen.notificationData = null
        verify(panel.visible)
        compare(findChild(panel, "panel-value-notification").text, "Notifications unavailable")
        screen.notificationData = notifications
        verify(!panel.visible)
    }

    function test_notification_visibility_preserves_positions_and_corner_width() {
        fixture.lockWidgetLayout = [{ id: "notification", visible: true, x: 0.25, y: 0.75 },
                                    { id: "weather", visible: true }, { id: "player", visible: false },
                                    { id: "gold", visible: false }]
        const panel = findChild(screen, "panel-notification")
        const saved = JSON.stringify(fixture.lockWidgetLayout)
        notifications.countAvailable = true
        verify(!panel.visible)
        const singleWidth = screen.cornerWidth
        fixture.notifCount = 1
        verify(panel.visible)
        verify(screen.cornerWidth < singleWidth)
        fuzzyCompare(panel.x, 0.25 * (screen.width - panel.width), 0.01)
        fuzzyCompare(panel.y, 0.75 * (screen.height - panel.height), 0.01)
        fixture.notifCount = 0
        verify(!panel.visible)
        compare(screen.cornerWidth, singleWidth)
        compare(JSON.stringify(fixture.lockWidgetLayout), saved)
    }

    function test_corner_geometry_and_visibility() {
        const notification = findChild(screen, "panel-notification")
        const weatherPanel = findChild(screen, "panel-weather")
        const dashboard = findChild(screen, "lock-dashboard")
        notifications.countAvailable = true
        notifications.detailsAvailable = true
        fixture.notifCount = 2
        notifications.pending = [{ appName: "Mail", summary: "Long", body: "Long message\n".repeat(150) },
                                 { appName: "Chat", summary: "Next", body: "Other" }]
        weather.reportLoaded = true
        weather.temp = "20"
        weather.desc = "Long weather description ".repeat(20)
        weather.location = "Long location ".repeat(20)
        screen.notificationMode = "open"
        for (const size of [[800, 600], [400, 300], [200, 150]]) {
            screen.width = size[0]
            screen.height = size[1]
            wait(30)
            verify(notification.visible && weatherPanel.visible)
            compare(notification.color, Qt.rgba(0, 0, 0, 0))
            compare(weatherPanel.color, Qt.rgba(0, 0, 0, 0))
            compare(notification.x, screen.cornerMargin)
            compare(weatherPanel.x + weatherPanel.width, screen.width - screen.cornerMargin)
            compare(notification.y + notification.height, screen.height - screen.cornerMargin)
            compare(weatherPanel.y + weatherPanel.height, screen.height - screen.cornerMargin)
            verify(notification.x + notification.width <= weatherPanel.x)
            verify(dashboard.y + dashboard.height <= notification.y)
            verify(dashboard.y + dashboard.height <= weatherPanel.y)
            const viewport = findChild(notification, "panel-viewport-notification")
            const weatherViewport = findChild(weatherPanel, "panel-viewport-weather")
            verify(viewport.contentHeight > viewport.height)
            verify(weatherViewport.contentHeight > weatherViewport.height)
            viewport.contentY = 0
            mouseWheel(viewport, viewport.width / 2, viewport.height / 2, 0, -120)
            tryVerify(function() { return viewport.contentY > 0 })
            viewport.contentY = viewport.contentHeight - viewport.height
            verify(viewport.contentY > 0)
        }
        const browser = findChild(notification, "lock-notification-browser")
         const next = findChild(browser, "notification-next")
         const viewport = findChild(notification, "panel-viewport-notification")
         const point = next.mapToItem(viewport, next.width / 2, next.height / 2)
         verify(point.x >= 0 && point.x < viewport.width && point.y >= 0 && point.y < viewport.height,
             "Next button outside viewport: " + point.x + "," + point.y + " viewport " + viewport.width + "x" + viewport.height)
         mouseClick(next)
        compare(findChild(browser, "notification-summary").text, "Next")
        screen.mode = 0
        verify(!notification.visible && !weatherPanel.visible)
        verify(!browser.openMode)
        compare(findChild(browser, "notification-browser-loader").item, null)
        screen.mode = 1
        editor.setVisible("notification", false)
        verify(!notification.visible && weatherPanel.visible)
        compare(weatherPanel.x + weatherPanel.width, screen.width - screen.cornerMargin)
        editor.setVisible("notification", true)
        editor.setVisible("weather", false)
        verify(!weatherPanel.visible && notification.visible)
        compare(notification.x, screen.cornerMargin)
        editor.setVisible("notification", false)
        verify(!notification.visible)
        compare(dashboard.y + dashboard.height, screen.height)
    }

    function test_bottom_entries_do_not_add_stack_gaps() {
        screen.widgetLayout = [{ id: "power", visible: true }, { id: "weather", visible: true },
                               { id: "notification", visible: true }, { id: "player", visible: true },
                               { id: "calendar", visible: true }, { id: "news", visible: false },
                               { id: "gold", visible: false }]
        wait(30)
        const powerPanel = findChild(screen, "panel-power")
        const playerPanel = findChild(screen, "panel-player")
        const calendar = findChild(screen, "panel-calendar")
        compare(calendar.y, powerPanel.y + powerPanel.height + 20)
        compare(playerPanel.x + playerPanel.width / 2, screen.width / 2)
        screen.widgetLayout = Qt.binding(function() { return fixture.lockWidgetLayout })
    }

    function test_gold_fixed_geometry_and_stack() {
        screen.widgetLayout = [{ id: "power", visible: true }, { id: "gold", visible: true },
                               { id: "calendar", visible: true }, { id: "news", visible: false },
                               { id: "weather", visible: true }, { id: "notification", visible: true },
                               { id: "player", visible: true }]
        const gold = findChild(screen, "quote-gold")
        const dashboard = findChild(screen, "lock-dashboard")
        const powerPanel = findChild(screen, "panel-power")
        const calendar = findChild(screen, "panel-calendar")
        const notification = findChild(screen, "panel-notification")
        const player = findChild(screen, "panel-player")
        const weatherPanel = findChild(screen, "panel-weather")
        for (const size of [[1920, 1080], [400, 300], [200, 150]]) {
            screen.width = size[0]
            screen.height = size[1]
            wait(30)
            compare(gold.x, screen.cornerMargin)
            compare(gold.y, screen.cornerMargin)
            verify(gold.width > 0 && gold.height > 0)
            verify(gold.x + gold.width <= screen.width)
            verify(gold.y + gold.height <= dashboard.y)
            verify(dashboard.y + dashboard.height <= notification.y)
            verify(dashboard.y + dashboard.height <= player.y)
            verify(dashboard.y + dashboard.height <= weatherPanel.y)
            compare(calendar.y, powerPanel.y + powerPanel.height + 20)
        }
        screen.widgetLayout = Qt.binding(function() { return fixture.lockWidgetLayout })
    }

    function test_gold_long_content_and_visibility() {
        screen.dataService = longGoldData
        editor.setVisible("player", true)
        const gold = findChild(screen, "quote-gold")
        const viewport = findChild(gold, "quote-viewport-gold")
        const dashboard = findChild(screen, "lock-dashboard")
        for (const size of [[800, 600], [400, 300], [200, 150]]) {
            screen.width = size[0]
            screen.height = size[1]
            wait(30)
            verify(gold.visible)
            compare(gold.color, Qt.rgba(0, 0, 0, 0))
            compare(gold.border.width, 0)
            verify(viewport.contentHeight > viewport.height)
            viewport.contentY = viewport.contentHeight - viewport.height
            verify(viewport.contentY > 0)
            verify(gold.y + gold.height <= dashboard.y)
            for (const id of ["notification", "player", "weather"])
                verify(dashboard.y + dashboard.height <= findChild(screen, "panel-" + id).y)
        }
        editor.setVisible("gold", false)
        verify(!gold.visible)
        compare(dashboard.y, 0)
        const saved = JSON.parse(JSON.stringify(fixture.lockWidgetLayout))
        fixture.lockWidgetLayout = []
        fixture.lockWidgetLayout = saved
        verify(!gold.visible)
        editor.setVisible("gold", true)
        verify(gold.visible)
        screen.mode = 0
        verify(!gold.visible)
        screen.mode = 2
        verify(!gold.visible)
        screen.mode = 1
        verify(gold.visible)
        screen.dataService = dashboardData
    }

    function test_player_bottom_geometry_and_metadata() {
        const player = findChild(screen, "panel-player")
        const notification = findChild(screen, "panel-notification")
        const weatherPanel = findChild(screen, "panel-weather")
        const dashboard = findChild(screen, "lock-dashboard")
        const viewport = findChild(player, "panel-viewport-player")
        track.trackTitle = "A very long track title ".repeat(50)
        track.trackArtist = "A very long artist name ".repeat(50)
        media.player = track
        media.playing = true
        editor.setVisible("player", true)
        for (const size of [[1920, 1080], [800, 600], [400, 300], [200, 150]]) {
            screen.width = size[0]
            screen.height = size[1]
            for (let mask = 0; mask < 4; mask++) {
                editor.setVisible("notification", (mask & 1) !== 0)
                editor.setVisible("weather", (mask & 2) !== 0)
                wait(30)
                verify(player.visible)
                verify(player.width > 0 && player.height > 0)
                compare(player.color, Qt.rgba(0, 0, 0, 0))
                compare(player.x + player.width / 2, screen.width / 2)
                compare(player.y + player.height, screen.height - screen.cornerMargin)
                verify(player.x >= 0 && player.x + player.width <= screen.width)
                verify(dashboard.y + dashboard.height <= player.y)
                if (notification.visible) {
                    verify(notification.x + notification.width <= player.x)
                    verify(dashboard.y + dashboard.height <= notification.y)
                }
                if (weatherPanel.visible) {
                    verify(player.x + player.width <= weatherPanel.x)
                    verify(dashboard.y + dashboard.height <= weatherPanel.y)
                }
                verify(viewport.contentHeight > viewport.height)
                viewport.contentY = viewport.contentHeight - viewport.height
                verify(viewport.contentY > 0)
                compare(findChild(player, "panel-value-player").text, track.trackTitle)
                compare(findChild(player, "panel-detail-player").text, "Playing  /  " + track.trackArtist)
            }
        }
        screen.mode = 0
        verify(!player.visible)
        screen.mode = 1
        verify(player.visible)
        editor.setVisible("player", false)
        editor.setVisible("notification", false)
        editor.setVisible("weather", false)
        verify(!player.visible)
        compare(dashboard.y + dashboard.height, screen.height)
    }

    function test_live_data_and_empty_states() {
        for (const id of ["power", "weather", "player", "notification"]) editor.setVisible(id, true)
        secondScreen.visible = true
        compare(findChild(screen, "panel-value-power").text, "42%  /  Charging")
        battery.percentage = 0.8
        power.status = "Discharging"
        compare(findChild(secondScreen, "panel-value-power").text, "80%  /  Discharging")
        battery.isLaptopBattery = false
        compare(findChild(screen, "panel-value-power").text, "Battery unavailable")
        power.device = null
        compare(findChild(screen, "panel-value-power").text, "Battery unavailable")

        compare(findChild(screen, "panel-value-weather").text, "Loading weather...")
        weather.reportUnavailable = true
        compare(findChild(screen, "panel-value-weather").text, "Weather unavailable")
        weather.temp = "20"; weather.desc = "Cloudy"; weather.location = "Test City"
        weather.reportLoaded = true; weather.reportUnavailable = false
        compare(findChild(screen, "panel-value-weather").text, "20\u00b0C  /  Cloudy")
        fixture.weatherImperial = true
        compare(findChild(secondScreen, "panel-value-weather").text, "68\u00b0F  /  Cloudy")
        weather.reportUnavailable = true
        compare(findChild(screen, "panel-detail-weather").text, "Test City  /  Offline - cached")
        weather.temp = ""
        compare(findChild(screen, "panel-value-weather").text, "--  /  Cloudy")

        compare(findChild(screen, "panel-value-player").text, "No media playing")
        track.trackTitle = "Track"; track.trackArtist = "Artist"; media.player = track; media.playing = true
        compare(findChild(screen, "panel-value-player").text, "Track")
        compare(findChild(secondScreen, "panel-detail-player").text, "Playing  /  Artist")
        media.playing = false; track.trackTitle = "Changed"
        compare(findChild(screen, "panel-value-player").text, "Changed")
        compare(findChild(screen, "panel-detail-player").text, "Paused  /  Artist")
        media.player = null
        compare(findChild(screen, "panel-value-player").text, "No media playing")

        compare(findChild(screen, "panel-value-notification").text, "Notifications unavailable")
        notifications.countAvailable = true
        compare(findChild(screen, "panel-value-notification").text, "No notifications")
        fixture.notifCount = 1
        compare(findChild(screen, "panel-value-notification").text, "1 notification")
        fixture.notifCount = 3
        compare(findChild(secondScreen, "panel-value-notification").text, "3 notifications")
        compare(findChild(screen, "panel-detail-notification").text, "")
        secondScreen.visible = false
    }

    function test_calendar_read_only_and_dates() {
        editor.setVisible("calendar", true)
        const calendar = findChild(screen, "panel-calendar")
        const grid = findChild(screen, "lock-calendar-grid")
        wait(30)
        calendar.currentDate = new Date(2024, 1, 29)
        compare(calendar.cells.length, 42)
        compare(calendar.cells[0].day, 0)
        compare(calendar.cells[3].day, 1)
        compare(calendar.cells[31].day, 29)
        verify(calendar.cells[31].today)
        verify(!grid.interactive)
        compare(grid.selectedDay, 0)
        mouseClick(grid, grid.width / 2, 20)
        compare(grid.selectedDay, 0)
        editor.setVisible("calendar", false)
        verify(!calendar.visible)
    }

    function test_checkbox_and_move_button() {
        fixture.lockWidgetLayout = [{ id: "news", visible: true }, { id: "calendar", visible: false }]
        wait(30)
        compare(editor.entries[0].id, "news")
        compare(editor.entries[1].id, "calendar")
        mouseClick(findChild(editor, "show-calendar"))
        verify(findChild(screen, "panel-calendar").visible)
        wait(30)
        mouseClick(findChild(editor, "up-calendar"))
        compare(editor.entries[0].id, "calendar")
        verify(editor.entries[0].visible)
        verify(findChild(screen, "panel-calendar").y < findChild(screen, "widget-news").y)
    }

    function test_shared_grid_interaction() {
        popupGrid.selectedDay = 0
        mouseClick(popupGrid, 20, 14)
        compare(popupGrid.selectedDay, 1)
    }
}