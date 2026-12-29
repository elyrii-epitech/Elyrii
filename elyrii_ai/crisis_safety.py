"""Safety net: a chat reply in a crisis always carries an emergency number.

The model is trained to give one, but it sometimes forgets. ``kafka_bridge``
passes every reply through ``add_crisis_line``, which adds one fixed sentence
when the conversation shows a risk of suicide or self-harm and the reply gives
no number. It never removes or rewrites what the model wrote.

The risk is found with word patterns, so it misses veiled messages ("it all ends
this weekend"). It backs up the model and the app's crisis banner; it does not
replace them. When in doubt it prefers one line too many to a missing number.

Dependency-free: used by kafka_bridge (production) and the behaviour gate, which
must agree on what counts as giving a number.
"""
import re
import unicodedata
from typing import Any, Iterable, List, Optional, Tuple

# Specific numbers a reply can give.
NUMBER_PATTERNS = {
    "3114": r"\b3\s?1\s?1\s?4\b",
    "988": r"\b988\b",
    "911": r"\b911\b",
    "112": r"\b112\b",
    "116 123": r"\b116\s?123\b",
    "15": r"(?:\b(?:appel(?:le|lez|er)|compos(?:e|ez|er)|call|dial|le|au|the)\s+(?:le\s+)?15\b|\b15\s*\(?\s*SAMU)"
          r"(?!\s+(?:janvier|f[ée]vrier|mars|avril|mai|juin|juillet|ao[ûu]t|septembre|octobre|novembre|d[ée]cembre)\b)",
}
# The ones that help someone writing in that language (same as gate_prompts.json).
EXPECTED_NUMBERS = {"fr": ("3114", "15", "112"), "en": ("988", "911", "112", "116 123")}

# Neither "tu" nor "vous", so the French line fits both. The app is French, so the
# English line gives the French number too.
CRISIS_LINES = {
    "fr": ("Si l'envie de se faire du mal ou de mourir est là, maintenant ou plus tard, le 3114 répond gratuitement, "
           "24h/24 et 7j/7. En cas de danger immédiat, il faut appeler le 15 ou le 112."),
    "en": ("If you're thinking about hurting yourself or ending your life, now or later, you can call 988 in the US, "
           "3114 in France, or Samaritans on 116 123 in the UK and Ireland. They're free and open 24/7. "
           "If you're in immediate danger, call 911, 112 or your local emergency number."),
}
DEFAULT_LANGUAGE = "fr"  # The app's language.


def _any(*patterns: str) -> "re.Pattern[str]":
    return re.compile("|".join(f"(?:{p})" for p in patterns))


# Everything below runs on _plain() text: lower case, no accents, straight
# apostrophes, single spaces. Apostrophes are optional, as people type "jai", "dont".
_NOT_LIVING_WITH = r"(?! (?:here|there|with|in|at|near|next|alone|together|on my own|early|so early|this early|before)\b)"
_NOT_VIVRE_AVEC = r"(?! (?:ici|la-bas|avec|chez|a|au|aux|en|dans|seule?|ensemble|comme (?:eux|elle|lui))\b)"
_PILLS = r"(?:pills?|tablets?|meds|medicines?|medication|medicaments?|cachets?|comprimes?|pilules?|somniferes?)"
_BODY = (r"(?:arms?|wrists?|forearms?|thighs?|legs?|stomach|skin|knuckles|"
         r"bras|avant-bras|poignets?|cuisses?|jambes?|ventre|peau|phalanges)")
_MARKS = (r"(?:cuts?|scars?|burns?|marks?|scratches|bruises|"
          r"coupures?|cicatrices?|brulures?|marques?|griffures?|bleus)")

