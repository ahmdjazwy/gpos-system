# -*- coding: utf-8 -*-
"""نافذة بطاقات الهدايا: إصدار، شحن، إيقاف/تفعيل، وعرض الأرصدة."""
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.money import to_m
from core.session import Session
from modules.customers import loyalty
from ui.components import dialogs
from ui.styles import colors, typography


def open_giftcards_window(parent) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("بطاقات الهدايا")
    win.configure(fg_color=colors.PANEL)
    win.geometry("560x520")
    win.transient(parent.winfo_toplevel())

    top = ctk.CTkFrame(win, fg_color="transparent")
    top.pack(fill="x", padx=14, pady=(12, 4))
    ctk.CTkButton(top, text="＋ إصدار بطاقة", fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                  text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                  command=lambda: _issue()).pack(side="right", padx=4)
    ctk.CTkButton(top, text="تحديث", fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY,
                  command=lambda: refresh()).pack(side="left", padx=4)

    body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
    body.pack(fill="both", expand=True, padx=14, pady=8)

    def refresh():
        for w in body.winfo_children():
            w.destroy()
        from database.db_connector import get_connection
        rows = [dict(r) for r in get_connection().execute(
            "SELECT * FROM gift_cards ORDER BY id DESC LIMIT 100").fetchall()]
        if not rows:
            ctk.CTkLabel(body, text="لا بطاقات بعد", font=typography.BODY,
                         text_color=colors.MUTED).pack(pady=20)
            return
        for r in rows:
            line = ctk.CTkFrame(body, fg_color="transparent")
            line.pack(fill="x", pady=3)
            state = "نشطة" if r["is_active"] else "موقوفة"
            ctk.CTkLabel(line, text=f"{r['code']} · {fmt_money(r['balance'])} · {state}",
                         font=typography.BODY, anchor="e",
                         text_color=colors.TEXT if r["is_active"] else colors.MUTED
                         ).pack(side="right", fill="x", expand=True)
            ctk.CTkButton(line, text="شحن", width=60, height=26,
                          command=lambda c=r["code"]: _topup(c),
                          fg_color=colors.PANEL, hover_color=colors.LINE,
                          text_color=colors.GOLD, font=typography.SMALL).pack(side="left", padx=2)
            ctk.CTkButton(line, text="إيقاف" if r["is_active"] else "تفعيل", width=60, height=26,
                          command=lambda c=r["code"], a=not r["is_active"]: _toggle(c, a),
                          fg_color=colors.PANEL, hover_color=colors.LINE,
                          text_color=colors.RED if r["is_active"] else colors.GOLD,
                          font=typography.SMALL).pack(side="left", padx=2)

    def _issue():
        ans = dialogs.ask_fields(win, "إصدار بطاقة هدية", [
            {"key": "code", "label": "الكود (مثال: GIFT-001)"},
            {"key": "amount", "label": "الرصيد (د.ل)"}])
        if not ans:
            return
        try:
            loyalty.issue_card(Session.user(), ans.get("code", ""), to_m(ans.get("amount") or "0"))
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh()

    def _topup(code):
        ans = dialogs.ask_fields(win, f"شحن {code}", [
            {"key": "amount", "label": "المبلغ (د.ل)"}])
        if not ans:
            return
        try:
            loyalty.top_up(Session.user(), code, to_m(ans.get("amount") or "0"))
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh()

    def _toggle(code, active):
        try:
            loyalty.set_card_active(Session.user(), code, active)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh()

    refresh()
