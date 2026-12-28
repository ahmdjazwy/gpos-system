# -*- coding: utf-8 -*-
"""الجرد الدوري: جلسة، إدخال الكميات الفعلية، مقارنة بالنظام، واعتماد المدير بسبب إلزامي.
الاعتماد يعدّل المخزون بالفرق ويسجل حركة 'stocktake' وسطر تدقيق في معاملة واحدة."""
from typing import Dict, List

from core.exceptions import NotFound, ValidationError
from core.money import mul_qty
from core.permissions import require
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx, now_str


def start(actor: Dict, note: str = "", only_tracked: bool = True) -> int:
    require((actor or {}).get("role", ""), "inventory_edit")
    with transaction() as tx:
        if tx.execute("SELECT 1 FROM stocktakes WHERE status='open'").fetchone():
            raise ValidationError("يوجد جرد مفتوح. اعتمده أو ألغه أولاً")
        cur = tx.execute("INSERT INTO stocktakes(status, note, created_by, created_at) VALUES ('open', ?, ?, ?)",
                         ((note or "").strip(), actor["id"], now_str()))
        sid = int(cur.lastrowid)
        sql = "SELECT id, name, stock, cost FROM products WHERE is_active = 1"
        if only_tracked:
            sql += " AND track_stock = 1"
        for p in tx.execute(sql + " ORDER BY name").fetchall():
            tx.execute("INSERT INTO stocktake_items(stocktake_id, product_id, name, system_qty, cost)"
                       " VALUES (?, ?, ?, ?, ?)", (sid, p["id"], p["name"], p["stock"], p["cost"]))
        log_action_tx(tx, actor["id"], "stocktake_start", f"جرد #{sid}")
    return sid


def current_open():
    r = get_connection().execute("SELECT * FROM stocktakes WHERE status='open' ORDER BY id DESC LIMIT 1").fetchone()
    return dict(r) if r else None


def set_count(actor: Dict, item_id: int, counted) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    if counted is not None and counted != "":
        counted = float(counted)
        if counted < 0:
            raise ValidationError("الكمية لا تكون سالبة")
    else:
        counted = None
    with transaction() as tx:
        row = tx.execute("SELECT i.id, s.status FROM stocktake_items i JOIN stocktakes s ON s.id = i.stocktake_id"
                         " WHERE i.id = ?", (item_id,)).fetchone()
        if row is None:
            raise NotFound("بند الجرد غير موجود")
        if row["status"] != "open":
            raise ValidationError("الجرد مقفل")
        tx.execute("UPDATE stocktake_items SET counted_qty = ? WHERE id = ?", (counted, item_id))


def items(stocktake_id: int) -> List[Dict]:
    out = []
    for r in get_connection().execute("SELECT * FROM stocktake_items WHERE stocktake_id = ? ORDER BY name",
                                      (stocktake_id,)).fetchall():
        d = dict(r)
        d["diff"] = None if r["counted_qty"] is None else round(r["counted_qty"] - r["system_qty"], 6)
        d["diff_value"] = 0 if d["diff"] is None else mul_qty(r["cost"], d["diff"])
        out.append(d)
    return out


def report(stocktake_id: int) -> Dict:
    its = items(stocktake_id)
    short = [i for i in its if i["diff"] is not None and i["diff"] < 0]
    over = [i for i in its if i["diff"] is not None and i["diff"] > 0]
    return {"counted": sum(1 for i in its if i["counted_qty"] is not None), "total": len(its),
            "shortage_qty": sum(-i["diff"] for i in short), "shortage_value": sum(-i["diff_value"] for i in short),
            "surplus_qty": sum(i["diff"] for i in over), "surplus_value": sum(i["diff_value"] for i in over),
            "items": its}


def approve(actor: Dict, stocktake_id: int, reason: str) -> int:
    """يعتمد الجرد (مدير فقط، سبب إلزامي). يرجع عدد الأصناف المعدّلة."""
    require((actor or {}).get("role", ""), "inventory_edit")
    if actor.get("role") != "admin":
        raise ValidationError("اعتماد الجرد للمدير فقط")
    reason = (reason or "").strip()
    if len(reason) < 3:
        raise ValidationError("اكتب سبب اعتماد الجرد")
    n = 0
    with transaction() as tx:
        st = tx.execute("SELECT * FROM stocktakes WHERE id = ?", (stocktake_id,)).fetchone()
        if st is None:
            raise NotFound("الجرد غير موجود")
        if st["status"] != "open":
            raise ValidationError("الجرد مقفل من قبل")
        for it in tx.execute("SELECT * FROM stocktake_items WHERE stocktake_id = ? AND counted_qty IS NOT NULL",
                             (stocktake_id,)).fetchall():
            cur = tx.execute("SELECT stock FROM products WHERE id = ?", (it["product_id"],)).fetchone()
            # الفرق عن كمية النظام وقت الجرد، يُطبق على الرصيد الحالي (يحفظ حركة البيع أثناء الجرد)
            delta = round(it["counted_qty"] - it["system_qty"], 6)
            if abs(delta) < 1e-9 or cur is None:
                continue
            new_stock = cur["stock"] + delta
            if new_stock < 0:
                new_stock = 0.0
                delta = -cur["stock"]
            tx.execute("UPDATE products SET stock = ? WHERE id = ?", (new_stock, it["product_id"]))
            tx.execute("INSERT INTO stock_movements(product_id, change, reason, ref_id, user_id, created_at)"
                       " VALUES (?, ?, 'stocktake', ?, ?, ?)",
                       (it["product_id"], delta, stocktake_id, actor["id"], now_str()))
            n += 1
        tx.execute("UPDATE stocktakes SET status='approved', approved_by=?, approved_at=?, reason=? WHERE id=?",
                   (actor["id"], now_str(), reason, stocktake_id))
        log_action_tx(tx, actor["id"], "stocktake_approve", f"جرد #{stocktake_id}: {n} صنف. السبب: {reason}")
    return n


def cancel(actor: Dict, stocktake_id: int) -> None:
    require((actor or {}).get("role", ""), "inventory_edit")
    with transaction() as tx:
        st = tx.execute("SELECT status FROM stocktakes WHERE id = ?", (stocktake_id,)).fetchone()
        if st is None or st["status"] != "open":
            raise ValidationError("لا يوجد جرد مفتوح بهذا الرقم")
        tx.execute("UPDATE stocktakes SET status='cancelled' WHERE id=?", (stocktake_id,))
        log_action_tx(tx, actor["id"], "stocktake_cancel", f"جرد #{stocktake_id}")
