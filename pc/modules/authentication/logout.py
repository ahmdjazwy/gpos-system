# -*- coding: utf-8 -*-
"""تسجيل الدخول والخروج (المنطق، بدون واجهة)."""
from datetime import datetime, timedelta
from typing import Optional, Dict

from core.exceptions import AuthError

from core.session import Session
from database.db_connector import get_connection
from database.db_initializer import get_setting, log_action, set_setting
from modules.authentication.password_manager import verify_password


MAX_FAILS = 5
LOCK_MINUTES = 10


def _lock_key(username: str) -> str:
    return "lock:" + username.strip().lower()


def _check_lock(username: str) -> None:
    raw = get_setting(_lock_key(username), "")
    if not raw:
        return
    try:
        _, until = raw.split("|")
        until_dt = datetime.fromisoformat(until) if until else None
    except ValueError:
        return
    if until_dt and datetime.now() < until_dt:
        mins = int((until_dt - datetime.now()).total_seconds() // 60) + 1
        raise AuthError(f"الحساب مقفل مؤقتاً بسبب محاولات خاطئة كثيرة. حاول بعد {mins} دقيقة")


def _record_fail(username: str, user_id) -> None:
    raw = get_setting(_lock_key(username), "")
    try:
        count = int(raw.split("|")[0]) if raw else 0
        until = raw.split("|")[1] if raw else ""
        if until and datetime.now() >= datetime.fromisoformat(until):
            count = 0
    except ValueError:
        count = 0
    count += 1
    until = ""
    if count >= MAX_FAILS:
        until = (datetime.now() + timedelta(minutes=LOCK_MINUTES)).isoformat(timespec="seconds")
        log_action(user_id, "login_locked", f"قفل مؤقت للحساب: {username}")
        count = 0
    set_setting(_lock_key(username), f"{count}|{until}")
    log_action(user_id, "login_failed", f"محاولة دخول فاشلة: {username}")


def authenticate(username: str, password: str) -> Optional[Dict]:
    """يرجع بيانات المستخدم عند نجاح الدخول، أو None."""
    _check_lock(username)
    row = get_connection().execute(
        "SELECT id, username, full_name, role, password_hash, is_active"
        " FROM users WHERE username = ?",
        (username.strip(),),
    ).fetchone()
    if row is None or not row["is_active"]:
        return None
    if not verify_password(password, row["password_hash"]):
        _record_fail(username, row["id"])
        return None
    set_setting(_lock_key(username), "0|")
    user = {"id": row["id"], "username": row["username"],
            "full_name": row["full_name"], "role": row["role"]}
    Session.login(user)
    log_action(user["id"], "login", f"دخول: {user['username']}")
    return user


def logout() -> None:
    user = Session.user()
    if user:
        log_action(user["id"], "logout", f"خروج: {user['username']}")
    Session.logout()
