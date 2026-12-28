# -*- coding: utf-8 -*-
import unittest

from gpos_test_case import GPOSTestCase


class TestPasswords(GPOSTestCase):
    def test_hash_and_verify(self):
        from modules.authentication.password_manager import hash_password, verify_password

        stored = hash_password("كلمة سر 123")
        self.assertTrue(verify_password("كلمة سر 123", stored))
        self.assertFalse(verify_password("غلط", stored))
        self.assertFalse(verify_password("x", "not-a-hash"))

    def test_hashes_are_salted(self):
        from modules.authentication.password_manager import hash_password

        self.assertNotEqual(hash_password("same"), hash_password("same"))


class TestLogin(GPOSTestCase):
    def test_admin_login_ok(self):
        from modules.authentication.logout import authenticate

        user = authenticate("admin", "admin123")
        self.assertIsNotNone(user)
        self.assertEqual(user["role"], "admin")

    def test_wrong_password_rejected(self):
        from modules.authentication.logout import authenticate

        self.assertIsNone(authenticate("admin", "wrong"))
        self.assertIsNone(authenticate("nobody", "x"))

    def test_inactive_user_rejected(self):
        from modules.authentication.logout import authenticate
        from modules.users import user_manager

        admin = self.admin_user()
        uid = user_manager.create_user(admin, "off", "secret123", "", "staff")
        user_manager.set_user_active(admin, uid, False)
        self.assertIsNone(authenticate("off", "secret123"))

    def test_cannot_deactivate_self(self):
        from core.exceptions import ValidationError
        from modules.users import user_manager

        admin = self.admin_user()
        with self.assertRaises(ValidationError):
            user_manager.set_user_active(admin, admin["id"], False)

    def test_staff_cannot_create_users(self):
        from core.exceptions import PermissionDenied
        from modules.users import user_manager

        staff = self.staff_user()
        with self.assertRaises(PermissionDenied):
            user_manager.create_user(staff, "x", "secret123", "", "staff")

    def test_change_own_password(self):
        from core.exceptions import ValidationError
        from modules.authentication.logout import authenticate
        from modules.users import user_manager

        admin = self.admin_user()
        with self.assertRaises(ValidationError):
            user_manager.change_own_password(admin["id"], "wrong-old", "newpass1")
        user_manager.change_own_password(admin["id"], "admin123", "newpass1")
        self.assertIsNone(authenticate("admin", "admin123"))
        self.assertIsNotNone(authenticate("admin", "newpass1"))


if __name__ == "__main__":
    unittest.main()


class TestForceChange(GPOSTestCase):
    def test_set_new_password(self):
        from modules.authentication.logout import authenticate
        from modules.authentication.password_manager import set_new_password
        from core.exceptions import ValidationError
        u = self.admin_user()
        with self.assertRaises(ValidationError):
            set_new_password(u["id"], "admin123", "admin")
        set_new_password(u["id"], "Str0ngPass!", "admin")
        self.assertIsNotNone(authenticate("admin", "Str0ngPass!"))
