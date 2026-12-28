# -*- coding: utf-8 -*-
"""اختبارات ميزات v1.5 الاستباقية: آجل/ديون، مبلغ حر، فئات العد، مسودة النواقص."""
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

    def make_customer(self, name="زبون آجل"):
        from modules.customers.customers import add_customer

        return add_customer(self.admin_user(), name)


class TestCreditSales(Base):
    def test_credit_requires_customer(self):
        from core.exceptions import ValidationError
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cart = self.make_cart(self.make_product(), 1)
        with self.assertRaises(ValidationError):
            process_sale(user, cart, payment_method="credit")

    def test_credit_sale_builds_debt(self):
        from modules.customers import debts
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cid = self.make_customer()
        cart = self.make_cart(self.make_product(), 2)  # 10 د.ل
        process_sale(user, cart, payment_method="credit", customer_id=cid)
        self.assertEqual(debts.customer_debt(cid), D(10))

    def test_debt_payment_reduces_balance_and_links_session(self):
        from core.exceptions import ValidationError
        from modules.customers import debts
        from modules.sales import sessions
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cid = self.make_customer()
        process_sale(user, self.make_cart(self.make_product(), 2),
                     payment_method="credit", customer_id=cid)
        sessions.open_session(user, D(5))
        debts.record_payment(user, cid, D(4), "cash")
        self.assertEqual(debts.customer_debt(cid), D(6))
        # دفعة زائدة تُرفض
        with self.assertRaises(ValidationError):
            debts.record_payment(user, cid, D(7), "cash")
        # تحصيل الدين يدخل في متوقع الجلسة
        res = sessions.close_session(user, D(9))
        self.assertEqual(res["expected"], D(5) + D(4))

    def test_credit_refund_reduces_debt_without_cash(self):
        from modules.customers import debts
        from modules.sales import sessions
        from modules.sales.checkout import process_sale, refund_sale

        user = self.admin_user()
        cid = self.make_customer()
        sale_id, _ = process_sale(user, self.make_cart(self.make_product(), 2),
                                  payment_method="credit", customer_id=cid)
        refund_sale(user, sale_id)  # استرجاع كامل لفاتورة آجل
        self.assertEqual(debts.customer_debt(cid), 0)
        # مرتجع الآجل ما ينقص الكاش المتوقع
        sessions.open_session(user, 0)
        res = sessions.close_session(user, 0)
        self.assertEqual(res["expected"], 0)
        self.assertEqual(res["refunds"], 0)

    def test_statement_lists_sale_and_payment(self):
        from modules.customers import debts
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cid = self.make_customer()
        process_sale(user, self.make_cart(self.make_product(), 2),
                     payment_method="credit", customer_id=cid)
        debts.record_payment(user, cid, D(3), "cash")
        st = debts.statement(cid)
        self.assertEqual(len(st["sales"]), 1)
        self.assertEqual(len(st["payments"]), 1)
        self.assertEqual(st["balance"], D(7))


class TestOpenAmount(Base):
    def test_open_line_sale_no_stock_movement(self):
        from database.db_connector import get_connection
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        product = self.make_product(stock=10)
        cart = Cart()
        cart.add(product, 1)
        cart.add_open(D(3.5), "توصيل")
        sale_id, _ = process_sale(user, cart, payment_method="cash")
        sale = get_connection().execute("SELECT * FROM sales WHERE id = ?",
                                        (sale_id,)).fetchone()
        self.assertEqual(sale["total"], D(8.5))
        stock = get_connection().execute("SELECT stock FROM products WHERE id = ?",
                                         (product["id"],)).fetchone()["stock"]
        self.assertEqual(stock, 9)  # السطر الحر ما نقص مخزون
        moves = get_connection().execute(
            "SELECT COUNT(*) AS n FROM stock_movements WHERE ref_id = ? AND reason='sale'",
            (sale_id,)).fetchone()["n"]
        self.assertEqual(moves, 1)  # حركة واحدة للصنف فقط
        items = get_connection().execute(
            "SELECT * FROM sale_items WHERE sale_id = ? ORDER BY id", (sale_id,)).fetchall()
        self.assertEqual(len(items), 2)
        self.assertIsNone(items[1]["product_id"])
        self.assertEqual(items[1]["name"], "توصيل")

    def test_open_line_invalid_price(self):
        from modules.sales.cart import Cart

        cart = Cart()
        with self.assertRaises(ValueError):
            cart.add_open(0)
        with self.assertRaises(ValueError):
            cart.add_open(-500)


class TestSessionDenoms(Base):
    def test_close_session_stores_denoms(self):
        import json

        from database.db_connector import get_connection
        from modules.sales import sessions

        user = self.admin_user()
        sessions.open_session(user, D(10))
        sessions.close_session(user, D(10), denoms={"50": 0, "20": 0, "10": 1})
        row = get_connection().execute(
            "SELECT denoms FROM cash_sessions ORDER BY id DESC LIMIT 1").fetchone()
        self.assertEqual(json.loads(row["denoms"]), {"50": 0, "20": 0, "10": 1})


class TestPoDraft(Base):
    def test_draft_from_low_stock(self):
        from core.exceptions import ValidationError
        from modules.purchases import purchase_orders

        user = self.admin_user()
        p = self.make_product(stock=2)  # تحت حد التنبيه الافتراضي (5)
        po_id, po_no, n = purchase_orders.draft_from_low_stock(user)
        self.assertEqual(n, 1)
        po = purchase_orders.get_po(po_id)
        self.assertEqual(po["items"][0]["product_id"], p["id"])
        self.assertEqual(po["items"][0]["qty"], 8.0)  # 2×5 − 2
        # الأصناف اللي لها أمر مفتوح ما تتكرر
        with self.assertRaises(ValidationError):
            purchase_orders.draft_from_low_stock(user)


if __name__ == "__main__":
    unittest.main()
