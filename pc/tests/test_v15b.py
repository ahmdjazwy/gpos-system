# -*- coding: utf-8 -*-
"""اختبارات v1.5 المرحلة الثانية: ميزان، عروض، قوائم أسعار، ولاء وبطاقات، جلسات، أوامر شراء، صلاحية."""
import unittest

from gpos_test_case import D, GPOSTestCase
from test_v15 import V15Base


class TestScale(unittest.TestCase):
    def test_parse_weight_barcode(self):
        from core.scale import ean13_check_digit, parse_scale_barcode
        body = "21" + "00123" + "01250"  # صنف 123، وزن 1250 جرام
        code = body + ean13_check_digit(body)
        item, kg = parse_scale_barcode(code, prefix="21")
        self.assertEqual(item, "00123")
        self.assertAlmostEqual(kg, 1.25)

    def test_rejects_bad_check_and_prefix(self):
        from core.scale import parse_scale_barcode
        self.assertIsNone(parse_scale_barcode("2100123012509", prefix="21"))  # check غلط
        self.assertIsNone(parse_scale_barcode("3000123012500", prefix="21"))  # بادئة ثانية
        self.assertIsNone(parse_scale_barcode("12345", prefix="21"))


class TestPricing(V15Base):
    def test_tier_price_applies_to_customer(self):
        from modules.customers.customers import add_customer
        from modules.sales import pricing
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        admin = self.admin_user()
        p = self.prod(price=10)
        pricing.set_tier_price(admin, p["id"], "جملة", D(8))
        cid = add_customer(admin, "زبون جملة", "+218 912345678")
        self.one("UPDATE customers SET price_tier = 'جملة' WHERE id = ?", cid)
        from database.db_connector import get_connection
        get_connection().commit()
        c = Cart(); c.add(p, 2)
        sid, _ = process_sale(admin, c, 0, "cash", customer_id=cid)
        row = self.one("SELECT price FROM sale_items WHERE sale_id = ?", sid)
        self.assertEqual(row["price"], D(8))

    def test_auto_promo_percent(self):
        from modules.sales import pricing
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        admin = self.admin_user()
        p = self.prod(price=10)
        pricing.add_promotion(admin, "خذ 3 بخصم 10%", product_id=p["id"],
                              min_qty=3, percent_off=10)
        c = Cart(); c.add(p, 3)
        sid, _ = process_sale(admin, c, 0, "cash")
        row = self.one("SELECT price, promo_id FROM sale_items WHERE sale_id = ?", sid)
        self.assertEqual(row["price"], D(10) - D(10) // 10)
        self.assertEqual(row["promo_id"], 1)
        # أقل من الكمية الدنيا: بدون عرض
        c2 = Cart(); c2.add(p, 2)
        sid2, _ = process_sale(admin, c2, 0, "cash")
        row2 = self.one("SELECT price, promo_id FROM sale_items WHERE sale_id = ?", sid2)
        self.assertEqual(row2["price"], D(10))
        self.assertEqual(row2["promo_id"], 0)


class TestLoyaltyAndGift(V15Base):
    def test_earn_and_redeem(self):
        from modules.customers import loyalty
        from modules.customers.customers import add_customer
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        admin = self.admin_user()
        p = self.prod(price=100)
        cid = add_customer(admin, "وفي", "+218 923456789")
        c = Cart(); c.add(p, 1)
        process_sale(admin, c, 0, "cash", customer_id=cid)  # يكسب 100 نقطة (1 لكل دينار)
        self.assertAlmostEqual(loyalty.balance(cid), 100.0)
        c2 = Cart(); c2.add(p, 1)
        sid, _ = process_sale(admin, c2, 0, "cash", customer_id=cid, points_to_redeem=50)
        row = self.one("SELECT total, points_redeemed FROM sales WHERE id = ?", sid)
        self.assertEqual(row["total"], D(100) - 50 * loyalty.point_value_m())
        self.assertAlmostEqual(row["points_redeemed"], 50.0)
        self.assertAlmostEqual(loyalty.balance(cid), 50.0)

    def test_gift_card_payment(self):
        from modules.customers import loyalty
        admin = self.admin_user()
        p = self.prod(price=25)
        loyalty.issue_card(admin, "GIFT1", D(100))
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        c = Cart(); c.add(p, 1)
        sid, _ = process_sale(admin, c, 0, "gift", gift_card_code="GIFT1")
        self.assertEqual(self.one("SELECT payment_method FROM sales WHERE id = ?", sid)
                         ["payment_method"], "gift")
        self.assertEqual(loyalty.card("GIFT1")["balance"], D(75))
        # رصيد لا يكفي
        c2 = Cart(); c2.add(p, 4)
        with self.assertRaises(Exception):
            process_sale(admin, c2, 0, "gift", gift_card_code="GIFT1")


class TestSessions(V15Base):
    def test_open_close_cycle(self):
        from modules.sales import sessions
        staff = self.staff_user()
        p = self.prod(price=10)
        sid = sessions.open_session(staff, D(50))
        self.sell(staff, [(p, 2)])  # كاش 20 د.ل
        self.sell(staff, [(p, 1)], method="card")
        res = sessions.close_session(staff, D(71))
        self.assertEqual(res["expected"], D(70))
        self.assertEqual(res["difference"], D(1))
        self.assertIsNone(sessions.current_session(staff["id"]))

    def test_required_session_blocks_sale(self):
        from modules.sales import sessions
        from modules.sales.cart import Cart
        from modules.sales.checkout import process_sale
        admin = self.admin_user()
        from database.db_initializer import set_setting
        set_setting("sessions_required", "1")
        p = self.prod()
        c = Cart(); c.add(p, 1)
        with self.assertRaises(Exception):
            process_sale(admin, c, 0, "cash")
        sessions.open_session(admin, 0)
        process_sale(admin, c, 0, "cash")  # توّا يمشي


class TestPurchaseOrders(V15Base):
    def test_create_partial_receive_complete(self):
        from modules.inventory.product_manager import get_product
        from modules.purchases import purchase_orders as po
        admin = self.admin_user()
        p = self.prod(stock=0)
        pid, pno = po.create_po(admin, None, [{"product_id": p["id"], "qty": 10, "cost": D(3)}])
        self.assertEqual(po.get_po(pid)["status"], "open")
        po.receive(admin, pid, [{"item_id": po.get_po(pid)["items"][0]["id"], "qty": 4}],
                   paid=D(12))
        self.assertEqual(po.get_po(pid)["status"], "partial")
        self.assertEqual(get_product(p["id"])["stock"], 4)
        po.receive(admin, pid, [{"item_id": po.get_po(pid)["items"][0]["id"], "qty": 6}])
        self.assertEqual(po.get_po(pid)["status"], "received")
        self.assertEqual(get_product(p["id"])["stock"], 10)

    def test_over_receive_blocked(self):
        from modules.purchases import purchase_orders as po
        admin = self.admin_user()
        p = self.prod(stock=0)
        pid, _ = po.create_po(admin, None, [{"product_id": p["id"], "qty": 5, "cost": D(1)}])
        with self.assertRaises(Exception):
            po.receive(admin, pid, [{"item_id": po.get_po(pid)["items"][0]["id"], "qty": 6}])


class TestBatches(V15Base):
    def test_fefo_order_and_expiry_report(self):
        from datetime import date, timedelta
        from modules.inventory import batches
        from database.db_connector import transaction
        admin = self.admin_user()
        p = self.prod(stock=0)
        soon = (date.today() + timedelta(days=5)).isoformat()
        later = (date.today() + timedelta(days=60)).isoformat()
        with transaction() as tx:
            batches.add_batch_tx(tx, p["id"], 5, expiry_date=later)
            batches.add_batch_tx(tx, p["id"], 3, expiry_date=soon)
            taken = batches.deduct_fefo_tx(tx, p["id"], 2)
        # الأقرب انتهاءً أولاً: الكل من التشغيلة القريبة
        self.assertEqual(len(taken), 1)
        self.assertEqual(taken[0][1], 2)
        exp = batches.expiring_soon(days=30)
        self.assertEqual(len(exp), 1)
        self.assertAlmostEqual(exp[0]["qty"], 1)


class TestMigrationV5(GPOSTestCase):
    def test_v4_db_upgrades_to_v5(self):
        """قاعدة بإصدار 4 تترقى: عمود session_id يضاف وطرق الدفع تتسع لـ gift."""
        from database.db_connector import get_connection
        con = get_connection()
        cols = {r["name"] for r in con.execute("PRAGMA table_info(sales)").fetchall()}
        for c in ("session_id", "fulfillment", "delivery_fee", "gift_card_code", "points_redeemed"):
            self.assertIn(c, cols)
        for t in ("price_list_items", "promotions", "gift_cards", "cash_sessions",
                  "purchase_orders", "purchase_order_items", "batches"):
            con.execute(f"SELECT 1 FROM {t} LIMIT 1").fetchone()


if __name__ == "__main__":
    unittest.main()
