# -*- coding: utf-8 -*-
"""إدارة تصنيفات المنتجات."""
from typing import List, Dict

from core.exceptions import ValidationError
from database.db_connector import get_connection, transaction


def list_categories() -> List[Dict]:
    rows = get_connection().execute("SELECT id, name FROM categories ORDER BY name").fetchall()
    return [dict(r) for r in rows]


def category_names() -> List[str]:
    return [c["name"] for c in list_categories()]


def add_category(name: str) -> int:
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم التصنيف مطلوب")
    with transaction() as tx:
        row = tx.execute("SELECT id FROM categories WHERE name = ?", (name,)).fetchone()
        if row:
            return int(row["id"])
        cur = tx.execute("INSERT INTO categories(name) VALUES (?)", (name,))
    return int(cur.lastrowid)


def get_or_create_category(name: str) -> int:
    return add_category(name)
