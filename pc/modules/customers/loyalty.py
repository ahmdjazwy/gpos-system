# -*- coding: utf-8 -*-
"""نقاط الولاء وبطاقات الهدايا.
النقاط: تكسب عند كل فاتورة مربوطة بزبون، وتُستبدل بخصم من إجمالي الفاتورة.
بطاقة الهدايا: كود برصيد، تُخصم منه عند الدفع بطريقة 'بطاقة هدية'."""
from typing import Dict, Optional

from core.exceptions import NotFound, ValidationError
from core.money import to_m
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import get_setting, log_action_tx, now_str


# ---------------- نقاط الولاء ----------------

def _earn_rate() -> float:
    try:
        return float(get_setting("loyalty_earn_per_dinar", "1") or 1)
    except ValueError:
        return 1.0


def point_value_m() -> int:
    try:
        return int(get_setting("loyalty_point_value_m", "10") or 10)
    except ValueError:
        return 10


def earn_tx(tx, customer_id: int, total_m: int) -> float:
    """يضيف نقاط الكسب داخل معاملة الفاتورة. يرجع النقاط المكتسبة."""
    if not customer_id or total_m <= 0:
        return 0.0
    points = round((total_m / 1000.0) * _earn_rate(), 2)
    if points <= 0:
        return 0.0
    tx.execute("UPDATE customers SET loyalty_points = loyalty_points + ? WHERE id = ?",
               (points, customer_id))
    return points


def redeem_value(points: float) -> int:
    """قيمة النقاط بالملّيم."""
    return int(round(float(points) * point_value_m()))


def redeem_tx(tx, customer_id: int, points: float, max_value_m: int) -> tuple:
    """يخصم نقاطاً من الزبون داخل المعاملة. يرجع (النقاط المستخدمة, قيمتها بالملّيم)."""
    points = float(points or 0)
    if points <= 0:
        return 0.0, 0
    row = tx.execute("SELECT loyalty_points FROM customers WHERE id = ?",
                     (customer_id,)).fetchone()
    if row is None:
        raise NotFound("الزبون غير موجود")
    have = float(row["loyalty_points"] or 0)
    use = min(points, have)
    value = redeem_value(use)
    if max_value_m >= 0 and value > max_value_m:
        # لا تتجاوز قيمة الفاتورة: خفّض النقاط لأقرب قيمة صالحة
        pv = point_value_m()
        use = int(max_value_m // pv)
        value = redeem_value(use)
    if use <= 0:
        return 0.0, 0
    tx.execute("UPDATE customers SET loyalty_points = loyalty_points - ? WHERE id = ?",
               (use, customer_id))
    return use, value


def restore_points_tx(tx, customer_id: int, points: float) -> None:
    """يرجع نقاطاً مستبدلة للزبون عند استرجاع الفاتورة (داخل معاملة المرتجع)."""
    points = float(points or 0)
    if customer_id and points > 0:
        tx.execute("UPDATE customers SET loyalty_points = loyalty_points + ? WHERE id = ?",
                   (round(points, 2), customer_id))


def reverse_points_tx(tx, customer_id: int, points: float) -> None:
    """يعكس نقاطاً مكتسبة عند استرجاع الفاتورة، بحد أدنى صفر (داخل المعاملة)."""
    points = float(points or 0)
    if customer_id and points > 0:
        tx.execute(
            "UPDATE customers SET loyalty_points = MAX(0, loyalty_points - ?) WHERE id = ?",
            (round(points, 2), customer_id))


def credit_card_tx(tx, code: str, amount_m: int) -> None:
    """يرجع رصيداً لبطاقة الهدية عند استرجاع فاتورة مدفوعة بها (داخل المعاملة)."""
    code = (code or "").strip()
    amount_m = int(amount_m or 0)
    if code and amount_m > 0:
        tx.execute("UPDATE gift_cards SET balance = balance + ? WHERE code = ?",
                   (amount_m, code))


def balance(customer_id: int) -> float:
    row = get_connection().execute(
        "SELECT loyalty_points FROM customers WHERE id = ?", (customer_id,)).fetchone()
    return float(row["loyalty_points"] or 0) if row else 0.0


# ---------------- بطاقات الهدايا ----------------

def issue_card(actor: Dict, code: str, amount) -> None:
    require((actor or {}).get("role", ""), "settings")
    code = (code or "").strip()
    amount_m = to_m(amount) if not isinstance(amount, int) else amount
    if not code:
        raise ValidationError("اكتب كود البطاقة")
    if amount_m <= 0:
        raise ValidationError("رصيد البطاقة لازم يكون أكبر من صفر")
    with transaction() as tx:
        if tx.execute("SELECT 1 FROM gift_cards WHERE code = ?", (code,)).fetchone():
            raise ValidationError("هذا الكود موجود من قبل")
        tx.execute("INSERT INTO gift_cards(code, balance, created_at) VALUES (?, ?, ?)",
                   (code, amount_m, now_str()))
        log_action_tx(tx, actor["id"], "gift_issue", f"{code}: {amount_m}")


def card(code: str) -> Optional[Dict]:
    r = get_connection().execute(
        "SELECT * FROM gift_cards WHERE code = ?", ((code or "").strip(),)).fetchone()
    return dict(r) if r else None


def top_up(actor: Dict, code: str, amount) -> None:
    require((actor or {}).get("role", ""), "settings")
    amount_m = to_m(amount) if not isinstance(amount, int) else amount
    if amount_m <= 0:
        raise ValidationError("المبلغ لازم يكون أكبر من صفر")
    with transaction() as tx:
        cur = tx.execute("UPDATE gift_cards SET balance = balance + ? WHERE code = ? AND is_active = 1",
                         (amount_m, (code or "").strip()))
        if cur.rowcount == 0:
            raise NotFound("البطاقة غير موجودة أو موقوفة")
        log_action_tx(tx, actor["id"], "gift_topup", f"{code}: +{amount_m}")


def set_card_active(actor: Dict, code: str, active: bool) -> None:
    require((actor or {}).get("role", ""), "settings")
    with transaction() as tx:
        tx.execute("UPDATE gift_cards SET is_active = ? WHERE code = ?",
                   (1 if active else 0, (code or "").strip()))
        log_action_tx(tx, actor["id"], "gift_toggle", code)


def charge_card_tx(tx, code: str, amount_m: int) -> int:
    """يخصم من رصيد البطاقة داخل معاملة الفاتورة. يرجع المبلغ المخصوم."""
    code = (code or "").strip()
    row = tx.execute("SELECT balance, is_active FROM gift_cards WHERE code = ?", (code,)).fetchone()
    if row is None:
        raise NotFound(f"بطاقة الهدية غير موجودة: {code}")
    if not row["is_active"]:
        raise ValidationError("بطاقة الهدية موقوفة")
    if row["balance"] < amount_m:
        raise ValidationError("رصيد بطاقة الهدية لا يكفي")
    tx.execute("UPDATE gift_cards SET balance = balance - ? WHERE code = ?", (amount_m, code))
    return amount_m
