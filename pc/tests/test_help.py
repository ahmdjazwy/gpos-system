# -*- coding: utf-8 -*-
from tests.gpos_test_case import GPOSTestCase


class HelpTests(GPOSTestCase):
    def test_role_filtering(self):
        from modules.help import help_engine as h
        staff_ids = {e["id"] for e in h.entries_for("staff")}
        self.assertTrue(staff_ids and all(i.startswith("c_") for i in staff_ids))
        self.assertTrue({e["id"] for e in h.entries_for("admin")} > staff_ids)

    def test_cashier_cannot_get_admin_answers(self):
        from modules.help import help_engine as h
        for q in ("كيف آخذ نسخة احتياطية", "كيف أفعل الترخيص", "تسجيل مصروف ايجار", "اضافة موظف"):
            res = h.ask(q, "staff")
            self.assertTrue(all(e["id"].startswith("c_") for e in res), q)

    def test_matching(self):
        from modules.help import help_engine as h
        cases = {("كيف اعطي خصم", "staff"): "c_discount", ("اريد استرجاع فاتورة", "staff"): "c_refund",
                 ("اقفل الوردية", "staff"): "c_shift", ("كيف اسوي نسخة احتياطية", "admin"): "a_backup",
                 ("تفعيل الترخيص والبصمة", "admin"): "a_license", ("تسجيل مصروف الكهرباء", "admin"): "a_expenses",
                 ("نسيت كلمة المرور", "staff"): "c_password"}
        for (q, role), want in cases.items():
            res = h.ask(q, role)
            self.assertTrue(res and res[0]["id"] == want, (q, [e["id"] for e in res]))

    def test_no_match_returns_empty(self):
        from modules.help import help_engine as h
        self.assertEqual(h.ask("طقس الجو اليوم؟؟", "admin"), [])

    def test_ai_off_by_default_and_private(self):
        from modules.help import ai_settings as ai
        self.assertFalse(ai.is_enabled())
        self.assertEqual(ai.active_backend_name("admin"), "offline")
        ai.save(self.admin_user(), True, "sk-test", share_data=False)
        self.assertTrue(ai.is_enabled())
        self.assertFalse(ai.share_data_allowed())
        self.assertEqual(ai.active_backend_name("staff"), "offline")
        self.assertNotIn("data_sharing", ai.build_context("admin", "q"))
        ai.save(self.admin_user(), True, None, share_data=True)
        self.assertTrue(ai.share_data_allowed())
        ai.save(self.admin_user(), False)
        self.assertFalse(ai.is_enabled() or ai.share_data_allowed())

    def test_ai_settings_admin_only(self):
        from modules.help import ai_settings as ai
        from core.exceptions import PermissionDenied
        staff = self.staff_user()
        with self.assertRaises(PermissionDenied):
            ai.save(staff, True, "k")

    def test_pluggable_backend_fallback(self):
        from modules.help import help_engine as h, ai_settings as ai
        class Boom(h.AssistantBackend):
            name = "boom"
            def answer(self, q, role, limit=3):
                raise RuntimeError("down")
        h.register_backend(Boom())
        from database.db_initializer import set_setting
        ai.save(self.admin_user(), True, "k")
        set_setting("ai_backend", "boom")
        res = h.ask("كيف اعطي خصم", "admin")
        self.assertTrue(res)
