# -*- coding: utf-8 -*-
"""البحث بالباركود (قارئ الباركود يعمل كلوحة مفاتيح)."""
from typing import Optional, Dict

from modules.inventory.product_manager import find_by_barcode


def scan(barcode: str) -> Optional[Dict]:
    """يرجع المنتج المطابق للباركود أو None."""
    barcode = (barcode or "").strip()
    return find_by_barcode(barcode) if barcode else None
