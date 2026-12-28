# -*- coding: utf-8 -*-
"""أسماء خدمات المحفظة الإلكترونية (يعدلها المدير)."""
from typing import Dict, List

from core.exceptions import ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx


def list_services(active_only: bool = True) -> List[Dict]:
    sql = "SELECT * FROM wallet_services" + (" WHERE is_active = 1" if active_only else "") + " ORDER BY id"
    return [dict(r) for r in get_connection().execute(sql).fetchall()]


def add_service(actor: Dict, name: str) -> None:
    require((actor or {}).get("role", ""), "settings")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اكتب اسم الخدمة")
    with transaction() as tx:
        row = tx.execute("SELECT id FROM wallet_services WHERE name = ?", (name,)).fetchone()
        if row:
            tx.execute("UPDATE wallet_services SET is_active = 1 WHERE id = ?", (row["id"],))
        else:
            tx.execute("INSERT INTO wallet_services(name) VALUES (?)", (name,))
        log_action_tx(tx, actor["id"], "wallet_service_add", name)


def remove_service(actor: Dict, name: str) -> None:
    """إخفاء الخدمة من القائمة (الفواتير القديمة تبقى بالاسم)."""
    require((actor or {}).get("role", ""), "settings")
    with transaction() as tx:
        tx.execute("UPDATE wallet_services SET is_active = 0 WHERE name = ?", (name,))
        log_action_tx(tx, actor["id"], "wallet_service_remove", name)
