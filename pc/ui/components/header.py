# -*- coding: utf-8 -*-
"""الشريط العلوي: اسم المتجر، المستخدم الحالي، تنبيه المخزون، الخروج."""
import customtkinter as ctk

from core.localization import tr
from core.session import Session
from ui.styles import colors, typography


class Header(ctk.CTkFrame):
    def __init__(self, master, store_name: str, store_subtitle: str,
                 on_logout, on_low_stock_click=None, on_change_password=None):
        super().__init__(master, fg_color=colors.PANEL, corner_radius=0, height=64)
        self.pack_propagate(False)

        brand = ctk.CTkFrame(self, fg_color="transparent")
        brand.pack(side="right", padx=16, pady=8)
        ctk.CTkLabel(brand, text=store_name, font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e")
        if store_subtitle:
            ctk.CTkLabel(brand, text=store_subtitle, font=typography.SMALL,
                         text_color=colors.MUTED).pack(anchor="e")

        left = ctk.CTkFrame(self, fg_color="transparent")
        left.pack(side="left", padx=12)

        self.stock_badge = ctk.CTkButton(
            left, text="", fg_color=colors.PANEL2, hover_color=colors.LINE,
            text_color=colors.RED, font=typography.SMALL, corner_radius=14,
            command=(on_low_stock_click or (lambda: None)))
        self.set_low_stock(0)

        user = Session.user() or {}
        ctk.CTkButton(left, text=tr("logout"), command=on_logout, fg_color=colors.PANEL2,
                      hover_color=colors.LINE, text_color=colors.TEXT,
                      font=typography.SMALL, width=64).pack(side="left", padx=4)
        if on_change_password:
            ctk.CTkButton(left, text=tr("change_password"), command=on_change_password,
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.TEXT, font=typography.SMALL,
                          width=88).pack(side="left", padx=4)
        ctk.CTkLabel(left, text=f"👤 {user.get('full_name') or user.get('username', '')}",
                     font=typography.BODY, text_color=colors.TEXT).pack(side="left", padx=8)

    def set_low_stock(self, count: int) -> None:
        if count > 0:
            self.stock_badge.configure(text=f"⚠ {tr('low_stock')}: {count}")
            self.stock_badge.pack(side="left", padx=4)
        else:
            self.stock_badge.pack_forget()
