# -*- coding: utf-8 -*-
"""شاشة الاسترجاع: اختيار الفاتورة (بحث برقمها)، ثم استرجاع جزئي لكل صنف وكمية وحالة."""
import customtkinter as ctk

from core.exceptions import GPOSError, NeedsApproval
from core.money import fmt_plain
from core.session import Session
from config import fmt_money
from modules.sales import checkout
from modules.sales.payment import payment_label
from ui.components import dialogs
from ui.styles import colors, typography

COND_OK = "يرجع للمخزون"
COND_BAD = "تالف (لا يرجع)"


def open_refund_window(parent, on_done=None) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("استرجاع فاتورة")
    win.configure(fg_color=colors.PANEL)
    win.geometry("560x620")
    win.transient(parent.winfo_toplevel())
    win.grab_set()
    state = {"sale": None, "rows": []}

    top = ctk.CTkFrame(win, fg_color="transparent")
    top.pack(fill="x", padx=14, pady=(12, 4))
    q = ctk.CTkEntry(top, placeholder_text="ابحث برقم الفاتورة", justify="right", font=typography.BODY)
    q.pack(side="right", fill="x", expand=True)
    body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
    body.pack(fill="both", expand=True, padx=14, pady=6)
    bottom = ctk.CTkFrame(win, fg_color="transparent")
    bottom.pack(fill="x", padx=14, pady=(0, 12))
    amt_lbl = ctk.CTkLabel(bottom, text="", font=typography.font(15, "bold"), text_color=colors.GOLD)
    amt_lbl.pack(side="right")

    def clear_body():
        for w in body.winfo_children():
            w.destroy()

    def show_list(*_):
        state["sale"] = None
        confirm_btn.configure(state="disabled")
        amt_lbl.configure(text="")
        clear_body()
        try:
            sales = checkout.search_sales(q.get(), limit=60, refundable_only=True)
        except GPOSError as exc:
            ctk.CTkLabel(body, text=str(exc), text_color=colors.RED, font=typography.BODY).pack(pady=10)
            return
        if not sales:
            ctk.CTkLabel(body, text="لا توجد فواتير قابلة للاسترجاع", text_color=colors.MUTED,
                         font=typography.BODY).pack(pady=14)
        for s in sales:
            txt = (f"فاتورة {s['invoice_no']} · {s['created_at'][:16].replace('T', ' ')} · "
                   f"{fmt_money(s['total'])} · {payment_label(s['payment_method'], s['wallet_service'])}"
                   + (" · مسترجعة جزئياً" if s["status"] == "partial" else ""))
            ctk.CTkButton(body, text=txt, command=lambda sid=s["id"]: show_sale(sid),
                          fg_color=colors.PANEL, hover_color=colors.LINE, text_color=colors.TEXT,
                          font=typography.SMALL, anchor="e").pack(fill="x", pady=2)

    def show_sale(sid):
        sale = checkout.get_sale_with_items(sid)
        state["sale"] = sale
        state["rows"] = []
        clear_body()
        ctk.CTkLabel(body, text=f"فاتورة {sale['invoice_no']} · الإجمالي {fmt_money(sale['total'])}"
                     + (f" · سبق استرجاع {fmt_money(sale['refunded_total'])}" if sale["refunded_total"] else ""),
                     font=typography.font(13, "bold"), text_color=colors.GOLD).pack(anchor="e", pady=(4, 8))
        for it in checkout.refundable_lines(sid):
            if it["remaining"] <= 1e-9:
                continue
            row = ctk.CTkFrame(body, fg_color="transparent")
            row.pack(fill="x", pady=3)
            ctk.CTkLabel(row, text=f"{it['name']} ({it['remaining']:g} متبقي)", font=typography.SMALL,
                         text_color=colors.TEXT, anchor="e").pack(side="right", padx=4)
            e = ctk.CTkEntry(row, width=60, justify="center", font=typography.BODY)
            e.insert(0, "0")
            e.pack(side="left", padx=4)
            e.bind("<KeyRelease>", lambda _e: recalc())
            cond = ctk.CTkOptionMenu(row, values=[COND_OK, COND_BAD], width=130, font=typography.SMALL,
                                     dropdown_font=typography.SMALL)
            cond.set(COND_OK)
            cond.pack(side="left", padx=4)
            state["rows"].append((it, e, cond))
        allb = ctk.CTkButton(body, text="تحديد كل المتبقي", command=fill_all, fg_color=colors.PANEL,
                             hover_color=colors.LINE, text_color=colors.TEXT, font=typography.SMALL)
        allb.pack(pady=8)
        confirm_btn.configure(state="normal")
        recalc()

    def lines():
        out = []
        for it, e, cond in state["rows"]:
            try:
                qv = float(e.get().replace("٫", ".") or 0)
            except ValueError:
                qv = 0
            if qv > 0:
                out.append({"sale_item_id": it["id"], "qty": qv, "restock": cond.get() == COND_OK})
        return out

    def fill_all():
        for it, e, _c in state["rows"]:
            e.delete(0, "end")
            e.insert(0, f"{it['remaining']:g}")
        recalc()

    def recalc():
        sale = state["sale"]
        if not sale:
            return
        from database.db_connector import get_connection
        try:
            amt, _tax = checkout.calc_refund(get_connection(), sale, lines())
            amt_lbl.configure(text=f"مبلغ المرتجع: {fmt_money(amt)}", text_color=colors.GOLD)
        except GPOSError as exc:
            amt_lbl.configure(text=str(exc), text_color=colors.RED)

    def do_refund():
        sale = state["sale"]
        ls = lines()
        if not sale or not ls:
            dialogs.show_error(win, "اختر كمية للاسترجاع")
            return
        if not dialogs.ask_yes_no(win, f"تأكيد الاسترجاع: {amt_lbl.cget('text')}؟"):
            return
        approver = ""
        while True:
            try:
                checkout.refund_partial(Session.user(), sale["id"], ls, approver)
                break
            except NeedsApproval as exc:
                ans = dialogs.ask_fields(win, "موافقة المدير", [
                    {"key": "pw", "label": str(exc) + "\nكلمة سر المدير", "password": True}])
                if not ans or not ans.get("pw"):
                    return
                approver = ans["pw"]
            except GPOSError as exc:
                dialogs.show_error(win, str(exc))
                return
        dialogs.show_info(win, "تم الاسترجاع ✔")
        if on_done:
            on_done()
        show_list()

    confirm_btn = ctk.CTkButton(bottom, text="تأكيد الاسترجاع", command=do_refund, state="disabled",
                                fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                                text_color=colors.DARK_TEXT, font=typography.font(13, "bold"))
    confirm_btn.pack(side="left")
    ctk.CTkButton(bottom, text="رجوع للقائمة", command=show_list, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT, font=typography.SMALL).pack(side="left", padx=6)
    q.bind("<KeyRelease>", show_list)
    show_list()
