# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase, D


class SalesBase(GPOSTestCase):
    def make_product(self, name="كابتشينو", price=5.0, cost=2.0, stock=10):
        from modules.inventory.product_manager import create_product, get_product

        pid = create_product(name, D(price), D(cost), stock, "مشروبات")
        return get_product(pid)

    def make_cart(self, product, qty=2):
        from modules.sales.cart import Cart

        cart = Cart()
        cart.add(product, qty)
        return cart


class TestCheckout(SalesBase):
    def test_sale_records_and_decrements_stock(self):
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        product = self.make_product(stock=10)
        cart = self.make_cart(product, 2)  # 2 × 5 = 10, خصم 4 → 6
        sale_id, invoice_no = process_sale(user, cart, discount=D(4), payment_method="cash")

        self.assertEqual(invoice_no, 1)
        sale = get_connection().execute("SELECT * FROM sales WHERE id = ?",
                                        (sale_id,)).fetchone()
        self.assertEqual(sale["subtotal"], D(10))
        self.assertEqual(sale["discount"], D(4))
        self.assertEqual(sale["total"], D(6))
        self.assertEqual(sale["status"], "completed")
        self.assertEqual(sale["payment_method"], "cash")

        items = get_connection().execute(
            "SELECT * FROM sale_items WHERE sale_id = ?", (sale_id,)).fetchall()
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["qty"], 2)

        stock = get_connection().execute(
            "SELECT stock FROM products WHERE id = ?", (product["id"],)).fetchone()["stock"]
        self.assertEqual(stock, 8)

        moves = get_connection().execute(
            "SELECT * FROM stock_movements WHERE product_id = ? AND reason = 'sale'",
            (product["id"],)).fetchall()
        self.assertEqual(len(moves), 1)
        self.assertEqual(moves[0]["change"], -2)

    def test_invoice_numbers_increment(self):
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        product = self.make_product()
        _, no1 = process_sale(user, self.make_cart(product, 1), 0, "cash")
        _, no2 = process_sale(user, self.make_cart(product, 1), 0, "card")
        self.assertEqual((no1, no2), (1, 2))

    def test_insufficient_stock_rolls_back_everything(self):
        from core.exceptions import InsufficientStock
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        product = self.make_product(stock=1)
        cart = self.make_cart(product, 5)
        with self.assertRaises(InsufficientStock):
            process_sale(user, cart, 0, "cash")

        # لا فاتورة ولا حركة مخزون ولا ترقيم ضاع
        self.assertEqual(get_connection().execute(
            "SELECT COUNT(*) AS n FROM sales").fetchone()["n"], 0)
        self.assertEqual(get_connection().execute(
            "SELECT COUNT(*) AS n FROM stock_movements").fetchone()["n"], 0)
        stock = get_connection().execute(
            "SELECT stock FROM products WHERE id = ?", (product["id"],)).fetchone()["stock"]
        self.assertEqual(stock, 1)

    def test_empty_cart_and_bad_payment_rejected(self):
        from core.exceptions import ValidationError
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        with self.assertRaises(ValidationError):
            process_sale(user, Cart(), 0, "cash")
        with self.assertRaises(ValidationError):
            process_sale(user, self.make_cart(self.make_product(), 1), 0, "voucher")

    def test_staff_can_sell(self):
        from modules.sales.checkout import process_sale

        staff = self.staff_user()
        product = self.make_product()
        _, invoice_no = process_sale(staff, self.make_cart(product, 1), 0, "cash")
        self.assertEqual(invoice_no, 1)

    def test_discount_capped_at_subtotal(self):
        from modules.sales.checkout import get_sale_with_items, process_sale

        user = self.admin_user()
        product = self.make_product()
        sale_id, _ = process_sale(user, self.make_cart(product, 1), D(999), "cash")
        sale = get_sale_with_items(sale_id)
        self.assertEqual(sale["total"], 0)


class TestRefund(SalesBase):
    def test_refund_restores_stock_and_marks_sale(self):
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale, refund_sale

        user = self.admin_user()
        product = self.make_product(stock=10)
        sale_id, _ = process_sale(user, self.make_cart(product, 3), 0, "cash")
        refund_sale(user, sale_id)

        sale = get_connection().execute("SELECT * FROM sales WHERE id = ?",
                                        (sale_id,)).fetchone()
        self.assertEqual(sale["status"], "refunded")
        self.assertIsNotNone(sale["refunded_at"])
        stock = get_connection().execute(
            "SELECT stock FROM products WHERE id = ?", (product["id"],)).fetchone()["stock"]
        self.assertEqual(stock, 10)

    def test_double_refund_rejected(self):
        from core.exceptions import ValidationError
        from modules.sales.checkout import process_sale, refund_sale

        user = self.admin_user()
        product = self.make_product()
        sale_id, _ = process_sale(user, self.make_cart(product, 1), 0, "cash")
        refund_sale(user, sale_id)
        with self.assertRaises(ValidationError):
            refund_sale(user, sale_id)


