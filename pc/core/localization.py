# -*- coding: utf-8 -*-
"""خدمة الترجمة: تحميل النصوص من locales/ مع بديل عربي مدمج."""
import json
from typing import Dict

from config import LOCALES_DIR

_cache: Dict[str, Dict[str, str]] = {}
_current_lang = "ar"

# حد أدنى مدمج لو تعذر قراءة ملفات locales
_FALLBACK = {
    "app_title": "G-POS Pro",
    "login": "تسجيل الدخول",
    "username": "اسم المستخدم",
    "password": "كلمة المرور",
    "logout": "تسجيل الخروج",
}


def set_language(lang: str) -> None:
    global _current_lang
    _current_lang = lang if lang in ("ar", "en") else "ar"


def get_language() -> str:
    return _current_lang


def reload_locales() -> None:
    """يمسح الكاش بعد تعديل ملفات locales."""
    _cache.clear()


def _load(lang: str) -> Dict[str, str]:
    if lang not in _cache:
        path = LOCALES_DIR / f"{lang}.json"
        data: Dict[str, str] = dict(_FALLBACK)
        try:
            data.update(json.loads(path.read_text(encoding="utf-8")))
        except (OSError, ValueError):
            pass
        _cache[lang] = data
    return _cache[lang]


def tr(key: str) -> str:
    """ترجمة مفتاح نصي للغة الحالية."""
    return _load(_current_lang).get(key) or _load("ar").get(key, key)
