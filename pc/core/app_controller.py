# -*- coding: utf-8 -*-
"""المنسق الرئيسي: يبني النافذة ويدير التنقل بين الشاشات."""
import core.navigation as navigation
from core.localization import tr
from core.session import Session
from database.db_initializer import get_setting
from modules.dashboard.notifications import current_notifications
from modules.users import user_manager
from ui.components import dialogs
from ui.windows.main_window import MainWindow


class AppController:
    def __init__(self, root):
        self.root = root
        self.window = None

    # ---------- دورة الحياة ----------
    def start(self) -> None:
        self._register_panes()
        self._build_window()
        self.show(navigation.default_key(Session.user()["role"]))

    def _build_window(self) -> None:
        role = Session.user()["role"]
        self.window = MainWindow(
            self.root,
            nav_items=navigation.items_for_role(role),
            on_nav=self.show,
            on_logout=self._logout,
            on_low_stock_click=lambda: self.show("inventory"),
            on_change_password=self._change_password,
        )
        self.refresh_notifications()

    def show(self, key: str) -> None:
        role = Session.user()["role"]
        try:
            factory = navigation.factory_for(key, role)
        except KeyError:
            return
        pane = factory(self.window.content, self)
        self.window.show_pane(pane)
        self.window.set_active_nav(key)
        self.refresh_notifications()

    def refresh(self) -> None:
        """إعادة بناء اللوحة الحالية (بعد بيع أو تعديل)."""
        if self.window is not None:
            self.refresh_notifications()

    def refresh_notifications(self) -> None:
        if self.window is not None:
            self.window.set_low_stock(len(current_notifications()))

    def _logout(self) -> None:
        from modules.authentication.logout import logout

        logout()
        if self.window is not None:
            self.window.destroy()
            self.window = None
        self.root.show_login()

    def _change_password(self) -> None:
        user = Session.user()
        data = dialogs.ask_fields(self.window, "تغيير كلمة المرور", [
            {"key": "old", "label": "كلمة المرور الحالية", "password": True},
            {"key": "new", "label": "كلمة المرور الجديدة (6 أحرف فأكثر)", "password": True},
        ])
        if not data:
            return
        try:
            user_manager.change_own_password(user["id"], data["old"], data["new"])
            dialogs.show_info(self.window, "تم تغيير كلمة المرور بنجاح")
        except Exception as exc:  # GPOSError وغيرها
            dialogs.show_error(self.window, str(exc))

    # ---------- تسجيل الشاشات ----------
    def _register_panes(self) -> None:
        if navigation._REGISTRY:
            return
        from modules.dashboard.dashboard import DashboardPane
        from modules.help.help_pane import HelpPane
        from modules.audit.audit_pane import AuditPane
        from modules.customers.customers_pane import CustomersPane
        from modules.expenses.expenses_pane import ExpensesPane
        from modules.inventory.inventory_pane import InventoryPane
        from modules.purchases.purchases_pane import PurchasesPane
        from modules.reports.reports_pane import ReportsPane
        from modules.sales.sales_pane import SalesPane
        from modules.settings.settings_pane import SettingsPane
        from modules.users.users_pane import UsersPane

        navigation.register("dashboard", tr("dashboard"), "dashboard",
                            lambda parent, ctrl: DashboardPane(parent, ctrl))
        navigation.register("sales", tr("sales"), "sales",
                            lambda parent, ctrl: SalesPane(parent, ctrl))
        navigation.register("inventory", tr("inventory"), "inventory_view",
                            lambda parent, ctrl: InventoryPane(parent, ctrl))
        navigation.register("purchases", tr("purchases"), "purchases",
                            lambda parent, ctrl: PurchasesPane(parent, ctrl))
        navigation.register("expenses", tr("expenses"), "expenses",
                            lambda parent, ctrl: ExpensesPane(parent, ctrl))
        navigation.register("customers", tr("customers"), "customers",
                            lambda parent, ctrl: CustomersPane(parent, ctrl))
        navigation.register("reports", tr("reports"), "reports",
                            lambda parent, ctrl: ReportsPane(parent, ctrl))
        navigation.register("users", tr("users"), "users",
                            lambda parent, ctrl: UsersPane(parent, ctrl))
        navigation.register("audit", tr("audit"), "audit",
                            lambda parent, ctrl: AuditPane(parent, ctrl))
        navigation.register("help", tr("help"), "help",
                            lambda parent, ctrl: HelpPane(parent, ctrl))
        navigation.register("settings", tr("settings"), "settings",
                            lambda parent, ctrl: SettingsPane(parent, ctrl))


def store_settings_hint() -> str:
    return get_setting("store_name", "")
