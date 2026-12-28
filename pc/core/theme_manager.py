# -*- coding: utf-8 -*-
"""إدارة المظهر: داكن (افتراضي) أو فاتح، محفوظ في الإعدادات."""


def normalize(mode: str) -> str:
    from ui.styles import colors

    mode = str(mode).strip().lower()
    return mode if mode in colors.THEME_NAMES else "dark"


def apply_theme(mode: str = "dark", accent: str = None, accent_custom: str = None,
                dark_bg: str = None) -> str:
    import customtkinter as ctk

    from ui.styles import colors

    mode = normalize(mode)
    ctk.set_appearance_mode("light" if mode in colors.LIGHT_THEMES else "dark")
    ctk.set_default_color_theme("dark-blue")
    if accent is None:
        from database.db_initializer import get_setting

        accent = get_setting("accent", "gold")
        accent_custom = get_setting("accent_custom", "")
        dark_bg = get_setting("dark_bg", "warm")
    colors.apply_palette(mode, accent, accent_custom or "", dark_bg or "warm")
    return mode
