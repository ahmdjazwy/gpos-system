# -*- coding: utf-8 -*-
"""سجل مشتريات العميل."""
from typing import Dict, List

from database.db_connector import get_connection


def customer_sales(customer_id: int, limit: int = 100) -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT s.*, u.username FROM sales s LEFT JOIN users u ON u.id = s.user_id"
        " WHERE s.customer_id = ? ORDER BY s.id DESC LIMIT ?",
        (customer_id, limit)).fetchall()]


def customer_totals(customer_id: int) -> Dict:
    row = get_connection().execute(
        "SELECT COUNT(*) AS invoices, COALESCE(SUM(total), 0) AS total"
        " FROM sales WHERE customer_id = ? AND status = 'completed'",
        (customer_id,)).fetchone()
    return {"invoices": int(row["invoices"]), "total": int(row["total"])}
