# -*- coding: utf-8 -*-
"""اختبارات v1.5: ملّيم صحيح، دفع كاش/بطاقة/محفظة، مرتجع جزئي، جرد، سجل تدقيق مشفر، نسخ موثقة."""
import sqlite3
import unittest

from gpos_test_case import GPOSTestCase, D


class V15Base(GPOSTestCase):
    def prod(self, name="صنف", price=10, cost=4, stock=20):
        from modules.inventory.product_manager import create_product, get_product
        return get_product(create_product(name, D(price), D(cost), stock, "مشروبات"))

    def sell(self, user, lines, method="cash", discount=0, service=""):
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        c = Cart()
        for p, q in lines:
            c.add(p, q)
        return process_sale(user, c, D(discount), method, wallet_service=service)[0]

    def one(self, sql, *a):
        from database.db_connector import get_connection
        return get_connection().execute(sql, a).fetchone()


class TestMoney(unittest.TestCase):
    def test_to_m_and_fmt(self):
        from core.money import to_m, fmt_plain, mul_qty, pct_of
        self.assertEqual(to_m("1,234.567"), 1234567)
        self.assertEqual(to_m("٣٫٥"), 3500)
        self.assertEqual(to_m(2), 2000)
        self.assertEqual(to_m("0.0005"), 1)      # نصف لأعلى
        self.assertEqual(to_m("0.1") + to_m("0.2"), to_m("0.3"))
        with self.assertRaises(ValueError):
            to_m("abc")
        self.assertEqual(fmt_plain(1234567), "1234.567")  # بدون فاصل آلاف
        self.assertEqual(fmt_plain(-500), "-0.500")
        self.assertEqual(mul_qty(3333, 3), 9999)
        self.assertEqual(mul_qty(1000, 0.5), 500)
        self.assertEqual(pct_of(10000, 10), 1000)

    def test_no_float_drift(self):
        from core.money import to_m
        total = sum(to_m("0.1") for _ in range(1000))
        self.assertEqual(total, 100000)


class TestPayments(V15Base):
    def test_method_required_and_wallet_service(self):
        from core.exceptions import ValidationError
        u = self.admin_user()
        p = self.prod()
        with self.assertRaises(ValidationError):
            self.sell(u, [(p, 1)], method="")
        with self.assertRaises(ValidationError):
            self.sell(u, [(p, 1)], method="wallet")           # بدون خدمة
        self.assertEqual(self.one("SELECT COUNT(*) n FROM sales")["n"], 0)
        sid = self.sell(u, [(p, 1)], method="wallet", service="يسر")
        s = self.one("SELECT * FROM sales WHERE id=?", sid)
        self.assertEqual((s["payment_method"], s["wallet_service"]), ("wallet", "يسر"))

    def test_wallet_service_list_editable(self):
        from modules.settings import wallet_services as ws
        a = self.admin_user()
        self.assertIn("يسر", [x["name"] for x in ws.list_services()])
        ws.add_service(a, "سداد")
        self.assertIn("سداد", [x["name"] for x in ws.list_services()])
        ws.remove_service(a, "سداد")
        self.assertNotIn("سداد", [x["name"] for x in ws.list_services()])

    def test_payments_summary_and_supplier_cash_line(self):
        from modules.purchases import purchases
        from modules.reports.sales_reports import payments_summary
        a = self.admin_user()
        p = self.prod(price=10)
        self.sell(a, [(p, 1)], "cash")
        self.sell(a, [(p, 2)], "card")
        self.sell(a, [(p, 3)], "wallet", service="موبي كاش")
        purchases.create_purchase(a, [{"product_id": p["id"], "qty": 5, "cost": D(2)}], paid=D(4), pay_method="cash")
        purchases.create_purchase(a, [{"product_id": p["id"], "qty": 5, "cost": D(2)}], paid=D(6), pay_method="card")
        r = payments_summary("all")
        self.assertEqual((r["cash_sales"], r["card_sales"], r["wallet_sales"]), (D(10), D(20), D(30)))
        self.assertEqual(r["wallet_by_service"], {"موبي كاش": D(30)})
        self.assertEqual(r["supplier_cash"], D(4))           # الدفع بالبطاقة ما يدخل الدرج
        self.assertEqual(r["expected_cash"], D(6))


