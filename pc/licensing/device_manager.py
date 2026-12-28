# -*- coding: utf-8 -*-
"""ربط الترخيص بالجهاز: بصمة ثابتة للجهاز تظهر للعميل ليرسلها لك."""
import hashlib
import platform
import uuid


def _windows_machine_guid() -> str:
    try:
        import winreg  # type: ignore

        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,
                            r"SOFTWARE\Microsoft\Cryptography") as key:
            return str(winreg.QueryValueEx(key, "MachineGuid")[0])
    except Exception:
        return ""


def machine_id() -> str:
    """بصمة الجهاز بصيغة XXXX-XXXX-XXXX-XXXX."""
    raw = "|".join([_windows_machine_guid(), str(uuid.getnode()), platform.node()])
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16].upper()
    return "-".join(digest[i:i + 4] for i in range(0, 16, 4))
