# -*- coding: utf-8 -*-
"""المبالغ كأعداد صحيحة بالملّيم (1 دينار = 1000 ملّيم). لا floats في المال."""
from decimal import Decimal, ROUND_HALF_UP, InvalidOperation

SCALE = 1000


def to_m(value) -> int:
    """يحوّل مبلغاً بالدينار (نص أو رقم) إلى ملّيم صحيح. يرفع ValueError لو غير صالح."""
    if isinstance(value, bool):
        raise ValueError("مبلغ غير صحيح")
    if isinstance(value, int):
        return value * SCALE
    s = str(value).strip().replace(",", "").replace("٫", ".").replace("٬", "")
    trans = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
    s = s.translate(trans)
    if not s:
        raise ValueError("مبلغ فارغ")
    try:
        d = Decimal(s)
    except InvalidOperation:
        raise ValueError("مبلغ غير صحيح")
    if not d.is_finite():
        raise ValueError("مبلغ غير صحيح")
    return int((d * SCALE).quantize(Decimal(1), rounding=ROUND_HALF_UP))


def fmt_plain(m) -> str:
    """ملّيم -> '1234.567' (بدون عملة، وبدون فاصل آلاف عشان ما تلخبط)."""
    try:
        m = int(round(m))
    except (TypeError, ValueError):
        m = 0
    sign = "-" if m < 0 else ""
    m = abs(m)
    return f"{sign}{m // SCALE}.{m % SCALE:03d}"


def mul_qty(price_m: int, qty) -> int:
    """سعر الوحدة (ملّيم) x كمية (قد تكون كسرية) -> ملّيم صحيح بتقريب نصف لأعلى."""
    d = Decimal(int(price_m)) * Decimal(str(qty))
    return int(d.quantize(Decimal(1), rounding=ROUND_HALF_UP))


def pct_of(amount_m: int, pct) -> int:
    d = Decimal(int(amount_m)) * Decimal(str(pct)) / Decimal(100)
    return int(d.quantize(Decimal(1), rounding=ROUND_HALF_UP))


def to_dinar_str(m) -> str:
    """للتصدير (CSV/Excel): '1234.567' نص بدقة كاملة."""
    return fmt_plain(m).replace(",", "")