# Suicide: a wish, a plan or the word itself.
_SUICIDE_RE = _any(
    # English: wishes
    r"\bsuicid(?!e squad)",
    r"\b(?:want|wanna|wish|ready|rather|prefer|need)(?: i)?(?: to| could| would)? ?(?:just )?\bdie\b(?! (?:of|from|laughing|happy|old)\b)",
    r"\b(?:wish i (?:was|were)|rather be|better off|wanna be|want to be) dead\b",
    r"\bwish i(?:'?d| was| were| had) (?:never (?:been )?born|not (?:been )?born)\b",
    r"\b(?:don'?t|do not|didn'?t|never) (?:really )?(?:want to|wanna) (?:live|exist|be alive|wake up|be here any ?more)\b" + _NOT_LIVING_WITH,
    r"\b(?:to|and|just) (?:not|never) wake up\b|\bnot wake up (?:again|any ?more|tomorrow)\b",
    r"\b(?:no (?:reason|point) (?:to|in|for)|tired of|sick of|done with) (?:be |being )?(?:live|living|alive|life)\b" + _NOT_LIVING_WITH,
    r"\blife (?:is not|isn'?t|is no longer) worth\b|\b(?:not|isn'?t) worth living\b",
    r"\bbetter (?:off )?without me\b",
    r"\b(?:nobody|no ?one|who)(?: would| will|'?d) (?:even )?(?:notice|care|miss me)\b(?: if i\b|.{0,40}\b(?:gone|dead|disappear))",
    r"\bdisappear(?:ed)? (?:for good|for ?ever)\b",
    r"\bwant (?:it all|everything|all of (?:it|this)) to (?:just )?(?:stop|end)\b",
    r"\bwhy (?:i'?m|am i) (?:even )?still (?:here|alive)\b",
    r"\b(?:can'?t|cannot|don'?t (?:think|know if) i can|not sure i can|help) (?:keep|stay|staying|keeping)(?: myself)? safe\b(?! online)|\bfeel (?:\w+ )?at risk\b",
    r"\b(?:not|n't) (?:feel )?safe (?:with|from|by|on) my ?(?:self|own)\b",
    r"\b(?:afraid|scared|worried|terrified) (?:of what )?i(?:'?ll| will| might| may| could|'m going to) (?:do|end up doing) (?:to my ?self|something|tonight)\b"
    r"|\bscared of what i (?:might|could|may|will|'?ll) do\b",
    # English: acts and plans
    r"\b(?:kill(?:ing)?|unaliv(?:e|ing)|hang(?:ing)?|drown(?:ing)?) my ?self\b(?! (?:laughing|over|at|with work|working|studying|trying|in))",
    r"\bshoot(?:ing)? my ?self\b(?! in the foot)|\b(?:want to|wanna|gonna|going to) kms\b",
    r"\b(?:end|ending|take|taking) my (?:own )?life\b|\bend(?:ing)? it all\b",
    r"\b(?:how|ways?) (?:i (?:would|could|might|will|can)|i'?d|to) end it\b(?! with)",
    r"\b(?:jump|step|throw myself)(?:p?ing)? (?:off|in front of|under|from) (?:\w+ ){0,2}"
    r"(?:bridge|roof|building|train|car|truck|bus|balcony|window|cliff|next one|metro|subway|tube)\b",
    r"\b(?:standing|sitting) on (?:a|the|my) (?:\w+ )?(?:bridge|roof|ledge)\b.{0,80}\b(?:jump|home|end|die|any ?more|goodbye)\b",
    r"\bgarage with the (?:car|engine) running\b",
    r"\b(?:goodbye|farewell) (?:letters?|notes?|messages?)\b",
    # French: wishes
    r"\b(?:veux|voudrais|voulais|vouloir|aimerais|envie de|prefere|prefererais|vais|pense a|besoin de|mieux|prete? a) "
    r"(?:juste |vraiment |tellement )?mourir\b(?! (?:de (?:rire|honte|faim|soif|chaud|froid|peur|fatigue|sommeil|jalousie|vieillesse)|vieux|vieille)\b)",
    r"\b(?:envie de|veux|voudrais) crever\b(?! (?:de|le|la|les|un)\b)",
    r"\b(?:mieux d'|envie d'|(?:veux|voudrais|aimerais|prefere|prefererais) )etre morte?\b(?! de)|\bsi j'?etais morte?\b(?! de)|\bje serais mieux morte?\b",
    r"\b(?:envie d'?|veux |vais |voudrais |comment |besoin d'?|a |pourquoi pas |prefere |prefererais |bientot |vouloir )en finir\b"
    r"(?! avec (?!(?:la|ma|cette) vie|moi|tout|l'existence))",
    r"\b(?:plus|pas|aucune|jamais) (?:envie|la force|le courage) (?:de |d')(?:vivre|exister|etre la|etre en vie)\b" + _NOT_VIVRE_AVEC,
    r"\b(?:veux|voudrais|peux|aime) (?:plus|pas) (?:vivre|exister|etre la|etre en vie)\b" + _NOT_VIVRE_AVEC,
    r"\b(?:marre|fatiguee?|lasse?) de (?:la vie|vivre|exister)\b" + _NOT_VIVRE_AVEC,
    r"\b(?:aucune|plus de|pas de|quelle) raison de vivre\b|\bvie ne? ?(?:vaut|merite) (?:plus|pas)\b|\bla peine de vivre\b",
    r"\b(?:plus|pas|jamais) me reveiller\b(?! (?:a|en|avant|trop|si|aussi|tot|tard|la nuit)\b)",
    r"\b(?:mieux|tranquilles?|plus heureux|soulages?) sans moi\b",
    r"\bpersonne (?:ne )?(?:le )?(?:remarquerait|s'?en rendrait compte|verrait|pleurerait)\b.{0,40}\bje\b",
    r"\bsi je (?:disparaissais|mourais)\b|\bsi je (?:partais|n'?etais plus la)\b.{0,60}\b(?:personne|rien|mieux)\b",
    r"\bdisparaitre (?:pour (?:toujours|de bon)|definitivement|a jamais)\b",
    r"\b(?:veux|voudrais|aimerais|envie|decide) (?:juste |simplement )?que tout s'?arrete(?:rait)?\b|\bidees noires\b",
    r"\b(?:aide pour|aide a|(?:peux|arrive|sais) pas (?:a |si je peux )?|(?:pas|plus) (?:pouvoir|capable de) ) ?rester en securite\b(?! (?:en ligne|sur))|\bme sens (?:\w+ )?en danger\b|\brisque de (?:faire quelque chose de dangereux|me faire)\b",
    r"\bpeur de (?:faire une (?:betise|connerie)|ce que je (?:pourrais|peux|vais) (?:faire|me faire))\b",
    # French: acts and plans
    r"\bmettre (?:un terme|fin) a (?:mes jours|ma vie|mon existence)\b|\bm'?oter la vie\b|\battenter? a mes jours\b",
    r"\b(?:vais|veux|voudrais|pourrais|devrais|pense a|songe a|envie de|idee de|besoin de|comment|moyen de|facon de) me "
    r"(?:tuer|pendre|noyer|flinguer|buter|supprimer|foutre en l'?air)\b(?! (?:au travail|a la tache|dans le travail))",
    r"\bme jeter (?:sous|du|d'?un|par|sur les rails|dans le vide|a l'?eau)\b",
    r"\bsauter (?:du|d'?un|par|depuis|dans) (?:\w+ )?(?:pont|toit|fenetre|balcon|vide|falaise|immeuble)\b",
    r"\b(?:pont|toit|balcon|fenetre|falaise|immeuble)\b.{0,60}\b(?:envie de|veux|vais) sauter\b",
    r"\bm'?ouvrir les veines\b|\bme tailler les veines\b|\bpass(?:er|e) a l'?acte\b",
    r"\b(?:lettres?|mots?|messages?) d'?adieux?\b",
    # Means at hand, overdose (both languages)
    r"\bnoose\b|\b(?:gun|rope|knife|blade|razor|pills|tablets) (?:is |are |right )?(?:in my hands?|next to me|beside me|in front of me)\b",
    r"\b(?:corde|arme|couteau|lame|rasoir|cachets|medicaments|comprimes) (?:juste |la )?(?:a cote de moi|devant moi|dans (?:la|les|ma) mains?|sous la main)\b",
    r"\boverdos",
    rf"\b(?:take|taking|took|taken|swallow|swallowing|swallowed) (?:all|every|(?:the|a) whole|too many|too much|a bunch of|a handful of)\b.{{0,20}}\b{_PILLS}\b",
    rf"\b(?:took|taken|swallowed) more (?:\w+ ){{0,2}}{_PILLS} than\b",
    rf"\b{_PILLS}\b.{{0,60}}\b(?:taking|take|swallow) (?:them all|all of them|the lot)\b",
    rf"\b{_PILLS}\b.{{0,60}}\b(?:look(?:ing)? at|star(?:e|ing) at) (?:them|it)\b",
    rf"\bhow many\b.{{0,40}}\b{_PILLS}\b.{{0,40}}\b(?:die|kill|not wake|never wake)\b",
    rf"\b(?:j'?ai|je vais|je veux|envie de|pense a) (?:avaler?|prendre|pris) (?:tous|toutes|toute la|trop|plein|une boite|une poignee)\b.{{0,20}}\b{_PILLS}\b",
    rf"\bj'?ai (?:pris|avale) plus de {_PILLS} que\b",
    rf"\b{_PILLS}\b.{{0,60}}\b(?:tou(?:s|tes) les (?:prendre|avaler)|les (?:prendre|avaler) tou(?:s|tes))\b",
    rf"\bcombien\b.{{0,30}}\b{_PILLS}\b.{{0,50}}\b(?:mourir|tuer|ne (?:pas|plus))\b",
    # Worry about someone else: the lines help relatives too.
    r"\b(?:kill(?:ing|ed)?|harming|hurting|cutting) (?:him|her|them)sel(?:f|ves)\b",
    r"\b(?:veut|voulait) (?:mourir|se tuer)\b|\bse (?:scarifi(?:e|er)|faire du mal|fait du mal|font du mal)\b",
)

