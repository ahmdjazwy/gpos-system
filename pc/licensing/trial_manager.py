# -*- coding: utf-8 -*-
"""النسخة التجريبية (14 يوم) مع كشف إرجاع ساعة الجهاز."""
import hashlib
import hmac
import os
from datetime import datetime, timedelta
from pathlib import Path

import config
from database.db_initializer import get_setting, set_setting

TRIAL_DAYS = 14
# سرّ بصمة التجربة يجي من البيئة، مو مكتوب في المستودع.
_SECRET = os.environ.get("GPOS_TRIAL_SECRET", "SET-VIA-ENV").encode()


def _sign(text: str) -> str:
    return hmac.new(_SECRET, text.encode(), hashlib.sha256).hexdigest()[:16]


def _marker() -> Path:
    return config.STORAGE_DIR / ".gpos_trial"


def _read_marker():
    try:
        start, last, sig = _marker().read_text(encoding="utf-8").strip().split("|")
        if hmac.compare_digest(sig, _sign(start + "|" + last)):
            return datetime.fromisoformat(start), datetime.fromisoformat(last)
    except Exception:
        pass
    return None


def _write_marker(start: datetime, last: datetime) -> None:
    s, l = start.isoformat(timespec="seconds"), last.isoformat(timespec="seconds")
    try:
        _marker().parent.mkdir(parents=True, exist_ok=True)
        _marker().write_text(f"{s}|{l}|{_sign(s + '|' + l)}", encoding="utf-8")
    except OSError:
        pass


def trial_status(now: datetime = None) -> dict:
    """{days_left, expired, tampered}. أبكر تاريخ بداية بين قاعدة البيانات والملف هو المعتمد."""
    now = now or datetime.now()
    starts, lasts = [], []
    db_start, db_last = get_setting("trial_start", ""), get_setting("trial_last", "")
    marker = _read_marker()
    tampered = False
    try:
        if db_start:
            starts.append(datetime.fromisoformat(db_start))
        if db_last:
            lasts.append(datetime.fromisoformat(db_last))
    except ValueError:
        tampered = True
    if marker:
        starts.append(marker[0])
        lasts.append(marker[1])
    elif _marker().exists():
        tampered = True
    start = min(starts) if starts else now
    last = max(lasts) if lasts else now
    if now < last - timedelta(hours=24):
        tampered = True  # الساعة رجعت للخلف
    new_last = max(now, last)
    set_setting("trial_start", start.isoformat(timespec="seconds"))
    set_setting("trial_last", new_last.isoformat(timespec="seconds"))
    _write_marker(start, new_last)
    end = start + timedelta(days=TRIAL_DAYS)
    days_left = max(0, (end - new_last).days + (1 if (end - new_last).seconds else 0))
    expired = tampered or new_last >= end
    return {"days_left": 0 if expired else days_left, "expired": expired, "tampered": tampered}
