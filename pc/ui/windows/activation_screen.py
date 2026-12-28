# -*- coding: utf-8 -*-
"""شاشة تفعيل الترخيص (تظهر عند انتهاء التجربة، وتُستعمل أيضاً من الإعدادات)."""
import customtkinter as ctk

from licensing import license_manager
from licensing.device_manager import machine_id
from ui.styles import colors, typography


class ActivationFrame(ctk.CTkFrame):
    def __init__(self, master, on_done):
        super().__init__(master, fg_color=colors.BG)
        self.on_done = on_done
        card = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=16,
                            border_color=colors.LINE, border_width=1, width=520, height=470)
        card.place(relx=0.5, rely=0.5, anchor="center")
        card.pack_propagate(False)
        ctk.CTkLabel(card, text="انتهت الفترة التجريبية", font=typography.font(22, "bold"),
                     text_color=colors.GOLD).pack(pady=(26, 6))
        ctk.CTkLabel(card, text="لمواصلة الاستعمال أرسل بصمة جهازك للمطوّر لتستلم مفتاح الترخيص",
                     font=typography.SMALL, text_color=colors.MUTED, wraplength=440,
                     justify="center").pack(pady=(0, 12))
        ctk.CTkLabel(card, text="بصمة الجهاز", font=typography.SMALL,
                     text_color=colors.MUTED).pack()
        mid = ctk.CTkEntry(card, justify="center", font=typography.font(16, "bold"), width=300)
        mid.insert(0, machine_id())
        mid.configure(state="readonly")
        mid.pack(pady=(2, 6))
        ctk.CTkButton(card, text="نسخ البصمة", width=120, command=self._copy,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.SMALL).pack(pady=(0, 14))
        ctk.CTkLabel(card, text="مفتاح الترخيص", font=typography.SMALL,
                     text_color=colors.MUTED).pack()
        self.key = ctk.CTkEntry(card, justify="left", font=typography.BODY, width=420)
        self.key.pack(pady=(2, 6))
        self.msg = ctk.CTkLabel(card, text="", font=typography.SMALL, text_color=colors.RED,
                                wraplength=440)
        self.msg.pack()
        ctk.CTkButton(card, text="تفعيل", command=self._activate, height=42, width=200,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(14, "bold")).pack(pady=14)

    def _copy(self) -> None:
        self.clipboard_clear()
        self.clipboard_append(machine_id())
        self.msg.configure(text="تم نسخ البصمة", text_color=colors.GREEN)

    def _activate(self) -> None:
        try:
            license_manager.activate(None, self.key.get())
        except ValueError as exc:
            self.msg.configure(text=str(exc), text_color=colors.RED)
            return
        self.on_done()
