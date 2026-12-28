# -*- coding: utf-8 -*-
"""شاشة الجرد الدوري: بدء جلسة، إدخال الكميات الفعلية، اعتماد المدير بسبب إلزامي أو إلغاء."""
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.session import Session
from modules.inventory import stocktake
from ui.components import dialogs
from ui.styles import colors, typography


def open_stocktake_window(parent, on_done=None) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("الجرد الدوري")
    win.configure(fg_color=colors.PANEL)
    win.geometry("640x640")
    win.transient(parent.winfo_toplevel())
    win.grab_set()

    state = {"sid": None, "rows": []}

    top = ctk.CTkFrame(win, fg_color="transparent")
    top.pack(fill="x", padx=14, pady=(12, 4))
    title = ctk.CTkLabel(top, text="", font=typography.font(14, "bold"), text_color=colors.GOLD)
    title.pack(side="right")
    summary = ctk.CTkLabel(win, text="", font=typography.SMALL, text_color=colors.MUTED,
                           justify="right")
    summary.pack(fill="x", padx=14)

    body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
    body.pack(fill="both", expand=True, padx=14, pady=6)

    bottom = ctk.CTkFrame(win, fg_color="transparent")
    bottom.pack(fill="x", padx=14, pady=(0, 12))
    approve_btn = ctk.CTkButton(bottom, text="✔ اعتماد الجرد", fg_color=colors.GOLD2,
                                hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                                font=typography.font(13, "bold"), command=lambda: _approve())
    approve_btn.pack(side="right", padx=4)
    cancel_btn = ctk.CTkButton(bottom, text="إلغاء الجرد", fg_color=colors.PANEL2,
                               hover_color=colors.LINE, text_color=colors.RED,
                               font=typography.BODY, command=lambda: _cancel())
    cancel_btn.pack(side="right", padx=4)
    ctk.CTkButton(bottom, text="تحديث الملخص", fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY,
                  command=lambda: _summary()).pack(side="left", padx=4)

    def clear_body():
        for w in body.winfo_children():
            w.destroy()
        state["rows"] = []

    def _start():
        data = dialogs.ask_fields(win, "بدء جرد جديد", [
            {"key": "note", "label": "ملاحظة (اختياري)", "value": ""}])
        if data is None:
            return
        try:
            sid = stocktake.start(Session.user(), data.get("note", ""))
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        state["sid"] = sid
        _load()

    def _load():
        clear_body()
        st = stocktake.current_open()
        if not st:
            state["sid"] = None
            title.configure(text="لا يوجد جرد مفتوح")
            summary.configure(text="")
            approve_btn.configure(state="disabled")
            cancel_btn.configure(state="disabled")
            ctk.CTkButton(body, text="＋ ابدأ جرد جديد", command=_start,
                          fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                          text_color=colors.DARK_TEXT,
                          font=typography.font(13, "bold")).pack(pady=20)
            return
        state["sid"] = st["id"]
        title.configure(text=f"جرد مفتوح #{st['id']} · بدأ {st['created_at'][:16].replace('T', ' ')}")
        approve_btn.configure(state="normal" if Session.user().get("role") == "admin" else "disabled")
        cancel_btn.configure(state="normal")
        its = stocktake.items(st["id"])
        if not its:
            ctk.CTkLabel(body, text="لا توجد أصناف متتبعة المخزون", text_color=colors.MUTED,
                         font=typography.BODY).pack(pady=14)
        for it in its:
            row = ctk.CTkFrame(body, fg_color="transparent")
            row.pack(fill="x", pady=2)
            diff_lbl = ctk.CTkLabel(row, text="", width=90, font=typography.SMALL,
                                    text_color=colors.MUTED)
            diff_lbl.pack(side="left", padx=4)
            e = ctk.CTkEntry(row, width=80, justify="center", font=typography.BODY,
                             placeholder_text="—")
            if it["counted_qty"] is not None:
                e.insert(0, f"{it['counted_qty']:g}")
            e.pack(side="left", padx=4)
            ctk.CTkLabel(row, text=f"{it['name']} · النظام: {it['system_qty']:g}",
                         font=typography.SMALL, text_color=colors.TEXT,
                         anchor="e").pack(side="right", padx=4)
            state["rows"].append((it, e, diff_lbl))
            e.bind("<FocusOut>", lambda _ev: _save_counts(silent=True))
            e.bind("<Return>", lambda _ev: _save_counts(silent=True))
        _summary()

    def _save_counts(silent=False):
        sid = state.get("sid")
        if not sid:
            return
        try:
            for it, e, _lbl in state["rows"]:
                raw = e.get().strip()
                val = None if raw in ("", "—") else float(raw)
                if val != it["counted_qty"]:
                    stocktake.set_count(Session.user(), it["id"], val)
                    it["counted_qty"] = val
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, f"تحقق من الكميات: {exc}")
            return
        its = {i["id"]: i for i in stocktake.items(sid)}
        for it, _e, lbl in state["rows"]:
            cur = its.get(it["id"])
            if cur and cur["diff"] is not None:
                d = cur["diff"]
                lbl.configure(text=f"{d:+g}", text_color=(colors.RED if d < 0 else
                              (colors.GREEN if d > 0 else colors.MUTED)))
            else:
                lbl.configure(text="—", text_color=colors.MUTED)
        _summary()
        if not silent:
            dialogs.show_info(win, "انحفظت الكميات")

    def _summary():
        sid = state.get("sid")
        if not sid:
            return
        r = stocktake.report(sid)
        summary.configure(
            text=(f"المعدود: {r['counted']} من {r['total']} · "
                  f"العجز: {r['shortage_qty']:g} ({fmt_money(r['shortage_value'])}) · "
                  f"الزيادة: {r['surplus_qty']:g} ({fmt_money(r['surplus_value'])})"))

    def _approve():
        _save_counts(silent=True)
        data = dialogs.ask_fields(win, "اعتماد الجرد", [
            {"key": "reason", "label": "سبب الاعتماد (إلزامي)", "value": ""}])
        if not data:
            return
        try:
            n = stocktake.approve(Session.user(), state["sid"], data.get("reason", ""))
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        dialogs.show_info(win, f"اعتمد الجرد واتعدّل مخزون {n} صنف")
        win.destroy()
        if on_done:
            on_done()

    def _cancel():
        if not dialogs.ask_yes_no(win, "إلغاء الجرد المفتوح؟ الكميات المدخلة تضيع"):
            return
        try:
            stocktake.cancel(Session.user(), state["sid"])
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        _load()

    _load()
