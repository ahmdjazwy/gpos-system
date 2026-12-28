# -*- coding: utf-8 -*-
"""حساب الضريبة (اختيارية). كل المبالغ ملّيم صحيح."""
from core.money import pct_of
from decimal import Decimal, ROUND_HALF_UP


def compute_tax(net_m: int, rate_pct: float, included: bool) -> int:
    """الضريبة على الصافي بعد الخصم. included=True: السعر يشمل الضريبة."""
    net_m = int(net_m or 0)
    rate = Decimal(str(rate_pct or 0))
    if rate <= 0 or net_m <= 0:
        return 0
    if included:
        d = Decimal(net_m) * rate / (Decimal(100) + rate)
        return int(d.quantize(Decimal(1), rounding=ROUND_HALF_UP))
    return pct_of(net_m, rate)


def total_with_tax(net_m: int, tax_m: int, included: bool) -> int:
    return int(net_m if included else net_m + tax_m)
