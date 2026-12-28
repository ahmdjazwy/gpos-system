# -*- coding: utf-8 -*-
"""ديون الزبائن (آجل): رصيد كل زبون من فواتير الآجل ناقص مرتجعاتها وناقص التسديدات.

الرصيد = مجموع (إجمالي − المسترجع) لفواتير الآجل − مجموع التسديدات.
المرتجع لفاتورة آجل ينقص الدين تلقائياً (لا يتحرك كاش) لأن refunded_total ينقص الرصيد.
التسديد يسجل في debt_payments داخل معاملة واحدة مع سطر التدقيق.
"""
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


def customer_debt(customer_id: int) -> int:
    """رصيد الدين الحالي للزبون بالملّيم (صفر أو أكثر)."""
    sold = get_connection().execute(
        "SELECT COALESCE(SUM(total - refunded_total), 0) AS t FROM sales"
        " WHERE customer_id = ? AND payment_method = 'credit' AND status != 'refunded'",
        (customer_id,)).fetchone()["t"]
    paid = get_connection().execute(
        "SELECT COALESCE(SUM(amount), 0) AS t FROM debt_payments WHERE customer_id = ?",
        (customer_id,)).fetchone()["t"]
    return max(0, int(sold) - int(paid))


def outstanding_debts() -> List[Dict]:
    """كل الزبائن اللي عليهم دين قائم، مرتبين من الأكبر."""
    rows = get_connection().execute(
        "SELECT c.id, c.name, c.phone FROM customers c WHERE c.is_active = 1 ORDER BY c.name").fetchall()
    out = []
    for r in rows:
        d = customer_debt(r["id"])
        if d > 0:
            out.append({"id": r["id"], "name": r["name"], "phone": r["phone"], "debt": d})
    out.sort(key=lambda x: -x["debt"])
    return out


def total_outstanding() -> int:
    return sum(x["debt"] for x in outstanding_debts())


def record_payment(actor: Dict, customer_id: int, amount: int, method: str = "cash",
                   wallet_service: str = "", note: str = "") -> int:
    """يسجل تسديد دين (كاش/بطاقة/محفظة) في معاملة واحدة مع التدقيق. يرجع رقم العملية."""
    require((actor or {}).get("role", ""), "sales")
    amount = int(amount or 0)
    if amount <= 0:
        raise ValidationError("المبلغ لازم يكون أكبر من صفر")
    if method not in ("cash", "card", "wallet"):
        raise ValidationError("طريقة التسديد: كاش أو بطاقة أو محفظة")
    wallet_service = (wallet_service or "").strip() if method == "wallet" else ""
    if method == "wallet" and not wallet_service:
        raise ValidationError("اختر اسم خدمة المحفظة")
    cust = get_connection().execute(
        "SELECT id, name FROM customers WHERE id = ?", (customer_id,)).fetchone()
    if cust is None:
        raise NotFound("الزبون غير موجود")
    balance = customer_debt(customer_id)
    if amount > balance:
        raise ValidationError(f"المبلغ أكبر من الدين ({balance} ملّيم)")
    from modules.sales import sessions as cash_sessions
    sess = cash_sessions.current_session(actor["id"])
    with transaction() as tx:
        # إعادة فحص الرصيد داخل المعاملة نفسها: لا يُقبل تسديد أكبر من الدين مهما تغيّر خارجها
        cr = tx.execute(
            "SELECT COALESCE(SUM(total - refunded_total), 0) AS s FROM sales"
            " WHERE customer_id = ? AND payment_method = 'credit' AND status != 'refunded'",
            (customer_id,)).fetchone()
        paid = tx.execute(
            "SELECT COALESCE(SUM(amount), 0) AS s FROM debt_payments WHERE customer_id = ?",
            (customer_id,)).fetchone()
        live = int(cr["s"]) - int(paid["s"])
        if amount > live:
            raise ValidationError(f"المبلغ أكبر من الدين الحالي ({live} ملّيم)")
        cur = tx.execute(
            "INSERT INTO debt_payments(customer_id, amount, method, wallet_service, user_id,"
            " session_id, note, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (customer_id, amount, method, wallet_service, actor["id"],
             sess["id"] if sess else None, (note or "").strip(), now_str()))
        pid = int(cur.lastrowid)
        log_action_tx(tx, actor["id"], "debt_payment",
                      f"تسديد دين {cust['name']} بمبلغ {amount} ملّيم ({method})")
    return pid


def statement(customer_id: int) -> Dict:
    """كشف حساب الزبون: فواتير آجل (صافي المسترجع) + تسديدات، مرتبة زمنياً."""
    con = get_connection()
    cust = con.execute("SELECT * FROM customers WHERE id = ?", (customer_id,)).fetchone()
    if cust is None:
        raise NotFound("الزبون غير موجود")
    sales = [dict(r) for r in con.execute(
        "SELECT id, invoice_no, total, refunded_total, created_at FROM sales"
        " WHERE customer_id = ? AND payment_method = 'credit' AND status != 'refunded'"
        " ORDER BY id", (customer_id,)).fetchall()]
    pays = [dict(r) for r in con.execute(
        "SELECT amount, method, wallet_service, note, created_at FROM debt_payments"
        " WHERE customer_id = ? ORDER BY id", (customer_id,)).fetchall()]
    return {"customer": dict(cust), "sales": sales, "payments": pays,
            "balance": customer_debt(customer_id)}
