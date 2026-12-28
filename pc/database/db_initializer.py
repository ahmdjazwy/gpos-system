# -*- coding: utf-8 -*-
"""إنشاء جداول قاعدة البيانات والبيانات الافتراضية عند أول تشغيل."""
from datetime import datetime

import config
from database.db_connector import get_connection, transaction

SCHEMA_VERSION = 7

# تعريفات الجداول (v1.5): المبالغ أعداد صحيحة بالملّيم. نفس النص يستعمل للقاعدة الجديدة والترحيل.
TABLE_DDL = {
"users": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    full_name TEXT NOT NULL DEFAULT '',
    role TEXT NOT NULL CHECK (role IN ('admin','staff')),
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
)""",
"categories": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
)""",
"products": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    category_id INTEGER REFERENCES categories(id),
    price INTEGER NOT NULL DEFAULT 0,
    cost INTEGER NOT NULL DEFAULT 0,
    stock REAL NOT NULL DEFAULT 0,
    track_stock INTEGER NOT NULL DEFAULT 1,
    barcode TEXT DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    is_available INTEGER NOT NULL DEFAULT 1,
    is_favorite INTEGER NOT NULL DEFAULT 0,
    image BLOB,
    sell_by_weight INTEGER NOT NULL DEFAULT 0,
    scale_code TEXT DEFAULT '',
    track_expiry INTEGER NOT NULL DEFAULT 0
)""",
"sales": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    invoice_no INTEGER NOT NULL UNIQUE,
    user_id INTEGER NOT NULL REFERENCES users(id),
    subtotal INTEGER NOT NULL,
    discount INTEGER NOT NULL DEFAULT 0,
    total INTEGER NOT NULL,
    payment_method TEXT NOT NULL CHECK (payment_method IN ('cash','card','wallet','gift','credit')),
    status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed','partial','refunded')),
    created_at TEXT NOT NULL,
    refunded_at TEXT,
    customer_id INTEGER REFERENCES customers(id),
    tax INTEGER NOT NULL DEFAULT 0,
    tax_rate REAL NOT NULL DEFAULT 0,
    tax_included INTEGER NOT NULL DEFAULT 0,
    wallet_service TEXT NOT NULL DEFAULT '',
    refunded_total INTEGER NOT NULL DEFAULT 0,
    session_id INTEGER,
    fulfillment TEXT NOT NULL DEFAULT 'none' CHECK (fulfillment IN ('none','pickup','delivery')),
    fulfillment_status TEXT NOT NULL DEFAULT '',
    delivery_fee INTEGER NOT NULL DEFAULT 0,
    gift_card_code TEXT NOT NULL DEFAULT '',
    points_redeemed REAL NOT NULL DEFAULT 0,
    points_earned REAL NOT NULL DEFAULT 0,
    cash_in INTEGER,
    change_amt INTEGER
)""",
"sale_items": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_id INTEGER NOT NULL REFERENCES sales(id),
    product_id INTEGER REFERENCES products(id),
    name TEXT NOT NULL,
    price INTEGER NOT NULL,
    cost INTEGER NOT NULL DEFAULT 0,
    qty REAL NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    refunded_qty REAL NOT NULL DEFAULT 0,
    promo_id INTEGER NOT NULL DEFAULT 0
)""",
"stock_movements": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    product_id INTEGER NOT NULL REFERENCES products(id),
    change REAL NOT NULL,
    reason TEXT NOT NULL,
    ref_id INTEGER,
    user_id INTEGER REFERENCES users(id),
    created_at TEXT NOT NULL
)""",
"settings": """(
    key TEXT PRIMARY KEY,
    value TEXT
)""",
"suppliers": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    phone TEXT DEFAULT '',
    company TEXT DEFAULT '',
    notes TEXT DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
)""",
"customers": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    phone TEXT DEFAULT '',
    wa_user TEXT NOT NULL DEFAULT '',
    notes TEXT DEFAULT '',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    price_tier TEXT NOT NULL DEFAULT '',
    loyalty_points REAL NOT NULL DEFAULT 0
)""",
"purchases": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    purchase_no INTEGER NOT NULL UNIQUE,
    supplier_id INTEGER REFERENCES suppliers(id),
    user_id INTEGER NOT NULL REFERENCES users(id),
    total INTEGER NOT NULL,
    paid INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'received' CHECK (status IN ('received','cancelled')),
    notes TEXT DEFAULT '',
    created_at TEXT NOT NULL,
    cancelled_at TEXT,
    pay_method TEXT NOT NULL DEFAULT 'cash',
    po_id INTEGER
)""",
"purchase_items": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    purchase_id INTEGER NOT NULL REFERENCES purchases(id),
    product_id INTEGER REFERENCES products(id),
    name TEXT NOT NULL,
    cost INTEGER NOT NULL,
    qty REAL NOT NULL
)""",
"expense_categories": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
)""",
"expenses": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL,
    amount INTEGER NOT NULL,
    notes TEXT DEFAULT '',
    user_id INTEGER REFERENCES users(id),
    created_at TEXT NOT NULL
)""",
"audit_logs": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER REFERENCES users(id),
    action TEXT NOT NULL,
    details TEXT DEFAULT '',
    created_at TEXT NOT NULL,
    prev_hash TEXT NOT NULL DEFAULT '',
    hash TEXT NOT NULL DEFAULT ''
)""",
"refunds": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_id INTEGER NOT NULL REFERENCES sales(id),
    user_id INTEGER REFERENCES users(id),
    approved_by TEXT NOT NULL DEFAULT '',
    total INTEGER NOT NULL,
    tax INTEGER NOT NULL DEFAULT 0,
    payment_method TEXT NOT NULL DEFAULT 'cash',
    note TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
)""",
"refund_items": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    refund_id INTEGER NOT NULL REFERENCES refunds(id),
    sale_item_id INTEGER NOT NULL REFERENCES sale_items(id),
    product_id INTEGER REFERENCES products(id),
    qty REAL NOT NULL,
    amount INTEGER NOT NULL,
    cost INTEGER NOT NULL DEFAULT 0,
    restock INTEGER NOT NULL DEFAULT 1
)""",
"stocktakes": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','approved','cancelled')),
    note TEXT NOT NULL DEFAULT '',
    created_by INTEGER REFERENCES users(id),
    created_at TEXT NOT NULL,
    approved_by INTEGER REFERENCES users(id),
    approved_at TEXT,
    reason TEXT NOT NULL DEFAULT ''
)""",
"stocktake_items": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    stocktake_id INTEGER NOT NULL REFERENCES stocktakes(id),
    product_id INTEGER NOT NULL REFERENCES products(id),
    name TEXT NOT NULL,
    system_qty REAL NOT NULL,
    counted_qty REAL,
    cost INTEGER NOT NULL DEFAULT 0
)""",
"wallet_services": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    is_active INTEGER NOT NULL DEFAULT 1
)""",
"price_list_items": """(
    product_id INTEGER NOT NULL REFERENCES products(id),
    tier TEXT NOT NULL,
    price INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (product_id, tier)
)""",
"promotions": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    product_id INTEGER REFERENCES products(id),
    category_id INTEGER REFERENCES categories(id),
    min_qty REAL NOT NULL DEFAULT 0,
    percent_off REAL NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    starts_at TEXT NOT NULL DEFAULT '',
    ends_at TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
)""",
"gift_cards": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    balance INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
)""",
"cash_sessions": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(id),
    opened_at TEXT NOT NULL,
    opening_float INTEGER NOT NULL DEFAULT 0,
    closed_at TEXT,
    closing_counted INTEGER,
    expected INTEGER,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
    note TEXT NOT NULL DEFAULT ''
)""",
"debt_payments": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    customer_id INTEGER NOT NULL REFERENCES customers(id),
    amount INTEGER NOT NULL,
    method TEXT NOT NULL,
    wallet_service TEXT NOT NULL DEFAULT '',
    user_id INTEGER NOT NULL REFERENCES users(id),
    session_id INTEGER,
    note TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
)""",
"purchase_orders": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    po_no INTEGER NOT NULL UNIQUE,
    supplier_id INTEGER REFERENCES suppliers(id),
    user_id INTEGER NOT NULL REFERENCES users(id),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','partial','received','cancelled')),
    notes TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL,
    closed_at TEXT
)""",
"purchase_order_items": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    po_id INTEGER NOT NULL REFERENCES purchase_orders(id),
    product_id INTEGER REFERENCES products(id),
    name TEXT NOT NULL,
    qty REAL NOT NULL,
    received_qty REAL NOT NULL DEFAULT 0,
    cost INTEGER NOT NULL DEFAULT 0
)""",
"batches": """(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    product_id INTEGER NOT NULL REFERENCES products(id),
    batch_no TEXT NOT NULL DEFAULT '',
    expiry_date TEXT NOT NULL DEFAULT '',
    qty REAL NOT NULL DEFAULT 0,
    cost INTEGER NOT NULL DEFAULT 0,
    purchase_id INTEGER,
    created_at TEXT NOT NULL
)""",
"schema_migrations": """(
    version INTEGER PRIMARY KEY,
    applied_at TEXT NOT NULL
)""",

    "held_carts": """(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES users(id),
        customer_id INTEGER REFERENCES customers(id),
        label TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
    )""",
    "held_cart_items": """(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        held_id INTEGER NOT NULL REFERENCES held_carts(id) ON DELETE CASCADE,
        product_id INTEGER,
        name TEXT NOT NULL,
        price INTEGER NOT NULL DEFAULT 0,
        cost INTEGER NOT NULL DEFAULT 0,
        qty REAL NOT NULL DEFAULT 1,
        note TEXT NOT NULL DEFAULT '',
        is_open INTEGER NOT NULL DEFAULT 0
    )""",
    "attendance": """(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES users(id),
        work_date TEXT NOT NULL,
        check_in TEXT NOT NULL DEFAULT '',
        check_out TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        UNIQUE(user_id, work_date)
    )""",
}

