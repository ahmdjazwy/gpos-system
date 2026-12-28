# -*- coding: utf-8 -*-
"""إدارة المنتجات: إضافة وتعديل وحذف وبحث (المنطق فقط)."""
from typing import List, Dict, Optional

from core.exceptions import NotFound, ValidationError
from database.db_connector import get_connection, transaction
from database.db_initializer import now_str
from modules.inventory.categories import get_or_create_category


def _validate(name: str, price, cost) -> None:
    if not (name or "").strip():
        raise ValidationError("اسم الصنف مطلوب")
    if price is None or int(price) < 0:
        raise ValidationError("سعر البيع غير صحيح")
    if cost is None or int(cost) < 0:
        raise ValidationError("سعر التكلفة غير صحيح")


def _check_barcode_unique(tx, barcode: str, product_id=None) -> None:
    code = (barcode or "").strip()
    if not code:
        return
    row = tx.execute(
        "SELECT id, name FROM products WHERE barcode = ? AND is_active = 1 AND id != ?",
        (code, product_id or -1)).fetchone()
    if row is not None:
        raise ValidationError(f"الباركود مستخدم لصنف آخر: {row['name']}")


def create_product(name: str, price, cost=0, stock=0.0, category_name: str = "",
                   barcode: str = "", track_stock: bool = True, favorite: bool = False,
                   sell_by_weight: bool = False, scale_code: str = "",
                   track_expiry: bool = False, oversell: bool = False) -> int:
    _validate(name, price, cost)
    cat_id = get_or_create_category(category_name or "أصناف أخرى")
    with transaction() as tx:
        _check_barcode_unique(tx, barcode)
        cur = tx.execute(
            "INSERT INTO products(name, category_id, price, cost, stock, track_stock,"
            " barcode, is_active, created_at, is_favorite, sell_by_weight, scale_code,"
            " track_expiry, oversell) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?)",
            (name.strip(), cat_id, int(price), int(cost), float(stock or 0),
             1 if track_stock else 0, (barcode or "").strip(), now_str(), 1 if favorite else 0,
             1 if sell_by_weight else 0, (scale_code or "").strip(), 1 if track_expiry else 0,
             1 if oversell else 0),
        )
    return int(cur.lastrowid)


def update_product(product_id: int, name: str, price, cost=0, stock=None,
                   category_name: str = "", barcode: str = "", track_stock: bool = True,
                   favorite=None, sell_by_weight=None, scale_code=None, track_expiry=None,
                   oversell=None) -> None:
    _validate(name, price, cost)
    cat_id = get_or_create_category(category_name or "أصناف أخرى")
    with transaction() as tx:
        row = tx.execute("SELECT id, stock FROM products WHERE id = ?", (product_id,)).fetchone()
        if row is None:
            raise NotFound("الصنف غير موجود")
        _check_barcode_unique(tx, barcode, product_id)
        if favorite is not None:
            tx.execute("UPDATE products SET is_favorite = ? WHERE id = ?",
                       (1 if favorite else 0, product_id))
        new_stock = row["stock"] if stock is None else float(stock)
        tx.execute(
            "UPDATE products SET name = ?, category_id = ?, price = ?, cost = ?,"
            " stock = ?, track_stock = ?, barcode = ? WHERE id = ?",
            (name.strip(), cat_id, int(price), int(cost), new_stock,
             1 if track_stock else 0, (barcode or "").strip(), product_id),
        )
        if sell_by_weight is not None:
            tx.execute("UPDATE products SET sell_by_weight = ? WHERE id = ?",
                       (1 if sell_by_weight else 0, product_id))
        if scale_code is not None:
            tx.execute("UPDATE products SET scale_code = ? WHERE id = ?",
                       ((scale_code or "").strip(), product_id))
        if track_expiry is not None:
            tx.execute("UPDATE products SET track_expiry = ? WHERE id = ?",
                       (1 if track_expiry else 0, product_id))
        if oversell is not None:
            tx.execute("UPDATE products SET oversell = ? WHERE id = ?",
                       (1 if oversell else 0, product_id))


