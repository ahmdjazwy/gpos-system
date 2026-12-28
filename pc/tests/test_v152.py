# -*- coding: utf-8 -*-
"""اختبارات إصدار 1.5.2: الفواتير المعلّقة، العربون، منع البيع عند صفر مخزون،
استيراد CSV، الحضور، نبض اليوم، ومقارنة الفترة بالسابقة."""
import tempfile
from pathlib import Path

from tests.gpos_test_case import GPOSTestCase


class V152Base(GPOSTestCase):
    def _admin(self):
        return self.admin_user()

    def _product(self, name="صنف تجربة", price=10000, cost=5000, stock=10.0, **kw):
        from modules.inventory import product_manager
        return product_manager.create_product(name, price, cost, stock, "تجربة", **kw)

    def _cart(self, product, qty=1.0):
        from modules.sales.cart import Cart
        cart = Cart()
        cart.add({"id": product, "name": "صنف تجربة", "price": 10000, "cost": 5000}, qty)
        return cart


class TestHeldCarts(V152Base):
    def test_hold_and_restore_roundtrip(self):
        from modules.sales import held_carts
        from modules.sales.cart import Cart
        user = self._admin()
        pid = self._product()
        cart = self._cart(pid, 2)
        held_id = held_carts.hold(user, cart, label="زبون رجع")
        self.assertEqual(held_carts.count(), 1)
        rows = held_carts.list_held()
        self.assertEqual(rows[0]["items"], 1)
        self.assertEqual(rows[0]["total"], 20000)
        self.assertIn("زبون رجع", rows[0]["label"])
        back = Cart()
        held_carts.load_into(user, held_id, back)
        self.assertEqual(len(back), 1)
        self.assertEqual(back.lines[0]["qty"], 2)
        self.assertEqual(back.subtotal(), 20000)
        self.assertEqual(held_carts.count(), 0)

    def test_hold_empty_cart_rejected(self):
        from core.exceptions import ValidationError
        from modules.sales import held_carts
        from modules.sales.cart import Cart
        with self.assertRaises(ValidationError):
            held_carts.hold(self._admin(), Cart())

    def test_hold_does_not_touch_stock(self):
        from database.db_connector import get_connection
        from modules.sales import held_carts
        user = self._admin()
        pid = self._product(stock=7.0)
        held_carts.hold(user, self._cart(pid, 3))
        stock = get_connection().execute("SELECT stock FROM products WHERE id = ?", (pid,)).fetchone()["stock"]
        self.assertEqual(stock, 7.0)

    def test_discard(self):
        from modules.sales import held_carts
        user = self._admin()
        held_id = held_carts.hold(user, self._cart(self._product()))
        held_carts.discard(user, held_id)
        self.assertEqual(held_carts.count(), 0)


class TestZeroStock(V152Base):
    def test_blocked_by_default(self):
        from core.exceptions import InsufficientStock
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=0.0)
        with self.assertRaises(InsufficientStock):
            checkout.process_sale(user, self._cart(pid, 1), 0, "cash")

    def test_per_item_oversell_allows(self):
        from database.db_connector import get_connection
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=0.0)
        with get_connection() as con:
            con.execute("UPDATE products SET oversell = 1 WHERE id = ?", (pid,))
        sale_id, invoice_no = checkout.process_sale(user, self._cart(pid, 1), 0, "cash")
        self.assertGreater(invoice_no, 0)
        stock = get_connection().execute("SELECT stock FROM products WHERE id = ?", (pid,)).fetchone()["stock"]
        self.assertEqual(stock, -1.0)

    def test_settings_switch_disables_block(self):
        from database.db_initializer import set_setting
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=0.0)
        set_setting("block_zero_stock", "0")
        checkout.process_sale(user, self._cart(pid, 1), 0, "cash")
        set_setting("block_zero_stock", "1")


