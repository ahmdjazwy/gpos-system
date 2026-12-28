# -*- coding: utf-8 -*-
"""إعدادات عامة لمشروع G-POS Pro."""
import os
import sys
from pathlib import Path

APP_NAME = "G-POS Pro"
APP_VERSION = "1.5.2"
# نسخة البيع للعميل: بدون منيو الكافي (اضبط RELEASE=True أو GPOS_RELEASE=1 عند البناء).
RELEASE = False or os.environ.get("GPOS_RELEASE", "0") == "1"
# أقصى خصم للموظف بدون موافقة المدير (% من الفاتورة)
STAFF_MAX_DISCOUNT_PCT = 10
APP_STAGE = "الإصدار 1.0"
CURRENCY = "د.ل"

# جذر المشروع: يعمل مع التشغيل من المصدر ومع نسخة PyInstaller
if getattr(sys, "frozen", False):
    BASE_DIR = Path(sys.executable).resolve().parent
    RESOURCE_DIR = Path(sys._MEIPASS)  # type: ignore[attr-defined]
else:
    BASE_DIR = Path(__file__).resolve().parent
    RESOURCE_DIR = BASE_DIR

DB_PATH = BASE_DIR / "database" / "gpos.db"
LOCALES_DIR = RESOURCE_DIR / "locales"
ASSETS_DIR = RESOURCE_DIR / "assets"
LOGO_PNG = ASSETS_DIR / "logo" / "gpos_logo.png"
LOGO_PNG_SMALL = ASSETS_DIR / "logo" / "gpos_logo_small.png"
ICON_ICO = ASSETS_DIR / "logo" / "gpos_icon.ico"
STORAGE_DIR = BASE_DIR / "storage"
BACKUPS_DIR = STORAGE_DIR / "backups"
INVOICES_DIR = STORAGE_DIR / "invoices"
LOGS_DIR = STORAGE_DIR / "logs"

DEFAULT_LOW_STOCK = 5

# مستخدم افتراضي عند أول تشغيل (غيّر كلمة المرور فوراً من الإعدادات)
DEFAULT_ADMIN_USERNAME = "admin"
DEFAULT_ADMIN_PASSWORD = "admin123"


def fmt_money(value) -> str:
    """تنسيق المبالغ بالدينار الليبي بثلاث خانات عشرية. القيمة بالملّيم (عدد صحيح)."""
    from core.money import fmt_plain
    return f"{fmt_plain(value)} {CURRENCY}"


def ensure_dirs() -> None:
    for d in (DB_PATH.parent, STORAGE_DIR, BACKUPS_DIR, INVOICES_DIR, LOGS_DIR):
        d.mkdir(parents=True, exist_ok=True)


os.environ.setdefault("GPOS_LANG", "ar")