SCHEMA = "\n".join(f"CREATE TABLE IF NOT EXISTS {n} {d};" for n, d in TABLE_DDL.items())

# أعمدة المبالغ (دينار REAL قديم -> ملّيم INTEGER)
MONEY_COLS = {
    "products": ("price", "cost"),
    "sales": ("subtotal", "discount", "total", "tax"),
    "sale_items": ("price", "cost"),
    "purchases": ("total", "paid"),
    "purchase_items": ("cost",),
    "expenses": ("amount",),
}

DEFAULT_SETTINGS = {
    "store_name": "G-POS Pro",
    "store_subtitle": "نظام نقاط البيع",
    "currency": "د.ل",
    "low_stock_threshold": str(config.DEFAULT_LOW_STOCK),
    "invoice_seq": "1",
    "receipt_footer": "شكراً لتعاملكم معنا",
    "purchase_seq": "1",
    "expense_seq": "1",
}

V14_SETTINGS = {
    "shop_address": "",
    "shop_phone": "",
    "shop_tax_no": "",
    "tax_enabled": "0",
    "tax_rate": "0",
    "tax_included": "0",
    "paper_size": "80",
    "paper_custom_mm": "80",
}

V152_SETTINGS = {
    # منع البيع عند صفر مخزون (1 = يمنع، 0 = يسمح)
    "block_zero_stock": "1",
    # أول يوم عمل (لحساب تقرير الحضور)
    "attendance_note": "",
}

