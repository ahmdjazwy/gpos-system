# -*- coding: utf-8 -*-
"""تصدير التقارير إلى Excel (OpenPyXL) مع واجهة عربية من اليمين لليسار."""
from datetime import datetime
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import config


def _out_dir() -> Path:
    d = config.STORAGE_DIR / "exports"
    d.mkdir(parents=True, exist_ok=True)
    return d


def export_excel(filename_prefix: str, sheets: Dict[str, Tuple[Sequence[str], List[Sequence]]],
                 out_dir: Path = None) -> str:
    """sheets: {اسم الورقة: (العناوين, الصفوف)} → مسار الملف."""
    from openpyxl import Workbook
    from openpyxl.styles import Alignment, Font, PatternFill

    wb = Workbook()
    wb.remove(wb.active)
    head_fill = PatternFill("solid", fgColor="C9A24B")
    for name, (headers, rows) in sheets.items():
        ws = wb.create_sheet(title=str(name)[:31])
        ws.sheet_view.rightToLeft = True
        ws.append(list(headers))
        for c in ws[1]:
            c.font = Font(bold=True, color="12100D")
            c.fill = head_fill
            c.alignment = Alignment(horizontal="center")
        for row in rows:
            ws.append(list(row))
        for col in ws.columns:
            width = max(len(str(c.value)) if c.value is not None else 0 for c in col)
            ws.column_dimensions[col[0].column_letter].width = min(40, width + 4)
    path = (out_dir or _out_dir()) / (
        f"{filename_prefix}-{datetime.now().strftime('%Y%m%d-%H%M%S')}.xlsx")
    wb.save(path)
    return str(path)


def build_report_sheets(period: str) -> Dict[str, Tuple[Sequence[str], List[Sequence]]]:
    from core.money import to_dinar_str
    from modules.expenses.expenses import list_expenses
    from modules.reports import sales_reports
    from modules.reports.profit_reports import financial_summary
    from modules.reports.inventory_reports import stock_value

    f = financial_summary(period)
    val = stock_value()
    summary_rows = [
        ["المبيعات", to_dinar_str(f["revenue"])],
        ["التكلفة", to_dinar_str(f["cost"])],
        ["الربح الإجمالي", to_dinar_str(f["gross_profit"])],
        ["المصروفات", to_dinar_str(f["expenses"])],
        ["صافي الربح", to_dinar_str(f["net_profit"])],
        ["عدد الفواتير", f["invoices"]],
        ["المرتجعات", f["refunds"]],
        ["قيمة المخزون بالتكلفة", to_dinar_str(val["at_cost"])],
    ]
    return {
        "الملخص": (["البند", "القيمة"], summary_rows),
        "الأرباح حسب الصنف": (
            ["الصنف", "الكمية", "المبيعات", "التكلفة", "الربح"],
            [[r["name"], r["qty"], to_dinar_str(r["revenue"]), to_dinar_str(r["cost"]),
              to_dinar_str(r["profit"])] for r in sales_reports.per_item(period)]),
        "المبيعات اليومية": (
            ["اليوم", "الفواتير", "المبيعات", "الربح"],
            [[r["day"], r["invoices"], to_dinar_str(r["revenue"]), to_dinar_str(r["profit"])]
             for r in sales_reports.per_day(period)]),
        "المصروفات": (
            ["التاريخ", "التصنيف", "المبلغ", "ملاحظات"],
            [[r["created_at"], r["category"], to_dinar_str(r["amount"]), r["notes"]]
             for r in list_expenses(period)]),
    }
