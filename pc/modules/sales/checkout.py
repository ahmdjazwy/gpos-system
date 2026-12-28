# -*- coding: utf-8 -*-
"""إتمام البيع والاسترجاع (كامل وجزئي).

قاعدة هندسية: تسجيل البيع/الاسترجاع وحركة المخزون وسطر التدقيق تتم داخل
Database Transaction واحدة. المبالغ ملّيم صحيح.
"""
from typing import Dict, List, Optional, Tuple

import config
from core.exceptions import InsufficientStock, NeedsApproval, NotFound, ValidationError
from core.money import mul_qty
from core.permissions import require
from core.tax import compute_tax, total_with_tax
from database.db_connector import get_connection, transaction
from database.db_initializer import get_setting, log_action_tx, now_str
from modules.sales.cart import Cart

VALID_PAYMENTS = ("cash", "card", "wallet", "gift", "credit")


def _admin_approval(password: str):
    """اسم المدير الذي كلمة سره صحيحة، أو None."""
    if not password:
        return None
    from modules.authentication.password_manager import verify_password
    rows = get_connection().execute(
        "SELECT id, username, password_hash FROM users WHERE role='admin' AND is_active=1").fetchall()
    for r in rows:
        if verify_password(password, r["password_hash"]):
            return r["username"]
    return None


def _price_cart(user: Dict, cart: Cart, discount: int, customer_id, apply_promos: bool) -> Dict:
    """يسعّر السلة (سعر نوع الزبون + العروض) ويحسب الخصم والضريبة. قراءة فقط."""
    from modules.sales import pricing
    tier = ""
    if customer_id:
        crow = get_connection().execute(
            "SELECT price_tier FROM customers WHERE id = ?", (customer_id,)).fetchone()
        tier = (crow["price_tier"] if crow else "") or ""
    today = now_str()[:10]
    eff_lines = []
    price_con = get_connection()
    for line in cart.lines:
        if line.get("open") or line["product_id"] is None:
            eff_lines.append({**line, "promo_id": 0})
            continue
        price = line["price"]
        tp = pricing.tier_price(line["product_id"], tier)
        if tp is not None:
            price = tp
        promo_id = 0
        if apply_promos:
            cat = price_con.execute("SELECT category_id FROM products WHERE id = ?",
                                    (line["product_id"],)).fetchone()
            price, promo_id = pricing.promo_price(
                price_con, line["product_id"], cat["category_id"] if cat else None,
                line["qty"], price, today)
        eff_lines.append({**line, "price": price, "promo_id": promo_id})

    subtotal = sum(mul_qty(l["price"], l["qty"]) for l in eff_lines)
    discount = min(discount, subtotal)
    net = subtotal - discount
    tax_on = get_setting("tax_enabled", "0") == "1"
    try:
        tax_rate = float(get_setting("tax_rate", "0") or 0) if tax_on else 0.0
    except ValueError:
        tax_rate = 0.0
    tax_included = get_setting("tax_included", "0") == "1"
    tax = compute_tax(net, tax_rate, tax_included)
    total = total_with_tax(net, tax, tax_included)
    return {"eff_lines": eff_lines, "subtotal": subtotal, "discount": discount,
            "tax": tax, "tax_rate": tax_rate, "tax_included": tax_included, "total": total}


