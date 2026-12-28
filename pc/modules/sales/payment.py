# -*- coding: utf-8 -*-
"""طرق الدفع المعتمدة: كاش، بطاقة، محفظة إلكترونية (باسم الخدمة)."""

PAYMENT_METHODS = {"cash": "كاش", "card": "بطاقة", "wallet": "محفظة إلكترونية",
                   "credit": "آجل", "gift": "بطاقة هدية"}


def payment_label(method: str, service: str = "") -> str:
    base = PAYMENT_METHODS.get(method, method)
    if method == "wallet" and service:
        return f"{base} ({service})"
    return base
