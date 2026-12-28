# -*- coding: utf-8 -*-
import tempfile
from pathlib import Path

from tests.gpos_test_case import GPOSTestCase, D
from core.exceptions import PermissionDenied, ValidationError


class ExpensesExportTests(GPOSTestCase):
    def test_expense_admin_only_and_net_profit(self):
        from modules.expenses import expenses as ex
        from modules.reports.profit_reports import financial_summary
        staff = self.staff_user()
        with self.assertRaises(PermissionDenied):
            ex.add_expense(staff, "إيجار", D(10))
        with self.assertRaises(ValidationError):
            ex.add_expense(self.admin_user(), "إيجار", 0)
        ex.add_expense(self.admin_user(), "إيجار", D(25.5), "شهر")
        self.assertEqual(ex.total_expenses("all"), D(25.5))
        f = financial_summary("all")
        self.assertEqual(f["net_profit"], f["gross_profit"] - D(25.5))
        eid = ex.list_expenses("all")[0]["id"]
        with self.assertRaises(PermissionDenied):
            ex.delete_expense(staff, eid)
        ex.delete_expense(self.admin_user(), eid)
        self.assertEqual(ex.total_expenses("all"), 0)

    def test_excel_and_pdf(self):
        from modules.expenses import expenses as ex
        from services.export_service import build_report_sheets, export_excel
        from services.pdf_service import report_pdf
        import services.pdf_service as pdfs
        ex.add_expense(self.admin_user(), "كهرباء", D(5))
        with tempfile.TemporaryDirectory() as d:
            x = export_excel("t", build_report_sheets("all"), Path(d))
            self.assertTrue(Path(x).stat().st_size > 1000)
            from openpyxl import load_workbook
            self.assertIn("المصروفات", load_workbook(x).sheetnames)
        p = report_pdf("الكل", "all")
        self.assertEqual(Path(p).read_bytes()[:4], b"%PDF")
