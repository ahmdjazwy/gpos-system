# -*- coding: utf-8 -*-
"""حضور الموظفين: تسجيل دخول وخروج يومي لكل مستخدم، وتقرير شهري.

سطر واحد لكل موظف في اليوم (UNIQUE user_id + work_date). الحضور لا يمس الحسابات.
"""
from datetime import date, datetime, timedelta
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


def _today() -> str:
    return date.today().isoformat()


def _now() -> str:
    return datetime.now().strftime("%H:%M")


def check_in(actor: Dict, user_id: int = None, note: str = "") -> str:
    """يسجل حضور الموظف (افتراضي: المستخدم الحالي). يرجع وقت الحضور."""
    uid = int(user_id or actor["id"])
    with transaction() as tx:
        row = tx.execute("SELECT id, check_in FROM attendance WHERE user_id = ? AND work_date = ?",
                         (uid, _today())).fetchone()
        if row is not None and row["check_in"]:
            raise ValidationError(f"الحضور مسجل اليوم الساعة {row['check_in']}")
        if row is None:
            tx.execute("INSERT INTO attendance(user_id, work_date, check_in, note) VALUES (?, ?, ?, ?)",
                       (uid, _today(), _now(), (note or "").strip()[:80]))
        else:
            tx.execute("UPDATE attendance SET check_in = ?, note = ? WHERE id = ?",
                       (_now(), (note or "").strip()[:80], row["id"]))
        log_action_tx(tx, actor["id"], "attendance_in", f"حضور الموظف رقم {uid}")
    return _now()


def check_out(actor: Dict, user_id: int = None) -> str:
    """يسجل انصراف الموظف. لازم يكون مسجل حضور أول."""
    uid = int(user_id or actor["id"])
    with transaction() as tx:
        row = tx.execute("SELECT id, check_in, check_out FROM attendance WHERE user_id = ? AND work_date = ?",
                         (uid, _today())).fetchone()
        if row is None or not row["check_in"]:
            raise ValidationError("ما فيه حضور مسجل اليوم لهذا الموظف")
        if row["check_out"]:
            raise ValidationError(f"الانصراف مسجل من قبل الساعة {row['check_out']}")
        tx.execute("UPDATE attendance SET check_out = ? WHERE id = ?", (_now(), row["id"]))
        log_action_tx(tx, actor["id"], "attendance_out", f"انصراف الموظف رقم {uid}")
    return _now()


def today_rows() -> List[Dict]:
    """حالة كل الموظفين النشطين اليوم: حاضر / منصرف / غائب + عدد الساعات."""
    rows = get_connection().execute(
        "SELECT u.id AS user_id, u.full_name, u.username, a.check_in, a.check_out, a.note"
        " FROM users u LEFT JOIN attendance a ON a.user_id = u.id AND a.work_date = ?"
        " WHERE u.is_active = 1 ORDER BY u.full_name", (_today(),)).fetchall()
    out = []
    for r in rows:
        d = dict(r)
        if d["check_in"] and d["check_out"]:
            d["state"] = "منصرف"
            d["hours"] = _hours(d["check_in"], d["check_out"])
        elif d["check_in"]:
            d["state"] = "حاضر"
            d["hours"] = _hours(d["check_in"], _now())
        else:
            d["state"] = "غائب"
            d["hours"] = 0.0
        d["check_in"] = d["check_in"] or "—"
        d["check_out"] = d["check_out"] or "—"
        out.append(d)
    return out


def _hours(start: str, end: str) -> float:
    try:
        h1, m1 = (int(x) for x in start.split(":"))
        h2, m2 = (int(x) for x in end.split(":"))
    except (ValueError, AttributeError):
        return 0.0
    minutes = (h2 * 60 + m2) - (h1 * 60 + m1)
    if minutes < 0:
        minutes += 24 * 60
    return round(minutes / 60.0, 2)


def month_rows(days: int = 30) -> List[Dict]:
    """سجل الحضور لآخر عدد أيام، الأحدث أولاً."""
    since = (date.today() - timedelta(days=max(1, int(days)))).isoformat()
    rows = get_connection().execute(
        "SELECT a.work_date, u.full_name, a.check_in, a.check_out, a.note"
        " FROM attendance a JOIN users u ON u.id = a.user_id"
        " WHERE a.work_date >= ? ORDER BY a.work_date DESC, u.full_name", (since,)).fetchall()
    out = []
    for r in rows:
        d = dict(r)
        d["hours"] = _hours(d["check_in"], d["check_out"]) if d["check_out"] else 0.0
        out.append(d)
    return out


def summary(days: int = 30) -> List[Dict]:
    """مجموع أيام وساعات كل موظف خلال الفترة."""
    since = (date.today() - timedelta(days=max(1, int(days)))).isoformat()
    agg: Dict[str, Dict] = {}
    for r in get_connection().execute(
            "SELECT u.full_name, a.check_in, a.check_out FROM attendance a"
            " JOIN users u ON u.id = a.user_id WHERE a.work_date >= ?", (since,)).fetchall():
        item = agg.setdefault(r["full_name"], {"name": r["full_name"], "days": 0, "hours": 0.0})
        item["days"] += 1
        if r["check_out"]:
            item["hours"] = round(item["hours"] + _hours(r["check_in"], r["check_out"]), 2)
    return sorted(agg.values(), key=lambda x: -x["hours"])
