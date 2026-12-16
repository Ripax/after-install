pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property var theme
    property bool loaded: false
    property bool populating: false
    property bool componentReady: false
    property var settingsData: null
    property string message: ""
    property bool failed: false
    signal edited(var value)
    onSettingsDataChanged: if (componentReady && settingsData && !loaded) populate(settingsData)
    Component.onCompleted: {
        componentReady = true
        if (settingsData && !loaded) populate(settingsData)
    }
    spacing: 10

    function selectors(text) {
        return text.split(/[\n,]+/).map(function(item) { return item.trim() }).filter(function(item) { return item.length > 0 })
    }

    function populate(value) {
        populating = true
        innerGap.value = value.gaps_in
        outerGap.value = value.gaps_out
        border.value = value.border_size
        rounding.value = value.rounding
        activeOpacity.value = Math.round(value.active_opacity * 100)
        inactiveOpacity.value = Math.round(value.inactive_opacity * 100)
        fullscreenOpacity.value = Math.round(value.fullscreen_opacity * 100)
        blur.checked = value.blur
        opacityMode.currentIndex = value.opacity_mode === "only" ? 1 : 0
        blurMode.currentIndex = value.blur_mode === "only" ? 1 : 0
        opacityClasses.text = value.opacity_classes.join("\n")
        blurClasses.text = value.blur_classes.join("\n")
        loaded = true
        populating = false
    }

    function changed() {
        if (!loaded || populating) return
        let value = {
            gaps_in: innerGap.value, gaps_out: outerGap.value,
            border_size: border.value, rounding: rounding.value,
            active_opacity: activeOpacity.value / 100,
            inactive_opacity: inactiveOpacity.value / 100,
            fullscreen_opacity: fullscreenOpacity.value / 100,
            blur: blur.checked,
            opacity_mode: opacityMode.currentIndex === 1 ? "only" : "exclude",
            blur_mode: blurMode.currentIndex === 1 ? "only" : "exclude",
            opacity_classes: selectors(opacityClasses.text), blur_classes: selectors(blurClasses.text)
        }
        edited(value)
    }

    component Label: Text {
        color: root.theme.ink
        font.family: root.theme.mono
        font.pixelSize: 11
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
    component NumberSetting: ColumnLayout {
        id: numberSetting
        property alias label: caption.text
        property alias value: input.value
        property int maximum: 100
        onValueChanged: root.changed()
        Layout.fillWidth: true
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Label { id: caption; objectName: "caption" }
            Text {
                objectName: "value-label"
                text: input.value
                color: root.theme.sumiHi
                font.family: root.theme.mono
                font.pixelSize: 11
            }
        }
        Slider {
            id: input
            objectName: "slider"
            enabled: root.loaded
            Layout.fillWidth: true
            from: 0
            to: numberSetting.maximum
            stepSize: 1
            snapMode: Slider.SnapAlways
            Accessible.name: caption.text
        }
    }
    component ClassInput: TextArea {
        enabled: root.loaded
        Layout.fillWidth: true
        Layout.preferredHeight: 78
        color: root.theme.ink
        placeholderTextColor: root.theme.sumi
        placeholderText: "One class per line, for example firefox or org.example.*"
        font.family: root.theme.mono
        font.pixelSize: 11
        selectByMouse: true
        wrapMode: TextEdit.Wrap
        onTextChanged: root.changed()
        background: Rectangle { color: root.theme.fillIdle; border.color: root.theme.sep; radius: 4 }
    }

    NumberSetting { id: innerGap; objectName: "inner-gap"; label: "Inner gap (px)" }
    NumberSetting { id: outerGap; objectName: "outer-gap"; label: "Outer gap (px)" }
    NumberSetting { id: border; objectName: "border-width"; label: "Border width (px)" }
    NumberSetting { id: rounding; objectName: "corner-radius"; label: "Corner radius (px)" }

    Label { text: "Transparency"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
    NumberSetting { id: activeOpacity; objectName: "active-opacity"; label: "Active opacity (%)" }
    NumberSetting { id: inactiveOpacity; objectName: "inactive-opacity"; label: "Inactive opacity (%)" }
    NumberSetting { id: fullscreenOpacity; objectName: "fullscreen-opacity"; label: "Fullscreen opacity (%)" }
    Label { text: "Transparency class selection" }
    ComboBox { id: opacityMode; objectName: "opacity-mode"; enabled: root.loaded; Layout.fillWidth: true; model: ["All except listed classes", "Only listed classes"]; Accessible.name: "Transparency class selection"; popup.closePolicy: Popup.CloseOnPressOutside; onCurrentIndexChanged: root.changed() }
    ClassInput { id: opacityClasses; objectName: "opacity-classes"; Accessible.name: "Transparency classes" }

    Label { text: "Window blur"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
    CheckBox { id: blur; objectName: "blur-enabled"; enabled: root.loaded; text: "Enable window blur"; Accessible.name: text; onCheckedChanged: root.changed() }
    Label { text: "Blur class selection"; enabled: blur.checked }
    ComboBox { id: blurMode; objectName: "blur-mode"; Layout.fillWidth: true; enabled: root.loaded && blur.checked; model: ["All except listed classes", "Only listed classes"]; Accessible.name: "Blur class selection"; popup.closePolicy: Popup.CloseOnPressOutside; onCurrentIndexChanged: root.changed() }
    ClassInput { id: blurClasses; objectName: "blur-classes"; enabled: root.loaded && blur.checked; Accessible.name: "Blur classes" }

    Label {
        text: "Classes are case-sensitive; * matches any characters. Existing rules may conflict. Window blur requires global Hyprland blur."
        color: root.theme.sumi
    }
    Label { visible: root.message !== ""; text: root.message; color: root.failed ? root.theme.seal : root.theme.sumiHi; Accessible.role: Accessible.StaticText; Accessible.name: text }
}