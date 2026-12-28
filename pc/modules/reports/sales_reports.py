# -*- coding: utf-8 -*-
"""تقارير المبيعات والأرباح (استعلامات فقط). كل المبالغ ملّيم صحيح.

الإيراد صافي بعد المرتجعات (المرتجع يُخصم في تاريخ حدوثه). التكلفة تنقص فقط لما رجع للمخزون؛
التالف تبقى تكلفته خسارة.
"""
from typing import Dict, List

from core.money import mul_qty
from database.db_connector import get_connection
from modules.sales.sales_history import period_start


def _cogs_sales(con, since: str, until: str = None) -> int:
    sql = ("SELECT i.cost, i.qty FROM sale_items i JOIN sales s ON s.id = i.sale_id"
           " WHERE s.created_at >= ?")
    args = [since]
    if until:
        sql += " AND s.created_at < ?"
        args.append(until)
    return sum(mul_qty(r["cost"], r["qty"]) for r in con.execute(sql, args).fetchall())


def _cogs_back(con, since: str, until: str = None) -> int:
    sql = ("SELECT ri.cost, ri.qty FROM refund_items ri JOIN refunds r ON r.id = ri.refund_id"
           " WHERE ri.restock = 1 AND r.created_at >= ?")
    args = [since]
    if until:
        sql += " AND r.created_at < ?"
        args.append(until)
    return sum(mul_qty(r["cost"], r["qty"]) for r in con.execute(sql, args).fetchall())


def summary(period: str = "today") -> Dict:
    """إجماليات الفترة: مبيعات (بدون ضريبة، صافي مرتجعات)، تكلفة، ربح، عدد فواتير، مرتجعات."""
    since = period_start(period)
    con = get_connection()
    row = con.execute(
        "SELECT COUNT(*) AS n, COALESCE(SUM(total - tax), 0) AS revenue, COALESCE(SUM(tax), 0) AS tax"
        " FROM sales WHERE created_at >= ?", (since,)).fetchone()
    ref = con.execute(
        "SELECT COUNT(*) AS n, COALESCE(SUM(total - tax), 0) AS net, COALESCE(SUM(tax), 0) AS tax,"
        " COALESCE(SUM(total), 0) AS gross FROM refunds WHERE created_at >= ?", (since,)).fetchone()
    revenue = int(row["revenue"]) - int(ref["net"])
    cost = _cogs_sales(con, since) - _cogs_back(con, since)
    return {
        "invoices": int(row["n"]),
        "revenue": revenue,
        "tax": int(row["tax"]) - int(ref["tax"]),
        "cost": cost,
        "profit": revenue - cost,
        "refunds": int(ref["n"]),
        "refunds_total": int(ref["gross"]),
    }


def vs_previous(period: str = "today") -> Dict:
    """مقارنة الفترة الحالية بالفترة اللي قبلها مباشرة: اليوم مقابل أمس، الشهر مقابل الشهر السابق."""
    from datetime import datetime, timedelta

    def _sum(since: str, until: str = None) -> Dict:
        con = get_connection()
        sql = "SELECT COUNT(*) AS n, COALESCE(SUM(total - tax), 0) AS revenue FROM sales WHERE created_at >= ?"
        args = [since]
        if until:
            sql += " AND created_at < ?"
            args.append(until)
        row = con.execute(sql, tuple(args)).fetchone()
        rsql = "SELECT COALESCE(SUM(total - tax), 0) AS net FROM refunds WHERE created_at >= ?"
        rargs = [since]
        if until:
            rsql += " AND created_at < ?"
            rargs.append(until)
        ref = con.execute(rsql, tuple(rargs)).fetchone()
        return {"invoices": int(row["n"]), "revenue": int(row["revenue"]) - int(ref["net"])}

    now = datetime.now()
    since = period_start(period)
    days = {"today": 1, "7d": 7, "30d": 30, "90d": 90}.get(period, 1)
    prev_since = (now - timedelta(days=days * 2)).isoformat(timespec="seconds")
    current = _sum(since)
    previous = _sum(prev_since, since)
    change = 0.0
    if previous["revenue"] > 0:
        change = (current["revenue"] - previous["revenue"]) / previous["revenue"] * 100.0
    return {"current": current, "previous": previous, "change_pct": round(change, 1),
            "up": current["revenue"] >= previous["revenue"]}


