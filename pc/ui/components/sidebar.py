# -*- coding: utf-8 -*-
"""الشريط الجانبي للتنقل (يمين الشاشة)."""
from typing import Callable, Dict, List

import customtkinter as ctk
from PIL import Image

import config
from ui.components.buttons import NavButton
from ui.styles import colors, typography


class Sidebar(ctk.CTkFrame):
    def __init__(self, master, items: List[Dict], on_select: Callable[[str], None]):
        """items: [{key, title}]"""
        super().__init__(master, fg_color=colors.PANEL, corner_radius=0, width=190)
        self.pack_propagate(False)
        self.on_select = on_select
        self.buttons: Dict[str, ctk.CTkButton] = {}

        try:
            self._logo = ctk.CTkImage(light_image=Image.open(config.LOGO_PNG_SMALL),
                                      dark_image=Image.open(config.LOGO_PNG_SMALL),
                                      size=(64, 64))
            ctk.CTkLabel(self, image=self._logo, text="").pack(pady=(14, 2))
        except Exception:
            pass
        ctk.CTkLabel(self, text="G-POS Pro", font=typography.font(13, "bold"),
                     text_color=colors.GOLD).pack(pady=(0, 10))
        for item in items:
            btn = NavButton(self, text=item["title"],
                            command=lambda k=item["key"]: self.select(k))
            btn.pack(fill="x", padx=10, pady=2)
            self.buttons[item["key"]] = btn

    def select(self, key: str) -> None:
        self.set_active(key)
        self.on_select(key)

    def set_active(self, key: str) -> None:
        for k, btn in self.buttons.items():
            if k == key:
                btn.configure(fg_color=colors.GOLD2, text_color=colors.DARK_TEXT,
                              font=typography.font(14, "bold"))
            else:
                btn.configure(fg_color="transparent", text_color=colors.MUTED,
                              font=typography.font(14))
