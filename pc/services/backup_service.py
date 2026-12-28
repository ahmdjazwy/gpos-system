# -*- coding: utf-8 -*-
"""النسخ الاحتياطي لقاعدة البيانات واستعادتها."""
import shutil
from datetime import datetime
from pathlib import Path
from typing import List

import config
from database.db_connector import get_connection, reset_connections


def create_backup() -> str:
    """نسخة احتياطية آمنة (SQLite backup API) في storage/backups."""
    config.ensure_dirs()
    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    dest = config.BACKUPS_DIR / f"gpos_backup_{stamp}.db"
    source = get_connection()
    target = __import__("sqlite3").connect(str(dest))
    try:
        source.backup(target)
    finally:
        target.close()
    _write_sidecar(dest)
    return str(dest)


def _sha256_file(path: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _write_sidecar(dest: Path) -> None:
    """بصمة SHA-256 بجانب النسخة: أي تعديل لاحق في الملف ينكشف عند الاستعادة."""
    Path(str(dest) + ".sha256").write_text(_sha256_file(dest), encoding="utf-8")


def verify_backup(path: str) -> dict:
    """يفحص النسخة: البصمة (إن وُجدت) وسلسلة التدقيق داخلها. يرجع {ok, issues, has_sidecar}."""
    import sqlite3
    src = Path(path)
    issues = []
    side = Path(str(src) + ".sha256")
    has_side = side.exists()
    if has_side:
        if side.read_text(encoding="utf-8").strip() != _sha256_file(src):
            issues.append("بصمة الملف لا تطابق: النسخة تغيّرت بعد إنشائها")
    else:
        issues.append("لا توجد بصمة لهذه النسخة (نسخة قديمة)؛ لا يمكن إثبات سلامتها")
    try:
        con = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
        con.row_factory = sqlite3.Row
        try:
            cols = {r["name"] for r in con.execute("PRAGMA table_info(audit_logs)")}
            if "hash" in cols:
                from core import audit_chain
                res = audit_chain.verify(con)
                issues += res["issues"]
        finally:
            con.close()
    except sqlite3.Error:
        issues.append("تعذر فتح النسخة")
    hard = [i for i in issues if not i.startswith("لا توجد بصمة")]
    return {"ok": not hard, "issues": issues, "has_sidecar": has_side}


def list_backups() -> List[str]:
    config.ensure_dirs()
    return sorted((str(p) for p in config.BACKUPS_DIR.glob("gpos_backup_*.db")), reverse=True)


def _validate_backup_file(src: Path) -> None:
    """يرفض أي ملف ليس قاعدة G-POS سليمة (قبل ما يمسح الحالية)."""
    import sqlite3
    from core.exceptions import ValidationError
    try:
        con = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
        try:
            ok = con.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
            names = {r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            has_admin = ok and "users" in names and con.execute(
                "SELECT COUNT(*) FROM users WHERE role='admin' AND is_active=1").fetchone()[0] > 0
        finally:
            con.close()
    except sqlite3.Error:
        raise ValidationError("الملف ليس نسخة احتياطية صالحة")
    need = {"users", "products", "sales", "sale_items", "settings"}
    if not ok or not need <= names or not has_admin:
        raise ValidationError("الملف ليس نسخة احتياطية صالحة أو ما فيه مدير")


def restore_backup(backup_path: str) -> None:
    """استعادة قاعدة من نسخة احتياطية (أغلق البرنامج وأعد فتحه بعدها)."""
    src = Path(backup_path)
    if not src.exists():
        raise FileNotFoundError(f"النسخة غير موجودة: {backup_path}")
    _validate_backup_file(src)
    chk = verify_backup(str(src))
    if not chk["ok"]:
        from core.exceptions import ValidationError
        raise ValidationError("فشل فحص سلامة النسخة: " + "؛ ".join(chk["issues"][:2]))
    try:
        create_backup()          # نسخة من الحالية قبل الاستبدال (للتراجع)
    except Exception:
        pass
    reset_connections()
    shutil.copyfile(str(src), str(config.DB_PATH))


KEEP_BACKUPS = 14


def prune_backups(keep: int = KEEP_BACKUPS) -> int:
    """يبقي آخر نسخ فقط ويحذف الأقدم. يرجع عدد المحذوف."""
    removed = 0
    for old in list_backups()[keep:]:
        try:
            Path(old).unlink()
            Path(old + ".sha256").unlink(missing_ok=True)
            removed += 1
        except OSError:
            pass
    return removed


def auto_backup_daily() -> str:
    """نسخة احتياطية تلقائية مرة واحدة باليوم (تُستدعى بعد دخول المدير). يرجع المسار أو ''."""
    from datetime import date
    from database.db_initializer import get_setting, set_setting

    today = date.today().isoformat()
    if get_setting("last_auto_backup", "") == today:
        return ""
    path = create_backup()
    set_setting("last_auto_backup", today)
    prune_backups()
    return path
