# -*- coding: utf-8 -*-
"""سجل فواتير الشراء."""
from typing import Dict, List

from database.db_connector import get_connection


def list_purchases(limit: int = 200) -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT p.*, s.name AS supplier_name, u.username"
        " FROM purchases p"
        " LEFT JOIN suppliers s ON s.id = p.supplier_id"
        " LEFT JOIN users u ON u.id = p.user_id"
        " ORDER BY p.id DESC LIMIT ?", (limit,)).fetchall()]


def purchase_details(purchase_id: int) -> Dict:
    purchase = get_connection().execute(
        "SELECT p.*, s.name AS supplier_name, u.username"
        " FROM purchases p"
        " LEFT JOIN suppliers s ON s.id = p.supplier_id"
        " LEFT JOIN users u ON u.id = p.user_id WHERE p.id = ?", (purchase_id,)).fetchone()
    if purchase is None:
        return {}
    items = get_connection().execute(
        "SELECT *, CAST(ROUND(cost * qty) AS INTEGER) AS line_total FROM purchase_items WHERE purchase_id = ?",
        (purchase_id,)).fetchall()
    return {"purchase": dict(purchase), "items": [dict(i) for i in items]}


def supplier_balance(supplier_id: int) -> int:
    """المتبقي للمورد (إجمالي الفواتير الناقص المدفوع)."""
    row = get_connection().execute(
        "SELECT COALESCE(SUM(total - paid), 0) AS due FROM purchases"
        " WHERE supplier_id = ? AND status = 'received'", (supplier_id,)).fetchone()
    return int(row["due"] or 0)
