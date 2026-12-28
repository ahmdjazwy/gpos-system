# -*- coding: utf-8 -*-
"""إدارة العملاء."""
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from core.permissions import require
from core.phone import validate_stored
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


def add_customer(actor: Dict, name: str, phone: str = "", notes: str = "",
                 wa_user: str = "") -> int:
    require((actor or {}).get("role", ""), "customers")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم العميل مطلوب")
    with transaction() as tx:
        cur = tx.execute(
            "INSERT INTO customers(name, phone, wa_user, notes, is_active, created_at)"
            " VALUES (?, ?, ?, ?, 1, ?)",
            (name, validate_stored(phone), (wa_user or "").strip().lstrip("@"),
             (notes or "").strip(), now_str()),
        )
        customer_id = int(cur.lastrowid)
        log_action_tx(tx, (actor or {}).get("id"), "customer_add", name)
    return customer_id


def update_customer(actor: Dict, customer_id: int, name: str, phone: str = "",
                    notes: str = "", wa_user: str = "") -> None:
    require((actor or {}).get("role", ""), "customers")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اسم العميل مطلوب")
    with transaction() as tx:
        cur = tx.execute(
            "UPDATE customers SET name = ?, phone = ?, wa_user = ?, notes = ? WHERE id = ?",
            (name, validate_stored(phone), (wa_user or "").strip().lstrip("@"),
             (notes or "").strip(), customer_id),
        )
        if cur.rowcount == 0:
            raise NotFound("العميل غير موجود")
        log_action_tx(tx, (actor or {}).get("id"), "customer_update", f"#{customer_id} {name}")


def deactivate_customer(actor: Dict, customer_id: int) -> None:
    require((actor or {}).get("role", ""), "customers")
    with transaction() as tx:
        cur = tx.execute("UPDATE customers SET is_active = 0 WHERE id = ?", (customer_id,))
        if cur.rowcount == 0:
            raise NotFound("العميل غير موجود")
        log_action_tx(tx, (actor or {}).get("id"), "customer_deactivate", f"#{customer_id}")


def list_customers(active_only: bool = False) -> List[Dict]:
    sql = "SELECT * FROM customers"
    if active_only:
        sql += " WHERE is_active = 1"
    sql += " ORDER BY name"
    return [dict(r) for r in get_connection().execute(sql).fetchall()]


def get_customer(customer_id: int) -> Dict:
    row = get_connection().execute(
        "SELECT * FROM customers WHERE id = ?", (customer_id,)).fetchone()
    if row is None:
        raise NotFound("العميل غير موجود")
    return dict(row)


def set_price_tier(actor: Dict, customer_id: int, tier: str) -> None:
    """يربط العميل بنوع زبون (قائمة أسعار). فاضي = السعر العادي."""
    require((actor or {}).get("role", ""), "customers")
    with transaction() as tx:
        cur = tx.execute("UPDATE customers SET price_tier = ? WHERE id = ?",
                         ((tier or "").strip(), customer_id))
        if cur.rowcount == 0:
            raise NotFound("العميل غير موجود")
        log_action_tx(tx, actor["id"], "customer_tier", f"#{customer_id} → {(tier or '').strip() or 'عادي'}")


def resolve_or_create(actor: Dict, name: str = "", phone: str = "",
                      wa_user: str = "") -> int:
    """يرجّع رقم الزبون لاسم/هاتف مكتوب بالسلة: يدوّر بالهاتف أول، وإلا يضيف زبون جديد."""
    from core import phone as phone_utils
    raw_phone = (phone or "").strip()
    name = (name or "").strip()
    wa_user = (wa_user or "").strip().lstrip("@")
    if not raw_phone and not name and not wa_user:
        raise ValidationError("اسم أو هاتف أو حساب واتساب مطلوب")
    # الكاشير يكتب 0912345678 — ننزع صفر البداية قبل التحقق (ليبيا 9 أرقام).
    digits = phone_utils.digits_of(raw_phone)
    if digits.startswith("0"):
        digits = digits.lstrip("0")
    stored = phone_utils.join_phone(phone_utils.DEFAULT_CC, digits) if digits else ""
    if stored:
        wanted = phone_utils.digits_of(stored)
        for row in list_customers(active_only=False):
            if phone_utils.digits_of(row.get("phone")) == wanted:
                return row["id"]
    return add_customer(actor, name or stored or raw_phone or wa_user, stored, "", wa_user)
