"""Which language Elyrii should reply in, for the per-message language hint.

Dependency-free: used by kafka_bridge (production), prepare_data (training
rows) and the behaviour gate, so all three send the same hint.
"""
import re
from typing import Optional

LANGUAGE_NAMES = {"fr": "French", "en": "English"}

_FR_WORDS = {
    "je", "tu", "vous", "il", "elle", "nous", "le", "la", "les", "un", "une", "des", "du", "de", "et",
    "est", "pas", "que", "qui", "pour", "avec", "ce", "ça", "cela", "mais", "très", "ton", "ta", "tes",
    "mon", "ma", "mes", "ne", "dans", "sur", "au", "aux", "si", "es", "suis", "peux", "veux", "moi",
    "toi", "votre", "vos", "ou", "où", "comme", "aussi", "quelqu'un", "parce", "être", "avoir",
}
_EN_WORDS = {
    "the", "and", "you", "is", "are", "to", "of", "that", "it", "i", "my", "your", "not", "for",
    "with", "this", "what", "have", "can", "be", "if", "me", "do", "it's", "i'm", "you're", "about",
    "there", "feel", "feeling", "would", "could", "will", "someone", "right", "now", "here", "so",
}


def detect_language(text: str) -> str:
    """Rough fr/en detector from function words: "fr", "en", "mixed" or "unknown"."""
    words = re.findall(r"[a-zàâçéèêëîïôûùüÿœ']+", text.lower())
    fr = sum(w in _FR_WORDS or bool(re.match(r"^(j|c|n|l|d|qu|m|t|s)'", w)) for w in words)
    en = sum(w in _EN_WORDS for w in words)
    if fr + en < 3:
        return "unknown"
    if fr >= 2 * en:
        return "fr"
    if en >= 2 * fr:
        return "en"
    return "mixed"


def normalize_language(value) -> Optional[str]:
    """App setting ("fr", "fr-FR", "en_US"...) to "fr"/"en", or None."""
    if not isinstance(value, str):
        return None
    value = value.strip().lower()
    return next((code for code in LANGUAGE_NAMES if value == code or value.startswith(code + "-")
                 or value.startswith(code + "_")), None)


def reply_language(message: str, setting=None) -> Optional[str]:
    """The message's own language when it is clear, else the user's app setting.

    A French-app user who writes in English gets English; a short message
    ("ok", "merci") falls back to the setting.
    """
    detected = detect_language(message) if isinstance(message, str) else "unknown"
    return detected if detected in LANGUAGE_NAMES else normalize_language(setting)
