# -*- coding: utf-8 -*-
from datetime import datetime, timedelta

from tests.gpos_test_case import GPOSTestCase
from core.exceptions import AuthError, ValidationError


class SecurityLicensingTests(GPOSTestCase):
    def _pem(self):
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
        from cryptography.hazmat.primitives import serialization as s
        k = Ed25519PrivateKey.generate()
        pem = k.private_bytes(s.Encoding.PEM, s.PrivateFormat.PKCS8, s.NoEncryption())
        pub = k.public_key().public_bytes(s.Encoding.Raw, s.PublicFormat.Raw).hex()
        return pem, pub

    def test_license_roundtrip_and_rejections(self):
        from licensing import license_manager as lm
        pem, pub = self._pem()
        lm.PUBLIC_KEY_HEX = pub
        dev = "AAAA-BBBB-CCCC-DDDD"
        key = lm.make_key(pem, dev, "عميل")
        self.assertEqual(lm.parse_and_verify(key, dev)["c"], "عميل")
        with self.assertRaises(ValueError):
            lm.parse_and_verify(key, "1111-2222-3333-4444")
        with self.assertRaises(ValueError):
            lm.parse_and_verify(key[:-3] + "AAA", dev)
        old = lm.make_key(pem, dev, "x", "2020-01-01")
        with self.assertRaises(ValueError):
            lm.parse_and_verify(old, dev)
        # مفتاح موقّع بمفتاح خاص مختلف يُرفض
        other, _ = self._pem()
        with self.assertRaises(ValueError):
            lm.parse_and_verify(lm.make_key(other, dev, "x"), dev)

    def test_activate_switches_state(self):
        from licensing import license_manager as lm
        from licensing.device_manager import machine_id
        from services.license_service import license_status
        pem, pub = self._pem()
        lm.PUBLIC_KEY_HEX = pub
        self.assertEqual(license_status()["state"], "trial")
        lm.activate(None, lm.make_key(pem, machine_id(), "زبون"))
        self.assertEqual(license_status()["state"], "licensed")

    def test_trial_expiry_and_clock_rollback(self):
        from licensing.trial_manager import trial_status, TRIAL_DAYS
        now = datetime.now()
        self.assertEqual(trial_status(now)["days_left"], TRIAL_DAYS)
        self.assertFalse(trial_status(now + timedelta(days=5))["expired"])
        self.assertTrue(trial_status(now + timedelta(days=TRIAL_DAYS + 1))["expired"])

    def test_clock_rollback_detected(self):
        from licensing.trial_manager import trial_status
        now = datetime.now()
        trial_status(now + timedelta(days=3))
        st = trial_status(now)
        self.assertTrue(st["tampered"] and st["expired"])

    def test_lockout_after_failures(self):
        from modules.authentication.logout import authenticate, MAX_FAILS
        for _ in range(MAX_FAILS):
            self.assertIsNone(authenticate("admin", "wrong-pass"))
        with self.assertRaises(AuthError):
            authenticate("admin", "admin123")

    def test_success_resets_counter(self):
        from modules.authentication.logout import authenticate, MAX_FAILS
        for _ in range(MAX_FAILS - 1):
            authenticate("admin", "bad")
        self.assertIsNotNone(authenticate("admin", "admin123"))
        for _ in range(MAX_FAILS - 1):
            authenticate("admin", "bad")
        self.assertIsNotNone(authenticate("admin", "admin123"))

    def test_password_policy(self):
        from modules.authentication.password_manager import validate_password
        for bad in ("abc", "123456", "admin123"):
            with self.assertRaises(ValidationError):
                validate_password(bad)
        with self.assertRaises(ValidationError):
            validate_password("Ahmed77", "ahmed77")
        validate_password("Str0ngPass")

    def test_audit_logs_failed_login(self):
        from modules.authentication.logout import authenticate
        from modules.audit.audit_log import list_logs
        authenticate("admin", "nope")
        self.assertTrue(any(r["action"] == "login_failed" for r in list_logs()))
