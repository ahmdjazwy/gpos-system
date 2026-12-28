# -*- coding: utf-8 -*-
"""الفواتير المعلّقة: تعليق سلة البيع واسترجاعها لاحقاً (زبون رجع يكمل أو نسي محفظته).

التعليق يحفظ السلة بأسعارها لحظة التعليق، بدون أي أثر على المخزون أو الحسابات.
الاسترجاع يرجّع السلة زي ما كانت ويمسح سطر التعليق في نفس المعاملة.
"""
from typing import Dict, List, Optional

from core.exceptions import NotFound, ValidationError
from core.money import mul_qty
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str
from modules.sales.cart import Cart


def hold(actor: Dict, cart: Cart, customer_id: Optional[int] = None,
         label: str = "") -> int:
    """يعلّق السلة الحالية ويرجع رقم التعليق."""
    if len(cart) == 0:
        raise ValidationError("السلة فاضية، ما فيه شي نعلّقه")
    with transaction() as tx:
        cur = tx.execute(
            "INSERT INTO held_carts(user_id, customer_id, label, created_at) VALUES (?, ?, ?, ?)",
            (actor["id"], customer_id, (label or "").strip()[:60], now_str()))
        held_id = int(cur.lastrowid)
        for line in cart.lines:
            tx.execute(
                "INSERT INTO held_cart_items(held_id, product_id, name, price, cost, qty, note, is_open)"
                " VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                (held_id, line.get("product_id"), line["name"], int(line["price"]),
                 int(line.get("cost") or 0), float(line["qty"]), line.get("note", ""),
                 1 if line.get("open") else 0))
        log_action_tx(tx, actor["id"], "hold_cart",
                      f"تعليق فاتورة ({len(cart)} سطر) {label or ''}".strip())
    return held_id


def list_held(limit: int = 60) -> List[Dict]:
    """كل الفواتير المعلّقة، الأحدث أولاً، مع إجمالي كل واحدة."""
    rows = get_connection().execute(
        "SELECT h.id, h.label, h.created_at, h.customer_id, u.username AS cashier,"
        " c.name AS customer_name FROM held_carts h"
        " LEFT JOIN users u ON u.id = h.user_id"
        " LEFT JOIN customers c ON c.id = h.customer_id"
        " ORDER BY h.id DESC LIMIT ?", (int(limit),)).fetchall()
    out = []
    for r in rows:
        items = get_connection().execute(
            "SELECT name, price, qty, is_open FROM held_cart_items WHERE held_id = ?",
            (r["id"],)).fetchall()
        total = sum(mul_qty(i["price"], i["qty"]) for i in items)
        out.append({**dict(r), "items": len(items), "total": int(total),
                    "summary": "، ".join(f"{i['name']} ×{i['qty']:g}" for i in items[:3])
                    + (" …" if len(items) > 3 else "")})
    return out


def count() -> int:
    return int(get_connection().execute("SELECT COUNT(*) AS n FROM held_carts").fetchone()["n"])


def load_into(actor: Dict, held_id: int, cart: Cart) -> None:
    """يرجّع الفاتورة المعلّقة إلى السلة الحالية ويمسح التعليق."""
    con = get_connection()
    head = con.execute("SELECT * FROM held_carts WHERE id = ?", (held_id,)).fetchone()
    if head is None:
        raise NotFound("الفاتورة المعلّقة غير موجودة")
    items = con.execute("SELECT * FROM held_cart_items WHERE held_id = ? ORDER BY id",
                        (held_id,)).fetchall()
    with transaction() as tx:
        tx.execute("DELETE FROM held_carts WHERE id = ?", (held_id,))
        tx.execute("DELETE FROM held_cart_items WHERE held_id = ?", (held_id,))
        log_action_tx(tx, actor["id"], "restore_held_cart", f"استرجاع فاتورة معلّقة رقم {held_id}")
    cart.clear()
    for i in items:
        cart.lines.append({
            "product_id": i["product_id"],
            "name": i["name"],
            "price": int(i["price"]),
            "cost": int(i["cost"]),
            "qty": float(i["qty"]),
            "note": i["note"] or "",
            **({"open": True} if i["is_open"] else {}),
        })


def discard(actor: Dict, held_id: int) -> None:
    """يحذف فاتورة معلّقة بدون استرجاع."""
    con = get_connection()
    if con.execute("SELECT id FROM held_carts WHERE id = ?", (held_id,)).fetchone() is None:
        raise NotFound("الفاتورة المعلّقة غير موجودة")
    with transaction() as tx:
        tx.execute("DELETE FROM held_carts WHERE id = ?", (held_id,))
        tx.execute("DELETE FROM held_cart_items WHERE held_id = ?", (held_id,))
        log_action_tx(tx, actor["id"], "discard_held_cart", f"حذف فاتورة معلّقة رقم {held_id}")