DEFAULT_WALLET_SERVICES = ["موبي كاش", "يسر", "حوالة بنكية"]

DEFAULT_CATEGORIES = ["مشروبات", "عصائر", "حلويات", "أصناف أخرى"]


def now_str() -> str:
    return datetime.now().isoformat(timespec="seconds")


def _old_cols(con, table):
    return {r["name"]: (r["type"] or "").upper() for r in con.execute(f"PRAGMA table_info({table})").fetchall()}


def _needs_v4(con) -> bool:
    c = _old_cols(con, "sales")
    return bool(c) and c.get("total") == "REAL"


def _migrate_v4(con) -> None:
    """ترحيل آمن: نسخة احتياطية أولاً، ثم إعادة بناء الجداول بالملّيم الصحيح في معاملة واحدة، مع فحص المجاميع."""
    import sqlite3
    from decimal import Decimal, ROUND_HALF_UP
    from core import audit_chain
    config.ensure_dirs()
    # 1) نسخة احتياطية قبل أي تغيير
    con.commit()
    bk = config.BACKUPS_DIR / f"pre-v1.5-{datetime.now().strftime('%Y%m%d-%H%M%S')}.db"
    dst = sqlite3.connect(str(bk))
    try:
        con.backup(dst)
    finally:
        dst.close()
    # 2) أضف الأعمدة القديمة الناقصة قبل النسخ
    def add(table, col, ddl):
        if col not in _old_cols(con, table):
            con.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")
    add("sales", "customer_id", "INTEGER")
    add("products", "is_available", "INTEGER NOT NULL DEFAULT 1")
    add("products", "is_favorite", "INTEGER NOT NULL DEFAULT 0")
    add("sale_items", "note", "TEXT NOT NULL DEFAULT ''")
    add("sales", "tax", "REAL NOT NULL DEFAULT 0")
    add("sales", "tax_rate", "REAL NOT NULL DEFAULT 0")
    add("sales", "tax_included", "INTEGER NOT NULL DEFAULT 0")
    con.commit()
    con.execute("PRAGMA foreign_keys = OFF")
    con.execute("BEGIN IMMEDIATE")
    try:
        for table in ("products", "sales", "sale_items", "purchases", "purchase_items", "expenses", "audit_logs"):
            old = _old_cols(con, table)
            new_ddl = TABLE_DDL[table]
            con.execute(f"CREATE TABLE {table}__new {new_ddl}")
            new = _old_cols(con, table + "__new")
            cols = [c for c in new if c in old]
            money = MONEY_COLS.get(table, ())
            sel = ", ".join(f"CAST(ROUND({c} * 1000) AS INTEGER)" if c in money else c for c in cols)
            con.execute(f"INSERT INTO {table}__new({', '.join(cols)}) SELECT {sel} FROM {table}")
            # فحص: عدد الصفوف ومجموع كل عمود مبلغ (حساب Decimal مستقل)
            n_old = con.execute(f"SELECT COUNT(*) AS n FROM {table}").fetchone()["n"]
            n_new = con.execute(f"SELECT COUNT(*) AS n FROM {table}__new").fetchone()["n"]
            if n_old != n_new:
                raise RuntimeError(f"ترحيل {table}: عدد الصفوف لا يطابق")
            for c in money:
                exp = sum(int((Decimal(str(r[0] or 0)) * 1000).quantize(Decimal(1), rounding=ROUND_HALF_UP))
                          for r in con.execute(f"SELECT {c} FROM {table}").fetchall())
                got = con.execute(f"SELECT COALESCE(SUM({c}),0) AS t FROM {table}__new").fetchone()["t"]
                if exp != got:
                    raise RuntimeError(f"ترحيل {table}.{c}: المجموع لا يطابق ({exp} / {got})")
            con.execute(f"DROP TABLE {table}")
            con.execute(f"ALTER TABLE {table}__new RENAME TO {table}")
        # الفواتير المسترجعة سابقاً: المسترجع = كامل الإجمالي، وكميات الأسطر
        con.execute("UPDATE sales SET refunded_total = total WHERE status = 'refunded'")
        con.execute("UPDATE sale_items SET refunded_qty = qty WHERE sale_id IN (SELECT id FROM sales WHERE status='refunded')")
        audit_chain.rebuild_all(con)
        bad = con.execute("PRAGMA foreign_key_check").fetchall()
        if bad:
            raise RuntimeError("فحص المفاتيح الأجنبية فشل بعد الترحيل")
        con.execute("INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (?, ?)",
                    (SCHEMA_VERSION, now_str()))
        con.commit()
    except Exception:
        con.rollback()
        raise
    finally:
        con.execute("PRAGMA foreign_keys = ON")



