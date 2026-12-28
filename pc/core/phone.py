# -*- coding: utf-8 -*-
"""أرقام الهاتف: مفتاح الدولة + رقم بعدد خانات ثابت."""
import re

from core.exceptions import ValidationError

# عدد خانات الرقم يختلف حسب الدولة (رقم الموبايل بدون مفتاح الدولة وبدون صفر البداية).
# المصدر: libphonenumber (phonenumbers 9.0.44) mobile possible_length.
DEFAULT_CC = "218"

COUNTRIES = [
    ('ليبيا', 'Libya', '218', (9,)),
    ('مصر', 'Egypt', '20', (10,)),
    ('تونس', 'Tunisia', '216', (8,)),
    ('الجزائر', 'Algeria', '213', (9,)),
    ('المغرب', 'Morocco', '212', (9,)),
    ('السودان', 'Sudan', '249', (9,)),
    ('السعودية', 'Saudi Arabia', '966', (9,)),
    ('الإمارات', 'UAE', '971', (9,)),
    ('قطر', 'Qatar', '974', (8,)),
    ('الكويت', 'Kuwait', '965', (8,)),
    ('البحرين', 'Bahrain', '973', (8,)),
    ('عُمان', 'Oman', '968', (8,)),
    ('الأردن', 'Jordan', '962', (9,)),
    ('لبنان', 'Lebanon', '961', (7, 8)),
    ('سوريا', 'Syria', '963', (9,)),
    ('العراق', 'Iraq', '964', (10,)),
    ('فلسطين', 'Palestine', '970', (9,)),
    ('اليمن', 'Yemen', '967', (9,)),
    ('موريتانيا', 'Mauritania', '222', (8,)),
    ('تركيا', 'Turkey', '90', (10,)),
    ('إيطاليا', 'Italy', '39', (9, 10)),
    ('مالطا', 'Malta', '356', (8,)),
    ('اليونان', 'Greece', '30', (10,)),
    ('إسبانيا', 'Spain', '34', (9,)),
    ('فرنسا', 'France', '33', (9,)),
    ('ألمانيا', 'Germany', '49', (10, 11)),
    ('بريطانيا', 'UK', '44', (10,)),
    ('أمريكا / كندا', 'USA / Canada', '1', (10,)),
    ('روسيا', 'Russia', '7', (10,)),
    ('الصين', 'China', '86', (11,)),
    ('الهند', 'India', '91', (10,)),
    ('باكستان', 'Pakistan', '92', (10,)),
]
_AR = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
_BY_CC = {c: (ar, en, lens) for ar, en, c, lens in COUNTRIES}
MAX_DIGITS = max(max(l) for _, _, _, l in COUNTRIES)


def digits_of(s) -> str:
    return re.sub(r"\D", "", str(s or "").translate(_AR))


def lengths_for(cc) -> tuple:
    return _BY_CC[cc][2]


def country_label(ar, cc, lang="ar"):
    name = ar if lang == "ar" else _BY_CC[cc][1]
    return f"{name} (+{cc})"


def length_text(cc) -> str:
    return " أو ".join(str(n) for n in lengths_for(cc))


def error_text(cc, lang="ar") -> str:
    ls = " / ".join(str(n) for n in lengths_for(cc))
    ar, en, _ = _BY_CC[cc]
    if lang == "en":
        return f"{en}: phone number must be {ls} digits (without the leading 0)"
    return f"{ar}: رقم الهاتف لازم {length_text(cc)} أرقام (بدون صفر البداية)"


def is_valid(cc, number) -> bool:
    d = digits_of(number)
    return (not d) or (not d.startswith("0") and len(d) in lengths_for(cc))


def split_phone(stored):
    """'+218 912345678' -> (cc, digits). نص قديم حر -> (ليبيا، أرقامه)."""
    m = re.match(r"^\+(\d+)\s(\d+)$", str(stored or ""))
    if m and m.group(1) in _BY_CC:
        return m.group(1), m.group(2)
    return DEFAULT_CC, digits_of(stored)


def join_phone(cc, number) -> str:
    """يتحقق ويرجّع النص المخزّن. فاضي = فاضي (اختياري)."""
    d = digits_of(number)
    if not d:
        return ""
    if cc not in _BY_CC or not is_valid(cc, d):
        from core.localization import get_language
        raise ValidationError(error_text(cc if cc in _BY_CC else DEFAULT_CC, get_language()))
    return f"+{cc} {d}"


def validate_stored(stored) -> str:
    """للطبقة المنطقية: يقبل الصيغة المخزّنة أو فاضي، ويرفض غيرها."""
    s = (stored or "").strip()
    if not s:
        return ""
    m = re.match(r"^\+(\d+)\s(\d+)$", s)
    if not m:
        raise ValidationError("صيغة رقم الهاتف غير صحيحة")
    return join_phone(m.group(1), m.group(2))