def set_image(product_id: int, data) -> None:
    """يحفظ صورة الصنف (bytes صغيرة JPEG/PNG) أو يحذفها (None)."""
    if data is not None and len(data) > 400_000:
        raise ValidationError("الصورة كبيرة، صغّرها أولاً")
    with transaction() as tx:
        if tx.execute("SELECT id FROM products WHERE id = ?", (product_id,)).fetchone() is None:
            raise NotFound("الصنف غير موجود")
        tx.execute("UPDATE products SET image = ? WHERE id = ?", (data, product_id))


def deactivate_product(product_id: int) -> None:
    with transaction() as tx:
        row = tx.execute("SELECT id FROM products WHERE id = ?", (product_id,)).fetchone()
        if row is None:
            raise NotFound("الصنف غير موجود")
        tx.execute("UPDATE products SET is_active = 0 WHERE id = ?", (product_id,))


def get_product(product_id: int) -> Optional[Dict]:
    row = get_connection().execute(
        "SELECT p.*, c.name AS category_name FROM products p"
        " LEFT JOIN categories c ON c.id = p.category_id WHERE p.id = ?",
        (product_id,),
    ).fetchone()
    return dict(row) if row else None


def list_products(active_only: bool = True, category_id: Optional[int] = None) -> List[Dict]:
    sql = ("SELECT p.*, c.name AS category_name FROM products p"
           " LEFT JOIN categories c ON c.id = p.category_id")
    cond, args = [], []
    if active_only:
        cond.append("p.is_active = 1")
    if category_id is not None:
        cond.append("p.category_id = ?")
        args.append(category_id)
    if cond:
        sql += " WHERE " + " AND ".join(cond)
    sql += " ORDER BY c.name, p.name"
    return [dict(r) for r in get_connection().execute(sql, args).fetchall()]


def find_by_barcode(barcode: str) -> Optional[Dict]:
    code = (barcode or "").strip()
    if not code:
        return None
    row = get_connection().execute(
        "SELECT p.*, c.name AS category_name FROM products p"
        " LEFT JOIN categories c ON c.id = p.category_id"
        " WHERE p.barcode = ? AND p.is_active = 1", (code,)
    ).fetchone()
    return dict(row) if row else None


def set_available(product_id: int, available: bool, user_id=None) -> None:
    """مفتاح تشغيل/إيقاف الصنف: الإيقاف يخفيه من البيع دون حذفه."""
    from database.db_initializer import log_action_tx
    with transaction() as tx:
        row = tx.execute("SELECT name FROM products WHERE id = ?", (product_id,)).fetchone()
        if row is None:
            raise NotFound("الصنف غير موجود")
        tx.execute("UPDATE products SET is_available = ? WHERE id = ?",
                   (1 if available else 0, product_id))
        log_action_tx(tx, user_id,
                      "product_available" if available else "product_unavailable", row["name"])


def set_favorite(product_id: int, favorite: bool) -> None:
    with transaction() as tx:
        tx.execute("UPDATE products SET is_favorite = ? WHERE id = ?",
                   (1 if favorite else 0, product_id))


def search_products(query: str, sellable_only: bool = False) -> List[Dict]:
    """بحث سريع بالاسم أو الباركود."""
    q = (query or "").strip()
    if not q:
        return []
    like = f"%{q}%"
    sql = ("SELECT p.*, c.name AS category_name FROM products p"
           " LEFT JOIN categories c ON c.id = p.category_id"
           " WHERE p.is_active = 1 AND (p.name LIKE ? OR p.barcode LIKE ?)")
    if sellable_only:
        sql += " AND p.is_available = 1"
    sql += " ORDER BY p.is_favorite DESC, p.name LIMIT 50"
    return [dict(r) for r in get_connection().execute(sql, (like, like)).fetchall()]


def low_stock_items() -> List[Dict]:
    """الأصناف المتتبعة التي وصلت لحد التنبيه أو أقل."""
    from database.db_initializer import get_setting
    try:
        limit = float(get_setting("low_stock_threshold", "5") or 5)
    except ValueError:
        limit = 5.0
    rows = get_connection().execute(
        "SELECT p.*, c.name AS category_name FROM products p"
        " LEFT JOIN categories c ON c.id = p.category_id"
        " WHERE p.is_active = 1 AND p.track_stock = 1 AND p.stock <= ? ORDER BY p.stock, p.name",
        (limit,)).fetchall()
    return [dict(r) for r in rows]
