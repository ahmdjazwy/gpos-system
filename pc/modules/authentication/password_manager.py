# -*- coding: utf-8 -*-
"""تشفير كلمات المرور بـ PBKDF2 (مكتبة بايثون القياسية، بدون تبعيات)."""
import hashlib
import hmac
import os

ALGO = "pbkdf2_sha256"
ITERATIONS = 200_000


def hash_password(password: str) -> str:
    salt = os.urandom(16).hex()
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"),
                             bytes.fromhex(salt), ITERATIONS)
    return f"{ALGO}${ITERATIONS}${salt}${dk.hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        algo, iters, salt, hexhash = stored.split("$")
        if algo != ALGO:
            return False
        dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"),
                                 bytes.fromhex(salt), int(iters))
        return hmac.compare_digest(dk.hex(), hexhash)
    except (ValueError, AttributeError):
        return False


def set_new_password(user_id: int, new_password: str, username: str = "") -> None:
    """تغيير كلمة السر (يتحقق من السياسة). يستخدم عند أول دخول في نسخة البيع."""
    from database.db_connector import transaction
    validate_password(new_password, username)
    with transaction() as tx:
        tx.execute("UPDATE users SET password_hash = ? WHERE id = ?",
                   (hash_password(new_password), user_id))


WEAK = {"123456", "1234567", "12345678", "password", "admin123", "admin", "000000", "111111"}


def validate_password(password: str, username: str = "") -> None:
    """سياسة كلمة المرور: 8 أحرف على الأقل، ليست شائعة، ولا تساوي اسم المستخدم."""
    from core.exceptions import ValidationError

    password = password or ""
    if len(password) < 8:
        raise ValidationError("كلمة المرور 8 أحرف على الأقل")
    if password.lower() in WEAK:
        raise ValidationError("كلمة المرور ضعيفة وشائعة، اختر غيرها")
    if username and password.lower() == username.strip().lower():
        raise ValidationError("كلمة المرور لا يجوز تكون نفس اسم المستخدم")
