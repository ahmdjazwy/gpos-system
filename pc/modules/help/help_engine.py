# -*- coding: utf-8 -*-
"""محرك المساعدة: مطابقة أسئلة المستخدم مع الأسئلة الجاهزة (بدون إنترنت) حسب دوره.

الواجهة قابلة للتبديل: أي خلفية (مثل ذكاء اصطناعي) تنفّذ AssistantBackend.answer.
الافتراضي OfflineFAQBackend. الذكاء الاصطناعي معطل افتراضياً ولا يُرسل شي إلا بموافقة المدير.
"""
import re
from typing import Dict, List, Optional

from modules.help.faq_data import FAQ

_DIACRITICS = re.compile(r"[\u064B-\u0652\u0640]")
_STOP = {"كيف", "ايش", "شنو", "وين", "هل", "ما", "من", "في", "على", "الى", "عن", "هذا", "هذه", "انا",
         "اريد", "ابي", "نبي", "نبغي", "اقدر", "لو", "ليش", "لماذا", "و", "ان", "او", "كم", "مع", "بعد"}


def normalize(text: str) -> str:
    t = _DIACRITICS.sub("", text or "")
    for a, b in (("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه"), ("ؤ", "و"), ("ئ", "ي")):
        t = t.replace(a, b)
    return t.lower()


def _stem(word: str) -> str:
    for p in ("وال", "بال", "كال", "فال", "لل", "ال"):
        if word.startswith(p) and len(word) - len(p) >= 3:
            word = word[len(p):]
            break
    for s in ("ات", "ون", "ين", "ها", "ه"):
        if word.endswith(s) and len(word) - len(s) >= 3:
            word = word[: -len(s)]
            break
    return word


def tokens(text: str) -> List[str]:
    words = re.findall(r"[\w]+", normalize(text))
    return [_stem(w) for w in words if w not in _STOP and len(w) > 1]


def entries_for(role: str) -> List[Dict]:
    return [e for e in FAQ if role in e["roles"]]


class AssistantBackend:
    name = "base"

    def answer(self, question: str, role: str, limit: int = 3) -> List[Dict]:
        raise NotImplementedError


class OfflineFAQBackend(AssistantBackend):
    name = "offline"

    def answer(self, question: str, role: str, limit: int = 3) -> List[Dict]:
        qt = set(tokens(question))
        if not qt:
            return []
        scored = []
        for e in entries_for(role):
            title = set(tokens(e["q"]))
            kw = set(tokens(e["kw"]))
            body = set(tokens(e["a"]))
            score = 3.0 * len(qt & title) + 2.0 * len(qt & kw) + 0.5 * len(qt & body)
            # مطابقة جزئية (بداية الكلمة) للأخطاء الإملائية الخفيفة
            for t in qt:
                if len(t) >= 4 and any(k.startswith(t) or t.startswith(k) for k in kw | title if len(k) >= 4):
                    score += 0.7
            if score > 0:
                scored.append((score, e))
        scored.sort(key=lambda x: -x[0])
        return [e for s, e in scored[:limit] if s >= 2.0]


_backends = {"offline": OfflineFAQBackend()}


def register_backend(backend: AssistantBackend) -> None:
    _backends[backend.name] = backend


def get_backend(name: Optional[str] = None) -> AssistantBackend:
    return _backends.get(name or "offline", _backends["offline"])


def ask(question: str, role: str, limit: int = 3) -> List[Dict]:
    """السؤال يمر دائماً على الخلفية المفعّلة؛ إن فشلت أو لم تفعّل نرجع للأسئلة الجاهزة."""
    from modules.help import ai_settings

    backend_name = ai_settings.active_backend_name(role)
    try:
        res = get_backend(backend_name).answer(question, role, limit)
        if res or backend_name == "offline":
            return res
    except Exception:
        pass
    return get_backend("offline").answer(question, role, limit)
