# -*- coding: utf-8 -*-
"""جلسة المستخدم الحالية."""
from typing import Optional, Dict


class Session:
    _current_user: Optional[Dict] = None

    @classmethod
    def login(cls, user: Dict) -> None:
        cls._current_user = dict(user)

    @classmethod
    def logout(cls) -> None:
        cls._current_user = None

    @classmethod
    def user(cls) -> Optional[Dict]:
        return cls._current_user

    @classmethod
    def is_logged_in(cls) -> bool:
        return cls._current_user is not None

    @classmethod
    def is_admin(cls) -> bool:
        return bool(cls._current_user) and cls._current_user.get("role") == "admin"

    @classmethod
    def username(cls) -> str:
        return (cls._current_user or {}).get("username", "")
