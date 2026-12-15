import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "lock_photos", Path(__file__).resolve().parents[1] / "services" / "lock-photos.py"
)
photos = importlib.util.module_from_spec(spec)
spec.loader.exec_module(photos)


class LockPhotosTest(unittest.TestCase):
    def test_scans_only_local_images_and_encodes_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "a photo.JPG").touch()
            (root / "b.png").touch()
            (root / "notes.txt").touch()
            (root / "nested").mkdir()
            (root / "nested" / "hidden.jpg").touch()
            (root / "linked.jpg").symlink_to(root / "b.png")
            self.assertEqual(photos.scan(root), [
                (root / "a photo.JPG").as_uri(), (root / "b.png").as_uri()
            ])

    def test_missing_and_bounded_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.assertEqual(photos.scan(root / "missing"), [])
            for index in range(10):
                (root / f"{index}.jpg").touch()
            with patch.object(photos, "MAX_PHOTOS", 3):
                self.assertEqual(len(photos.scan(root)), 3)
            with patch.object(photos, "MAX_ENTRIES", 2):
                self.assertEqual(len(photos.scan(root)), 2)


if __name__ == "__main__":
    unittest.main()