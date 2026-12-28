# -*- coding: utf-8 -*-
"""استيراد الأصناف من ملف CSV/TSV (تعبئة أولى للمحل بدون إدخال يدوي صنف صنف).

يقبل عناوين عربية أو إنجليزية، يفصل بفاصلة أو فاصلة منقوطة أو Tab،
ويطابق بالباركود أولاً ثم باسم الصنف. السعر والتكلفة بالدينار (تُحوَّل لملّيم).
"""
import csv
import io
from pathlib import Path
from typing import Dict, List, Tuple

from core.exceptions import ValidationError
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str
from modules.inventory.categories import get_or_create_category

# أسماء الأعمدة المقبولة -> الحقل الداخلي
ALIASES = {
    "name": "name", "الاسم": "name", "اسم الصنف": "name", "الصنف": "name", "المنتج": "name",
    "price": "price", "السعر": "price", "سعر البيع": "price", "سعر": "price",
    "cost": "cost", "التكلفة": "cost", "سعر التكلفة": "cost", "تكلفة": "cost",
    "stock": "stock", "الكمية": "stock", "المخزون": "stock", "الكميه": "stock", "كمية": "stock",
    "barcode": "barcode", "الباركود": "barcode", "باركود": "barcode",
    "category": "category", "القسم": "category", "التصنيف": "category", "قسم": "category",
    "unit": "unit", "الوحدة": "unit", "وحدة": "unit",
}


def _clean(value) -> str:
    return ("" if value is None else str(value)).replace("\ufeff", "").strip()


def _read_rows(path) -> Tuple[List[str], List[List[str]]]:
    p = Path(path)
    if not p.exists():
        raise ValidationError("الملف غير موجود")
    raw = p.read_bytes()
    for enc in ("utf-8-sig", "utf-8", "cp1256", "cp1252"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    else:
        raise ValidationError("تعذر قراءة الملف (ترميز غير معروف). احفظه UTF-8")
    sample = text[:4000]
    try:
        dialect = csv.Sniffer().sniff(sample, delimiters=",;\t")
    except csv.Error:
        dialect = csv.excel
    reader = list(csv.reader(io.StringIO(text), dialect))
    if not reader:
        raise ValidationError("الملف فاضي")
    header = [_clean(h).lower() for h in reader[0]]
    return header, [r for r in reader[1:] if any(_clean(c) for c in r)]


def _to_milli(raw: str, field: str, line_no: int) -> int:
    txt = _clean(raw).replace(",", ".")
    if txt == "":
        return 0
    try:
        return int(round(float(txt) * 1000))
    except ValueError:
        raise ValidationError(f"سطر {line_no}: {field} غير رقم ({raw})")


def preview(path, limit: int = 200) -> Dict:
    """يقرأ الملف ويعرض ماذا سيدخل بدون أي تعديل في قاعدة البيانات."""
    header, rows = _read_rows(path)
    cols = {}
    for idx, h in enumerate(header):
        field = ALIASES.get(h)
        if field and field not in cols:
            cols[field] = idx
    if "name" not in cols:
        raise ValidationError("ما لقينا عمود اسم الصنف. ضف عمود باسم: الاسم أو name")
    out, errors = [], []
    for i, row in enumerate(rows[:limit], start=2):
        def cell(field):
            idx = cols.get(field)
            return _clean(row[idx]) if idx is not None and idx < len(row) else ""
        name = cell("name")
        if not name:
            errors.append(f"سطر {i}: بدون اسم")
            continue
        try:
            out.append({
                "line": i, "name": name,
                "price": _to_milli(cell("price"), "السعر", i),
                "cost": _to_milli(cell("cost"), "التكلفة", i),
                "stock": float(cell("stock").replace(",", ".") or 0),
                "barcode": cell("barcode"), "category": cell("category") or "أصناف أخرى",
                "unit": cell("unit"),
            })
        except ValidationError as exc:
            errors.append(str(exc))
        except ValueError:
            errors.append(f"سطر {i}: الكمية غير رقم")
    return {"rows": out, "errors": errors, "total": len(rows)}


def import_products(actor: Dict, path, update_existing: bool = True) -> Dict:
    """يستورد الأصناف في معاملة واحدة. يرجع (جديد، محدّث، متجاهل، أخطاء)."""
    require((actor or {}).get("role", ""), "inventory_edit")
    data = preview(path, limit=100000)
    created = updated = skipped = 0
    errors = list(data["errors"])
    # الأقسام تُنشأ قبل المعاملة (كل استدعاء يفتح معاملته الخاصة)
    cat_ids = {}
    for name in {r["category"] or "أصناف أخرى" for r in data["rows"]} | {"أصناف أخرى"}:
        cat_ids[name] = get_or_create_category(name)
    with transaction() as tx:
        for row in data["rows"]:
            hit = None
            if row["barcode"]:
                hit = tx.execute("SELECT id FROM products WHERE barcode = ? AND is_active = 1",
                                 (row["barcode"],)).fetchone()
            if hit is None:
                hit = tx.execute("SELECT id FROM products WHERE name = ? AND is_active = 1",
                                 (row["name"],)).fetchone()
            if hit is not None:
                if not update_existing:
                    skipped += 1
                    continue
                tx.execute(
                    "UPDATE products SET price = ?, cost = ?, stock = ? WHERE id = ?",
                    (row["price"], row["cost"], row["stock"], hit["id"]))
                updated += 1
                continue
            cat_id = cat_ids[row["category"] or "أصناف أخرى"]
            tx.execute(
                "INSERT INTO products(name, category_id, price, cost, stock, track_stock, barcode,"
                " is_active, created_at) VALUES (?, ?, ?, ?, ?, 1, ?, 1, ?)",
                (row["name"], cat_id, row["price"], row["cost"], row["stock"],
                 row["barcode"], now_str()))
            created += 1
        log_action_tx(tx, actor["id"], "import_products",
                      f"استيراد أصناف من ملف: جديد {created}، محدّث {updated}، متجاهل {skipped}")
    return {"created": created, "updated": updated, "skipped": skipped, "errors": errors}
