import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: panel

    required property var variantHost
    readonly property var theme: variantHost.activeItem ? variantHost.activeItem.settingsTheme : null
    readonly property bool v2: variantHost.runningVariant === "v2"
    property int page: 0
    readonly property string themeGenerator: Quickshell.env("HOME") + "/.config/quickshell/services/wallpaper-theme.py"
    readonly property string generatedThemes: Quickshell.env("HOME") + "/.config/omarchy/themes"
    property string wallpaperPath: ""
    property string generationMode: "dark"
    property var previews: []
    property var selectedPreview: null
    property string previewMessage: ""
    property bool previewError: false
    property string batchMessage: ""
    property bool batchError: false
    property bool batchPending: false
    property bool listPending: false
    property bool awaitingWallpaperSources: false
    readonly property bool themeBusy: generateProcess.running || listProcess.running || applyProcess.running

    function reloadPreviews() {
        if (listProcess.running) listPending = true
        else listProcess.running = true
    }
    function generateMissing() {
        if (!theme) return
        if (!theme.omarchyCurrentRootResolved || batchProcess.running) {
            batchPending = true
            return
        }
        batchPending = false
        batchError = false
        batchMessage = "Checking wallpaper themes..."
        batchProcess.command = ["python3", themeGenerator, "generate-missing",
                                theme.omarchyCurrentRoot + "/theme", generatedThemes]
                                .concat(theme.wallpaperSourcePaths)
                                .concat(["--mode", generationMode, "--fallback-template",
                                         Quickshell.env("HOME") + "/.config/aether/theme"])
        batchProcess.running = true
    }
    function selectPreview(name) {
        for (let index = 0; index < previews.length; index++) {
            if (previews[index].name === name) {
                selectedPreview = previews[index]
                return
            }
        }
        selectedPreview = previews.length ? previews[0] : null
    }
    function generatePreview() {
        if (themeBusy || !theme || !wallpaperPath) return
        previewError = false
        previewMessage = "Generating preview..."
        generateProcess.command = ["python3", themeGenerator, "generate", wallpaperPath,
                                   theme.omarchyCurrentRoot + "/theme", generatedThemes,
                                   "--mode", generationMode, "--fallback-template",
                                   Quickshell.env("HOME") + "/.config/aether/theme"]
        generateProcess.running = true
    }
    function applyPreview() {
        if (themeBusy || !theme || !selectedPreview) return
        previewError = false
        previewMessage = "Applying theme..."
        applyProcess.command = ["python3", themeGenerator, "apply", selectedPreview.name,
                                generatedThemes, theme.omarchyInstallRoot]
        applyProcess.running = true
    }

    function open() {
        if (!variantHost.ready || !theme) return
        theme.closePopups()
        theme.barUnlocked = false
        if (!theme.activateFocusedPopupScreen()) return
        visible = true
        awaitingWallpaperSources = !theme.currentThemeName
        reloadPreviews()
        generateMissing()
    }
    function close() { visible = false; awaitingWallpaperSources = false }
    function toggle() { if (visible) close(); else open() }
    function openPicker(mode) {
        close()
        theme.ipcOpenPicker(mode)
    }

    screen: theme ? theme.activePopupScreen : null
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-settings"
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    FileDialog {
        id: wallpaperDialog
        title: "Choose wallpaper"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp *.gif)", "All files (*)"]
        onAccepted: {
            var value = String(selectedFile)
            if (value.indexOf("file://") === 0) {
                panel.wallpaperPath = decodeURIComponent(value.substring(7))
                panel.previewMessage = ""
            } else {
                panel.previewError = true
                panel.previewMessage = "Choose a local image file."
            }
        }
    }

    Process {
        id: batchProcess
        stdout: StdioCollector { id: batchOutput; waitForEnd: true }
        stderr: StdioCollector { id: batchErrorOutput; waitForEnd: true }
        onExited: function(code) {
            try {
                let result = JSON.parse(batchOutput.text)
                panel.batchError = code !== 0 || result.failures.length > 0
                panel.batchMessage = panel.batchError
                    ? "Wallpaper theme generation failed: " + result.failures.join("; ")
                    : "Wallpaper themes: " + result.generated + " generated, " + result.skipped + " already available."
            } catch (error) {
                panel.batchError = true
                panel.batchMessage = "Wallpaper theme generation failed: " + (batchErrorOutput.text.trim() || "Could not read the result.")
            }
            Qt.callLater(function() {
                panel.reloadPreviews()
                if (panel.batchPending) panel.generateMissing()
            })
        }
    }
    Process {
        id: generateProcess
        stdout: StdioCollector { id: generateOutput; waitForEnd: true }
        stderr: StdioCollector { id: generateError; waitForEnd: true }
        onExited: function(code) {
            if (code !== 0) {
                panel.previewError = true
                panel.previewMessage = generateError.text.trim() || "Theme generation failed."
                return
            }
            try {
                panel.selectedPreview = JSON.parse(generateOutput.text)
                panel.previewError = false
                panel.previewMessage = "Preview saved. Apply when ready."
                panel.reloadPreviews()
            } catch (error) {
                panel.previewError = true
                panel.previewMessage = "Could not read the generated preview."
            }
        }
    }
    Process {
        id: currentWallpaperProcess
        command: ["bash", "-c", "if [ -f \"$1\" ]; then readlink -f \"$1\"; elif command -v awww >/dev/null 2>&1; then awww query; fi", "wallpaper", panel.theme ? panel.theme.currentBackgroundPath : ""]
        stdout: StdioCollector { id: currentWallpaperOutput; waitForEnd: true }
        onExited: function(code) {
            let value = currentWallpaperOutput.text.trim()
            let marker = "currently displaying: image: "
            if (value.indexOf(marker) >= 0) {
                let rows = value.split("\n")
                let screenName = panel.theme && panel.theme.activePopupScreen ? panel.theme.activePopupScreen.name : ""
                let selected = ""
                for (let index = 0; index < rows.length; index++) {
                    let position = rows[index].indexOf(marker)
                    if (position < 0) continue
                    let path = rows[index].substring(position + marker.length).trim()
                    if (!selected || (screenName && rows[index].indexOf(screenName + ":") >= 0)) selected = path
                    if (screenName && rows[index].indexOf(screenName + ":") >= 0) break
                }
                value = selected
            }
            if (code === 0 && value.indexOf("/") === 0) {
                panel.wallpaperPath = value
                panel.previewMessage = ""
            } else {
                panel.previewError = true
                panel.previewMessage = "Could not determine the current wallpaper."
            }
        }
    }
    Process {
        id: listProcess
        command: ["python3", panel.themeGenerator, "list", panel.generatedThemes]
        stdout: StdioCollector { id: listOutput; waitForEnd: true }
        stderr: StdioCollector { id: listError; waitForEnd: true }
        onExited: function(code) {
            if (code !== 0) {
                panel.previewError = true
                panel.previewMessage = listError.text.trim() || "Could not load saved previews."
            } else {
                try {
                    let previous = panel.selectedPreview ? panel.selectedPreview.name : ""
                    panel.previews = JSON.parse(listOutput.text)
                    panel.selectPreview(previous)
                } catch (error) {
                    panel.previewError = true
                    panel.previewMessage = "Could not read saved previews."
                }
            }
            if (panel.listPending) {
                panel.listPending = false
                Qt.callLater(panel.reloadPreviews)
            }
        }
    }
    Process {
        id: applyProcess
        stdout: StdioCollector { id: applyOutput; waitForEnd: true }
        stderr: StdioCollector { id: applyError; waitForEnd: true }
        onExited: function(code) {
            panel.previewError = code !== 0
            panel.previewMessage = code === 0 ? "Theme applied." : "Application failed and may be partially applied. " + (applyError.text.trim() || "Check Omarchy's configuration.")
            if (code === 0 && panel.theme) panel.theme.ipcApplyTheme(applyOutput.text)
        }
    }

    Connections {
        target: panel.variantHost
        function onPhaseChanged() { if (!panel.variantHost.ready) panel.close() }
    }
    Connections {
        target: panel.theme
        function onOmarchyCurrentRootResolvedChanged() {
            if (panel.batchPending && panel.theme.omarchyCurrentRootResolved) panel.generateMissing()
        }
        function onWallpaperSourcePathsChanged() {
            if (panel.visible && panel.awaitingWallpaperSources && panel.theme.currentThemeName) {
                panel.awaitingWallpaperSources = false
                panel.generateMissing()
            }
        }
        function onImagePickerVisibleChanged() {
            if (panel.theme.imagePickerVisible) panel.close()
        }
        function onActivePopupScreenChanged() {
            if (!panel.theme.activePopupScreen) panel.close()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#80000000"
        MouseArea { anchors.fill: parent; onClicked: panel.close() }
    }

    Loader {
        anchors.centerIn: parent
        width: Math.max(0, Math.min(860, panel.width - 24))
        height: Math.max(0, Math.min(650, panel.height - 24))
        active: panel.visible && panel.theme !== null
        sourceComponent: settingsContent
    }

    Component {
        id: settingsContent

        Rectangle {
            id: surface
            color: Qt.rgba(panel.theme.paper.r, panel.theme.paper.g, panel.theme.paper.b, 0.98)
            border.color: panel.theme.pillBorder
            border.width: 1
            radius: 8
            clip: true
            focus: true
            Keys.onEscapePressed: panel.close()
            Component.onCompleted: forceActiveFocus()

            component ActionButton: Button {
                id: action
                property bool selected: false
                implicitHeight: 34
                implicitWidth: Math.max(76, label.implicitWidth + 24)
                font.family: panel.theme.mono
                font.pixelSize: 11
                contentItem: Text {
                    id: label
                    text: action.text
                    color: action.selected ? panel.theme.seal : panel.theme.ink
                    font: action.font
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: Rectangle {
                    radius: 5
                    color: action.selected ? panel.theme.fillActive : action.hovered || action.activeFocus ? panel.theme.fillHover : panel.theme.fillIdle
                    border.color: action.selected || action.activeFocus ? panel.theme.seal : panel.theme.sep
                    border.width: 1
                }
            }

            component Heading: Text {
                color: panel.theme.ink
                font.family: panel.theme.mono
                font.pixelSize: 19
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }

            component SectionLabel: Text {
                color: panel.theme.sumiHi
                font.family: panel.theme.mono
                font.pixelSize: 11
                font.weight: Font.DemiBold
                Layout.topMargin: 12
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }

            component Choice: ColumnLayout {
                id: choice
                property string label
                property string setting
                property var options: []
                spacing: 8
                Layout.fillWidth: true
                SectionLabel { text: choice.label }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: choice.options
                        delegate: ActionButton {
                            required property var modelData
                            text: modelData.label
                            selected: panel.theme[choice.setting] === modelData.value
                            onClicked: panel.theme[choice.setting] = modelData.value
                        }
                    }
                }
            }

            component Toggle: CheckBox {
                id: toggleControl
                required property string setting
                Layout.fillWidth: true
                implicitHeight: 36
                checked: panel.theme[setting]
                onToggled: panel.theme[setting] = checked
                font.family: panel.theme.mono
                font.pixelSize: 11
                indicator: Rectangle {
                    x: toggleControl.width - width
                    y: (toggleControl.height - height) / 2
                    width: 36; height: 20; radius: 10
                    color: toggleControl.checked ? panel.theme.seal : panel.theme.fillIdle
                    border.color: toggleControl.activeFocus ? panel.theme.ink : panel.theme.sep
                    Rectangle {
                        width: 14; height: 14; radius: 7
                        x: toggleControl.checked ? 19 : 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: toggleControl.checked ? panel.theme.paper : panel.theme.sumi
                    }
                }
                contentItem: Text {
                    text: toggleControl.text
                    font: toggleControl.font
                    color: toggleControl.enabled ? panel.theme.ink : panel.theme.sumi
                    verticalAlignment: Text.AlignVCenter
                    rightPadding: 48
                    elide: Text.ElideRight
                }
            }

            component OpacityControl: ColumnLayout {
                id: opacityControl
                property string label
                property string setting
                property real minimum: 0
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: opacityControl.label
                        color: panel.theme.ink
                        font.family: panel.theme.mono; font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    Text {
                        text: Math.round(opacitySlider.value * 100) + "%"
                        color: panel.theme.sumiHi
                        font.family: panel.theme.mono; font.pixelSize: 11
                    }
                }
                Slider {
                    id: opacitySlider
                    Layout.fillWidth: true
                    from: opacityControl.minimum; to: 1; stepSize: 0.01
                    value: panel.theme[opacityControl.setting]
                    Accessible.name: opacityControl.label
                    onMoved: if (!pressed) panel.theme[opacityControl.setting] = value
                    onPressedChanged: if (!pressed) panel.theme[opacityControl.setting] = value
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: surface.width < 600 ? 112 : 190
                    color: Qt.rgba(panel.theme.ink.r, panel.theme.ink.g, panel.theme.ink.b, 0.05)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 5
                        Text {
                            text: "Settings"
                            color: panel.theme.ink
                            font.family: panel.theme.mono; font.pixelSize: 17; font.weight: Font.DemiBold
                            Layout.topMargin: 10; Layout.bottomMargin: 18
                        }
                        Repeater {
                            model: ["Bar", "Appearance", "Widgets", "Desktop"]
                            delegate: ActionButton {
                                required property string modelData
                                required property int index
                                Layout.fillWidth: true
                                text: modelData
                                selected: panel.page === index
                                onClicked: panel.page = index
                            }
                        }
                        Item { Layout.fillHeight: true }
                        Text {
                            text: panel.v2 ? "Bar V2" : "Bar V1"
                            color: panel.theme.sumi
                            font.family: panel.theme.mono; font.pixelSize: 10
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ActionButton {
                        id: closeButton
                        anchors.top: parent.top; anchors.right: parent.right
                        anchors.margins: 14
                        width: 34; implicitWidth: 34
                        text: "\u00d7"
                        Accessible.name: "Close settings"
                        onClicked: panel.close()
                        z: 2
                    }

                    ScrollView {
                        anchors.fill: parent
                        anchors.leftMargin: 24; anchors.rightMargin: 24
                        anchors.topMargin: 24; anchors.bottomMargin: 20
                        clip: true
                        contentWidth: availableWidth

                        ColumnLayout {
                            width: parent.width
                            spacing: 10

                            Heading { text: ["Bar", "Appearance", "Widgets", "Desktop"][panel.page]; Layout.rightMargin: 42 }
                            Text {
                                visible: panel.batchMessage !== ""
                                text: panel.batchMessage
                                color: panel.batchError ? panel.theme.seal : panel.theme.sumiHi
                                font.family: panel.theme.mono; font.pixelSize: 11
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                            }

                            ColumnLayout {
                                visible: panel.page === 0
                                Layout.fillWidth: true
                                spacing: 10
                                Choice {
                                    label: "Position"; setting: "barPosition"
                                    options: [{label: "Top", value: "top"}, {label: "Bottom", value: "bottom"}]
                                }
                                Loader {
                                    Layout.fillWidth: true
                                    active: panel.v2
                                    sourceComponent: Choice {
                                        label: "Bar shape"; setting: "barShellStyle"
                                        options: [{label: "Full", value: "full"}, {label: "Fit", value: "fit"}, {label: "Dock", value: "dock"}, {label: "Notch", value: "notch"}]
                                    }
                                }
                                SectionLabel { text: "Arrangement" }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    ActionButton {
                                        text: "Edit arrangement"
                                        onClicked: { panel.close(); panel.theme.barUnlocked = true }
                                    }
                                    ActionButton { text: "Default layout"; onClicked: panel.theme.fnDefaultLayout() }
                                    ActionButton { visible: !panel.v2; text: "Split all"; onClicked: panel.theme.fnSplitAll() }
                                    ActionButton { visible: !panel.v2; text: "Merge all"; onClicked: panel.theme.fnMergeAll() }
                                }
                                Choice {
                                    label: "Workspaces"; setting: "workspaceMode"
                                    options: [{label: "10", value: "10"}, {label: "5", value: "5"}, {label: "Active", value: "active"}]
                                }
                                Choice {
                                    label: "Workspace style"; setting: "workspaceStyle"
                                    options: panel.v2
                                        ? [{label: "Default", value: "default"}, {label: "Numbers", value: "numbers"}, {label: "Apps", value: "magic"}, {label: "Kanji", value: "kanji"}, {label: "Frame", value: "rings"}, {label: "Aurora", value: "aurora"}]
                                        : [{label: "Default", value: "default"}, {label: "Numbers", value: "numbers"}, {label: "Apps", value: "magic"}]
                                }
                            }

                            ColumnLayout {
                                visible: panel.page === 1
                                Layout.fillWidth: true
                                spacing: 10
                                SectionLabel { text: "Opacity" }
                                OpacityControl { label: "Bar and panels"; setting: "barOpacity"; minimum: 0.1 }
                                OpacityControl { visible: !panel.v2; label: "Widget pills"; setting: "pillOpacity" }
                                Repeater {
                                    model: panel.v2 ? [] : [{label: "Frosted bar", setting: "styleFrost"}]
                                    delegate: Toggle {
                                        required property var modelData
                                        text: modelData.label; setting: modelData.setting
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Blur is controlled by the compositor. Transparency reveals blur only when it is enabled for Quickshell surfaces."
                                    color: panel.theme.sumi; font.family: panel.theme.mono; font.pixelSize: 10
                                    wrapMode: Text.Wrap
                                }
                                Repeater {
                                    model: panel.v2
                                        ? [{label: "Bar border", setting: "barBorderEnabled"}, {label: "Panel and tooltip borders", setting: "panelTooltipBorderEnabled"}]
                                        : [{label: "Borders", setting: "styleBorder"}, {label: "Shadows", setting: "styleShadow"}, {label: "Small corners", setting: "styleRadiusSmall"}]
                                    delegate: Toggle {
                                        required property var modelData
                                        text: modelData.label; setting: modelData.setting
                                    }
                                }
                                SectionLabel { text: "Bar color" }
                                Flow {
                                    Layout.fillWidth: true; spacing: 8
                                    Repeater {
                                        model: panel.theme.barColorOptions
                                        delegate: Button {
                                            id: swatch
                                            required property string modelData
                                            width: 36; height: 36
                                            Accessible.name: panel.theme.barColorLabel(modelData)
                                            onClicked: panel.theme.barColor = modelData
                                            background: Rectangle {
                                                radius: 5; color: panel.theme.paletteColor(swatch.modelData)
                                                border.width: panel.theme.barColor === swatch.modelData || swatch.activeFocus ? 3 : 1
                                                border.color: panel.theme.paletteContrastColor(swatch.modelData)
                                            }
                                            ToolTip.visible: hovered
                                            ToolTip.text: Accessible.name
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                visible: panel.page === 2
                                Layout.fillWidth: true
                                SectionLabel { text: "Visible widgets" }
                                Toggle { text: "CPU"; setting: "modCpu" }
                                Toggle { text: "Memory"; setting: "modMemory" }
                                Toggle { text: "Brightness"; setting: "modBrightness"; visible: panel.theme.hasBacklight }
                                Toggle { text: "Bluetooth"; setting: "modBluetooth" }
                                Toggle { text: "Network"; setting: "modNetwork"; enabled: panel.theme.networkMode !== "wifi" }
                                Toggle { text: "Volume"; setting: "modVolume" }
                                Toggle { text: "Now playing"; setting: "modMpris" }
                                Toggle { text: "AI usage"; setting: "modClaude" }
                                Toggle { text: "Power profile"; setting: "modPower" }
                                Toggle { text: "Status"; setting: "modStatus" }
                                Toggle { text: "Quick tools"; setting: "modQuick" }
                                Repeater {
                                    model: panel.v2
                                        ? [{label: "GPU", setting: "modGpu"}, {label: "CPU temperature", setting: "modCpuTemperature"}, {label: "Storage", setting: "modStorage"}]
                                        : []
                                    delegate: Toggle {
                                        required property var modelData
                                        text: modelData.label; setting: modelData.setting
                                    }
                                }
                            }

                            ColumnLayout {
                                visible: panel.page === 3
                                Layout.fillWidth: true
                                spacing: 10
                                SectionLabel { text: "Theme and wallpaper" }
                                Text {
                                    text: panel.theme.currentThemeName || "Current theme"
                                    color: panel.theme.ink; font.family: panel.theme.mono; font.pixelSize: 12
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    ActionButton { text: "Choose theme"; onClicked: panel.openPicker("theme") }
                                    ActionButton { text: "Choose wallpaper"; onClicked: panel.openPicker("wallpaper") }
                                }
                                SectionLabel { text: "Generate wallpaper theme" }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    ActionButton {
                                        text: "Browse image"
                                        enabled: !panel.themeBusy
                                        onClicked: wallpaperDialog.open()
                                    }
                                    ActionButton {
                                        text: "Current wallpaper"
                                        enabled: !panel.themeBusy && !currentWallpaperProcess.running
                                        onClicked: currentWallpaperProcess.running = true
                                    }
                                    ActionButton {
                                        text: "Dark"; selected: panel.generationMode === "dark"
                                        enabled: !panel.themeBusy
                                        onClicked: panel.generationMode = "dark"
                                    }
                                    ActionButton {
                                        text: "Light"; selected: panel.generationMode === "light"
                                        enabled: !panel.themeBusy
                                        onClicked: panel.generationMode = "light"
                                    }
                                    ActionButton {
                                        text: "Generate preview"
                                        enabled: !panel.themeBusy && panel.wallpaperPath !== ""
                                        onClicked: panel.generatePreview()
                                    }
                                }
                                TextField {
                                    Layout.fillWidth: true
                                    enabled: !panel.themeBusy
                                    text: panel.wallpaperPath
                                    placeholderText: "Wallpaper path"
                                    Accessible.name: "Wallpaper path"
                                    font.family: panel.theme.mono; font.pixelSize: 11
                                    onTextEdited: { panel.wallpaperPath = text; panel.previewMessage = "" }
                                }
                                ComboBox {
                                    visible: panel.previews.length > 0
                                    enabled: !panel.themeBusy
                                    Layout.fillWidth: true
                                    model: panel.previews
                                    textRole: "name"
                                    currentIndex: {
                                        for (let index = 0; index < panel.previews.length; index++)
                                            if (panel.selectedPreview && panel.previews[index].name === panel.selectedPreview.name) return index
                                        return -1
                                    }
                                    onActivated: function(index) { panel.selectedPreview = panel.previews[index] }
                                    Accessible.name: "Saved generated themes"
                                }
                                Image {
                                    visible: panel.selectedPreview !== null
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: visible ? 150 : 0
                                    source: panel.selectedPreview ? "file://" + panel.selectedPreview.wallpaper.split("/").map(encodeURIComponent).join("/") : ""
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    sourceSize.width: 600; sourceSize.height: 300
                                }
                                Flow {
                                    visible: panel.selectedPreview !== null
                                    Layout.fillWidth: true; spacing: 4
                                    Repeater {
                                        model: panel.selectedPreview ? panel.selectedPreview.colors : []
                                        delegate: Rectangle {
                                            required property string modelData
                                            width: 25; height: 25; radius: 3
                                            color: modelData
                                            border.color: panel.theme.sep; border.width: 1
                                            Accessible.name: modelData
                                        }
                                    }
                                }
                                ActionButton {
                                    visible: panel.selectedPreview !== null
                                    text: "Apply generated theme"
                                    enabled: !panel.themeBusy
                                    onClicked: panel.applyPreview()
                                }
                                Text {
                                    visible: panel.previewMessage !== ""
                                    text: panel.previewMessage
                                    color: panel.previewError ? panel.theme.seal : panel.theme.sumiHi
                                    font.family: panel.theme.mono; font.pixelSize: 11
                                    Layout.fillWidth: true; wrapMode: Text.Wrap
                                }
                                Choice {
                                    label: "Picker style"; setting: "pickerStyle"
                                    options: [{label: "Tanzaku", value: "tanzaku"}, {label: "Hearthstone", value: "hearthstone"}, {label: "Carousel", value: "carousel"}]
                                }
                                SectionLabel { text: "Formats" }
                                Toggle { text: "12-hour clock"; setting: "clock12h" }
                                Toggle { text: "Imperial weather units"; setting: "weatherImperial" }
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }
        }
    }
}