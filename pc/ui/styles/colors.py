# -*- coding: utf-8 -*-
"""ألوان G-POS Pro: ثيم داكن ذهبي (افتراضي) وثيم فاتح."""

_PALETTES = {
    "dark": dict(
        BG="#12100d", PANEL="#1d1a16", PANEL2="#26221c", LINE="#3a332a",
        GOLD="#d4af5e", GOLD2="#c9a24b", GOLD_DARK="#a8853d",
        TEXT="#f3ead9", MUTED="#a89a83",
        RED="#e05c5c", RED_DARK="#b84444", GREEN="#5cc98a", BLUE="#6aa8e0",
        DARK_TEXT="#12100d",
    ),
    "light": dict(
        BG="#f4efe4", PANEL="#fffdf7", PANEL2="#ece5d4", LINE="#d8cdb4",
        GOLD="#a8853d", GOLD2="#c9a24b", GOLD_DARK="#8f6f2f",
        TEXT="#26201a", MUTED="#7d6f57",
        RED="#c04040", RED_DARK="#a83232", GREEN="#2e8b57", BLUE="#3d6d9e",
        DARK_TEXT="#12100d",
    ),
    # ---- ثيمات حديثة ----
    "navy": dict(   # كحلي عميق + أزرق كهربائي
        BG="#0b1220", PANEL="#111a2e", PANEL2="#182540", LINE="#26365a",
        GOLD="#60a5fa", GOLD2="#2563eb", GOLD_DARK="#1d4ed8",
        TEXT="#e8eefc", MUTED="#8da0c4",
        RED="#f26b6b", RED_DARK="#d44a4a", GREEN="#3ddc97", BLUE="#7cc4ff",
        DARK_TEXT="#ffffff",
    ),
    "emerald": dict(   # زمردي داكن
        BG="#07130f", PANEL="#0e1f19", PANEL2="#153028", LINE="#234a3d",
        GOLD="#34d399", GOLD2="#047857", GOLD_DARK="#065f46",
        TEXT="#e6f7f0", MUTED="#86b3a2",
        RED="#f87171", RED_DARK="#d65555", GREEN="#4ade80", BLUE="#67c1f5",
        DARK_TEXT="#ffffff",
    ),
    "clean": dict(   # فاتح نظيف
        BG="#f3f6fb", PANEL="#ffffff", PANEL2="#e8eef7", LINE="#d3dcea",
        GOLD="#1d4ed8", GOLD2="#2563eb", GOLD_DARK="#1e40af",
        TEXT="#1b2433", MUTED="#5f6e86",
        RED="#d03a3a", RED_DARK="#b02e2e", GREEN="#1f9d62", BLUE="#2f6fd0",
        DARK_TEXT="#ffffff",
    ),
}

# أسماء الثيمات للعرض في الإعدادات (المفتاح -> الاسم)
THEME_NAMES = {
    "dark": "كلاسيكي ذهبي داكن", "light": "كلاسيكي ذهبي فاتح",
    "navy": "كحلي وأزرق كهربائي", "emerald": "زمردي داكن", "clean": "فاتح نظيف",
}
LIGHT_THEMES = ("light", "clean")

MODE = "dark"

# ألوان التمييز الجاهزة: الاسم -> لون أساسي (GOLD2). الباقي يُشتق منه.
ACCENTS = {
    "gold": ("ذهبي", "#c9a24b"), "blue": ("أزرق", "#4f8fd6"), "green": ("أخضر", "#3fa66b"),
    "red": ("أحمر", "#d1495b"), "purple": ("بنفسجي", "#8e6bd1"), "orange": ("برتقالي", "#e08a2e"),
    "teal": ("تركوازي", "#2fa5a0"), "pink": ("وردي", "#d86aa0"),
}
# خلفيات الوضع الداكن: الاسم -> (BG, PANEL, PANEL2, LINE)
DARK_BGS = {
    "warm": ("أسود دافئ", ("#12100d", "#1d1a16", "#26221c", "#3a332a")),
    "black": ("أسود فحمي", ("#0b0b0c", "#161617", "#202022", "#343437")),
    "navy": ("كحلي", ("#0d1220", "#151c2e", "#1d2640", "#2f3a58")),
    "graphite": ("رمادي غامق", ("#17181a", "#222427", "#2c2f33", "#40444a")),
}


def _hex_ok(value: str) -> bool:
    v = (value or "").strip()
    return len(v) == 7 and v[0] == "#" and all(c in "0123456789abcdefABCDEF" for c in v[1:])


def _mix(hex_color: str, target: int, ratio: float) -> str:
    h = hex_color.lstrip("#")
    rgb = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    out = [round(c + (target - c) * ratio) for c in rgb]
    return "#%02x%02x%02x" % tuple(out)


def accent_shades(base: str, mode: str = "dark") -> dict:
    """GOLD (للنصوص والعناوين)، GOLD2 (الأزرار)، GOLD_DARK (hover)."""
    if mode == "light":
        return dict(GOLD=_mix(base, 0, 0.2), GOLD2=base, GOLD_DARK=_mix(base, 0, 0.35))
    return dict(GOLD=_mix(base, 255, 0.15), GOLD2=base, GOLD_DARK=_mix(base, 0, 0.2))


def _contrast_text(base: str) -> str:
    h = base.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return "#12100d" if (0.299 * r + 0.587 * g + 0.114 * b) > 140 else "#ffffff"


def apply_palette(mode: str = "dark", accent: str = "gold", accent_custom: str = "",
                  dark_bg: str = "warm") -> None:
    """يبدل لوحة الألوان على مستوى الموديول؛ يطبق بالكامل بعد إعادة التشغيل."""
    global MODE
    MODE = mode if mode in _PALETTES else "dark"
    pal = dict(_PALETTES[MODE])
    if accent == "custom" and _hex_ok(accent_custom):
        base = accent_custom.strip()
    elif accent in ACCENTS:
        base = ACCENTS[accent][1]
    else:
        base = None
    if base and accent != "gold" and MODE in ("dark", "light"):
        pal.update(accent_shades(base, "light" if MODE == "light" else "dark"))
        pal["DARK_TEXT"] = _contrast_text(base)
    if MODE == "dark" and dark_bg in DARK_BGS and dark_bg != "warm":
        pal["BG"], pal["PANEL"], pal["PANEL2"], pal["LINE"] = DARK_BGS[dark_bg][1]
    globals().update(pal)


apply_palette("dark")