class TestReports(SalesBase):
    def test_profit_math(self):
        from modules.reports.sales_reports import per_cashier, per_item, summary
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        product = self.make_product(price=5.0, cost=2.0)
        process_sale(user, self.make_cart(product, 2), 0, "cash")  # 10 مبيعات، 4 تكلفة
        s = summary("today")
        self.assertEqual(s["revenue"], D(10))
        self.assertEqual(s["cost"], D(4))
        self.assertEqual(s["profit"], D(6))
        self.assertEqual(s["invoices"], 1)

        items = per_item("today")
        self.assertEqual(items[0]["name"], "كابتشينو")
        self.assertEqual(items[0]["profit"], D(6))

        cashiers = per_cashier("today")
        self.assertEqual(cashiers[0]["cashier"], "admin")
        self.assertEqual(cashiers[0]["revenue"], D(10))

    def test_refunded_sale_excluded_from_profit(self):
        from modules.reports.sales_reports import summary
        from modules.sales.checkout import process_sale, refund_sale

        user = self.admin_user()
        product = self.make_product()
        sale_id, _ = process_sale(user, self.make_cart(product, 2), 0, "cash")
        refund_sale(user, sale_id)
        s = summary("today")
        self.assertEqual(s["revenue"], 0)
        self.assertEqual(s["refunds"], 1)


if __name__ == "__main__":
    unittest.main()


class TestStaffDiscount(SalesBase):
    def test_staff_big_discount_needs_admin_password(self):
        from core.exceptions import NeedsApproval
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale

        staff = self.staff_user()
        product = self.make_product(stock=10)
        with self.assertRaises(NeedsApproval):
            process_sale(staff, self.make_cart(product, 2), discount=D(5), payment_method="cash")   # 50%
        self.assertEqual(get_connection().execute(
            "SELECT COUNT(*) AS n FROM sales").fetchone()["n"], 0)
        with self.assertRaises(NeedsApproval):
            process_sale(staff, self.make_cart(product, 2), discount=D(5), payment_method="cash",
                         approver_password="wrong")
        process_sale(staff, self.make_cart(product, 2), discount=D(1), payment_method="cash")        # 10% بدون موافقة
        sid, _ = process_sale(staff, self.make_cart(product, 2), discount=D(5), payment_method="cash",
                              approver_password="admin123")
        self.assertEqual(get_connection().execute(
            "SELECT total FROM sales WHERE id=?", (sid,)).fetchone()["total"], D(5))
        self.assertEqual(get_connection().execute(
            "SELECT stock FROM products WHERE id=?", (product["id"],)).fetchone()["stock"], 6)


class TestV14(SalesBase):
    def test_tax_exclusive_and_note_and_reports(self):
        from database.db_connector import get_connection
        from database.db_initializer import set_setting
        from modules.reports.sales_reports import summary
        from modules.sales.checkout import process_sale

        set_setting("tax_enabled", "1"); set_setting("tax_rate", "10"); set_setting("tax_included", "0")
        user = self.admin_user()
        p = self.make_product(price=5.0, stock=10)
        cart = self.make_cart(p, 2)
        cart.set_note(p["id"], "بدون سكر")
        sid, _ = process_sale(user, cart, discount=0, payment_method="cash")
        con = get_connection()
        s = con.execute("SELECT * FROM sales WHERE id=?", (sid,)).fetchone()
        self.assertEqual((s["tax"], s["total"]), (D(1), D(11)))
        self.assertEqual(con.execute("SELECT note FROM sale_items WHERE sale_id=?", (sid,)).fetchone()["note"], "بدون سكر")
        self.assertEqual(summary("today")["revenue"], D(10))

    def test_tax_included(self):
        from core.tax import compute_tax
        self.assertEqual(compute_tax(D(11), 10, True), D(1))

    def test_unavailable_blocked_and_search(self):
        from core.exceptions import ValidationError
        from modules.inventory.product_manager import find_by_barcode, search_products, set_available
        from modules.sales.checkout import process_sale
        from modules.inventory.product_manager import create_product, get_product

        pid = create_product("شاي", D(2), D(1), 5, "مشروبات", barcode="111")
        set_available(pid, False)
        with self.assertRaises(ValidationError):
            process_sale(self.admin_user(), self.make_cart(get_product(pid), 1), 0, "cash")
        self.assertEqual(find_by_barcode("111")["id"], pid)
        self.assertEqual(search_products("شا", sellable_only=True), [])
        self.assertEqual(len(search_products("111")), 1)
        with self.assertRaises(ValidationError):
            create_product("آخر", D(1), D(0.5), 1, "مشروبات", barcode="111")

    def test_undo_last_invoice_restores_stock(self):
        from database.db_connector import get_connection
        from modules.sales.checkout import process_sale, undo_last_invoice
        user = self.admin_user()
        p = self.make_product(stock=10)
        process_sale(user, self.make_cart(p, 3), 0, "cash")
        n = undo_last_invoice(user)
        self.assertEqual(n, 1)
        self.assertEqual(get_connection().execute("SELECT stock FROM products WHERE id=?", (p["id"],)).fetchone()["stock"], 10)

    def test_paper_size_changes_receipt_width(self):
        from database.db_initializer import set_setting
        from modules.settings.general_settings import paper_chars
        set_setting("paper_size", "58"); a = paper_chars()
        set_setting("paper_size", "A4"); b = paper_chars()
        set_setting("paper_size", "custom"); set_setting("paper_custom_mm", "100")
        self.assertTrue(a < b and paper_chars() == 60)
