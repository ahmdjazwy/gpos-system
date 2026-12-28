# -*- coding: utf-8 -*-
"""إعدادات المثبّت الاحترافي (PyInstaller + Inno Setup)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import config  # noqa: E402

APP_NAME = config.APP_NAME
APP_VERSION = config.APP_VERSION
PUBLISHER = "G-POS"
EXE_NAME = "G-POS-Pro"
OUTPUT_NAME = "G-POS-Pro-Setup"
ROOT = Path(__file__).resolve().parent.parent
HIDDEN_IMPORTS = ["openpyxl", "reportlab", "arabic_reshaper", "bidi", "bidi.algorithm",
                  "cryptography", "PIL._tkinter_finder"]
COLLECT_ALL = ["customtkinter", "reportlab", "arabic_reshaper"]
DATA_DIRS = ["locales", "assets"]
