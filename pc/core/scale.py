# -*- coding: utf-8 -*-
"""باركود الوزن (موازين الباركود): EAN-13 يبدأ ببادئة الميزان (افتراضي 21):
البادئة (2) + كود الصنف (5) + الوزن بالجرام (5) + رقم التحقق."""
from typing import Optional, Tuple

from database.db_initializer import get_setting


def ean13_check_digit(first12: str) -> str:
    total = sum((3 if i % 2 else 1) * int(d) for i, d in enumerate(first12))
    return str((10 - total % 10) % 10)


def parse_scale_barcode(code: str, prefix: str = "") -> Optional[Tuple[str, float]]:
    """يفك باركود وزن. يرجع (كود الصنف, الوزن بالكيلو) أو None لو مش باركود وزن."""
    code = (code or "").strip()
    if not prefix:
        prefix = (get_setting("scale_prefix", "21") or "21").strip()
    if len(code) != 13 or not code.isdigit() or not code.startswith(prefix):
        return None
    if ean13_check_digit(code[:12]) != code[12]:
        return None
    item_code = code[len(prefix):len(prefix) + 5]
    grams = int(code[len(prefix) + 5:12])
    return item_code, grams / 1000.0


def find_scale_product(tx, item_code: str):
    """الصنف المطابق لكود الميزان (scale_code أو الرقم الداخلي)."""
    row = tx.execute(
        "SELECT * FROM products WHERE is_active = 1 AND sell_by_weight = 1 AND scale_code = ?",
        (item_code,)).fetchone()
    if row is None and item_code.isdigit():
        row = tx.execute(
            "SELECT * FROM products WHERE is_active = 1 AND sell_by_weight = 1 AND id = ?",
            (int(item_code),)).fetchone()
    return row
