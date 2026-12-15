import QtQuick

Item {
    id: root

    property bool active: false
    property var photos: []
    property int index: 0
    property int rotationInterval: 30000
    readonly property string currentPhoto: photos.length > 0 ? photos[index % photos.length] : ""

    function advance() {
        if (photos.length > 1)
            index = (index + 1) % photos.length
    }

    Timer {
        interval: root.rotationInterval
        running: root.active && root.photos.length > 1
        repeat: true
        onTriggered: root.advance()
    }
}