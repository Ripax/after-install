import QtQuick
import "../modules"

Grid {
    id: grid
    property var cells: []
    property int selectedDay: 0
    property bool interactive: false
    property color ink: "white"
    property color muted: "#a5aaa8"
    property color accent: "#c4746e"
    property color todayText: "white"
    property string fontFamily: ""
    signal daySelected(int day)

    columns: 7
    rowSpacing: 2
    columnSpacing: 0

    Repeater {
        model: grid.cells
        delegate: Item {
            required property var modelData
            required property int index
            width: grid.width / 7
            height: 28
            readonly property bool isCurrentMonth: modelData.day !== 0
            readonly property bool isToday: modelData.today

            Rectangle {
                anchors.centerIn: parent
                width: 24; height: 24; radius: 12
                color: grid.accent
                visible: isToday
            }
            Rectangle {
                anchors.centerIn: parent
                width: 24; height: 24; radius: 12
                border.color: grid.accent; border.width: 1
                color: "transparent"
                visible: isCurrentMonth && grid.selectedDay === modelData.day && !isToday
            }
            UiText {
                anchors.centerIn: parent
                text: modelData.day === 0 ? "" : modelData.day
                color: isToday ? grid.todayText : !isCurrentMonth ? grid.muted : index % 7 >= 5 ? grid.accent : grid.ink
                opacity: isCurrentMonth ? 1.0 : 0.35
                font.family: grid.fontFamily
                font.pixelSize: 12
                font.weight: isToday ? Font.Medium : Font.Light
            }
            MouseArea {
                anchors.fill: parent
                enabled: grid.interactive && isCurrentMonth
                hoverEnabled: enabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: grid.daySelected(modelData.day)
            }
        }
    }
}