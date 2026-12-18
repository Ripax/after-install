import os
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from pathlib import Path
import unittest

from PySide6.QtCore import Q_ARG, QMetaObject, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine


ROOT = Path(__file__).resolve().parents[1]
APPLICATION = QGuiApplication.instance() or QGuiApplication([])


def block(text, marker):
    start = text.index(marker)
    opening = text.index("{", start)
    depth = 1
    for index in range(opening + 1, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise ValueError("Unclosed QML block: " + marker)


class WallpaperPickerApplyTest(unittest.TestCase):
    def test_all_styles_wait_for_success_and_show_failure(self):
        for directory in ("panels",):
            for name in ("ImageCarouselPanel.qml", "ImageCarouselHearthstone.qml", "ImageCarouselCarousel.qml"):
                with self.subTest(directory=directory, picker=name):
                    text = (ROOT / directory / name).read_text(encoding="utf-8")
                    process = text[text.index("id: applyBgProc"):]
                    handler = block(process, "onExited: function(code)").replace("onExited: function(code)", "function bgExited(code)", 1)
                    selection = block(text, "function applySelected()").replace("Quickshell.env", "quickshell.env")
                    source = '''import QtQuick
Item {
    id: panel
    property bool imagesLoaded: true
    property bool active: true
    property bool isThemeMode: false
    property string themeApplyError: ""
    property var imageArray: [{filePath: "/tmp/wall ' #100%.png"}]
    property var filtered: imageArray
    property int selectedIndex: 0
    property int selFilt: 0
    property alias pickerVisible: root.imagePickerVisible
    property alias bgRunning: applyBgProc.running
    property alias bgCommand: applyBgProc.command
    property alias errorText: applyBgError.text
    property alias appliedPayload: root.appliedPayload
    QtObject { id: root; property bool imagePickerVisible: true; property string appliedPayload: ""; function ipcApplyTheme(payload) { appliedPayload = payload } }
    QtObject { id: quickshell; function env(name) { return "/home/test" } }
    QtObject { id: applyBgProc; property bool running: false; property var command: [] }
    QtObject { id: applyThemeProc; property bool running: false; property var command: [] }
    QtObject { id: applyBgError; property string text: "" }
    QtObject { id: applyBgOutput; property string text: "generated-palette" }
    SELECTION
    HANDLER
}'''.replace("SELECTION", selection).replace("HANDLER", handler)
                    engine = QQmlEngine()
                    component = QQmlComponent(engine)
                    component.setData(source.encode(), QUrl())
                    instance = component.create()
                    self.assertIsNotNone(instance, component.errorString())
                    self.assertFalse(instance.property("bgRunning"))
                    self.assertTrue(instance.property("pickerVisible"))
                    QMetaObject.invokeMethod(instance, "applySelected")
                    self.assertTrue(instance.property("bgRunning"))
                    self.assertTrue(instance.property("pickerVisible"))
                    command = instance.property("bgCommand").toVariant()
                    self.assertEqual(command[-2:], ["apply-wallpaper", "/tmp/wall ' #100%.png"])
                    instance.setProperty("errorText", "daemon unavailable")
                    instance.setProperty("bgRunning", False)
                    QMetaObject.invokeMethod(instance, "bgExited", Q_ARG("QVariant", 1))
                    self.assertTrue(instance.property("pickerVisible"))
                    self.assertEqual(instance.property("themeApplyError"), "daemon unavailable")
                    self.assertEqual(instance.property("appliedPayload"), "")
                    QMetaObject.invokeMethod(instance, "applySelected")
                    self.assertEqual(instance.property("themeApplyError"), "")
                    QMetaObject.invokeMethod(instance, "bgExited", Q_ARG("QVariant", 0))
                    self.assertFalse(instance.property("pickerVisible"))
                    self.assertEqual(instance.property("appliedPayload"), "generated-palette")


if __name__ == "__main__":
    unittest.main()