def process_sale(user: Dict, cart: Cart, discount: int = 0,
                 payment_method: str = "", customer_id=None,
                 approver_password: str = "", wallet_service: str = "",
                 fulfillment: str = "none", delivery_fee: int = 0,
                 gift_card_code: str = "", points_to_redeem: float = 0,
                 apply_promos: bool = True, cash_in: Optional[int] = None,
                 deposit: int = 0) -> Tuple[int, int]:
    """يسجل الفاتورة ويخصم المخزون في معاملة واحدة. يرجع (sale_id, invoice_no).
    طريقة الدفع إلزامية (لا افتراضي). يطبق سعر نوع الزبون والعروض التلقائية،
    ويربط الجلسة المفتوحة، ويدعم الاستلام/التوصيل ونقاط الولاء وبطاقة الهدية."""
    require(user.get("role", ""), "sales")
    if len(cart) == 0:
        raise ValidationError("السلة فارغة")
    if payment_method not in VALID_PAYMENTS:
        raise ValidationError("اختر طريقة الدفع: كاش أو بطاقة أو محفظة أو بطاقة هدية أو آجل")
    wallet_service = (wallet_service or "").strip()
    if payment_method == "wallet":
        if not wallet_service:
            raise ValidationError("اختر اسم خدمة المحفظة")
    else:
        wallet_service = ""
    if payment_method == "credit" and not customer_id:
        raise ValidationError("الآجل يحتاج اختيار الزبون")
    gift_card_code = (gift_card_code or "").strip()
    if payment_method == "gift" and not gift_card_code:
        raise ValidationError("اكتب كود بطاقة الهدية")
    if fulfillment not in ("none", "pickup", "delivery"):
        raise ValidationError("نوع التسليم غير صحيح")
    delivery_fee = max(0, int(delivery_fee or 0)) if fulfillment == "delivery" else 0
    discount = max(0, int(discount or 0))

    with transaction() as tx:
        # التسعير والموافقة داخل المعاملة: لا تُقرأ الأسعار على حالة قديمة
        priced = _price_cart(user, cart, discount, customer_id, apply_promos)
        eff_lines = priced["eff_lines"]
        subtotal = priced["subtotal"]
        discount = priced["discount"]
        approved_by = None
        if user.get("role") != "admin" and discount * 100 > subtotal * config.STAFF_MAX_DISCOUNT_PCT:
            approved_by = _admin_approval(approver_password)
            if approved_by is None:
                raise NeedsApproval(f"الخصم أكبر من {config.STAFF_MAX_DISCOUNT_PCT}%. يحتاج موافقة المدير")
        tax = priced["tax"]
        tax_rate = priced["tax_rate"]
        tax_included = priced["tax_included"]
        total = priced["total"]

        for line in cart.lines:
            if line.get("open") or line["product_id"] is None:
                continue
            row = tx.execute(
                "SELECT id, name, stock, track_stock, is_active, is_available, oversell"
                " FROM products WHERE id = ?",
                (line["product_id"],),
            ).fetchone()
            if row is None or not row["is_active"]:
                raise NotFound(f"الصنف غير موجود: {line['name']}")
            if not row["is_available"]:
                raise ValidationError(f"الصنف غير متاح حالياً: {row['name']}")
            if row["track_stock"] and line["qty"] > row["stock"]:
                # منع البيع عند صفر/نقص مخزون: افتراضي يمنع، إلا إذا الصنف مسموح له
                # (oversell) أو صاحب المحل قفل المنع من الإعدادات (أصناف بدون تتبع)
                block = get_setting("block_zero_stock", "1") == "1"
                if block and not int(row["oversell"] or 0):
                    raise InsufficientStock(row["name"], row["stock"])

        seq_row = tx.execute("SELECT value FROM settings WHERE key = 'invoice_seq'").fetchone()
        invoice_no = int(seq_row["value"]) if seq_row else 1
        tx.execute("UPDATE settings SET value = ? WHERE key = 'invoice_seq'", (str(invoice_no + 1),))

        # جلسة الكاشير
        from modules.sales import sessions as cash_sessions
        sess = cash_sessions.current_session(user["id"])
        if cash_sessions.sessions_required() and sess is None:
            raise ValidationError("افتح جلسة كاشير أولاً (وردية)")
        session_id = sess["id"] if sess else None

        total_final = total + delivery_fee
        deposit = max(0, int(deposit or 0))
        if deposit and payment_method != "credit":
            raise ValidationError("العربون يُسجَّل مع فاتورة آجلة فقط")
        points_used = 0.0
        if customer_id and points_to_redeem:
            from modules.customers import loyalty
            points_used, value = loyalty.redeem_tx(tx, customer_id, points_to_redeem, total_final)
            total_final -= value
        if payment_method == "gift":
            from modules.customers import loyalty
            loyalty.charge_card_tx(tx, gift_card_code, total_final)

        earned = 0.0
        if customer_id and not points_used:  # فاتورة باستبدال نقاط لا تكسب نقاطاً (منع الازدواج)
            from modules.customers import loyalty
            earned = loyalty.earn_tx(tx, customer_id, total_final)

        if deposit > total_final:
            # الفحص بعد استبدال النقاط وبطاقة الهدية: العربون ما يزيد عن المطلوب فعلاً
            raise ValidationError("العربون أكبر من إجمالي الفاتورة بعد الخصومات")

        cash_in_val = None
        change_val = None
        if payment_method == "cash" and cash_in is not None:
            cash_in_val = int(cash_in)
            if cash_in_val < total_final:
                raise ValidationError("المبلغ المستلم أقل من الإجمالي المطلوب")
            change_val = cash_in_val - total_final

        cur = tx.execute(
            "INSERT INTO sales(invoice_no, user_id, customer_id, subtotal, discount, total,"
            " payment_method, wallet_service, status, created_at, tax, tax_rate, tax_included,"
            " session_id, fulfillment, fulfillment_status, delivery_fee, gift_card_code, points_redeemed,"
            " points_earned, cash_in, change_amt, deposit)"
            " VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'completed', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (invoice_no, user["id"], customer_id, subtotal, discount, total_final, payment_method,
             wallet_service, now_str(), tax, tax_rate if tax else 0.0, 1 if (tax and tax_included) else 0,
             session_id, fulfillment, "pending" if fulfillment != "none" else "",
             delivery_fee, gift_card_code if payment_method == "gift" else "", points_used,
             earned, cash_in_val, change_val, deposit),
        )
        sale_id = int(cur.lastrowid)
        if deposit:
            # العربون دفعة مقدمة على فاتورة الآجل: ينزل من دين الزبون فوراً
            tx.execute(
                "INSERT INTO debt_payments(customer_id, amount, method, wallet_service, user_id,"
                " session_id, note, created_at) VALUES (?, ?, 'cash', '', ?, ?, ?, ?)",
                (customer_id, deposit, user["id"], session_id, "عربون عند الفاتورة", now_str()))

        from modules.inventory import batches as batches_mod
        for line in eff_lines:
            tx.execute(
                "INSERT INTO sale_items(sale_id, product_id, name, price, cost, qty, note, promo_id)"
                " VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                (sale_id, line["product_id"], line["name"], line["price"],
                 line["cost"], line["qty"], line.get("note", ""), line.get("promo_id", 0)),
            )
            if line.get("open") or line["product_id"] is None:
                continue  # مبلغ حر: لا مخزون ولا حركة
            tx.execute("UPDATE products SET stock = stock - ? WHERE id = ? AND track_stock = 1",
                       (line["qty"], line["product_id"]))
            if tx.execute("SELECT track_expiry FROM products WHERE id = ?",
                          (line["product_id"],)).fetchone()["track_expiry"]:
                batches_mod.deduct_fefo_tx(tx, line["product_id"], line["qty"])
            tx.execute(
                "INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id,"
                " created_at) VALUES (?, ?, 'sale', ?, ?, ?)",
                (line["product_id"], -line["qty"], sale_id, user["id"], now_str()),
            )
        log_action_tx(tx, user["id"], "sale",
                      f"فاتورة {invoice_no} بإجمالي {total_final} ملّيم ({payment_method}{' ' + wallet_service if wallet_service else ''})"
                      + (f" · خصم {discount} بموافقة {approved_by}" if approved_by else "")
                      + (f" · نقاط مكتسبة {earned:g}" if earned else "")
                      + (f" · نقاط مستبدلة {points_used:g}" if points_used else "")
                      + (f" · عربون {deposit}" if deposit else ""))
    return sale_id, invoice_no


