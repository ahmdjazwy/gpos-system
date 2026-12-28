# -*- coding: utf-8 -*-
"""إعدادات اللغة (العربية حالياً، الإنجليزية في المرحلة الثانية)."""
from core.localization import set_language

AVAILABLE = {"ar": "العربية", "en": "English"}


def set_lang(code: str) -> None:
    if code in AVAILABLE:
        set_language(code)
