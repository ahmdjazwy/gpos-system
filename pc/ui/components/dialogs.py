# -*- coding: utf-8 -*-
"""حوارات رسائل وإدخال مشروطة (بدون tkinter.messagebox)."""
from typing import Dict, List, Optional

import customtkinter as ctk

from ui.styles import colors, typography


def _base_dialog(parent, title: str) -> ctk.CTkToplevel:
    win = ctk.CTkToplevel(parent)
    win.title(title)
    win.configure(fg_color=colors.PANEL)
    win.geometry("380x220")
    win.resizable(False, False)
    win.transient(parent.winfo_toplevel())
    win.grab_set()
    return win


def show_info(parent, message: str, title: str = "تم") -> None:
    win = _base_dialog(parent, title)
    ctk.CTkLabel(win, text=message, font=typography.BODY, text_color=colors.TEXT,
                 wraplength=330, justify="right").pack(expand=True, padx=20, pady=16)
    ctk.CTkButton(win, text="حسناً", command=win.destroy, fg_color=colors.GOLD2,
                  hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                  font=typography.font(13, "bold"), width=120).pack(pady=(0, 16))
    parent.winfo_toplevel().wait_window(win)


def show_error(parent, message: str, title: str = "خطأ") -> None:
    win = _base_dialog(parent, title)
    ctk.CTkLabel(win, text=message, font=typography.BODY, text_color=colors.RED,
                 wraplength=330, justify="right").pack(expand=True, padx=20, pady=16)
    ctk.CTkButton(win, text="حسناً", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.BODY, width=120).pack(pady=(0, 16))
    parent.winfo_toplevel().wait_window(win)


def ask_yes_no(parent, message: str, title: str = "تأكيد") -> bool:
    win = _base_dialog(parent, title)
    result = {"ok": False}
    ctk.CTkLabel(win, text=message, font=typography.BODY, text_color=colors.TEXT,
                 wraplength=330, justify="right").pack(expand=True, padx=20, pady=16)

    def yes():
        result["ok"] = True
        win.destroy()

    row = ctk.CTkFrame(win, fg_color="transparent")
    row.pack(pady=(0, 16))
    ctk.CTkButton(row, text="نعم", command=yes, fg_color=colors.GOLD2,
                  hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                  font=typography.font(13, "bold"), width=110).pack(side="right", padx=6)
    ctk.CTkButton(row, text="لا", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.BODY, width=110).pack(side="right", padx=6)
    parent.winfo_toplevel().wait_window(win)
    return result["ok"]


def ask_fields(parent, title: str, fields: List[Dict]) -> Optional[Dict]:
    """fields: [{key, label, placeholder?, password?}] → dict بالقيم أو None عند الإلغاء."""
    height = 120 + 62 * len(fields)
    win = ctk.CTkToplevel(parent)
    win.title(title)
    win.configure(fg_color=colors.PANEL)
    win.geometry(f"400x{height}")
    win.resizable(False, False)
    win.transient(parent.winfo_toplevel())
    win.grab_set()
    ctk.CTkLabel(win, text=title, font=typography.HEADING,
                 text_color=colors.GOLD).pack(pady=(14, 6))
    entries = {}
    for f in fields:
        ctk.CTkLabel(win, text=f["label"], font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=24)
        ent = ctk.CTkEntry(win, placeholder_text=f.get("placeholder", ""),
                           justify="right", font=typography.BODY,
                           show="*" if f.get("password") else "")
        ent.pack(fill="x", padx=24, pady=(2, 8))
        if f.get("value"):
            ent.insert(0, str(f["value"]))
        entries[f["key"]] = ent
    result: Dict[str, Optional[str]] = {"__ok__": None}

    def submit():
        result["__ok__"] = True
        for key, ent in entries.items():
            result[key] = ent.get()
        win.destroy()

    row = ctk.CTkFrame(win, fg_color="transparent")
    row.pack(pady=10)
    ctk.CTkButton(row, text="حفظ", command=submit, fg_color=colors.GOLD2,
                  hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                  font=typography.font(13, "bold"), width=120).pack(side="right", padx=6)
    ctk.CTkButton(row, text="إلغاء", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.BODY, width=120).pack(side="right", padx=6)
    parent.winfo_toplevel().wait_window(win)
    if not result["__ok__"]:
        return None
    result.pop("__ok__")
    return result