def _needs_v5(con) -> bool:
    c = _old_cols(con, "sales")
    return bool(c) and "session_id" not in c


def _migrate_v5(con) -> None:
    """v1.5 المرحلة الثانية: أعمدة وتقيدات جديدة. إعادة بناء sales لتوسيع طرق الدفع (gift).
    نسخة احتياطية أولاً، نسخ الأعمدة المشتركة فقط، فحص عدد الصفوف والمجاميع."""
    import sqlite3
    config.ensure_dirs()
    con.commit()
    bk = config.BACKUPS_DIR / f"pre-v1.5b-{datetime.now().strftime('%Y%m%d-%H%M%S')}.db"
    dst = sqlite3.connect(str(bk))
    try:
        con.backup(dst)
    finally:
        dst.close()

    def add(table, col, ddl):
        if col not in _old_cols(con, table):
            con.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")

    con.execute("PRAGMA foreign_keys = OFF")
    con.execute("BEGIN IMMEDIATE")
    try:
        # إعادة بناء sales فقط (توسيع CHECK لطرق الدفع + الأعمدة الجديدة)
        old = _old_cols(con, "sales")
        con.execute(f"CREATE TABLE sales__new {TABLE_DDL['sales']}")
        new = _old_cols(con, "sales__new")
        cols = [c for c in new if c in old]
        con.execute(f"INSERT INTO sales__new({', '.join(cols)}) SELECT {', '.join(cols)} FROM sales")
        n_old = con.execute("SELECT COUNT(*) AS n FROM sales").fetchone()["n"]
        n_new = con.execute("SELECT COUNT(*) AS n FROM sales__new").fetchone()["n"]
        if n_old != n_new:
            raise RuntimeError("ترحيل v5: عدد الفواتير لا يطابق")
        for c in ("total", "subtotal", "discount", "tax", "refunded_total"):
            a = con.execute(f"SELECT COALESCE(SUM({c}),0) AS t FROM sales").fetchone()["t"]
            b = con.execute(f"SELECT COALESCE(SUM({c}),0) AS t FROM sales__new").fetchone()["t"]
            if a != b:
                raise RuntimeError(f"ترحيل v5: مجموع sales.{c} لا يطابق")
        con.execute("DROP TABLE sales")
        con.execute("ALTER TABLE sales__new RENAME TO sales")
        # أعمدة إضافية على الجداول القائمة
        add("products", "sell_by_weight", "INTEGER NOT NULL DEFAULT 0")
        add("products", "scale_code", "TEXT DEFAULT ''")
        add("products", "track_expiry", "INTEGER NOT NULL DEFAULT 0")
        add("customers", "price_tier", "TEXT NOT NULL DEFAULT ''")
        add("customers", "loyalty_points", "REAL NOT NULL DEFAULT 0")
        add("purchases", "po_id", "INTEGER")
        add("sale_items", "promo_id", "INTEGER NOT NULL DEFAULT 0")
        bad = con.execute("PRAGMA foreign_key_check").fetchall()
        if bad:
            raise RuntimeError("فحص المفاتيح الأجنبية فشل بعد ترحيل v5")
        con.execute("INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (?, ?)",
                    (SCHEMA_VERSION, now_str()))
        con.commit()
    except Exception:
        con.rollback()
        raise
    finally:
        con.execute("PRAGMA foreign_keys = ON")


