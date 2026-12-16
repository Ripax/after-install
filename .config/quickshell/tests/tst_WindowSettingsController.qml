import QtQuick
import QtTest
import "../panels" as Panels

TestCase {
    name: "WindowSettingsController"

    Component { id: controllerComponent; Panels.WindowSettingsController { debounceInterval: 30 } }
    SignalSpy { id: saveSpy; signalName: "saveRequested" }
    property var controller

    function value(gap, classes) {
        return {gaps_in: gap, opacity_classes: classes || [], blur_classes: []}
    }

    function init() {
        controller = controllerComponent.createObject(this)
        saveSpy.target = controller
        saveSpy.clear()
    }

    function cleanup() { controller.destroy() }

    function test_initial_load_does_not_save() {
        controller.update(value(9))
        controller.initialize(value(7))
        wait(60)
        compare(saveSpy.count, 0)
        compare(controller.draft.gaps_in, 7)
    }

    function test_debounce_and_latest_busy_update() {
        controller.initialize(value(7))
        controller.update(value(8))
        controller.update(value(9))
        wait(60)
        compare(saveSpy.count, 1)
        compare(saveSpy.signalArguments[0][0].gaps_in, 9)
        controller.update(value(10))
        controller.update(value(11))
        wait(60)
        compare(saveSpy.count, 1)
        controller.complete(value(9), "")
        compare(saveSpy.count, 2)
        compare(saveSpy.signalArguments[1][0].gaps_in, 11)
        controller.complete(value(11), "")
        compare(controller.draft.gaps_in, 11)
    }

    function test_invalid_edit_cancels_pending_and_preserves_error() {
        controller.initialize(value(7))
        controller.update(value(8))
        wait(60)
        controller.update(value(9, ["bad;class"]))
        controller.complete(value(8), "")
        wait(60)
        compare(saveSpy.count, 1)
        verify(controller.failed)
        verify(controller.message.indexOf("Transparency classes") >= 0)
        controller.update(value(9, ["org.example.*"]))
        wait(60)
        compare(saveSpy.count, 2)
        compare(saveSpy.signalArguments[1][0].opacity_classes[0], "org.example.*")
    }

    function test_failure_and_newer_pending_edit() {
        controller.initialize(value(7))
        controller.update(value(8))
        wait(60)
        controller.complete(value(8), "Settings saved but not applied")
        verify(controller.failed)
        compare(controller.message, "Settings saved but not applied")
        controller.update(value(9))
        wait(60)
        compare(saveSpy.count, 2)
        controller.update(value(10))
        wait(60)
        controller.complete(value(9), "older error")
        compare(saveSpy.count, 3)
        verify(!controller.failed)
        compare(saveSpy.signalArguments[2][0].gaps_in, 10)
    }

    function test_reverting_after_partial_failure_saves_again() {
        controller.initialize(value(7))
        controller.update(value(8))
        wait(60)
        controller.complete(value(8), "Settings saved but not applied")
        controller.update(value(7))
        wait(60)
        compare(saveSpy.count, 2)
        compare(saveSpy.signalArguments[1][0].gaps_in, 7)
    }

    function test_reverting_while_save_in_flight_is_not_dropped() {
        controller.initialize(value(7))
        controller.update(value(8))
        wait(60)
        controller.update(value(7))
        wait(60)
        controller.complete(value(8), "")
        compare(saveSpy.count, 2)
        compare(saveSpy.signalArguments[1][0].gaps_in, 7)
    }
}