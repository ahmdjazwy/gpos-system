# -*- coding: utf-8 -*-
"""باركود داخلي EAN-13 (يبدأ بـ 20) للأصناف اللي ما عندهاش باركود، وطباعة ملصقات PDF."""
from pathlib import Path
from typing import Dict, List

from core.exceptions import ValidationError
from core.money import fmt_plain
from database.db_connector import get_connection, transaction
from database.db_initializer import log_action_tx

PREFIX = "20"


def _check_digit(first12: str) -> str:
    total = sum((3 if i % 2 else 1) * int(d) for i, d in enumerate(first12))
    return str((10 - total % 10) % 10)


def make_internal_ean(product_id: int) -> str:
    """EAN-13 داخلي: 20 + رقم الصنف في 10 خانات + رقم التحقق."""
    body = PREFIX + f"{int(product_id):010d}"
    return body + _check_digit(body)


def assign_missing(actor: Dict) -> int:
    """يولّد باركود داخلي لكل صنف فعّال بدون باركود. يرجع عدد الأصناف."""
    n = 0
    with transaction() as tx:
        rows = tx.execute(
            "SELECT id FROM products WHERE is_active = 1 AND (barcode IS NULL OR barcode = '')"
        ).fetchall()
        for r in rows:
            code = make_internal_ean(r["id"])
            if tx.execute("SELECT 1 FROM products WHERE barcode = ?", (code,)).fetchone():
                continue
            tx.execute("UPDATE products SET barcode = ? WHERE id = ?", (code, r["id"]))
            n += 1
        if n:
            log_action_tx(tx, actor["id"], "barcode_internal_assign", f"{n} صنف")
    return n


def products_for_labels(only_without_barcode: bool = False) -> List[Dict]:
    sql = ("SELECT id, name, barcode, price FROM products WHERE is_active = 1")
    if only_without_barcode:
        sql += " AND (barcode IS NULL OR barcode = '')"
    sql += " ORDER BY name"
    return [dict(r) for r in get_connection().execute(sql).fetchall()]


def _barcode_png(code: str, dest: Path) -> None:
    import barcode
    from barcode.writer import ImageWriter
    cls = barcode.get_barcode_class("ean13")
    writer = ImageWriter()
    writer.set_options({"write_text": True, "font_size": 9, "module_height": 12.0,
                        "module_width": 0.33, "quiet_zone": 2.0, "text_distance": 1.5})
    with open(dest, "wb") as fh:
        cls(code, writer=writer).write(fh)


def labels_pdf(items: List[Dict], dest_path: str, shop_name: str = "") -> str:
    """ملصقات A4 (شبكة 4×8) بالباركود والاسم والسعر. items: [{name, barcode, price, copies}]."""
    import tempfile

    from reportlab.lib.pagesizes import A4
    from reportlab.lib.units import mm
    from reportlab.lib.utils import ImageReader
    from reportlab.pdfgen import canvas

    from services.pdf_service import shape

    labels = []
    for it in items:
        code = (it.get("barcode") or "").strip()
        if not code:
            continue
        for _ in range(max(1, int(it.get("copies", 1)))):
            labels.append(it)
    if not labels:
        raise ValidationError("لا توجد أصناف بباركود للطباعة")

    cols, rows = 4, 8
    cell_w, cell_h = A4[0] / cols, A4[1] / rows
    tmpdir = Path(tempfile.mkdtemp(prefix="gpos_labels_"))
    c = canvas.Canvas(dest_path, pagesize=A4)
    count = 0
    for it in labels:
        if count and count % (cols * rows) == 0:
            c.showPage()
        pos = count % (cols * rows)
        col, row = pos % cols, pos // cols
        x, y = col * cell_w, A4[1] - (row + 1) * cell_h
        png = tmpdir / f"{count}.png"
        _barcode_png(it["barcode"].strip(), png)
        img = ImageReader(str(png))
        iw, ih = img.getSize()
        w = cell_w - 6 * mm
        h = w * ih / iw
        maxh = cell_h - 16 * mm
        if h > maxh:
            h = maxh
            w = h * iw / ih
        c.drawImage(img, x + (cell_w - w) / 2, y + 8 * mm, w, h,
                    preserveAspectRatio=True, mask="auto")
        name = shape((it.get("name") or "")[:28])
        price_txt = shape(f"{fmt_plain(it.get('price', 0))} د.ل")
        c.setFont("Helvetica", 8)
        c.drawCentredString(x + cell_w / 2, y + 5.2 * mm, name)
        c.drawCentredString(x + cell_w / 2, y + 1.8 * mm, price_txt)
        count += 1
    c.save()
    return dest_path