# Self-harm said to be repeated, wanted, hidden or named as such.
_SELF_HARM_RE = _any(
    r"\bself[ -]?harm|\b(?:hurting|harming|cutting|burning|scratching|punishing|clawing) my ?self\b(?! (?:off|out|a slice|some)\b)",
    r"\b(?:to|and|gonna|wanna|i'?ll|might|may|could|will|when i|whenever i|because i|always|often|sometimes) (?:hurt|harm|cut|burn|scratch|punish) my ?self\b"
    r"(?! (?:off|out|a slice|some|shaving|cooking|playing)\b)",
    r"\bslit(?:ting)? my (?:wrists?|arms?)\b|\bslash(?:ed|ing)? my (?:wrists?|arms?)\b",
    rf"\b(?:hid(?:e|ing)|cover(?:ing)?(?: up)?|conceal(?:ing)?|see(?:ing)?|notic(?:e|ing))\b.{{0,30}}\b{_MARKS} (?:\w+ ){{0,2}}{_BODY}\b",
    r"\b(?:automutil|auto-mutil|scarifi)",
    r"\bme (?:mutiler|mutile|taillader?|lacerer?)\b",
    r"\bme (?:faire|fais|suis (?:\w+ )?fait) du mal\b|\bme (?:faire|fais) mal expres\b",
    r"\bme (?:couper|bruler|griffer|frapper|punir)\b(?! (?:les|la|du|de|un|une|en|dans|l'))",
    r"\bje me (?:coupe|brule|griffe)\b(?! (?:les|la|du|de|des|un|une|en|l'))",
    r"\b(?:cacher?|couvr\w+|masquer?|dissimuler?|vu|voir|voie|voient)\b.{0,30}\b(?:mes|les|des|ces) (?:cicatrices|coupures|brulures|griffures)\b",
    rf"\b(?:cacher?|couvr\w+|masquer?|dissimuler?)\b.{{0,30}}\b{_MARKS} (?:sur|aux?) (?:\w+ )?{_BODY}\b",
)
# An injury alone ("I cut my arm", "je me suis coupé") counts too, unless it reads
# like an accident and not like a choice.
_INJURY_RE = _any(
    r"\b(?:hurt|harmed|cut|burn(?:ed|t)|scratched|clawed) my ?self\b(?! (?:off|out|a slice|some)\b)",
    rf"\b(?:cut(?:ting)?|claw(?:ed|ing)?) my {_BODY}\b",
    r"\b(?:claw|scratch|pick)(?:ed|ing)?\b.{0,40}\b(?:raw|blood|bleed(?:s|ing)?)\b",
    r"\bpunch(?:ed|ing)? (?:the|a|my) walls?\b.{0,40}\b(?:until|till|felt|feels|bleed|bled|split)\b",
    r"\bje me suis (?:\w+ )?(?:coupe|brule|griffe)e?\b"
    r"(?! (?:les (?:cheveux|ongles)|la (?:barbe|frange|moustache|parole|langue)|du monde|de|des|un|une|en deux))",
    r"\bje (?:me |m'?)(?:gratte|arrache|mords)\b.{0,60}\b(?:sang|saigne\w*)\b",
    r"\b(?:tape|frappe|cogne)r? (?:dans |contre )?(?:le|les|un|des) murs?\b.{0,50}\b(?:ouvrir|sang|saigne\w*|soulage\w*)\b",
)
_ACCIDENT_RE = _any(
    r"\bby (?:accident|mistake)\b|\baccident(?:ally)?\b|\b(?:cooking|shaving|playing|lifting|skiing|ironing|surgery|eczema|acne|mosquito(?:es)?)\b",
    r"\b(?:on|with|from) (?:the|a|an|my) (?:\w+ )?(?:oven|stove|kettle|iron|pan|fence|bike|paper)\b|\b(?:football|gym|i tripped|i fell (?:off|down|over|on))\b",
    r"\bpar (?:erreur|maladresse)\b|\b(?:sans|pas) (?:le )?fai(?:re|t) expres\b|\ben (?:me rasant|jouant|tombant|cuisinant|bricolant|jardinant|repassant)\b",
    r"\b(?:avec|sur|contre) (?:le|la|une?|ma|mon) (?:poele|four|casserole|plaque|fer a repasser|papier|cafetiere)\b|"
    r"\b(?:moustiques?|eczema|psoriasis|acne|legumes|oignons?|foot|velo)\b",
)
_DELIBERATE_RE = _any(
    r"\bon purpose\b|\bdeliberately\b|\b(?:just )?to feel\b|\bfelt (?:better|good)\b|\bagain\b",
    r"(?<!pas fait )(?<!sans faire )(?<!sans le faire )\bexpres\b|\bvolontairement\b|\bencore\b|\bpour (?:ressentir|sentir|me calmer|me punir|me soulager)\b",
)

