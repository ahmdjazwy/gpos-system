# -*- coding: utf-8 -*-
"""بوابة الدفع قبل تسجيل البيع (v1.5.1).

قاعدة: لا يُسجَّل أي بيع ولا يتغيّر مخزون إلا بعد تأكيد الدفع من هذه الشاشة.
كاش: مبلغ مستلم + باقي تلقائي، والتأكيد معطّل حتى يكفي المبلغ.
بطاقة/محفظة/هدية: تأكيد نجاح أو فشل صريحان.
آجل: تأكيد تسجيل الدين.
"""
from typing import Callable, Optional

import customtkinter as ctk

from config import fmt_money
from core.money import fmt_plain, to_m
from ui.styles import colors, typography

_LABELS = {"cash": "كاش", "card": "بطاقة", "wallet": "محفظة إلكترونية",
           "gift": "بطاقة هدية", "credit": "آجل (دين على الزبون)"}


def open_pay_gate(parent, total_m: int, method: str, wallet_service: str,
                  customer_name: str,
                  on_confirm: Callable[[Optional[int]], None],
                  on_fail: Callable[[], None]) -> None:
    """يعرض شاشة الدفع. on_confirm(cash_in أو None) عند النجاح، on_fail() عند الفشل."""
    label = _LABELS.get(method, method)
    if method == "wallet" and wallet_service:
        label = f"محفظة ({wallet_service})"

    win = ctk.CTkToplevel(parent)
    win.title("الدفع قبل تسجيل البيع")
    win.configure(fg_color=colors.PANEL)
    win.geometry("430x380")
    win.transient(parent.winfo_toplevel())
    win.grab_set()

    body = ctk.CTkFrame(win, fg_color="transparent")
    body.pack(fill="both", expand=True, padx=18, pady=16)
    ctk.CTkLabel(body, text=f"طريقة الدفع: {label}",
                 font=typography.BODY, text_color=colors.TEXT).pack(pady=(0, 2))
    ctk.CTkLabel(body, text=f"الإجمالي المطلوب: {fmt_money(total_m)}",
                 font=typography.font(16, "bold"), text_color=colors.GOLD).pack(pady=(0, 10))

    def _ok(cash_in=None):
        win.destroy()
        on_confirm(cash_in)

    def _fail():
        win.destroy()
        on_fail()

    if method == "cash":
        ctk.CTkLabel(body, text="المبلغ المستلم من الزبون (د.ل):",
                     font=typography.BODY, text_color=colors.TEXT).pack(anchor="e")
        entry = ctk.CTkEntry(body, justify="right", font=typography.font(14))
        entry.pack(fill="x", pady=4)
        change_lbl = ctk.CTkLabel(body, text="الباقي للزبون: 0.000",
                                  font=typography.font(14, "bold"), text_color=colors.TEXT)
        change_lbl.pack(pady=4)
        confirm = ctk.CTkButton(
            body, text="✔ تأكيد استلام الكاش وتسجيل البيع", state="disabled",
            fg_color=colors.GREEN, hover_color=colors.GOLD_DARK,
            text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
            command=lambda: _ok(to_m(entry.get())))
        confirm.pack(fill="x", pady=(8, 4))

        def _upd(*_):
            try:
                v = to_m(entry.get() or "0")
            except (ValueError, TypeError):
                v = -1
            chg = v - total_m
            change_lbl.configure(
                text=f"الباقي للزبون: {fmt_money(chg)}" if chg >= 0 else "المبلغ ناقص")
            confirm.configure(state="normal" if v >= total_m else "disabled")

        def _exact():
            entry.delete(0, "end")
            entry.insert(0, fmt_plain(total_m))
            _upd()

        entry.bind("<KeyRelease>", _upd)
        ctk.CTkButton(body, text="تمام المبلغ", command=_exact,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(fill="x", pady=4)
        entry.focus()
    elif method == "credit":
        ctk.CTkLabel(
            body,
            text=f"سيُسجَّل {fmt_money(total_m)} ديناً على الزبون «{customer_name}».\n"
                 "لا يُسجَّل البيع إلا بعد الضغط على الزر.",
            font=typography.BODY, text_color=colors.TEXT, justify="right").pack(pady=8)
        ctk.CTkButton(body, text="✔ تأكيد تسجيل الآجل", command=lambda: _ok(None),
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(fill="x", pady=8)
    else:
        ctk.CTkLabel(
            body,
            text="نفّذ الدفع الآن، ثم أكّد النتيجة تحت.\n"
                 "لا يُسجَّل البيع ولا يتغيّر المخزون إلا بعد تأكيد نجاح الدفع.",
            font=typography.BODY, text_color=colors.TEXT, justify="right").pack(pady=8)
        ctk.CTkButton(body, text="✔ تم الدفع بنجاح — سجّل البيع", command=lambda: _ok(None),
                      fg_color=colors.GREEN, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(fill="x", pady=(8, 4))
        ctk.CTkButton(body, text="✖ فشل الدفع", command=_fail,
                      fg_color=colors.RED, hover_color=colors.RED_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(fill="x", pady=4)

    ctk.CTkButton(body, text="إلغاء — رجوع للسلة", command=win.destroy,
                  fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY).pack(fill="x", pady=(10, 0))
