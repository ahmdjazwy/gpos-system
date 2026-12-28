# -*- coding: utf-8 -*-
"""الطباعة على الطابعة الافتراضية (ويندوز/لينكس). ملف PDF يبقى كما هو."""
import os
import shutil
import subprocess
import sys


def list_printers() -> list:
    """أسماء الطابعات المتاحة على الجهاز (فاضية لو ما قدرنا نقرأها)."""
    names = []
    try:
        if sys.platform.startswith("win"):
            result = subprocess.run(
                ["powershell", "-NoProfile", "-Command",
                 "Get-Printer | Select-Object -ExpandProperty Name"],
                capture_output=True, text=True, timeout=20)
            names = [line.strip() for line in result.stdout.splitlines() if line.strip()]
        else:
            if shutil.which("lpstat"):
                result = subprocess.run(["lpstat", "-a"], capture_output=True, text=True, timeout=20)
                names = [line.split()[0] for line in result.stdout.splitlines() if line.strip()]
    except Exception:
        return []
    return names


def print_file(path: str, printer: str = "") -> bool:
    """يرسل الملف للطابعة المختارة (أو الافتراضية). يرجع True عند تسليمه لنظام الطباعة."""
    if not path or not os.path.exists(path):
        return False
    printer = (printer or "").strip()
    try:
        if sys.platform.startswith("win"):
            if printer:
                os.startfile(path, "printto", printer)  # type: ignore[attr-defined]
            else:
                os.startfile(path, "print")  # type: ignore[attr-defined]
            return True
        for cmd in ("lp", "lpr"):
            if shutil.which(cmd):
                args = [cmd] + (["-d", printer] if printer and cmd == "lp" else []) + [path]
                return subprocess.run(args, timeout=30).returncode == 0
    except Exception:
        return False
    return False
