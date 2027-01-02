"""
Elyrii System Prompt Script
===========================

Retrieve and construct system prompt based on version.
"""

import logging
import json
import os

try:
    from .language import LANGUAGE_NAMES
except ImportError:  # kafka_bridge runs with elyrii_ai/ as the working directory.
    from prompt.language import LANGUAGE_NAMES

__LATEST = int(os.getenv("PROMPT_VERSION", "1"))

logging.basicConfig(
    level=logging.INFO, format="%(asctime)s - %(levelname)s - %(message)s"
)
logger = logging.getLogger(__name__)

BASE_DIR = os.path.dirname(os.path.abspath(__file__))


def get_file_from_version(
    ext: str, version: int, name: str = "", subversion: int = -1
) -> str:
    """
    Constructs a filename string based on versioning parameters.

    Args:
        ext (str): The file extension (e.g., "json").
        version (int): The major version number.
        name (str, optional): A prefix name for the file. Defaults to "".
        subversion (int, optional): The sub-version number. If negative, it is ignored. Defaults to -1.

    Returns:
        str: The formatted filename. Returns an empty string if the version is negative.
    """
    file = ""

    if version < 0:
        logger.error("Version can't be negative")
        return file
    if subversion >= 0:
        file = f"{name}v{version}.{subversion}.{ext}"
    else:
        file = f"{name}v{version}.{ext}"
    return file


def get_system_prompt(version: int = __LATEST, language: str = None) -> str:
    """
    Loads and combines the persona and policy configuration files into a single system prompt.

    Args:
        version (int, optional): The version of the configuration files to load. Defaults to __LATEST.
        language (str, optional): "fr" or "en", the language to reply in. Versions whose policy
            defines a "language_hint" append it ("Reply in French."); others ignore it, so v1
            output never changes.

    Returns:
        str: The combined system prompt string consisting of the first element of the persona and policy.

    Raises:
        RuntimeError: If there is an error loading either the persona or policy files.
    """
    try:
        path = os.path.join(BASE_DIR, "persona", get_file_from_version("json", version))
        persona = json.load(open(path))
    except Exception as e:
        logger.error(f"Error loading persona: {e}")
        raise RuntimeError
    try:
        path = os.path.join(BASE_DIR, "policy", get_file_from_version("json", version))
        policy = json.load(open(path))
    except Exception as e:
        logger.error(f"Error loading policy: {e}")
        raise RuntimeError

    prompt = compose_prompt(persona.get("persona", ""), policy.get("policy", ""))
    return prompt + language_hint_line(policy, language)


def language_hint_line(policy: dict, language: str = None) -> str:
    """"\n\nThe user is writing in French. Reply in French." when the policy defines a
    language_hint and the language is known; "" otherwise."""
    hint = policy.get("language_hint")
    name = LANGUAGE_NAMES.get(language) if language else None
    return f"\n\n{hint.format(language=name)}" if hint and name else ""


def get_language_hints(version: int = __LATEST) -> dict:
    """Per-language hint lines for a prompt version, e.g. {"fr": "...", "en": "..."};
    empty strings for versions without a language_hint (v1)."""
    path = os.path.join(BASE_DIR, "policy", get_file_from_version("json", version))
    with open(path) as stream:
        policy = json.load(stream)
    return {code: language_hint_line(policy, code) for code in LANGUAGE_NAMES}


def compose_prompt(persona, policy) -> str:
    """Join persona and policy.

    A string policy (v1) is joined with a space, as it always was. A list policy
    (v2+) is rendered as a bulleted block after a blank line, which a 7B model
    follows more reliably than one run-on paragraph.
    """
    if isinstance(policy, list):
        rules = "\n".join(f"- {rule.strip()}" for rule in policy if str(rule).strip())
        return f"{persona.strip()}\n\n{rules}".strip()
    return f"{persona} {policy}".strip()
