# -*- coding: utf-8 -*-
"""بطاقة إحصائية للوحات."""
import customtkinter as ctk

from ui.styles import colors, typography


class StatCard(ctk.CTkFrame):
    def __init__(self, master, label: str, value: str = "-", accent: str = colors.GOLD):
        super().__init__(master, fg_color=colors.PANEL, corner_radius=12,
                         border_color=colors.LINE, border_width=1)
        self._accent = accent
        self.label = ctk.CTkLabel(self, text=label, font=typography.SMALL,
                                  text_color=colors.MUTED)
        self.label.pack(pady=(12, 2))
        self.value = ctk.CTkLabel(self, text=value, font=typography.BIG_NUMBER,
                                  text_color=accent)
        self.value.pack(pady=(0, 12))

    def set_value(self, value: str) -> None:
        self.value.configure(text=value)
