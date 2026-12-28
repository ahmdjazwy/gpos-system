# -*- coding: utf-8 -*-
"""شاشة المخزون والأصناف."""
from core.money import fmt_plain
import customtkinter as ctk

from core.exceptions import GPOSError
from core.permissions import can
from core.session import Session
from database.db_initializer import get_setting
from modules.inventory import product_manager
from ui.components import dialogs
from ui.components.tables import DataTable
from ui.styles import colors, typography

COLUMNS = [("name", "الصنف"), ("category_name", "القسم"), ("price", "البيع"),
           ("cost", "التكلفة"), ("stock", "المخزون"), ("barcode", "باركود"),
           ("state", "الحالة")]


class InventoryPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller
        self.can_edit = can(Session.user()["role"], "inventory_edit")

        top = ctk.CTkFrame(self, fg_color="transparent")
        top.pack(fill="x", pady=(0, 8))
        ctk.CTkLabel(top, text="الأصناف والمخزون", font=typography.TITLE,
                     text_color=colors.GOLD).pack(side="right")
        if self.can_edit:
            ctk.CTkButton(top, text="＋ صنف جديد", command=self._add_dialog,
                          fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                          text_color=colors.DARK_TEXT,
                          font=typography.font(13, "bold")).pack(side="left")
            ctk.CTkButton(top, text="📋 جرد", command=self._stocktake,
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.TEXT,
                          font=typography.font(13, "bold")).pack(side="left", padx=6)
            ctk.CTkButton(top, text="🏷 ملصقات", command=self._labels,
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.TEXT,
                          font=typography.font(13, "bold")).pack(side="left", padx=2)
            ctk.CTkButton(top, text="📥 استيراد CSV", command=self._import_csv,
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.TEXT, font=typography.SMALL).pack(side="left", padx=4)
            ctk.CTkButton(top, text="٪ عروض وأسعار", command=self._pricing,
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.TEXT,
                          font=typography.font(13, "bold")).pack(side="left", padx=6)

        self._cat = "الكل"
        from modules.inventory.categories import list_categories
        self.cat_menu = ctk.CTkOptionMenu(
            top, values=["الكل"] + [c["name"] for c in list_categories()],
            command=self._set_cat, fg_color=colors.PANEL2, button_color=colors.GOLD2,
            font=typography.BODY, dropdown_font=typography.BODY)
        self.cat_menu.set("الكل")
        self.cat_menu.pack(side="left", padx=8)
        self.search = ctk.CTkEntry(top, placeholder_text="🔍 بحث بالاسم أو الباركود",
                                   justify="right", font=typography.BODY, width=220)
        self.search.pack(side="left")
        self.search.bind("<KeyRelease>", lambda e: self.refresh())
        self.table = DataTable(self, COLUMNS,
                               on_row_click=self._edit_dialog if self.can_edit else None)
        self.table.pack(fill="both", expand=True)
        hint = "اضغط على أي صنف للتعديل" if self.can_edit else "عرض فقط — التعديل للمدير"
        ctk.CTkLabel(self, text=hint, font=typography.SMALL,
                     text_color=colors.MUTED).pack(anchor="e", pady=4)
        self.refresh()

    def refresh(self) -> None:
        threshold = float(get_setting("low_stock_threshold", "5") or 5)
        products = product_manager.list_products()
        if self._cat != "الكل":
            products = [p for p in products if (p.get("category_name") or "") == self._cat]
        q = self.search.get().strip()
        if q:
            products = [p for p in products if q in p["name"] or q in (p.get("barcode") or "")]
        rows = []
        for p in products:
            rows.append({
                "id": p["id"],
                "name": p["name"],
                "category_name": p.get("category_name") or "",
                "price": fmt_plain(p['price']),
                "cost": fmt_plain(p['cost']),
                "stock": (f"{p['stock']:g}" if p["track_stock"] else "—"),
                "barcode": p.get("barcode") or "",
                "state": ("متاح" if p.get("is_available", 1) else "موقوف") + (" ⭐" if p.get("is_favorite") else ""),
                "_low": bool(p["track_stock"] and p["stock"] <= threshold),
            })
        self.table.set_rows(
            rows,
            highlight=lambda r: colors.RED if r.get("_low") else colors.TEXT,
        )
        self._products = products

    def _set_cat(self, value: str) -> None:
        self._cat = value
        self.refresh()

    # ---------- حوارات ----------
    def _fields(self, p=None):
        return [
            {"key": "name", "label": "اسم الصنف", "value": (p or {}).get("name", "")},
            {"key": "price", "label": "سعر البيع (د.ل)", "value": fmt_plain((p or {}).get("price", 0)).replace(",", "") if p else ""},
            {"key": "cost", "label": "سعر التكلفة (د.ل)", "value": fmt_plain((p or {}).get("cost", 0)).replace(",", "") if p else ""},
            {"key": "stock", "label": "الكمية بالمخزون (فارغ = 0)", "value": (p or {}).get("stock", "")},
            {"key": "category", "label": "القسم (مشروبات / عصائر / حلويات ...)",
             "value": (p or {}).get("category_name", "")},
            {"key": "barcode", "label": "الباركود (اختياري)", "value": (p or {}).get("barcode", "")},
            {"key": "available", "label": "متاح للبيع؟ (نعم / لا)",
             "value": "نعم" if (p or {}).get("is_available", 1) else "لا"},
            {"key": "favorite", "label": "مفضل يظهر أولاً؟ (نعم / لا)",
             "value": "نعم" if (p or {}).get("is_favorite") else "لا"},
            {"key": "weight", "label": "يباع بالوزن؟ (نعم / لا)",
             "value": "نعم" if (p or {}).get("sell_by_weight") else "لا"},
            {"key": "scale_code", "label": "كود الميزان (5 أرقام، للباركود الوزني، اختياري)",
             "value": (p or {}).get("scale_code", "")},
            {"key": "expiry", "label": "يتتبع تاريخ الصلاحية؟ (نعم / لا)",
             "value": "نعم" if (p or {}).get("track_expiry") else "لا"},
            {"key": "oversell", "label": "يُسمح ببيعه وهو ناقص/صفر؟ (نعم / لا)",
             "value": "نعم" if (p or {}).get("oversell") else "لا"},
        ]

    def _parse(self, data):
        def num(key, default=0.0):
            raw = (data.get(key) or "").strip()
            if raw == "":
                return default
            return float(raw)
        return (data["name"].strip(), num("price"), num("cost"), num("stock"),
                (data.get("category") or "").strip(), (data.get("barcode") or "").strip())

    def _add_dialog(self) -> None:
        data = dialogs.ask_fields(self, "إضافة صنف جديد", self._fields())
        if not data:
            return
        try:
            name, price, cost, stock, cat, barcode = self._parse(data)
            pid = product_manager.create_product(
                name, price, cost, stock, cat, barcode,
                sell_by_weight=(data.get("weight") or "").strip() == "نعم",
                scale_code=(data.get("scale_code") or "").strip(),
                track_expiry=(data.get("expiry") or "").strip() == "نعم",
                oversell=(data.get("oversell") or "").strip() == "نعم")
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(self, f"تحقق من البيانات: {exc}")
            return
        self.refresh()
        self.controller.refresh()
        dialogs.show_info(self, "انحفظ الصنف")
        if dialogs.ask_yes_no(self, "تحب تضيف صورة للصنف؟"):
            self._pick_image(pid)

    def _edit_dialog(self, row) -> None:
        product = product_manager.get_product(row["id"])
        if product is None:
            return
        data = dialogs.ask_fields(self, f"تعديل: {product['name']}", self._fields(product))
        if not data:
            return
        try:
            name, price, cost, stock, cat, barcode = self._parse(data)
            product_manager.update_product(product["id"], name, price, cost, stock,
                                           cat, barcode, product["track_stock"] != 0,
                                           favorite=(data.get("favorite") or "").strip() == "نعم",
                                           sell_by_weight=(data.get("weight") or "").strip() == "نعم",
                                           scale_code=(data.get("scale_code") or "").strip(),
                                           track_expiry=(data.get("expiry") or "").strip() == "نعم",
                                           oversell=(data.get("oversell") or "").strip() == "نعم")
            product_manager.set_available(product["id"], (data.get("available") or "نعم").strip() != "لا",
                                          Session.user()["id"])
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(self, f"تحقق من البيانات: {exc}")
            return
        self.refresh()
        self.controller.refresh()
        if dialogs.ask_yes_no(self, "تحب تغيّر صورة الصنف؟ (لا = تبقى الحالية)"):
            self._pick_image(product["id"])

    def _stocktake(self) -> None:
        from modules.inventory.stocktake_window import open_stocktake_window
        open_stocktake_window(self, on_done=lambda: (self.refresh(), self.controller.refresh()))

    def _labels(self) -> None:
        from modules.inventory.labels_window import open_labels_window
        open_labels_window(self)

    def _pricing(self) -> None:
        from modules.inventory.pricing_window import open_pricing_window
        open_pricing_window(self)

    def _import_csv(self) -> None:
        """استيراد أصناف من ملف CSV: معاينة قبل الحفظ."""
        from tkinter import filedialog
        from services import csv_import
        path = filedialog.askopenfilename(
            parent=self, title="اختر ملف الأصناف (CSV)",
            filetypes=[("CSV", "*.csv *.txt *.tsv"), ("كل الملفات", "*.*")])
        if not path:
            return
        try:
            data = csv_import.preview(path)
        except GPOSError as exc:
            dialogs.show_error(self, f"ما قدرناش نقرا الملف: {exc}")
            return
        if not data["rows"]:
            dialogs.show_error(self, "الملف ما فيه أصناف صالحة." + chr(10)
                               + "تأكد من عمود اسم الصنف (الاسم / name)")
            return
        nl = chr(10)
        sample = nl.join(f"{r['name']} · {r['price'] / 1000:g} · {r['stock']:g}"
                         for r in data["rows"][:8])
        msg = (f"لقينا {len(data['rows'])} صنف في الملف:{nl}{sample}"
               + (nl + "…" if len(data["rows"]) > 8 else "")
               + (f"{nl}{nl}ملاحظات: {len(data['errors'])} سطر فيه مشكلة" if data["errors"] else "")
               + f"{nl}{nl}نستوردهم؟ (الأصناف الموجودة تتحدّث أسعارها وكمياتها)")
        if not dialogs.ask_yes_no(self, msg):
            return
        try:
            res = csv_import.import_products(Session.user(), path)
        except GPOSError as exc:
            dialogs.show_error(self, f"فشل الاستيراد: {exc}")
            return
        self.refresh()
        self.controller.refresh()
        dialogs.show_info(self, f"تم الاستيراد{nl}جديد: {res['created']} · محدّث: {res['updated']}"
                                f" · متجاهل: {res['skipped']}"
                                + (f"{nl}أخطاء: {len(res['errors'])}" if res["errors"] else ""))

    def _pick_image(self, product_id: int) -> None:
        """اختيار صورة للصنف وتصغيرها وحفظها في القاعدة (أو حذفها)."""
        from tkinter import filedialog
        path = filedialog.askopenfilename(
            parent=self, title="اختر صورة الصنف",
            filetypes=[("صور", "*.png *.jpg *.jpeg *.webp *.bmp")])
        if not path:
            return
        try:
            from io import BytesIO
            from PIL import Image
            img = Image.open(path).convert("RGB")
            img.thumbnail((256, 256))
            buf = BytesIO()
            img.save(buf, "JPEG", quality=82)
            product_manager.set_image(product_id, buf.getvalue())
        except Exception as exc:  # ملف صورة تالف محتمل
            dialogs.show_error(self, f"ما قدرناش نحفظ الصورة: {exc}")
            return
        dialogs.show_info(self, "انحفظت الصورة")

    def delete_selected(self, product_id: int) -> None:
        if dialogs.ask_yes_no(self, "حذف هذا الصنف؟ (يختفي من البيع ويبقى في الفواتير القديمة)"):
            try:
                product_manager.deactivate_product(product_id)
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                return
            self.refresh()
            self.controller.refresh()
