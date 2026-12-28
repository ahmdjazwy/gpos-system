# -*- coding: utf-8 -*-
"""حقل هاتف: قائمة الدول بالأسماء + خانة أرقام. يحمرّ مع رسالة إذا العدد غلط."""
import customtkinter as ctk

from core import phone as ph
from core.localization import get_language
from ui.styles import colors, typography

RED = "#E5484D"


class PhoneField(ctk.CTkFrame):
    def __init__(self, master, **kw):
        super().__init__(master, fg_color="transparent")
        lang = get_language()
        self._lang = lang
        self._labels = {ph.country_label(ar, c, lang): c for ar, _, c, _ in ph.COUNTRIES}
        self._by_cc = {c: l for l, c in self._labels.items()}
        self._var = ctk.StringVar()
        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x")
        self.entry = ctk.CTkEntry(top, textvariable=self._var, width=120, justify="right",
                                  font=typography.BODY)
        self.entry.pack(side="right")
        self._line_color = self.entry.cget("border_color")
        self.menu = ctk.CTkOptionMenu(top, values=list(self._labels), width=150,
                                      font=typography.SMALL, command=lambda _v: self._check())
        self.menu.pack(side="right", padx=(0, 4))
        self.msg = ctk.CTkLabel(self, text="", font=typography.SMALL, text_color=RED,
                                wraplength=290, justify="right")
        self.msg.pack(fill="x")
        self._var.trace_add("write", self._on_change)
        self.set("")

    def _cc(self):
        return self._labels[self.menu.get()]

    def _on_change(self, *_):
        v = ph.digits_of(self._var.get())[:ph.MAX_DIGITS]
        if v != self._var.get():
            self._var.set(v)
            return
        self._check()

    def _check(self):
        ok = ph.is_valid(self._cc(), self._var.get())
        self.entry.configure(border_color=self._line_color if ok else RED)
        self.msg.configure(text="" if ok else ph.error_text(self._cc(), self._lang))
        return ok

    def set(self, stored):
        cc, num = ph.split_phone(stored) if stored else (ph.DEFAULT_CC, "")
        self.menu.set(self._by_cc.get(cc, self._by_cc[ph.DEFAULT_CC]))
        self._var.set(num)
        self._check()

    def clear(self):
        self.set("")

    def get(self):
        """يرجّع النص المخزّن، أو يرفع ValidationError."""
        return ph.join_phone(self._cc(), self._var.get())
