#!/usr/bin/env python3

import itertools
import json
import os
import sys
from pathlib import Path


MAX_ENTRIES = 2048
MAX_PHOTOS = 200
EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}


def scan(directory):
    photos = []
    try:
        with os.scandir(directory) as entries:
            for entry in itertools.islice(entries, MAX_ENTRIES):
                try:
                    if entry.is_file(follow_symlinks=False) and Path(entry.name).suffix.lower() in EXTENSIONS:
                        photos.append(Path(entry.path).absolute().as_uri())
                        if len(photos) == MAX_PHOTOS:
                            break
                except OSError:
                    continue
    except OSError:
        return []
    return sorted(photos)


if __name__ == "__main__":
    json.dump(scan(sys.argv[1]), sys.stdout)