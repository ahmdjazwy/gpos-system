# -*- coding: utf-8 -*-
"""تقارير المخزون (استعلامات فقط)."""
from typing import Dict, List

from database.db_connector import get_connection


def stock_value() -> Dict:
    """قيمة المخزون الحالية بالتكلفة وبالبيع."""
    from core.money import mul_qty
    rows = get_connection().execute(
        "SELECT stock, cost, price FROM products WHERE is_active = 1 AND track_stock = 1").fetchall()
    return {"at_cost": sum(mul_qty(r["cost"], r["stock"]) for r in rows),
            "at_price": sum(mul_qty(r["price"], r["stock"]) for r in rows)}


def low_stock(threshold: float) -> List[Dict]:
    rows = get_connection().execute(
        "SELECT name, stock FROM products"
        " WHERE is_active = 1 AND track_stock = 1 AND stock <= ? ORDER BY stock",
        (float(threshold),),
    ).fetchall()
    return [dict(r) for r in rows]
