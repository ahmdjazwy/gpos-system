# -*- coding: utf-8 -*-
"""الاتصال بقاعدة بيانات SQLite وإدارة المعاملات."""
import sqlite3
import threading
from contextlib import contextmanager

import config

_local = threading.local()


def get_connection() -> sqlite3.Connection:
    """اتصال واحد لكل خيط (thread). الصفوف ترجع كـ Row."""
    con = getattr(_local, "con", None)
    if con is None:
        config.ensure_dirs()
        con = sqlite3.connect(str(config.DB_PATH), detect_types=0)
        con.row_factory = sqlite3.Row
        con.execute("PRAGMA foreign_keys = ON")
        con.execute("PRAGMA journal_mode = WAL")
        _local.con = con
    return con


def reset_connections() -> None:
    """إغلاق الاتصالات (مفيد للاختبارات وتغيير مسار القاعدة)."""
    con = getattr(_local, "con", None)
    if con is not None:
        try:
            con.close()
        except sqlite3.Error:
            pass
        _local.con = None


@contextmanager
def transaction():
    """معاملة واحدة: تُنفَّذ كلها أو تُلغى كلها.

    البيع وخصم المخزون يجب أن يمرا من هنا معاً.
    """
    con = get_connection()
    con.execute("BEGIN IMMEDIATE")
    try:
        yield con
        con.commit()
    except Exception:
        con.rollback()
        raise