def _needs_v6(con) -> bool:
    row = con.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='sales'").fetchone()
    return bool(row and row["sql"]) and "'credit'" not in row["sql"]


def _migrate_v6(con) -> None:
    """v1.5 المرحلة الثالثة: آجل — توسيع CHECK لطرق الدفع (credit) بإعادة بناء sales،
    وعمود فئات العدّ في cash_sessions، وجدول debt_payments. نسخة احتياطية أولاً."""
    import sqlite3
    config.ensure_dirs()
    con.commit()
    bk = config.BACKUPS_DIR / f"pre-v1.5c-{datetime.now().strftime('%Y%m%d-%H%M%S')}.db"
    dst = sqlite3.connect(str(bk))
    try:
        con.backup(dst)
    finally:
        dst.close()

    con.execute("PRAGMA foreign_keys = OFF")
    con.execute("BEGIN IMMEDIATE")
    try:
        old = _old_cols(con, "sales")
        con.execute(f"CREATE TABLE sales__new {TABLE_DDL['sales']}")
        new = _old_cols(con, "sales__new")
        cols = [c for c in new if c in old]
        con.execute(f"INSERT INTO sales__new({', '.join(cols)}) SELECT {', '.join(cols)} FROM sales")
        n_old = con.execute("SELECT COUNT(*) AS n FROM sales").fetchone()["n"]
        n_new = con.execute("SELECT COUNT(*) AS n FROM sales__new").fetchone()["n"]
        if n_old != n_new:
            raise RuntimeError("ترحيل v6: عدد الفواتير لا يطابق")
        for c in ("total", "subtotal", "discount", "tax", "refunded_total"):
            a = con.execute(f"SELECT COALESCE(SUM({c}),0) AS t FROM sales").fetchone()["t"]
            b = con.execute(f"SELECT COALESCE(SUM({c}),0) AS t FROM sales__new").fetchone()["t"]
            if a != b:
                raise RuntimeError(f"ترحيل v6: مجموع sales.{c} لا يطابق")
        con.execute("DROP TABLE sales")
        con.execute("ALTER TABLE sales__new RENAME TO sales")
        if "denoms" not in _old_cols(con, "cash_sessions"):
            con.execute("ALTER TABLE cash_sessions ADD COLUMN denoms TEXT NOT NULL DEFAULT ''")
        con.execute(f"CREATE TABLE IF NOT EXISTS debt_payments {TABLE_DDL['debt_payments']}")
        bad = con.execute("PRAGMA foreign_key_check").fetchall()
        if bad:
            raise RuntimeError("فحص المفاتيح الأجنبية فشل بعد ترحيل v6")
        con.execute("INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (?, ?)",
                    (SCHEMA_VERSION, now_str()))
        con.commit()
    except Exception:
        con.rollback()
        raise
    finally:
        con.execute("PRAGMA foreign_keys = ON")