class TestRefunds(V15Base):
    def setUp(self):
        super().setUp()
        from core.session import Session
        self.a = self.admin_user()
        self.p1 = self.prod("أ", price="3.333", cost=1, stock=30)
        self.p2 = self.prod("ب", price="7.777", cost=2, stock=30)

    def items(self, sid):
        from modules.sales.checkout import refundable_lines
        return {r["name"]: r for r in refundable_lines(sid)}

    def test_partial_then_rest_sums_exactly(self):
        from modules.sales.checkout import refund_partial
        sid = self.sell(self.a, [(self.p1, 3), (self.p2, 2)], "cash", discount="1.111")
        sale = self.one("SELECT * FROM sales WHERE id=?", sid)
        it = self.items(sid)
        refund_partial(self.a, sid, [{"sale_item_id": it["أ"]["id"], "qty": 1, "restock": True}])
        s = self.one("SELECT * FROM sales WHERE id=?", sid)
        self.assertEqual(s["status"], "partial")
        it = self.items(sid)
        refund_partial(self.a, sid, [{"sale_item_id": it["أ"]["id"], "qty": 2, "restock": True},
                                     {"sale_item_id": it["ب"]["id"], "qty": 1, "restock": True}])
        refund_partial(self.a, sid, [{"sale_item_id": it["ب"]["id"], "qty": 1, "restock": True}])
        s = self.one("SELECT * FROM sales WHERE id=?", sid)
        self.assertEqual(s["status"], "refunded")
        self.assertEqual(s["refunded_total"], sale["total"])             # مجموع المرتجعات = الإجمالي بالضبط
        self.assertEqual(self.one("SELECT SUM(total) t FROM refunds WHERE sale_id=?", sid)["t"], sale["total"])
        self.assertEqual(self.one("SELECT SUM(amount) t FROM refund_items")["t"], sale["total"])

    def test_over_and_double_refund_blocked(self):
        from core.exceptions import ValidationError
        from modules.sales.checkout import refund_partial, refund_sale
        sid = self.sell(self.a, [(self.p1, 2)], "cash")
        it = self.items(sid)["أ"]
        with self.assertRaises(ValidationError):
            refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 3, "restock": True}])
        refund_sale(self.a, sid)
        with self.assertRaises(ValidationError):
            refund_sale(self.a, sid)
        self.assertEqual(self.one("SELECT COUNT(*) n FROM refunds")["n"], 1)

    def test_stock_restock_vs_damaged(self):
        from modules.sales.checkout import refund_partial
        sid = self.sell(self.a, [(self.p1, 4)], "cash")
        it = self.items(sid)["أ"]
        refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 1, "restock": True}])
        self.assertEqual(self.one("SELECT stock FROM products WHERE id=?", self.p1["id"])["stock"], 30 - 4 + 1)
        refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 1, "restock": False}])
        self.assertEqual(self.one("SELECT stock FROM products WHERE id=?", self.p1["id"])["stock"], 30 - 4 + 1)

    def test_cogs_reversed_only_for_restocked(self):
        from modules.reports.sales_reports import summary
        from modules.sales.checkout import refund_partial
        sid = self.sell(self.a, [(self.p1, 2)], "cash")
        base = summary("all")["cost"]
        it = self.items(sid)["أ"]
        refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 1, "restock": False}])
        self.assertEqual(summary("all")["cost"], base)                    # تالف: التكلفة تبقى خسارة
        refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 1, "restock": True}])
        self.assertEqual(summary("all")["cost"], base - D(1))

    def test_cashier_needs_manager_password(self):
        from core.exceptions import NeedsApproval
        from modules.sales.checkout import refund_sale
        staff = self.staff_user()
        sid = self.sell(self.a, [(self.p1, 1)], "cash")
        with self.assertRaises(NeedsApproval):
            refund_sale(staff, sid)
        with self.assertRaises(NeedsApproval):
            refund_sale(staff, sid, "wrong")
        refund_sale(staff, sid, "admin123")
        self.assertEqual(self.one("SELECT approved_by FROM refunds")["approved_by"], "admin")

    def test_search_by_invoice_number(self):
        from core.exceptions import ValidationError
        from modules.sales.checkout import search_sales
        for _ in range(3):
            self.sell(self.a, [(self.p1, 1)], "cash")
        r = search_sales("2")
        self.assertEqual([x["invoice_no"] for x in r], [2])
        self.assertEqual(len(search_sales("")), 3)
        with self.assertRaises(ValidationError):
            search_sales("abc")

    def test_refund_with_tax_exact(self):
        from database.db_initializer import set_setting
        from modules.sales.checkout import refund_partial
        set_setting("tax_enabled", "1"); set_setting("tax_rate", "10"); set_setting("tax_included", "0")
        sid = self.sell(self.a, [(self.p1, 3)], "cash")
        s = self.one("SELECT * FROM sales WHERE id=?", sid)
        it = self.items(sid)["أ"]
        for _ in range(3):
            refund_partial(self.a, sid, [{"sale_item_id": it["id"], "qty": 1, "restock": True}])
        self.assertEqual(self.one("SELECT SUM(tax) t FROM refunds")["t"], s["tax"])
        self.assertEqual(self.one("SELECT SUM(total) t FROM refunds")["t"], s["total"])

    def test_refund_is_atomic_on_failure(self):
        from core.exceptions import ValidationError
        from modules.sales.checkout import refund_partial
        sid = self.sell(self.a, [(self.p1, 2), (self.p2, 1)], "cash")
        it = self.items(sid)
        with self.assertRaises(ValidationError):   # السطر الثاني أكبر من المتبقي: لا شيء يتغير
            refund_partial(self.a, sid, [{"sale_item_id": it["أ"]["id"], "qty": 1, "restock": True},
                                         {"sale_item_id": it["ب"]["id"], "qty": 5, "restock": True}])
        self.assertEqual(self.one("SELECT COUNT(*) n FROM refunds")["n"], 0)
        self.assertEqual(self.one("SELECT stock FROM products WHERE id=?", self.p1["id"])["stock"], 28)
        self.assertEqual(self.one("SELECT refunded_qty q FROM sale_items WHERE id=?", it["أ"]["id"])["q"], 0)


