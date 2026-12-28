# -*- coding: utf-8 -*-
"""أوامر الشراء (PO): طلب للمورد، ثم استلام كامل أو جزئي يحوّله لفاتورة شراء فعلية.
الاستلام يدعم تشغيلات الصلاحية للأصناف المتتبعة."""
from typing import Dict, List, Tuple

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str
from modules.purchases.purchases import _create_purchase_tx


def create_po(actor: Dict, supplier_id, items: List[Dict], notes: str = "") -> Tuple[int, int]:
    """ينشئ أمر شراء. items: [{product_id, qty, cost}]. يرجع (po_id, po_no)."""
    require((actor or {}).get("role", ""), "purchases")
    if not items:
        raise ValidationError("أمر الشراء بدون أصناف")
    with transaction() as tx:
        seq = tx.execute("SELECT value FROM settings WHERE key = 'po_seq'").fetchone()
        po_no = int(seq["value"]) if seq else 1
        tx.execute("UPDATE settings SET value = ? WHERE key = 'po_seq'", (str(po_no + 1),))
        cur = tx.execute(
            "INSERT INTO purchase_orders(po_no, supplier_id, user_id, notes, created_at)"
            " VALUES (?, ?, ?, ?, ?)",
            (po_no, supplier_id, actor["id"], (notes or "").strip(), now_str()))
        po_id = int(cur.lastrowid)
        for it in items:
            qty = float(it.get("qty") or 0)
            cost = int(it.get("cost") or 0)
            if qty <= 0:
                raise ValidationError("كمية السطر لازم تكون أكبر من صفر")
            row = tx.execute("SELECT name FROM products WHERE id = ? AND is_active = 1",
                             (int(it["product_id"]),)).fetchone()
            if row is None:
                raise NotFound(f"الصنف غير موجود: {it.get('product_id')}")
            tx.execute(
                "INSERT INTO purchase_order_items(po_id, product_id, name, qty, cost)"
                " VALUES (?, ?, ?, ?, ?)",
                (po_id, int(it["product_id"]), row["name"], qty, cost))
        log_action_tx(tx, actor["id"], "po_create", f"أمر شراء #{po_no}")
    return po_id, po_no


def get_po(po_id: int) -> Dict:
    po = get_connection().execute("SELECT * FROM purchase_orders WHERE id = ?", (po_id,)).fetchone()
    if po is None:
        raise NotFound("أمر الشراء غير موجود")
    out = dict(po)
    out["items"] = [dict(r) for r in get_connection().execute(
        "SELECT * FROM purchase_order_items WHERE po_id = ?", (po_id,)).fetchall()]
    return out


def list_pos(status: str = "") -> List[Dict]:
    sql = ("SELECT p.*, s.name AS supplier_name FROM purchase_orders p"
           " LEFT JOIN suppliers s ON s.id = p.supplier_id")
    args: tuple = ()
    if status:
        sql += " WHERE p.status = ?"
        args = (status,)
    sql += " ORDER BY p.id DESC"
    return [dict(r) for r in get_connection().execute(sql, args).fetchall()]


