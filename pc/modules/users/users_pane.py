# -*- coding: utf-8 -*-
"""شاشة إدارة المستخدمين (للمدير)."""
import customtkinter as ctk

from core.exceptions import GPOSError
from core.session import Session
from modules.users import user_manager
from modules.users.roles import ROLE_NAMES
from ui.components import dialogs
from ui.components.tables import DataTable
from ui.styles import colors, typography

COLUMNS = [("username", "المستخدم"), ("full_name", "الاسم"), ("role_name", "الدور"),
           ("state", "الحالة"), ("created_at", "أنشئ في")]


class UsersPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller

        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 8))
        ctk.CTkLabel(top, text="المستخدمون والصلاحيات", font=typography.TITLE,
                     text_color=colors.GOLD).pack(side="right")
        ctk.CTkButton(top, text="🕒 الحضور والانصراف", command=self._attendance,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.font(13, "bold")).pack(side="left", padx=6)
        ctk.CTkButton(top, text="＋ مستخدم جديد", command=self._add_dialog,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(side="left")

        self.table = DataTable(self, COLUMNS, on_row_click=self._user_actions)
        self.table.pack(fill="both", expand=True)
        ctk.CTkLabel(self, text="اضغط على مستخدم لإدارته (تعطيل/تفعيل/كلمة مرور)",
                     font=typography.SMALL, text_color=colors.MUTED).pack(anchor="e", pady=4)
        self.refresh()

    def refresh(self) -> None:
        rows = []
        for u in user_manager.list_users():
            rows.append({
                "id": u["id"], "username": u["username"], "full_name": u["full_name"],
                "role_name": ROLE_NAMES.get(u["role"], u["role"]),
                "state": "نشط" if u["is_active"] else "معطّل",
                "created_at": u["created_at"][:10],
                "_active": bool(u["is_active"]),
            })
        self.table.set_rows(rows, highlight=lambda r: colors.TEXT if r["_active"] else colors.MUTED)
        self._rows = rows

    def _attendance(self) -> None:
        from modules.users.attendance_window import open_attendance_window
        open_attendance_window(self)

    def _add_dialog(self) -> None:
        data = dialogs.ask_fields(self, "إضافة مستخدم", [
            {"key": "username", "label": "اسم المستخدم (إنجليزي بدون مسافات)"},
            {"key": "full_name", "label": "الاسم الكامل"},
            {"key": "password", "label": "كلمة المرور (6 أحرف فأكثر)", "password": True},
            {"key": "role", "label": "الدور: admin مدير / staff موظف", "value": "staff"},
        ])
        if not data:
            return
        try:
            user_manager.create_user(Session.user(), data["username"], data["password"],
                                     data["full_name"], data["role"].strip().lower())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.refresh()
        dialogs.show_info(self, "تمت إضافة المستخدم")

    def _user_actions(self, row) -> None:
        user_id = row["id"]
        is_self = user_id == Session.user()["id"]
        action = dialogs.ask_fields(self, f"إدارة: {row['username']}", [
            {"key": "action", "label": "اكتب: تعطيل / تفعيل / كلمة مرور",
             "value": "كلمة مرور" if is_self or not row["_active"] else "تعطيل"},
        ])
        if not action:
            return
        choice = (action.get("action") or "").strip()
        try:
            if choice == "تعطيل":
                user_manager.set_user_active(Session.user(), user_id, False)
            elif choice == "تفعيل":
                user_manager.set_user_active(Session.user(), user_id, True)
            elif choice == "كلمة مرور":
                data = dialogs.ask_fields(self, "كلمة مرور جديدة", [
                    {"key": "password", "label": "كلمة المرور الجديدة", "password": True},
                ])
                if not data:
                    return
                user_manager.reset_password(Session.user(), user_id, data["password"])
            else:
                return
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.refresh()
        dialogs.show_info(self, "تم")