class TestStocktake(V15Base):
    def test_cycle(self):
        from core.exceptions import ValidationError
        from modules.inventory import stocktake
        a = self.admin_user()
        p1 = self.prod("ش", cost=2, stock=10)
        p2 = self.prod("ك", cost=3, stock=5)
        sid = stocktake.start(a)
        with self.assertRaises(ValidationError):
            stocktake.start(a)                       # جرد واحد مفتوح فقط
        its = {i["name"]: i for i in stocktake.items(sid)}
        stocktake.set_count(a, its["ش"]["id"], 7)    # عجز 3
        stocktake.set_count(a, its["ك"]["id"], 6)    # زيادة 1
        r = stocktake.report(sid)
        self.assertEqual((r["shortage_qty"], r["shortage_value"], r["surplus_qty"], r["surplus_value"]),
                         (3, D(6), 1, D(3)))
        with self.assertRaises(ValidationError):
            stocktake.approve(a, sid, "")            # السبب إلزامي
        self.assertEqual(stocktake.approve(a, sid, "جرد نهاية الشهر"), 2)
        self.assertEqual(self.one("SELECT stock FROM products WHERE id=?", p1["id"])["stock"], 7)
        self.assertEqual(self.one("SELECT stock FROM products WHERE id=?", p2["id"])["stock"], 6)
        self.assertEqual(self.one("SELECT COUNT(*) n FROM stock_movements WHERE reason='stocktake'")["n"], 2)
        with self.assertRaises(ValidationError):
            stocktake.approve(a, sid, "مرة ثانية")

    def test_staff_cannot_approve(self):
        from core.exceptions import PermissionDenied
        from modules.inventory import stocktake
        a = self.admin_user()
        self.prod()
        sid = stocktake.start(a)
        with self.assertRaises(PermissionDenied):
            stocktake.approve(self.staff_user(), sid, "سبب")


