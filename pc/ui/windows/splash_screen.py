# -*- coding: utf-8 -*-
"""شاشة البداية: الشعار وشريط التحميل."""
import customtkinter as ctk
from PIL import Image

import config
from core import branding
from core.localization import tr
from ui.styles import colors, typography


class SplashScreen(ctk.CTkToplevel):
    def __init__(self, master):
        super().__init__(master)
        self.title(config.APP_NAME)
        self.configure(fg_color=colors.BG)
        self.resizable(False, False)
        self.overrideredirect(True)
        w, h = 500, 470
        self.update_idletasks()
        x = (self.winfo_screenwidth() - w) // 2
        y = (self.winfo_screenheight() - h) // 2
        self.geometry(f"{w}x{h}+{x}+{y}")

        import random
        # v1.5: verse only, no surah-name line (Ahmed, Dec 5), same as the phone
        vt, _vr = random.choice(branding.VERSES)
        n = len(vt)
        fsz = 22 if n < 45 else 18 if n < 100 else 15
        ctk.CTkLabel(self, text="\uFD3F " + vt + " \uFD3E", font=typography.font(fsz, "bold"),
                     text_color=colors.GOLD, wraplength=420, justify="center").pack(pady=(24, 2), padx=20)
        try:
            self._logo = ctk.CTkImage(light_image=Image.open(config.LOGO_PNG),
                                      dark_image=Image.open(config.LOGO_PNG), size=(96, 96))
            ctk.CTkLabel(self, image=self._logo, text="").pack(pady=(14, 4))
        except Exception:
            pass
        ctk.CTkLabel(self, text="G-POS Pro", font=typography.font(30, "bold"),
                     text_color=colors.GOLD).pack()
        ctk.CTkLabel(self, text=tr("app_subtitle"),
                     font=typography.BODY, text_color=colors.MUTED).pack()
        ctk.CTkLabel(self, text=f"v{config.APP_VERSION}",
                     font=typography.font(10), text_color=colors.MUTED).pack(pady=(2, 0))
        self.progress = ctk.CTkProgressBar(self, width=260, progress_color=colors.GOLD2,
                                           fg_color=colors.PANEL2)
        self.progress.pack(pady=22)
        self.progress.set(0)

    def set_progress(self, value: float) -> None:
        self.progress.set(value)
        self.update_idletasks()
        self.update()
