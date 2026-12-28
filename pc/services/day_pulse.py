# -*- coding: utf-8 -*-
"""نبض اليوم: أرقام المالك اللي يحتاجها أول ما يفتح البرنامج.

مبيعات اليوم، المقارنة مع أمس، الكاش في الدرج، الديون، النواقص، والصلاحية القريبة.
كل الأرقام من نفس قاعدة البيانات لحظياً (بدون شبكة).
"""
from datetime import date, timedelta
from typing import Dict

from config import fmt_money
from database.db_connector import get_connection
from database.db_initializer import get_setting


def _revenue_between(start: str, end: str) -> Dict:
    con = get_connection()
    row = con.execute(
        "SELECT COUNT(*) AS n, COALESCE(SUM(total - tax), 0) AS revenue FROM sales"
        " WHERE created_at >= ? AND created_at < ?", (start, end)).fetchone()
    ref = con.execute(
        "SELECT COALESCE(SUM(total - tax), 0) AS net FROM refunds"
        " WHERE created_at >= ? AND created_at < ?", (start, end)).fetchone()
    return {"invoices": int(row["n"]), "revenue": int(row["revenue"]) - int(ref["net"])}


def pulse() -> Dict:
    today = date.today()
    start = today.isoformat()
    end = (today + timedelta(days=1)).isoformat()
    y_start = (today - timedelta(days=1)).isoformat()

    now_ = _revenue_between(start, end)
    yest = _revenue_between(y_start, start)
    change = 0.0
    if yest["revenue"] > 0:
        change = (now_["revenue"] - yest["revenue"]) / yest["revenue"] * 100.0

    from modules.reports.sales_reports import payments_summary, per_item
    pay = payments_summary("today")
    from modules.customers.debts import outstanding_debts
    debts = outstanding_debts()
    from modules.reports.inventory_reports import low_stock
    from modules.inventory.batches import expiring_soon
    try:
        threshold = float(get_setting("low_stock_threshold", "5") or 5)
    except ValueError:
        threshold = 5.0
    low = low_stock(threshold)
    expiring = expiring_soon(30)
    items = per_item("today")
    top = max(items, key=lambda r: r["qty"]) if items else None

    return {
        "revenue": now_["revenue"],
        "invoices": now_["invoices"],
        "yesterday_revenue": yest["revenue"],
        "change_pct": round(change, 1),
        "up": now_["revenue"] >= yest["revenue"],
        "cash_in_drawer": int(pay.get("expected_cash", 0)),
        "unpaid_total": sum(d["debt"] for d in debts),
        "unpaid_count": len(debts),
        "low_stock_count": len(low),
        "low_stock_names": [r["name"] for r in low[:3]],
        "expiring_count": len(expiring),
        "top_item": (top["name"] if top else ""),
        "top_item_qty": (top["qty"] if top else 0),
        "held_count": _held_count(),
    }


def _held_count() -> int:
    try:
        from modules.sales.held_carts import count
        return count()
    except Exception:
        return 0


def line() -> str:
    """سطر عربي واحد يظهر في أعلى شاشة البيع."""
    p = pulse()
    parts = [f"مبيعات اليوم {fmt_money(p['revenue'])} ({p['invoices']} فاتورة)"]
    if p["yesterday_revenue"] > 0:
        arrow = "▲" if p["up"] else "▼"
        parts.append(f"{arrow} {abs(p['change_pct']):g}% عن أمس")
    parts.append(f"الكاش في الدرج {fmt_money(p['cash_in_drawer'])}")
    if p["unpaid_count"]:
        parts.append(f"ديون {p['unpaid_count']} ({fmt_money(p['unpaid_total'])})")
    if p["low_stock_count"]:
        parts.append(f"نواقص {p['low_stock_count']}")
    if p["expiring_count"]:
        parts.append(f"صلاحية قريبة {p['expiring_count']}")
    if p["held_count"]:
        parts.append(f"معلّقة {p['held_count']}")
    return "  ·  ".join(parts)
