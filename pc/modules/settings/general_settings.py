# -*- coding: utf-8 -*-
"""قراءة وتحديث الإعدادات العامة."""
from typing import Dict

from core.permissions import require
from database.db_initializer import get_setting, set_setting

EDITABLE = ("store_name", "store_subtitle", "currency", "low_stock_threshold", "receipt_footer",
            "shop_address", "shop_phone", "shop_tax_no", "tax_enabled", "tax_rate", "tax_included",
            "paper_size", "paper_custom_mm", "block_zero_stock")


PAPER_SIZES = ("58", "72", "80", "A5", "A4", "custom")
PAPER_LABELS = {"58": "58 مم", "72": "72 مم", "80": "80 مم", "A5": "A5", "A4": "A4",
                "custom": "عرض مخصص"}


def paper_chars() -> int:
    """عدد الأحرف في السطر حسب مقاس الورق المختار."""
    size = get_setting("paper_size", "80")
    table = {"58": 32, "72": 42, "80": 48, "A5": 60, "A4": 80}
    if size in table:
        return table[size]
    try:
        mm = float(get_setting("paper_custom_mm", "80") or 80)
    except ValueError:
        mm = 80.0
    return max(24, min(96, int(mm * 0.6)))


def load_settings() -> Dict[str, str]:
    return {key: get_setting(key, "") for key in EDITABLE}


def save_settings(actor: Dict, values: Dict[str, str]) -> None:
    require((actor or {}).get("role", ""), "settings")
    if "paper_size" in values and values["paper_size"] not in PAPER_SIZES:
        from core.exceptions import ValidationError
        raise ValidationError("مقاس الورق غير معروف")
    if "paper_custom_mm" in values:
        try:
            w = float(str(values["paper_custom_mm"]).strip() or 80)
        except ValueError:
            w = 0
        if not 40 <= w <= 300:
            from core.exceptions import ValidationError
            raise ValidationError("عرض الورق المخصص بين 40 و300 مم")
    if "tax_rate" in values:
        try:
            r = float(str(values["tax_rate"]).strip() or 0)
        except ValueError:
            from core.exceptions import ValidationError
            raise ValidationError("نسبة الضريبة غير صالحة")
        if not 0 <= r <= 100:
            from core.exceptions import ValidationError
            raise ValidationError("نسبة الضريبة بين 0 و100")
    for key in EDITABLE:
        if key in values:
            set_setting(key, str(values[key]).strip())
