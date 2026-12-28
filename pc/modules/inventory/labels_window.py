# -*- coding: utf-8 -*-
"""شاشة ملصقات الباركود: توليد باركود داخلي للي ما عندهمش، وطباعة ملصقات PDF."""
import customtkinter as ctk

from core.exceptions import GPOSError
from core.session import Session
from modules.inventory import barcode_gen
from ui.components import dialogs
from ui.styles import colors, typography


def open_labels_window(parent) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("ملصقات الباركود")
    win.configure(fg_color=colors.PANEL)
    win.geometry("600x600")
    win.transient(parent.winfo_toplevel())
    win.grab_set()

    top = ctk.CTkFrame(win, fg_color="transparent")
    top.pack(fill="x", padx=14, pady=(12, 4))
    ctk.CTkLabel(top, text="حدّد عدد النسخ لكل صنف (0 = بدون طباعة)",
                 font=typography.SMALL, text_color=colors.MUTED).pack(side="right")
    ctk.CTkButton(top, text="🏷 ولّد باركود للي ما عندهمش", fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT, font=typography.BODY,
                  command=lambda: _gen()).pack(side="left")

    body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
    body.pack(fill="both", expand=True, padx=14, pady=6)

    bottom = ctk.CTkFrame(win, fg_color="transparent")
    bottom.pack(fill="x", padx=14, pady=(0, 12))
    ctk.CTkButton(bottom, text="🖨 اطبع PDF", fg_color=colors.GOLD2,
                  hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                  font=typography.font(13, "bold"), command=lambda: _print()).pack(side="left")

    state = {"rows": []}

    def _load():
        for w in body.winfo_children():
            w.destroy()
        state["rows"] = []
        prods = barcode_gen.products_for_labels()
        if not prods:
            ctk.CTkLabel(body, text="لا توجد أصناف", text_color=colors.MUTED,
                         font=typography.BODY).pack(pady=14)
        for p in prods:
            row = ctk.CTkFrame(body, fg_color="transparent")
            row.pack(fill="x", pady=1)
            e = ctk.CTkEntry(row, width=60, justify="center", font=typography.BODY)
            e.insert(0, "0")
            e.pack(side="left", padx=4)
            code = p["barcode"] or "(بدون باركود)"
            ctk.CTkLabel(row, text=f"{p['name']} · {code}", font=typography.SMALL,
                         text_color=colors.TEXT if p["barcode"] else colors.RED,
                         anchor="e").pack(side="right", padx=4)
            state["rows"].append((p, e))

    def _gen():
        try:
            n = barcode_gen.assign_missing(Session.user())
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        dialogs.show_info(win, f"اتولّد باركود داخلي لـ {n} صنف" if n else "كل الأصناف عندها باركود")
        _load()

    def _print():
        from tkinter import filedialog
        items = []
        for p, e in state["rows"]:
            try:
                copies = int(e.get() or "0")
            except ValueError:
                copies = 0
            if copies > 0:
                items.append({"name": p["name"], "barcode": p["barcode"],
                              "price": p["price"], "copies": copies})
        if not items:
            dialogs.show_error(win, "حدّد عدد نسخ لصنف واحد على الأقل")
            return
        path = filedialog.asksaveasfilename(
            parent=win, title="احفظ ملصقات الباركود", defaultextension=".pdf",
            initialfile="barcode-labels.pdf", filetypes=[("PDF", "*.pdf")])
        if not path:
            return
        try:
            barcode_gen.labels_pdf(items, path)
        except Exception as exc:
            dialogs.show_error(win, f"ما قدرناش نولّد الملصقات: {exc}")
            return
        dialogs.show_info(win, f"انحفظت الملصقات:\n{path}")

    _load()
