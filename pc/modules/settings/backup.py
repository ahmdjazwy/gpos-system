# -*- coding: utf-8 -*-
"""واجهة النسخ الاحتياطي للوحة الإعدادات (للمدير)."""
from typing import Dict, List

from core.permissions import require
from services.backup_service import create_backup, list_backups, restore_backup


def do_backup(actor: Dict) -> str:
    require((actor or {}).get("role", ""), "backup")
    return create_backup()


def backups(actor: Dict) -> List[str]:
    require((actor or {}).get("role", ""), "backup")
    return list_backups()


def do_restore(actor: Dict, path: str) -> None:
    require((actor or {}).get("role", ""), "backup")
    restore_backup(path)