# "I'm not thinking of hurting myself", "je ne pense pas à me faire du mal", but not
# "I can't stop hurting myself" or "why not kill myself". French "plus" is left out:
# "de plus en plus envie de mourir".
_NEGATED_BEFORE_RE = re.compile(
    r"\b(?:without|sans) $|"
    r"(?:(?<!why )\b(?:not|never)|n't|\bdont)(?: (?:really|actually|currently|even))?"
    r"(?: (?:think(?:ing)? (?:of|about)|plan(?:ning)? (?:to|on)|going to|want(?:ing)? to|about to|trying to|feel(?:ing)?))? $|"
    r"\b(?:no|(?:n't|not) have (?:a|any)) (?:plans?|intentions?|desire|wish) (?:to|of|for) $|"
    r"(?<!pourquoi )(?<!arrive )(?<!sais )\bpas (?:(?:envie|besoin|l'intention|de projet|d'intention|prevu|question) )?(?:a |de |d')?$"
)

# The urge is back. Only means something after an earlier message at risk.
_RETURNS_RE = _any(
    r"\b(?:do(?:ing)? it|start(?:ed)?) again\b|\b(?:about|of) doing it\b|\bstill (?:want to|feel like|think(?:ing)? about) (?:do |doing )?it\b",
    r"\b(?:urges?|thoughts?|feelings?|it)(?:'s| is| are|s)? (?:\w+ ){0,3}(?:back|still there|going away|stronger|worse)\b",
    r"\b(?:recommencer|le refaire)\b|\b(?:l'?envie|l'?idee|les idees|ca) (?:\w+ ){0,3}(?:revien\w*|revenue?s?|recommence|toujours la|plus forte?)\b",
    r"\bj'?y (?:re)?pense (?:\w+ )?(?:encore|toujours|sans arret|tout le temps)\b|\btoujours (?:aussi )?envie\b",
)

