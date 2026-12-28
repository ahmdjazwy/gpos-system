# -*- coding: utf-8 -*-
"""سجل تدقيق مترابط بالتجزئة (SHA-256): أي تعديل أو حذف لسطر قديم ينكشف بالفحص.

حد الحماية: الملف محلي. من يملك الجهاز ويعيد حساب السلسلة كاملة أو يمسح القاعدة
يقدر يخفي أثره. النسخ الاحتياطية الدورية خارج الجهاز تخفف هذا.
"""
import hashlib
from typing import Dict, List


def row_hash(prev: str, rid, user_id, action, details, created_at) -> str:
    raw = f"{prev}|{rid}|{user_id if user_id is not None else ''}|{action}|{details or ''}|{created_at}"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def append(tx, user_id, action: str, details: str, created_at: str) -> str:
    """يضيف سطراً للسلسلة داخل معاملة قائمة (tx). يرجع التجزئة الجديدة."""
    last = tx.execute("SELECT id, hash FROM audit_logs ORDER BY id DESC LIMIT 1").fetchone()
    prev = last["hash"] if last else ""
    cur = tx.execute(
        "INSERT INTO audit_logs(user_id, action, details, created_at, prev_hash, hash)"
        " VALUES (?, ?, ?, ?, ?, '')", (user_id, action, details, created_at, prev))
    rid = int(cur.lastrowid)
    h = row_hash(prev, rid, user_id, action, details, created_at)
    tx.execute("UPDATE audit_logs SET hash = ? WHERE id = ?", (h, rid))
    tx.execute("INSERT INTO settings(key, value) VALUES ('audit_head', ?)"
               " ON CONFLICT(key) DO UPDATE SET value = excluded.value", (f"{rid}:{h}",))
    return h


def rebuild_all(tx) -> int:
    """يبني السلسلة من أول سطر (عند الترحيل). يرجع عدد الأسطر."""
    rows = tx.execute("SELECT * FROM audit_logs ORDER BY id").fetchall()
    prev = ""
    for r in rows:
        h = row_hash(prev, r["id"], r["user_id"], r["action"], r["details"], r["created_at"])
        tx.execute("UPDATE audit_logs SET prev_hash = ?, hash = ? WHERE id = ?", (prev, h, r["id"]))
        prev = h
    if rows:
        tx.execute("INSERT INTO settings(key, value) VALUES ('audit_head', ?)"
                   " ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                   (f"{rows[-1]['id']}:{prev}",))
    return len(rows)


def verify(con) -> Dict:
    """يفحص السلسلة. يرجع {ok, rows, issues:[...]}."""
    issues: List[str] = []
    prev = ""
    last_id, last_hash, n = None, "", 0
    for r in con.execute("SELECT * FROM audit_logs ORDER BY id").fetchall():
        n += 1
        if r["prev_hash"] != prev:
            issues.append(f"السطر {r['id']}: انقطاع في السلسلة (سطر محذوف أو معدّل قبله)")
        calc = row_hash(r["prev_hash"], r["id"], r["user_id"], r["action"], r["details"], r["created_at"])
        if calc != r["hash"]:
            issues.append(f"السطر {r['id']}: المحتوى تغيّر بعد تسجيله")
        prev = r["hash"]
        last_id, last_hash = r["id"], r["hash"]
    row = con.execute("SELECT value FROM settings WHERE key='audit_head'").fetchone()
    head = (row["value"] or "").strip() if row else ""
    if head:
        hid, _, hh = head.partition(":")
        if n == 0 or str(last_id) != hid or last_hash != hh:
            issues.append("آخر سطر في السجل لا يطابق الرأس المحفوظ (حذف من النهاية أو مسح)")
    elif n > 0:
        issues.append("الرأس المحفوظ (audit_head) مفقود أو فارغ رغم وجود قيود (تلاعب محتمل بجدول الإعدادات)")
    return {"ok": not issues, "rows": n, "issues": issues}
