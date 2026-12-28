# -*- coding: utf-8 -*-
"""فحص التحديثات: يقرأ ملف JSON صغير من رابط تحدده (إعداد update_url) ويقارن الإصدار.

شكل الملف:  {"version": "1.1.0", "url": "https://.../G-POS-Pro-Setup.exe", "notes": "..."}
لا ينزّل ولا يشغّل شيئاً تلقائياً: يعرض للمدير الرابط ليحمّله بنفسه (أمان).
"""
import json
import urllib.request
from typing import Dict, Tuple

import config
from database.db_initializer import get_setting


def parse_version(text: str) -> Tuple[int, ...]:
    parts = []
    for chunk in str(text).strip().lstrip("vV").split("."):
        digits = "".join(c for c in chunk if c.isdigit())
        parts.append(int(digits) if digits else 0)
    return tuple(parts) or (0,)


def is_newer(remote: str, local: str = None) -> bool:
    a, b = parse_version(remote), parse_version(local or config.APP_VERSION)
    n = max(len(a), len(b))
    return a + (0,) * (n - len(a)) > b + (0,) * (n - len(b))


def check_for_updates(url: str = None, timeout: float = 6.0) -> Dict:
    """يرجع {"status": "disabled"|"latest"|"available"|"error", ...}."""
    url = (url if url is not None else get_setting("update_url", "")).strip()
    if not url:
        return {"status": "disabled"}
    if not url.lower().startswith("https://"):
        return {"status": "error", "message": "رابط التحديث لازم يبدأ بـ https://"}
    try:
        with urllib.request.urlopen(url, timeout=timeout) as resp:  # noqa: S310
            info = json.loads(resp.read(65536).decode("utf-8"))
        remote = str(info["version"])
    except Exception as exc:  # noqa: BLE001
        return {"status": "error", "message": f"تعذر فحص التحديث: {exc}"}
    if is_newer(remote):
        link = str(info.get("url", ""))
        if not link.lower().startswith("https://"):
            link = ""
        return {"status": "available", "version": remote, "url": link,
                "notes": str(info.get("notes", ""))}
    return {"status": "latest", "version": config.APP_VERSION}
