# -*- coding: utf-8 -*-
"""اختبارات بوابة الدفع v1.5.1: معاينة الإجمالي، المستلم/الباقي، ترحيل v7."""
import unittest

from gpos_test_case import GPOSTestCase, D


class Base(GPOSTestCase):
    def make_product(self, name="كابتشينو", price=5.0, cost=2.0, stock=10):
        from modules.inventory.product_manager import create_product, get_product

        pid = create_product(name, D(price), D(cost), stock, "مشروبات")
        return get_product(pid)

    def make_cart(self, product, qty=2):
        from modules.sales.cart import Cart

        cart = Cart()
        cart.add(product, qty)
        return cart

    def make_customer(self, name="زبون"):
        from modules.customers.customers import add_customer

        return add_customer(self.admin_user(), name)


class TestSchemaV7(GPOSTestCase):
    def test_sales_has_cash_columns(self):
        from database.db_connector import get_connection

        cols = [r["name"] for r in get_connection().execute("PRAGMA table_info(sales)").fetchall()]
        self.assertIn("cash_in", cols)
        self.assertIn("change_amt", cols)

    def test_needs_v7_false_on_fresh_db(self):
        from database.db_connector import get_connection
        from database.db_initializer import _needs_v7

        self.assertFalse(_needs_v7(get_connection()))


class TestCashIn(Base):
    def test_cash_in_and_change_stored(self):
        from modules.sales.checkout import process_sale, get_sale_with_items

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 2)  # 2 × 5.000 = 10.000
        sale_id, _ = process_sale(user, cart, payment_method="cash", cash_in=D(20))
        sale = get_sale_with_items(sale_id)
        self.assertEqual(sale["cash_in"], D(20))
        self.assertEqual(sale["change_amt"], D(20) - D(10))

    def test_cash_in_below_total_rejected_and_nothing_recorded(self):
        from core.exceptions import ValidationError
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 2)  # الإجمالي 10.000
        with self.assertRaises(ValidationError):
            process_sale(user, cart, payment_method="cash", cash_in=D(5))
        n = get_connection().execute("SELECT COUNT(*) AS n FROM sales").fetchone()["n"]
        self.assertEqual(n, 0)

    def test_no_cash_in_keeps_columns_null(self):
        from modules.sales.checkout import process_sale, get_sale_with_items

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 1)
        sale_id, _ = process_sale(user, cart, payment_method="cash")
        sale = get_sale_with_items(sale_id)
        self.assertIsNone(sale["cash_in"])
        self.assertIsNone(sale["change_amt"])


class TestPreview(Base):
    def test_preview_matches_actual_total(self):
        from modules.sales.checkout import preview_sale_total, process_sale, get_sale_with_items

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 3)  # 15.000
        preview = preview_sale_total(user, cart)
        sale_id, _ = process_sale(user, cart, payment_method="cash")
        sale = get_sale_with_items(sale_id)
        self.assertEqual(preview, sale["total"])

    def test_preview_with_discount_and_delivery(self):
        from modules.sales.checkout import preview_sale_total, process_sale, get_sale_with_items

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 2)  # 10.000
        preview = preview_sale_total(user, cart, discount=D(1),
                                     fulfillment="delivery", delivery_fee=D(2))
        sale_id, _ = process_sale(user, cart, discount=D(1), payment_method="cash",
                                  fulfillment="delivery", delivery_fee=D(2))
        sale = get_sale_with_items(sale_id)
        self.assertEqual(preview, sale["total"])
        self.assertEqual(preview, D(11))

    def test_preview_empty_cart_zero(self):
        from modules.sales.cart import Cart
        from modules.sales.checkout import preview_sale_total

        user = self.admin_user()
        self.assertEqual(preview_sale_total(user, Cart()), 0)


if __name__ == "__main__":
    unittest.main()
