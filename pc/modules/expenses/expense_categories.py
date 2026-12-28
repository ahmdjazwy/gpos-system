# -*- coding: utf-8 -*-
"""تصنيفات المصروفات."""
from typing import Dict, List

from core.exceptions import ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction


def list_categories() -> List[str]:
    return [r["name"] for r in get_connection().execute(
        "SELECT name FROM expense_categories ORDER BY id").fetchall()]


def add_category(actor: Dict, name: str) -> None:
    require((actor or {}).get("role", ""), "expenses")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم التصنيف مطلوب")
    with transaction() as tx:
        tx.execute("INSERT OR IGNORE INTO expense_categories(name) VALUES (?)", (name,))
