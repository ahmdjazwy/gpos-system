# -*- coding: utf-8 -*-
"""تنبيهات لوحة التحكم: مخزون ناقص وغيرها."""
from typing import List

from database.db_initializer import get_setting
from modules.inventory.stock_manager import low_stock_products


def current_notifications() -> List[str]:
    threshold = float(get_setting("low_stock_threshold", "5") or 5)
    notes = []
    for p in low_stock_products(threshold):
        notes.append(f"مخزون منخفض: {p['name']} (المتبقي {p['stock']:g})")
    return notes
