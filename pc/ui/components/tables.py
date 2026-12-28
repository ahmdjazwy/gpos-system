# -*- coding: utf-8 -*-
"""جدول بسيط قابل للتمرير مبني على CTkScrollableFrame."""
from typing import Callable, List, Optional, Sequence

import customtkinter as ctk

from ui.styles import colors, typography


class DataTable(ctk.CTkScrollableFrame):
    """columns: [(مفتاح, عنوان)] — rows: قواميس أو تسلسلات. on_row_click اختياري."""

    def __init__(self, master, columns: Sequence, row_height: int = 30,
                 on_row_click: Optional[Callable] = None, **kw):
        super().__init__(master, fg_color=colors.PANEL, corner_radius=10, **kw)
        self.columns = columns
        self.on_row_click = on_row_click
        self.row_height = row_height
        self._build_header()

    def _build_header(self) -> None:
        for i, (_, title) in enumerate(self.columns):
            lbl = ctk.CTkLabel(self, text=title, font=typography.font(12, "bold"),
                               text_color=colors.GOLD, anchor="e")
            lbl.grid(row=0, column=i, sticky="ew", padx=6, pady=(4, 6))
            self.grid_columnconfigure(i, weight=1)

    def set_rows(self, rows: Sequence, highlight: Optional[Callable] = None) -> None:
        for widget in self.grid_slaves():
            if int(widget.grid_info()["row"]) > 0:
                widget.destroy()
        for r, row in enumerate(rows, start=1):
            values = [row.get(k, "") if isinstance(row, dict) else row[i]
                      for i, (k, _) in enumerate(self.columns)]
            color = highlight(row) if highlight else colors.TEXT
            for c, val in enumerate(values):
                lbl = ctk.CTkLabel(self, text=str(val), font=typography.BODY,
                                   text_color=color, anchor="e", height=self.row_height)
                lbl.grid(row=r, column=c, sticky="ew", padx=6, pady=1)
                if self.on_row_click:
                    lbl.bind("<Button-1>", lambda e, row=row: self.on_row_click(row))
