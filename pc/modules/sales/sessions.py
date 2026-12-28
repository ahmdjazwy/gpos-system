# -*- coding: utf-8 -*-
"""جلسات الكاشير (الوردية): فتح برصيد افتتاحي، إغلاق بعدّ النقدية ومقارنتها بالمتوقع."""
from typing import Dict, List, Optional

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import get_setting, log_action_tx, now_str


def sessions_required() -> bool:
    return get_setting("sessions_required", "0") == "1"


def open_session(user: Dict, opening_float: int = 0) -> int:
    require((user or {}).get("role", ""), "sales")
    opening_float = max(0, int(opening_float or 0))
    with transaction() as tx:
        if tx.execute("SELECT 1 FROM cash_sessions WHERE user_id = ? AND status = 'open'",
                      (user["id"],)).fetchone():
            raise ValidationError("عندك جلسة مفتوحة، أقفلها أولاً")
        cur = tx.execute(
            "INSERT INTO cash_sessions(user_id, opened_at, opening_float) VALUES (?, ?, ?)",
            (user["id"], now_str(), opening_float))
        sid = int(cur.lastrowid)
        log_action_tx(tx, user["id"], "session_open", f"جلسة {sid} بافتتاحي {opening_float}")
    return sid


def current_session(user_id: int) -> Optional[Dict]:
    r = get_connection().execute(
        "SELECT * FROM cash_sessions WHERE user_id = ? AND status = 'open' ORDER BY id DESC LIMIT 1",
        (user_id,)).fetchone()
    return dict(r) if r else None


def session_totals(session_id: int) -> Dict:
    """مبيعات الجلسة مقسمة بطريقة الدفع (صافي الاسترجاعات النقدية)."""
    rows = get_connection().execute(
        "SELECT payment_method, COALESCE(SUM(total - refunded_total), 0) AS t"
        " FROM sales WHERE session_id = ? AND status != 'refunded' GROUP BY payment_method",
        (session_id,)).fetchall()
    totals = {r["payment_method"]: r["t"] for r in rows}
    refunds = get_connection().execute(
        "SELECT COALESCE(SUM(r.total), 0) AS t FROM refunds r"
        " JOIN sales s ON s.id = r.sale_id WHERE s.session_id = ?",
        (session_id,)).fetchone()["t"]
    # مرتجعات فواتير الآجل ما تحرك كاش: لا تحسبها ضمن المرتجعات النقدية
    credit_refunds = get_connection().execute(
        "SELECT COALESCE(SUM(r.total), 0) AS t FROM refunds r"
        " JOIN sales s ON s.id = r.sale_id WHERE s.session_id = ?"
        " AND r.payment_method = 'credit'",
        (session_id,)).fetchone()["t"]
    drows = get_connection().execute(
        "SELECT method, COALESCE(SUM(amount), 0) AS t FROM debt_payments"
        " WHERE session_id = ? GROUP BY method", (session_id,)).fetchall()
    debt = {r["method"]: r["t"] for r in drows}
    return {"payments": totals, "refunds": refunds - credit_refunds,
            "credit_refunds": credit_refunds, "debt": debt}


def close_session(user: Dict, closing_counted: int, note: str = "", denoms: Dict = None) -> Dict:
    require((user or {}).get("role", ""), "sales")
    closing_counted = max(0, int(closing_counted or 0))
    import json
    denoms_json = json.dumps(denoms or {}, ensure_ascii=False)
    with transaction() as tx:
        row = tx.execute(
            "SELECT * FROM cash_sessions WHERE user_id = ? AND status = 'open'",
            (user["id"],)).fetchone()
        if row is None:
            raise NotFound("لا توجد جلسة مفتوحة")
        sid = row["id"]
        totals = session_totals(sid)
        cash_sales = totals["payments"].get("cash", 0)
        debt_cash = totals["debt"].get("cash", 0)
        expected = row["opening_float"] + cash_sales + debt_cash
        tx.execute(
            "UPDATE cash_sessions SET status='closed', closed_at=?, closing_counted=?, expected=?, note=?, denoms=?"
            " WHERE id = ?",
            (now_str(), closing_counted, expected, (note or "").strip(), denoms_json, sid))
        log_action_tx(tx, user["id"], "session_close",
                      f"جلسة {sid}: متوقع {expected} معدود {closing_counted} فرق {closing_counted - expected}")
    return {"session_id": sid, "expected": expected, "counted": closing_counted,
            "difference": closing_counted - expected, **session_totals(sid)}


def list_sessions(limit: int = 50) -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT s.*, u.full_name AS user_name FROM cash_sessions s"
        " JOIN users u ON u.id = s.user_id ORDER BY s.id DESC LIMIT ?", (limit,)).fetchall()]
