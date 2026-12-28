# -*- coding: utf-8 -*-
"""شاشة نقطة البيع."""
import customtkinter as ctk

from config import fmt_money, INVOICES_DIR
from core.money import fmt_plain, mul_qty, to_m
from core.exceptions import GPOSError, NeedsApproval
from core.session import Session
from database.db_initializer import get_setting
from modules.inventory import product_manager
from modules.inventory.barcode import scan
from modules.inventory.categories import list_categories
from modules.sales.cart import Cart
from modules.customers.customers import list_customers
from core.tax import compute_tax, total_with_tax
from modules.sales.checkout import get_sale_with_items, process_sale, undo_last_invoice
from modules.sales.refund_window import open_refund_window
from modules.settings import wallet_services
from services import backup_service, print_service
from services.invoice_generator import render_receipt_text, save_receipt_text
from ui.components import dialogs
from ui.styles import colors, typography


class SalesPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.cart = Cart()
        self._category_filter = "الكل"

        # أعلى: بحث/باركود + فلتر التصنيف
        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 8))
        self.barcode_entry = ctk.CTkEntry(top, placeholder_text="امسح باركود أو اكتب اسم صنف واضغط Enter",
                                          justify="right", font=typography.BODY, width=320)
        self.barcode_entry.pack(side="right")
        self.barcode_entry.bind("<Return>", lambda e: self._on_scan())
        ctk.CTkButton(top, text="📷", width=36, command=self._camera_scan,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=4)
        cats = ["الكل"] + [c["name"] for c in list_categories()]
        self.cat_menu = ctk.CTkOptionMenu(
            top, values=cats, command=self._set_category,
            fg_color=colors.PANEL2, button_color=colors.GOLD2,
            button_hover_color=colors.GOLD_DARK, text_color=colors.TEXT,
            font=typography.BODY, dropdown_font=typography.BODY)
        self.cat_menu.set("الكل")
        self.cat_menu.pack(side="left")

        for txt, cmd in (("⏸ تعليق الفاتورة", self._hold_cart), ("📥 المعلّقة", self._held_list),
                         ("↩ استرجاع فاتورة", self._refund_picker), ("↩ إلغاء آخر فاتورة", self._undo_last), ("💾 نسخة احتياطية", self._quick_backup), ("🗃 جلسة كاش", self._session_window), ("📦 طلبات", self._fulfillment_window), ("＋ مبلغ حر", self._open_amount)):
            ctk.CTkButton(top, text=txt, command=cmd, width=130, fg_color=colors.PANEL2,
                          hover_color=colors.LINE, text_color=colors.TEXT,
                          font=typography.SMALL).pack(side="right", padx=4)
        # نبض اليوم: أرقام المالك في سطر واحد (مبيعات اليوم، الكاش، الديون، النواقص)
        self.pulse_label = ctk.CTkLabel(self, text="", font=typography.SMALL,
                                        text_color=colors.GOLD, anchor="e", justify="right")
        self.pulse_label.pack(fill="x", pady=(2, 0))
        self.low_banner = ctk.CTkLabel(self, text="", font=typography.SMALL, text_color=colors.RED,
                                       anchor="e")
        self.low_banner.pack(fill="x")

        body = ctk.CTkFrame(self, fg_color="transparent")
        body.pack(fill="both", expand=True)

        # يمين: شبكة الأصناف
        self.products_area = ctk.CTkScrollableFrame(body, fg_color=colors.PANEL,
                                                    corner_radius=12)
        self.products_area.pack(side="right", fill="both", expand=True, padx=(8, 0))

        # يسار: السلة
        cart_frame = ctk.CTkFrame(body, fg_color=colors.PANEL, corner_radius=12,
                                  border_color=colors.LINE, border_width=1, width=340)
        cart_frame.pack(side="left", fill="y")
        cart_frame.pack_propagate(False)
        ctk.CTkLabel(cart_frame, text="الفاتورة الحالية", font=typography.HEADING,
                     text_color=colors.GOLD).pack(pady=(12, 4))
        self.cart_lines = ctk.CTkScrollableFrame(cart_frame, fg_color=colors.PANEL2,
                                                 corner_radius=8)
        self.cart_lines.pack(fill="both", expand=True, padx=10, pady=4)

        totals = ctk.CTkFrame(cart_frame, fg_color="transparent")
        totals.pack(fill="x", padx=10, pady=4)
        cust_row = ctk.CTkFrame(totals, fg_color="transparent")
        cust_row.pack(fill="x", padx=10, pady=(8, 0))
        self._customers = []
        self.customer_menu = ctk.CTkOptionMenu(cust_row, values=["بدون عميل"],
                                               font=typography.BODY,
                                               dropdown_font=typography.BODY, width=170)
        self.customer_menu.pack(side="right")
        ctk.CTkLabel(cust_row, text="العميل:", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right", padx=(0, 4))

        # اسم وهاتف الزبون لهذي الفاتورة بس (اختياري): الهاتف يفتح واتساب
        # الزبون بالفاتورة، والاسم يطلع في الإيصال.
        contact_row = ctk.CTkFrame(totals, fg_color="transparent")
        contact_row.pack(fill="x", padx=10, pady=(4, 0))
        self.customer_phone_entry = ctk.CTkEntry(
            contact_row, placeholder_text="رقم الهاتف (للواتساب)", width=150,
            font=typography.SMALL)
        self.customer_phone_entry.pack(side="right", padx=(6, 0))
        self.customer_name_entry = ctk.CTkEntry(
            contact_row, placeholder_text="اسم الزبون (اختياري)", width=150,
            font=typography.SMALL)
        self.customer_name_entry.pack(side="right")
        self.customer_wa_entry = ctk.CTkEntry(
            contact_row, placeholder_text="حساب واتساب (اختياري)", width=140,
            font=typography.SMALL)
        self.customer_wa_entry.pack(side="right", padx=(6, 0))

        self.sub_label = ctk.CTkLabel(totals, text="المجموع: 0.000", font=typography.BODY,
                                      text_color=colors.TEXT)
        self.sub_label.pack(anchor="e")
        disc_row = ctk.CTkFrame(totals, fg_color="transparent")
        disc_row.pack(fill="x", pady=2)
        ctk.CTkLabel(disc_row, text="خصم (د.ل)", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right")
        self.discount_entry = ctk.CTkEntry(disc_row, width=90, justify="center",
                                           font=typography.BODY)
        self.discount_entry.insert(0, "0")
        self.discount_entry.pack(side="left")
        self.discount_entry.bind("<KeyRelease>", lambda e: self._render_cart())
        self.tax_label = ctk.CTkLabel(totals, text="", font=typography.SMALL, text_color=colors.MUTED)
        self.tax_label.pack(anchor="e")
        self.total_label = ctk.CTkLabel(totals, text="الإجمالي: 0.000",
                                        font=typography.font(17, "bold"),
                                        text_color=colors.GOLD)
        self.total_label.pack(anchor="e", pady=(2, 4))

        pay = ctk.CTkFrame(cart_frame, fg_color="transparent")
        pay.pack(fill="x", padx=10, pady=(0, 4))
        ctk.CTkButton(pay, text="كاش", command=lambda: self._checkout("cash"),
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT, font=typography.font(15, "bold"),
                      height=44).pack(side="right", fill="x", expand=True, padx=3)
        ctk.CTkButton(pay, text="بطاقة", command=lambda: self._checkout("card"),
                      fg_color=colors.BLUE, hover_color="#4a86c0",
                      text_color=colors._contrast_text(colors.BLUE), font=typography.font(15, "bold"),
                      height=44).pack(side="right", fill="x", expand=True, padx=3)
        ctk.CTkButton(pay, text="محفظة", command=lambda: self._checkout("wallet"),
                      fg_color="#7a4fc0", hover_color="#6a40b0",
                      text_color="#ffffff", font=typography.font(15, "bold"),
                      height=44).pack(side="right", fill="x", expand=True, padx=3)
        ctk.CTkButton(pay, text="هدية", command=lambda: self._checkout("gift"),
                      fg_color="#c05a8a", hover_color="#a84a78",
                      text_color="#ffffff", font=typography.font(15, "bold"),
                      height=44).pack(side="right", fill="x", expand=True, padx=3)
        ctk.CTkButton(pay, text="آجل", command=lambda: self._checkout("credit"),
                      fg_color="#8a6d1f", hover_color="#6d5618",
                      text_color="#ffffff", font=typography.font(15, "bold"),
                      height=44).pack(side="right", fill="x", expand=True, padx=3)
        # نوع التسليم
        ff = ctk.CTkFrame(cart_frame, fg_color="transparent")
        ff.pack(fill="x", padx=10, pady=(0, 4))
        ctk.CTkLabel(ff, text="التسليم:", font=typography.SMALL,
                     text_color=colors.MUTED).pack(side="right", padx=(0, 4))
        self.fulfillment_menu = ctk.CTkOptionMenu(
            ff, values=["فوري", "استلام لاحق", "توصيل"],
            font=typography.SMALL, dropdown_font=typography.SMALL, width=130,
            fg_color=colors.PANEL2, button_color=colors.GOLD2,
            button_hover_color=colors.GOLD_DARK, text_color=colors.TEXT)
        self.fulfillment_menu.set("فوري")
        self.fulfillment_menu.pack(side="left")
        ctk.CTkButton(cart_frame, text="إفراغ السلة", command=self._clear_cart,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.MUTED, font=typography.SMALL).pack(pady=(0, 10))

        self._render_products()
        self._refresh_customers()
        self._render_cart()
        self._refresh_pulse()
        self.after(300, self.barcode_entry.focus_set)

    # ---------- الأصناف ----------
    def _set_category(self, value: str) -> None:
        self._category_filter = value
        self._render_products()

    def _refresh_customers(self) -> None:
        current = self.customer_menu.get()
        self._customers = list_customers(active_only=True)
        names = [c["name"] for c in self._customers]
        self.customer_menu.configure(values=["بدون عميل"] + names)
        if current in names:
            self.customer_menu.set(current)
        else:
            self.customer_menu.set("بدون عميل")

    def _render_products(self) -> None:
        for w in self.products_area.winfo_children():
            w.destroy()
        products = [p for p in product_manager.list_products() if p.get("is_available", 1)]
        products.sort(key=lambda p: 0 if p.get("is_favorite") else 1)
        low_items = product_manager.low_stock_items()
        self.low_banner.configure(
            text=("⚠ مخزون منخفض: " + "، ".join(p["name"] for p in low_items[:6])) if low_items else "")
        if self._category_filter != "الكل":
            products = [p for p in products if (p.get("category_name") or "") == self._category_filter]
        if not products:
            ctk.CTkLabel(self.products_area,
                         text="لا أصناف بعد — أضفها من شاشة المخزون",
                         font=typography.BODY, text_color=colors.MUTED).pack(pady=30)
            return
        try:
            threshold = float(get_setting("low_stock_threshold", "5") or 5)
        except ValueError:
            threshold = 5
        cols = 4
        for i, p in enumerate(products):
            low = p["track_stock"] and p["stock"] <= threshold
            out = p["track_stock"] and p["stock"] <= 0
            text = f"{p['name']}\n{fmt_money(p['price'])}"
            if p["track_stock"]:
                text += f"\nالمخزون: {p['stock']:g}"
            img = self._tile_image(p)
            btn = ctk.CTkButton(
                self.products_area, text=text, image=img, compound="top",
                command=lambda prod=p: self._add(prod),
                fg_color=colors.PANEL2 if not out else colors.PANEL,
                hover_color=colors.LINE,
                text_color=colors.TEXT if not low else colors.RED,
                border_color=colors.RED if low else colors.LINE, border_width=1,
                font=typography.font(12), height=74 if img is None else 120, corner_radius=10)
            btn.grid(row=i // cols, column=(cols - 1) - (i % cols), padx=5, pady=5,
                     sticky="nsew")
        for c in range(cols):
            self.products_area.grid_columnconfigure(c, weight=1)

    _img_cache = {}

    def _tile_image(self, p):
        blob = p.get("image")
        if not blob:
            return None
        key = (p["id"], len(blob))
        if key not in self._img_cache:
            try:
                import io
                from PIL import Image
                im = Image.open(io.BytesIO(blob)).convert("RGB")
                self._img_cache[key] = ctk.CTkImage(light_image=im, dark_image=im, size=(52, 52))
            except Exception:
                self._img_cache[key] = None
        return self._img_cache[key]

    def _on_scan(self) -> None:
        text = self.barcode_entry.get().strip()
        self.barcode_entry.focus_set()
        if not text:
            return
        if self._try_scale_barcode(text):
            self.barcode_entry.delete(0, "end")
            return
        product = scan(text)
        if product is None:
            matches = product_manager.search_products(text, sellable_only=True)
            product = matches[0] if matches else None
        if product is None:
            dialogs.show_error(self, f"لا يوجد صنف مطابق: {text}")
        else:
            self._add(product)
        self.barcode_entry.delete(0, "end")

    def _try_scale_barcode(self, text: str) -> bool:
        """باركود ميزان (بادئة داخلية + كود صنف + وزن): يضيف الصنف بوزنه."""
        from core.scale import find_scale_product, parse_scale_barcode
        from database.db_connector import get_connection
        prefix = get_setting("scale_prefix", "21") or "21"
        parsed = parse_scale_barcode(text, prefix=prefix)
        if parsed is None:
            return False
        item_code, kg = parsed
        row = find_scale_product(get_connection(), item_code)
        if row is None:
            dialogs.show_error(self, f"لا يوجد صنف وزني بكود: {item_code}")
            return True
        product = dict(row)
        self.cart.add(product, qty=kg)
        self._render_cart()
        return True

    def _session_window(self) -> None:
        from modules.sales.session_window import open_session_window
        open_session_window(self, on_done=self.controller.refresh)

    def _fulfillment_window(self) -> None:
        from modules.sales.checkout import list_open_fulfillment
        rows = list_open_fulfillment()
        win = ctk.CTkToplevel(self)
        win.title("طلبات الاستلام والتوصيل")
        win.configure(fg_color=colors.PANEL)
        win.geometry("520x420")
        win.transient(self.winfo_toplevel())
        if not rows:
            ctk.CTkLabel(win, text="لا توجد طلبات معلّقة", font=typography.BODY,
                         text_color=colors.MUTED).pack(pady=30)
            return
        body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
        body.pack(fill="both", expand=True, padx=12, pady=12)
        kind = {"pickup": "استلام", "delivery": "توصيل"}
        for r in rows:
            line = ctk.CTkFrame(body, fg_color="transparent")
            line.pack(fill="x", pady=3)
            ctk.CTkLabel(line, text=f"فاتورة {r['invoice_no']} · {kind.get(r['fulfillment'], r['fulfillment'])}"
                                    f" · {fmt_money(r['total'])} · {r['fulfillment_status'] or 'معلق'}",
                         font=typography.SMALL, text_color=colors.TEXT, anchor="e").pack(side="right", fill="x", expand=True)
            for lbl, st in (("جاهز", "ready"), ("تم", "done")):
                ctk.CTkButton(line, text=lbl, width=52, height=26,
                              command=lambda sid=r["id"], s=st, w=win: self._fulfill_set(sid, s, w),
                              fg_color=colors.PANEL, hover_color=colors.LINE,
                              text_color=colors.GOLD, font=typography.SMALL).pack(side="left", padx=2)

    def _fulfill_set(self, sale_id: int, status: str, win) -> None:
        from modules.sales.checkout import set_fulfillment_status
        try:
            set_fulfillment_status(Session.user(), sale_id, status)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        win.destroy()
        self._fulfillment_window()

    def _camera_scan(self) -> None:
        from modules.sales.barcode_camera import open_camera_scanner

        def on_scan(code: str) -> None:
            product = scan(code)
            if product is not None:
                self._add(product)
        open_camera_scanner(self, on_scan)

    # ---------- السلة ----------
    def _add(self, product) -> None:
        self.cart.add(product)
        self._render_cart()

    def _clear_cart(self) -> None:
        self.cart.clear()
        self.discount_entry.delete(0, "end")
        self.discount_entry.insert(0, "0")
        self._render_cart()

    def _selected_customer_id(self):
        name = self.customer_menu.get()
        for c in self._customers:
            if c["name"] == name:
                return c["id"]
        return None

    def _discount(self) -> int:
        """الخصم بالملّيم الصحيح من خانة الدينار."""
        try:
            return max(0, to_m(self.discount_entry.get() or "0"))
        except ValueError:
            return 0

    def _render_cart(self) -> None:
        for w in self.cart_lines.winfo_children():
            w.destroy()
        if len(self.cart) == 0:
            ctk.CTkLabel(self.cart_lines, text="اضغط على صنف لإضافته",
                         font=typography.SMALL, text_color=colors.MUTED).pack(pady=16)
        for line in self.cart.lines:
            row = ctk.CTkFrame(self.cart_lines, fg_color="transparent")
            row.pack(fill="x", pady=2)
            ctk.CTkLabel(row, text=line["name"], font=typography.SMALL,
                         text_color=colors.TEXT, anchor="e").pack(side="right", fill="x",
                                                                  expand=True)
            ctk.CTkLabel(row, text=fmt_plain(mul_qty(line['price'], line['qty'])),
                         font=typography.SMALL, text_color=colors.GOLD).pack(side="left", padx=4)
            ctl = ctk.CTkFrame(row, fg_color="transparent")
            ctl.pack(side="left")
            for txt, delta in (("+", 1), ("−", -1)):
                ctk.CTkButton(ctl, text=txt, width=26, height=26,
                              command=lambda pid=line["product_id"], d=delta: self._bump(pid, d),
                              fg_color=colors.PANEL, hover_color=colors.LINE,
                              text_color=colors.GOLD, font=typography.BODY).pack(
                    side="right", padx=1)
            ctk.CTkLabel(ctl, text=f"{line['qty']:g}", font=typography.SMALL,
                         text_color=colors.TEXT, width=28).pack(side="right")
            ctk.CTkButton(ctl, text="📝" if not line.get("note") else "✎", width=26, height=26,
                          command=lambda pid=line["product_id"]: self._note(pid),
                          fg_color=colors.PANEL, hover_color=colors.LINE,
                          font=typography.SMALL).pack(side="right", padx=1)
            if line.get("note"):
                ctk.CTkLabel(self.cart_lines, text="  ↳ " + line["note"], font=typography.SMALL,
                             text_color=colors.MUTED, anchor="e").pack(fill="x")
        self.sub_label.configure(text=f"المجموع: {fmt_money(self.cart.subtotal())}")
        net = self.cart.total(self._discount())
        tax, incl, rate = self._tax_for(net)
        self.tax_label.configure(text=(f"الضريبة {rate:g}%{' (شاملة)' if incl else ''}: {fmt_money(tax)}") if tax else "")
        self.total_label.configure(text=f"الإجمالي: {fmt_money(total_with_tax(net, tax, incl))}")

    def _tax_for(self, net: int):
        if get_setting("tax_enabled", "0") != "1":
            return 0, False, 0.0
        try:
            rate = float(get_setting("tax_rate", "0") or 0)
        except ValueError:
            rate = 0.0
        incl = get_setting("tax_included", "0") == "1"
        return compute_tax(net, rate, incl), incl, rate

    def _note(self, product_id: int) -> None:
        ans = dialogs.ask_fields(self, "ملاحظة على الصنف", [{"key": "n", "label": "الملاحظة (مثال: بدون سكر)"}])
        if ans is not None:
            self.cart.set_note(product_id, ans.get("n", ""))
            self._render_cart()

    def _open_amount(self) -> None:
        """سطر مبلغ حر: سعر يُكتب وقت البيع (خدمة/طلب خاص بدون صنف بالمخزون)."""
        ans = dialogs.ask_fields(self, "مبلغ حر", [
            {"key": "amt", "label": "المبلغ (د.ل)"},
            {"key": "note", "label": "الوصف (اختياري): توصيل، طلب خاص...", "value": ""}])
        if not ans or not (ans.get("amt") or "").strip():
            return
        try:
            price = to_m(ans["amt"])
            self.cart.add_open(price, ans.get("note") or "")
        except (ValueError, GPOSError):
            dialogs.show_error(self, "مبلغ غير صحيح")
            return
        self._render_cart()

    def _undo_last(self) -> None:
        if not dialogs.ask_yes_no(self, "إلغاء آخر فاتورة وإرجاع المخزون؟"):
            return
        approver = ""
        while True:
            try:
                n = undo_last_invoice(Session.user(), approver)
                break
            except NeedsApproval as exc:
                ans = dialogs.ask_fields(self, "موافقة المدير", [
                    {"key": "pw", "label": str(exc) + "\nكلمة سر المدير", "password": True}])
                if not ans or not ans.get("pw"):
                    return
                approver = ans["pw"]
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                return
        self._render_products()
        self.controller.refresh()
        dialogs.show_info(self, f"تم إلغاء الفاتورة رقم {n}")

    def _quick_backup(self) -> None:
        try:
            path = backup_service.create_backup()
            dialogs.show_info(self, f"تمت النسخة الاحتياطية:\n{path}")
        except Exception as exc:
            dialogs.show_error(self, f"فشل النسخ الاحتياطي: {exc}")

    def _bump(self, product_id: int, delta: int) -> None:
        for line in self.cart.lines:
            if line["product_id"] == product_id:
                self.cart.set_qty(product_id, line["qty"] + delta)
                break
        self._render_cart()

    # ---------- البيع ----------
    def _refresh_pulse(self) -> None:
        """يحدّث سطر نبض اليوم بدون تعطيل الشاشة لو صار خطأ."""
        try:
            from services import day_pulse
            self.pulse_label.configure(text=day_pulse.line())
        except Exception:
            self.pulse_label.configure(text="")

    def _hold_cart(self) -> None:
        """تعليق السلة الحالية (زبون رجع يكمل بعدين)."""
        from modules.sales import held_carts
        if len(self.cart) == 0:
            dialogs.show_error(self, "السلة فاضية، ما فيه شي نعلّقه")
            return
        ans = dialogs.ask_fields(self, "تعليق الفاتورة", [
            {"key": "label", "label": "اسم أو ملاحظة للفاتورة المعلّقة (اختياري)"}])
        if ans is None:
            return
        try:
            held_carts.hold(Session.user(), self.cart, self._selected_customer_id(),
                            ans.get("label") or "")
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self._clear_cart()
        self._refresh_pulse()
        dialogs.show_info(self, "انعلّقت الفاتورة. ترجعها من زر (المعلّقة)")

    def _held_list(self) -> None:
        """قائمة الفواتير المعلّقة: استرجاع أو حذف."""
        from modules.sales import held_carts
        rows = held_carts.list_held()
        if not rows:
            dialogs.show_info(self, "ما فيه فواتير معلّقة")
            return
        labels = [f"#{r['id']} · {r['total'] / 1000:g} د.ل · {r['items']} صنف"
                  + (f" · {r['label']}" if r["label"] else "")
                  + (f" · {r['customer_name']}" if r["customer_name"] else "")
                  + f" · {r['created_at'][:16]}" for r in rows]
        choice = dialogs.ask_choice(self, "الفواتير المعلّقة (اختر للاسترجاع)", labels)
        if not choice:
            return
        row = rows[labels.index(choice)]
        if len(self.cart) > 0 and not dialogs.ask_yes_no(
                self, "السلة الحالية فيها أصناف، بتنستبدل بالفاتورة المعلّقة. نكمل؟"):
            return
        try:
            held_carts.load_into(Session.user(), row["id"], self.cart)
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        self._render_cart()
        self._refresh_pulse()
        dialogs.show_info(self, "رجعت الفاتورة المعلّقة للسلة")

    def _refund_picker(self) -> None:
        open_refund_window(self, on_done=lambda: (self._render_products(), self.controller.refresh()))

    def _checkout(self, method: str) -> None:
        service = ""
        gift_code = ""
        if method == "wallet":
            names = [w["name"] for w in wallet_services.list_services()]
            service = dialogs.ask_choice(self, "اختر خدمة المحفظة", names)
            if not service:
                return
        if method == "gift":
            ans = dialogs.ask_fields(self, "بطاقة هدية", [{"key": "code", "label": "كود البطاقة"}])
            if not ans or not (ans.get("code") or "").strip():
                return
            gift_code = ans["code"].strip()
        fmap = {"فوري": "none", "استلام لاحق": "pickup", "توصيل": "delivery"}
        fulfillment = fmap.get(self.fulfillment_menu.get(), "none")
        delivery_fee = 0
        if fulfillment == "delivery":
            ans = dialogs.ask_fields(self, "رسوم التوصيل", [
                {"key": "fee", "label": "رسوم التوصيل (د.ل)", "value": "0"}])
            if ans is None:
                return
            try:
                delivery_fee = max(0, to_m(ans.get("fee") or "0"))
            except ValueError:
                dialogs.show_error(self, "رسوم التوصيل غير صحيحة")
                return
        cid = self._selected_customer_id()
        # اسم/هاتف مكتوب بالسلة بدون زبون محفوظ: نضيفه لقائمة الزبائن عشان
        # الفاتورة والواتساب يلاقونه بعدين.
        typed_name = (self.customer_name_entry.get() or "").strip()
        typed_phone = (self.customer_phone_entry.get() or "").strip()
        typed_wa = (self.customer_wa_entry.get() or "").strip()
        if not cid and (typed_name or typed_phone or typed_wa):
            try:
                from modules.customers.customers import resolve_or_create
                cid = resolve_or_create(Session.user(), typed_name, typed_phone, typed_wa)
                self._refresh_customers()
            except Exception:
                pass
        deposit_m = 0
        if method == "credit" and not cid:
            dialogs.show_error(self, "الآجل يحتاج اختيار الزبون من قائمة العميل أولاً")
            return
        if method == "credit" and cid:
            ans = dialogs.ask_fields(self, "عربون (دفعة مقدمة)", [
                {"key": "dep", "label": "المبلغ المدفوع الآن من الفاتورة (د.ل، 0 = بدون)", "value": "0"}])
            if ans is None:
                return
            try:
                deposit_m = max(0, to_m(ans.get("dep") or "0"))
            except ValueError:
                dialogs.show_error(self, "مبلغ العربون غير صحيح")
                return
        points = 0.0
        if cid:
            from modules.customers import loyalty
            have = loyalty.balance(cid)
            if have > 0:
                ans = dialogs.ask_fields(self, "نقاط الولاء", [
                    {"key": "pts", "label": f"رصيد الزبون {have:g} نقطة. نقاط للاستبدال (0 = بدون):",
                     "value": "0"}])
                if ans is None:
                    return
                try:
                    points = max(0.0, float(ans.get("pts") or 0))
                except ValueError:
                    points = 0.0
        from modules.sales.checkout import preview_sale_total
        from modules.sales.pay_gate import open_pay_gate
        total_m = preview_sale_total(Session.user(), self.cart, self._discount(),
                                     customer_id=cid, fulfillment=fulfillment,
                                     delivery_fee=delivery_fee, points_to_redeem=points)
        cname = ""
        if cid:
            crow = next((c for c in list_customers() if c["id"] == cid), None)
            cname = crow["name"] if crow else ""

        def _commit(cash_in=None):
            approver2 = ""
            try:
                while True:
                    try:
                        sale_id, invoice_no = process_sale(
                            Session.user(), self.cart, self._discount(), method,
                            customer_id=cid,
                            approver_password=approver2, wallet_service=service,
                            fulfillment=fulfillment, delivery_fee=delivery_fee,
                            gift_card_code=gift_code, points_to_redeem=points,
                            cash_in=cash_in, deposit=deposit_m)
                        break
                    except NeedsApproval as exc:
                        ans = dialogs.ask_fields(self, "موافقة المدير", [
                            {"key": "pw", "label": str(exc) + "\nكلمة سر المدير", "password": True}])
                        if not ans or not ans.get("pw"):
                            return
                        approver2 = ans["pw"]
            except GPOSError as exc:
                dialogs.show_error(self, "تم رفض الدفع\n" + str(exc))
                return
            sale = get_sale_with_items(sale_id)
            for entry in (self.customer_name_entry, self.customer_phone_entry,
                          self.customer_wa_entry):
                try:
                    entry.delete(0, "end")
                except Exception:
                    pass
            self._clear_cart()
            self.fulfillment_menu.set("فوري")
            self._render_products()
            self._refresh_pulse()
            self.controller.refresh()
            # شاشة نتيجة الدفع: تأكيد واضح قبل أي طباعة.
            change_m = 0
            try:
                change_m = int(sale.get("change_m") or 0)
            except (TypeError, ValueError, AttributeError):
                change_m = 0
            method_label = payment_label(method, service)
            choice = dialogs.show_payment_result(
                self, True, "تم تأكيد الدفع", [
                    f"الإجمالي: {fmt_money(sale.get('total_m') or 0)}",
                    f"فاتورة رقم {invoice_no} · {method_label}",
                    (f"الباقي للزبون: {fmt_money(change_m)}" if change_m > 0 else ""),
                ], ["طباعة الإيصال", "بيع جديد"])
            if choice == "طباعة الإيصال":
                self._show_receipt(sale)

        def _failed():
            choice = dialogs.show_payment_result(
                self, False, "تم رفض الدفع", [
                    "لم يُسجَّل أي بيع ولم يتغيّر المخزون.",
                    "السلة محفوظة كما هي.",
                ], ["إعادة المحاولة", "رجوع للسلة"])
            if choice == "إعادة المحاولة":
                self._checkout(method)
            _open()

        def _open():
            open_pay_gate(self, total_m, method, service, cname, _commit, _failed)

        _open()

    def _show_receipt(self, sale) -> None:
        win = ctk.CTkToplevel(self)
        win.title(f"فاتورة رقم {sale['invoice_no']}")
        win.configure(fg_color=colors.PANEL)
        win.geometry("420x480")
        win.transient(self.winfo_toplevel())
        box = ctk.CTkTextbox(win, font=typography.mono(12), fg_color=colors.PANEL2,
                             text_color=colors.TEXT)
        box.pack(fill="both", expand=True, padx=14, pady=14)
        box.insert("1.0", render_receipt_text(sale))
        box.configure(state="disabled")
        row = ctk.CTkFrame(win, fg_color="transparent")
        row.pack(pady=(0, 12))

        def save_copy():
            path = save_receipt_text(sale, INVOICES_DIR)
            dialogs.show_info(win, f"انحفظت نسخة في:\n{path}")

        ctk.CTkButton(row, text="حفظ نسخة", command=save_copy, fg_color=colors.GOLD2,
                      hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold"), width=120).pack(side="right", padx=6)
        from database.db_initializer import get_setting, set_setting
        printers = print_service.list_printers()
        saved_printer = (get_setting("printer_name", "") or "").strip()
        printer_label = {"text": saved_printer}

        printer_row = ctk.CTkFrame(win, fg_color="transparent")
        printer_row.pack(pady=(0, 6), padx=14, fill="x")
        printer_text = ctk.CTkLabel(
            printer_row,
            text=f"الطابعة: {saved_printer or 'الطابعة الافتراضية'}",
            font=typography.font(12, "bold"), text_color=colors.TEXT)
        printer_text.pack(side="right", padx=(0, 8))

        def choose_printer(value):
            if value is None:
                return
            chosen = "" if value.startswith("الطابعة الافتراضية") else value
            set_setting("printer_name", chosen)
            printer_label["text"] = chosen
            printer_text.configure(text=f"الطابعة: {chosen or 'الطابعة الافتراضية'}")

        options = ["الطابعة الافتراضية"] + printers
        menu = ctk.CTkOptionMenu(printer_row, values=options, command=choose_printer,
                                 width=200, font=typography.font(12),
                                 fg_color=colors.PANEL2, text_color=colors.TEXT,
                                 button_color=colors.LINE)
        menu.set(saved_printer if saved_printer in printers else options[0])
        menu.pack(side="right")

        def print_copy():
            path = save_receipt_text(sale, INVOICES_DIR)
            ok = print_service.print_file(path, printer_label["text"])
            if ok:
                dialogs.show_info(win, "أُرسلت للطابعة" if not printer_label["text"]
                                  else f"أُرسلت للطابعة: {printer_label['text']}")
            else:
                dialogs.show_info(win, "تعذّر الطباعة. تأكد من الطابعة المختارة")

        ctk.CTkButton(row, text="طباعة", command=print_copy, fg_color=colors.GOLD2,
                      hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold"), width=120).pack(side="right", padx=6)
        def send_whatsapp():
            from services import whatsapp
            phone = sale.get("customer_phone") or ""
            wa_user = sale.get("customer_wa_user") or ""
            text = whatsapp.invoice_text(sale)
            if not phone:
                # ما فيه رقم: واتساب الكمبيوتر ما يفتح شات بحساب/يوزر، فنعطي النص
                # جاهز للنسخ ونذكّر باسم الحساب المحفوظ.
                note = (f"الزبون محفوظ بحساب واتساب: {wa_user}.\n"
                        if wa_user else "الزبون بدون رقم وبدون حساب واتساب.\n")
                dialogs.show_copy_text(
                    win, "واتساب بدون رقم",
                    note + "انسخ النص وابعته من واتساب على جهة الاتصال اللي تبيها.",
                    text)
                return
            if whatsapp.open_chat(phone, text) is None:
                dialogs.show_error(win, "رقم الواتساب غير صالح")

        ctk.CTkButton(row, text="واتساب", command=send_whatsapp, fg_color=colors.PANEL2,
                      hover_color=colors.LINE, text_color=colors.TEXT,
                      font=typography.font(13, "bold"), width=100).pack(side="right", padx=6)
        ctk.CTkButton(row, text="إغلاق", command=win.destroy, fg_color=colors.PANEL2,
                      hover_color=colors.LINE, text_color=colors.TEXT,
                      font=typography.BODY, width=120).pack(side="right", padx=6)