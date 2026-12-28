# -*- coding: utf-8 -*-
"""لوحة التحكم الرئيسية."""
import customtkinter as ctk

from config import fmt_money
from core.localization import tr
from modules.dashboard.notifications import current_notifications
from modules.dashboard.statistics import dashboard_stats
from ui.components.cards import StatCard
from ui.styles import colors, typography


class DashboardPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller

        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 10))
        ctk.CTkLabel(top, text=tr("control_panel"), font=typography.TITLE,
                     text_color=colors.GOLD).pack(side="right")
        ctk.CTkButton(top, text=tr("refresh"), command=self.refresh,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.SMALL,
                      width=80).pack(side="left")

        self.cards_frame = ctk.CTkFrame(self, fg_color="transparent")
        self.cards_frame.pack(fill="x")

        self.notes_frame = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                                        border_color=colors.LINE, border_width=1)
        self.notes_frame.pack(fill="both", expand=True, pady=(12, 0))

        self.refresh()

    def refresh(self) -> None:
        for w in self.cards_frame.winfo_children():
            w.destroy()
        stats = dashboard_stats()
        cards = [
            (tr("sales_today"), fmt_money(stats["today_revenue"]), colors.GOLD),
            (tr("profit_today"), fmt_money(stats["today_profit"]), colors.GREEN),
            (tr("invoices_today"), str(stats["today_invoices"]), colors.GOLD),
            (tr("active_items"), str(stats["products_count"]), colors.TEXT),
            (tr("low_stock_card"), str(stats["low_stock_count"]),
             colors.RED if stats["low_stock_count"] else colors.GREEN),
        ]
        self._cards = []
        for i, (label, value, accent) in enumerate(cards):
            card = StatCard(self.cards_frame, label, value, accent)
            card.grid(row=0, column=i, sticky="nsew", padx=5, pady=5)
            self.cards_frame.grid_columnconfigure(i, weight=1)

        for w in self.notes_frame.winfo_children():
            w.destroy()
        ctk.CTkLabel(self.notes_frame, text=tr("alerts"), font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        notes = current_notifications()
        if not notes:
            ctk.CTkLabel(self.notes_frame, text=tr("no_alerts"),
                         font=typography.BODY, text_color=colors.MUTED).pack(
                anchor="e", padx=14, pady=6)
        for note in notes:
            ctk.CTkLabel(self.notes_frame, text="• " + note, font=typography.BODY,
                         text_color=colors.RED).pack(anchor="e", padx=14, pady=2)
