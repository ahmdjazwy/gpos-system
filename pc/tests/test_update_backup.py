# -*- coding: utf-8 -*-
from tests.gpos_test_case import GPOSTestCase


class UpdateBackupTests(GPOSTestCase):
    def test_version_compare(self):
        from services.update_service import is_newer, parse_version
        self.assertEqual(parse_version("v1.2.3"), (1, 2, 3))
        self.assertTrue(is_newer("1.0.1", "1.0.0"))
        self.assertTrue(is_newer("1.10.0", "1.9.9"))
        self.assertFalse(is_newer("1.0", "1.0.0"))
        self.assertFalse(is_newer("0.9", "1.0.0"))

    def test_update_check_states(self):
        from services.update_service import check_for_updates
        self.assertEqual(check_for_updates("")["status"], "disabled")
        self.assertEqual(check_for_updates("http://insecure.example/x.json")["status"], "error")

    def test_auto_backup_once_per_day_and_prune(self):
        from services import backup_service as b
        first = b.auto_backup_daily()
        self.assertTrue(first)
        self.assertEqual(b.auto_backup_daily(), "")
        import time
        for i in range(4):
            b.create_backup()
            time.sleep(1.05)
        self.assertGreaterEqual(len(b.list_backups()), 4)
        before = len(b.list_backups())
        removed = b.prune_backups(keep=2)
        self.assertEqual(removed, before - 2)
        self.assertEqual(len(b.list_backups()), 2)


class ThemeTests(GPOSTestCase):
    def test_all_themes_apply(self):
        from ui.styles import colors
        for key in colors.THEME_NAMES:
            colors.apply_palette(key)
            for name in ("BG", "PANEL", "GOLD", "GOLD2", "TEXT", "DARK_TEXT"):
                v = getattr(colors, name)
                self.assertTrue(colors._hex_ok(v), (key, name, v))
        colors.apply_palette("dark")
