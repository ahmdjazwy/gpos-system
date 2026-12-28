# -*- coding: utf-8 -*-
"""تشغيلات الصلاحية (batches): استلام بتشغيلة وتاريخ انتهاء، والبيع يخصم FEFO
(الأقرب انتهاءً أولاً) تلقائياً للأصناف المتتبعة الصلاحية."""
from datetime import date, timedelta
from typing import Dict, List, Tuple

from core.exceptions import InsufficientStock, ValidationError
from database.db_connector import get_connection
from database.db_initializer import now_str


def add_batch_tx(tx, product_id: int, qty: float, cost: int = 0,
                 batch_no: str = "", expiry_date: str = "", purchase_id=None) -> int:
    qty = float(qty)
    if qty <= 0:
        raise ValidationError("كمية التشغيلة لازم تكون أكبر من صفر")
    expiry_date = (expiry_date or "").strip()
    if expiry_date:
        try:
            date.fromisoformat(expiry_date)
        except ValueError:
            raise ValidationError("تاريخ الانتهاء يكون بصيغة YYYY-MM-DD")
    cur = tx.execute(
        "INSERT INTO batches(product_id, batch_no, expiry_date, qty, cost, purchase_id, created_at)"
        " VALUES (?, ?, ?, ?, ?, ?, ?)",
        (product_id, (batch_no or "").strip(), expiry_date, qty, int(cost or 0),
         purchase_id, now_str()))
    return int(cur.lastrowid)


def deduct_fefo_tx(tx, product_id: int, qty: float) -> List[Tuple[int, float]]:
    """يخصم الكمية من التشغيلات الأقرب انتهاءً (FEFO). يرجع [(batch_id, qty)]."""
    remaining = float(qty)
    taken: List[Tuple[int, float]] = []
    rows = tx.execute(
        "SELECT id, qty FROM batches WHERE product_id = ? AND qty > 0"
        " ORDER BY CASE WHEN expiry_date = '' THEN 1 ELSE 0 END, expiry_date, id",
        (product_id,)).fetchall()
    for r in rows:
        if remaining <= 1e-9:
            break
        take = min(remaining, r["qty"])
        tx.execute("UPDATE batches SET qty = qty - ? WHERE id = ?", (take, r["id"]))
        taken.append((r["id"], take))
        remaining -= take
    if remaining > 1e-9:
        raise InsufficientStock(f"تشغيلات الصنف {product_id}", remaining)
    return taken


def batches_for(product_id: int, include_empty: bool = False) -> List[Dict]:
    sql = "SELECT * FROM batches WHERE product_id = ?"
    if not include_empty:
        sql += " AND qty > 0"
    sql += (" ORDER BY CASE WHEN expiry_date = '' THEN 1 ELSE 0 END, expiry_date, id")
    return [dict(r) for r in get_connection().execute(sql, (product_id,)).fetchall()]


def expiring_soon(days: int = 30) -> List[Dict]:
    """الأصناف اللي عندها تشغيلات تنتهي خلال N يوم (أو منتهية)."""
    limit = (date.today() + timedelta(days=days)).isoformat()
    return [dict(r) for r in get_connection().execute(
        "SELECT b.*, p.name AS product_name FROM batches b JOIN products p ON p.id = b.product_id"
        " WHERE b.qty > 0 AND b.expiry_date != '' AND b.expiry_date <= ?"
        " ORDER BY b.expiry_date", (limit,)).fetchall()]