class TestDeposit(V152Base):
    def test_deposit_reduces_debt(self):
        from modules.customers import customers as customers_mod
        from modules.customers.debts import customer_debt
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "زبون عربون", "+218 910000000")
        sale_id, _ = checkout.process_sale(user, self._cart(pid, 1), 0, "credit",
                                           customer_id=cid, deposit=4000)
        self.assertEqual(customer_debt(cid), 6000)
        sale = checkout.get_sale_with_items(sale_id)
        self.assertEqual(sale["deposit"], 4000)
        self.assertEqual(sale["customer_name"], "زبون عربون")

    def test_deposit_only_on_credit(self):
        from core.exceptions import ValidationError
        from modules.customers import customers as customers_mod
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "زبون كاش", "")
        with self.assertRaises(ValidationError):
            checkout.process_sale(user, self._cart(pid, 1), 0, "cash",
                                  customer_id=cid, deposit=1000)

    def test_deposit_lands_in_cashier_drawer(self):
        """العربون النقدي على فاتورة آجلة لازم يظهر في متوقع درج الوردية."""
        from modules.customers import customers as customers_mod
        from modules.sales import checkout, sessions
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "زبون عربون وردية", "")
        sid = sessions.open_session(user, 0)
        checkout.process_sale(user, self._cart(pid, 1), 0, "credit",
                              customer_id=cid, deposit=4000)
        totals = sessions.session_totals(sid)
        self.assertEqual(totals["debt"].get("cash", 0), 4000,
                         "العربون يتسجل كتحصيل نقدي في الوردية")
        res = sessions.close_session(user, 4000)
        self.assertEqual(res["expected"], 4000,
                         "متوقع الدرج = العربون المحصّل")
        self.assertEqual(res["difference"], 0)

    def test_deposit_cannot_exceed_total(self):
        from core.exceptions import ValidationError
        from modules.customers import customers as customers_mod
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "زبون كبير", "")
        with self.assertRaises(ValidationError):
            checkout.process_sale(user, self._cart(pid, 1), 0, "credit",
                                  customer_id=cid, deposit=999999)


class TestCsvImport(V152Base):
    def test_import_creates_and_updates(self):
        from database.db_connector import get_connection
        from services import csv_import
        user = self._admin()
        tmp = Path(tempfile.mkdtemp()) / "products.csv"
        tmp.write_text("الاسم,السعر,التكلفة,الكمية,الباركود,القسم\n"
                       "شاي,2.500,1.000,20,111,مشروبات\n"
                       "قهوة,4.000,2.500,10,222,مشروبات\n", encoding="utf-8")
        res = csv_import.import_products(user, str(tmp))
        self.assertEqual(res["created"], 2)
        row = get_connection().execute("SELECT price, cost, stock FROM products WHERE barcode = '111'").fetchone()
        self.assertEqual(row["price"], 2500)
        self.assertEqual(row["cost"], 1000)
        self.assertEqual(row["stock"], 20.0)
        # مرة ثانية: تحديث بدون تكرار
        tmp.write_text("name,price,cost,stock,barcode\nشاي,3.000,1.000,25,111\n", encoding="utf-8")
        res2 = csv_import.import_products(user, str(tmp))
        self.assertEqual(res2["updated"], 1)
        n = get_connection().execute("SELECT COUNT(*) AS n FROM products WHERE barcode = '111'").fetchone()["n"]
        self.assertEqual(n, 1)

    def test_missing_name_column(self):
        from core.exceptions import ValidationError
        from services import csv_import
        tmp = Path(tempfile.mkdtemp()) / "bad.csv"
        tmp.write_text("price,cost\n1,2\n", encoding="utf-8")
        with self.assertRaises(ValidationError):
            csv_import.preview(str(tmp))


class TestAttendance(V152Base):
    def test_check_in_out(self):
        from modules.users import attendance
        user = self._admin()
        t_in = attendance.check_in(user)
        self.assertTrue(t_in)
        rows = attendance.today_rows()
        me = next(r for r in rows if r["user_id"] == user["id"])
        self.assertEqual(me["state"], "حاضر")
        attendance.check_out(user)
        rows = attendance.today_rows()
        me = next(r for r in rows if r["user_id"] == user["id"])
        self.assertEqual(me["state"], "منصرف")

    def test_double_check_in_rejected(self):
        from core.exceptions import ValidationError
        from modules.users import attendance
        user = self._admin()
        attendance.check_in(user)
        with self.assertRaises(ValidationError):
            attendance.check_in(user)


