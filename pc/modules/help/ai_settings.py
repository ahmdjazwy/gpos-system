# -*- coding: utf-8 -*-
"""إعدادات المساعد الذكي الاختياري (معطل افتراضياً).

الخصوصية: حتى مع التفعيل لا يُرسل أي شي من المبيعات أو العملاء إلا لو المدير فعّل (share_data) صراحة.
في هذه المرحلة (A) لا توجد خلفية ذكاء اصطناعي منفذة: الإعدادات والواجهة جاهزة فقط للربط لاحقاً.
"""
from database.db_initializer import get_setting, log_action, set_setting
from core.permissions import require


def is_enabled() -> bool:
    return get_setting("ai_enabled", "0") == "1" and bool(get_setting("ai_api_key", ""))


def share_data_allowed() -> bool:
    return is_enabled() and get_setting("ai_share_data", "0") == "1"


def active_backend_name(role: str) -> str:
    """الخلفية الفعلية. الكاشير دائماً بدون ذكاء اصطناعي في هذه المرحلة."""
    if role == "admin" and is_enabled():
        return get_setting("ai_backend", "offline")
    return "offline"


def save(actor: dict, enabled: bool, api_key: str = None, share_data: bool = False) -> None:
    require((actor or {}).get("role", ""), "settings")
    set_setting("ai_enabled", "1" if enabled else "0")
    if api_key is not None and api_key.strip():
        set_setting("ai_api_key", api_key.strip())
    set_setting("ai_share_data", "1" if (enabled and share_data) else "0")
    log_action(actor.get("id"), "ai_settings",
               f"enabled={int(enabled)} share_data={int(enabled and share_data)}")


def build_context(role: str, question: str) -> dict:
    """ما يُسمح بإرساله لأي خلفية خارجية: السؤال والدور فقط، وبدون بيانات المتجر ما لم يُفعّل المدير المشاركة.
    (حتى مع المشاركة، هذه المرحلة لا تضيف بيانات؛ الربط المستقبلي يمر من هنا فقط.)"""
    ctx = {"question": question, "role": role, "app": "G-POS Pro"}
    if share_data_allowed() and role == "admin":
        ctx["data_sharing"] = "enabled_by_admin"
    return ctx
