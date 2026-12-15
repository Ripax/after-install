import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root

    property int mode: 0
    property string photoUrl: ""
    property string wallpaperUrl: ""
    property string fallbackUrl: ""
    property var dataService
    signal modeRequested(int mode)

    color: "black"
    clip: true

    Image {
        id: photo
        objectName: "photoImage"
        property int fallbackStage: 0
        readonly property string primaryUrl: root.photoUrl || root.wallpaperUrl
        anchors.fill: parent
        source: root.mode === 0 ? (fallbackStage === 0 ? primaryUrl : fallbackStage === 1 ? root.wallpaperUrl : root.fallbackUrl) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: root.width
        sourceSize.height: root.height
        onPrimaryUrlChanged: fallbackStage = 0
        onStatusChanged: {
            if (status === Image.Error && fallbackStage < 2)
                fallbackStage = fallbackStage === 0 && primaryUrl !== root.wallpaperUrl && root.wallpaperUrl ? 1 : 2
        }
        Connections {
            target: root
            function onWallpaperUrlChanged() { photo.fallbackStage = 0 }
        }
    }

    Flickable {
        id: dashboard
        anchors.fill: parent
        anchors.bottomMargin: 70
        visible: root.mode === 1
        clip: true
        contentWidth: width
        contentHeight: dashboardContent.height + 64
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
            id: dashboardContent
            width: Math.max(0, Math.min(900, dashboard.width - 48))
            anchors.horizontalCenter: parent.horizontalCenter
            y: 32
            spacing: 20

            Text {
                text: "Market & news"
                color: "#ffffff"
                font.pixelSize: 28
                font.weight: Font.Medium
            }

            Text {
                width: parent.width
                text: "Indicative quotes, not trading prices"
                color: "#a5aaa8"
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }

            Repeater {
                model: [
                    { key: "stock", title: "S&P 500", unit: "index points", source: "Yahoo Finance (^GSPC)", age: 1800000, precision: 2 },
                    { key: "gold", title: "Gold", unit: "USD / troy oz", source: "Gold API", age: 1800000, precision: 2 },
                    { key: "usd", title: "EUR / USD", unit: "USD / EUR", source: "ExchangeRate-API", age: 172800000, precision: 4 }
                ]

                delegate: Rectangle {
                    required property var modelData
                    readonly property var quote: root.dataService.snapshots[modelData.key]
                    objectName: "quote-" + modelData.key
                    width: dashboardContent.width
                    height: quoteColumn.implicitHeight + 24
                    color: "#1c201f"
                    radius: 6

                    Column {
                        id: quoteColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 5

                        Text {
                            objectName: "quoteTitle"
                            width: parent.width
                            text: modelData.title + "  /  " + modelData.unit
                            color: "#c5c9c5"
                            font.pixelSize: 14
                            elide: Text.ElideRight
                        }
                        Text {
                            objectName: "quoteValue"
                            width: parent.width
                            text: quote ? Number(quote.value).toLocaleString(Qt.locale(), "f", modelData.precision) : "--"
                            color: "white"
                            font.pixelSize: 24
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        Text {
                            objectName: "quoteStatus"
                            width: parent.width
                            text: root.dataService.status(modelData.key, modelData.age) + "  |  " + modelData.source
                                + (quote ? "  |  " + root.dataService.timeText(quote.asOf) : "")
                            color: "#a5aaa8"
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }

            Rectangle { width: parent.width; height: 1; color: "#414745" }

            Text {
                text: "Top stories"
                color: "white"
                font.pixelSize: 22
                font.weight: Font.Medium
            }

            Text {
                width: parent.width
                readonly property var feed: root.dataService.snapshots.news
                text: root.dataService.status("news", 1800000) + "  |  BBC News RSS"
                    + (feed ? "  |  fetched " + root.dataService.timeText(feed.asOf) : "")
                color: "#a5aaa8"
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }

            Text {
                visible: !root.dataService.snapshots.news
                text: root.dataService.failures.news ? "News unavailable" : "Loading news..."
                color: "#c5c9c5"
                font.pixelSize: 15
            }

            Repeater {
                model: root.dataService.snapshots.news ? root.dataService.snapshots.news.stories : []
                delegate: Column {
                    required property var modelData
                    required property int index
                    width: dashboardContent.width
                    spacing: 4
                    Text {
                        width: parent.width
                        text: (index + 1) + ".  " + modelData.title
                        textFormat: Text.PlainText
                        color: "#f1f3f1"
                        font.pixelSize: 16
                        wrapMode: Text.Wrap
                    }
                    Text {
                        width: parent.width
                        text: "Published " + root.dataService.timeText(modelData.published)
                        color: "#a5aaa8"
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    Item {
        id: controls
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 70

        HoverHandler { id: controlHover }

        Row {
            anchors.centerIn: parent
            spacing: 4
            opacity: root.mode !== 2 || controlHover.hovered ? 1 : 0

            Repeater {
                model: ["1  Photo", "2  Widgets", "3  Black"]
                delegate: Rectangle {
                    required property int index
                    required property string modelData
                    width: Math.min(100, Math.max(0, (root.width - 32) / 3))
                    height: 38
                    radius: 5
                    color: root.mode === index ? "#596b60" : "#252b28"
                    border.color: "#69756c"
                    Text {
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 8)
                        text: modelData
                        color: "white"
                        font.pixelSize: 12
                        minimumPixelSize: 6
                        fontSizeMode: Text.Fit
                        horizontalAlignment: Text.AlignHCenter
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.modeRequested(index)
                    }
                }
            }
        }
    }
}