def per_item(period: str = "today") -> List[Dict]:
    """ربحية كل صنف. الإيراد بصافي حصة السطر من خصم الفاتورة (بالتراكم يجمع الخصم بالضبط)،
    والمرتجع يُخصم صافياً من الضريبة ليتفق مع إيراد ما قبل الضريبة."""
    since = period_start(period)
    con = get_connection()
    agg: Dict[str, Dict] = {}
    rows = con.execute(
        "SELECT i.sale_id, i.name, i.price, i.cost, i.qty, s.discount, s.subtotal"
        " FROM sale_items i JOIN sales s ON s.id = i.sale_id"
        " WHERE s.created_at >= ? ORDER BY i.sale_id, i.id", (since,)).fetchall()
    by_sale: Dict[int, list] = {}
    for r in rows:
        by_sale.setdefault(r["sale_id"], []).append(r)
    for items in by_sale.values():
        disc = int(items[0]["discount"] or 0)
        sub = int(items[0]["subtotal"] or 0) or sum(mul_qty(i["price"], i["qty"]) for i in items)
        cum = 0
        prev_share = 0
        for i in items:
            cum += mul_qty(i["price"], i["qty"])
            tot_share = (disc * cum) // sub if sub > 0 else 0
            net = mul_qty(i["price"], i["qty"]) - (tot_share - prev_share)
            prev_share = tot_share
            a = agg.setdefault(i["name"], {"name": i["name"], "qty": 0.0, "revenue": 0, "cost": 0})
            a["qty"] += i["qty"]
            a["revenue"] += net
            a["cost"] += mul_qty(i["cost"], i["qty"])
    for r in con.execute(
            "SELECT i.name, i.cost, ri.qty, ri.amount, ri.restock, f.tax AS ftax, f.total AS ftotal"
            " FROM refund_items ri"
            " JOIN refunds f ON f.id = ri.refund_id JOIN sale_items i ON i.id = ri.sale_item_id"
            " WHERE f.created_at >= ?", (since,)).fetchall():
        a = agg.setdefault(r["name"], {"name": r["name"], "qty": 0.0, "revenue": 0, "cost": 0})
        net_ref = r["amount"]
        if r["ftotal"] and r["ftax"]:
            net_ref = r["amount"] - (r["amount"] * int(r["ftax"])) // int(r["ftotal"])
        a["qty"] -= r["qty"]
        a["revenue"] -= net_ref
        if r["restock"]:
            a["cost"] -= mul_qty(r["cost"], r["qty"])
    out = sorted(agg.values(), key=lambda x: -x["revenue"])
    for a in out:
        a["profit"] = a["revenue"] - a["cost"]
    return out


def per_cashier(period: str = "today") -> List[Dict]:
    since = period_start(period)
    con = get_connection()
    out = []
    for u in con.execute(
            "SELECT u.id, u.username, COUNT(s.id) AS invoices, COALESCE(SUM(s.total - s.tax),0) AS revenue"
            " FROM users u JOIN sales s ON s.user_id = u.id AND s.created_at >= ?"
            " GROUP BY u.id ORDER BY revenue DESC", (since,)).fetchall():
        cost = sum(mul_qty(r["cost"], r["qty"]) for r in con.execute(
            "SELECT i.cost, i.qty FROM sale_items i JOIN sales s ON s.id = i.sale_id"
            " WHERE s.user_id = ? AND s.created_at >= ?", (u["id"], since)).fetchall())
        refunded = con.execute(
            "SELECT COALESCE(SUM(f.total - f.tax),0) AS t FROM refunds f JOIN sales s ON s.id = f.sale_id"
            " WHERE s.user_id = ? AND f.created_at >= ?", (u["id"], since)).fetchone()["t"]
        back = sum(mul_qty(r["cost"], r["qty"]) for r in con.execute(
            "SELECT ri.cost, ri.qty FROM refund_items ri JOIN refunds f ON f.id = ri.refund_id"
            " JOIN sales s ON s.id = f.sale_id WHERE ri.restock = 1 AND s.user_id = ? AND f.created_at >= ?",
            (u["id"], since)).fetchall())
        rev = int(u["revenue"]) - int(refunded)
        c = cost - back
        out.append({"cashier": u["username"], "invoices": int(u["invoices"]),
                    "revenue": rev, "cost": c, "profit": rev - c})
    return out


def per_day(period: str = "30d") -> List[Dict]:
    since = period_start(period)
    con = get_connection()
    days: Dict[str, Dict] = {}
    for r in con.execute("SELECT substr(created_at,1,10) AS day, COUNT(*) AS n, SUM(total - tax) AS rev"
                         " FROM sales WHERE created_at >= ? GROUP BY day", (since,)).fetchall():
        days[r["day"]] = {"day": r["day"], "invoices": int(r["n"]), "revenue": int(r["rev"] or 0), "cost": 0}
    for r in con.execute("SELECT substr(s.created_at,1,10) AS day, i.cost, i.qty FROM sale_items i"
                         " JOIN sales s ON s.id = i.sale_id WHERE s.created_at >= ?", (since,)).fetchall():
        if r["day"] in days:
            days[r["day"]]["cost"] += mul_qty(r["cost"], r["qty"])
    for r in con.execute("SELECT substr(created_at,1,10) AS day, SUM(total - tax) AS t FROM refunds"
                         " WHERE created_at >= ? GROUP BY day", (since,)).fetchall():
        d = days.setdefault(r["day"], {"day": r["day"], "invoices": 0, "revenue": 0, "cost": 0})
        d["revenue"] -= int(r["t"] or 0)
    for r in con.execute("SELECT substr(f.created_at,1,10) AS day, ri.cost, ri.qty FROM refund_items ri"
                         " JOIN refunds f ON f.id = ri.refund_id WHERE ri.restock = 1 AND f.created_at >= ?",
                         (since,)).fetchall():
        d = days.setdefault(r["day"], {"day": r["day"], "invoices": 0, "revenue": 0, "cost": 0})
        d["cost"] -= mul_qty(r["cost"], r["qty"])
    return [{"day": d["day"], "invoices": d["invoices"], "revenue": d["revenue"],
             "profit": d["revenue"] - d["cost"]} for d in sorted(days.values(), key=lambda x: x["day"], reverse=True)]


