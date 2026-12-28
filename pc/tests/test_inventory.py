# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase, D


class TestProducts(GPOSTestCase):
    def test_create_and_get(self):
        from modules.inventory.product_manager import create_product, get_product

        pid = create_product("شاي", D(2.5), D(0.8), 50, "مشروبات", barcode="123")
        p = get_product(pid)
        self.assertEqual(p["name"], "شاي")
        self.assertEqual(p["category_name"], "مشروبات")
        self.assertEqual(p["stock"], 50)

    def test_new_category_auto_created(self):
        from modules.inventory.categories import category_names
        from modules.inventory.product_manager import create_product

        create_product("ساندويتش", D(8), D(4), 10, "ساندويتشات")
        self.assertIn("ساندويتشات", category_names())

    def test_validation(self):
        from core.exceptions import ValidationError
        from modules.inventory.product_manager import create_product

        with self.assertRaises(ValidationError):
            create_product("", D(5))
        with self.assertRaises(ValidationError):
            create_product("x", -1)

    def test_update_and_deactivate(self):
        from modules.inventory.product_manager import (create_product, deactivate_product,
                                                       get_product, list_products,
                                                       update_product)

        pid = create_product("موكا", D(6), D(2.5), 20, "مشروبات")
        update_product(pid, "موكا مثلجة", 7, 3, 15, "عصائر", "", True)
        p = get_product(pid)
        self.assertEqual(p["name"], "موكا مثلجة")
        self.assertEqual(p["stock"], 15)
        deactivate_product(pid)
        self.assertNotIn(pid, [x["id"] for x in list_products()])
        self.assertIn(pid, [x["id"] for x in list_products(active_only=False)])

    def test_barcode_lookup(self):
        from modules.inventory.barcode import scan
        from modules.inventory.product_manager import create_product

        pid = create_product("لاتيه", D(5.5), D(2.2), 30, "مشروبات", barcode="6221001")
        found = scan("6221001")
        self.assertEqual(found["id"], pid)
        self.assertIsNone(scan("0000"))


class TestStock(GPOSTestCase):
    def test_manual_adjustment_logged(self):
        from database.db_connector import get_connection
        from modules.inventory.product_manager import create_product, get_product
        from modules.inventory.stock_manager import adjust_stock

        pid = create_product("عصير", D(6), D(2.8), 10, "عصائر")
        adjust_stock(pid, 20, "شراء بضاعة")
        self.assertEqual(get_product(pid)["stock"], 30)
        move = get_connection().execute(
            "SELECT * FROM stock_movements WHERE product_id = ?", (pid,)).fetchone()
        self.assertEqual(move["change"], 20)
        self.assertEqual(move["reason"], "شراء بضاعة")

    def test_negative_stock_blocked(self):
        from core.exceptions import ValidationError
        from modules.inventory.product_manager import create_product
        from modules.inventory.stock_manager import adjust_stock

        pid = create_product("كيك", D(5), D(2), 3, "حلويات")
        with self.assertRaises(ValidationError):
            adjust_stock(pid, -10, "هالك")

    def test_low_stock_list(self):
        from modules.inventory.product_manager import create_product
        from modules.inventory.stock_manager import low_stock_products

        create_product("قليل", D(5), D(2), 3, "حلويات")
        create_product("كثير", D(5), D(2), 50, "حلويات")
        low = low_stock_products(5)
        self.assertEqual([p["name"] for p in low], ["قليل"])


if __name__ == "__main__":
    unittest.main()