def receive(actor: Dict, po_id: int, receipts: List[Dict], paid: int = 0,
            pay_method: str = "cash", notes: str = "") -> Tuple[int, int]:
    """يستلم كميات من أمر الشراء. receipts: [{item_id, qty, batch_no?, expiry_date?}].
    ينشئ فاتورة شراء فعلية مربوطة بالأمر ويحدّث المخزون والتشغيلات وسطور الأمر
    كلها داخل معاملة واحدة. يرجع (purchase_id, purchase_no)."""
    require((actor or {}).get("role", ""), "purchases")
    po = get_po(po_id)
    if po["status"] in ("received", "cancelled"):
        raise ValidationError("أمر الشراء مقفل")
    by_item = {it["id"]: it for it in po["items"]}
    lines = []
    for r in receipts:
        item = by_item.get(int(r.get("item_id") or 0))
        if item is None:
            raise NotFound("سطر الاستلام غير موجود في أمر الشراء")
        qty = float(r.get("qty") or 0)
        if qty <= 0:
            continue
        remaining = item["qty"] - item["received_qty"]
        if qty > remaining + 1e-9:
            raise ValidationError(f"الكمية المستلمة من «{item['name']}» أكبر من المتبقي ({remaining:g})")
        lines.append({"item_id": item["id"], "product_id": item["product_id"],
                      "qty": qty, "cost": item["cost"],
                      "batch_no": r.get("batch_no", ""), "expiry_date": r.get("expiry_date", "")})
    if not lines:
        raise ValidationError("ما في كميات للاستلام")

    with transaction() as tx:
        purchase_id, purchase_no = _create_purchase_tx(
            tx, actor, lines, supplier_id=po["supplier_id"], paid=paid,
            notes=notes or f"استلام أمر شراء #{po['po_no']}",
            pay_method=pay_method, po_id=po_id)
        for line in lines:
            tx.execute(
                "UPDATE purchase_order_items SET received_qty = received_qty + ?"
                " WHERE id = ?",
                (line["qty"], line["item_id"]))
            tracked = tx.execute("SELECT track_expiry FROM products WHERE id = ?",
                                 (line["product_id"],)).fetchone()
            if line["batch_no"] or line["expiry_date"] or (tracked and tracked["track_expiry"]):
                from modules.inventory.batches import add_batch_tx
                add_batch_tx(tx, line["product_id"], line["qty"], line["cost"],
                             line["batch_no"], line["expiry_date"], purchase_id)
        rows = tx.execute(
            "SELECT qty, received_qty FROM purchase_order_items WHERE po_id = ?", (po_id,)).fetchall()
        done = all(r["received_qty"] >= r["qty"] - 1e-9 for r in rows)
        any_recv = any(r["received_qty"] > 1e-9 for r in rows)
        tx.execute("UPDATE purchase_orders SET status = ?, closed_at = ? WHERE id = ?",
                   ("received" if done else ("partial" if any_recv else "open"),
                    now_str() if done else None, po_id))
        log_action_tx(tx, actor["id"], "po_receive",
                      f"أمر شراء #{po['po_no']} -> فاتورة شراء #{purchase_no}")
    return purchase_id, purchase_no


def draft_from_low_stock(actor: Dict) -> Tuple[int, int, int]:
    """ينشئ مسودة أمر شراء تلقائية من الأصناف الناقصة (تحت حد التنبيه)،
    باستثناء اللي لها أمر مفتوح. الكمية المقترحة ترفع المخزون لضعف الحد.
    يرجع (po_id, po_no, عدد الأصناف)."""
    require((actor or {}).get("role", ""), "purchases")
    from modules.inventory.product_manager import low_stock_items
    from database.db_initializer import get_setting
    try:
        limit = float(get_setting("low_stock_threshold", "5") or 5)
    except ValueError:
        limit = 5.0
    low = low_stock_items()
    if not low:
        raise ValidationError("ما في أصناف ناقصة تحت حد التنبيه")
    in_open = {r["product_id"] for r in get_connection().execute(
        "SELECT DISTINCT i.product_id FROM purchase_order_items i"
        " JOIN purchase_orders p ON p.id = i.po_id WHERE p.status IN ('open','partial')"
        " AND i.qty - i.received_qty > 1e-9").fetchall()}
    items = []
    for pr in low:
        if pr["id"] in in_open:
            continue
        qty = max(2 * limit - float(pr["stock"]), 1.0)
        items.append({"product_id": pr["id"], "qty": qty, "cost": int(pr["cost"] or 0)})
    if not items:
        raise ValidationError("الأصناف الناقصة كلها لها أوامر شراء مفتوحة")
    po_id, po_no = create_po(actor, None, items,
                             notes="مسودة تلقائية من النواقص (حد التنبيه %g)" % limit)
    return po_id, po_no, len(items)


def cancel_po(actor: Dict, po_id: int) -> None:
    require((actor or {}).get("role", ""), "purchases")
    with transaction() as tx:
        row = tx.execute("SELECT status, po_no FROM purchase_orders WHERE id = ?", (po_id,)).fetchone()
        if row is None:
            raise NotFound("أمر الشراء غير موجود")
        if row["status"] == "received":
            raise ValidationError("أمر الشراء مستلم بالكامل، لا ينلغي")
        tx.execute("UPDATE purchase_orders SET status = 'cancelled', closed_at = ? WHERE id = ?",
                   (now_str(), po_id))
        log_action_tx(tx, actor["id"], "po_cancel", f"أمر شراء #{row['po_no']}")
