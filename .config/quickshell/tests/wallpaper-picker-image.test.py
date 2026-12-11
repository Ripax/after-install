import os
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")

from pathlib import Path
import shutil
import tempfile
import unittest

from PySide6.QtCore import QUrl
from PySide6.QtGui import QColor, QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine
from PySide6.QtQuick import QQuickWindow
from PySide6.QtTest import QTest


ROOT = Path(__file__).resolve().parents[1]
APPLICATION = QGuiApplication.instance() or QGuiApplication([])


def image_block(path):
    text = path.read_text(encoding="utf-8")
    start = text.index("Image {\n", text.index("id: thumbImage") - 80)
    depth = 0
    for index in range(start, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise ValueError("Unclosed picker image block")


class WallpaperPickerImageTest(unittest.TestCase):
    def test_missing_thumbnail_falls_back_and_generated_thumbnail_replaces_it(self):
        cases = [("ImageCarouselPanel.qml", "item"),
                 ("ImageCarouselHearthstone.qml", "card"),
                 ("ImageCarouselCarousel.qml", "slice")]
        with tempfile.TemporaryDirectory(prefix="qs #100% ") as temporary:
            directory = Path(temporary)
            original = directory / "wall #100% image.png"
            thumbnail = directory / "thumbnail.jpg"
            shutil.copyfile(ROOT / "assets/arch-header-linux.png", original)
            for variant in ("panels", "variants/V2/panels"):
                for filename, delegate_id in cases:
                    with self.subTest(variant=variant, picker=filename):
                        if thumbnail.exists():
                            thumbnail.unlink()
                        engine = QQmlEngine()
                        context = engine.rootContext()
                        context.setContextProperty("originalPath", str(original))
                        context.setContextProperty("thumbnailPath", str(thumbnail))
                        model_url = QUrl.fromLocalFile(str(ROOT / variant / "ImagePickerModel.js")).toString()
                        source = '''import QtQuick
import "MODEL_URL" as Model
Item {
    id: panel
    width: 100; height: 100
    property bool ready: true
    property int thumbEpoch: 0
    property string readyThumbUrl: Model.fileUrl(thumbnailPath)
    property int cardW: 232
    property int cardH: 330
    property int focusedW: 460
    property int focusedH: 259
    property int expandedW: 768
    property int expandedH: 432
    property int sliceW: 108
    property int sliceH: 390
    property int imageStatus: thumbImage.status
    property url imageSource: thumbImage.source
    property int imageWidth: thumbImage.sourceSize.width
    Item {
        id: DELEGATE_ID
        width: 100; height: 100
        property bool nearby: true
        property bool near: true
        property bool selected: true
        property string thumbPath: Model.fileUrl(thumbnailPath)
        property var entry: ({filePath: originalPath})
        property var imgData: ({filePath: originalPath})
        IMAGE_BLOCK
    }
}'''.replace("MODEL_URL", model_url).replace("DELEGATE_ID", delegate_id).replace("IMAGE_BLOCK", image_block(ROOT / variant / filename))
                        component = QQmlComponent(engine)
                        component.setData(source.encode(), QUrl())
                        instance = component.create()
                        self.assertIsNotNone(instance, component.errorString())
                        window = QQuickWindow()
                        window.setColor(QColor("transparent"))
                        window.resize(100, 100)
                        instance.setParentItem(window.contentItem())
                        window.show()
                        for attempt in range(100):
                            if instance.property("imageStatus") == 1:
                                break
                            QTest.qWait(20)
                        self.assertEqual(instance.property("imageStatus"), 1)
                        self.assertEqual(instance.property("imageSource").toLocalFile(), str(original))
                        self.assertGreater(instance.property("imageWidth"), 0)
                        QTest.qWait(50)
                        rendered = window.grabWindow()
                        self.assertFalse(rendered.isNull())
                        self.assertGreater(rendered.pixelColor(50, 50).alpha(), 0)
                        shutil.copyfile(original, thumbnail)
                        instance.setProperty("thumbEpoch", 1)
                        for attempt in range(100):
                            if instance.property("imageStatus") == 1 and instance.property("imageSource").toLocalFile() == str(thumbnail):
                                break
                            QTest.qWait(20)
                        self.assertEqual(instance.property("imageStatus"), 1)
                        self.assertEqual(instance.property("imageSource").toLocalFile(), str(thumbnail))
                        window.close()
                        instance.deleteLater()
                        APPLICATION.processEvents()


if __name__ == "__main__":
    unittest.main()