def ask_choice(parent, title: str, options: List[str]) -> Optional[str]:
    """يعرض أزرار اختيار (مثل خدمات المحفظة). يرجع النص المختار أو None."""
    height = 110 + 48 * max(1, len(options))
    win = ctk.CTkToplevel(parent)
    win.title(title)
    win.configure(fg_color=colors.PANEL)
    win.geometry(f"360x{min(height, 600)}")
    win.resizable(False, False)
    win.transient(parent.winfo_toplevel())
    win.grab_set()
    ctk.CTkLabel(win, text=title, font=typography.HEADING, text_color=colors.GOLD).pack(pady=(14, 8))
    result = {"v": None}

    def pick(v):
        result["v"] = v
        win.destroy()

    if not options:
        ctk.CTkLabel(win, text="لا توجد خيارات. أضفها من الإعدادات", font=typography.BODY,
                     text_color=colors.MUTED).pack(pady=10)
    for o in options:
        ctk.CTkButton(win, text=o, command=lambda v=o: pick(v), fg_color=colors.GOLD2,
                      hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                      font=typography.font(14, "bold"), height=38).pack(fill="x", padx=30, pady=4)
    ctk.CTkButton(win, text="إلغاء", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT, font=typography.BODY).pack(pady=8)
    parent.winfo_toplevel().wait_window(win)
    return result["v"]


def show_copy_text(parent, title: str, message: str, text: str) -> None:
    """يعرض نص جاهز للنسخ (فاتورة واتساب لما ما فيه رقم)."""
    win = _base_dialog(parent, title)
    win.geometry("460x420")
    ctk.CTkLabel(win, text=message, font=typography.BODY, text_color=colors.TEXT,
                 wraplength=400, justify="right").pack(padx=16, pady=(12, 6))
    box = ctk.CTkTextbox(win, width=420, height=240, font=typography.SMALL,
                         fg_color=colors.PANEL2, text_color=colors.TEXT)
    box.pack(padx=16, pady=6)
    box.insert("1.0", text)
    box.configure(state="disabled")

    def _copy():
        win.clipboard_clear()
        win.clipboard_append(text)
        btn.configure(text="انتسخ ✓")

    btn = ctk.CTkButton(win, text="نسخ النص", command=_copy, fg_color=colors.GOLD2,
                        hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                        font=typography.font(13, "bold"), width=140)
    btn.pack(pady=6)
    ctk.CTkButton(win, text="إغلاق", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.BODY, width=100).pack(pady=(0, 12))
    parent.winfo_toplevel().wait_window(win)


def show_payment_result(parent, ok: bool, title: str, lines: List[str],
                        buttons: List[str]) -> str:
    """شاشة نتيجة الدفع: تأكيد أو رفض، مع أزرار للخطوة الجاية.

    ترجّع نص الزر اللي انضغط (أول زر هو الأساسي).
    """
    win = _base_dialog(parent, title)
    win.geometry("420x300")
    result = {"choice": buttons[0] if buttons else ""}
    head = ctk.CTkLabel(win, text=("✔" if ok else "✖"), font=typography.font(34, "bold"),
                        text_color=(colors.GREEN if ok else colors.RED))
    head.pack(pady=(16, 0))
    ctk.CTkLabel(win, text=title, font=typography.font(18, "bold"),
                 text_color=(colors.GREEN if ok else colors.RED)).pack(pady=(2, 6))
    body = "\n".join([line for line in lines if line])
    if body:
        ctk.CTkLabel(win, text=body, font=typography.BODY, text_color=colors.TEXT,
                     wraplength=360, justify="right").pack(padx=20)
    row = ctk.CTkFrame(win, fg_color="transparent")
    row.pack(side="bottom", pady=16)

    def pick(value):
        result["choice"] = value
        win.destroy()

    for index, label in enumerate(buttons):
        primary = index == 0
        ctk.CTkButton(row, text=label, command=lambda v=label: pick(v),
                      fg_color=(colors.GOLD2 if primary else colors.PANEL2),
                      hover_color=(colors.GOLD_DARK if primary else colors.LINE),
                      text_color=(colors.DARK_TEXT if primary else colors.TEXT),
                      font=(typography.font(13, "bold") if primary else typography.BODY),
                      width=150).pack(side="right", padx=6)
    parent.winfo_toplevel().wait_window(win)
    return result["choice"]
