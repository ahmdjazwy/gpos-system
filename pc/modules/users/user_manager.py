# -*- coding: utf-8 -*-
"""إدارة المستخدمين: إضافة وتعديل وتعطيل (للمدير فقط)."""
from typing import List, Dict

from core.exceptions import NotFound, ValidationError
from core.permissions import ADMIN, ROLES, require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action, now_str
from modules.authentication.password_manager import hash_password


def _actor_role(actor: Dict) -> str:
    return (actor or {}).get("role", "")


def list_users() -> List[Dict]:
    rows = get_connection().execute(
        "SELECT id, username, full_name, role, is_active, created_at FROM users ORDER BY id"
    ).fetchall()
    return [dict(r) for r in rows]


def create_user(actor: Dict, username: str, password: str, full_name: str, role: str) -> int:
    require(_actor_role(actor), "users")
    username = (username or "").strip()
    if not username:
        raise ValidationError("اسم المستخدم مطلوب")
    from modules.authentication.password_manager import validate_password
    validate_password(password, username)
    if role not in ROLES:
        raise ValidationError("الدور غير صحيح")
    with transaction() as tx:
        exists = tx.execute("SELECT id FROM users WHERE username = ?", (username,)).fetchone()
        if exists:
            raise ValidationError("اسم المستخدم مسجل من قبل")
        cur = tx.execute(
            "INSERT INTO users(username, password_hash, full_name, role, is_active, created_at)"
            " VALUES (?, ?, ?, ?, 1, ?)",
            (username, hash_password(password), full_name.strip(), role, now_str()),
        )
    log_action(actor["id"], "user_create", f"أضاف مستخدم: {username} ({role})")
    return int(cur.lastrowid)


def set_user_active(actor: Dict, user_id: int, active: bool) -> None:
    require(_actor_role(actor), "users")
    if actor["id"] == user_id and not active:
        raise ValidationError("لا يمكنك تعطيل حسابك بنفسك")
    with transaction() as tx:
        row = tx.execute("SELECT id FROM users WHERE id = ?", (user_id,)).fetchone()
        if row is None:
            raise NotFound("المستخدم غير موجود")
        tx.execute("UPDATE users SET is_active = ? WHERE id = ?", (1 if active else 0, user_id))
    log_action(actor["id"], "user_active", f"{'فعّل' if active else 'عطّل'} المستخدم {user_id}")


def reset_password(actor: Dict, user_id: int, new_password: str) -> None:
    """المدير يعيد تعيين كلمة مرور أي مستخدم."""
    require(_actor_role(actor), "users")
    from modules.authentication.password_manager import validate_password
    validate_password(new_password)
    with transaction() as tx:
        row = tx.execute("SELECT id FROM users WHERE id = ?", (user_id,)).fetchone()
        if row is None:
            raise NotFound("المستخدم غير موجود")
        tx.execute("UPDATE users SET password_hash = ? WHERE id = ?",
                   (hash_password(new_password), user_id))
    log_action(actor["id"], "password_reset", f"أعاد تعيين كلمة مرور المستخدم {user_id}")


def change_own_password(user_id: int, old_password: str, new_password: str) -> None:
    """المستخدم يغير كلمة مروره بنفسه بعد التحقق من القديمة."""
    from modules.authentication.password_manager import verify_password

    from modules.authentication.password_manager import validate_password
    validate_password(new_password)
    row = get_connection().execute(
        "SELECT password_hash FROM users WHERE id = ?", (user_id,)
    ).fetchone()
    if row is None:
        raise NotFound("المستخدم غير موجود")
    if not verify_password(old_password or "", row["password_hash"]):
        raise ValidationError("كلمة المرور الحالية غير صحيحة")
    with transaction() as tx:
        tx.execute("UPDATE users SET password_hash = ? WHERE id = ?",
                   (hash_password(new_password), user_id))
    log_action(user_id, "password_change", "غيّر كلمة مروره")