def refunds_list(period: str = "30d") -> List[Dict]:
    since = period_start(period)
    rows = get_connection().execute(
        "SELECT f.id AS refund_id, s.id AS id, s.invoice_no, f.total, f.created_at AS refunded_at,"
        " s.status, u.username AS cashier FROM refunds f JOIN sales s ON s.id = f.sale_id"
        " LEFT JOIN users u ON u.id = f.user_id WHERE f.created_at >= ? ORDER BY f.id DESC", (since,)).fetchall()
    return [dict(r) for r in rows]


def payments_summary(period: str = "today") -> Dict:
    """تقسيم الدفع: كاش/بطاقة/محفظة (صافي المرتجعات)، المحفظة بحسب الخدمة، ومدفوعات الموردين النقدية
    في سطر مستقل (ليست مصروف تشغيل). صافي الكاش المتوقع = كاش مبيعات - كاش مرتجعات - كاش للموردين."""
    since = period_start(period)
    con = get_connection()
    by = {"cash": 0, "card": 0, "wallet": 0, "gift": 0, "credit": 0}
    wallet: Dict[str, int] = {}
    for r in con.execute("SELECT payment_method, wallet_service, SUM(total) AS t FROM sales"
                         " WHERE created_at >= ? GROUP BY payment_method, wallet_service", (since,)).fetchall():
        by[r["payment_method"]] = by.get(r["payment_method"], 0) + int(r["t"])
        if r["payment_method"] == "wallet":
            wallet[r["wallet_service"] or "غير محدد"] = wallet.get(r["wallet_service"] or "غير محدد", 0) + int(r["t"])
    for r in con.execute("SELECT s.payment_method, s.wallet_service, SUM(f.total) AS t FROM refunds f"
                         " JOIN sales s ON s.id = f.sale_id WHERE f.created_at >= ?"
                         " GROUP BY s.payment_method, s.wallet_service", (since,)).fetchall():
        by[r["payment_method"]] = by.get(r["payment_method"], 0) - int(r["t"])
        if r["payment_method"] == "wallet":
            k = r["wallet_service"] or "غير محدد"
            wallet[k] = wallet.get(k, 0) - int(r["t"])
    sup_cash = int(con.execute(
        "SELECT COALESCE(SUM(paid),0) AS t FROM purchases WHERE status='received' AND pay_method='cash'"
        " AND created_at >= ?", (since,)).fetchone()["t"])
    debt = {"cash": 0, "card": 0, "wallet": 0}
    for r in con.execute("SELECT method, COALESCE(SUM(amount),0) AS t FROM debt_payments"
                         " WHERE created_at >= ? GROUP BY method", (since,)).fetchall():
        debt[r["method"]] = int(r["t"])
    from modules.customers.debts import total_outstanding
    return {"cash_sales": by["cash"], "card_sales": by["card"], "wallet_sales": by["wallet"],
            "gift_sales": by.get("gift", 0), "credit_sales": by.get("credit", 0),
            "debt_cash": debt["cash"], "debt_card": debt["card"], "debt_wallet": debt["wallet"],
            "debt_outstanding": total_outstanding(),
            "wallet_by_service": wallet, "supplier_cash": sup_cash,
            "expected_cash": by["cash"] + debt["cash"] - sup_cash}


def slow_movers(days: int = 60) -> List[Dict]:
    """أصناف عندها مخزون ولم تُبع منذ X يوم (مؤشر تقادم المخزون)."""
    return [dict(r) for r in get_connection().execute(
        "SELECT p.id, p.name, p.stock, p.cost, MAX(s.created_at) AS last_sale"
        " FROM products p"
        " LEFT JOIN sale_items si ON si.product_id = p.id"
        " LEFT JOIN sales s ON s.id = si.sale_id AND s.status != 'refunded'"
        " WHERE p.is_active = 1 AND p.track_stock = 1 AND p.stock > 0"
        " GROUP BY p.id"
        " HAVING last_sale IS NULL OR last_sale < datetime('now', ?)"
        " ORDER BY last_sale IS NOT NULL, last_sale", (f"-{int(days)} days",)).fetchall()]
