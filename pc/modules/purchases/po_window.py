# -*- coding: utf-8 -*-
"""نافذة أوامر الشراء: إنشاء أمر للمورد، استلام كامل/جزئي (مع تشغيلات الصلاحية)، إلغاء."""
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.money import to_m
from core.session import Session
from modules.inventory import product_manager
from modules.purchases import purchase_orders
from ui.components import dialogs
from ui.styles import colors, typography

_STATUS = {"open": "مفتوح", "partial": "مستلم جزئياً", "received": "مستلم", "cancelled": "ملغي"}


def open_po_window(parent, on_done=None) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("أوامر الشراء")
    win.configure(fg_color=colors.PANEL)
    win.geometry("680x620")
    win.transient(parent.winfo_toplevel())

    top = ctk.CTkFrame(win, fg_color="transparent")
    top.pack(fill="x", padx=14, pady=(12, 4))
    ctk.CTkButton(top, text="＋ أمر شراء جديد", fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                  text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                  command=lambda: _create()).pack(side="right", padx=4)
    ctk.CTkButton(top, text="⤵ مسودة من النواقص", fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY,
                  command=lambda: _draft()).pack(side="right", padx=4)
    ctk.CTkButton(top, text="تحديث", fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY,
                  command=lambda: refresh()).pack(side="left", padx=4)

    body = ctk.CTkScrollableFrame(win, fg_color=colors.PANEL2, corner_radius=8)
    body.pack(fill="both", expand=True, padx=14, pady=8)

    def _draft():
        try:
            po_id, po_no, n = purchase_orders.draft_from_low_stock(Session.user())
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
            return
        dialogs.show_info(win, f"اتعملت مسودة أمر شراء #{po_no} فيها {n} صنف ناقص. عدّل المورد والكميات قبل الإرسال.")
        refresh()

    def refresh():
        for w in body.winfo_children():
            w.destroy()
        rows = purchase_orders.list_pos()
        if not rows:
            ctk.CTkLabel(body, text="لا أوامر شراء بعد", font=typography.BODY,
                         text_color=colors.MUTED).pack(pady=20)
            return
        for r in rows:
            po = purchase_orders.get_po(r["id"])
            box = ctk.CTkFrame(body, fg_color=colors.PANEL)
            box.pack(fill="x", pady=4)
            head = ctk.CTkFrame(box, fg_color="transparent")
            head.pack(fill="x", padx=8, pady=4)
            ctk.CTkLabel(head, text=f"أمر #{po['po_no']} · {r.get('supplier_name') or 'بدون مورد'}"
                                    f" · {_STATUS.get(po['status'], po['status'])} · {po['created_at']}",
                         font=typography.font(13, "bold"), text_color=colors.GOLD,
                         anchor="e").pack(side="right", fill="x", expand=True)
            if po["status"] in ("open", "partial"):
                ctk.CTkButton(head, text="استلام", width=70, height=26,
                              command=lambda i=po["id"]: _receive(i),
                              fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                              text_color=colors.DARK_TEXT, font=typography.SMALL).pack(side="left", padx=2)
                ctk.CTkButton(head, text="إلغاء", width=60, height=26,
                              command=lambda i=po["id"]: _cancel(i),
                              fg_color=colors.PANEL2, hover_color=colors.LINE,
                              text_color=colors.RED, font=typography.SMALL).pack(side="left", padx=2)
            for it in po["items"]:
                remaining = it["qty"] - it["received_qty"]
                ctk.CTkLabel(box, text=f"  {it['name']}: {it['qty']:g} × {fmt_money(it['cost'])}"
                                       f" (مستلم {it['received_qty']:g} · متبقي {remaining:g})",
                             font=typography.SMALL, text_color=colors.TEXT,
                             anchor="e").pack(fill="x", padx=8)

    def _create():
        from modules.purchases.suppliers import list_suppliers
        suppliers = list_suppliers(active_only=True)
        supplier_id = None
        if suppliers:
            sname = dialogs.ask_choice(win, "المورد", ["بدون مورد"] + [s["name"] for s in suppliers])
            if sname is None:
                return
            if sname != "بدون مورد":
                supplier_id = next(s["id"] for s in suppliers if s["name"] == sname)
        products = product_manager.list_products()
        names = [p["name"] for p in products]
        items = []
        while True:
            pname = dialogs.ask_choice(
                win, f"أضف صنف للأمر (الأسطر الحالية: {len(items)})", ["✔ انتهيت"] + names)
            if not pname or pname == "✔ انتهيت":
                break
            p = next(pp for pp in products if pp["name"] == pname)
            ans = dialogs.ask_fields(win, pname, [
                {"key": "qty", "label": "الكمية المطلوبة"},
                {"key": "cost", "label": "سعر الشراء (د.ل)", "value": f"{p['cost'] / 1000:g}"}])
            if not ans:
                continue
            try:
                items.append({"product_id": p["id"], "qty": float(ans.get("qty") or 0),
                              "cost": to_m(ans.get("cost") or "0")})
            except ValueError:
                dialogs.show_error(win, "الكمية أو السعر غير صحيح")
        if not items:
            return
        ans = dialogs.ask_fields(win, "ملاحظة", [{"key": "note", "label": "ملاحظة (اختياري)", "value": ""}])
        try:
            _, po_no = purchase_orders.create_po(Session.user(), supplier_id, items,
                                                 (ans or {}).get("note", ""))
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        dialogs.show_info(win, f"اتعمل أمر الشراء #{po_no}")
        refresh()

    def _receive(po_id):
        po = purchase_orders.get_po(po_id)
        receipts = []
        for it in po["items"]:
            remaining = it["qty"] - it["received_qty"]
            if remaining <= 0:
                continue
            ans = dialogs.ask_fields(win, f"استلام: {it['name']}", [
                {"key": "qty", "label": f"الكمية المستلمة (المتبقي {remaining:g})",
                 "value": f"{remaining:g}"}])
            if ans is None:
                return
            try:
                qty = float(ans.get("qty") or 0)
            except ValueError:
                dialogs.show_error(win, "كمية غير صحيحة")
                return
            if qty <= 0:
                continue
            rec = {"item_id": it["id"], "qty": qty}
            tracked = next((p for p in product_manager.list_products()
                            if p["id"] == it["product_id"]), None)
            if tracked and tracked.get("track_expiry"):
                b = dialogs.ask_fields(win, f"تشغيلة {it['name']}", [
                    {"key": "batch", "label": "رقم التشغيلة (اختياري)", "value": ""},
                    {"key": "expiry", "label": "تاريخ الصلاحية YYYY-MM-DD (اختياري)", "value": ""}])
                if b:
                    rec["batch_no"] = b.get("batch", "")
                    rec["expiry_date"] = b.get("expiry", "")
            receipts.append(rec)
        if not receipts:
            dialogs.show_error(win, "ما في كميات للاستلام")
            return
        ans = dialogs.ask_fields(win, "الدفع للمورد", [
            {"key": "paid", "label": "المدفوع الآن (د.ل، 0 = آجل)", "value": "0"}])
        if ans is None:
            return
        method = dialogs.ask_choice(win, "طريقة الدفع", ["كاش", "محفظة"])
        if not method:
            return
        try:
            _, purchase_no = purchase_orders.receive(
                Session.user(), po_id, receipts, paid=to_m(ans.get("paid") or "0"),
                pay_method="cash" if method == "كاش" else "wallet")
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        dialogs.show_info(win, f"اتسجل الاستلام كفاتورة شراء #{purchase_no}")
        refresh()
        if on_done:
            on_done()

    def _cancel(po_id):
        if not dialogs.ask_yes_no(win, "إلغاء أمر الشراء؟"):
            return
        try:
            purchase_orders.cancel_po(Session.user(), po_id)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
        refresh()

    refresh()
