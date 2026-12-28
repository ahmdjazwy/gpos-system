# -*- coding: utf-8 -*-
"""قاعدة اختبارات: قاعدة بيانات مؤقتة معزولة لكل اختبار."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import config  # noqa: E402


class GPOSTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        config.DB_PATH = root / "database" / "gpos.db"
        config.STORAGE_DIR = root / "storage"
        config.BACKUPS_DIR = root / "storage" / "backups"
        config.INVOICES_DIR = root / "storage" / "invoices"
        config.LOGS_DIR = root / "storage" / "logs"
        from database import db_connector
        from database.db_initializer import initialize_database

        db_connector.reset_connections()
        initialize_database()

    def tearDown(self) -> None:
        from database import db_connector

        db_connector.reset_connections()
        self.tmp.cleanup()

    def admin_user(self):
        from core.session import Session
        from modules.authentication.logout import authenticate

        user = authenticate("admin", "admin123")
        assert user is not None
        Session.login(user)
        return user

    def staff_user(self, username="ali"):
        from modules.users import user_manager

        admin = self.admin_user()
        user_manager.create_user(admin, username, "secret123", "موظف تجريبي", "staff")
        from modules.authentication.logout import authenticate

        return authenticate(username, "secret123")


def D(x):
    """دينار -> ملّيم صحيح (المبالغ في النظام ملّيم)."""
    from core.money import to_m
    return to_m(x)
