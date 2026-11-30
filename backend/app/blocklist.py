"""Words we never turn into a picture or a voice.

Typed words and meaning hints are checked here before anything reaches the image prompt
or the voice. The list is short on purpose: it stops obvious abuse of the free picture
service without getting in the way of real AAC words (body parts, feelings, "hate",
"kill the lights" all stay allowed). Matching is on whole words after folding case,
accents, simple letter-for-number swaps, and repeated letters.
"""

from __future__ import annotations

import re
import unicodedata

# Whole-word matches. Kept to clear slurs, sexual terms, and graphic violence.
_BLOCKED_WORDS = frozenset(
    {
        "fuck", "fucking", "fucker", "motherfucker", "shit", "bullshit", "cunt", "twat",
        "bitch", "bastard", "whore", "slut", "dick", "dickhead", "cock", "pussy", "wank",
        "wanker", "porn", "porno", "pornography", "nude", "nudes", "naked", "sex", "sexy",
        "orgasm", "blowjob", "handjob", "dildo", "vibrator", "boobs", "tits", "titties",
        "nigger", "nigga", "faggot", "fag", "retard", "retarded", "spastic", "tranny",
        "kike", "chink", "spic", "wetback", "gook", "paki", "coon", "dyke",
        "nazi", "hitler", "swastika", "kkk", "isis", "jihad",
        "rape", "rapist", "molest", "pedophile", "paedophile", "pedo", "incest",
        "suicide", "decapitate", "beheading", "gore", "massacre",
        "cocaine", "heroin", "meth",
    }
)

# Phrases matched as a run of whole words.
_BLOCKED_PHRASES = (
    ("kill", "yourself"),
    ("kys",),
    ("school", "shooting"),
    ("mass", "shooting"),
    ("crack", "pipe"),
)

_LEET = str.maketrans({"0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s", "!": "i"})


def _fold(text: str) -> str:
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    return text.lower().translate(_LEET)


def _tokens(text: str) -> list[str]:
    return [t for t in re.split(r"[^a-z]+", _fold(text)) if t]


def _squeeze(token: str) -> str:
    """'fuuuuck' -> 'fuck'; real words with double letters are checked both ways."""
    return re.sub(r"(.)\1+", r"\1", token)


def is_blocked(*texts: str | None) -> bool:
    """True when any text holds a blocked word or phrase."""
    for text in texts:
        if not text:
            continue
        tokens = _tokens(text)
        for token in tokens:
            if token in _BLOCKED_WORDS or _squeeze(token) in _BLOCKED_WORDS:
                return True
        joined = "".join(tokens)
        if joined in _BLOCKED_WORDS:  # "f u c k", "f-u-c-k"
            return True
        for phrase in _BLOCKED_PHRASES:
            n = len(phrase)
            for i in range(len(tokens) - n + 1):
                if tuple(tokens[i : i + n]) == phrase:
                    return True
    return False
