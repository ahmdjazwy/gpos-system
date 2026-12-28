# -*- coding: utf-8 -*-
"""تقارير الأرباح المالية: الربح الإجمالي ثم الصافي بعد المصروفات."""
from typing import Dict

from modules.expenses.expenses import expenses_by_category, total_expenses
from modules.reports.sales_reports import payments_summary, per_day, per_item, summary


def financial_summary(period: str = "30d") -> Dict:
    s = summary(period)
    exp = total_expenses(period)
    return {
        "revenue": s["revenue"],
        "cost": s["cost"],
        "gross_profit": s["profit"],
        "expenses": exp,
        "net_profit": s["profit"] - exp,
        "invoices": s["invoices"],
        "refunds": s["refunds"],
        "refunds_total": s["refunds_total"],
    }


__all__ = ["payments_summary", "summary", "per_item", "per_day", "financial_summary", "expenses_by_category"]
