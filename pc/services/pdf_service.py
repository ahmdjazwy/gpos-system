# -*- coding: utf-8 -*-
"""إنشاء PDF عربي (ReportLab) بخط DejaVu المرفق (يغطي العربي واللاتيني)، مع تشكيل وعكس الحروف."""
from datetime import datetime
from pathlib import Path
from typing import List, Sequence

import config

_FONT_NAME = "GPOS-Arabic"
_FONT_BOLD = "GPOS-Arabic-Bold"
_registered = False


def _register_fonts() -> bool:
    global _registered
    if _registered:
        return True
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont

    regular = config.ASSETS_DIR / "fonts" / "DejaVuSans.ttf"
    bold = config.ASSETS_DIR / "fonts" / "DejaVuSans-Bold.ttf"
    pdfmetrics.registerFont(TTFont(_FONT_NAME, str(regular)))
    pdfmetrics.registerFont(TTFont(_FONT_BOLD, str(bold if bold.exists() else regular)))
    _registered = True
    return True


def shape(text) -> str:
    """تشكيل الحروف العربية وعكس الاتجاه ليظهر صحيحاً في PDF."""
    text = "" if text is None else str(text)
    try:
        import arabic_reshaper
        from bidi.algorithm import get_display

        return get_display(arabic_reshaper.reshape(text))
    except Exception:
        return text


def export_pdf(filename_prefix: str, title: str, headers: Sequence[str],
               rows: List[Sequence], subtitle: str = "", out_dir: Path = None) -> str:
    from reportlab.lib import colors as rl
    from reportlab.lib.pagesizes import A4
    from reportlab.lib.styles import ParagraphStyle
    from reportlab.lib.units import cm
    from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

    _register_fonts()
    out = out_dir or (config.STORAGE_DIR / "exports")
    out.mkdir(parents=True, exist_ok=True)
    path = out / f"{filename_prefix}-{datetime.now().strftime('%Y%m%d-%H%M%S')}.pdf"

    title_style = ParagraphStyle("t", fontName=_FONT_BOLD, fontSize=18, alignment=1,
                                 textColor=rl.HexColor("#a8853d"), leading=26)
    sub_style = ParagraphStyle("s", fontName=_FONT_NAME, fontSize=10, alignment=1,
                               textColor=rl.HexColor("#555555"), leading=16)
    doc = SimpleDocTemplate(str(path), pagesize=A4, rightMargin=1.5 * cm,
                            leftMargin=1.5 * cm, topMargin=1.5 * cm, bottomMargin=1.5 * cm)
    story = [Paragraph(shape(config.APP_NAME + " - " + title), title_style)]
    if subtitle:
        story.append(Paragraph(shape(subtitle), sub_style))
    story.append(Spacer(1, 0.5 * cm))

    # عمود الأول في العربية يكون على اليمين: نعكس ترتيب الأعمدة
    head = [shape(h) for h in reversed(list(headers))]
    body = [[shape(c) for c in reversed(list(r))] for r in rows]
    table = Table([head] + body, repeatRows=1)
    table.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), _FONT_BOLD),
        ("FONTNAME", (0, 1), (-1, -1), _FONT_NAME),
        ("FONTSIZE", (0, 0), (-1, -1), 10),
        ("BACKGROUND", (0, 0), (-1, 0), rl.HexColor("#c9a24b")),
        ("TEXTCOLOR", (0, 0), (-1, 0), rl.HexColor("#12100d")),
        ("ALIGN", (0, 0), (-1, -1), "CENTER"),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("GRID", (0, 0), (-1, -1), 0.4, rl.HexColor("#bbbbbb")),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [rl.white, rl.HexColor("#f6f1e4")]),
    ]))
    story.append(table)
    doc.build(story)
    return str(path)


def report_pdf(period_label: str, period: str) -> str:
    from core.money import fmt_plain
    from modules.reports.profit_reports import financial_summary

    f = financial_summary(period)
    rows = [
        ["المبيعات", fmt_plain(f['revenue'])],
        ["التكلفة", fmt_plain(f['cost'])],
        ["الربح الإجمالي", fmt_plain(f['gross_profit'])],
        ["المصروفات", fmt_plain(f['expenses'])],
        ["صافي الربح", fmt_plain(f['net_profit'])],
        ["عدد الفواتير", str(f["invoices"])],
        ["المرتجعات", f"{f['refunds']} ({fmt_plain(f['refunds_total'])})"],
    ]
    return export_pdf("report", "التقرير المالي", ["البند", "القيمة"], rows,
                      subtitle=f"الفترة: {period_label}")
