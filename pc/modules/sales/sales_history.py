# -*- coding: utf-8 -*-
"""سجل المبيعات: استعلامات الفواتير."""
from datetime import date, datetime, timedelta
from typing import List, Dict, Optional


def today_start() -> str:
    return date.today().isoformat() + "T00:00:00"


def period_start(period: str) -> str:
    """today / 7d / 30d / all → بداية الفترة كنص ISO."""
    today = date.today()
    if period == "today":
        start = today
    elif period == "7d":
        start = today - timedelta(days=6)
    elif period == "30d":
        start = today - timedelta(days=29)
    else:
        return "0000-01-01"
    return start.isoformat() + "T00:00:00"


def list_sales(con, since: Optional[str] = None, include_refunded: bool = True,
               limit: int = 200) -> List[Dict]:
    sql = ("SELECT s.*, u.username AS cashier FROM sales s"
           " LEFT JOIN users u ON u.id = s.user_id")
    cond, args = [], []
    if since:
        cond.append("s.created_at >= ?")
        args.append(since)
    if not include_refunded:
        cond.append("s.status = 'completed'")
    if cond:
        sql += " WHERE " + " AND ".join(cond)
    sql += " ORDER BY s.id DESC LIMIT ?"
    args.append(limit)
    return [dict(r) for r in con.execute(sql, args).fetchall()]