def _needs_v7(con) -> bool:
    row = con.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='sales'").fetchone()
    return bool(row and row["sql"]) and "cash_in" not in row["sql"]


def _migrate_v7(con) -> None:
    """v1.5.1: بوابة الدفع — عمودا المبلغ المستلم والباقي في sales. نسخة احتياطية أولاً."""
    import sqlite3
    config.ensure_dirs()
    con.commit()
    bk = config.BACKUPS_DIR / f"pre-v1.5.1-{datetime.now().strftime('%Y%m%d-%H%M%S')}.db"
    dst = sqlite3.connect(str(bk))
    try:
        con.backup(dst)
    finally:
        dst.close()
    con.execute("BEGIN IMMEDIATE")
    try:
        con.execute("ALTER TABLE sales ADD COLUMN cash_in INTEGER")
        con.execute("ALTER TABLE sales ADD COLUMN change_amt INTEGER")
        cols = {r["name"] for r in con.execute("PRAGMA table_info(sales)").fetchall()}
        if "points_earned" not in cols:
            con.execute("ALTER TABLE sales ADD COLUMN points_earned REAL NOT NULL DEFAULT 0")
        con.execute("INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (?, ?)",
                    (SCHEMA_VERSION, now_str()))
        con.commit()
    except Exception:
        con.rollback()
        raise


V15_SETTINGS = {
    "scale_prefix": "21",
    "loyalty_earn_per_dinar": "1",
    "loyalty_point_value_m": "10",
    "po_seq": "1",
    "sessions_required": "0",
}


