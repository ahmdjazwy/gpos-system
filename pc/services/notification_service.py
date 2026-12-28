# -*- coding: utf-8 -*-
"""خدمة التنبيهات الداخلية (مخزون ناقص حالياً)."""
from typing import List

from modules.dashboard.notifications import current_notifications


def get_notifications() -> List[str]:
    return current_notifications()
