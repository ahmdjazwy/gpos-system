# -*- coding: utf-8 -*-
"""شاشة المشتريات: فاتورة شراء جديدة + السجل + الموردون (للمدير)."""
from core.money import fmt_plain, mul_qty, to_m
import customtkinter as ctk
from ui.components.phone_field import PhoneField

from config import fmt_money
from core.exceptions import GPOSError
from core.session import Session
from modules.inventory import product_manager
from modules.purchases import purchases as purchase_logic
from modules.purchases import suppliers as supplier_logic
from modules.purchases.purchase_history import (list_purchases, purchase_details,
                                                supplier_balance)
from ui.components import dialogs
from ui.components.tables import DataTable
from ui.styles import colors, typography


class PurchasesPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.lines = []
        self._products = []
        self._suppliers = []

        ctk.CTkLabel(self, text="المشتريات والموردون", font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e", pady=(0, 8))

        tabs = ctk.CTkTabview(self, fg_color=colors.PANEL, corner_radius=12,
                              segmented_button_selected_color=colors.GOLD2,
                              segmented_button_selected_hover_color=colors.GOLD_DARK,
                              text_color=colors.TEXT)
        tabs.pack(fill="both", expand=True)
        tabs.add("فاتورة شراء")
        tabs.add("أوامر الشراء")
        tabs.add("السجل")
        tabs.add("الموردون")
        self._build_new_tab(tabs.tab("فاتورة شراء"))
        self._build_po_tab(tabs.tab("أوامر الشراء"))
        self._build_history_tab(tabs.tab("السجل"))
        self._build_suppliers_tab(tabs.tab("الموردون"))
        self.refresh_all()

    def _build_po_tab(self, tab):
        ctk.CTkLabel(tab, text="أوامر الشراء للموردين: إنشاء، استلام كامل أو جزئي، إلغاء.",
                     font=typography.BODY, text_color=colors.MUTED).pack(anchor="e", pady=(16, 8), padx=8)
        ctk.CTkButton(tab, text="فتح أوامر الشراء", command=self._po_window,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold"), width=200).pack(pady=4)

    def _po_window(self) -> None:
        from modules.purchases.po_window import open_po_window
        open_po_window(self, on_done=lambda: (self.refresh_all(), self.controller.refresh()))

    # ---------- فاتورة شراء ----------
    def _build_new_tab(self, tab):
        form = ctk.CTkFrame(tab, fg_color=colors.PANEL2, corner_radius=10)
        form.pack(fill="x", padx=6, pady=6)

        self.supplier_menu = ctk.CTkOptionMenu(form, values=["بدون مورد"],
                                               font=typography.BODY,
                                               dropdown_font=typography.BODY)
        self.supplier_menu.pack(side="right", padx=4, pady=8)
        ctk.CTkLabel(form, text="المورد:", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")

        row2 = ctk.CTkFrame(tab, fg_color=colors.PANEL2, corner_radius=10)
        row2.pack(fill="x", padx=6, pady=(0, 6))
        ctk.CTkButton(row2, text="أضف للفاتورة", command=self._add_line,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(12, "bold"), width=110).pack(side="right",
                                                                        padx=4, pady=8)
        self.qty_entry = ctk.CTkEntry(row2, width=70, justify="center",
                                      font=typography.BODY)
        self.qty_entry.insert(0, "1")
        self.qty_entry.pack(side="right", padx=4)
        ctk.CTkLabel(row2, text="الكمية", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")
        self.cost_entry = ctk.CTkEntry(row2, width=90, justify="center",
                                       font=typography.BODY)
        self.cost_entry.pack(side="right", padx=4)
        ctk.CTkLabel(row2, text="التكلفة", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")
        self.category_menu = ctk.CTkOptionMenu(row2, values=["-"], width=130,
                                               font=typography.BODY,
                                               dropdown_font=typography.BODY,
                                               command=self._category_chosen)
        self.category_menu.pack(side="right", padx=4)
        ctk.CTkLabel(row2, text="القسم", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")
        self.product_menu = ctk.CTkOptionMenu(row2, values=["-"], width=220,
                                              font=typography.BODY,
                                              dropdown_font=typography.BODY,
                                              command=self._product_chosen)
        self.product_menu.pack(side="right", padx=4)
        ctk.CTkLabel(row2, text="الصنف", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")

        self.lines_table = DataTable(tab, [("name", "الصنف"), ("qty", "الكمية"),
                                           ("cost", "التكلفة"), ("total", "الإجمالي")],
                                     on_row_click=self._remove_line)
        self.lines_table.pack(fill="both", expand=True, padx=6, pady=6)

        bottom = ctk.CTkFrame(tab, fg_color="transparent")
        bottom.pack(fill="x", padx=6, pady=(0, 6))
        ctk.CTkButton(bottom, text="حفظ فاتورة الشراء", command=self._save,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(14, "bold"), height=40).pack(side="left")
        self.notes_entry = ctk.CTkEntry(bottom, width=200, font=typography.BODY,
                                        placeholder_text="ملاحظات")
        self.notes_entry.pack(side="left", padx=6)
        self._pay_labels = {"نقدي": "cash", "بطاقة": "card", "محفظة": "wallet"}
        self.pay_menu = ctk.CTkOptionMenu(bottom, values=list(self._pay_labels),
                                          width=100, font=typography.BODY,
                                          dropdown_font=typography.BODY,
                                          fg_color=colors.PANEL2,
                                          button_color=colors.GOLD2)
        self.pay_menu.set("نقدي")
        self.pay_menu.pack(side="left", padx=6)
        ctk.CTkLabel(bottom, text="طريقة الدفع:", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="left")
        self.paid_entry = ctk.CTkEntry(bottom, width=90, justify="center",
                                       font=typography.BODY)
        self.paid_entry.pack(side="left", padx=2)
        ctk.CTkLabel(bottom, text="المدفوع:", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="left")
        self.total_label = ctk.CTkLabel(bottom, text="الإجمالي: 0.000",
                                        font=typography.font(16, "bold"),
                                        text_color=colors.GOLD)
        self.total_label.pack(side="right")

    def _category_chosen(self, value):
        """يعرض أصناف القسم المختار فقط في قائمة الأصناف."""
        names = [p["name"] for p in self._products
                 if (p.get("category_name") or "عام") == value]
        self.product_menu.configure(values=names or ["-"])
        self.product_menu.set(names[0] if names else "-")
        self._product_chosen(None)

    def _product_chosen(self, _value):
        product = self._current_product()
        if product:
            self.cost_entry.delete(0, "end")
            self.cost_entry.insert(0, f"{product['cost']:g}")

    def _current_product(self):
        name = self.product_menu.get()
        for p in self._products:
            if p["name"] == name:
                return p
        return None

    def _add_line(self):
        product = self._current_product()
        if not product:
            dialogs.show_error(self, "اختر صنفاً")
            return
        try:
            qty = float(self.qty_entry.get() or 0)
            cost = to_m(self.cost_entry.get() or "0")
        except ValueError:
            dialogs.show_error(self, "الكمية أو التكلفة غير صحيحة")
            return
        if qty <= 0 or cost < 0:
            dialogs.show_error(self, "الكمية لازم تكون أكبر من صفر")
            return
        self.lines.append({"product_id": product["id"], "name": product["name"],
                           "qty": qty, "cost": cost})
        self._render_lines()

    def _remove_line(self, row):
        for i, l in enumerate(self.lines):
            if (l["name"] == row["name"] and f"{l['qty']:g}" == row["qty"]
                    and fmt_plain(l['cost']) == row["cost"]):
                del self.lines[i]
                break
        self._render_lines()

    def _render_lines(self):
        self.lines_table.set_rows([
            {"name": l["name"], "qty": f"{l['qty']:g}", "cost": fmt_plain(l['cost']),
             "total": fmt_plain(mul_qty(l['cost'], l['qty']))} for l in self.lines])
        total = sum(mul_qty(l["cost"], l["qty"]) for l in self.lines)
        self.total_label.configure(text=f"الإجمالي: {fmt_plain(total)}")

    def _save(self):
        if not self.lines:
            dialogs.show_error(self, "فاتورة الشراء بدون أصناف")
            return
        try:
            paid = to_m(self.paid_entry.get() or "0")
        except ValueError:
            dialogs.show_error(self, "المبلغ المدفوع غير صحيح")
            return
        supplier_id = None
        sname = self.supplier_menu.get()
        for s in self._suppliers:
            if s["name"] == sname:
                supplier_id = s["id"]
                break
        try:
            _pid, pno = purchase_logic.create_purchase(
                Session.user(), self.lines, supplier_id=supplier_id,
                paid=paid, notes=self.notes_entry.get(),
                pay_method=self._pay_labels.get(self.pay_menu.get(), "cash"))
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self.lines = []
        self.paid_entry.delete(0, "end")
        self.notes_entry.delete(0, "end")
        self._render_lines()
        self.refresh_all()
        dialogs.show_info(self, f"انحفظت فاتورة الشراء رقم {pno} وارتفع المخزون")

    # ---------- السجل ----------
    def _build_history_tab(self, tab):
        self.history_table = DataTable(
            tab, [("purchase_no", "رقم"), ("supplier_name", "المورد"),
                  ("total", "الإجمالي"), ("paid", "المدفوع"),
                  ("status", "الحالة"), ("created_at", "التاريخ")],
            on_row_click=self._show_details)
        self.history_table.pack(fill="both", expand=True, padx=6, pady=6)

    def _show_details(self, row):
        data = purchase_details(row["id"])
        if not data:
            return
        purchase, items = data["purchase"], data["items"]
        win = ctk.CTkToplevel(self)
        win.title(f"فاتورة شراء رقم {purchase['purchase_no']}")
        win.configure(fg_color=colors.PANEL)
        win.geometry("520x480")
        win.transient(self.winfo_toplevel())
        info = (f"المورد: {purchase.get('supplier_name') or 'بدون'}\n"
                f"التاريخ: {purchase['created_at']}\n"
                f"الإجمالي: {fmt_money(purchase['total'])} — المدفوع: {fmt_money(purchase['paid'])}\n"
                f"الحالة: {'ملغاة' if purchase['status'] == 'cancelled' else 'مستلمة'}")
        ctk.CTkLabel(win, text=info, font=typography.BODY, text_color=colors.TEXT,
                     justify="right").pack(anchor="e", padx=16, pady=(16, 4))
        table = DataTable(win, [("name", "الصنف"), ("qty", "الكمية"),
                                ("cost", "التكلفة"), ("line_total", "الإجمالي")])
        table.pack(fill="both", expand=True, padx=16, pady=8)
        table.set_rows([{**i, "qty": f"{i['qty']:g}", "cost": fmt_plain(i['cost']),
                         "line_total": fmt_plain(i['line_total'])} for i in items])
        if purchase["status"] == "received":
            def cancel():
                if not dialogs.ask_yes_no(win, "إلغاء الفاتورة يرجع كمياتها من المخزون. متابعة؟"):
                    return
                try:
                    purchase_logic.cancel_purchase(Session.user(), purchase["id"])
                except GPOSError as exc:
                    dialogs.show_error(win, str(exc))
                    return
                win.destroy()
                self.refresh_all()
                dialogs.show_info(self, "ألغيت الفاتورة ورجعت كمياتها من المخزون")

            ctk.CTkButton(win, text="إلغاء الفاتورة", command=cancel,
                          fg_color=colors.RED, hover_color=colors.RED_DARK,
                          text_color=colors.TEXT,
                          font=typography.font(12, "bold")).pack(pady=(0, 14))

    # ---------- الموردون ----------
    def _build_suppliers_tab(self, tab):
        form = ctk.CTkFrame(tab, fg_color=colors.PANEL2, corner_radius=10)
        form.pack(fill="x", padx=6, pady=6)
        self.sup_id = None
        self.sup_name = ctk.CTkEntry(form, placeholder_text="اسم المورد",
                                     font=typography.BODY, justify="right")
        self.sup_name.pack(side="right", padx=4, pady=8)
        self.sup_phone = PhoneField(form)
        self.sup_phone.pack(side="right", padx=4)
        self.sup_company = ctk.CTkEntry(form, placeholder_text="الشركة", width=140,
                                        font=typography.BODY, justify="right")
        self.sup_company.pack(side="right", padx=4)
        ctk.CTkButton(form, text="حفظ المورد", command=self._save_supplier,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(12, "bold"), width=100).pack(side="left", padx=4)
        ctk.CTkButton(form, text="جديد", command=self._clear_supplier_form,
                      fg_color=colors.PANEL, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.SMALL,
                      width=60).pack(side="left")

        self.suppliers_table = DataTable(
            tab, [("name", "الاسم"), ("phone", "الهاتف"), ("company", "الشركة"),
                  ("due", "المستحق له")], on_row_click=self._pick_supplier)
        self.suppliers_table.pack(fill="both", expand=True, padx=6, pady=6)

    def _clear_supplier_form(self):
        self.sup_id = None
        for e in (self.sup_name, self.sup_company):
            e.delete(0, "end")
        self.sup_phone.clear()

    def _pick_supplier(self, row):
        self.sup_id = row["id"]
        self.sup_name.delete(0, "end")
        self.sup_name.insert(0, row["name"])
        self.sup_phone.set(row.get("phone") or "")
        self.sup_company.delete(0, "end")
        self.sup_company.insert(0, row.get("company") or "")

    def _save_supplier(self):
        try:
            phone = self.sup_phone.get()
            if self.sup_id:
                supplier_logic.update_supplier(Session.user(), self.sup_id,
                                               self.sup_name.get(), phone,
                                               self.sup_company.get())
            else:
                supplier_logic.add_supplier(Session.user(), self.sup_name.get(),
                                            phone, self.sup_company.get())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self._clear_supplier_form()
        self.refresh_all()

    # ---------- تحديث ----------
    def refresh_all(self):
        self._suppliers = supplier_logic.list_suppliers(active_only=True)
        self.supplier_menu.configure(
            values=["بدون مورد"] + [s["name"] for s in self._suppliers])
        self._products = product_manager.list_products()
        cats = sorted({(p.get("category_name") or "عام") for p in self._products})
        self.category_menu.configure(values=cats or ["-"])
        cur = self.category_menu.get()
        if cur not in cats:
            self.category_menu.set(cats[0] if cats else "-")
        self._category_chosen(self.category_menu.get())
        self.history_table.set_rows([
            {**p, "supplier_name": p.get("supplier_name") or "بدون",
             "total": fmt_plain(p['total']), "paid": fmt_plain(p['paid']),
             "status": "ملغاة" if p["status"] == "cancelled" else "مستلمة"}
            for p in list_purchases()])
        self.suppliers_table.set_rows([
            {**s, "due": fmt_plain(supplier_balance(s['id']))}
            for s in supplier_logic.list_suppliers()])
