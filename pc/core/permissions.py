# -*- coding: utf-8 -*-
"""خريطة الصلاحيات: أي دور يصل لأي ميزة."""
from core.exceptions import PermissionDenied

ADMIN = "admin"
STAFF = "staff"
ROLES = (ADMIN, STAFF)

ROLE_NAMES = {ADMIN: "مدير", STAFF: "موظف"}

# الميزة: الأدوار المسموح لها
PERMISSIONS = {
    "dashboard": {ADMIN, STAFF},
    "sales": {ADMIN, STAFF},
    "inventory_view": {ADMIN, STAFF},
    "inventory_edit": {ADMIN},
    "purchases": {ADMIN},
    "customers": {ADMIN, STAFF},
    "reports": {ADMIN},
    "expenses": {ADMIN},
    "users": {ADMIN},
    "settings": {ADMIN},
    "backup": {ADMIN},
    "audit": {ADMIN},
    "help": {ADMIN, STAFF},
}


def can(role: str, feature: str) -> bool:
    return role in PERMISSIONS.get(feature, set())


def require(role: str, feature: str) -> None:
    if not can(role, feature):
        raise PermissionDenied(f"لا تملك صلاحية: {feature}")
