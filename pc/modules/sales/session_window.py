# -*- coding: utf-8 -*-
"""نافذة جلسة الكاش للكاشير: فتح جلسة بعُهدة، إغلاق بالعدّ الفعلي وعرض الفرق."""
import customtkinter as ctk

from config import fmt_money
from core.exceptions import GPOSError
from core.money import to_m
from core.session import Session
from modules.sales import sessions
from ui.components import dialogs
from ui.styles import colors, typography


def open_session_window(parent, on_done=None) -> None:
    win = ctk.CTkToplevel(parent)
    win.title("جلسة الكاش")
    win.configure(fg_color=colors.PANEL)
    win.geometry("440x420")
    win.transient(parent.winfo_toplevel())
    win.grab_set()

    info = ctk.CTkLabel(win, text="", font=typography.BODY, text_color=colors.TEXT,
                        justify="right")
    info.pack(fill="x", padx=16, pady=(16, 8))

    btns = ctk.CTkFrame(win, fg_color="transparent")
    btns.pack(fill="x", padx=16, pady=8)

    def refresh():
        for w in btns.winfo_children():
            w.destroy()
        cur = sessions.current_session(Session.user()["id"])
        if cur is None:
            txt = "لا توجد جلسة مفتوحة."
            if sessions.sessions_required():
                txt += "\nالإعدادات تشترط فتح جلسة قبل البيع."
            info.configure(text=txt)
            ctk.CTkButton(btns, text="فتح جلسة", fg_color=colors.GOLD2,
                          hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                          font=typography.font(13, "bold"), command=_open).pack(fill="x", pady=4)
        else:
            t = sessions.session_totals(cur["id"])
            cash_total = t["payments"].get("cash", 0)
            expected = cur["opening_float"] + cash_total
            info.configure(
                text=(f"جلسة مفتوحة منذ: {cur['opened_at']}\n"
                      f"العُهدة الافتتاحية: {fmt_money(cur['opening_float'])}\n"
                      f"مبيعات كاش: {fmt_money(cash_total)}\n"
                      f"المتوقع في الدرج: {fmt_money(expected)}"))
            ctk.CTkButton(btns, text="إغلاق الجلسة", fg_color=colors.GOLD2,
                          hover_color=colors.GOLD_DARK, text_color=colors.DARK_TEXT,
                          font=typography.font(13, "bold"), command=_close).pack(fill="x", pady=4)

    def _open():
        ans = dialogs.ask_fields(win, "فتح جلسة كاش", [
            {"key": "flt", "label": "العُهدة الافتتاحية (د.ل)", "value": "0"}])
        if ans is None:
            return
        try:
            opening = to_m(ans.get("flt") or "0")
            sessions.open_session(Session.user(), opening)
        except (GPOSError, ValueError) as exc:
            dialogs.show_error(win, str(exc))
            return
        refresh()
        if on_done:
            on_done()

    def _close():
        cur = sessions.current_session(Session.user()["id"])
        t = sessions.session_totals(cur["id"]) if cur else {"payments": {}, "debt": {}}
        debt_cash = t.get("debt", {}).get("cash", 0)
        cwin = ctk.CTkToplevel(win)
        cwin.title("إغلاق الجلسة — عدّ الكاش")
        cwin.configure(fg_color=colors.PANEL)
        cwin.geometry("420x520")
        cwin.transient(win)
        cwin.grab_set()
        expected = (cur["opening_float"] if cur else 0) + t["payments"].get("cash", 0) + debt_cash
        ctk.CTkLabel(cwin,
                     text=f"المتوقع في الدرج: {fmt_money(expected)}"
                          + (f"\n(يشمل تحصيل ديون كاش {fmt_money(debt_cash)})" if debt_cash else ""),
                     font=typography.BODY, text_color=colors.MUTED,
                     justify="right").pack(anchor="e", padx=16, pady=(14, 6))
        ctk.CTkLabel(cwin, text="عدّ بالفئات (اختياري — يعبّي الخانة تحت):",
                     font=typography.SMALL, text_color=colors.TEXT).pack(anchor="e", padx=16)
        grid = ctk.CTkFrame(cwin, fg_color="transparent")
        grid.pack(fill="x", padx=16, pady=4)
        den_entries = {}
        DENOMS = [50, 20, 10, 5, 1, 0.5]
        for i, dv in enumerate(DENOMS):
            cell = ctk.CTkFrame(grid, fg_color="transparent")
            cell.grid(row=i // 3, column=i % 3, padx=4, pady=3)
            ctk.CTkLabel(cell, text=f"{dv:g} د.ل ×", font=typography.SMALL,
                         text_color=colors.MUTED).pack()
            e = ctk.CTkEntry(cell, width=80, justify="center", font=typography.BODY)
            e.insert(0, "0")
            e.pack()
            den_entries[dv] = e
        total_lbl = ctk.CTkLabel(cwin, text="مجموع العدّ: 0.000", font=typography.font(13, "bold"),
                                 text_color=colors.GOLD)
        total_lbl.pack(pady=4)
        count_entry = ctk.CTkEntry(cwin, justify="right", font=typography.BODY,
                                   placeholder_text="الكاش الفعلي (د.ل)")
        count_entry.pack(fill="x", padx=16, pady=4)
        note_entry = ctk.CTkEntry(cwin, justify="right", font=typography.BODY,
                                  placeholder_text="ملاحظة (اختياري)")
        note_entry.pack(fill="x", padx=16, pady=4)

        def _den_sum(*_):
            tot = 0
            for dv, e in den_entries.items():
                try:
                    tot += int(round(dv * 1000)) * int(e.get() or 0)
                except ValueError:
                    pass
            total_lbl.configure(text=f"مجموع العدّ: {tot/1000:.3f}")
            count_entry.delete(0, "end")
            count_entry.insert(0, f"{tot/1000:.3f}")
        for e in den_entries.values():
            e.bind("<KeyRelease>", _den_sum)

        def _confirm():
            if not count_entry.get().strip():
                return
            try:
                counted = to_m(count_entry.get())
                denoms = {}
                for dv, e in den_entries.items():
                    try:
                        n = int(e.get() or 0)
                    except ValueError:
                        n = 0
                    if n > 0:
                        denoms[f"{dv:g}"] = n
                res = sessions.close_session(Session.user(), counted, note_entry.get(), denoms)
            except (GPOSError, ValueError) as exc:
                dialogs.show_error(cwin, str(exc))
                return
            var = res["difference"]
            msg = f"انقفلت الجلسة.\nالمتوقع: {fmt_money(res['expected'])}\nالمعدود: {fmt_money(counted)}"
            msg += "\n✔ مطابق" if var == 0 else f"\n⚠ الفرق: {fmt_money(var)}"
            cwin.destroy()
            dialogs.show_info(win, msg)
            refresh()
            if on_done:
                on_done()

        ctk.CTkButton(cwin, text="إغلاق الجلسة وحفظ", command=_confirm,
                      fg_color=colors.GOLD2, hover_color=colors.GOLD_DARK,
                      text_color=colors.DARK_TEXT, font=typography.font(13, "bold"),
                      height=40).pack(fill="x", padx=16, pady=10)
        ctk.CTkButton(cwin, text="إلغاء", command=cwin.destroy, fg_color=colors.PANEL2,
                      hover_color=colors.LINE, text_color=colors.TEXT,
                      font=typography.BODY).pack(padx=16)

    ctk.CTkButton(win, text="إغلاق النافذة", command=win.destroy, fg_color=colors.PANEL2,
                  hover_color=colors.LINE, text_color=colors.TEXT,
                  font=typography.BODY).pack(pady=(4, 14))
    refresh()
