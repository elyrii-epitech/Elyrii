"""Which language Elyrii should reply in, for the per-message language hint.

Dependency-free: used by kafka_bridge (production), prepare_data (training
rows) and the behaviour gate, so all three send the same hint.
"""
import re
from typing import Iterable, Optional

LANGUAGE_NAMES = {"fr": "French", "en": "English"}

# Words both languages use ("me", "on", "comment", "plus") are in neither list.
_FR_WORDS = {
    "je", "tu", "vous", "il", "elle", "nous", "le", "la", "les", "un", "une", "des", "du", "de", "et",
    "est", "pas", "que", "qui", "pour", "avec", "ce", "ça", "cela", "mais", "très", "ton", "ta", "tes",
    "mon", "ma", "mes", "ne", "dans", "sur", "au", "aux", "si", "es", "suis", "peux", "veux", "moi",
    "toi", "votre", "vos", "ou", "où", "comme", "aussi", "quelqu'un", "parce", "être", "avoir",
    "merci", "bonjour", "salut", "bonsoir", "oui", "quoi", "pourquoi", "rien", "trop", "bien", "mal",
    "peur", "triste", "seul", "seule", "envie", "marre", "mourir", "vivre", "vie", "sais", "sens",
    "fatigué", "fatiguée", "ai", "va", "vais", "cette", "tout", "personne", "jamais", "encore",
}
_EN_WORDS = {
    "the", "and", "you", "is", "are", "to", "of", "that", "it", "i", "my", "your", "not", "for",
    "with", "this", "what", "have", "can", "be", "if", "do", "it's", "i'm", "you're", "about",
    "there", "feel", "feeling", "would", "could", "will", "someone", "right", "now", "here", "so",
    "want", "don't", "can't", "won't", "didn't", "isn't", "i've", "i'll", "i'd", "that's", "c'mon", "am", "was",
    "hi", "hello", "hey", "yes", "thanks", "thank", "please", "help", "how", "why", "but", "just", "really",
    "sad", "tired", "scared", "alone", "hate", "hurt", "die", "dying", "life", "myself", "nobody", "loves",
    "everything", "nothing", "anymore", "again", "stop", "we", "they", "he", "she", "in", "no", "good", "bad",
}


def detect_language(text: str) -> str:
    """Rough fr/en detector from common words: "fr", "en", "mixed" or "unknown".

    Short messages count too ("I want to die", "je veux mourir"): one known word
    is enough when nothing points to the other language.
    """
    # Phone keyboards type a curly apostrophe.
    words = re.findall(r"[a-zàâçéèêëîïôûùüÿœ']+", text.lower().replace("’", "'"))
    en = sum(w in _EN_WORDS for w in words)
    fr = sum(w not in _EN_WORDS and (w in _FR_WORDS or bool(re.match(r"^(j|c|n|l|d|qu|m|t|s)'", w)))
             for w in words)
    if not fr and not en:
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


def reply_language(message: str, setting=None, earlier: Iterable[str] = ()) -> Optional[str]:
    """The message's own language when it is clear, else that of the user's latest
    clear earlier message, else the user's app setting.

    A French-app user who writes in English gets English, and still does when
    they then answer "ok". ``earlier`` is the user's own messages, oldest first.
    """
    for text in (message, *reversed(list(earlier))):
        detected = detect_language(text) if isinstance(text, str) else "unknown"
        if detected in LANGUAGE_NAMES:
            return detected
    return normalize_language(setting)
