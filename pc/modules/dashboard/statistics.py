# -*- coding: utf-8 -*-
"""إحصائيات لوحة التحكم الرئيسية."""
from typing import Dict

from database.db_connector import get_connection
from database.db_initializer import get_setting
from modules.reports.sales_reports import summary


def dashboard_stats() -> Dict:
    today = summary("today")
    threshold = float(get_setting("low_stock_threshold", "5") or 5)
    low = get_connection().execute(
        "SELECT COUNT(*) AS n FROM products"
        " WHERE is_active = 1 AND track_stock = 1 AND stock <= ?",
        (threshold,),
    ).fetchone()["n"]
    products = get_connection().execute(
        "SELECT COUNT(*) AS n FROM products WHERE is_active = 1"
    ).fetchone()["n"]
    return {
        "today_revenue": today["revenue"],
        "today_profit": today["profit"],
        "today_invoices": today["invoices"],
        "low_stock_count": int(low),
        "products_count": int(products),
    }
