# -*- coding: utf-8 -*-
"""إنشاء الفاتورة كنص منسق (طباعة PDF تأتي في المرحلة الرابعة)."""
from typing import Dict

from config import fmt_money
from core.money import fmt_plain
from database.db_initializer import get_setting
from modules.sales.payment import payment_label


def render_receipt_text(sale: Dict) -> str:
    """نص فاتورة جاهز للعرض أو الحفظ."""
    store = get_setting("store_name", "G-POS Pro")
    subtitle = get_setting("store_subtitle", "")
    footer = get_setting("receipt_footer", "")
    from modules.settings.general_settings import paper_chars
    width = paper_chars()
    name_w = max(10, width - 22)
    line = "-" * width
    rows = [store, subtitle, get_setting("shop_address", ""), get_setting("shop_phone", ""),
            ("الرقم الضريبي: " + get_setting("shop_tax_no", "")) if get_setting("shop_tax_no", "") else "",
            line,
            f"فاتورة رقم: {sale['invoice_no']}",
            f"التاريخ: {sale['created_at']}",
            f"الكاشير: {sale.get('cashier', '')}",
            (f"العميل: {sale['customer_name']}" if sale.get("customer_name") else ""),
            (f"هاتف العميل: {sale['customer_phone']}" if sale.get("customer_phone") else ""),
            f"الدفع: {payment_label(sale['payment_method'], sale.get('wallet_service', ''))}", line,
            f"{'الصنف':<{name_w}}{'كمية':>6}{'سعر':>10}"]
    for item in sale.get("items", []):
        rows.append(f"{item['name'][:name_w]:<{name_w}}{item['qty']:>6g}{fmt_plain(item['price']):>10}")
        if item.get("note"):
            rows.append(f"   ↳ {item['note']}")
    rows += [line,
             f"المجموع: {fmt_money(sale['subtotal'])}"]
    if sale.get("discount"):
        rows.append(f"الخصم: -{fmt_money(sale['discount'])}")
    if sale.get("tax"):
        rows.append(f"الضريبة {sale.get('tax_rate', 0):g}%"
                    f"{' (شاملة)' if sale.get('tax_included') else ''}: {fmt_money(sale['tax'])}")
    rows += [f"الإجمالي: {fmt_money(sale['total'])}"]
    if sale.get("deposit"):
        rows.append(f"عربون مدفوع: {fmt_money(sale['deposit'])}")
        rows.append(f"الباقي على العميل: {fmt_money(max(0, sale['total'] - sale['deposit']))}")
    if sale.get("cash_in") is not None:
        rows += [f"المستلم: {fmt_money(sale['cash_in'])}",
                 f"الباقي: {fmt_money(sale['change_amt'] or 0)}"]
    if sale.get("refunded_total"):
        rows.append(f"المسترجع: -{fmt_money(sale['refunded_total'])}")
        rows.append(f"الصافي بعد الاسترجاع: {fmt_money(sale['total'] - sale['refunded_total'])}")
    rows += [line, footer]
    return "\n".join(r for r in rows if r != "")


def save_receipt_text(sale: Dict, directory) -> str:
    """يحفظ الفاتورة كملف نصي ويرجع المسار."""
    from pathlib import Path

    Path(directory).mkdir(parents=True, exist_ok=True)
    path = Path(directory) / f"invoice_{sale['invoice_no']}.txt"
    path.write_text(render_receipt_text(sale), encoding="utf-8")
    return str(path)
