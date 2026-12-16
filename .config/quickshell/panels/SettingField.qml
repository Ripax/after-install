import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: fieldControl

    required property var theme
    property string label
    property string setting
    property string hint
    Layout.fillWidth: true

    Text {
        text: fieldControl.label
        color: fieldControl.theme.sumiHi
        font.family: fieldControl.theme.mono
        font.pixelSize: 11
        font.weight: Font.DemiBold
        Layout.topMargin: 12
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
    TextField {
        Layout.fillWidth: true
        text: fieldControl.theme[fieldControl.setting]
        placeholderText: fieldControl.hint
        color: fieldControl.theme.ink
        placeholderTextColor: fieldControl.theme.sumi
        font.family: fieldControl.theme.mono
        font.pixelSize: 11
        selectByMouse: true
        Accessible.name: fieldControl.label
        onEditingFinished: fieldControl.theme[fieldControl.setting] = text.trim()
    }
}