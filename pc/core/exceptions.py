# -*- coding: utf-8 -*-
"""استثناءات موحدة للمشروع."""


class GPOSError(Exception):
    """أساس كل أخطاء البرنامج."""


class AuthError(GPOSError):
    """فشل تسجيل الدخول."""


class PermissionDenied(GPOSError):
    """لا توجد صلاحية لهذه العملية."""


class ValidationError(GPOSError):
    """بيانات غير صحيحة من المستخدم."""


class NotFound(GPOSError):
    """السجل المطلوب غير موجود."""


class InsufficientStock(GPOSError):
    """المخزون لا يكفي لإتمام البيع."""

    def __init__(self, product_name: str, available: float):
        super().__init__(f"المخزون لا يكفي للصنف: {product_name} (المتاح: {available:g})")
        self.product_name = product_name
        self.available = available


class NeedsApproval(ValidationError):
    """العملية تحتاج موافقة المدير (رقم/كلمة سر المدير)."""
