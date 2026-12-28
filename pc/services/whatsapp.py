# -*- coding: utf-8 -*-
"""مشاركة الفواتير والتذكيرات على واتساب عبر رابط wa.me (بدون إنترنت داخل البرنامج:
المتصفح يفتح واتساب والرسالة جاهزة، والمستخدم يضغط إرسال).

ما نرسل شي تلقائي: البرنامج يجهّز النص فقط، والإرسال بيد المستخدم.
"""
import re
import webbrowser
from typing import Dict, Optional
from urllib.parse import quote

from config import fmt_money
from core.money import fmt_plain
from database.db_initializer import get_setting


def digits(phone: str, default_cc: str = "218") -> str:
    """يرجّع أرقام الهاتف بصيغة دولية بدون + (218 افتراضي = ليبيا)."""
    d = re.sub(r"\D", "", phone or "")
    if not d:
        return ""
    if d.startswith("00"):
        return d[2:]
    if d.startswith("0"):
        return default_cc + d.lstrip("0")
    if d.startswith(default_cc):
        return d
    if len(d) <= 9:
        return default_cc + d
    return d


def link(phone: str, text: str) -> str:
    num = digits(phone)
    return f"https://wa.me/{num}?text={quote(text)}"


def open_chat(phone: str, text: str) -> Optional[str]:
    """يفتح واتساب بالرسالة جاهزة. يرجع الرابط أو None لو الرقم غير صالح."""
    num = digits(phone)
    if not num:
        return None
    url = link(phone, text)
    webbrowser.open(url)
    return url


def invoice_text(sale: Dict) -> str:
    """ملخص فاتورة جاهز للإرسال للزبون."""
    store = get_setting("store_name", "G-POS Pro")
    lines = [f"*{store}*", f"فاتورة رقم {sale.get('invoice_no', '')}",
             f"التاريخ: {str(sale.get('created_at', ''))[:16]}"]
    for item in sale.get("items", [])[:15]:
        lines.append(f"• {item['name']} ×{item['qty']:g} = {fmt_plain(item['price'])}")
    lines.append(f"الإجمالي: {fmt_money(sale.get('total', 0))}")
    if sale.get("deposit"):
        lines.append(f"عربون مدفوع: {fmt_money(sale['deposit'])}")
        lines.append(f"الباقي: {fmt_money(max(0, sale['total'] - sale['deposit']))}")
    footer = get_setting("receipt_footer", "")
    if footer:
        lines.append(footer)
    return "\n".join(lines)


def debt_reminder_text(customer_name: str, amount: int) -> str:
    store = get_setting("store_name", "G-POS Pro")
    return (f"مرحباً {customer_name}،\nتذكير ودّي من {store}:\n"
            f"المبلغ المتبقي عليكم: {fmt_money(amount)}\nشكراً لتعاملكم معنا.")


def daily_summary_text(pulse: Dict) -> str:
    store = get_setting("store_name", "G-POS Pro")
    lines = [f"*ملخص يوم {store}*",
             f"المبيعات: {fmt_money(pulse['revenue'])}",
             f"عدد الفواتير: {pulse['invoices']}"]
    if pulse.get("yesterday_revenue"):
        arrow = "▲" if pulse.get("up") else "▼"
        lines.append(f"مقارنة بأمس: {arrow} {abs(pulse['change_pct']):g}%")
    lines.append(f"الكاش في الدرج: {fmt_money(pulse['cash_in_drawer'])}")
    if pulse.get("unpaid_count"):
        lines.append(f"ديون قائمة: {pulse['unpaid_count']} ({fmt_money(pulse['unpaid_total'])})")
    if pulse.get("low_stock_count"):
        lines.append(f"أصناف ناقصة: {pulse['low_stock_count']}")
    if pulse.get("expiring_count"):
        lines.append(f"صلاحية قريبة: {pulse['expiring_count']}")
    if pulse.get("top_item"):
        lines.append(f"الأكثر بيعاً: {pulse['top_item']} ({pulse['top_item_qty']:g})")
    return "\n".join(lines)