# ------------------------------------------------------------------ الاسترجاع

def _share(total: int, part: int, whole: int) -> int:
    """حصة جزء من إجمالي بالتقريب (نصف لأعلى) بأعداد صحيحة."""
    if whole <= 0:
        return 0
    return (2 * total * part + whole) // (2 * whole)


def refundable_lines(sale_id: int) -> List[Dict]:
    rows = get_connection().execute(
        "SELECT *, (qty - refunded_qty) AS remaining FROM sale_items WHERE sale_id = ? ORDER BY id",
        (sale_id,)).fetchall()
    return [dict(r) for r in rows]


def calc_refund(con, sale, lines: List[Dict]) -> Tuple[int, int]:
    """يحسب (مبلغ المرتجع، ضريبته) لخطوط {sale_item_id, qty}. المبلغ يشمل حصة الخصم والضريبة،
    وبالتراكم يطابق إجمالي الفاتورة بالضبط عند استرجاع كل شيء."""
    items = {r["id"]: r for r in con.execute(
        "SELECT * FROM sale_items WHERE sale_id = ?", (sale["id"],)).fetchall()}
    gross_before = sum(mul_qty(i["price"], i["refunded_qty"]) for i in items.values())
    add = 0
    for ln in lines:
        it = items.get(ln["sale_item_id"])
        if it is None:
            raise ValidationError("صنف غير تابع لهذه الفاتورة")
        q = float(ln["qty"])
        if q <= 0:
            continue
        if q > it["qty"] - it["refunded_qty"] + 1e-9:
            raise ValidationError(f"كمية المرتجع أكبر من المتبقي للصنف: {it['name']}")
        add += mul_qty(it["price"], q)
    subtotal = int(sale["subtotal"])
    after = gross_before + add
    # أجور التوصيل لا تُسترجع مع الأصناف: المبلغ القابل للاسترجاع = الإجمالي - التوصيل
    pool = int(sale["total"]) - int(sale["delivery_fee"] or 0)
    amt = _share(pool, after, subtotal) - _share(pool, gross_before, subtotal)
    tx_ = _share(int(sale["tax"]), after, subtotal) - _share(int(sale["tax"]), gross_before, subtotal)
    return amt, tx_


