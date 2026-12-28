# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase


class TestDatabase(GPOSTestCase):
    def test_tables_created(self):
        from database.db_connector import get_connection

        tables = {r["name"] for r in get_connection().execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'").fetchall()}
        for expected in ("users", "categories", "products", "sales", "sale_items",
                         "stock_movements", "settings", "audit_logs", "schema_migrations"):
            self.assertIn(expected, tables)

    def test_default_admin_seeded(self):
        from database.db_connector import get_connection

        row = get_connection().execute(
            "SELECT role FROM users WHERE username = 'admin'").fetchone()
        self.assertIsNotNone(row)
        self.assertEqual(row["role"], "admin")

    def test_default_settings_seeded(self):
        from database.db_initializer import get_setting

        self.assertEqual(get_setting("store_name"), "G-POS Pro")
        self.assertEqual(get_setting("invoice_seq"), "1")
        self.assertEqual(get_setting("low_stock_threshold"), "5")

    def test_default_categories_seeded(self):
        from modules.inventory.categories import category_names

        self.assertIn("مشروبات", category_names())

    def test_init_is_idempotent(self):
        from database.db_connector import get_connection
        from database.db_initializer import initialize_database

        initialize_database()
        initialize_database()
        n = get_connection().execute("SELECT COUNT(*) AS n FROM users").fetchone()["n"]
        self.assertEqual(n, 1)


if __name__ == "__main__":
    unittest.main()
