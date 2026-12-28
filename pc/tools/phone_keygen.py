# -*- coding: utf-8 -*-
"""أداة المُصدِر: تولّد مفتاح ترخيص نسخة الهاتف (PWA/APK) لجهاز عميل.

الاستعمال:
    python phone_keygen.py phone_private_key.pem XXXX-XXXX-XXXX-XXXX "اسم العميل" [YYYY-MM-DD]

رقم الجهاز يظهر للعميل في شاشة الترخيص داخل التطبيق.
التاريخ اختياري: بدونه يكون الترخيص دائماً.
لا تشارك phone_private_key.pem مع أحد ولا ترفعه مع البرنامج.
"""
import base64
import json
import sys
import time


def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def make_key(pem_bytes: bytes, device: str, customer: str, expires: str = None) -> str:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    priv = load_pem_private_key(pem_bytes, password=None)
    if not isinstance(priv, Ed25519PrivateKey):
        raise SystemExit("المفتاح الخاص ليس Ed25519")
    payload = json.dumps(
        {"m": device.strip().upper(), "c": (customer or "").strip(),
         "e": expires or None, "i": int(time.time())},
        ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    sig = priv.sign(payload)
    return "GPOS1M-" + b64url(payload + sig)


if __name__ == "__main__":
    from pathlib import Path
    if len(sys.argv) < 4:
        print(__doc__)
        sys.exit(1)
    pem = Path(sys.argv[1]).read_bytes()
    print(make_key(pem, sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None))
