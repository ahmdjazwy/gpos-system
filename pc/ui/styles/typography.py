# -*- coding: utf-8 -*-
"""الخطوط والأحجام مع اختيار تلقائي لخط يدعم العربية."""
import sys

# المرشحون بالترتيب: ويندوز أولاً Segoe UI، ثم خطوط عربية معروفة
if sys.platform.startswith("win"):
    _CANDIDATES = ["Segoe UI", "Noto Sans Arabic", "Tahoma", "Arial"]
else:
    _CANDIDATES = ["Noto Sans Arabic", "Noto Naskh Arabic", "Noto Kufi Arabic",
                   "Amiri", "Tahoma", "Arial", "DejaVu Sans"]

FAMILY = _CANDIDATES[0]


def resolve_fonts() -> str:
    """بعد إنشاء نافذة Tk: يختار أول خط عربي متوفر فعلاً على الجهاز."""
    global FAMILY
    try:
        import tkinter
        import tkinter.font as tkfont

        root = tkinter._default_root
        if root is not None:
            available = set(tkfont.families(root))
            for name in _CANDIDATES:
                if name in available:
                    FAMILY = name
                    break
    except Exception:
        pass
    _refresh_constants()
    return FAMILY


def font(size: int = 13, weight: str = "normal"):
    return (FAMILY, size, weight)


def mono(size: int = 12):
    """خط عرض ثابت للفاتورة: Courier New فيه عربية على ويندوز."""
    if sys.platform.startswith("win"):
        return ("Courier New", size)
    return (FAMILY, size)


TITLE = None
HEADING = None
BODY = None
SMALL = None
BIG_NUMBER = None


def _refresh_constants() -> None:
    global TITLE, HEADING, BODY, SMALL, BIG_NUMBER
    TITLE = font(20, "bold")
    HEADING = font(15, "bold")
    BODY = font(13)
    SMALL = font(11)
    BIG_NUMBER = font(22, "bold")


_refresh_constants()
