# -*- coding: utf-8 -*-
"""استعلام سجل العمليات."""
from database.db_connector import get_connection

ACTIONS = {
    "login": "دخول", "logout": "خروج", "login_failed": "دخول فاشل", "login_locked": "قفل حساب",
    "password_change": "تغيير كلمة مرور", "password_reset": "إعادة تعيين كلمة مرور",
    "expense_add": "إضافة مصروف", "expense_delete": "حذف مصروف",
    "license_activate": "تفعيل ترخيص", "backup": "نسخة احتياطية",
}


def list_logs(limit: int = 300):
    rows = get_connection().execute(
        "SELECT a.id, a.created_at, a.action, a.details, u.username FROM audit_logs a"
        " LEFT JOIN users u ON u.id = a.user_id ORDER BY a.id DESC LIMIT ?", (limit,)).fetchall()
    return [dict(r) | {"action_label": ACTIONS.get(r["action"], r["action"])} for r in rows]
