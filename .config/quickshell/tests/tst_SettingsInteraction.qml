import QtQuick
import QtQuick.Controls
import QtTest

TestCase {
    id: testCase
    name: "SettingsInteraction"
    when: windowShown
    visible: true
    width: 400
    height: 300

    property bool panelOpen: true
    property int underlyingClicks: 0

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: testCase.underlyingClicks++
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        visible: testCase.panelOpen
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    }

    Rectangle {
        id: surface
        anchors.centerIn: parent
        width: 250
        height: 200
        visible: testCase.panelOpen
        focus: true

        Shortcut {
            sequence: "Escape"
            onActivated: testCase.panelOpen = false
        }

        Button {
            id: closeButton
            anchors.right: parent.right
            text: "Close"
            z: 2
            onClicked: testCase.panelOpen = false
        }

        ScrollView {
            id: scrollView
            anchors.fill: parent
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical.policy: ScrollBar.AlwaysOff
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            Column {
                width: parent.width
                TextField { id: textField; width: parent.width }
                TextArea { id: textArea; width: parent.width }
                SpinBox { id: spinBox; editable: true }
                ComboBox { id: comboBox; model: ["First", "Second"]; popup.closePolicy: Popup.CloseOnPressOutside }
                Item { width: 1; height: 700 }
            }
        }
    }

    function init() {
        panelOpen = true
        underlyingClicks = 0
        scrollView.contentItem.contentY = 0
        surface.forceActiveFocus()
        wait(0)
    }

    function test_outside_click_is_consumed() {
        mouseClick(backdrop, 10, 10)
        mouseClick(backdrop, 10, 10, Qt.RightButton)
        verify(panelOpen)
        compare(underlyingClicks, 0)
    }

    function test_close_button() {
        mouseClick(closeButton)
        verify(!panelOpen)
    }

    function test_escape_from_inputs_data() {
        return [
            {tag: "surface", item: surface},
            {tag: "text field", item: textField},
            {tag: "text area", item: textArea},
            {tag: "editable spin box", item: spinBox.contentItem},
            {tag: "combo box", item: comboBox}
        ]
    }

    function test_escape_from_inputs(data) {
        data.item.forceActiveFocus()
        verify(data.item.activeFocus)
        keyClick(Qt.Key_Escape)
        verify(!panelOpen)
    }

    function test_escape_from_open_combo_box() {
        comboBox.forceActiveFocus()
        comboBox.popup.open()
        tryVerify(function() { return comboBox.popup.opened })
        keyClick(Qt.Key_Escape)
        verify(!panelOpen)
    }

    function test_hidden_scrollbars_still_scroll() {
        compare(scrollView.ScrollBar.vertical.policy, ScrollBar.AlwaysOff)
        compare(scrollView.ScrollBar.horizontal.policy, ScrollBar.AlwaysOff)
        verify(scrollView.contentItem.contentHeight > scrollView.height)
        mouseWheel(scrollView, 200, 150, 0, -120)
        tryVerify(function() { return scrollView.contentItem.contentY > 0 })
    }
}