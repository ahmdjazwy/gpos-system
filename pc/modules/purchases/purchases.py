# -*- coding: utf-8 -*-
"""فواتير الشراء: تسجيل ورد بضاعة.

نفس قاعدة البيع الهندسية: فاتورة الشراء وزيادة المخزون وحركة المخزون
تتم داخل Database Transaction واحدة.
"""
from typing import Dict, List, Tuple

from core.exceptions import NotFound, ValidationError
from core.money import mul_qty
from core.permissions import require
from database.db_connector import transaction
from database.db_initializer import log_action_tx, now_str


def _validate_items(tx, items: List[Dict]) -> List[Dict]:
    """يتحقق من الأصناف ويثبت بيانات كل سطر داخل المعاملة."""
    if not items:
        raise ValidationError("فاتورة الشراء بدون أصناف")
    lines = []
    for item in items:
        qty = float(item.get("qty") or 0)
        cost = int(item.get("cost") or 0)
        if qty <= 0:
            raise ValidationError("الكمية لازم تكون أكبر من صفر")
        if cost < 0:
            raise ValidationError("سعر التكلفة لا يكون سالباً")
        row = tx.execute(
            "SELECT id, name, is_active FROM products WHERE id = ?",
            (int(item["product_id"]),),
        ).fetchone()
        if row is None or not row["is_active"]:
            raise NotFound(f"الصنف غير موجود: {item.get('product_id')}")
        lines.append({"product_id": row["id"], "name": row["name"],
                      "qty": qty, "cost": cost})
    return lines


def create_purchase(actor: Dict, items: List[Dict], supplier_id=None,
                    paid: int = 0, notes: str = "", pay_method: str = "cash",
                    po_id=None) -> Tuple[int, int]:
    """يسجل فاتورة شراء ويرفع المخزون في معاملة واحدة. يرجع (purchase_id, purchase_no)."""
    require((actor or {}).get("role", ""), "purchases")
    paid = max(0, int(paid or 0))
    if pay_method not in ("cash", "card", "wallet"):
        raise ValidationError("طريقة دفع المورد غير صحيحة")

    with transaction() as tx:
        return _create_purchase_tx(tx, actor, items, supplier_id, paid,
                                   notes, pay_method, po_id)


def _create_purchase_tx(tx, actor: Dict, items: List[Dict], supplier_id=None,
                    paid: int = 0, notes: str = "", pay_method: str = "cash",
                    po_id=None) -> Tuple[int, int]:
    """جسم إنشاء فاتورة الشراء داخل معاملة جاهزة (يستخدمه استلام أمر الشراء
    ليدمج الاستلام والفاتورة وتحديث الأمر في معاملة واحدة)."""
    paid = max(0, int(paid or 0))
    lines = _validate_items(tx, items)
    total = sum(mul_qty(l["cost"], l["qty"]) for l in lines)
    paid = min(paid, total)

    seq_row = tx.execute("SELECT value FROM settings WHERE key = 'purchase_seq'").fetchone()
    purchase_no = int(seq_row["value"]) if seq_row else 1
    tx.execute("UPDATE settings SET value = ? WHERE key = 'purchase_seq'",
               (str(purchase_no + 1),))

    cur = tx.execute(
        "INSERT INTO purchases(purchase_no, supplier_id, user_id, total, paid,"
        " status, notes, created_at, pay_method, po_id) VALUES (?, ?, ?, ?, ?, 'received', ?, ?, ?, ?)",
        (purchase_no, supplier_id, actor["id"], total, paid,
         (notes or "").strip(), now_str(), pay_method, po_id),
    )
    purchase_id = int(cur.lastrowid)

    for line in lines:
        tx.execute(
            "INSERT INTO purchase_items(purchase_id, product_id, name, cost, qty)"
            " VALUES (?, ?, ?, ?, ?)",
            (purchase_id, line["product_id"], line["name"], line["cost"], line["qty"]),
        )
        tx.execute(
            "UPDATE products SET stock = stock + ?, cost = ? WHERE id = ?",
            (line["qty"], line["cost"], line["product_id"]),
        )
        tx.execute(
            "INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id,"
            " created_at) VALUES (?, ?, 'purchase', ?, ?, ?)",
            (line["product_id"], line["qty"], purchase_id, actor["id"], now_str()),
        )

    log_action_tx(tx, actor.get("id"), "purchase_create",
                  f"فاتورة شراء #{purchase_no} بإجمالي {total} ملّيم")
    return purchase_id, purchase_no


def cancel_purchase(actor: Dict, purchase_id: int) -> None:
    """يلغي فاتورة شراء ويرجع الكميات من المخزون في معاملة واحدة."""
    require((actor or {}).get("role", ""), "purchases")
    with transaction() as tx:
        purchase = tx.execute(
            "SELECT * FROM purchases WHERE id = ?", (purchase_id,)).fetchone()
        if purchase is None:
            raise NotFound("فاتورة الشراء غير موجودة")
        if purchase["status"] == "cancelled":
            raise ValidationError("الفاتورة ملغاة من قبل")
        items = tx.execute(
            "SELECT * FROM purchase_items WHERE purchase_id = ?", (purchase_id,)).fetchall()
        for item in items:
            if item["product_id"] is None:
                continue
            row = tx.execute("SELECT stock FROM products WHERE id = ?",
                             (item["product_id"],)).fetchone()
            if row is not None and row["stock"] < item["qty"]:
                raise ValidationError(
                    f"لا يمكن الإلغاء: مخزون «{item['name']}» أقل من كمية الفاتورة")
        for item in items:
            if item["product_id"] is None:
                continue
            tx.execute("UPDATE products SET stock = stock - ? WHERE id = ?",
                       (item["qty"], item["product_id"]))
            tx.execute(
                "INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id,"
                " created_at) VALUES (?, ?, 'purchase_cancel', ?, ?, ?)",
                (item["product_id"], -item["qty"], purchase_id, actor["id"], now_str()),
            )
        tx.execute("UPDATE purchases SET status = 'cancelled', cancelled_at = ? WHERE id = ?",
                   (now_str(), purchase_id))
        log_action_tx(tx, actor.get("id"), "purchase_cancel",
                      f"فاتورة شراء #{purchase['purchase_no']}")
