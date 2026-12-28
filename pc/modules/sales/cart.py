# -*- coding: utf-8 -*-
"""سلة البيع: بيانات فقط، بدون واجهة. الأسعار ملّيم صحيح."""
from typing import List, Dict

from core.money import mul_qty


class Cart:
    def __init__(self):
        self.lines: List[Dict] = []  # {product_id, name, price(m), cost(m), qty}

    def add(self, product: Dict, qty: float = 1) -> None:
        for line in self.lines:
            if line["product_id"] == product["id"]:
                line["qty"] += qty
                return
        self.lines.append({
            "product_id": product["id"],
            "name": product["name"],
            "price": int(product["price"]),
            "cost": int(product.get("cost") or 0),
            "qty": qty,
            "note": "",
        })

    def add_open(self, price: int, note: str = "") -> None:
        """سطر مبلغ حر: سعر يُكتب وقت البيع بدون صنف من المخزون (خدمة/طلب خاص)."""
        price = int(price)
        if price <= 0:
            raise ValueError("المبلغ لازم يكون أكبر من صفر")
        self.lines.append({
            "product_id": None,
            "name": (note or "").strip()[:60] or "مبلغ حر",
            "price": price,
            "cost": 0,
            "qty": 1,
            "note": "",
            "open": True,
        })

    def set_qty(self, product_id: int, qty: float) -> None:
        for line in list(self.lines):
            if line["product_id"] == product_id:
                if qty <= 0:
                    self.lines.remove(line)
                else:
                    line["qty"] = qty

    def set_note(self, product_id: int, note: str) -> None:
        for line in self.lines:
            if line["product_id"] == product_id:
                line["note"] = (note or "").strip()[:80]

    def decrement(self, product_id: int, qty: float = 1) -> None:
        """ينقص كمية الصنف؛ عند الصفر يحذفه من السلة."""
        for line in self.lines:
            if line["product_id"] == product_id:
                self.set_qty(product_id, line["qty"] - qty)
                return

    def remove(self, product_id: int) -> None:
        self.set_qty(product_id, 0)

    def clear(self) -> None:
        self.lines.clear()

    def __len__(self) -> int:
        return len(self.lines)

    @staticmethod
    def line_total(line: Dict) -> int:
        return mul_qty(line["price"], line["qty"])

    def subtotal(self) -> int:
        return sum(self.line_total(l) for l in self.lines)

    def cost_total(self) -> int:
        return sum(mul_qty(l["cost"], l["qty"]) for l in self.lines)

    def total(self, discount: int = 0) -> int:
        return max(0, self.subtotal() - min(int(discount), self.subtotal()))
