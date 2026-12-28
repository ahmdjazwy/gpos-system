# -*- coding: utf-8 -*-
"""شاشة المساعدة: بحث بسؤالك أو تصفح الأسئلة. الكاشير يشوف أسئلة الكاشير فقط."""
import customtkinter as ctk

from core.session import Session
from modules.help import help_engine
from ui.styles import colors, typography


class HelpPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.role = (Session.user() or {}).get("role", "staff")
        ctk.CTkLabel(self, text="المساعدة", font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e", pady=(0, 6))
        who = "مساعدة المدير" if self.role == "admin" else "مساعدة الكاشير"
        ctk.CTkLabel(self, text=f"{who}: اكتب سؤالك أو اختر من الأسئلة الشائعة",
                     font=typography.SMALL, text_color=colors.MUTED).pack(anchor="e")
        bar = ctk.CTkFrame(self, fg_color="transparent")
        bar.pack(fill="x", pady=8)
        ctk.CTkButton(bar, text="🆕 ما الجديد", width=100,
                      command=lambda: self._changelog(),
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="left", padx=(0, 6))
        ctk.CTkButton(bar, text="اسأل", width=90, command=self._search,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT, font=typography.font(13, "bold")
                      ).pack(side="left")
        self.entry = ctk.CTkEntry(bar, justify="right", font=typography.BODY, height=38,
                                  placeholder_text="مثال: كيف أعمل خصم؟")
        self.entry.pack(side="right", fill="x", expand=True, padx=(8, 0))
        self.entry.bind("<Return>", lambda e: self._search())
        self.scroll = ctk.CTkScrollableFrame(self, fg_color=colors.PANEL, corner_radius=12)
        self.scroll.pack(fill="both", expand=True)
        self._show_all()

    def _changelog(self):
        from modules.help.changelog import open_changelog_window
        open_changelog_window(self)

    def _clear(self):
        for w in self.scroll.winfo_children():
            w.destroy()

    def _card(self, e):
        card = ctk.CTkFrame(self.scroll, fg_color=colors.PANEL2, corner_radius=10)
        card.pack(fill="x", padx=8, pady=5)
        ctk.CTkLabel(card, text=e["q"], font=typography.font(14, "bold"),
                     text_color=colors.GOLD, anchor="e", justify="right",
                     wraplength=760).pack(fill="x", padx=12, pady=(10, 2))
        ctk.CTkLabel(card, text=e["a"], font=typography.BODY, text_color=colors.TEXT,
                     anchor="e", justify="right", wraplength=760).pack(fill="x", padx=12, pady=(0, 10))

    def _show_all(self):
        self._clear()
        cat = None
        for e in help_engine.entries_for(self.role):
            if e["cat"] != cat:
                cat = e["cat"]
                ctk.CTkLabel(self.scroll, text=cat, font=typography.HEADING,
                             text_color=colors.TEXT).pack(anchor="e", padx=12, pady=(12, 2))
            self._card(e)

    def _search(self):
        q = self.entry.get().strip()
        if not q:
            self._show_all()
            return
        self._clear()
        res = help_engine.ask(q, self.role)
        if not res:
            ctk.CTkLabel(self.scroll, text="ما لقيت جواب مناسب. جرّب كلمات ثانية، أو تصفح الأسئلة الشائعة بالأسفل.",
                         font=typography.BODY, text_color=colors.MUTED).pack(anchor="e", padx=12, pady=12)
            self.after(50, lambda: None)
            for e in help_engine.entries_for(self.role):
                self._card(e)
            return
        for e in res:
            self._card(e)
