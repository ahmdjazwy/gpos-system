# -*- coding: utf-8 -*-
"""شاشة التقارير والأرباح (للمدير)."""
from core.money import fmt_plain, mul_qty, to_m
import customtkinter as ctk

from config import fmt_money
from modules.reports.sales_reports import payments_summary
from core.exceptions import GPOSError
from core.session import Session
from modules.reports import sales_reports
from modules.reports.profit_reports import financial_summary
from modules.sales.checkout import refund_sale
from ui.components import dialogs
from modules.reports.inventory_reports import stock_value
from modules.sales.payment import payment_label
from modules.sales.sales_history import list_sales
from database.db_connector import get_connection
from modules.sales.sales_history import period_start
from ui.components.cards import StatCard
from ui.components.tables import DataTable
from ui.styles import colors, typography

PERIODS = [("today", "اليوم"), ("7d", "آخر 7 أيام"), ("30d", "آخر 30 يوم"), ("all", "كل الفترة")]


class ReportsPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.period = "today"

        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 8))
        ctk.CTkLabel(top, text="التقارير والأرباح", font=typography.TITLE,
                     text_color=colors.GOLD).pack(side="right")
        self.period_buttons = {}
        bar = ctk.CTkFrame(top, fg_color="transparent")
        bar.pack(side="left")
        for key, label in PERIODS:
            btn = ctk.CTkButton(bar, text=label, width=90,
                                command=lambda k=key: self._set_period(k),
                                fg_color=colors.PANEL2, hover_color=colors.LINE,
                                text_color=colors.TEXT, font=typography.SMALL,
                                corner_radius=14)
            btn.pack(side="right", padx=3)
            self.period_buttons[key] = btn

        exp = ctk.CTkFrame(top, fg_color="transparent")
        exp.pack(side="left", padx=10)
        for label, fn in (("Excel", self._export_excel), ("PDF", self._export_pdf)):
            ctk.CTkButton(exp, text="تصدير " + label, width=100, command=fn,
                          fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                          text_color=colors.DARK_TEXT, font=typography.SMALL,
                          corner_radius=14).pack(side="right", padx=3)
        ctk.CTkButton(exp, text="📱 ملخص واتساب", width=120, command=self._whatsapp_summary,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.SMALL,
                      corner_radius=14).pack(side="right", padx=3)

        self.scroll = ctk.CTkScrollableFrame(self, fg_color="transparent")
        self.scroll.pack(fill="both", expand=True)
        self.refresh()

    def _whatsapp_summary(self) -> None:
        """ملخص اليوم جاهز للإرسال على واتساب (للمالك أو للمجموعة)."""
        from services import day_pulse, whatsapp
        p = day_pulse.pulse()
        ans = dialogs.ask_fields(self, "إرسال ملخص اليوم على واتساب", [
            {"key": "phone", "label": "رقم واتساب (فارغ = مشاركة بدون رقم)"}])
        if ans is None:
            return
        phone = (ans.get("phone") or "").strip()
        text = whatsapp.daily_summary_text(p)
        if phone:
            if whatsapp.open_chat(phone, text) is None:
                dialogs.show_error(self, "رقم الواتساب غير صالح")
        else:
            import webbrowser
            from urllib.parse import quote
            webbrowser.open("https://wa.me/?text=" + quote(text))

    def _export_excel(self) -> None:
        from services.export_service import build_report_sheets, export_excel
        try:
            path = export_excel("report", build_report_sheets(self.period))
        except Exception as exc:  # noqa: BLE001
            dialogs.show_error(self, f"فشل التصدير: {exc}")
            return
        dialogs.show_info(self, f"تم حفظ ملف Excel:\n{path}")

    def _export_pdf(self) -> None:
        from services.pdf_service import report_pdf
        label = dict(PERIODS).get(self.period, self.period)
        try:
            path = report_pdf(label, self.period)
        except Exception as exc:  # noqa: BLE001
            dialogs.show_error(self, f"فشل إنشاء PDF: {exc}")
            return
        dialogs.show_info(self, f"تم حفظ ملف PDF:\n{path}")

    def _set_period(self, key: str) -> None:
        self.period = key
        self.refresh()

    def refresh(self) -> None:
        for key, btn in self.period_buttons.items():
            if key == self.period:
                btn.configure(fg_color=colors.GOLD2, text_color=colors.DARK_TEXT)
            else:
                btn.configure(fg_color=colors.PANEL2, text_color=colors.TEXT)
        for w in self.scroll.winfo_children():
            w.destroy()

        s = sales_reports.summary(self.period)
        vs = sales_reports.vs_previous(self.period)
        fin = financial_summary(self.period)
        value = stock_value()

        cards = ctk.CTkFrame(self.scroll, fg_color="transparent")
        cards.pack(fill="x", pady=4)
        data = [
            ("المبيعات", fmt_money(s["revenue"]), colors.GOLD),
            ("التكلفة (رأس المال)", fmt_money(s["cost"]), colors.TEXT),
            ("الربح الإجمالي", fmt_money(fin["gross_profit"]), colors.GREEN),
            ("المصروفات", fmt_money(fin["expenses"]), colors.RED if fin["expenses"] else colors.TEXT),
            ("صافي الربح بعد المصروفات", fmt_money(fin["net_profit"]),
             colors.GREEN if fin["net_profit"] >= 0 else colors.RED),
            ("عدد الفواتير", str(s["invoices"]), colors.GOLD),
            ("المرتجعات", f"{s['refunds']} ({fmt_money(s['refunds_total'])})",
             colors.RED if s["refunds"] else colors.TEXT),
            ("قيمة المخزون بالتكلفة", fmt_money(value["at_cost"]), colors.TEXT),
            ("الفترة السابقة", fmt_money(vs["previous"]["revenue"]), colors.MUTED),
            ("التغيّر عن الفترة السابقة",
             (("▲ " if vs["up"] else "▼ ") + f"{abs(vs['change_pct']):g}%")
             if vs["previous"]["revenue"] else "—",
             colors.GREEN if vs["up"] else colors.RED),
        ]
        for i, (label, val, accent) in enumerate(data):
            StatCard(cards, label, val, accent).grid(row=i // 3, column=i % 3,
                                                     sticky="nsew", padx=5, pady=5)
            cards.grid_columnconfigure(i % 3, weight=1)

        self._section("الأرباح حسب الصنف",
                      [("name", "الصنف"), ("qty", "الكمية"), ("revenue", "المبيعات"),
                       ("cost", "التكلفة"), ("profit", "الربح")],
                      [{**r, "revenue": fmt_plain(r['revenue']), "cost": fmt_plain(r['cost']),
                        "profit": fmt_plain(r['profit']), "qty": f"{r['qty']:g}"}
                       for r in sales_reports.per_item(self.period)])

        self._section("أداء الكاشير",
                      [("cashier", "الكاشير"), ("invoices", "الفواتير"),
                       ("revenue", "المبيعات"), ("profit", "صافي الربح")],
                      [{**r, "revenue": fmt_money(r["revenue"]),
                        "profit": fmt_money(r["profit"])}
                       for r in sales_reports.per_cashier(self.period)])

        pay = payments_summary(self.period)
        pay_rows = [("مبيعات كاش (صافي المرتجعات)", fmt_money(pay["cash_sales"])),
                    ("مبيعات بطاقة", fmt_money(pay["card_sales"])),
                    ("مبيعات بطاقات هدايا", fmt_money(pay.get("gift_sales", 0))),
                    ("مبيعات محفظة إلكترونية", fmt_money(pay["wallet_sales"])),
                    ("مبيعات آجلة (ديون الفترة)", fmt_money(pay.get("credit_sales", 0))),
                    ("تحصيل ديون: كاش / بطاقة / محفظة",
                     fmt_money(pay.get("debt_cash", 0)) + " / " + fmt_money(pay.get("debt_card", 0))
                     + " / " + fmt_money(pay.get("debt_wallet", 0))),
                    ("ديون زبائن قائمة حتى الآن", fmt_money(pay.get("debt_outstanding", 0)))]
        pay_rows += [("   ↳ " + k, fmt_money(v)) for k, v in sorted(pay["wallet_by_service"].items())]
        pay_rows += [("مدفوعات موردين نقداً (سطر مستقل، ليست مصروف تشغيل)", fmt_money(pay["supplier_cash"])),
                     ("صافي الكاش المتوقع في الدرج", fmt_money(pay["expected_cash"]))]
        self._section("تقسيم الدفع والكاش", [("k", "البند"), ("v", "المبلغ")],
                      [{"k": k, "v": v} for k, v in pay_rows])

        self._section("المبيعات اليومية",
                      [("day", "اليوم"), ("invoices", "الفواتير"),
                       ("revenue", "المبيعات"), ("profit", "صافي الربح")],
                      [{**r, "revenue": fmt_money(r["revenue"]),
                        "profit": fmt_money(r["profit"])}
                       for r in sales_reports.per_day(self.period)])

        self._section("المرتجعات",
                      [("invoice_no", "فاتورة"), ("refunded_at", "تاريخ الاسترجاع"),
                       ("cashier", "الكاشير"), ("total", "المبلغ")],
                      [{**r, "total": fmt_money(r["total"])}
                       for r in sales_reports.refunds_list(self.period)])

        recent = list_sales(get_connection(), since=period_start(self.period), limit=50)
        self._section("آخر الفواتير (اضغط على فاتورة مكتملة لاسترجاعها)",
                      [("invoice_no", "رقم"), ("created_at", "التاريخ"),
                       ("cashier", "الكاشير"), ("payment_method", "الدفع"),
                       ("total", "الإجمالي"), ("status", "الحالة")],
                      [{**r, "payment_method": payment_label(r["payment_method"], r.get("wallet_service", "")),
                        "total": fmt_money(r["total"]),
                        "status": {"completed": "مكتملة", "partial": "مرتجعة جزئياً"}.get(r["status"], "مرتجعة")}
                       for r in recent],
                      highlight=lambda r: colors.RED if r["status"] == "مرتجعة" else colors.TEXT,
                      on_row_click=self._refund_dialog)

        # هامش الربح % حسب الصنف
        items = sales_reports.per_item(self.period)
        self._section("هامش الربح حسب الصنف",
                      [("name", "الصنف"), ("margin", "الهامش %"), ("profit", "الربح")],
                      [{"name": r["name"],
                        "margin": (f"{(r['profit'] / r['revenue'] * 100):.1f}%" if r["revenue"] else "—"),
                        "profit": fmt_money(r["profit"])}
                       for r in items])

        # الصلاحية القريبة (30 يوم)
        from modules.inventory.batches import expiring_soon
        self._section("صلاحية قريبة (30 يوم)",
                      [("product_name", "الصنف"), ("batch_no", "التشغيلة"),
                       ("expiry_date", "الانتهاء"), ("qty_left", "المتبقي")],
                      [{"product_name": r["product_name"], "batch_no": r["batch_no"] or "—",
                        "expiry_date": r["expiry_date"] or "—", "qty_left": f"{r['qty']:g}"}
                       for r in expiring_soon(30)],
                      highlight=lambda r: colors.RED)

        # تقادم المخزون: مخزون بلا بيع 60+ يوم
        self._section("مخزون راكد (بلا بيع 60+ يوم)",
                      [("name", "الصنف"), ("stock", "المخزون"),
                       ("value", "القيمة بالتكلفة"), ("last_sale", "آخر بيع")],
                      [{"name": r["name"], "stock": f"{r['stock']:g}",
                        "value": fmt_money(int(r["stock"] * r["cost"])),
                        "last_sale": (r["last_sale"] or "أبداً")[:10]}
                       for r in sales_reports.slow_movers(60)],
                      highlight=lambda r: colors.MUTED)

    def _refund_dialog(self, row) -> None:
        if row["status"] not in ("مكتملة", "مرتجعة جزئياً"):
            return
        if not dialogs.ask_yes_no(self, f"استرجاع الفاتورة رقم {row['invoice_no']}?\nيرجع المبلغ من الحسابات وترجع الكمية للمخزون."):
            return
        try:
            refund_sale(Session.user(), row["id"])
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.refresh()
        self.controller.refresh()
        dialogs.show_info(self, "تم الاسترجاع")

    def _section(self, title, columns, rows, highlight=None, on_row_click=None) -> None:
        ctk.CTkLabel(self.scroll, text=title, font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", pady=(14, 4))
        if not rows:
            ctk.CTkLabel(self.scroll, text="لا بيانات في هذه الفترة",
                         font=typography.SMALL, text_color=colors.MUTED).pack(anchor="e")
            return
        table = DataTable(self.scroll, columns, height=min(240, 40 + 32 * len(rows)),
                          on_row_click=on_row_click)
        table.pack(fill="x")
        table.set_rows(rows, highlight=highlight)
