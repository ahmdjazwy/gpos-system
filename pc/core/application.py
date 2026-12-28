# -*- coding: utf-8 -*-
"""جذر التطبيق: نافذة Tk الرئيسية، شاشة البداية، ودورة الدخول."""
import sys

import customtkinter as ctk

import config
from core.localization import set_language, tr
from core.theme_manager import apply_theme
from database.db_initializer import get_setting, initialize_database
from ui.styles import colors, typography
from ui.styles.typography import resolve_fonts


class GPOSApp(ctk.CTk):
    def __init__(self):
        super().__init__()
        self.withdraw()

        # التهيئة بالترتيب: قاعدة البيانات ثم اللغة والمظهر المحفوظان
        initialize_database()
        from database.db_initializer import seed_starter_products, set_setting
        if not get_setting("starter_seeded", ""):
            if not config.RELEASE:
                seed_starter_products()
            set_setting("starter_seeded", "1")
        set_language(get_setting("language", "ar"))
        apply_theme(get_setting("theme", "dark"))
        resolve_fonts()

        self.title(f"{config.APP_NAME} · {config.APP_STAGE}")
        self.geometry("1200x760")
        self.minsize(1000, 640)
        self.configure(fg_color=colors.BG)
        self._center(1200, 760)
        self._set_icon()
        self._login_frame = None
        self._controller = None

        self._run_splash()
        self.deiconify()
        self.show_login()

    def _center(self, w: int, h: int) -> None:
        self.update_idletasks()
        x = (self.winfo_screenwidth() - w) // 2
        y = (self.winfo_screenheight() - h) // 2
        self.geometry(f"{w}x{h}+{x}+{y}")

    def _set_icon(self) -> None:
        try:
            if sys.platform.startswith("win"):
                self.iconbitmap(str(config.ICON_ICO))
            else:
                from tkinter import PhotoImage

                self._icon_img = PhotoImage(file=str(config.LOGO_PNG))
                self.iconphoto(True, self._icon_img)
        except Exception:
            pass

    def _run_splash(self) -> None:
        import time

        from ui.windows.splash_screen import SplashScreen

        splash = SplashScreen(self)
        steps = (0.25, 0.5, 0.8, 1.0)
        for value in steps:
            splash.set_progress(value)
            time.sleep(0.12)
        splash.destroy()

    def show_login(self) -> None:
        from modules.authentication.login import LoginFrame

        if self._login_frame is not None:
            self._login_frame.destroy()
        from services.license_service import is_usable

        if not is_usable():
            from ui.windows.activation_screen import ActivationFrame

            self._login_frame = ActivationFrame(self, on_done=self.show_login)
            self._login_frame.pack(fill="both", expand=True)
            return
        self._login_frame = LoginFrame(self, on_success=self._on_login)
        self._login_frame.pack(fill="both", expand=True)

    def _on_login(self, user) -> None:
        from core.app_controller import AppController

        if self._login_frame is not None:
            self._login_frame.destroy()
            self._login_frame = None
        if (user or {}).get("role") == "admin":
            try:
                from services.backup_service import auto_backup_daily

                auto_backup_daily()
            except Exception:
                pass
        self._controller = AppController(self)
        self._controller.start()

    def run(self) -> None:
        self.mainloop()


def show_version_label(parent) -> None:
    ctk.CTkLabel(parent, text=f"v{config.APP_VERSION}",
                 font=typography.SMALL, text_color=colors.MUTED).pack(side="bottom", pady=6)
