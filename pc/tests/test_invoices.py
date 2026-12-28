# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase, D


class TestReceipt(GPOSTestCase):
    def test_receipt_text(self):
        from modules.inventory.product_manager import get_product, create_product
        from modules.sales.cart import Cart
        from modules.sales.checkout import get_sale_with_items, process_sale
        from services.invoice_generator import render_receipt_text, save_receipt_text

        user = self.admin_user()
        pid = create_product("إسبريسو", D(3), D(1.2), 20, "مشروبات")
        cart = Cart()
        cart.add(get_product(pid), 2)
        sale_id, invoice_no = process_sale(user, cart, D(1.0), "cash")
        sale = get_sale_with_items(sale_id)

        text = render_receipt_text(sale)
        self.assertIn(f"فاتورة رقم: {invoice_no}", text)
        self.assertIn("إسبريسو", text)
        self.assertIn("الإجمالي: 5.000 د.ل", text)
        self.assertIn("admin", text)

        import config
        path = save_receipt_text(sale, config.INVOICES_DIR)
        with open(path, encoding="utf-8") as f:
            self.assertIn("إسبريسو", f.read())


class TestBackup(GPOSTestCase):
    def test_backup_and_list(self):
        from services.backup_service import create_backup, list_backups

        path = create_backup()
        self.assertTrue(path.endswith(".db"))
        self.assertIn(path, list_backups())

    def test_backup_contains_data(self):
        import sqlite3

        from modules.inventory.product_manager import create_product
        from services.backup_service import create_backup

        create_product("براوني", D(6), D(2.7), 12, "حلويات")
        path = create_backup()
        con = sqlite3.connect(path)
        try:
            n = con.execute("SELECT COUNT(*) FROM products").fetchone()[0]
        finally:
            con.close()
        self.assertEqual(n, 1)


if __name__ == "__main__":
    unittest.main()