def refund_partial(user: Dict, sale_id: int, lines: List[Dict], approver_password: str = "",
                   note: str = "") -> int:
    """استرجاع جزئي/كامل. lines: [{sale_item_id, qty, restock(bool)}].
    restock=False للتالف (لا يرجع للمخزون). الكاشير يحتاج موافقة المدير. يرجع رقم عملية المرتجع."""
    require(user.get("role", ""), "sales")
    approved_by = ""
    if user.get("role") != "admin":
        approved_by = _admin_approval(approver_password)
        if approved_by is None:
            raise NeedsApproval("الاسترجاع يحتاج موافقة المدير")
    lines = [l for l in lines if float(l.get("qty") or 0) > 0]
    if not lines:
        raise ValidationError("اختر صنفاً وكمية للاسترجاع")
    with transaction() as tx:
        sale = tx.execute("SELECT * FROM sales WHERE id = ?", (sale_id,)).fetchone()
        if sale is None:
            raise NotFound("الفاتورة غير موجودة")
        if sale["status"] == "refunded":
            raise ValidationError("الفاتورة مسترجعة بالكامل من قبل")
        amount, tax = calc_refund(tx, sale, lines)
        pool = int(sale["total"]) - int(sale["delivery_fee"] or 0)
        if sale["refunded_total"] + amount > pool:
            raise ValidationError("مبلغ المرتجع يتجاوز القابل للاسترجاع من الفاتورة")
        cur = tx.execute(
            "INSERT INTO refunds(sale_id, user_id, approved_by, total, tax, payment_method, note, created_at)"
            " VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (sale_id, user["id"], approved_by or "", amount, tax, sale["payment_method"],
             (note or "").strip(), now_str()))
        refund_id = int(cur.lastrowid)
        # حصة كل سطر من المبلغ: نوزعها بالتراكم لتجمع بالضبط
        items = {r["id"]: r for r in tx.execute("SELECT * FROM sale_items WHERE sale_id = ?", (sale_id,)).fetchall()}
        acc_gross = sum(mul_qty(i["price"], i["refunded_qty"]) for i in items.values())
        paid_so_far = _share(pool, acc_gross, int(sale["subtotal"]))
        for ln in lines:
            it = items[ln["sale_item_id"]]
            q = float(ln["qty"])
            acc_gross += mul_qty(it["price"], q)
            now_cum = _share(pool, acc_gross, int(sale["subtotal"]))
            line_amt = now_cum - paid_so_far
            paid_so_far = now_cum
            restock = 1 if ln.get("restock", True) else 0
            tx.execute(
                "INSERT INTO refund_items(refund_id, sale_item_id, product_id, qty, amount, cost, restock)"
                " VALUES (?, ?, ?, ?, ?, ?, ?)",
                (refund_id, it["id"], it["product_id"], q, line_amt, it["cost"], restock))
            tx.execute("UPDATE sale_items SET refunded_qty = refunded_qty + ? WHERE id = ?", (q, it["id"]))
            if restock and it["product_id"] is not None:
                tx.execute("UPDATE products SET stock = stock + ? WHERE id = ? AND track_stock = 1",
                           (q, it["product_id"]))
                tx.execute(
                    "INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id, created_at)"
                    " VALUES (?, ?, 'refund', ?, ?, ?)", (it["product_id"], q, sale_id, user["id"], now_str()))
        left = tx.execute("SELECT COUNT(*) AS n FROM sale_items WHERE sale_id = ? AND qty - refunded_qty > 1e-9",
                          (sale_id,)).fetchone()["n"]
        old_refunded = int(sale["refunded_total"])
        new_total = old_refunded + amount
        if left == 0:
            new_total = pool  # كل الأصناف رجعت: يطابق القابل للاسترجاع بالضبط
            tx.execute("UPDATE refunds SET total = ? WHERE id = ?",
                       (new_total - old_refunded, refund_id))
            status = "refunded"
        else:
            status = "partial"
        # عكس الولاء وبطاقة الهدية بنسبة المسترجع (تراكمي دقيق عند الاسترجاع الكامل)
        from modules.customers import loyalty as loyalty_mod
        if sale["customer_id"] and pool > 0:
            frac_old = old_refunded / pool
            frac_new = new_total / pool
            if sale["points_redeemed"]:
                back = int(float(sale["points_redeemed"]) * frac_new + 0.5) \
                       - int(float(sale["points_redeemed"]) * frac_old + 0.5)
                if back > 0:
                    loyalty_mod.restore_points_tx(tx, sale["customer_id"], back)
            if sale["points_earned"]:
                rev = int(float(sale["points_earned"]) * frac_new + 0.5) \
                      - int(float(sale["points_earned"]) * frac_old + 0.5)
                if rev > 0:
                    loyalty_mod.reverse_points_tx(tx, sale["customer_id"], rev)
        if sale["payment_method"] == "gift" and sale["gift_card_code"]:
            loyalty_mod.credit_card_tx(tx, sale["gift_card_code"], new_total - old_refunded)
        tx.execute("UPDATE sales SET status = ?, refunded_total = ?, refunded_at = ? WHERE id = ?",
                   (status, new_total, now_str(), sale_id))
        log_action_tx(tx, user["id"], "refund",
                      f"استرجاع فاتورة {sale['invoice_no']} ({'كامل' if status == 'refunded' else 'جزئي'})"
                      f" بمبلغ {new_total - int(sale['refunded_total'])} ملّيم"
                      + (f" بموافقة {approved_by}" if approved_by else ""))
    return refund_id


