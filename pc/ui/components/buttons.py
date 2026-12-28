# -*- coding: utf-8 -*-
"""أزرار موحدة الستايل."""
import customtkinter as ctk

from ui.styles import colors, typography


def PrimaryButton(master, text, command=None, **kw) -> ctk.CTkButton:
    return ctk.CTkButton(master, text=text, command=command,
                         fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                         text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                         corner_radius=8, **kw)


def SecondaryButton(master, text, command=None, **kw) -> ctk.CTkButton:
    return ctk.CTkButton(master, text=text, command=command,
                         fg_color=colors.PANEL2, hover_color=colors.LINE,
                         text_color=colors.TEXT, border_color=colors.LINE,
                         border_width=1, font=typography.BODY,
                         corner_radius=8, **kw)


def DangerButton(master, text, command=None, **kw) -> ctk.CTkButton:
    return ctk.CTkButton(master, text=text, command=command,
                         fg_color=colors.RED, hover_color=colors.RED_DARK,
                         text_color="#ffffff", font=typography.BODY,
                         corner_radius=8, **kw)


def NavButton(master, text, command=None, **kw) -> ctk.CTkButton:
    return ctk.CTkButton(master, text=text, command=command,
                         fg_color="transparent", hover_color=colors.PANEL2,
                         text_color=colors.MUTED, anchor="e",
                         font=typography.font(14), corner_radius=8, height=40, **kw)
