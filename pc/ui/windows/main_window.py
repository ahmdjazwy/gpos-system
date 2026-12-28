# -*- coding: utf-8 -*-
"""النافذة الرئيسية: شريط علوي + شريط جانبي + منطقة محتوى."""
import customtkinter as ctk

from database.db_initializer import get_setting
from ui.components.header import Header
from ui.components.sidebar import Sidebar
from ui.styles import colors


class MainWindow(ctk.CTkFrame):
    def __init__(self, master, nav_items, on_nav, on_logout,
                 on_low_stock_click=None, on_change_password=None):
        super().__init__(master, fg_color=colors.BG)
        self.pack(fill="both", expand=True)

        self.header = Header(
            self,
            store_name=get_setting("store_name", "G-POS Pro"),
            store_subtitle=get_setting("store_subtitle", ""),
            on_logout=on_logout,
            on_low_stock_click=on_low_stock_click,
            on_change_password=on_change_password,
        )
        self.header.pack(fill="x", side="top")

        body = ctk.CTkFrame(self, fg_color=colors.BG)
        body.pack(fill="both", expand=True)

        self.sidebar = Sidebar(body, nav_items, on_nav)
        self.sidebar.pack(side="right", fill="y")

        self.content = ctk.CTkFrame(body, fg_color=colors.BG)
        self.content.pack(side="left", fill="both", expand=True, padx=10, pady=10)

        self._current = None

    def show_pane(self, pane) -> None:
        if self._current is not None:
            self._current.destroy()
        self._current = pane
        self._current.pack(fill="both", expand=True)

    def set_active_nav(self, key: str) -> None:
        self.sidebar.set_active(key)

    def set_low_stock(self, count: int) -> None:
        self.header.set_low_stock(count)
