# -*- coding: utf-8 -*-
"""سجل العمليات (للمدير): من عمل ماذا ومتى."""
import customtkinter as ctk

from modules.audit.audit_log import list_logs
from ui.components.tables import DataTable
from ui.styles import colors, typography

class AuditPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        ctk.CTkLabel(self, text="سجل العمليات", font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e", pady=(0, 8))
        self.table = DataTable(self, [("created_at", "الوقت"), ("username", "المستخدم"),
                                      ("action_label", "العملية"), ("details", "التفاصيل")])
        self.table.pack(fill="both", expand=True)
        self.refresh()

    def refresh(self) -> None:
        self.table.set_rows([{**r, "username": r["username"] or "-"} for r in list_logs()])
