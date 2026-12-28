# -*- coding: utf-8 -*-
"""إدارة الموردين."""
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from core.phone import validate_stored
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


def add_supplier(actor: Dict, name: str, phone: str = "", company: str = "",
                 notes: str = "") -> int:
    require((actor or {}).get("role", ""), "purchases")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم المورد مطلوب")
    with transaction() as tx:
        cur = tx.execute(
            "INSERT INTO suppliers(name, phone, company, notes, is_active, created_at)"
            " VALUES (?, ?, ?, ?, 1, ?)",
            (name, validate_stored(phone), (company or "").strip(),
             (notes or "").strip(), now_str()),
        )
        supplier_id = int(cur.lastrowid)
        log_action_tx(tx, (actor or {}).get("id"), "supplier_add", name)
    return supplier_id


def update_supplier(actor: Dict, supplier_id: int, name: str, phone: str = "",
                    company: str = "", notes: str = "") -> None:
    require((actor or {}).get("role", ""), "purchases")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم المورد مطلوب")
    with transaction() as tx:
        cur = tx.execute(
            "UPDATE suppliers SET name = ?, phone = ?, company = ?, notes = ? WHERE id = ?",
            (name, validate_stored(phone), (company or "").strip(),
             (notes or "").strip(), supplier_id),
        )
        if cur.rowcount == 0:
            raise NotFound("المورد غير موجود")
        log_action_tx(tx, (actor or {}).get("id"), "supplier_update", f"#{supplier_id} {name}")


def deactivate_supplier(actor: Dict, supplier_id: int) -> None:
    require((actor or {}).get("role", ""), "purchases")
    with transaction() as tx:
        cur = tx.execute("UPDATE suppliers SET is_active = 0 WHERE id = ?", (supplier_id,))
        if cur.rowcount == 0:
            raise NotFound("المورد غير موجود")
        log_action_tx(tx, (actor or {}).get("id"), "supplier_deactivate", f"#{supplier_id}")


def list_suppliers(active_only: bool = False) -> List[Dict]:
    sql = "SELECT * FROM suppliers"
    if active_only:
        sql += " WHERE is_active = 1"
    sql += " ORDER BY name"
    return [dict(r) for r in get_connection().execute(sql).fetchall()]


def get_supplier(supplier_id: int) -> Dict:
    row = get_connection().execute(
        "SELECT * FROM suppliers WHERE id = ?", (supplier_id,)).fetchone()
    if row is None:
        raise NotFound("المورد غير موجود")
    return dict(row)
