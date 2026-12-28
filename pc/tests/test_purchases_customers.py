# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase, D


class PurchasesBase(GPOSTestCase):
    def make_product(self, name="كابتشينو", price=5.0, cost=2.0, stock=10):
        from modules.inventory.product_manager import create_product, get_product

        pid = create_product(name, D(price), D(cost), stock, "مشروبات")
        return get_product(pid)


class TestSuppliers(PurchasesBase):
    def test_supplier_crud(self):
        from modules.purchases import suppliers

        user = self.admin_user()
        sid = suppliers.add_supplier(user, "مورد التجار", "+218 910000000", "شركة التجار")
        self.assertEqual(suppliers.get_supplier(sid)["name"], "مورد التجار")
        suppliers.update_supplier(user, sid, "مورد الجملة", "+218 921111111", "", "")
        self.assertEqual(suppliers.get_supplier(sid)["name"], "مورد الجملة")
        suppliers.deactivate_supplier(user, sid)
        self.assertEqual(suppliers.list_suppliers(active_only=True), [])

    def test_staff_cannot_add_supplier(self):
        from core.exceptions import PermissionDenied
        from modules.purchases import suppliers

        with self.assertRaises(PermissionDenied):
            suppliers.add_supplier(self.staff_user(), "مورد")


class TestPurchases(PurchasesBase):
    def test_purchase_increments_stock_and_updates_cost(self):
        from database.db_connector import get_connection
        from modules.inventory.product_manager import get_product
        from modules.purchases import purchases

        user = self.admin_user()
        product = self.make_product(cost=2.0, stock=10)
        pid, pno = purchases.create_purchase(
            user, [{"product_id": product["id"], "qty": 5, "cost": D(2.5)}], paid=D(12.5))
        self.assertEqual(pno, 1)
        updated = get_product(product["id"])
        self.assertEqual(updated["stock"], 15)
        self.assertEqual(updated["cost"], D(2.5))
        moves = get_connection().execute(
            "SELECT * FROM stock_movements WHERE reason = 'purchase' AND ref_id = ?",
            (pid,)).fetchall()
        self.assertEqual(len(moves), 1)
        self.assertEqual(moves[0]["change"], 5)

    def test_purchase_rolls_back_on_bad_product(self):
        from core.exceptions import NotFound
        from modules.inventory.product_manager import get_product
        from modules.purchases import purchases

        user = self.admin_user()
        product = self.make_product(stock=10)
        with self.assertRaises(NotFound):
            purchases.create_purchase(user, [
                {"product_id": product["id"], "qty": 5, "cost": D(2.5)},
                {"product_id": 99999, "qty": 1, "cost": D(1.0)},
            ])
        # لا تغيير في المخزون ولا فاتورة
        self.assertEqual(get_product(product["id"])["stock"], 10)
        from database.db_connector import get_connection

        self.assertEqual(get_connection().execute(
            "SELECT COUNT(*) c FROM purchases").fetchone()["c"], 0)

    def test_paid_capped_at_total(self):
        from modules.purchases import purchases
        from modules.purchases.purchase_history import purchase_details

        user = self.admin_user()
        product = self.make_product(stock=10)
        pid, _ = purchases.create_purchase(
            user, [{"product_id": product["id"], "qty": 2, "cost": D(5.0)}], paid=D(999))
        self.assertEqual(purchase_details(pid)["purchase"]["paid"], D(10))

    def test_cancel_purchase_returns_stock(self):
        from modules.inventory.product_manager import get_product
        from modules.purchases import purchases

        user = self.admin_user()
        product = self.make_product(stock=10)
        pid, _ = purchases.create_purchase(
            user, [{"product_id": product["id"], "qty": 5, "cost": D(2.5)}])
        self.assertEqual(get_product(product["id"])["stock"], 15)
        purchases.cancel_purchase(user, pid)
        self.assertEqual(get_product(product["id"])["stock"], 10)


class TestCustomers(PurchasesBase):
    def test_customer_crud(self):
        from modules.customers import customers

        user = self.admin_user()
        cid = customers.add_customer(user, "أحمد", "+218 911111111")
        self.assertEqual(customers.get_customer(cid)["name"], "أحمد")
        customers.update_customer(user, cid, "أحمد علي", "+20 1012345678")
        self.assertEqual(customers.get_customer(cid)["phone"], "+20 1012345678")

    def test_sale_with_customer_and_history(self):
        from modules.customers import customers
        from modules.customers.customer_history import customer_sales, customer_totals
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale

        user = self.admin_user()
        cid = customers.add_customer(user, "زبون دائم")
        product = self.make_product(stock=10)
        cart = Cart()
        cart.add(product, 2)
        sale_id, _ = process_sale(user, cart, payment_method="cash", customer_id=cid)
        history = customer_sales(cid)
        self.assertEqual(len(history), 1)
        self.assertEqual(history[0]["id"], sale_id)
        totals = customer_totals(cid)
        self.assertEqual(totals["invoices"], 1)
        self.assertEqual(totals["total"], D(10))


if __name__ == "__main__":
    unittest.main()


class PhoneRuleTests(unittest.TestCase):
    def test_phone_rules(self):
        from core import phone
        from core.exceptions import ValidationError
        self.assertEqual(phone.join_phone("20", "١٠١٢٣٤٥٦٧٨"), "+20 1012345678")
        self.assertEqual(phone.join_phone("218", "912345678"), "+218 912345678")
        self.assertEqual(phone.join_phone("20", ""), "")
        with self.assertRaises(ValidationError):
            phone.join_phone("218", "0912345678")    # ليبيا 9 فقط، 10 مرفوض
        with self.assertRaises(ValidationError):
            phone.join_phone("218", "91234567")
        with self.assertRaises(ValidationError):
            phone.validate_stored("0911")
        self.assertEqual(phone.split_phone("+20 1012345678"), ("20", "1012345678"))
        self.assertTrue(phone.is_valid("961", "1234567") and phone.is_valid("961", "12345678"))
        self.assertEqual(len(phone.COUNTRIES), 32)
        with self.assertRaises(ValidationError):
            phone.join_phone("218", "012345678")   # صفر البداية مرفوض


class V13Tests(unittest.TestCase):
    def test_restore_rejects_junk(self):
        import tempfile, pathlib
        from services import backup_service
        from core.exceptions import ValidationError
        f = pathlib.Path(tempfile.mkdtemp()) / "x.db"
        f.write_bytes(b"not a database at all")
        with self.assertRaises(ValidationError):
            backup_service._validate_backup_file(f)
