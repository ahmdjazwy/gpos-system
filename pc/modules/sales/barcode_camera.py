# -*- coding: utf-8 -*-
"""نافذة مسح الباركود بكاميرا الجهاز (اختيارية: تحتاج opencv-python).
المسح مستمر: كل باركود يتقرأ يمرر للاستدعاء on_scan فوراً، والإدخال اليدوي يبقى الأساس."""
import customtkinter as ctk

from ui.components import dialogs
from ui.styles import colors, typography

MIN_INTERVAL_MS = 1200  # فاصل بين قراءتين لنفس الكود


def open_camera_scanner(parent, on_scan) -> None:
    try:
        import cv2  # noqa: F401
        del cv2
    except ImportError:
        dialogs.show_error(
            parent,
            "الكاميرا تحتاج مكتبة opencv-python.\n"
            "ثبّتها بـ: pip install opencv-python\n"
            "(قارئ الباركود USB/بلوتوث يشتغل بدونها)")
        return

    win = ctk.CTkToplevel(parent)
    win.title("مسح الباركود بالكاميرا")
    win.configure(fg_color=colors.PANEL)
    win.geometry("520x430")
    win.transient(parent.winfo_toplevel())

    status = ctk.CTkLabel(win, text="وجّه الباركود للكاميرا…", font=typography.BODY,
                          text_color=colors.MUTED)
    status.pack(pady=(10, 4))
    video_lbl = ctk.CTkLabel(win, text="")
    video_lbl.pack(fill="both", expand=True, padx=10, pady=6)

    state = {"cap": None, "running": True, "last": ("", 0)}

    def stop():
        state["running"] = False
        cap = state.get("cap")
        if cap is not None:
            try:
                cap.release()
            except Exception:
                pass
            state["cap"] = None

    win.protocol("WM_DELETE_WINDOW", lambda: (stop(), win.destroy()))
    ctk.CTkButton(win, text="إغلاق", command=lambda: (stop(), win.destroy()),
                  fg_color=colors.PANEL2, hover_color=colors.LINE,
                  text_color=colors.TEXT, font=typography.BODY).pack(pady=8)

    try:
        import cv2
        from PIL import Image, ImageTk
        cap = cv2.VideoCapture(0)
        if not cap.isOpened():
            raise RuntimeError("الكاميرا ما تفتحتش")
        state["cap"] = cap
        detector = cv2.barcode.BarcodeDetector()
    except Exception as exc:
        status.configure(text=f"ما قدرناش نشغّل الكاميرا: {exc}", text_color=colors.RED)
        return

    def tick():
        if not state["running"]:
            return
        cap = state.get("cap")
        if cap is None:
            return
        ok, frame = cap.read()
        if ok:
            try:
                found, _points, _rect = detector.detectAndDecode(frame)
            except Exception:
                found = ()
            now = win.winfo_toplevel().tk.call("clock", "milliseconds")
            for code in (found or ()):
                code = (code or "").strip()
                if code and (code != state["last"][0] or now - state["last"][1] > MIN_INTERVAL_MS):
                    state["last"] = (code, now)
                    status.configure(text=f"انقرأ: {code}", text_color=colors.GREEN)
                    on_scan(code)
            img = Image.fromarray(cv2.cvtColor(frame, cv2.COLOR_BGR2RGB))
            img.thumbnail((480, 300))
            photo = ImageTk.PhotoImage(img)
            video_lbl.configure(image=photo)
            video_lbl.image = photo
        win.after(120, tick)

    win.after(120, tick)