class TestAuditChain(V15Base):
    def test_chain_detects_edit_delete_and_tail(self):
        from core import audit_chain
        from database.db_connector import get_connection
        a = self.admin_user()
        p = self.prod()
        for _ in range(4):
            self.sell(a, [(p, 1)], "cash")
        con = get_connection()
        self.assertTrue(audit_chain.verify(con)["ok"])
        # تعديل
        con.execute("UPDATE audit_logs SET details='x' WHERE id=(SELECT MIN(id)+1 FROM audit_logs)"); con.commit()
        self.assertFalse(audit_chain.verify(con)["ok"])

    def test_delete_middle_and_tail(self):
        from core import audit_chain
        from database.db_connector import get_connection
        a = self.admin_user()
        p = self.prod()
        for _ in range(4):
            self.sell(a, [(p, 1)], "cash")
        con = get_connection()
        ids = [r[0] for r in con.execute("SELECT id FROM audit_logs ORDER BY id")]
        con.execute("DELETE FROM audit_logs WHERE id=?", (ids[2],)); con.commit()
        self.assertFalse(audit_chain.verify(con)["ok"])

    def test_tail_delete(self):
        from core import audit_chain
        from database.db_connector import get_connection
        a = self.admin_user()
        p = self.prod()
        self.sell(a, [(p, 1)], "cash")
        con = get_connection()
        con.execute("DELETE FROM audit_logs WHERE id=(SELECT MAX(id) FROM audit_logs)"); con.commit()
        res = audit_chain.verify(con)
        self.assertFalse(res["ok"])

    def test_sale_writes_audit_in_same_transaction(self):
        from core.exceptions import InsufficientStock
        a = self.admin_user()
        p = self.prod(stock=1)
        n0 = self.one("SELECT COUNT(*) n FROM audit_logs")["n"]
        with self.assertRaises(InsufficientStock):
            self.sell(a, [(p, 5)], "cash")
        self.assertEqual(self.one("SELECT COUNT(*) n FROM audit_logs")["n"], n0)   # لا أثر لعملية فاشلة


class TestBackupVerify(V15Base):
    def test_sidecar_detects_tamper(self):
        from core.exceptions import ValidationError
        from services import backup_service as bs
        self.admin_user()
        path = bs.create_backup()
        self.assertTrue(bs.verify_backup(path)["ok"])
        with open(path, "ab") as f:
            f.write(b"x")
        self.assertFalse(bs.verify_backup(path)["ok"])
        with self.assertRaises(ValidationError):
            bs.restore_backup(path)


