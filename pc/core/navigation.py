# -*- coding: utf-8 -*-
"""سجل الشاشات: المفتاح، العنوان، الصلاحية، ومنشئ اللوحة."""
from typing import Callable, Dict, List

from core.permissions import can

_REGISTRY: List[Dict] = []


def register(key: str, title: str, permission: str, factory: Callable) -> None:
    _REGISTRY.append({"key": key, "title": title,
                      "permission": permission, "factory": factory})


def items_for_role(role: str) -> List[Dict]:
    return [{"key": r["key"], "title": r["title"]}
            for r in _REGISTRY if can(role, r["permission"])]


def factory_for(key: str, role: str) -> Callable:
    for r in _REGISTRY:
        if r["key"] == key:
            if not can(role, r["permission"]):
                raise KeyError(f"لا صلاحية للشاشة: {key}")
            return r["factory"]
    raise KeyError(f"شاشة غير مسجلة: {key}")


def default_key(role: str) -> str:
    items = items_for_role(role)
    return items[0]["key"] if items else ""