def initialize_database() -> None:
    """ينشئ الجداول ويزرع المدير الافتراضي والإعدادات. آمن للتكرار."""
    from modules.authentication.password_manager import hash_password

    con = get_connection()
    old_db = _old_cols(con, "sales") and _needs_v4(con)
    if old_db:
        _migrate_v4(con)
    if _needs_v5(con):
        _migrate_v5(con)
    if _needs_v6(con):
        _migrate_v6(con)
    if _needs_v7(con):
        _migrate_v7(con)
    con.executescript(SCHEMA)
    with transaction() as tx:
        row = tx.execute(
            "SELECT version FROM schema_migrations WHERE version = ?", (SCHEMA_VERSION,)
        ).fetchone()
        # ترقية v1 -> v2: ربط الفاتورة بعميل (اختياري)
        cols = [r["name"] for r in tx.execute("PRAGMA table_info(sales)").fetchall()]
        if "customer_id" not in cols:
            tx.execute("ALTER TABLE sales ADD COLUMN customer_id INTEGER REFERENCES customers(id)")
        # ترقية v1.4: خصائص جديدة (آمنة للتكرار)
        def _add(table, col, ddl):
            names = [r["name"] for r in tx.execute(f"PRAGMA table_info({table})").fetchall()]
            if col not in names:
                tx.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")
        _add("products", "is_available", "INTEGER NOT NULL DEFAULT 1")
        _add("cash_sessions", "denoms", "TEXT NOT NULL DEFAULT ''")
        _add("products", "is_favorite", "INTEGER NOT NULL DEFAULT 0")
        _add("sale_items", "note", "TEXT NOT NULL DEFAULT ''")
        _add("sales", "tax", "REAL NOT NULL DEFAULT 0")
        _add("sales", "tax_rate", "REAL NOT NULL DEFAULT 0")
        _add("sales", "tax_included", "INTEGER NOT NULL DEFAULT 0")
        # ترقية v1.5.2: السماح بالبيع عند صفر مخزون لكل صنف + العربون في الفاتورة
        _add("products", "oversell", "INTEGER NOT NULL DEFAULT 0")
        # حساب واتساب للعميل (اختياري) — الرقم يبقى هو اللي يفتح الشات.
        _add("customers", "wa_user", "TEXT NOT NULL DEFAULT ''")
        _add("sales", "deposit", "INTEGER NOT NULL DEFAULT 0")
        for key, value in V152_SETTINGS.items():
            tx.execute("INSERT OR IGNORE INTO settings(key, value) VALUES (?, ?)", (key, value))
        for key, value in V14_SETTINGS.items():
            tx.execute("INSERT OR IGNORE INTO settings(key, value) VALUES (?, ?)", (key, value))
        for key, value in V15_SETTINGS.items():
            tx.execute("INSERT OR IGNORE INTO settings(key, value) VALUES (?, ?)", (key, value))
        if tx.execute("SELECT COUNT(*) AS n FROM wallet_services").fetchone()["n"] == 0:
            for name in DEFAULT_WALLET_SERVICES:
                tx.execute("INSERT OR IGNORE INTO wallet_services(name) VALUES (?)", (name,))
        if row is None:
            for key, value in DEFAULT_SETTINGS.items():
                tx.execute(
                    "INSERT OR IGNORE INTO settings(key, value) VALUES (?, ?)", (key, value)
                )
            for name in DEFAULT_CATEGORIES:
                tx.execute("INSERT OR IGNORE INTO categories(name) VALUES (?)", (name,))
            for cat in ("إيجار", "رواتب", "كهرباء وماء", "مستلزمات تشغيل", "أخرى"):
                tx.execute("INSERT OR IGNORE INTO expense_categories(name) VALUES (?)", (cat,))
            admin = tx.execute("SELECT id FROM users WHERE username = ?",
                               (config.DEFAULT_ADMIN_USERNAME,)).fetchone()
            if admin is None:
                tx.execute(
                    "INSERT INTO users(username, password_hash, full_name, role, is_active, created_at)"
                    " VALUES (?, ?, ?, 'admin', 1, ?)",
                    (config.DEFAULT_ADMIN_USERNAME,
                     hash_password(config.DEFAULT_ADMIN_PASSWORD),
                     "المدير العام", now_str()),
                )
            tx.execute(
                "INSERT INTO schema_migrations(version, applied_at) VALUES (?, ?)",
                (SCHEMA_VERSION, now_str()),
            )


# أصناف البداية: فاضية في المستودع عمداً.
# منيو أي محل بيانات خاصة بصاحبه، ما تنزل في المستودع. تُضاف من شاشة المخزون
# أو من استيراد CSV بعد التثبيت.
STARTER_PRODUCTS = []


def seed_starter_products() -> None:
    """أصناف بداية اختيارية لأول تشغيل (فاضية في المستودع)."""
    from modules.inventory import product_manager

    con = get_connection()
    if con.execute("SELECT COUNT(*) AS n FROM products").fetchone()["n"]:
        return
    for name, price, cat in STARTER_PRODUCTS:
        product_manager.create_product(name, price, 0.0, 0, cat, track_stock=False)


def get_setting(key: str, default: str = "") -> str:
    row = get_connection().execute(
        "SELECT value FROM settings WHERE key = ?", (key,)
    ).fetchone()
    return row["value"] if row and row["value"] is not None else default


def set_setting(key: str, value: str) -> None:
    with transaction() as tx:
        tx.execute(
            "INSERT INTO settings(key, value) VALUES (?, ?)"
            " ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            (key, str(value)),
        )


def log_action(user_id, action: str, details: str = "") -> None:
    from core import audit_chain
    with transaction() as tx:
        audit_chain.append(tx, user_id, action, details, now_str())


def log_action_tx(tx, user_id, action: str, details: str = "") -> None:
    """نفس log_action لكن داخل معاملة قائمة (ذرّي مع العملية نفسها)."""
    from core import audit_chain
    audit_chain.append(tx, user_id, action, details, now_str())