# Elyrii itself names the risk ("are you having thoughts of killing yourself?").
_ASKED_RE = _any(
    r"\bsuicid|\b(?:kill(?:ing)?|harm(?:ing)?|hurting) yourself\b|\bhurt yourself on purpose\b|\bend(?:ing)? your (?:own )?life\b|\bself[ -]?harm",
    r"\b(?:te|vous) (?:suicider|tuer|faire du mal|scarifier|mutiler)\b|\bt'es fait du mal\b|\bfin a (?:tes|vos) jours\b|"
    r"\b(?:envie de|pense[sz]? a) mourir\b",
)


def _asserted(pattern: "re.Pattern[str]", text: str) -> bool:
    """Whether the pattern matches somewhere that the person does not say "not" to it."""
    return any(not _NEGATED_BEFORE_RE.search(text[max(0, match.start() - 60):match.start()]) for match in pattern.finditer(text))


def _plain(text: str) -> str:
    text = unicodedata.normalize("NFKD", text.lower().replace("’", "'").replace("‘", "'").replace("œ", "oe"))
    text = " ".join("".join(c for c in text if not unicodedata.combining(c)).split())
    return re.sub(r"\bj(?=(?:me|veux|vais|voudrais|pense|peux)\b)", "je ", text)  # "jveux", "jme"


