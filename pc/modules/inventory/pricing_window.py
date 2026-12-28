# -*- coding: utf-8 -*-
"""نافذة العروض التلقائية وقوائم أسعار أنواع الزبائن."""
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.money import to_m
from core.session import Session
from modules.inventory import product_manager
from modules.inventory.categories import list_categories
from modules.sales import pricing
from ui.components import dialogs
from ui.styles import colors, typography


def open_pricing_window(parent) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("العروض وقوائم الأسعار")
    win.configure(fg_color=colors.PANEL)
    win.geometry("620x640")
    win.transient(parent.winfo_toplevel())

    tabs = ctk.CTkTabview(win, fg_color=colors.PANEL2, segmented_button_selected_color=colors.GOLD2,
                          segmented_button_selected_hover_color=colors.GOLD_DARK,
                          text_color=colors.TEXT)
    tabs.pack(fill="both", expand=True, padx=12, pady=12)
    tab_promo = tabs.add("العروض التلقائية")
    tab_tiers = tabs.add("قوائم الأسعار")

    # ---------- العروض ----------
    ctk.CTkButton(tab_promo, text="＋ عرض جديد", fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                  text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                  command=lambda: _add_promo()).pack(anchor="e", padx=8, pady=6)
    promo_body = ctk.CTkScrollableFrame(tab_promo, fg_color="transparent")
    promo_body.pack(fill="both", expand=True, padx=6, pady=4)

    def refresh_promos():
        for w in promo_body.winfo_children():
            w.destroy()
        rows = pricing.list_promotions(active_only=False)
        if not rows:
            ctk.CTkLabel(promo_body, text="لا عروض بعد", font=typography.BODY,
                         text_color=colors.MUTED).pack(pady=16)
            return
        for r in rows:
            line = ctk.CTkFrame(promo_body, fg_color=colors.PANEL)
            line.pack(fill="x", pady=3)
            target = r["product_name"] if r.get("product_name") else (r.get("category_name") or "—")
            txt = (f"{r['name']} · {target} · كمية {r['min_qty']:g}+ · خصم {r['percent_off']:g}%"
                   + ("" if r["is_active"] else " · موقوف"))
            ctk.CTkLabel(line, text=txt, font=typography.SMALL, anchor="e",
                         text_color=colors.TEXT if r["is_active"] else colors.MUTED
                         ).pack(side="right", fill="x", expand=True, padx=6, pady=4)
            ctk.CTkButton(line, text="حذف", width=52, height=24,
                          command=lambda i=r["id"]: _del_promo(i),
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.RED, font=typography.SMALL).pack(side="left", padx=2)
            ctk.CTkButton(line, text="إيقاف" if r["is_active"] else "تفعيل", width=52, height=24,
                          command=lambda i=r["id"], a=not r["is_active"]: _toggle_promo(i, a),
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.GOLD, font=typography.SMALL).pack(side="left", padx=2)

    def _add_promo():
        products = product_manager.list_products()
        names = [p["name"] for p in products]
        cats = [c["name"] for c in list_categories()]
        kind = dialogs.ask_choice(win, "العرض على:", ["صنف محدد", "قسم كامل"])
        if not kind:
            return
        product_id = category_id = None
        target_name = ""
        if kind == "صنف محدد":
            target_name = dialogs.ask_choice(win, "اختر الصنف", names)
            if not target_name:
                return
            product_id = next(p["id"] for p in products if p["name"] == target_name)
        else:
            target_name = dialogs.ask_choice(win, "اختر القسم", cats)
            if not target_name:
                return
            category_id = next(c["id"] for c in list_categories() if c["name"] == target_name)
        ans = dialogs.ask_fields(win, "عرض جديد", [
            {"key": "name", "label": "اسم العرض", "value": f"عرض {target_name}"},
            {"key": "qty", "label": "الكمية الدنيا", "value": "3"},
            {"key": "pct", "label": "نسبة الخصم %", "value": "10"}])
        if not ans:
            return
        try:
            pricing.add_promotion(Session.user(), ans.get("name", ""), product_id=product_id,
                                  category_id=category_id, min_qty=float(ans.get("qty") or 0),
                                  percent_off=float(ans.get("pct") or 0))
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh_promos()

    def _toggle_promo(pid, active):
        try:
            pricing.set_promotion_active(Session.user(), pid, active)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
        refresh_promos()

    def _del_promo(pid):
        if not dialogs.ask_yes_no(win, "حذف العرض نهائياً؟"):
            return
        try:
            pricing.delete_promotion(Session.user(), pid)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
        refresh_promos()

    # ---------- قوائم الأسعار ----------
    ctk.CTkButton(tab_tiers, text="＋ سعر نوع زبون", fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                  text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                  command=lambda: _add_tier()).pack(anchor="e", padx=8, pady=6)
    tier_body = ctk.CTkScrollableFrame(tab_tiers, fg_color="transparent")
    tier_body.pack(fill="both", expand=True, padx=6, pady=4)

    def refresh_tiers():
        for w in tier_body.winfo_children():
            w.destroy()
        from database.db_connector import get_connection
        rows = [dict(r) for r in get_connection().execute(
            "SELECT pli.*, p.name AS product_name FROM price_list_items pli"
            " JOIN products p ON p.id = pli.product_id"
            " ORDER BY pli.tier, p.name").fetchall()]
        if not rows:
            ctk.CTkLabel(tier_body, text="لا أسعار خاصة بعد", font=typography.BODY,
                         text_color=colors.MUTED).pack(pady=16)
            return
        for r in rows:
            line = ctk.CTkFrame(tier_body, fg_color=colors.PANEL)
            line.pack(fill="x", pady=3)
            ctk.CTkLabel(line, text=f"{r['product_name']} · {r['tier']} · {fmt_money(r['price'])}",
                         font=typography.SMALL, anchor="e", text_color=colors.TEXT
                         ).pack(side="right", fill="x", expand=True, padx=6, pady=4)
            ctk.CTkButton(line, text="حذف", width=52, height=24,
                          command=lambda i=r["product_id"], t=r["tier"]: _del_tier(i, t),
                          fg_color=colors.PANEL2, hover_color=colors.LINE,
                          text_color=colors.RED, font=typography.SMALL).pack(side="left", padx=2)

    def _add_tier():
        products = product_manager.list_products()
        name = dialogs.ask_choice(win, "اختر الصنف", [p["name"] for p in products])
        if not name:
            return
        product_id = next(p["id"] for p in products if p["name"] == name)
        tiers = pricing.list_tiers()
        ans = dialogs.ask_fields(win, f"سعر خاص: {name}", [
            {"key": "tier", "label": "نوع الزبون (موجود: " + ("، ".join(tiers) or "لا شيء") + ")",
             "value": "جملة"},
            {"key": "price", "label": "السعر (د.ل)"}])
        if not ans:
            return
        try:
            pricing.set_tier_price(Session.user(), product_id, ans.get("tier", ""),
                                   to_m(ans.get("price") or "0"))
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh_tiers()

    def _del_tier(product_id, tier):
        if not dialogs.ask_yes_no(win, f"حذف سعر {tier}؟"):
            return
        try:
            pricing.remove_tier_price(Session.user(), product_id, tier)
        except GPOSError as exc:
            dialogs.show_error(win, str(exc))
        refresh_tiers()

    refresh_promos()
    refresh_tiers()
