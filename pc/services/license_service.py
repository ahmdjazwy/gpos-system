# -*- coding: utf-8 -*-
"""الحالة الموحدة للترخيص: مرخّص / تجريبي / منتهي."""
from typing import Dict

from licensing.device_manager import machine_id
from licensing.license_manager import current_license
from licensing.trial_manager import trial_status


def license_status() -> Dict:
    lic = current_license()
    if lic:
        return {"state": "licensed", "customer": lic.get("c", ""),
                "expires": lic.get("e"), "days_left": None, "machine_id": machine_id()}
    t = trial_status()
    return {"state": "expired" if t["expired"] else "trial", "days_left": t["days_left"],
            "tampered": t["tampered"], "machine_id": machine_id()}


def is_usable() -> bool:
    return license_status()["state"] != "expired"
