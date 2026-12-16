import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "LockLayout.js" as LockLayout
import "../panels" as Panels

Rectangle {
    id: root

    property int mode: 0
    property string photoUrl: ""
    property string wallpaperUrl: ""
    property string fallbackUrl: ""
    property var dataService
    property var systemData: null
    property var powerData: null
    property var weatherData: null
    property var mediaData: null
    property var notificationData: null
    property string notificationMode: "privacy"
    property var widgetLayout: []
    property string widgetLayoutMode: "manual"
    property real panelOpacity: 0
    property real panelBlur: 0
    property real wallpaperDim: 0
    property var blurredPanelWallpaper: null
    readonly property var normalizedLayout: LockLayout.normalize("widgets", widgetLayout)
    readonly property bool gridMode: widgetLayoutMode === "grid"
    readonly property var gridLayout: LockLayout.grid(normalizedLayout, width, height,
        notificationData && notificationData.countAvailable && systemData && systemData.notifCount === 0)
    readonly property real gridContentHeight: Object.keys(gridLayout).reduce(function(bottom, id) {
        return Math.max(bottom, gridLayout[id].y + gridLayout[id].height)
    }, 0) + cornerMargin
    readonly property real dashboardOffset: dashboard.y - dashboard.contentY
    readonly property real dashboardHorizontalOffset: dashboardContent.x
    function entry(id) { return normalizedLayout.find(function(item) { return item.id === id }) }
    function positioned(id) { const item = entry(id); return !!item && typeof item.x === "number" }
    function placed(id) { return gridMode || positioned(id) }
    function sized(id) { const item = entry(id); return !!item && typeof item.width === "number" }
    function panelWidth(id, fallback) {
        if (gridMode) return gridLayout[id] ? gridLayout[id].width : 0
        const corner = id === "gold" || id === "weather" || id === "notification" || id === "player"
        const available = positioned(id) ? width : corner ? Math.max(0, width - 2 * cornerMargin) : dashboardContent.width
        return sized(id) ? Math.min(available, entry(id).width * width) : fallback
    }
    function panelHeight(id, fallback) {
        if (gridMode) return gridLayout[id] ? gridLayout[id].height : 0
        const corner = id === "gold" || id === "weather" || id === "notification" || id === "player"
        const available = !positioned(id) && corner ? Math.max(0, height - 2 * cornerMargin) : height
        return sized(id) ? Math.min(available, entry(id).height * height) : fallback
    }
    function panelX(id, panelWidth) { return gridMode ? (gridLayout[id] ? gridLayout[id].x : 0) : positioned(id) ? entry(id).x * Math.max(0, width - panelWidth) : 0 }
    function panelY(id, panelHeight) { return gridMode ? (gridLayout[id] ? gridLayout[id].y : 0) : positioned(id) ? entry(id).y * Math.max(0, height - panelHeight) : 0 }
    function panelFor(id) {
        if (id === "calendar") return calendarPanel
        if (id === "news") return newsGroup
        if (id === "gold") return goldPanel
        if (id === "weather") return weatherPanel
        if (id === "notification") return notificationPanel
        if (id === "player") return playerPanel
        if (id === "power") return livePanels.itemAt(0)
        if (id === "cpu" || id === "memory") return systemPanels.itemAt(id === "cpu" ? 0 : 1)
        if (id === "stock" || id === "usd") return quotes.itemAt(id === "stock" ? 0 : 1)
        return null
    }
    readonly property real cornerMargin: Math.min(24, width / 8, height / 8)
    readonly property real cornerGap: Math.min(20, width / 10)
    readonly property bool weatherShown: normalizedLayout.some(function(entry) { return entry.id === "weather" && entry.visible })
    readonly property bool notificationShown: normalizedLayout.some(function(entry) { return entry.id === "notification" && entry.visible })
        && !(notificationData && notificationData.countAvailable && systemData && systemData.notifCount === 0)
    readonly property bool playerShown: normalizedLayout.some(function(entry) { return entry.id === "player" && entry.visible })
    readonly property bool goldShown: normalizedLayout.some(function(entry) { return entry.id === "gold" && entry.visible })
    property var weatherPanel: null
    property var notificationPanel: null
    property var playerPanel: null
    property var goldPanel: null
    readonly property real cornerWidth: Math.max(0, Math.min(360,
        (width - 2 * cornerMargin - (playerShown && (weatherShown || notificationShown) ? 2 * cornerGap :
            weatherShown && notificationShown ? cornerGap : 0))
        / (playerShown && (weatherShown || notificationShown) ? 3 : weatherShown && notificationShown ? 2 : 1)))
    readonly property real cornerHeight: Math.max(weatherShown && weatherPanel ? weatherPanel.height : 0,
        notificationShown && notificationPanel ? notificationPanel.height : 0,
        playerShown && playerPanel ? playerPanel.height : 0)
    readonly property real bottomReserve: Math.max(weatherShown && !positioned("weather") && weatherPanel ? weatherPanel.height : 0,
        notificationShown && !positioned("notification") && notificationPanel ? notificationPanel.height : 0,
        playerShown && !positioned("player") && playerPanel ? playerPanel.height : 0) > 0
        ? Math.max(weatherShown && !positioned("weather") && weatherPanel ? weatherPanel.height : 0,
            notificationShown && !positioned("notification") && notificationPanel ? notificationPanel.height : 0,
            playerShown && !positioned("player") && playerPanel ? playerPanel.height : 0) + cornerMargin + cornerGap : 0
    readonly property real topReserve: goldShown && !positioned("gold") && goldPanel ? cornerMargin + goldPanel.height + cornerGap : 0

    color: root.mode === 1 ? "transparent" : "black"
    clip: true

    Item {
        id: photoLayer
        objectName: "photoLayer"
        anchors.fill: parent
        visible: root.mode === 0
        property int currentIndex: -1
        property int pendingIndex: -1
        property int fallbackStage: 0
        property real fadeProgress: 0
        property bool updatePending: false
        readonly property bool transitioning: fade.running

        function scheduleUpdate() {
            updatePending = true
            Qt.callLater(updatePhoto)
        }

        function updatePhoto() {
            if (root.mode !== 0) {
                updatePending = false
                fade.stop()
                currentIndex = -1
                pendingIndex = -1
                for (let index = 0; index < images.count; index++)
                    (images.itemAt(index) as Image).source = ""
                return
            }
            if (transitioning)
                return
            updatePending = false
            pendingIndex = currentIndex === 0 ? 1 : 0
            fallbackStage = 0
            loadCandidate()
        }

        function loadCandidate() {
            const candidates = [root.photoUrl || root.wallpaperUrl, root.wallpaperUrl, root.fallbackUrl]
            while (fallbackStage < candidates.length && !candidates[fallbackStage])
                fallbackStage++
            if (fallbackStage >= candidates.length) {
                pendingIndex = -1
                return
            }
            const nextUrl = candidates[fallbackStage]
            const pending = images.itemAt(pendingIndex) as Image
            if (currentIndex >= 0 && (images.itemAt(currentIndex) as Image).source.toString() === nextUrl) {
                pending.source = ""
                pendingIndex = -1
                return
            }
            pending.source = ""
            pending.source = nextUrl
        }

        function imageStatusChanged(index) {
            if (index !== pendingIndex || root.mode !== 0 || transitioning)
                return
            const image = images.itemAt(index) as Image
            if (image.status === Image.Error) {
                fallbackStage++
                loadCandidate()
            } else if (image.status === Image.Ready) {
                fadeProgress = 0
                fade.start()
            }
        }

        Repeater {
            id: images
            model: 2
            delegate: Image {
                required property int index
                objectName: "photoImage" + index
                anchors.fill: parent
                z: index === photoLayer.pendingIndex ? 1 : 0
                opacity: index === photoLayer.currentIndex ? 1 : index === photoLayer.pendingIndex ? photoLayer.fadeProgress : 0
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: root.width
                sourceSize.height: root.height
                onStatusChanged: photoLayer.imageStatusChanged(index)
            }
        }

        NumberAnimation {
            id: fade
            target: photoLayer
            property: "fadeProgress"
            from: 0
            to: 1
            duration: 6000
            easing.type: Easing.InOutSine
            onFinished: {
                const oldIndex = photoLayer.currentIndex
                photoLayer.currentIndex = photoLayer.pendingIndex
                photoLayer.pendingIndex = -1
                if (oldIndex >= 0)
                    (images.itemAt(oldIndex) as Image).source = ""
                if (photoLayer.updatePending)
                    photoLayer.scheduleUpdate()
            }
        }

        Connections {
            target: root
            function onModeChanged() { photoLayer.scheduleUpdate() }
            function onPhotoUrlChanged() { photoLayer.scheduleUpdate() }
            function onWallpaperUrlChanged() { photoLayer.scheduleUpdate() }
            function onFallbackUrlChanged() { photoLayer.scheduleUpdate() }
        }
        Component.onCompleted: scheduleUpdate()
    }

    Flickable {
        id: dashboard
        objectName: "lock-dashboard"
        anchors.left: parent.left
        anchors.right: parent.right
        y: root.gridMode ? 0 : root.topReserve
        height: root.gridMode ? root.height : Math.max(0, root.height - root.bottomReserve - y)
        visible: root.mode === 1
        clip: true
        contentWidth: width
        contentHeight: root.gridMode ? Math.max(height, root.gridContentHeight) : dashboardContent.height + 64
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Item {
            id: gridCanvas
            width: dashboard.width
            height: dashboard.contentHeight
            visible: root.gridMode
        }

        Item {
            id: dashboardContent
            visible: !root.gridMode
            width: Math.max(0, Math.min(900, dashboard.width - 48))
            anchors.horizontalCenter: parent.horizontalCenter
            y: 32
            height: positionFor("")

            function shown(id) {
                return root.normalizedLayout.some(function(entry) { return entry.id === id && entry.visible })
            }

            function positionFor(id) {
                var position = 0
                for (let index = 0; index < root.normalizedLayout.length; index++) {
                    let entry = root.normalizedLayout[index]
                    if (entry.id === "weather" || entry.id === "notification" || entry.id === "player" || entry.id === "gold") continue
                    if (root.positioned(entry.id)) continue
                    if (entry.id === id) return position > 0 ? position + 20 : 0
                    if (!entry.visible) continue
                    if (position > 0) position += 20
                    if (entry.id === "news") position += newsGroup.height
                    else if (entry.id === "calendar") position += calendarPanel.height
                    else if (entry.id === "power") {
                        let panel = livePanels.itemAt(0)
                        if (panel) position += panel.height
                    }
                    else if (entry.id === "cpu" || entry.id === "memory") {
                        let systemItem = systemPanels.itemAt(entry.id === "cpu" ? 0 : 1)
                        if (systemItem) position += systemItem.height
                    }
                    else {
                        let quoteIndex = entry.id === "stock" ? 0 : 1
                        let quoteItem = quotes.itemAt(quoteIndex)
                        if (quoteItem) position += quoteItem.height
                    }
                }
                return position
            }

            Rectangle {
                id: calendarPanel
                objectName: "panel-calendar"
                parent: root.gridMode ? gridCanvas : root.positioned("calendar") ? root : dashboardContent
                width: root.panelWidth("calendar", root.positioned("calendar") ? Math.min(600, root.width) : dashboardContent.width)
                height: root.panelHeight("calendar", Math.min(calendarContent.implicitHeight + 24, root.positioned("calendar") ? root.height : Infinity))
                x: root.panelX("calendar", width)
                y: root.placed("calendar") ? root.panelY("calendar", height) : dashboardContent.positionFor("calendar")
                clip: root.placed("calendar") || root.sized("calendar")
                visible: root.mode === 1 && dashboardContent.shown("calendar")
                color: "transparent"
                border.width: 0
                radius: 6
                PanelBackdrop { screen: root }
                property date currentDate: new Date()
                readonly property var cells: {
                    const date = currentDate
                    const year = date.getFullYear()
                    const month = date.getMonth()
                    const firstDay = (new Date(year, month, 1).getDay() + 6) % 7
                    const lastDay = new Date(year, month + 1, 0).getDate()
                    const result = []
                    for (let index = 0; index < firstDay; index++) result.push({ day: 0, today: false })
                    for (let day = 1; day <= lastDay; day++) result.push({ day: day, today: day === date.getDate() })
                    while (result.length < 42) result.push({ day: 0, today: false })
                    return result
                }
                Timer {
                    interval: 60000
                    running: root.mode === 1 && calendarPanel.visible
                    repeat: true
                    triggeredOnStart: true
                    onTriggered: calendarPanel.currentDate = new Date()
                }
                Flickable {
                    id: calendarViewport
                    anchors.fill: parent
                    anchors.margins: Math.min(12, parent.width / 2, parent.height / 2)
                    clip: true
                    contentWidth: width
                    contentHeight: calendarContent.implicitHeight
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: calendarViewport.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                    Column {
                    id: calendarContent
                    width: calendarViewport.width
                    spacing: 10
                    Text {
                        width: parent.width
                        text: Qt.formatDate(calendarPanel.currentDate, "MMMM yyyy")
                        color: "white"; font.pixelSize: 20; font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Row {
                        width: parent.width
                        Repeater {
                            model: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
                            delegate: Text {
                                required property string modelData
                                width: parent.width / 7
                                text: modelData; color: "#a5aaa8"; font.pixelSize: 10
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }
                    Panels.CalendarGrid {
                        objectName: "lock-calendar-grid"
                        width: parent.width
                        cells: calendarPanel.cells
                    }
                    }
                }
            }

            Repeater {
                id: livePanels
                model: ["power"]
                delegate: livePanelComponent
            }

            Repeater {
                id: cornerPanels
                parent: root
                model: ["weather", "notification", "player"]
                delegate: livePanelComponent
                onItemAdded: function(index, item) {
                    if (index === 0) root.weatherPanel = item
                    else if (index === 1) root.notificationPanel = item
                    else root.playerPanel = item
                }
                onItemRemoved: function(index, item) {
                    if (root.weatherPanel === item) root.weatherPanel = null
                    if (root.notificationPanel === item) root.notificationPanel = null
                    if (root.playerPanel === item) root.playerPanel = null
                }
            }

            Component {
                id: livePanelComponent
                Rectangle {
                    id: livePanel
                    required property string modelData
                    readonly property bool corner: modelData === "weather" || modelData === "notification" || modelData === "player"
                    objectName: "panel-" + modelData
                    parent: root.gridMode ? gridCanvas : root.positioned(modelData) || corner ? root : dashboardContent
                    width: root.panelWidth(modelData, root.positioned(modelData) ? Math.min(corner ? 360 : 600, root.width) : corner ? root.cornerWidth : dashboardContent.width)
                    height: root.panelHeight(modelData, root.positioned(modelData) ? Math.min(liveContent.implicitHeight + 24, root.height)
                        : corner ? Math.min(liveContent.implicitHeight + 24, Math.max(0, root.height * 0.45)) : liveContent.implicitHeight + 24)
                    x: root.placed(modelData) ? root.panelX(modelData, width) : corner ? (modelData === "notification" ? root.cornerMargin :
                        modelData === "player" ? (root.width - width) / 2 : root.width - root.cornerMargin - width) : 0
                    y: root.placed(modelData) ? root.panelY(modelData, height) : corner ? root.height - root.cornerMargin - height : dashboardContent.positionFor(modelData)
                    visible: root.mode === 1 && (modelData === "notification" ? root.notificationShown : dashboardContent.shown(modelData))
                    color: "transparent"
                    border.width: 0
                    radius: 6
                    PanelBackdrop { screen: root }
                    readonly property var battery: root.powerData ? root.powerData.device : null
                    readonly property var player: root.mediaData ? root.mediaData.player : null
                    readonly property string title: ({ power: "Power", weather: "Weather", player: "Player", notification: "Notifications" })[modelData]
                    readonly property string value: {
                        if (modelData === "power") {
                            if (!battery || !battery.isLaptopBattery) return "Battery unavailable"
                            let percent = battery.percentage <= 1 ? battery.percentage * 100 : battery.percentage
                            return Math.round(Math.max(0, Math.min(100, percent))) + "%  /  " + root.powerData.status
                        }
                        if (modelData === "weather") {
                            if (!root.weatherData || !root.weatherData.reportLoaded)
                                return root.weatherData && !root.weatherData.reportUnavailable ? "Loading weather..." : "Weather unavailable"
                            let temperature = Number(root.weatherData.temp)
                            let valid = root.weatherData.temp !== "" && isFinite(temperature)
                            let imperial = root.systemData && root.systemData.weatherImperial
                            let degrees = valid ? Math.round(imperial ? temperature * 9 / 5 + 32 : temperature) + (imperial ? "\u00b0F" : "\u00b0C") : "--"
                            return degrees + (root.weatherData.desc ? "  /  " + root.weatherData.desc : "")
                        }
                        if (modelData === "player") return player ? (player.trackTitle || "Unknown track") : "No media playing"
                        if (!root.notificationData || !root.notificationData.countAvailable || !root.systemData) return "Notifications unavailable"
                        let count = root.systemData.notifCount
                        return count === 0 ? "No notifications" : count + (count === 1 ? " notification" : " notifications")
                    }
                    readonly property string detail: {
                        if (modelData === "weather" && root.weatherData && root.weatherData.reportLoaded)
                            return (root.weatherData.location || "") + (root.weatherData.reportUnavailable ? (root.weatherData.location ? "  /  " : "") + "Offline - cached" : "")
                        if (modelData === "player" && player)
                            return (root.mediaData.playing ? "Playing" : "Paused") + (player.trackArtist ? "  /  " + player.trackArtist : "")
                        return ""
                    }
                    Flickable {
                        id: liveViewport
                        objectName: "panel-viewport-" + livePanel.modelData
                        anchors.fill: parent
                        anchors.margins: Math.min(12, parent.width / 2, parent.height / 2)
                        clip: true
                        contentWidth: width
                        contentHeight: liveContent.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height
                        ScrollBar.vertical: ScrollBar { id: liveScrollBar; width: 12; policy: ScrollBar.AsNeeded }
                        Column {
                            id: liveContent
                            width: Math.max(0, liveViewport.width - (livePanel.corner ? liveScrollBar.width : 0))
                            spacing: 5
                            Text {
                                width: parent.width; text: livePanel.title; color: "#c5c9c5"
                                font.pixelSize: 14; elide: Text.ElideRight
                            }
                            Text {
                                objectName: "panel-value-" + livePanel.modelData
                                width: parent.width; text: livePanel.value; textFormat: Text.PlainText
                                color: "white"; font.pixelSize: 18; wrapMode: Text.Wrap
                            }
                            Text {
                                objectName: "panel-detail-" + livePanel.modelData
                                width: parent.width; visible: text !== ""; text: livePanel.detail; textFormat: Text.PlainText
                                color: "#a5aaa8"; font.pixelSize: 12; wrapMode: Text.Wrap
                            }
                            Text {
                                width: parent.width
                                visible: livePanel.modelData === "notification" && root.notificationMode === "open"
                                    && root.notificationData && root.notificationData.countAvailable && !root.notificationData.detailsAvailable
                                text: "Notification details unavailable"
                                textFormat: Text.PlainText
                                color: "#a5aaa8"; font.pixelSize: 12; wrapMode: Text.Wrap
                            }
                            NotificationBrowse {
                                objectName: "lock-notification-browser"
                                width: parent.width
                                height: implicitHeight
                                openMode: livePanel.modelData === "notification" && root.notificationMode === "open"
                                    && root.mode === 1 && root.visible && livePanel.visible
                                    && root.notificationData !== null && root.notificationData.detailsAvailable === true
                                visible: openMode
                                notifications: openMode ? root.notificationData.pending : []
                            }
                        }
                    }
                }
            }

            Repeater {
                id: systemPanels
                model: [{ key: "cpu", title: "CPU" }, { key: "memory", title: "Memory" }]
                delegate: Rectangle {
                    required property var modelData
                    objectName: "panel-" + modelData.key
                    readonly property int percent: !root.systemData ? 0 : modelData.key === "cpu"
                        ? root.systemData.systemCpuPercent : root.systemData.systemMemPercent
                    parent: root.gridMode ? gridCanvas : root.positioned(modelData.key) ? root : dashboardContent
                    width: root.panelWidth(modelData.key, root.positioned(modelData.key) ? Math.min(600, root.width) : dashboardContent.width)
                    height: root.panelHeight(modelData.key, Math.min(systemContent.implicitHeight + 24, root.positioned(modelData.key) ? root.height : Infinity))
                    x: root.panelX(modelData.key, width)
                    y: root.placed(modelData.key) ? root.panelY(modelData.key, height) : dashboardContent.positionFor(modelData.key)
                    clip: root.placed(modelData.key) || root.sized(modelData.key)
                    visible: root.mode === 1 && dashboardContent.shown(modelData.key)
                    color: "transparent"
                    border.width: 0
                    radius: 6
                    PanelBackdrop { screen: root }
                    Flickable {
                        id: systemViewport
                        anchors.fill: parent
                        anchors.margins: Math.min(12, parent.width / 2, parent.height / 2)
                        clip: true
                        contentWidth: width
                        contentHeight: systemContent.implicitHeight
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: systemViewport.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                    Column {
                        id: systemContent
                        width: systemViewport.width
                        spacing: 8
                        Text {
                            objectName: "panel-value-" + modelData.key
                            width: parent.width
                            text: modelData.title + "  /  " + (root.systemData ? percent + "%" : "Unavailable")
                            color: "white"; font.pixelSize: 18
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            width: parent.width; height: 8; radius: 4; color: "#414745"
                            Rectangle { width: parent.width * Math.max(0, Math.min(100, percent)) / 100; height: parent.height; radius: 4; color: "#c4746e" }
                        }
                        Text {
                            width: parent.width
                            visible: modelData.key === "memory" && root.systemData !== null
                            text: root.systemData ? (root.systemData.systemMemUsedMiB / 1024).toFixed(1) + " / " + (root.systemData.systemMemTotalMiB / 1024).toFixed(1) + " GiB" : ""
                            color: "#a5aaa8"; font.pixelSize: 12; elide: Text.ElideRight
                        }
                    }
                    }
                }
            }

            Repeater {
                id: quotes
                model: [
                    { key: "stock", title: "S&P 500", unit: "index points", source: "Yahoo Finance (^GSPC)", age: 1800000, precision: 2 },
                    { key: "usd", title: "EUR / USD", unit: "USD / EUR", source: "ExchangeRate-API", age: 172800000, precision: 4 }
                ]
                delegate: quoteComponent
            }

            Repeater {
                parent: root
                model: [{ key: "gold", title: "Gold", unit: "USD / troy oz", source: "Gold API", age: 1800000, precision: 2 }]
                delegate: quoteComponent
                onItemAdded: function(index, item) {
                    root.goldPanel = item
                }
                onItemRemoved: function(index, item) {
                    if (root.goldPanel === item) root.goldPanel = null
                }
            }

            Component {
                id: quoteComponent
                Rectangle {
                    id: quotePanel
                    required property var modelData
                    readonly property var quote: root.dataService.snapshots[modelData.key]
                    readonly property bool fixedGold: modelData.key === "gold"
                    objectName: "quote-" + modelData.key
                    parent: root.gridMode ? gridCanvas : root.positioned(modelData.key) || fixedGold ? root : dashboardContent
                    width: root.panelWidth(modelData.key, root.positioned(modelData.key) ? Math.min(fixedGold ? 360 : 600, root.width) : fixedGold ? Math.max(0, Math.min(360, root.width - 2 * root.cornerMargin)) : dashboardContent.width)
                    height: root.panelHeight(modelData.key, root.positioned(modelData.key) ? Math.min(quoteColumn.implicitHeight + 24, root.height) : fixedGold ? Math.min(quoteColumn.implicitHeight + 24, root.height * 0.35,
                        Math.max(0, root.height - root.bottomReserve - root.cornerMargin - root.cornerGap)) : quoteColumn.implicitHeight + 24)
                    x: root.placed(modelData.key) ? root.panelX(modelData.key, width) : fixedGold ? root.cornerMargin : 0
                    y: root.placed(modelData.key) ? root.panelY(modelData.key, height) : fixedGold ? root.cornerMargin : dashboardContent.positionFor(modelData.key)
                    visible: root.mode === 1 && dashboardContent.shown(modelData.key)
                    color: "transparent"
                    border.width: 0
                    radius: 6
                    PanelBackdrop { screen: root }

                    Flickable {
                        id: quoteViewport
                        objectName: "quote-viewport-" + modelData.key
                        anchors.fill: parent
                        anchors.margins: Math.min(12, parent.width / 2, parent.height / 2)
                        clip: true
                        contentWidth: width
                        contentHeight: quoteColumn.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height
                        ScrollBar.vertical: ScrollBar { id: quoteScrollBar; width: 12; policy: quoteViewport.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                        Column {
                            id: quoteColumn
                            width: Math.max(0, quoteViewport.width - (quotePanel.fixedGold ? quoteScrollBar.width : 0))
                            spacing: 5

                            Text {
                                objectName: "quoteTitle"
                                width: parent.width
                                textFormat: Text.PlainText
                                text: quotePanel.modelData.key === "stock" && root.dataService.stockUrl
                                    ? (quotePanel.quote && quotePanel.quote.symbol ? quotePanel.quote.symbol : "Stock") + "  /  "
                                        + (quotePanel.quote && quotePanel.quote.instrument === "INDEX" ? "index points" : (quotePanel.quote && quotePanel.quote.currency ? quotePanel.quote.currency + " / share" : "quote"))
                                    : quotePanel.modelData.title + "  /  " + quotePanel.modelData.unit
                                color: "#c5c9c5"
                                font.pixelSize: 14
                                elide: Text.ElideRight
                            }
                            Text {
                                objectName: "quoteValue"
                                width: parent.width
                                text: quotePanel.quote ? Number(quotePanel.quote.value).toLocaleString(Qt.locale(), "f", quotePanel.modelData.precision) : "--"
                                color: "white"
                                font.pixelSize: 24
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                objectName: "quoteStatus"
                                width: parent.width
                                text: root.dataService.status(quotePanel.modelData.key, quotePanel.modelData.age) + "  |  "
                                    + ((quotePanel.modelData.key === "stock" && root.dataService.stockUrl) || (quotePanel.modelData.key === "gold" && root.dataService.goldUrl) ? "Custom feed" : quotePanel.modelData.source)
                                    + (quotePanel.quote ? "  |  " + root.dataService.timeText(quotePanel.quote.asOf) : "")
                                color: "#a5aaa8"
                                font.pixelSize: 12
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }

            Flickable {
                id: newsGroup
                objectName: "widget-news"
                parent: root.gridMode ? gridCanvas : root.positioned("news") ? root : dashboardContent
                width: root.panelWidth("news", root.positioned("news") ? Math.min(600, root.width) : dashboardContent.width)
                height: root.panelHeight("news", Math.min(newsContent.implicitHeight, root.positioned("news") ? root.height : Infinity))
                x: root.panelX("news", width)
                y: root.placed("news") ? root.panelY("news", height) : dashboardContent.positionFor("news")
                visible: root.mode === 1 && dashboardContent.shown("news")
                clip: root.placed("news") || root.sized("news")
                contentWidth: width
                contentHeight: newsContent.implicitHeight
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: newsGroup.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                PanelBackdrop { parent: newsGroup; screen: root }

                Column {
                id: newsContent
                objectName: "news-content"
                width: newsGroup.width
                spacing: 20

                Rectangle { width: parent.width; height: 1; color: "#414745" }
                Text {
                    text: "Top stories"
                    color: "white"
                    font.pixelSize: 22
                    font.weight: Font.Medium
                }
                Text {
                    width: parent.width
                    readonly property var feed: root.dataService.snapshots.news
                    text: root.dataService.status("news", 1800000) + "  |  " + (root.dataService.newsUrl ? "Custom feed" : "BBC News RSS")
                        + (feed ? "  |  fetched " + root.dataService.timeText(feed.asOf) : "")
                    color: "#a5aaa8"
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }
                Text {
                    visible: !root.dataService.snapshots.news
                    text: root.dataService.failures.news ? "News unavailable" : "Loading news..."
                    color: "#c5c9c5"
                    font.pixelSize: 15
                }
                Repeater {
                    model: root.dataService.snapshots.news ? root.dataService.snapshots.news.stories : []
                    delegate: Column {
                        required property var modelData
                        required property int index
                        width: newsContent.width
                        spacing: 4
                        Text {
                            width: parent.width
                            text: (index + 1) + ".  " + modelData.title
                            textFormat: Text.PlainText
                            color: "#f1f3f1"
                            font.pixelSize: 16
                            wrapMode: Text.Wrap
                        }
                        Text {
                            width: parent.width
                            text: "Published " + root.dataService.timeText(modelData.published)
                            color: "#a5aaa8"
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }
                }
                }
            }
        }
    }

}