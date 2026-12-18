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
    property bool pickerBusy: false
    property string pickerTarget: ""
    property string pickerMessage: ""
    property var pickerWindows: []
    signal edited(var value)
    signal pickRequested(string target)
    onSettingsDataChanged: if (componentReady && settingsData && !loaded) populate(settingsData)
    Component.onCompleted: {
        componentReady = true
        if (settingsData && !loaded) populate(settingsData)
    }
    spacing: 10

    function selectors(text) {
        return text.split(/[\n,]+/).map(function(item) { return item.trim() }).filter(function(item) { return item.length > 0 })
    }

    function requestPicker(target) {
        pickerTarget = target
        pickerMessage = ""
        pickerWindows = []
        pickRequested(target)
    }

    function showPickerWindows(windows, error) {
        if (!pickerTarget) return
        if (error || windows.length === 0) {
            pickerMessage = error || "No selectable windows found."
            pickerTarget = ""
            return
        }
        pickerWindows = windows.map(function(window) {
            return { label: window.title ? window.title + " (" + window.class + ")" : window.class,
                     windowClass: window.class }
        })
        const target = pickerTarget
        Qt.callLater(function() {
            if (root.pickerTarget === target)
                (target === "opacity" ? opacityPicker : blurPicker).popup.open()
        })
    }

    function addPickedClass(target, windowClass) {
        const input = target === "opacity" ? opacityClasses : blurClasses
        const entries = selectors(input.text)
        if (entries.indexOf(windowClass) === -1) {
            entries.push(windowClass)
            input.text = entries.join("\n")
            pickerMessage = ""
        } else {
            pickerMessage = "Class already listed: " + windowClass
        }
        pickerTarget = ""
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
        blurSize.value = value.blur_size
        blurPasses.value = value.blur_passes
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
            blur: blur.checked, blur_size: blurSize.value, blur_passes: blurPasses.value,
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
        property int minimum: 0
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
            from: numberSetting.minimum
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
    Button { objectName: "opacity-pick"; text: "Choose window"; enabled: root.loaded && !root.pickerBusy; Accessible.name: "Choose window for transparency"; onClicked: root.requestPicker("opacity") }
    ComboBox {
        id: opacityPicker
        objectName: "opacity-picker"
        Layout.fillWidth: true
        visible: root.pickerTarget === "opacity" && root.pickerWindows.length > 0
        model: visible ? root.pickerWindows : []
        textRole: "label"
        currentIndex: -1
        displayText: "Select a window"
        Accessible.name: "Select transparency window"
        popup.closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
        onActivated: function(index) { root.addPickedClass("opacity", root.pickerWindows[index].windowClass) }
    }

    Label { text: "Window blur"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
    CheckBox { id: blur; objectName: "blur-enabled"; enabled: root.loaded; text: "Enable window blur"; Accessible.name: text; onCheckedChanged: root.changed() }
    NumberSetting { id: blurSize; objectName: "blur-size"; label: "Global blur size"; minimum: 1; maximum: 20 }
    NumberSetting { id: blurPasses; objectName: "blur-passes"; label: "Global blur smoothness (passes)"; minimum: 1; maximum: 4 }
    Label { text: "Blur class selection"; enabled: blur.checked }
    ComboBox { id: blurMode; objectName: "blur-mode"; Layout.fillWidth: true; enabled: root.loaded && blur.checked; model: ["All except listed classes", "Only listed classes"]; Accessible.name: "Blur class selection"; popup.closePolicy: Popup.CloseOnPressOutside; onCurrentIndexChanged: root.changed() }
    ClassInput { id: blurClasses; objectName: "blur-classes"; enabled: root.loaded && blur.checked; Accessible.name: "Blur classes" }
    Button { objectName: "blur-pick"; text: "Choose window"; enabled: root.loaded && blur.checked && !root.pickerBusy; Accessible.name: "Choose window for blur"; onClicked: root.requestPicker("blur") }
    ComboBox {
        id: blurPicker
        objectName: "blur-picker"
        Layout.fillWidth: true
        visible: root.pickerTarget === "blur" && root.pickerWindows.length > 0
        model: visible ? root.pickerWindows : []
        textRole: "label"
        currentIndex: -1
        displayText: "Select a window"
        Accessible.name: "Select blur window"
        popup.closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
        onActivated: function(index) { root.addPickedClass("blur", root.pickerWindows[index].windowClass) }
    }

    Label { visible: root.pickerMessage !== ""; text: root.pickerMessage; color: root.theme.seal; Accessible.role: Accessible.StaticText; Accessible.name: text }

    Label {
        text: "Blur size and smoothness affect all Hyprland blur, including layers. More passes use more GPU resources. Classes are case-sensitive; * matches any characters. Existing rules may conflict. Window blur requires global Hyprland blur."
        color: root.theme.sumi
    }
    Label { visible: root.message !== ""; text: root.message; color: root.failed ? root.theme.seal : root.theme.sumiHi; Accessible.role: Accessible.StaticText; Accessible.name: text }
}