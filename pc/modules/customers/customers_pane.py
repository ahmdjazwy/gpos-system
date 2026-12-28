# -*- coding: utf-8 -*-
"""شاشة العملاء: قائمة + إضافة/تعديل + سجل مشتريات كل عميل."""
from core.money import fmt_plain, mul_qty, to_m
import customtkinter as ctk
from ui.components.phone_field import PhoneField

from config import fmt_money
from core.exceptions import GPOSError
from core.session import Session
from modules.customers import customers as customer_logic
from modules.customers.customer_history import customer_sales, customer_totals
from ui.components import dialogs
from ui.components.tables import DataTable
from ui.styles import colors, typography


class CustomersPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.cust_id = None

        ctk.CTkLabel(self, text="العملاء", font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e", pady=(0, 8))

        form = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                            border_color=colors.LINE, border_width=1)
        form.pack(fill="x", pady=(0, 8))
        self.name_entry = ctk.CTkEntry(form, placeholder_text="اسم العميل",
                                       font=typography.BODY, justify="right", width=200)
        self.name_entry.pack(side="right", padx=6, pady=10)
        self.phone_entry = PhoneField(form)
        self.phone_entry.pack(side="right", padx=4)
        self.wa_entry = ctk.CTkEntry(form, placeholder_text="حساب واتساب (اختياري)",
                                     font=typography.BODY, justify="right", width=150)
        self.wa_entry.pack(side="right", padx=4)
        self.notes_entry = ctk.CTkEntry(form, placeholder_text="ملاحظات",
                                        font=typography.BODY, justify="right", width=180)
        self.notes_entry.pack(side="right", padx=4)
        self.tier_entry = ctk.CTkEntry(form, placeholder_text="نوع الزبون (جملة...)",
                                       font=typography.BODY, justify="right", width=130)
        self.tier_entry.pack(side="right", padx=4)
        ctk.CTkButton(form, text="حفظ العميل", command=self._save,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(12, "bold"), width=100).pack(side="left", padx=6)
        ctk.CTkButton(form, text="جديد", command=self._clear,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.SMALL,
                      width=56).pack(side="left")

        self.table = DataTable(self, [("name", "الاسم"), ("phone", "الهاتف"),
                                      ("wa_user", "حساب واتساب"),
                                      ("debt", "الدين (آجل)"),
                                      ("invoices", "الفواتير"), ("total", "إجمالي مشترياته")],
                               on_row_click=self._pick)
        self.table.pack(fill="both", expand=True, pady=4)
        ctk.CTkLabel(self, text="اضغط على عميل لتعديله، و«سجل المشتريات» يعرض فواتيره.",
                     font=typography.SMALL, text_color=colors.MUTED).pack(anchor="e", pady=4)
        btns = ctk.CTkFrame(self, fg_color="transparent")
        btns.pack(anchor="e")
        ctk.CTkButton(btns, text="سجل المشتريات", command=self._history,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        ctk.CTkButton(btns, text="💰 تسديد دين", command=self._debt_pay,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        ctk.CTkButton(btns, text="📱 تذكير واتساب", command=self._debt_whatsapp,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        ctk.CTkButton(btns, text="📄 كشف حساب", command=self._debt_stmt,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        ctk.CTkButton(btns, text="🎁 بطاقات الهدايا", command=self._giftcards,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        self.refresh()

    def _giftcards(self) -> None:
        from modules.customers.giftcards_window import open_giftcards_window
        open_giftcards_window(self)

    def _clear(self):
        self.cust_id = None
        for e in (self.name_entry, self.notes_entry, self.tier_entry, self.wa_entry):
            e.delete(0, "end")
        self.phone_entry.clear()

    def _pick(self, row):
        self.cust_id = row["id"]
        self.name_entry.delete(0, "end")
        self.name_entry.insert(0, row["name"])
        self.phone_entry.set(row.get("phone") or "")
        self.wa_entry.delete(0, "end")
        self.wa_entry.insert(0, row.get("wa_user") or "")
        self.notes_entry.delete(0, "end")
        self.notes_entry.insert(0, row.get("notes") or "")
        self.tier_entry.delete(0, "end")
        from database.db_connector import get_connection
        r = get_connection().execute("SELECT price_tier FROM customers WHERE id = ?",
                                     (row["id"],)).fetchone()
        self.tier_entry.insert(0, (r["price_tier"] if r else "") or "")

    def _save(self):
        try:
            phone = self.phone_entry.get()
            wa_user = self.wa_entry.get()
            if self.cust_id:
                customer_logic.update_customer(Session.user(), self.cust_id,
                                               self.name_entry.get(), phone,
                                               self.notes_entry.get(), wa_user)
            else:
                self.cust_id = customer_logic.add_customer(Session.user(), self.name_entry.get(),
                                            phone, self.notes_entry.get(), wa_user)
            if self.cust_id:
                customer_logic.set_price_tier(Session.user(), self.cust_id,
                                              self.tier_entry.get())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self._clear()
        self.refresh()

    def _history(self):
        if not self.cust_id:
            dialogs.show_error(self, "اختر عميلاً من القائمة أولاً")
            return
        name = self.name_entry.get()
        totals = customer_totals(self.cust_id)
        win = ctk.CTkToplevel(self)
        win.title(f"سجل مشتريات: {name}")
        win.configure(fg_color=colors.PANEL)
        win.geometry("560x480")
        win.transient(self.winfo_toplevel())
        ctk.CTkLabel(
            win,
            text=f"{name} — فواتير: {totals['invoices']} · الإجمالي: {fmt_money(totals['total'])}",
            font=typography.HEADING, text_color=colors.GOLD).pack(anchor="e", padx=16,
                                                                 pady=(16, 4))
        table = DataTable(win, [("invoice_no", "رقم الفاتورة"), ("total", "الإجمالي"),
                                ("payment_method", "الدفع"), ("status", "الحالة"),
                                ("created_at", "التاريخ")])
        table.pack(fill="both", expand=True, padx=16, pady=8)
        table.set_rows([
            {**s, "total": fmt_plain(s['total']),
             "payment_method": "كاش" if s["payment_method"] == "cash" else "بطاقة",
             "status": {"refunded": "مسترجعة", "partial": "مرتجعة جزئياً"}.get(s["status"], "مكتملة")}
            for s in customer_sales(self.cust_id)])

    def _debt_pay(self):
        """تسديد دين (آجل) للعميل المحدد."""
        if not self.cust_id:
            dialogs.show_error(self, "اختر عميلاً من القائمة أولاً")
            return
        from modules.customers import debts
        balance = debts.customer_debt(self.cust_id)
        if balance <= 0:
            dialogs.show_info(self, "لا يوجد دين قائم على هذا العميل")
            return
        ans = dialogs.ask_fields(self, f"تسديد دين — المتبقي {fmt_money(balance)}", [
            {"key": "amt", "label": "المبلغ (د.ل)"}])
        if not ans or not (ans.get("amt") or "").strip():
            return
        method = dialogs.ask_choice(self, "طريقة التسديد", ["كاش", "بطاقة", "محفظة"])
        if not method:
            return
        mmap = {"كاش": "cash", "بطاقة": "card", "محفظة": "wallet"}
        service = ""
        if mmap[method] == "wallet":
            from modules.settings.wallet_services import list_services
            service = dialogs.ask_choice(self, "اختر خدمة المحفظة",
                                         [w["name"] for w in list_services()])
            if not service:
                return
        try:
            debts.record_payment(Session.user(), self.cust_id, to_m(ans["amt"]),
                                 mmap[method], service)
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, "تم التسديد ✔")
        self.refresh()

    def _debt_whatsapp(self):
        """تذكير الزبون بدينه على واتساب (نص جاهز، الإرسال بيد المستخدم)."""
        if not self.cust_id:
            dialogs.show_error(self, "اختر عميلاً من القائمة أولاً")
            return
        from modules.customers import debts
        from services import whatsapp
        balance = debts.customer_debt(self.cust_id)
        if balance <= 0:
            dialogs.show_info(self, "ما على هذا العميل دين")
            return
        cust = debts.statement(self.cust_id)["customer"]
        phone = cust.get("phone") or ""
        if not phone:
            ans = dialogs.ask_fields(self, "رقم واتساب العميل", [
                {"key": "phone", "label": "الرقم (مثال 0912345678)"}])
            if not ans:
                return
            phone = ans.get("phone") or ""
        text = whatsapp.debt_reminder_text(cust["name"], balance)
        if whatsapp.open_chat(phone, text) is None:
            dialogs.show_error(self, "رقم الواتساب غير صالح")

    def _debt_stmt(self):
        """كشف حساب آجل للعميل المحدد."""
        if not self.cust_id:
            dialogs.show_error(self, "اختر عميلاً من القائمة أولاً")
            return
        from modules.customers import debts
        from modules.sales.payment import payment_label
        st = debts.statement(self.cust_id)
        win = ctk.CTkToplevel(self)
        win.title(f"كشف حساب: {st['customer']['name']}")
        win.configure(fg_color=colors.PANEL)
        win.geometry("520x480")
        win.transient(self.winfo_toplevel())
        ctk.CTkLabel(win, text=f"الرصيد المتبقي: {fmt_money(st['balance'])}",
                     font=typography.HEADING, text_color=colors.GOLD).pack(anchor="e", padx=16,
                                                                          pady=(14, 4))
        scroll = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=10)
        scroll.pack(fill="both", expand=True, padx=14, pady=8)
        rows = []
        for sl in st["sales"]:
            net = sl["total"] - sl["refunded_total"]
            rows.append((sl["created_at"], f"فاتورة آجل #{sl['invoice_no']}", net))
        for pmt in st["payments"]:
            rows.append((pmt["created_at"],
                         "تسديد " + payment_label(pmt["method"], pmt.get("wallet_service", "")),
                         -pmt["amount"]))
        rows.sort(key=lambda r: r[0])
        for ts, label, amt in rows:
            line = ctk.CTkFrame(scroll, fg_color="transparent")
            line.pack(fill="x", padx=8, pady=2)
            ctk.CTkLabel(line, text=f"{label} · {ts}", font=typography.SMALL,
                         text_color=colors.TEXT, anchor="e").pack(side="right")
            ctk.CTkLabel(line, text=fmt_money(abs(amt)),
                         font=typography.font(12, "bold"),
                         text_color=colors.RED if amt > 0 else colors.GREEN if hasattr(colors, 'GREEN') else colors.GOLD).pack(side="left")

    def refresh(self):
        from modules.customers import debts
        rows = []
        for c in customer_logic.list_customers():
            t = customer_totals(c["id"])
            d = debts.customer_debt(c["id"])
            rows.append({**c, "invoices": t["invoices"], "total": fmt_plain(t['total']),
                         "debt": fmt_plain(d) if d > 0 else "-"})
        self.table.set_rows(rows)
