# -*- coding: utf-8 -*-
"""محاكاة يوم محاسبي كامل لمحل حقيقي + اختبارات إصلاحات نقد ChatGPT الإحدى عشرة.

يغطي: شراء آجل، مبيعات كاش/بطاقة/محفظة، بيع آجل، مرتجع جزئي، خصم+ضريبة،
تسديد دين، إغلاق وردية مع مرتجعات، فحص الأرباح — مع مطابقة الأرقام قرشاً بقرش.
"""
from gpos_test_case import D, GPOSTestCase


class ShopFlowTests(GPOSTestCase):
    def setUp(self):
        super().setUp()
        self.admin = self.admin_user()
        from modules.inventory import product_manager
        self.pa = product_manager.create_product("صنف أ", D(10), cost=D(4), stock=100)
        self.pb = product_manager.create_product("صنف ب", D(5.5), cost=D(2), stock=100)
        from modules.customers import customers
        self.cust = customers.add_customer(self.admin, "زبون آجل")

    def _product(self, pid, price, cost):
        name = {self.pa: "صنف أ", self.pb: "صنف ب"}.get(pid, "x")
        return {"id": pid, "name": name, "price": price, "cost": cost}

    def _sell(self, items, method="cash", **kw):
        from modules.sales.cart import Cart
        from modules.sales import checkout
        cart = Cart()
        for pid, qty, price, cost in items:
            cart.add(self._product(pid, price, cost), qty)
        return checkout.process_sale(self.admin, cart, payment_method=method,
                                     customer_id=kw.get("customer_id"),
                                     discount=kw.get("discount", 0),
                                     wallet_service=kw.get("wallet_service", ""),
                                     fulfillment=kw.get("fulfillment", "none"),
                                     delivery_fee=kw.get("delivery_fee", 0),
                                     gift_card_code=kw.get("gift_card_code", ""),
                                     points_to_redeem=kw.get("points_to_redeem", 0),
                                     cash_in=kw.get("cash_in"))

    def test_full_shop_day(self):
        from modules.purchases import purchases, suppliers as suppliers_mod
        from modules.sales import sessions, checkout
        from modules.customers import debts, loyalty
        from modules.reports import sales_reports
        from core import audit_chain
        from database.db_connector import get_connection

        # 1) شراء آجل من مورد: 20×أ (4.000) + 10×ب (2.000) = 100.000
        sup = suppliers_mod.add_supplier(self.admin, "مورد الجملة")
        pid, pno = purchases.create_purchase(
            self.admin, [{"product_id": self.pa, "qty": 20, "cost": D(4)},
                         {"product_id": self.pb, "qty": 10, "cost": D(2)}],
            supplier_id=sup, paid=0)
        con = get_connection()
        self.assertEqual(con.execute("SELECT stock FROM products WHERE id=?", (self.pa,)).fetchone()["stock"], 120)
        self.assertEqual(con.execute("SELECT total, paid FROM purchases WHERE id=?", (pid,)).fetchone()["total"], D(100))

        # 2) فتح وردية بعُهدة 50.000
        sessions.open_session(self.admin, D(50))

        # 3) بيع كاش: 2×أ = 20.000، استلم 25.000 → الباقي 5.000
        sid_cash, _ = self._sell([(self.pa, 2, D(10), D(4))], cash_in=D(25))
        row = con.execute("SELECT cash_in, change_amt, total FROM sales WHERE id=?", (sid_cash,)).fetchone()
        self.assertEqual((row["cash_in"], row["change_amt"], row["total"]), (D(25), D(5), D(20)))

        # 4) بيع بطاقة: 1×ب = 5.500
        self._sell([(self.pb, 1, D(5.5), D(2))], method="card")
        # 5) بيع محفظة: 1×أ = 10.000
        self._sell([(self.pa, 1, D(10), D(4))], method="wallet", wallet_service="صداد")

        # 6) بيع آجل مع خصم: 2×ب (11.000) خصم 1.000 = 10.000
        sid_credit, _ = self._sell([(self.pb, 2, D(5.5), D(2))], method="credit",
                                   customer_id=self.cust, discount=D(1))
        self.assertEqual(debts.customer_debt(self.cust), D(10))
        # نقاط الولاء المكتسبة: 10.000 ملّيم = 10 نقاط (المعدل الافتراضي 1/دينار)
        bal = loyalty.balance(self.cust)
        self.assertAlmostEqual(bal, 10.0, places=2)
        earned = con.execute("SELECT points_earned FROM sales WHERE id=?", (sid_credit,)).fetchone()["points_earned"]
        self.assertAlmostEqual(earned, 10.0, places=2)

        # 7) مرتجع جزئي: 1×ب من فاتورة الآجل (حصته من الإجمالي بعد الخصم = 5.000)
        line = checkout.refundable_lines(sid_credit)[0]
        checkout.refund_partial(self.admin, sid_credit,
                                [{"sale_item_id": line["id"], "qty": 1, "restock": True}])
        self.assertEqual(debts.customer_debt(self.cust), D(5))
        # عكس النقاط المكتسبة بنسبة المسترجع (النصف): 10 - 5 = 5
        self.assertAlmostEqual(loyalty.balance(self.cust), 5.0, places=2)

        # 8) تسديد دين 3.000 كاش؛ وتسديد أكبر من الدين يرفض
        debts.record_payment(self.admin, self.cust, D(3), "cash")
        self.assertEqual(debts.customer_debt(self.cust), D(2))
        from core.exceptions import ValidationError
        with self.assertRaises(ValidationError):
            debts.record_payment(self.admin, self.cust, D(6), "cash")

        # 9) بطاقة هدية 20.000، بيع 1×أ بها، ثم استرجاع كامل → الرصيد يرجع كاملاً
        loyalty.issue_card(self.admin, "G1", D(20))
        sid_gift, _ = self._sell([(self.pa, 1, D(10), D(4))], method="gift", gift_card_code="G1")
        g = con.execute("SELECT balance FROM gift_cards WHERE code='G1'").fetchone()
        self.assertEqual(g["balance"], D(10))
        checkout.refund_sale(self.admin, sid_gift)
        g = con.execute("SELECT balance FROM gift_cards WHERE code='G1'").fetchone()
        self.assertEqual(g["balance"], D(20))

        # 10) إغلاق الوردية: المتوقع = 50.000 + 20.000 كاش + 3.000 تحصيل دين = 73.000
        res = sessions.close_session(self.admin, D(73))
        self.assertEqual(res["expected"], D(73))
        self.assertEqual(res["difference"], 0)

        # 11) الأرباح: إيراد 40.500، تكلفة 16.000، ربح 24.500
        rep = sales_reports.summary("today")
        self.assertEqual(rep["revenue"], D(40.5))
        self.assertEqual(rep["cost"], D(16))
        self.assertEqual(rep["profit"], D(24.5))

        # 12) ربحية الصنف: خصم الفاتورة موزع على أسطرها (ب: 5500 + 10000 - 5000 = 10500)
        items = {i["name"]: i for i in sales_reports.per_item("today")}
        self.assertEqual(items["صنف ب"]["revenue"], D(10.5))
        self.assertEqual(items["صنف ب"]["profit"], D(6.5))

        # 13) سلسلة التدقيق سليمة بعد كل هذا
        v = audit_chain.verify(con)
        self.assertTrue(v["ok"], v["issues"])
        self.assertGreater(v["rows"], 10)
        # وحذف الرأس المحفوظ يُكتشف
        con.execute("DELETE FROM settings WHERE key='audit_head'")
        con.commit()
        v2 = audit_chain.verify(con)
        self.assertFalse(v2["ok"])
        self.assertTrue(any("audit_head" in i for i in v2["issues"]))

    def test_tax_discount_refund_math(self):
        """خصم + ضريبة 10%: المرتجع يوزعهما بنفس النسبة ويطابق الإجمالي عند الاسترجاع الكامل."""
        from database.db_initializer import set_setting
        from modules.sales import checkout
        set_setting("tax_enabled", "1")
        set_setting("tax_rate", "10")
        # 2×أ (20.000) خصم 2.000 = 18.000 + ضريبة 1.800 = 19.800
        sid, _ = self._sell([(self.pa, 2, D(10), D(4))], discount=D(2))
        con = __import__("database.db_connector", fromlist=["get_connection"]).get_connection()
        row = con.execute("SELECT subtotal, discount, tax, total FROM sales WHERE id=?", (sid,)).fetchone()
        self.assertEqual((row["subtotal"], row["discount"], row["tax"], row["total"]),
                         (D(20), D(2), D(1.8), D(19.8)))
        # استرجاع نصف الكمية: المبلغ نصف الإجمالي بالضبط ومعه نصف الضريبة
        line = checkout.refundable_lines(sid)[0]
        checkout.refund_partial(self.admin, sid, [{"sale_item_id": line["id"], "qty": 1, "restock": True}])
        ref = con.execute("SELECT total, tax FROM refunds ORDER BY id DESC LIMIT 1").fetchone()
        self.assertEqual(ref["total"], D(9.9))
        self.assertEqual(ref["tax"], D(0.9))
        # استرجاع الباقي: يطابق الإجمالي بالضبط (تراكمي)
        checkout.refund_sale(self.admin, sid)
        sale = con.execute("SELECT refunded_total, status FROM sales WHERE id=?", (sid,)).fetchone()
        self.assertEqual(sale["refunded_total"], D(19.8))
        self.assertEqual(sale["status"], "refunded")

    def test_delivery_fee_not_refunded(self):
        """أجور التوصيل خارج المبلغ القابل للاسترجاع."""
        from modules.sales import checkout
        from database.db_connector import get_connection
        sid, _ = self._sell([(self.pa, 1, D(10), D(4))], fulfillment="delivery",
                            delivery_fee=D(2), cash_in=D(12))
        checkout.refund_sale(self.admin, sid)
        sale = get_connection().execute(
            "SELECT refunded_total, status, total FROM sales WHERE id=?", (sid,)).fetchone()
        self.assertEqual(sale["status"], "refunded")
        self.assertEqual(sale["total"], D(12))
        self.assertEqual(sale["refunded_total"], D(10))  # التوصيل (2.000) لا يُسترجع

    def test_redeemed_points_restored_on_refund(self):
        """النقاط المستبدلة ترجع للزبون عند الاسترجاع الكامل."""
        from modules.customers import loyalty
        from modules.sales import checkout
        from database.db_connector import get_connection
        con = get_connection()
        con.execute("UPDATE customers SET loyalty_points = 100 WHERE id=?", (self.cust,))
        con.commit()
        # استبدال 50 نقطة (قيمتها 500 ملّيم) في فاتورة 10.000
        sid, _ = self._sell([(self.pa, 1, D(10), D(4))], customer_id=self.cust,
                            points_to_redeem=50, cash_in=D(9.5))
        self.assertAlmostEqual(loyalty.balance(self.cust), 50.0, places=2)
        checkout.refund_sale(self.admin, sid)
        self.assertAlmostEqual(loyalty.balance(self.cust), 100.0, places=2)

    def test_po_receive_duplicate_products_one_transaction(self):
        """استلام أمر شراء فيه سطران لنفس الصنف يحدّث السطرين كل واحد برقم سطره."""
        from modules.purchases import purchase_orders, suppliers as suppliers_mod
        from database.db_connector import get_connection
        sup = suppliers_mod.add_supplier(self.admin, "مورد")
        po_id, po_no = purchase_orders.create_po(self.admin, sup, [
            {"product_id": self.pa, "qty": 5, "cost": D(4)},
            {"product_id": self.pa, "qty": 7, "cost": D(4)},
        ])
        po = purchase_orders.get_po(po_id)
        i1, i2 = po["items"][0]["id"], po["items"][1]["id"]
        purchase_orders.receive(self.admin, po_id, [
            {"item_id": i1, "qty": 5}, {"item_id": i2, "qty": 7}])
        rows = get_connection().execute(
            "SELECT received_qty FROM purchase_order_items WHERE po_id=? ORDER BY id",
            (po_id,)).fetchall()
        self.assertEqual([r["received_qty"] for r in rows], [5, 7])
        po2 = purchase_orders.get_po(po_id)
        self.assertEqual(po2["status"], "received")
        # فاتورة شراء واحدة فقط أنشئت وربطت بالأمر
        n = get_connection().execute(
            "SELECT COUNT(*) AS n FROM purchases WHERE po_id=?", (po_id,)).fetchone()["n"]
        self.assertEqual(n, 1)


if __name__ == "__main__":
    import unittest
    unittest.main()
