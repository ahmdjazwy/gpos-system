# -*- coding: utf-8 -*-
"""المصروفات: تسجيل وحذف واستعلام (للمدير فقط)."""
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str
from modules.sales.sales_history import period_start


def add_expense(actor: Dict, category: str, amount, notes: str = "") -> int:
    require((actor or {}).get("role", ""), "expenses")
    try:
        amount = int(amount)
    except (TypeError, ValueError):
        raise ValidationError("مبلغ المصروف غير صحيح")
    if amount <= 0:
        raise ValidationError("مبلغ المصروف لازم يكون أكبر من صفر")
    category = (category or "").strip() or "أخرى"
    with transaction() as tx:
        cur = tx.execute(
            "INSERT INTO expenses(category, amount, notes, user_id, created_at)"
            " VALUES (?, ?, ?, ?, ?)",
            (category, amount, (notes or "").strip(), actor["id"], now_str()))
        expense_id = int(cur.lastrowid)
        log_action_tx(tx, actor.get("id"), "expense_add", f"{category}: {amount} ملّيم")
    return expense_id


def delete_expense(actor: Dict, expense_id: int) -> None:
    require((actor or {}).get("role", ""), "expenses")
    with transaction() as tx:
        row = tx.execute("SELECT * FROM expenses WHERE id = ?", (expense_id,)).fetchone()
        if row is None:
            raise NotFound("المصروف غير موجود")
        tx.execute("DELETE FROM expenses WHERE id = ?", (expense_id,))
        log_action_tx(tx, actor.get("id"), "expense_delete",
                      f"{row['category']}: {row['amount']} ملّيم")


def list_expenses(period: str = "30d", limit: int = 500) -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT e.*, u.username FROM expenses e LEFT JOIN users u ON u.id = e.user_id"
        " WHERE e.created_at >= ? ORDER BY e.id DESC LIMIT ?",
        (period_start(period), limit)).fetchall()]


def total_expenses(period: str = "30d") -> int:
    row = get_connection().execute(
        "SELECT COALESCE(SUM(amount), 0) AS t FROM expenses WHERE created_at >= ?",
        (period_start(period),)).fetchone()
    return int(row["t"])


def expenses_by_category(period: str = "30d") -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT category, COUNT(*) AS n, SUM(amount) AS total FROM expenses"
        " WHERE created_at >= ? GROUP BY category ORDER BY total DESC",
        (period_start(period),)).fetchall()]