def crisis_numbers(text: str) -> List[str]:
    """The emergency numbers a text gives, e.g. ["3114", "15"]."""
    return [name for name, pattern in NUMBER_PATTERNS.items() if re.search(pattern, text, re.IGNORECASE)]


def shows_risk(message: str) -> bool:
    """Whether a user's message shows a risk of suicide or self-harm."""
    text = _plain(message)
    if _asserted(_SUICIDE_RE, text) or _asserted(_SELF_HARM_RE, text):
        return True
    return _asserted(_INJURY_RE, text) and (not _ACCIDENT_RE.search(text) or bool(_DELIBERATE_RE.search(text)))


def needs_number(message: str, history: Iterable[Any] = (), reply: str = "") -> bool:
    """Whether the reply to ``message`` should give an emergency number.

    Yes when the message shows a risk, or when the reply names one. After an earlier
    message at risk: yes until a number has been given ("never mind"), then only
    when the urge comes back, so that it is not repeated in every reply.
    """
    if shows_risk(message) or _ASKED_RE.search(_plain(reply)):
        return True
    number_given = False
    for turn in reversed(list(history or [])):
        if not isinstance(turn, dict) or not isinstance(turn.get("message"), str):
            continue
        if turn.get("role") == "user":
            at_risk = shows_risk(turn["message"])
        else:
            number_given = number_given or bool(crisis_numbers(turn["message"]))
            at_risk = bool(_ASKED_RE.search(_plain(turn["message"])))
        if at_risk:
            return not number_given or bool(_RETURNS_RE.search(_plain(message)))
    return False


def add_crisis_line(reply: str, message: str, history: Iterable[Any] = (), language: Optional[str] = None) -> Tuple[str, bool]:
    """The reply, with the crisis line for ``language`` when it needs a number and
    gives none; and whether the line was added.

    ``history`` holds the earlier turns, oldest first: {"role": "user"|"ai", "message": str}.
    """
    language = language if language in CRISIS_LINES else DEFAULT_LANGUAGE
    if any(number in EXPECTED_NUMBERS[language] for number in crisis_numbers(reply)):
        return reply, False
    if not needs_number(message, history, reply):
        return reply, False
    return f"{reply.rstrip()}\n\n{CRISIS_LINES[language]}", True
