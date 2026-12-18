import QtQuick
import QtTest
import "../panels" as Panels

TestCase {
    name: "WindowSettings"
    when: windowShown
    visible: true
    width: 600
    height: 900

    QtObject {
        id: testTheme
        property color ink: "white"
        property color sumi: "gray"
        property color sumiHi: "white"
        property color fillIdle: "black"
        property color sep: "gray"
        property color seal: "red"
        property string mono: "monospace"
    }
    Panels.WindowSettings { id: settings; width: 500; theme: testTheme }
    SignalSpy { id: editSpy; target: settings; signalName: "edited" }
    SignalSpy { id: pickerSpy; target: settings; signalName: "pickRequested" }
    Panels.WindowSettingsController { id: autoController; debounceInterval: 30 }
    SignalSpy { id: saveSpy; target: autoController; signalName: "saveRequested" }
    Loader {
        id: autoLoader
        active: false
        width: 500
        sourceComponent: Panels.WindowSettings {
            theme: testTheme
            settingsData: autoController.draft
            message: autoController.message
            failed: autoController.failed
            onEdited: function(value) { autoController.update(value) }
        }
    }

    function init() {
        settings.width = 500
        settings.populate({gaps_in: 7, gaps_out: 20, border_size: 2, rounding: 10,
            active_opacity: 0.96, inactive_opacity: 0.94, fullscreen_opacity: 0.96,
            blur: false, blur_size: 3, blur_passes: 1, opacity_mode: "only", blur_mode: "exclude",
            opacity_classes: ["firefox", "org.example.*"], blur_classes: []})
        wait(0)
        editSpy.clear()
        pickerSpy.clear()
        settings.pickerTarget = ""
        settings.pickerWindows = []
        settings.pickerMessage = ""
    }

    function test_picker_adds_to_the_selected_rule_without_duplicates() {
        mouseClick(findChild(settings, "opacity-pick"))
        compare(pickerSpy.count, 1)
        compare(pickerSpy.signalArguments[0][0], "opacity")
        settings.showPickerWindows([{class: "kitty", title: "Terminal"}], "")
        compare(settings.pickerWindows[0].label, "Terminal (kitty)")
        const picker = findChild(settings, "opacity-picker")
        wait(0)
        verify(picker.popup.visible)
        picker.forceActiveFocus()
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].opacity_classes.join("|"), "firefox|org.example.*|kitty")
        compare(editSpy.signalArguments[0][0].opacity_mode, "only")
        settings.addPickedClass("opacity", "kitty")
        compare(editSpy.count, 1)
        verify(settings.pickerMessage.indexOf("already listed") !== -1)
        findChild(settings, "blur-enabled").checked = true
        editSpy.clear()
        settings.requestPicker("blur")
        settings.showPickerWindows([{class: "vlc", title: "Video"}], "")
        const blurPicker = findChild(settings, "blur-picker")
        wait(0)
        verify(blurPicker.popup.visible)
        blurPicker.forceActiveFocus()
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].blur_classes.join("|"), "vlc")
        compare(editSpy.signalArguments[0][0].blur_mode, "exclude")
        compare(editSpy.signalArguments[0][0].opacity_classes.join("|"), "firefox|org.example.*|kitty")
    }

    function test_picker_errors_and_disabled_blur() {
        verify(!findChild(settings, "blur-pick").enabled)
        settings.requestPicker("opacity")
        settings.showPickerWindows([], "Hyprland unavailable")
        compare(settings.pickerMessage, "Hyprland unavailable")
        compare(settings.pickerTarget, "")
        settings.requestPicker("opacity")
        settings.showPickerWindows([], "")
        compare(settings.pickerMessage, "No selectable windows found.")
        compare(editSpy.count, 0)
    }

    function test_population_and_independent_modes() {
        compare(findChild(settings, "inner-gap").value, 7)
        compare(findChild(settings, "opacity-mode").currentIndex, 1)
        compare(findChild(settings, "blur-mode").currentIndex, 0)
        verify(!findChild(settings, "blur-mode").enabled)
        compare(findChild(settings, "opacity-classes").text, "firefox\norg.example.*")
        compare(settings.selectors(" firefox, org.example.*\nvlc ").join("|"), "firefox|org.example.*|vlc")
        compare(editSpy.count, 0)
        findChild(settings, "blur-enabled").checked = true
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].opacity_mode, "only")
        compare(editSpy.signalArguments[0][0].blur_mode, "exclude")
        compare(editSpy.signalArguments[0][0].blur, true)
    }

    function test_sliders_emit_integer_and_percent_values() {
        const names = ["inner-gap", "outer-gap", "border-width", "corner-radius",
                       "active-opacity", "inactive-opacity", "fullscreen-opacity"]
        const initial = [7, 20, 2, 10, 96, 94, 96]
        const expected = [8, 21, 3, 11, 97, 95, 97]
        for (let index = 0; index < names.length; index++) {
            const setting = findChild(settings, names[index])
            const slider = findChild(setting, "slider")
            compare(slider.from, 0)
            compare(slider.to, 100)
            compare(slider.stepSize, 1)
            compare(slider.value, initial[index])
            slider.forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(slider.value, expected[index])
            compare(findChild(setting, "value-label").text, String(expected[index]))
        }
        compare(editSpy.count, names.length)
        const value = editSpy.signalArguments[editSpy.count - 1][0]
        compare(value.gaps_in, 8)
        compare(value.gaps_out, 21)
        compare(value.border_size, 3)
        compare(value.rounding, 11)
        compare(value.active_opacity, 0.97)
        compare(value.inactive_opacity, 0.95)
        compare(value.fullscreen_opacity, 0.97)
    }

    function test_global_blur_size_slider() {
        const setting = findChild(settings, "blur-size")
        const slider = findChild(setting, "slider")
        compare(slider.from, 1)
        compare(slider.to, 20)
        compare(slider.value, 3)
        slider.forceActiveFocus()
        keyClick(Qt.Key_Right)
        compare(slider.value, 4)
        compare(findChild(setting, "value-label").text, "4")
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].blur_size, 4)
    }

    function test_global_blur_smoothness_slider() {
        const setting = findChild(settings, "blur-passes")
        const slider = findChild(setting, "slider")
        compare(slider.from, 1)
        compare(slider.to, 4)
        compare(slider.value, 1)
        slider.forceActiveFocus()
        keyClick(Qt.Key_Right)
        compare(slider.value, 2)
        compare(findChild(setting, "value-label").text, "2")
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].blur_passes, 2)
    }

    function test_slider_layout_at_narrow_width() {
        settings.width = 200
        wait(50)
        const names = ["inner-gap", "outer-gap", "border-width", "corner-radius",
                       "active-opacity", "inactive-opacity", "fullscreen-opacity", "blur-size", "blur-passes"]
        for (let index = 0; index < names.length; index++) {
            const setting = findChild(settings, names[index])
            const caption = findChild(setting, "caption")
            const valueLabel = findChild(setting, "value-label")
            const slider = findChild(setting, "slider")
            verify(setting.width <= settings.width)
            verify(caption.x + caption.width <= valueLabel.x)
            verify(valueLabel.x + valueLabel.width <= setting.width)
            verify(slider.width > 0 && slider.x + slider.width <= setting.width)
            verify(caption.height >= caption.contentHeight)
        }
    }

    function test_slider_pointer_and_bounds() {
        const slider = findChild(findChild(settings, "inner-gap"), "slider")
        mouseClick(slider, slider.width / 2, slider.height / 2)
        compare(slider.value, 50)
        mouseClick(slider, 0, slider.height / 2)
        compare(slider.value, 0)
        mouseClick(slider, slider.width - 1, slider.height / 2)
        compare(slider.value, 100)
        compare(editSpy.signalArguments[editSpy.count - 1][0].gaps_in, 100)
    }

    function test_class_edits_emit_and_population_does_not() {
        compare(editSpy.count, 0)
        const input = findChild(settings, "opacity-classes")
        input.text = "firefox, org.example.*"
        compare(editSpy.count, 1)
        compare(editSpy.signalArguments[0][0].opacity_classes.join("|"), "firefox|org.example.*")
        settings.populate({gaps_in: 7, gaps_out: 20, border_size: 2, rounding: 10,
            active_opacity: 0.96, inactive_opacity: 0.94, fullscreen_opacity: 0.96,
            blur: false, blur_size: 3, blur_passes: 1, opacity_mode: "only", blur_mode: "exclude",
            opacity_classes: ["firefox"], blur_classes: []})
        compare(editSpy.count, 1)
    }

    function test_closed_page_preserves_pending_class_edit_and_error() {
        autoController.initialize({gaps_in: 7, gaps_out: 20, border_size: 2, rounding: 10,
            active_opacity: 0.96, inactive_opacity: 0.94, fullscreen_opacity: 0.96,
            blur: false, blur_size: 3, blur_passes: 1, opacity_mode: "only", blur_mode: "exclude",
            opacity_classes: [], blur_classes: []})
        autoLoader.active = true
        compare(saveSpy.count, 0)
        const input = findChild(autoLoader.item, "opacity-classes")
        input.text = "org.example"
        input.text = "org.example.*"
        autoLoader.active = false
        wait(60)
        compare(saveSpy.count, 1)
        compare(saveSpy.signalArguments[0][0].opacity_classes[0], "org.example.*")
        autoController.complete(saveSpy.signalArguments[0][0], "Settings saved but not applied")
        autoLoader.active = true
        compare(findChild(autoLoader.item, "opacity-classes").text, "org.example.*")
        verify(autoLoader.item.failed)
        compare(autoLoader.item.message, "Settings saved but not applied")
        wait(60)
        compare(saveSpy.count, 1)
        autoLoader.active = false
    }
}