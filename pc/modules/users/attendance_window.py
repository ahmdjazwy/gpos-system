# -*- coding: utf-8 -*-
"""نافذة الحضور والانصراف: تسجيل حضور الموظفين ومتابعة ساعاتهم."""
import customtkinter as ctk

from core.exceptions import GPOSError
from core.session import Session
from modules.users import attendance as att
from ui.components import dialogs
from ui.components.tables import DataTable
from ui.styles import colors, typography

COLUMNS = [("full_name", "الموظف"), ("check_in", "حضور"), ("check_out", "انصراف"),
           ("hours", "ساعات"), ("state", "الحالة")]


def open_attendance_window(parent) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("الحضور والانصراف")
    win.geometry("760x600")
    win.transient(parent)

    ctk.CTkLabel(win, text="حضور اليوم", font=typography.HEADING,
                 text_color=colors.GOLD).pack(anchor="e", padx=16, pady=(12, 2))
    picked = ctk.CTkLabel(win, text="اضغط على اسم الموظف لتحديده", font=typography.SMALL,
                          text_color=colors.MUTED, anchor="e")
    picked.pack(fill="x", padx=16)

    sel = {"row": None}

    def on_row(row) -> None:
        sel["row"] = row
        picked.configure(text=f"المحدد: {row['full_name']} ({row['state']})")

    table = DataTable(win, COLUMNS, on_row_click=on_row)
    table.pack(fill="both", expand=True, padx=16, pady=6)

    def refresh() -> None:
        rows = [{**r, "hours": f"{r['hours']:g}", "_state": r["state"]} for r in att.today_rows()]
        table.set_rows(rows, highlight=lambda r: (colors.GREEN if r["_state"] == "حاضر"
                                                 else colors.MUTED if r["_state"] == "منصرف"
                                                 else colors.RED))
        sel["row"] = None
        picked.configure(text="اضغط على اسم الموظف لتحديده")

    def _mark(kind: str) -> None:
        row = sel["row"]
        if not row:
            dialogs.show_error(win, "اختر الموظف من الجدول أولاً")
            return
        try:
            if kind == "in":
                t = att.check_in(Session.user(), row["user_id"])
                dialogs.show_info(win, f"تم تسجيل حضور {row['full_name']} الساعة {t}")
            else:
                t = att.check_out(Session.user(), row["user_id"])
                dialogs.show_info(win, f"تم تسجيل انصراف {row['full_name']} الساعة {t}")
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh()

    bar = ctk.CTkFrame(win, fg_color="transparent")
    bar.pack(fill="x", padx=16, pady=(0, 6))
    ctk.CTkButton(bar, text="✔ تسجيل حضور", command=lambda: _mark("in"), fg_color=colors.GOLD2,
                  hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                  font=typography.font(13, "bold")).pack(side="right", padx=4)
    ctk.CTkButton(bar, text="⏹ تسجيل انصراف", command=lambda: _mark("out"), fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.font(13, "bold")).pack(side="right", padx=4)

    summary = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL, corner_radius=10, height=170)
    summary.pack(fill="x", padx=16, pady=(4, 12))
    ctk.CTkLabel(summary, text="ملخّص آخر 30 يوم", font=typography.SMALL,
                 text_color=colors.GOLD).pack(anchor="e", padx=8)
    rows = att.summary(30)
    if not rows:
        ctk.CTkLabel(summary, text="ما فيه سجلات حضور بعد", font=typography.SMALL,
                     text_color=colors.MUTED).pack(anchor="e", padx=8)
    for r in rows:
        ctk.CTkLabel(summary, text=f"{r['name']} · {r['days']} يوم · {r['hours']:g} ساعة",
                     font=typography.SMALL, text_color=colors.TEXT,
                     anchor="e").pack(fill="x", padx=8, pady=1)

    refresh()
