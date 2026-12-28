# -*- coding: utf-8 -*-
"""حركة المخزون: تعديل يدوي موثق، وتنبيهات النقص."""
from typing import List, Dict

from core.exceptions import NotFound, ValidationError
from database.db_connector import get_connection, transaction
from database.db_initializer import now_str


def adjust_stock(product_id: int, change, reason: str, user_id=None) -> None:
    """إضافة/خصم كمية مع تسجيل الحركة في معاملة واحدة."""
    change = float(change)
    if change == 0:
        raise ValidationError("الكمية صفر")
    with transaction() as tx:
        row = tx.execute("SELECT id, stock, track_stock FROM products WHERE id = ?",
                         (product_id,)).fetchone()
        if row is None:
            raise NotFound("الصنف غير موجود")
        new_stock = row["stock"] + change
        if row["track_stock"] and new_stock < 0:
            raise ValidationError("الكمية تصبح أقل من صفر")
        tx.execute("UPDATE products SET stock = ? WHERE id = ?", (new_stock, product_id))
        tx.execute(
            "INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id, created_at)"
            " VALUES (?, ?, ?, NULL, ?, ?)",
            (product_id, change, reason.strip() or "تعديل يدوي", user_id, now_str()),
        )


def low_stock_products(threshold: float) -> List[Dict]:
    rows = get_connection().execute(
        "SELECT p.*, c.name AS category_name FROM products p"
        " LEFT JOIN categories c ON c.id = p.category_id"
        " WHERE p.is_active = 1 AND p.track_stock = 1 AND p.stock <= ?"
        " ORDER BY p.stock",
        (float(threshold),),
    ).fetchall()
    return [dict(r) for r in rows]


def stock_movements_for(product_id: int, limit: int = 50) -> List[Dict]:
    rows = get_connection().execute(
        "SELECT m.*, u.username FROM stock_movements m"
        " LEFT JOIN users u ON u.id = m.user_id"
        " WHERE m.product_id = ? ORDER BY m.id DESC LIMIT ?",
        (product_id, limit),
    ).fetchall()
    return [dict(r) for r in rows]