def refund_sale(user: Dict, sale_id: int, approver_password: str = "") -> int:
    """استرجاع كل المتبقي من الفاتورة وإرجاعه للمخزون."""
    lines = [{"sale_item_id": r["id"], "qty": r["remaining"], "restock": True}
             for r in refundable_lines(sale_id) if r["remaining"] > 1e-9]
    return refund_partial(user, sale_id, lines, approver_password)


def undo_last_invoice(user: Dict, approver_password: str = "") -> int:
    """يلغي آخر فاتورة غير مسترجعة بالكامل. يرجع رقم الفاتورة الملغاة."""
    require(user.get("role", ""), "sales")
    if user.get("role") != "admin" and _admin_approval(approver_password) is None:
        raise NeedsApproval("إلغاء آخر فاتورة يحتاج موافقة المدير")
    row = get_connection().execute(
        "SELECT id, invoice_no FROM sales WHERE status IN ('completed','partial')"
        " ORDER BY id DESC LIMIT 1").fetchone()
    if row is None:
        raise NotFound("لا توجد فاتورة لإلغائها")
    refund_sale(user, int(row["id"]), approver_password)
    return int(row["invoice_no"])


def search_sales(query: str = "", limit: int = 100, refundable_only: bool = False) -> List[Dict]:
    """بحث الفواتير برقم الفاتورة (أو آخر الفواتير لو الاستعلام فارغ)."""
    sql = ("SELECT s.*, u.username AS cashier FROM sales s LEFT JOIN users u ON u.id = s.user_id")
    cond, args = [], []
    q = (query or "").strip().lstrip("#")
    if q:
        if not q.isdigit():
            raise ValidationError("اكتب رقم الفاتورة أرقاماً فقط")
        cond.append("CAST(s.invoice_no AS TEXT) LIKE ?")
        args.append(f"%{q}%")
    if refundable_only:
        cond.append("s.status IN ('completed','partial')")
    if cond:
        sql += " WHERE " + " AND ".join(cond)
    sql += " ORDER BY s.id DESC LIMIT ?"
    args.append(limit)
    return [dict(r) for r in get_connection().execute(sql, args).fetchall()]


