# -*- coding: utf-8 -*-
"""شاشة الإعدادات (للمدير): بيانات المتجر + العرض واللغة + النسخ الاحتياطي."""
import customtkinter as ctk

from core.exceptions import GPOSError
from core.localization import tr
from core.session import Session
from database.db_initializer import get_setting, set_setting
from modules.settings import backup as backup_module
from modules.settings.general_settings import load_settings, save_settings
from ui.components import dialogs
from ui.styles import colors, typography


class SettingsPane(ctk.CTkFrame):
    def __init__(self, master, controller):
        super().__init__(master, fg_color="transparent")
        self.controller = controller

        ctk.CTkLabel(self, text=tr("settings"), font=typography.TITLE,
                     text_color=colors.GOLD).pack(anchor="e", pady=(0, 10))

        # بيانات المتجر
        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text=tr("store_info"), font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))

        values = load_settings()
        labels = {
            "store_name": tr("store_name"),
            "store_subtitle": tr("store_subtitle"),
            "currency": tr("currency"),
            "low_stock_threshold": tr("low_stock_threshold"),
            "receipt_footer": tr("receipt_footer"),
            "shop_address": "عنوان المحل",
            "shop_phone": "هاتف المحل",
            "shop_tax_no": "الرقم الضريبي (اختياري)",
            "tax_rate": "نسبة الضريبة %",
            "scale_prefix": "بادئة باركود الميزان (افتراضي 21)",
            "loyalty_earn_per_dinar": "نقاط الولاء المكتسبة لكل دينار",
            "loyalty_point_value_m": "قيمة نقطة الولاء بالملّيم (1000 ملّيم = 1 د.ل)",
            "block_zero_stock": "منع البيع عند صفر مخزون (1 = يمنع / 0 = يسمح)",
        }
        self.entries = {}
        for key, label in labels.items():
            ctk.CTkLabel(panel, text=label, font=typography.SMALL,
                         text_color=colors.MUTED, anchor="e").pack(fill="x", padx=14)
            ent = ctk.CTkEntry(panel, justify="right", font=typography.BODY)
            ent.insert(0, values.get(key, ""))
            ent.pack(fill="x", padx=14, pady=(2, 8))
            self.entries[key] = ent

        ctk.CTkLabel(panel, text="مقاس ورق الطباعة", font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=14)
        from modules.settings.general_settings import PAPER_LABELS, PAPER_SIZES
        self._paper_rev = {v: k for k, v in PAPER_LABELS.items()}
        self.paper_menu = ctk.CTkOptionMenu(panel, values=list(PAPER_LABELS.values()),
                                            font=typography.BODY, dropdown_font=typography.BODY,
                                            fg_color=colors.PANEL2, button_color=colors.GOLD2)
        self.paper_menu.set(PAPER_LABELS.get(values.get("paper_size", "80"), "80 مم"))
        self.paper_menu.pack(anchor="e", padx=14, pady=2)
        ctk.CTkLabel(panel, text="العرض المخصص (مم) عند اختيار عرض مخصص", font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=14)
        self.paper_custom = ctk.CTkEntry(panel, justify="right", font=typography.BODY)
        self.paper_custom.insert(0, values.get("paper_custom_mm", "80") or "80")
        self.paper_custom.pack(fill="x", padx=14, pady=(2, 8))
        self.tax_on = ctk.CTkCheckBox(panel, text="تفعيل الضريبة", font=typography.BODY)
        self.tax_incl = ctk.CTkCheckBox(panel, text="السعر يشمل الضريبة", font=typography.BODY)
        for box, key in ((self.tax_on, "tax_enabled"), (self.tax_incl, "tax_included")):
            if values.get(key) == "1":
                box.select()
            box.pack(anchor="e", padx=14, pady=2)
        self.sessions_req = ctk.CTkCheckBox(panel, text="إلزام فتح جلسة كاش قبل البيع",
                                            font=typography.BODY)
        if values.get("sessions_required") == "1":
            self.sessions_req.select()
        self.sessions_req.pack(anchor="e", padx=14, pady=2)

        ctk.CTkButton(panel, text=tr("save_settings"), command=self._save,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(pady=(4, 14))

        # العرض واللغة
        disp = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                            border_color=colors.LINE, border_width=1)
        disp.pack(fill="x", pady=6)
        ctk.CTkLabel(disp, text=tr("display_language"), font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))

        ctk.CTkLabel(disp, text=tr("language"), font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=14)
        current_lang = get_setting("language", "ar")
        self.lang_seg = ctk.CTkSegmentedButton(
            disp, values=["العربية", "English"],
            font=typography.BODY)
        self.lang_seg.set("English" if current_lang == "en" else "العربية")
        self.lang_seg.pack(anchor="e", padx=14, pady=(2, 8))

        ctk.CTkLabel(disp, text=tr("theme"), font=typography.SMALL,
                     text_color=colors.MUTED, anchor="e").pack(fill="x", padx=14)
        current_theme = get_setting("theme", "dark")
        self.theme_seg = ctk.CTkOptionMenu(
            disp, values=list(colors.THEME_NAMES.values()), font=typography.BODY,
            fg_color=colors.PANEL2, button_color=colors.GOLD2,
            button_hover_color=colors.GOLD_DARK, dropdown_font=typography.BODY, width=240)
        self.theme_seg.set(colors.THEME_NAMES.get(current_theme, colors.THEME_NAMES["dark"]))
        self.theme_seg.pack(anchor="e", padx=14, pady=(2, 4))

        ctk.CTkLabel(disp, text=tr("restart_note"), font=typography.font(10),
                     text_color=colors.MUTED).pack(anchor="e", padx=14)
        ctk.CTkButton(disp, text=tr("save"), command=self._save_display,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(pady=(4, 14))

        self._license_panel()
        self._ai_panel()
        self._update_panel()
        self._wallet_panel()
        self._security_panel()

        # النسخ الاحتياطي
        backup_panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                                    border_color=colors.LINE, border_width=1)
        backup_panel.pack(fill="x", pady=6)
        ctk.CTkLabel(backup_panel, text=tr("backup"), font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        ctk.CTkLabel(backup_panel,
                     text=tr("backup_desc"),
                     font=typography.SMALL, text_color=colors.MUTED,
                     justify="right").pack(anchor="e", padx=14)
        row = ctk.CTkFrame(backup_panel, fg_color="transparent")
        row.pack(pady=12)
        ctk.CTkButton(row, text=tr("backup_now"), command=self._backup,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(side="right", padx=6)
        ctk.CTkButton(row, text=tr("restore_last"), command=self._restore,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=6)
        ctk.CTkButton(row, text="فحص آخر نسخة", command=self._verify_backup,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=6)

    def _license_panel(self) -> None:
        from licensing.device_manager import machine_id
        from services.license_service import license_status

        st = license_status()
        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text=tr("license"), font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        if st["state"] == "licensed":
            line = f"مرخّصة لـ: {st['customer'] or '-'}  |  الانتهاء: {st['expires'] or 'دائم'}"
        else:
            line = f"نسخة تجريبية: باقي {st['days_left']} يوم"
        ctk.CTkLabel(panel, text=line, font=typography.BODY,
                     text_color=colors.TEXT).pack(anchor="e", padx=14)
        ctk.CTkLabel(panel, text="بصمة الجهاز: " + machine_id(), font=typography.SMALL,
                     text_color=colors.MUTED).pack(anchor="e", padx=14, pady=(2, 4))
        ctk.CTkButton(panel, text=tr("activate"), command=self._activate_license,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(pady=(4, 12))

    def _ai_panel(self) -> None:
        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text="المساعد الذكي (اختياري)", font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        ctk.CTkLabel(panel, justify="right", wraplength=760, font=typography.SMALL,
                     text_color=colors.MUTED,
                     text="معطّل افتراضياً. المساعدة الجاهزة تعمل بدون إنترنت. الربط بخدمة ذكاء اصطناعي غير مفعّل في هذه النسخة، "
                          "والإعدادات هنا للتجهيز فقط. لن تُرسل بيانات المبيعات أو العملاء إلا إذا فعّلت خيار المشاركة بنفسك. "
                          "مفتاح الخدمة يُحفظ على هذا الجهاز.").pack(anchor="e", padx=14)
        from modules.help import ai_settings

        self.ai_on = ctk.CTkCheckBox(panel, text="تفعيل المساعد الذكي", font=typography.BODY)
        self.ai_share = ctk.CTkCheckBox(panel, text="السماح بإرسال بيانات المتجر (غير مفضّل)",
                                        font=typography.BODY)
        if ai_settings.is_enabled():
            self.ai_on.select()
        if get_setting("ai_share_data", "0") == "1":
            self.ai_share.select()
        self.ai_on.pack(anchor="e", padx=14, pady=(8, 2))
        self.ai_share.pack(anchor="e", padx=14, pady=2)
        self.ai_key = ctk.CTkEntry(panel, show="*", justify="left", font=typography.BODY, width=360,
                                   placeholder_text="مفتاح الخدمة (API key)")
        self.ai_key.pack(anchor="e", padx=14, pady=4)
        ctk.CTkButton(panel, text="حفظ", command=self._save_ai, fg_color=colors.GOLD2,
                      hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(pady=(4, 12))

    def _save_ai(self) -> None:
        from modules.help import ai_settings

        try:
            ai_settings.save(Session.user(), bool(self.ai_on.get()), self.ai_key.get(),
                             bool(self.ai_share.get()))
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, tr("settings_saved"))

    def _update_panel(self) -> None:
        import config

        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text="التحديثات", font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        ctk.CTkLabel(panel, text=f"الإصدار الحالي: {config.APP_VERSION}", font=typography.BODY,
                     text_color=colors.TEXT).pack(anchor="e", padx=14)
        row = ctk.CTkFrame(panel, fg_color="transparent")
        row.pack(pady=10)
        ctk.CTkButton(row, text="فحص التحديثات", command=self._check_updates,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(side="right", padx=6)
        ctk.CTkButton(row, text="رابط التحديث", command=self._set_update_url,
                      fg_color=colors.PANEL2, hover_color=colors.LINE,
                      text_color=colors.TEXT, font=typography.BODY).pack(side="right", padx=6)

    def _set_update_url(self) -> None:
        v = dialogs.ask_fields(self, "رابط ملف التحديث (https)", [
            {"key": "u", "label": "الرابط", "value": get_setting("update_url", "")}])
        if v is not None:
            set_setting("update_url", v["u"].strip())

    def _check_updates(self) -> None:
        from services.update_service import check_for_updates

        r = check_for_updates()
        if r["status"] == "disabled":
            dialogs.show_info(self, "ما في رابط تحديث محدد. اضغط (رابط التحديث) وأدخل الرابط اللي يعطيك إياه المطوّر.")
        elif r["status"] == "error":
            dialogs.show_error(self, r["message"])
        elif r["status"] == "latest":
            dialogs.show_info(self, "أنت على أحدث إصدار")
        else:
            dialogs.show_info(self, f"يوجد إصدار جديد {r['version']}\n{r['notes']}\n"
                                    f"حمّله من: {r['url'] or 'اسأل المطوّر'}\n"
                                    "خذ نسخة احتياطية قبل التحديث (بياناتك ما تنمسح).")

    def _activate_license(self) -> None:
        from licensing import license_manager

        v = dialogs.ask_fields(self, "تفعيل الترخيص", [{"key": "k", "label": "مفتاح الترخيص"}])
        if v is None:
            return
        try:
            data = license_manager.activate(Session.user(), v["k"])
        except ValueError as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, f"تم التفعيل للعميل: {data.get('c') or '-'}")

    def _save(self) -> None:
        try:
            save_settings(Session.user(),
                          {**{k: e.get() for k, e in self.entries.items()},
                           "paper_size": self._paper_rev.get(self.paper_menu.get(), "80"),
                           "paper_custom_mm": self.paper_custom.get(),
                           "tax_enabled": "1" if self.tax_on.get() else "0",
                           "tax_included": "1" if self.tax_incl.get() else "0",
                           "sessions_required": "1" if self.sessions_req.get() else "0"})
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, tr("settings_saved"))

    def _save_display(self) -> None:
        try:
            from core.permissions import require

            require((Session.user() or {}).get("role", ""), "settings")
            set_setting("language",
                        "en" if self.lang_seg.get() == "English" else "ar")
            chosen = next((k for k, v in colors.THEME_NAMES.items()
                           if v == self.theme_seg.get()), "dark")
            set_setting("theme", chosen)
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, tr("settings_saved") + "\n" + tr("restart_note"))

    def _wallet_panel(self) -> None:
        """أسماء خدمات المحفظة الإلكترونية (تظهر عند الدفع بالمحفظة)."""
        from modules.settings import wallet_services
        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text="خدمات المحفظة الإلكترونية", font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        ctk.CTkLabel(panel, text="الأسماء اللي تظهر لما الكاشير يختار الدفع بالمحفظة",
                     font=typography.SMALL, text_color=colors.MUTED).pack(anchor="e", padx=14)
        self._wallet_list = ctk.CTkFrame(panel, fg_color="transparent")
        self._wallet_list.pack(fill="x", padx=14, pady=4)

        def redraw():
            for w in self._wallet_list.winfo_children():
                w.destroy()
            for s in wallet_services.list_services():
                row = ctk.CTkFrame(self._wallet_list, fg_color="transparent")
                row.pack(fill="x", pady=1)
                ctk.CTkButton(row, text="حذف", width=60, fg_color=colors.PANEL2,
                              hover_color=colors.LINE, text_color=colors.RED,
                              font=typography.SMALL,
                              command=lambda n=s["name"]: _remove(n)).pack(side="left")
                ctk.CTkLabel(row, text=s["name"], font=typography.BODY,
                             text_color=colors.TEXT, anchor="e").pack(side="right")

        def _remove(name):
            if not dialogs.ask_yes_no(self, f"حذف خدمة «{name}» من القائمة؟ الفواتير القديمة تبقى بالاسم"):
                return
            try:
                wallet_services.remove_service(Session.user(), name)
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                return
            redraw()

        def _add():
            data = dialogs.ask_fields(self, "إضافة خدمة محفظة", [
                {"key": "name", "label": "اسم الخدمة (مثال: تداول / موبي كاش / سداد)", "value": ""}])
            if not data:
                return
            try:
                wallet_services.add_service(Session.user(), data.get("name", ""))
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                return
            redraw()

        ctk.CTkButton(panel, text="＋ إضافة خدمة", command=_add,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(pady=(4, 14))
        redraw()

    def _security_panel(self) -> None:
        """سجل التدقيق المحلي: فحص السلسلة وعرض آخر الأحداث."""
        panel = ctk.CTkFrame(self, fg_color=colors.PANEL, corner_radius=12,
                             border_color=colors.LINE, border_width=1)
        panel.pack(fill="x", pady=6)
        ctk.CTkLabel(panel, text="الأمان وسجل التدقيق", font=typography.HEADING,
                     text_color=colors.GOLD).pack(anchor="e", padx=14, pady=(12, 4))
        ctk.CTkLabel(panel,
                     text="كل حركة (بيع، شراء، استرجاع، جرد، حذف) تنحفظ في سجل محلي بسلسلة بصمات؛ "
                          "الفحص يكشف أي تعديل يدوي في القاعدة. الحماية محلية فقط: مسح بيانات البرنامج يمسحها.",
                     font=typography.SMALL, text_color=colors.MUTED,
                     justify="right", wraplength=560).pack(anchor="e", padx=14)
        row = ctk.CTkFrame(panel, fg_color="transparent")
        row.pack(pady=12)
        ctk.CTkButton(row, text="فحص السلسلة توّا", command=self._verify_audit,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT,
                      font=typography.font(13, "bold")).pack(side="right", padx=6)

    def _verify_audit(self) -> None:
        from core import audit_chain
        from database.db_connector import get_connection
        res = audit_chain.verify(get_connection())
        if res["ok"]:
            dialogs.show_info(self, f"السلسلة سليمة ✔ ({res['rows']} سطر)")
        else:
            dialogs.show_error(self, "في مشكلة في سجل التدقيق:\n" + "\n".join(res["issues"][:5]),
                               title="تحذير")

    def _verify_backup(self) -> None:
        try:
            backups = backup_module.backups(Session.user())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        if not backups:
            dialogs.show_error(self, "لا توجد نسخ احتياطية بعد")
            return
        from services import backup_service
        res = backup_service.verify_backup(backups[0])
        if res["ok"] and not res["issues"]:
            dialogs.show_info(self, "النسخة سليمة ✔ البصمة تطابق وسلسلة التدقيق فيها سليمة")
        elif res["ok"]:
            dialogs.show_info(self, "النسخة مقبولة:\n" + "\n".join(res["issues"][:4]))
        else:
            dialogs.show_error(self, "النسخة فيها مشكلة:\n" + "\n".join(res["issues"][:5]),
                               title="تحذير")

    def _backup(self) -> None:
        try:
            path = backup_module.do_backup(Session.user())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        dialogs.show_info(self, f"تم أخذ نسخة احتياطية:\n{path}")

    def _restore(self) -> None:
        try:
            backups = backup_module.backups(Session.user())
        except GPOSError as exc:
            dialogs.show_error(self, str(exc))
            return
        if not backups:
            dialogs.show_error(self, "لا توجد نسخ احتياطية بعد")
            return
        if dialogs.ask_yes_no(self, "استرجاع أحدث نسخة احتياطية؟ البيانات الحالية تتبدل.\n"
                                    "البرنامج يحتاج إعادة تشغيل بعدها."):
            try:
                backup_module.do_restore(Session.user(), backups[0])
            except GPOSError as exc:
                dialogs.show_error(self, str(exc))
                return
            dialogs.show_info(self, "تم الاسترجاع. أغلق البرنامج وافتحه من جديد.")
