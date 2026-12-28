# -*- coding: utf-8 -*-
"""التراخيص: مفتاح موقّع (Ed25519) مربوط ببصمة الجهاز وتاريخ انتهاء اختياري."""
import base64
import json
from datetime import date, datetime
from typing import Dict, Optional

from database.db_initializer import get_setting, log_action, set_setting
from licensing.device_manager import machine_id
from licensing.public_key import PUBLIC_KEY_HEX

PREFIX = "GPOS1-"
STATUS = "enforced"


def _b64d(text: str) -> bytes:
    text = text.strip()
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def _b64e(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def parse_and_verify(key: str, device: Optional[str] = None) -> Dict:
    """يرجع بيانات الترخيص أو يرفع ValueError برسالة عربية."""
    key = "".join((key or "").split())
    if not key.startswith(PREFIX):
        raise ValueError("مفتاح الترخيص غير صحيح")
    try:
        raw = _b64d(key[len(PREFIX):])
        payload, sig = raw[:-64], raw[-64:]
        from cryptography.exceptions import InvalidSignature
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

        pub = Ed25519PublicKey.from_public_bytes(bytes.fromhex(PUBLIC_KEY_HEX))
        try:
            pub.verify(sig, payload)
        except InvalidSignature:
            raise ValueError("مفتاح الترخيص غير صحيح")
        data = json.loads(payload.decode("utf-8"))
    except ValueError:
        raise
    except Exception:
        raise ValueError("مفتاح الترخيص غير صحيح")
    if data.get("m") != (device or machine_id()):
        raise ValueError("هذا المفتاح مخصص لجهاز آخر")
    exp = data.get("e")
    if exp and date.fromisoformat(exp) < date.today():
        raise ValueError("انتهت صلاحية هذا المفتاح")
    return data


def activate(user, key: str) -> Dict:
    data = parse_and_verify(key)
    set_setting("license_key", "".join(key.split()))
    log_action((user or {}).get("id"), "license_activate",
               f"{data.get('c', '')} / {data.get('e') or 'دائم'}")
    return data


def current_license() -> Optional[Dict]:
    key = get_setting("license_key", "")
    if not key:
        return None
    try:
        return parse_and_verify(key)
    except ValueError:
        return None


def make_key(private_key_pem: bytes, device: str, customer: str = "",
             expires: Optional[str] = None) -> str:
    """للمُصدِر فقط (أداة tools/keygen.py)."""
    from cryptography.hazmat.primitives import serialization

    priv = serialization.load_pem_private_key(private_key_pem, password=None)
    payload = json.dumps({"m": device, "c": customer, "e": expires,
                          "i": datetime.now().strftime("%Y-%m-%d")},
                         ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return PREFIX + _b64e(payload + priv.sign(payload))