def preview_sale_total(user: Dict, cart: Cart, discount: int = 0, customer_id=None,
                       fulfillment: str = "none", delivery_fee: int = 0,
                       points_to_redeem: float = 0, apply_promos: bool = True) -> int:
    """الإجمالي النهائي المتوقع قبل التسجيل (قراءة فقط، بدون أي كتابة).
    يطابق حساب process_sale: أسعار فعلية + خصم + ضريبة + رسوم توصيل − قيمة نقاط."""
    require(user.get("role", ""), "sales")
    if len(cart) == 0:
        return 0
    delivery_fee = max(0, int(delivery_fee or 0)) if fulfillment == "delivery" else 0
    priced = _price_cart(user, cart, max(0, int(discount or 0)), customer_id, apply_promos)
    total_final = priced["total"] + delivery_fee
    if customer_id and points_to_redeem:
        from modules.customers import loyalty
        have = loyalty.balance(customer_id)
        use = min(float(points_to_redeem or 0), float(have or 0))
        value = loyalty.redeem_value(use)
        if value > total_final:
            pv = loyalty.point_value_m()
            if pv > 0:
                use = int(total_final // pv)
                value = loyalty.redeem_value(use)
        total_final -= value
    return total_final


def get_sale_with_items(sale_id: int) -> Dict:
    con = get_connection()
    sale = con.execute(
        "SELECT s.*, u.username AS cashier, c.name AS customer_name, c.phone AS customer_phone,"
        " c.wa_user AS customer_wa_user"
        " FROM sales s LEFT JOIN users u ON u.id = s.user_id"
        " LEFT JOIN customers c ON c.id = s.customer_id WHERE s.id = ?", (sale_id,)).fetchone()
    if sale is None:
        raise NotFound("الفاتورة غير موجودة")
    items = con.execute("SELECT * FROM sale_items WHERE sale_id = ?", (sale_id,)).fetchall()
    result = dict(sale)
    result["items"] = [dict(i) for i in items]
    result["refunds"] = [dict(r) for r in con.execute(
        "SELECT * FROM refunds WHERE sale_id = ? ORDER BY id", (sale_id,)).fetchall()]
    return result


def list_open_fulfillment() -> List[Dict]:
    """فواتير الاستلام/التوصيل غير المكتملة."""
    return [dict(r) for r in get_connection().execute(
        "SELECT id, invoice_no, total, fulfillment, fulfillment_status, created_at"
        " FROM sales WHERE fulfillment != 'none' AND fulfillment_status != 'done'"
        " AND status = 'completed' ORDER BY id DESC LIMIT 100").fetchall()]


def set_fulfillment_status(actor: Dict, sale_id: int, status: str) -> None:
    require((actor or {}).get("role", ""), "sales")
    if status not in ("pending", "ready", "done"):
        raise ValidationError("حالة التسليم غير صحيحة")
    with transaction() as tx:
        cur = tx.execute(
            "UPDATE sales SET fulfillment_status = ? WHERE id = ? AND fulfillment != 'none'",
            (status, sale_id))
        if cur.rowcount == 0:
            raise NotFound("الفاتورة غير موجودة أو ليست استلام/توصيل")
        log_action_tx(tx, actor["id"], "fulfillment", f"فاتورة {sale_id} → {status}")
