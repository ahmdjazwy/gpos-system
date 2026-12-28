# -*- coding: utf-8 -*-
"""شاشة المصروفات (للمدير)."""
from core.money import fmt_plain, mul_qty, to_m
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.session import Session
from modules.expenses import expenses as logic
from modules.expenses.expense_categories import add_category, list_categories
from ui.components import dialogs
from ui.components.cards import StatCard
from ui.components.tables import DataTable
from ui.styles import colors, typography

PERIODS = [("today", "اليوم"), ("7d", "آخر 7 أيام"), ("30d", "آخر 30 يوم"), ("all", "كل الفترة")]


class ExpensesPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.period = "30d"

        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 8))
        ctk.CTkLabel(top, text="المصروفات", font=typography.TITLE,
                     text_color=colors.GOLD).pack(side="right")
        bar = ctk.CTkFrame(top, fg_color="transparent")
        bar.pack(side="left")
        self.buttons = {}
        for key, label in PERIODS:
            b = ctk.CTkButton(bar, text=label, width=90, corner_radius=14,
                              command=lambda k=key: self._set(k), font=typography.SMALL,
                              fg_color=colors.PANEL2, hover_color=colors.LINE,
                              text_color=colors.TEXT)
            b.pack(side="right", padx=3)
            self.buttons[key] = b

        actions = ctk.CTkFrame(self, fg_color="transparent")
        actions.pack(fill="x", pady=4)
        ctk.CTkButton(actions, text="+ مصروف جديد", command=self._add,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT, font=typography.font(13, "bold")
                      ).pack(side="right", padx=4)
        ctk.CTkButton(actions, text="+ تصنيف جديد", command=self._add_cat,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)

        self.cards = ctk.CTkFrame(self, fg_color="transparent")
        self.cards.pack(fill="x", pady=4)
        ctk.CTkLabel(self, text="اضغط على مصروف لحذفه", font=typography.SMALL,
                     text_color=colors.MUTED).pack(anchor="e")
        self.table = DataTable(self, [("created_at", "التاريخ"), ("category", "التصنيف"),
                                      ("amount", "المبلغ"), ("notes", "ملاحظات"),
                                      ("username", "المستخدم")],
                               on_row_click=self._delete)
        self.table.pack(fill="both", expand=True)
        self.refresh()

    def _set(self, key):
        self.period = key
        self.refresh()

    def refresh(self) -> None:
        for k, b in self.buttons.items():
            b.configure(fg_color=colors.GOLD2 if k == self.period else colors.PANEL2,
                        text_color=colors.DARK_TEXT if k == self.period else colors.TEXT)
        for w in self.cards.winfo_children():
            w.destroy()
        StatCard(self.cards, "إجمالي المصروفات", fmt_money(logic.total_expenses(self.period)),
                 colors.RED).pack(side="right", padx=5, fill="x", expand=True)
        for r in logic.expenses_by_category(self.period)[:2]:
            StatCard(self.cards, r["category"], fmt_money(r["total"]),
                     colors.TEXT).pack(side="right", padx=5, fill="x", expand=True)
        rows = logic.list_expenses(self.period)
        self.table.set_rows([{**r, "amount": fmt_plain(r['amount']), "username": r["username"] or ""}
                             for r in rows])

    def _add(self) -> None:
        cats = "، ".join(list_categories())
        v = dialogs.ask_fields(self, "مصروف جديد", [
            {"key": "category", "label": f"التصنيف ({cats})"},
            {"key": "amount", "label": "المبلغ (د.ل)"},
            {"key": "notes", "label": "ملاحظات"}])
        if v is None:
            return
        try:
            logic.add_expense(Session.user(), v["category"], to_m(v["amount"]), v["notes"])
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.refresh()
        self.controller.refresh()

    def _add_cat(self) -> None:
        v = dialogs.ask_fields(self, "تصنيف جديد", [{"key": "name", "label": "اسم التصنيف"}])
        if v is None:
            return
        try:
            add_category(Session.user(), v["name"])
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))

    def _delete(self, row) -> None:
        if not dialogs.ask_yes_no(self, f"حذف المصروف ({row['category']} - {row['amount']})؟"):
            return
        # الصف المعروض فيه id لأن DataTable يمرر القاموس كامل
        try:
            logic.delete_expense(Session.user(), row["id"])
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.refresh()
        self.controller.refresh()
