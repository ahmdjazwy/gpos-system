# -*- coding: utf-8 -*-
"""شاشة تسجيل الدخول."""
import customtkinter as ctk

import config
from core.exceptions import GPOSError
from core.localization import tr
from modules.authentication.logout import authenticate
from ui.styles import colors, typography


class LoginFrame(ctk.CTkFrame):
    def __init__(self, master, on_success):
        super().__init__(master, fg_color=colors.BG)
        self.on_success = on_success

        card = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=16,
                            border_color=colors.LINE, border_width=1, width=380)
        card.place(relx=0.5, rely=0.5, anchor="center")
        card.pack_propagate(False)
        card.configure(height=480)

        try:
            from PIL import Image

            self._logo = ctk.CTkImage(light_image=Image.open(config.LOGO_PNG),
                                      dark_image=Image.open(config.LOGO_PNG), size=(72, 72))
            ctk.CTkLabel(card, image=self._logo, text="").pack(pady=(20, 2))
        except Exception:
            pass
        ctk.CTkLabel(card, text="G-POS Pro", font=typography.font(24, "bold"),
                     text_color=colors.GOLD).pack(pady=(0, 2))
        ctk.CTkLabel(card, text=tr("login"), font=typography.HEADING,
                     text_color=colors.TEXT).pack(pady=(0, 18))

        ctk.CTkLabel(card, text=tr("username"), font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=32)
        self.username = ctk.CTkEntry(card, justify="right", font=typography.BODY, height=38)
        self.username.pack(fill="x", padx=32, pady=(2, 10))

        ctk.CTkLabel(card, text=tr("password"), font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=32)
        self.password = ctk.CTkEntry(card, justify="right", font=typography.BODY,
                                     height=38, show="*")
        self.password.pack(fill="x", padx=32, pady=(2, 6))
        self.password.bind("<Return>", lambda e: self._do_login())

        self.error = ctk.CTkLabel(card, text="", font=typography.SMALL,
                                  text_color=colors.RED)
        self.error.pack()

        ctk.CTkButton(card, text=tr("sign_in"), command=self._do_login,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT, font=typography.font(14, "bold"),
                      height=42).pack(fill="x", padx=32, pady=(8, 10))

        if not config.RELEASE:
            ctk.CTkLabel(card,
                         text=tr("login_hint").format(u=config.DEFAULT_ADMIN_USERNAME,
                                                      p=config.DEFAULT_ADMIN_PASSWORD),
                         font=typography.font(10), text_color=colors.MUTED,
                         wraplength=300).pack(pady=(0, 10))
        self._license_banner(card)
        self.username.focus_set()

    def _license_banner(self, card) -> None:
        try:
            from services.license_service import license_status

            st = license_status()
        except Exception:
            return
        if st["state"] == "trial":
            text, color = f"نسخة تجريبية: باقي {st['days_left']} يوم", colors.GOLD
        elif st["state"] == "licensed":
            text, color = "نسخة مرخّصة ✓", colors.GREEN
        else:
            return
        ctk.CTkLabel(card, text=text, font=typography.SMALL, text_color=color).pack()

    def _do_login(self) -> None:
        try:
            user = authenticate(self.username.get(), self.password.get())
        except GPOSError as exc:
            self.error.configure(text=str(exc))
            return
        if user is None:
            self.error.configure(text=tr("wrong_credentials"))
            return
        if config.RELEASE and self.password.get() == config.DEFAULT_ADMIN_PASSWORD:
            if not self._force_change(user):
                return
        self.on_success(user)

    def _force_change(self, user) -> bool:
        """نسخة البيع: كلمة السر الافتراضية لازم تتغير قبل الدخول."""
        from modules.authentication.password_manager import set_new_password
        from ui.components import dialogs

        while True:
            ans = dialogs.ask_fields(self, "غيّر كلمة السر الافتراضية", [
                {"key": "p1", "label": "كلمة سر جديدة (6 أحرف على الأقل)", "password": True},
                {"key": "p2", "label": "أعد كتابتها", "password": True}])
            if not ans:
                self.error.configure(text="لازم تغيير كلمة السر الافتراضية للدخول")
                return False
            if ans.get("p1") != ans.get("p2"):
                dialogs.show_error(self, "الكلمتان غير متطابقتين")
                continue
            try:
                set_new_password(user["id"], ans["p1"], user.get("username", ""))
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                continue
            return True
