import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import "../services" as SharedServices
import "../modules" as Modules
import "ScreenSelection.js" as ScreenSelection
import "LockLayout.js" as LockLayout

// Root is a Scope (instead of WlSessionLock) because WlSessionLock only accepts
// a single child (its surface), and we need a Timer + Connections next to it.
Scope {
    id: root
    required property var lockSettings
    property var weatherData: null
    property var notificationData: null
    readonly property bool weatherActive: lock.locked && !closing && secondaryMode === 1
        && Quickshell.screens.length > 1
        && LockLayout.normalize("widgets", lockSettings.lockWidgetLayout).some(function(entry) {
            return entry.id === "weather" && entry.visible
        })
    property color foregroundColor: "#c5c9c5"
    property color errorColor: "#c4746e"
    property string preferredAuthenticationOutput: lockSettings.lockOutput
    property int secondaryMode: lockSettings.lockSecondaryMode
    readonly property var authLayout: LockLayout.setVisible(LockLayout.normalize("auth", lockSettings.lockAuthLayout, lockSettings.lockShowAvatar), "avatar", lockSettings.lockShowAvatar)
    readonly property var authenticationScreen: ScreenSelection.authenticationScreen(Quickshell.screens, preferredAuthenticationOutput)
    property var wallpapers: ({})
    property string fallbackWallpaper: Quickshell.env("HOME") + "/Pictures/wallpapers/DSC_7296.jpg"

    Modules.MprisSelect { id: mediaSelection }

    QtObject {
        id: lockPowerData
        readonly property var device: UPower.displayDevice
        readonly property string status: !device ? "Unavailable"
            : device.state === UPowerDeviceState.Charging ? "Charging"
            : device.state === UPowerDeviceState.Discharging ? "Discharging"
            : device.state === UPowerDeviceState.FullyCharged ? "Full" : "Unknown"
    }

    SharedServices.LockDashboardData {
        id: dashboardData
        newsUrl: root.lockSettings.lockNewsUrl
        goldUrl: root.lockSettings.lockGoldUrl
        stockUrl: root.lockSettings.lockStockUrl
        active: lock.locked && !root.closing && root.secondaryMode === 1 && Quickshell.screens.length > 1
    }

    SharedServices.LockPhotos {
        id: lockPhotos
        directory: root.lockSettings.lockPhotoDirectory || "~/Pictures/wallpapers"
        rotationInterval: root.lockSettings.lockPhotoInterval * 1000
        active: lock.locked && !root.closing && root.secondaryMode === 0 && Quickshell.screens.length > 1
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/")
    }

    function refreshWallpapers() {
        wallpapers = ({})
        if (wallpaperQuery.running) {
            wallpaperQuery.refreshPending = true
        } else {
            wallpaperQuery.startQuery()
        }
    }

    Process {
        id: wallpaperQuery
        property var results: ({})
        property bool refreshPending: false
        command: ["awww", "query"]

        function startQuery() {
            results = ({})
            refreshPending = false
            running = true
        }

        stdout: SplitParser {
            onRead: function(line) {
                const match = line.match(/^: ([^:]+): .*?, currently displaying: image: (\/.*)$/)
                if (match)
                    wallpaperQuery.results[match[1]] = match[2]
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (refreshPending) {
                startQuery()
            } else if (exitCode === 0 && exitStatus === 0) {
                root.wallpapers = results
            }
        }
    }

    // ---- Exit animation tuning -------------------------------------------
    property int outDuration: 450   // how long each element takes to leave (ms)
    property int outStagger: 120    // delay between elements leaving (ms)
    readonly property int outroTotal: outStagger * 2 + outDuration

    // True while the exit animation plays (compositor lock is still held)
    property bool closing: false

    // We control lock.locked by hand so the compositor lock is only released
    // AFTER the exit animation has played.
    Connections {
        target: LockScreenState
        function onLockedChanged() {
            if (LockScreenState.locked) {
                root.refreshWallpapers()
                // (Re)lock: cancel any pending release and make sure we're locked
                releaseTimer.stop()
                root.closing = false
                lock.locked = true
            } else if (lock.locked) {
                // Unlock requested: play the exit animation first, then release
                root.closing = true
                releaseTimer.restart()
            }
        }
    }

    // Releases the real lock once the exit animation is done.
    // This also acts as a safety net: the lock is ALWAYS released.
    Timer {
        id: releaseTimer
        interval: root.outroTotal + 80
        onTriggered: {
            lock.locked = false
            root.closing = false
        }
    }

    Component.onCompleted: {
        refreshWallpapers()
        lock.locked = LockScreenState.locked
    }

    WlSessionLock {
        id: lock

        locked: false   // managed manually, see Connections/Timer above
        onLockedChanged: {
            if (LockScreenState.locked !== locked) {
                LockScreenState.locked = locked
            }
        }

        WlSessionLockSurface {
            id: surface
            color: "#000000"
            readonly property bool isAuthenticationScreen: screen && screen === root.authenticationScreen

            onIsAuthenticationScreenChanged: {
                if (isAuthenticationScreen) {
                    pwField.forceActiveFocus()
                    card.playIntro()
                } else {
                    pwField.text = ""
                    pwField.focus = false
                }
            }

            Rectangle {
                id: mainContainer
                anchors.fill: parent
                color: "#000000"

                // Background Wallpaper
                Image {
                    id: wallpaper
                    property bool useFallback: false
                    readonly property string imagePath: surface.screen && root.wallpapers[surface.screen.name]
                        ? root.wallpapers[surface.screen.name] : root.fallbackWallpaper
                    anchors.fill: parent
                    source: root.fileUrl(useFallback ? root.fallbackWallpaper : imagePath)
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: false
                    cache: false
                    onImagePathChanged: useFallback = false
                    onStatusChanged: {
                        if (status === Image.Error && imagePath !== root.fallbackWallpaper)
                            useFallback = true
                    }

                    sourceSize.width: surface.width
                    sourceSize.height: surface.height

                    visible: false // Hidden so MultiEffect can render the blurred version
                }

                MultiEffect {
                    id: blurredWallpaper
                    anchors.fill: wallpaper
                    source: wallpaper
                    blurEnabled: true
                    blur: root.lockSettings.lockBlur
                    blurMax: 32

                    visible: (surface.isAuthenticationScreen || root.secondaryMode === 1) && wallpaper.status === Image.Ready
                }

                MultiEffect {
                    id: panelBlurredWallpaper
                    anchors.fill: wallpaper
                    source: wallpaper
                    blurEnabled: true
                    blur: root.lockSettings.lockPanelBlur
                    blurMax: 32
                    visible: false
                }

                // Dark overlay for contrast
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                    opacity: root.lockSettings.lockDim
                    visible: surface.isAuthenticationScreen || root.secondaryMode === 1
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: surface.isAuthenticationScreen
                    onClicked: pwField.forceActiveFocus()
                }

                SecondaryScreen {
                    anchors.fill: parent
                    visible: !surface.isAuthenticationScreen
                    mode: root.secondaryMode
                    photoUrl: lockPhotos.currentPhoto
                    wallpaperUrl: root.fileUrl(wallpaper.imagePath)
                    fallbackUrl: root.fileUrl(root.fallbackWallpaper)
                    dataService: dashboardData
                    systemData: root.lockSettings
                    powerData: lockPowerData
                    weatherData: root.weatherData
                    mediaData: mediaSelection
                    notificationData: root.notificationData
                    notificationMode: root.lockSettings.lockNotificationMode
                    widgetLayout: root.lockSettings.lockWidgetLayout
                    widgetLayoutMode: root.lockSettings.lockWidgetLayoutMode
                    panelOpacity: root.lockSettings.lockPanelOpacity
                    panelBlur: root.lockSettings.lockPanelBlur
                    wallpaperDim: root.lockSettings.lockDim
                    blurredPanelWallpaper: panelBlurredWallpaper
                }

                Flickable {
                    id: authViewport
                    anchors.fill: parent
                    visible: surface.isAuthenticationScreen
                    clip: true
                    contentWidth: width
                    contentHeight: Math.max(height, card.height + 32)
                    contentY: Math.max(0, Math.min(contentHeight - height, card.y + fieldWrap.y + fieldWrap.height / 2 - height / 2))
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    // Lock Card UI
                    Item {
                        id: card
                        visible: surface.isAuthenticationScreen
                        width: Math.min(320, Math.max(0, parent.width - 32))
                        height: contentColumn.height
                        anchors.centerIn: parent

                        property real baseX: (parent.width - width) / 2
                        property real animOffsetX: 0

                        // How far (px) the clock/avatar travel above their final spot,
                        // and how far the password field travels below its final spot.
                        property real dropDistance: 140
                        property real riseDistance: 140

                        // Shake offset. Entrance/exit transforms live on the child
                        // groups below, so they don't collide with this one.
                        transform: Translate { x: card.animOffsetX }

                        SequentialAnimation {
                            id: shakeAnim
                            loops: 1
                            NumberAnimation { target: card; property: "animOffsetX"; to: -12; duration: 50; easing.type: Easing.OutQuad }
                            NumberAnimation { target: card; property: "animOffsetX"; to: 12; duration: 50; easing.type: Easing.OutQuad }
                            NumberAnimation { target: card; property: "animOffsetX"; to: -8; duration: 50; easing.type: Easing.OutQuad }
                            NumberAnimation { target: card; property: "animOffsetX"; to: 8; duration: 50; easing.type: Easing.OutQuad }
                            NumberAnimation { target: card; property: "animOffsetX"; to: 0; duration: 50; easing.type: Easing.OutQuad }
                        }

                        // ---- Entrance: clock -> avatar -> field ----------------
                        ParallelAnimation {
                            id: introAnim

                            // 1) Clock + date DROP from the top
                            ParallelAnimation {
                                NumberAnimation {
                                    target: clockShift; property: "y"; to: 0
                                    duration: 700
                                    easing.type: Easing.OutBack; easing.overshoot: 0.9
                                }
                                NumberAnimation {
                                    target: clockGroup; property: "opacity"; to: 1
                                    duration: 450; easing.type: Easing.OutCubic
                                }
                            }

                            // 2) Avatar DROPS from the top, slightly after the clock
                            SequentialAnimation {
                                PauseAnimation { duration: 120 }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: avatarShift; property: "y"; to: 0
                                        duration: 700
                                        easing.type: Easing.OutBack; easing.overshoot: 0.9
                                    }
                                    NumberAnimation {
                                        target: avatar; property: "opacity"; to: 1
                                        duration: 450; easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            // 3) Password field SLIDES UP from the bottom, last
                            SequentialAnimation {
                                PauseAnimation { duration: 250 }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: fieldShift; property: "y"; to: 0
                                        duration: 650; easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: fieldWrap; property: "opacity"; to: 1
                                        duration: 450; easing.type: Easing.OutCubic
                                    }
                                }
                            }
                        }

                        // ---- Exit: the entrance in reverse ---------------------
                        // Reversed order (field -> avatar -> clock), reversed
                        // direction, and In* easings (the mirror of the Out* ones).
                        ParallelAnimation {
                            id: outroAnim

                            // 1) Password field slides DOWN first
                            ParallelAnimation {
                                NumberAnimation {
                                    target: fieldShift; property: "y"; to: card.riseDistance
                                    duration: root.outDuration; easing.type: Easing.InCubic
                                }
                                NumberAnimation {
                                    target: fieldWrap; property: "opacity"; to: 0
                                    duration: root.outDuration; easing.type: Easing.InCubic
                                }
                            }

                            // 2) Avatar goes UP
                            SequentialAnimation {
                                PauseAnimation { duration: root.outStagger }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: avatarShift; property: "y"; to: -card.dropDistance
                                        duration: root.outDuration
                                        easing.type: Easing.InBack; easing.overshoot: 0.9
                                    }
                                    NumberAnimation {
                                        target: avatar; property: "opacity"; to: 0
                                        duration: root.outDuration; easing.type: Easing.InCubic
                                    }
                                }
                            }

                            // 3) Clock + date go UP last
                            SequentialAnimation {
                                PauseAnimation { duration: root.outStagger * 2 }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: clockShift; property: "y"; to: -card.dropDistance
                                        duration: root.outDuration
                                        easing.type: Easing.InBack; easing.overshoot: 0.9
                                    }
                                    NumberAnimation {
                                        target: clockGroup; property: "opacity"; to: 0
                                        duration: root.outDuration; easing.type: Easing.InCubic
                                    }
                                }
                            }
                        }

                        // Reset everything to its hidden start position, then play.
                        function playIntro() {
                            outroAnim.stop()
                            introAnim.stop()
                            clockShift.y = -dropDistance
                            avatarShift.y = -dropDistance
                            fieldShift.y = riseDistance
                            clockGroup.opacity = 0
                            avatar.opacity = 0
                            fieldWrap.opacity = 0
                            introAnim.start()
                        }

                        // Starts from wherever things currently are (no `from`), so it
                        // also behaves if unlock happens mid-entrance.
                        function playOutro() {
                            introAnim.stop()
                            outroAnim.restart()
                        }

                        Item {
                            id: contentColumn
                            width: parent.width
                            height: positionFor("")

                            function positionFor(id) {
                                var position = 0
                                for (let index = 0; index < root.authLayout.length; index++) {
                                    let entry = root.authLayout[index]
                                    if (entry.id === id) return position
                                    if (!entry.visible) continue
                                    if (position > 0) position += 16
                                    if (entry.id === "clock") position += clockGroup.height
                                    else if (entry.id === "avatar") position += avatar.height
                                    else if (entry.id === "password") position += fieldWrap.height + 4 + errorText.height
                                }
                                return position
                            }

                            function isVisible(id) {
                                return root.authLayout.some(function(entry) { return entry.id === id && entry.visible })
                            }

                            // Clock + date
                            Column {
                                id: clockGroup
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: contentColumn.positionFor("clock") + (contentColumn.positionFor("clock") > 0 ? 16 : 0)
                                visible: contentColumn.isVisible("clock")
                                spacing: 4
                                opacity: 0
                                transform: Translate { id: clockShift; y: -card.dropDistance }

                                Text {
                                    id: clockText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Qt.formatTime(currentTime, root.lockSettings.lockClock12h ? "h:mm AP" : "hh:mm")
                                    font.pixelSize: 80
                                    font.weight: Font.Thin
                                    color: "#FFFFFF"

                                    property date currentTime: new Date()

                                    Timer {
                                        interval: 1000
                                        running: true
                                        repeat: true
                                        onTriggered: clockText.currentTime = new Date()
                                    }
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Qt.formatDate(clockText.currentTime, "dddd, MMMM d")
                                    font.pixelSize: 16
                                    font.weight: Font.Medium
                                    color: Qt.rgba(1, 1, 1, 0.75)
                                }
                            }

                            // Profile picture
                            Item {
                                id: avatar
                                visible: contentColumn.isVisible("avatar")
                                y: contentColumn.positionFor("avatar") + (contentColumn.positionFor("avatar") > 0 ? 16 : 0)
                                width: 96
                                height: 96
                                anchors.horizontalCenter: parent.horizontalCenter
                                opacity: 0
                                transform: Translate { id: avatarShift; y: -card.dropDistance }

                                Image {
                                    id: avatarImg
                                    anchors.fill: parent
                                    source: "file://" + Quickshell.env("HOME") + "/.face"
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 192
                                    sourceSize.height: 192
                                    smooth: true
                                    asynchronous: true
                                    visible: false // rendered through MultiEffect below
                                }

                                // Circular mask shape
                                Rectangle {
                                    id: avatarMask
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: "black"
                                    layer.enabled: true
                                    visible: false
                                }

                                MultiEffect {
                                    anchors.fill: parent
                                    source: avatarImg
                                    maskEnabled: true
                                    maskSource: avatarMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                    visible: avatarImg.status === Image.Ready
                                }

                                // Fallback if no image is found
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: Qt.rgba(0, 0, 0, 0.5)
                                    visible: avatarImg.status !== Image.Ready

                                    Text {
                                        anchors.centerIn: parent
                                        text: (Quickshell.env("USER") || "?").charAt(0).toUpperCase()
                                        font.pixelSize: 40
                                        font.weight: Font.Medium
                                        color: "#FFFFFF"
                                    }
                                }

                                // Subtle ring
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: 2
                                    border.color: Qt.rgba(1, 1, 1, 0.25)
                                }
                            }

                            // Password field
                            Item {
                                id: fieldWrap
                                width: parent.width
                                height: 50
                                y: contentColumn.positionFor("password") + (contentColumn.positionFor("password") > 0 ? 16 : 0)
                                opacity: 0
                                transform: Translate { id: fieldShift; y: card.riseDistance }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    spacing: 10

                                    TextField {
                                        id: pwField
                                        Layout.fillWidth: true
                                        echoMode: TextInput.Password
                                        enabled: surface.isAuthenticationScreen && !LockScreenState.authenticating && !root.closing
                                        color: '#4fffffff'
                                        background: null
                                        font.pixelSize: 15
                                        horizontalAlignment: TextInput.AlignHCenter
                                        verticalAlignment: TextInput.AlignVCenter
                                        cursorDelegate: Item { width: 0; height: 0 }

                                        onAccepted: {
                                            if (text.length > 0)
                                                LockScreenState.authenticate(text)
                                        }
                                    }

                                    BusyIndicator {
                                        visible: LockScreenState.authenticating
                                        running: LockScreenState.authenticating
                                        implicitWidth: 18
                                        implicitHeight: 18
                                    }
                                }
                            }

                            Text {
                                id: errorText
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: fieldWrap.y + fieldWrap.height + 4
                                text: "Incorrect password"
                                color: root.errorColor
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                opacity: LockScreenState.authFailed ? 1 : 0

                                Behavior on opacity {
                                    NumberAnimation { duration: 200; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }
                }

                Connections {
                    target: LockScreenState
                    function onAuthFailedChanged() {
                        if (LockScreenState.authFailed && surface.isAuthenticationScreen) {
                            shakeAnim.start()
                            pwField.text = ""
                            pwField.forceActiveFocus()
                        }
                    }
                    function onLockedChanged() {
                        // Only the "locked again" direction matters here; the
                        // unlock direction is handled by root.closing below.
                        if (LockScreenState.locked && surface.isAuthenticationScreen) {
                            pwField.forceActiveFocus()
                            card.playIntro()
                        }
                    }
                }

                // Unlock requested -> play the exit animation
                Connections {
                    target: root
                    function onClosingChanged() {
                        if (root.closing) {
                            pwField.text = ""
                            card.playOutro()
                        }
                    }
                }

                Component.onCompleted: {
                    if (surface.isAuthenticationScreen) {
                        pwField.forceActiveFocus()
                        card.playIntro()
                    }
                }
            }
        }
    }
}

