# -*- coding: utf-8 -*-
"""قوائم أسعار حسب نوع الزبون + العروض التلقائية (خصم % عند كمية أدنى)."""
from typing import Dict, List, Optional

from core.exceptions import NotFound, ValidationError
from core.money import pct_of
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


# ---------------- قوائم الأسعار ----------------

def list_tiers() -> List[str]:
    rows = get_connection().execute(
        "SELECT DISTINCT tier FROM price_list_items ORDER BY tier").fetchall()
    return [r["tier"] for r in rows]


def set_tier_price(actor: Dict, product_id: int, tier: str, price: int) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    tier = (tier or "").strip()
    if not tier:
        raise ValidationError("اكتب اسم نوع الزبون (مثال: جملة)")
    price = int(price)
    if price < 0:
        raise ValidationError("السعر لا يكون سالب")
    with transaction() as tx:
        if tx.execute("SELECT 1 FROM products WHERE id = ?", (product_id,)).fetchone() is None:
            raise NotFound("الصنف غير موجود")
        tx.execute(
            "INSERT INTO price_list_items(product_id, tier, price) VALUES (?, ?, ?)"
            " ON CONFLICT(product_id, tier) DO UPDATE SET price = excluded.price",
            (product_id, tier, price))
        log_action_tx(tx, actor["id"], "tier_price_set", f"صنف {product_id} · {tier}: {price}")


def remove_tier_price(actor: Dict, product_id: int, tier: str) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    with transaction() as tx:
        tx.execute("DELETE FROM price_list_items WHERE product_id = ? AND tier = ?",
                   (product_id, (tier or "").strip()))
        log_action_tx(tx, actor["id"], "tier_price_remove", f"صنف {product_id} · {tier}")


def tier_price(product_id: int, tier: str) -> Optional[int]:
    if not tier:
        return None
    r = get_connection().execute(
        "SELECT price FROM price_list_items WHERE product_id = ? AND tier = ?",
        (product_id, tier)).fetchone()
    return r["price"] if r else None


def tier_prices_for(product_id: int) -> List[Dict]:
    return [dict(r) for r in get_connection().execute(
        "SELECT tier, price FROM price_list_items WHERE product_id = ? ORDER BY tier",
        (product_id,)).fetchall()]


# ---------------- العروض التلقائية ----------------

def add_promotion(actor: Dict, name: str, product_id=None, category_id=None,
                  min_qty: float = 0, percent_off: float = 0,
                  starts_at: str = "", ends_at: str = "") -> int:
    require((actor or {}).get("role", ""), "inventory_edit")
    name = (name or "").strip()
    if not name:
        raise ValidationError("اكتب اسم العرض")
    if not product_id and not category_id:
        raise ValidationError("حدّد صنف أو قسم للعرض")
    percent_off = float(percent_off)
    if not (0 < percent_off <= 100):
        raise ValidationError("نسبة الخصم بين 0 و 100")
    min_qty = float(min_qty or 0)
    if min_qty < 0:
        raise ValidationError("الكمية الدنيا لا تكون سالبة")
    with transaction() as tx:
        cur = tx.execute(
            "INSERT INTO promotions(name, product_id, category_id, min_qty, percent_off,"
            " starts_at, ends_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (name, product_id, category_id, min_qty, percent_off,
             (starts_at or "").strip(), (ends_at or "").strip(), now_str()))
        pid = int(cur.lastrowid)
        log_action_tx(tx, actor["id"], "promo_add", f"{name} · {percent_off}%")
    return pid


def list_promotions(active_only: bool = True) -> List[Dict]:
    sql = ("SELECT p.*, pr.name AS product_name, c.name AS category_name FROM promotions p"
           " LEFT JOIN products pr ON pr.id = p.product_id"
           " LEFT JOIN categories c ON c.id = p.category_id")
    if active_only:
        sql += " WHERE p.is_active = 1"
    sql += " ORDER BY p.id DESC"
    return [dict(r) for r in get_connection().execute(sql).fetchall()]


def set_promotion_active(actor: Dict, promo_id: int, active: bool) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    with transaction() as tx:
        tx.execute("UPDATE promotions SET is_active = ? WHERE id = ?",
                   (1 if active else 0, promo_id))
        log_action_tx(tx, actor["id"], "promo_toggle", f"عرض {promo_id} -> {'فعّال' if active else 'موقوف'}")


def delete_promotion(actor: Dict, promo_id: int) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    with transaction() as tx:
        tx.execute("DELETE FROM promotions WHERE id = ?", (promo_id,))
        log_action_tx(tx, actor["id"], "promo_delete", f"عرض {promo_id}")


def best_promo(tx, product_id: int, category_id, qty: float, today: str) -> Optional[Dict]:
    """أقوى عرض فعّال ينطبق على صنف وكمية (أعلى نسبة خصم)."""
    rows = tx.execute(
        "SELECT * FROM promotions WHERE is_active = 1"
        " AND (product_id = ? OR (product_id IS NULL AND category_id = ?))"
        " AND min_qty <= ?"
        " AND (starts_at = '' OR starts_at <= ?)"
        " AND (ends_at = '' OR ends_at >= ?)",
        (product_id, category_id, qty, today, today)).fetchall()
    if not rows:
        return None
    return max((dict(r) for r in rows), key=lambda r: r["percent_off"])


def promo_price(tx, product_id: int, category_id, qty: float, price: int,
                today: str = "") -> tuple:
    """يرجع (السعر بعد العرض, promo_id). بدون عرض يرجع السعر نفسه و 0."""
    promo = best_promo(tx, product_id, category_id, qty, today or now_str()[:10])
    if not promo:
        return price, 0
    return price - pct_of(price, promo["percent_off"]), promo["id"]