class TestDayPulse(V152Base):
    def test_pulse_after_sale(self):
        from services import day_pulse
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=10.0)
        checkout.process_sale(user, self._cart(pid, 2), 0, "cash")
        p = day_pulse.pulse()
        self.assertEqual(p["invoices"], 1)
        self.assertEqual(p["revenue"], 20000)
        self.assertIsInstance(day_pulse.line(), str)
        self.assertIn("مبيعات اليوم", day_pulse.line())

    def test_vs_previous_returns_numbers(self):
        from modules.reports import sales_reports
        out = sales_reports.vs_previous("today")
        self.assertIn("change_pct", out)
        self.assertIn("current", out)


class TestReceiptCustomer(V152Base):
    def test_receipt_shows_customer_and_deposit(self):
        from modules.customers import customers as customers_mod
        from modules.sales import checkout
        from services.invoice_generator import render_receipt_text
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "أحمد", "+218 912345678")
        sale_id, _ = checkout.process_sale(user, self._cart(pid, 1), 0, "credit",
                                           customer_id=cid, deposit=3000)
        text = render_receipt_text(checkout.get_sale_with_items(sale_id))
        self.assertIn("أحمد", text)
        self.assertIn("+218 912345678", text)
        self.assertIn("عربون", text)


class TestUpgradeFrom151(V152Base):
    """الترقية من قاعدة 1.5.1: الأعمدة والجداول الجديدة تُضاف بدون فقدان بيانات."""

    def test_upgrade_keeps_data_and_adds_v152_pieces(self):
        from database.db_connector import get_connection, transaction
        from database.db_initializer import initialize_database
        from modules.sales import checkout

        user = self._admin()
        pid = self._product(name="صنف قديم", stock=9.0)
        sale_id, _ = checkout.process_sale(user, self._cart(pid, 1), 0, "cash")

        con = get_connection()
        # نرجّع القاعدة لحالة 1.5.1: نشيل الأعمدة والجداول والإعداد الجديد
        con.execute("ALTER TABLE products DROP COLUMN oversell")
        con.execute("ALTER TABLE sales DROP COLUMN deposit")
        con.execute("DROP TABLE held_cart_items")
        con.execute("DROP TABLE held_carts")
        con.execute("DROP TABLE attendance")
        con.execute("DELETE FROM settings WHERE key = 'block_zero_stock'")
        con.commit()

        initialize_database()  # الترقية

        cols_products = {r["name"] for r in con.execute("PRAGMA table_info(products)").fetchall()}
        cols_sales = {r["name"] for r in con.execute("PRAGMA table_info(sales)").fetchall()}
        tables = {r["name"] for r in con.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'").fetchall()}
        self.assertIn("oversell", cols_products)
        self.assertIn("deposit", cols_sales)
        for table in ("held_carts", "held_cart_items", "attendance"):
            self.assertIn(table, tables)
        self.assertEqual(con.execute(
            "SELECT value FROM settings WHERE key = 'block_zero_stock'").fetchone()["value"], "1")
        # البيانات القديمة باقية
        self.assertEqual(con.execute("SELECT COUNT(*) AS n FROM sales").fetchone()["n"], 1)
        self.assertEqual(con.execute(
            "SELECT stock FROM products WHERE id = ?", (pid,)).fetchone()["stock"], 8.0)
        self.assertEqual(checkout.get_sale_with_items(sale_id)["total"], 10000)


class TestUntrackedStock(V152Base):
    def test_untracked_product_sells_at_any_stock(self):
        from modules.inventory import product_manager
        from modules.sales import checkout
        user = self._admin()
        pid = product_manager.create_product("خدمة", 5000, 0, 0.0, "خدمات", track_stock=False)
        sale_id, invoice = checkout.process_sale(user, self._cart(pid, 3), 0, "cash")
        self.assertGreater(invoice, 0)
        stock = checkout.get_connection().execute(
            "SELECT stock FROM products WHERE id = ?", (pid,)).fetchone()["stock"]
        self.assertEqual(stock, 0.0)  # بدون تتبع: المخزون ما يتحرك


class TestEmptyDatabase(V152Base):
    """أول تشغيل: القاعدة فاضية — ما يصير أي انفجار في الميزات الجديدة."""

    def test_day_pulse_on_empty_shop(self):
        from services import day_pulse
        p = day_pulse.pulse()
        self.assertEqual(p["revenue"], 0)
        self.assertEqual(p["invoices"], 0)
        self.assertEqual(p["unpaid_count"], 0)
        self.assertTrue(day_pulse.line())

    def test_held_carts_empty(self):
        from modules.sales import held_carts
        self.assertEqual(held_carts.count(), 0)
        self.assertEqual(held_carts.list_held(), [])

    def test_attendance_today_without_records(self):
        from modules.users import attendance
        rows = attendance.today_rows()
        self.assertTrue(rows)  # المدير موجود
        self.assertTrue(all(r["state"] == "غائب" for r in rows))
        self.assertEqual(attendance.summary(30), [])

    def test_csv_import_empty_file(self):
        import tempfile
        from pathlib import Path
        from core.exceptions import ValidationError
        from services import csv_import
        tmp = Path(tempfile.mkdtemp()) / "empty.csv"
        tmp.write_text("الاسم,السعر\n", encoding="utf-8")
        data = csv_import.preview(str(tmp))
        self.assertEqual(data["rows"], [])
        res = csv_import.import_products(self._admin(), str(tmp))
        self.assertEqual((res["created"], res["updated"]), (0, 0))

    def test_whatsapp_links(self):
        from services import whatsapp
        self.assertEqual(whatsapp.digits("0912345678"), "218912345678")
        self.assertIn("wa.me/218912345678", whatsapp.link("0912345678", "مرحبا"))
        self.assertEqual(whatsapp.digits(""), "")
        self.assertIsNone(whatsapp.open_chat("", "نص"))  # بدون رقم ما يفتح شي


class TestDepositWithPoints(V152Base):
    """العربون ما يزيد عن المطلوب بعد استبدال النقاط."""

    def test_deposit_checked_after_points(self):
        from core.exceptions import ValidationError
        from modules.customers import customers as customers_mod, loyalty
        from modules.sales import checkout
        user = self._admin()
        pid = self._product(stock=5.0)
        cid = customers_mod.add_customer(user, "زبون نقاط", "+218 910000001")
        from database.db_connector import transaction
        with transaction() as tx:
            loyalty.earn_tx(tx, cid, 40000)  # 40 دينار مبيعات => نقاط
        with self.assertRaises(ValidationError):
            checkout.process_sale(user, self._cart(pid, 1), 0, "credit", customer_id=cid,
                                  deposit=10000, points_to_redeem=loyalty.balance(cid))


class TestQuickCustomer(V152Base):
    """اسم/هاتف مكتوب بالسلة: ينضاف لقائمة الزبائن ويرتبط بالفاتورة."""

    def test_phone_creates_customer_and_reuses_it(self):
        from modules.customers.customers import resolve_or_create, list_customers
        actor = self._admin()
        cid = resolve_or_create(actor, "سالم الفيتوري", "0912345678")
        self.assertTrue(cid)
        rows = [c for c in list_customers(active_only=False) if c["id"] == cid]
        from core.phone import digits_of
        self.assertEqual(rows[0]["phone"], "+218 912345678")
        # نفس الرقم مرة ثانية ما يضيف زبون جديد.
        again = resolve_or_create(actor, "اسم ثاني", "0912345678")
        self.assertEqual(again, cid)

    def test_name_only_still_creates(self):
        from modules.customers.customers import resolve_or_create
        cid = resolve_or_create(self._admin(), "زبون بدون رقم", "")
        self.assertTrue(cid)


class TestCustomerWhatsAppAccount(V152Base):
    """حساب واتساب للزبون: خانة اختيارية بدون رقم، وما تمنع البيع."""

    def test_customer_with_account_and_no_phone(self):
        from modules.customers.customers import add_customer, get_customer
        cid = add_customer(self._admin(), "زبون حساب", "", "", "@salem.f")
        row = get_customer(cid)
        self.assertEqual(row["wa_user"], "salem.f")
        self.assertEqual(row["phone"] or "", "")

    def test_update_keeps_account(self):
        from modules.customers.customers import add_customer, update_customer, get_customer
        actor = self._admin()
        cid = add_customer(actor, "زبون", "", "")
        update_customer(actor, cid, "زبون", "", "", "nora_shop")
        self.assertEqual(get_customer(cid)["wa_user"], "nora_shop")

    def test_resolve_or_create_by_account_only(self):
        from modules.customers.customers import resolve_or_create, get_customer
        cid = resolve_or_create(self._admin(), "", "", "wa_only_user")
        row = get_customer(cid)
        self.assertEqual(row["wa_user"], "wa_only_user")
        self.assertEqual(row["name"], "wa_only_user")