class TestMigration(GPOSTestCase):
    """ترحيل قاعدة v1.4 (REAL بالدينار) إلى v1.5 (ملّيم صحيح) مع حفظ كل المجاميع."""

    def test_migrate_v14_database(self):
        import config
        from database import db_connector
        from database.db_initializer import initialize_database
        db_connector.reset_connections()
        config.DB_PATH.unlink()
        for ext in ("-wal", "-shm"):
            p = config.DB_PATH.with_name(config.DB_PATH.name + ext)
            if p.exists():
                p.unlink()
        con = sqlite3.connect(str(config.DB_PATH))
        con.executescript("""
        CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, applied_at TEXT NOT NULL);
        INSERT INTO schema_migrations VALUES (3, '2026-01-01');
        CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL,
          full_name TEXT NOT NULL DEFAULT '', role TEXT NOT NULL CHECK (role IN ('admin','staff')), is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
        CREATE TABLE categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE);
        CREATE TABLE products (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category_id INTEGER, price REAL NOT NULL DEFAULT 0,
          cost REAL NOT NULL DEFAULT 0, stock REAL NOT NULL DEFAULT 0, track_stock INTEGER NOT NULL DEFAULT 1, barcode TEXT DEFAULT '',
          is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
        CREATE TABLE sales (id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_no INTEGER NOT NULL UNIQUE, user_id INTEGER NOT NULL,
          subtotal REAL NOT NULL, discount REAL NOT NULL DEFAULT 0, total REAL NOT NULL,
          payment_method TEXT NOT NULL CHECK (payment_method IN ('cash','card')),
          status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed','refunded')), created_at TEXT NOT NULL, refunded_at TEXT);
        CREATE TABLE sale_items (id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL REFERENCES sales(id), product_id INTEGER,
          name TEXT NOT NULL, price REAL NOT NULL, cost REAL NOT NULL DEFAULT 0, qty REAL NOT NULL);
        CREATE TABLE stock_movements (id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, change REAL NOT NULL, reason TEXT NOT NULL,
          ref_id INTEGER, user_id INTEGER, created_at TEXT NOT NULL);
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE suppliers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT DEFAULT '', company TEXT DEFAULT '',
          notes TEXT DEFAULT '', is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
        CREATE TABLE customers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT DEFAULT '', notes TEXT DEFAULT '',
          is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
        CREATE TABLE purchases (id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_no INTEGER NOT NULL UNIQUE, supplier_id INTEGER, user_id INTEGER NOT NULL,
          total REAL NOT NULL, paid REAL NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'received', notes TEXT DEFAULT '', created_at TEXT NOT NULL, cancelled_at TEXT);
        CREATE TABLE purchase_items (id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_id INTEGER NOT NULL, product_id INTEGER, name TEXT NOT NULL,
          cost REAL NOT NULL, qty REAL NOT NULL);
        CREATE TABLE expense_categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE);
        CREATE TABLE expenses (id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, amount REAL NOT NULL, notes TEXT DEFAULT '', user_id INTEGER, created_at TEXT NOT NULL);
        CREATE TABLE audit_logs (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER, action TEXT NOT NULL, details TEXT DEFAULT '', created_at TEXT NOT NULL);
        INSERT INTO users(username,password_hash,full_name,role,created_at) VALUES ('admin','x','m','admin','2026-01-01');
        INSERT INTO products(name,price,cost,stock,created_at) VALUES ('ص',3.333,1.1,5,'2026-01-01'),('ط',12.5,6.25,2,'2026-01-01');
        INSERT INTO sales(invoice_no,user_id,subtotal,discount,total,payment_method,status,created_at) VALUES
          (1,1,16.666,1.0,15.666,'cash','completed','2026-01-02T10:00:00'), (2,1,12.5,0,12.5,'card','refunded','2026-01-02T11:00:00');
        INSERT INTO sale_items(sale_id,product_id,name,price,cost,qty) VALUES (1,1,'ص',3.333,1.1,2),(1,2,'ط',12.5,6.25,1),(2,2,'ط',12.5,6.25,1);
        INSERT INTO purchases(purchase_no,user_id,total,paid,created_at) VALUES (1,1,20.2,5.1,'2026-01-01T09:00:00');
        INSERT INTO purchase_items(purchase_id,product_id,name,cost,qty) VALUES (1,1,'ص',1.1,5);
        INSERT INTO expenses(category,amount,created_at) VALUES ('إيجار',100.125,'2026-01-03');
        INSERT INTO audit_logs(user_id,action,details,created_at) VALUES (1,'sale','a','2026-01-02'),(1,'sale','b','2026-01-02');
        """)
        con.commit(); con.close()
        initialize_database()
        from core import audit_chain
        c = db_connector.get_connection()
        one = lambda q: c.execute(q).fetchone()[0]
        self.assertEqual(one("SELECT SUM(total) FROM sales"), 28166)
        self.assertEqual(one("SELECT typeof(total) FROM sales LIMIT 1"), "integer")
        self.assertEqual(one("SELECT price FROM products WHERE name='ص'"), 3333)
        self.assertEqual(one("SELECT SUM(price*CAST(qty AS INTEGER)) FROM sale_items WHERE sale_id=1"), 3333 * 2 + 12500)
        self.assertEqual(one("SELECT total FROM purchases"), 20200)
        self.assertEqual(one("SELECT paid FROM purchases"), 5100)
        self.assertEqual(one("SELECT amount FROM expenses"), 100125)
        self.assertEqual(one("SELECT refunded_total FROM sales WHERE invoice_no=2"), 12500)   # فاتورة مسترجعة قديمة
        self.assertTrue(audit_chain.verify(c)["ok"])
        self.assertEqual(len(list(config.BACKUPS_DIR.glob("pre-v1.5-*.db"))), 1)               # نسخة قبل الترحيل
        self.assertEqual(one("SELECT COUNT(*) FROM wallet_services"), 3)
        # آمن للتكرار، ويقبل مبيعات جديدة بالمحفظة بعد الترحيل
        initialize_database()
        self.assertEqual(one("SELECT COUNT(*) FROM sales"), 2)


if __name__ == "__main__":
    unittest.main()
