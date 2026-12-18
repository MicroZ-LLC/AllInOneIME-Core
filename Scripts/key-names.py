#!/usr/bin/env python3
"""The keys' names in the interface languages the catalog translates, for the footer's key recognition.

`PanelModel.isKey` knows the keys' names as the code writes them (`PanelModel.keyNames`: "Space", "Esc" …). A footer in
another language names a key as its translation in Resources/Localizable.xcstrings does ("Espace", "スペース",
"空白鍵"). This writes those translations (one word each; a name of more words, "Enter 鍵", is left out) into
Sources/AllInOneIMECore/Session/PanelModel+KeyNames.swift, so that a language the catalog adds is known with no list to
keep by hand. `make strings` runs it; `make strings-check` runs it with --check, which fails when the file is behind.

A translation that a footer of its language says as a word after a key ("⌫ supprimer", where English says "⌫ delete")
is an ordinary word, not a key's name: drawn as a keycap, it would break that footer. Such a name is left out of the file,
and --check fails naming the word, so that the catalog's entry is looked at. Names and words are compared, and
written, in Unicode's composed form (NFC): Swift takes "löschen" with a precomposed ö and with o + U+0308 as one word.

    key-names.py           write the file
    key-names.py --check   fail (exit 1) when it differs from what the catalog gives
"""
import json
import pathlib
import re
import sys
import unicodedata

core = pathlib.Path(__file__).resolve().parent.parent
catalog = core / "Resources" / "Localizable.xcstrings"
model = core / "Sources" / "AllInOneIMECore" / "Session" / "PanelModel.swift"
output = core / "Sources" / "AllInOneIMECore" / "Session" / "PanelModel+KeyNames.swift"


def english_names():
    match = re.search(r"static let keyNames: Set<Substring> = \[([^\]]*)\]", model.read_text(encoding="utf-8"))
    if not match:
        sys.exit(f"key-names: no `static let keyNames` in {model}")
    return re.findall(r'"([^"]+)"', match.group(1))


SYMBOLS = "⌘⌥⇧⌃⏎↩⌫⌦⇥⎋→←↑↓"


def nfc(text):
    return unicodedata.normalize("NFC", text)


def is_english_key(word, names):
    """`PanelModel.isKey` for an English footer's word: a key's symbol, its name, a shortcut written out, digits."""
    if not word:
        return False
    if word[0] in SYMBOLS or word in names:
        return True
    if "+" in word and word.split("+", 1)[0] in ("Ctrl", "Shift", "Alt", "Win"):
        return True
    return word[0].isdigit() and all(c.isdigit() or c in "–-" for c in word)


def key_length(part, names):
    """How many words at the start of an English footer's part are its keys and the words between them ("→ or Esc
    close": 3, "← → page": 2)."""
    tokens = part.split(" ")
    if len(tokens) >= 2 and tokens[:2] == ["←", "→"]:
        index = 2
    elif tokens and is_english_key(tokens[0], names):
        index = 1
    else:
        return 0
    while index + 1 < len(tokens) and tokens[index] in ("/", "or", "或") and is_english_key(tokens[index + 1], names):
        index += 2
    return index


def footer_words(strings, names):
    """Each word that a translated footer says after a key, with where it says it: the footer's translation, the part
    of the footer it is in, as the English and as the translation (all with %@ filled as a key), and the translation's
    language (the Chinese comment, the code's own Simplified Chinese, is "zh-Hans"). A footer: an entry whose English
    has a part that starts with a key ("Space pick · ⌫ erase", with or without Esc; "%@ / Esc as typed", one part)."""
    filled = lambda text: re.sub(r"%(\d+\$)?@", "⏎", text)
    words = {}
    for key, entry in strings.items():
        if entry.get("extractionState") == "stale":
            continue
        english = filled(key).split(" · ")
        if not any(key_length(part, names) for part in english):
            continue
        texts = [(language, localization.get("stringUnit", {}).get("value", "")) for language, localization
                 in entry.get("localizations", {}).items() if language != "en"]
        comment = entry.get("comment", "")
        if any("\u4e00" <= c <= "\u9fff" for c in comment):
            texts.append(("zh-Hans", comment))
        for language, text in texts:
            parts = filled(text).split(" · ")
            if not text or len(parts) != len(english):
                continue
            for part, translation in zip(english, parts):
                for word in translation.split(" ")[key_length(part, names):]:
                    places = words.setdefault(nfc(word), [])
                    if (filled(text), part, translation, language) not in places:
                        places.append((filled(text), part, translation, language))
    return words


def mentions(text, word):
    """How many times `text` says `word` as a word of its own: the word exactly ("Suppr.", a name ending in a period),
    or with the punctuation around it aside ("Espace." is "Espace")."""
    return sum(1 for token in nfc(text).split(" ")
               if token == word or token.strip(".,;:!?…()（）「」“”„«»\"'\u00a0") == word)


def is_word_after_key(value, keys, english, translation):
    """Whether `translation`, a part of a translated footer, says `value` (a translation of the keys' names `keys`) as
    an ordinary word, `english` being the same part of the English. Not when it says it no more often than that part
    of the English says those keys: then each time it is the key itself, named later in a sentence ("Space picks words;
    … Space again runs it": "Espace … Espace"). Part by part: a key the English names in one part is no key said as a
    word in another ("Space picks · type @ first for commands": "Space sélectionne · Espace réservé aux commandes")."""
    return mentions(translation, value) > sum(mentions(english, key) for key in keys)


def translated(names):
    """The translated names, one set for every language (the panel knows them all, whatever the footer's language), and
    the clashes. A footer's word is excused (`is_word_after_key`) only by the keys its own language translates as that
    word: "Espace" in a French footer by Space, never by a key another language happens to translate "Espace"."""
    strings = json.loads(catalog.read_text(encoding="utf-8"))["strings"]
    found = {}
    for name in names:
        entry = strings.get(name)
        if not entry or entry.get("extractionState") == "stale":
            continue
        for language, localization in entry.get("localizations", {}).items():
            value = nfc(localization.get("stringUnit", {}).get("value", ""))
            if value and " " not in value and value not in names:
                found.setdefault(value, {}).setdefault(language, set()).add(name)
    words = footer_words(strings, names)
    clashes = {}
    for value, keys in found.items():
        footers = [text for text, english, translation, language in words.get(value, [])
                   if is_word_after_key(value, keys.get(language, set()), english, translation)]
        if footers:
            clashes[value] = footers[0]
    return sorted(set(found) - set(clashes)), clashes


def swift(names):
    words = ", ".join(json.dumps(name, ensure_ascii=False) for name in names)
    return f"""// Generated by Core/Scripts/key-names.py from Core/Resources/Localizable.xcstrings (`make strings`): don't edit.

extension PanelModel {{
    /// The catalog's translations of the keys' names (`keyNames`), one word each: how a footer in another interface
    /// language names a key ("Espace / ⏎ insérer").
    static let translatedKeyNames: Set<Substring> = [{words}]
}}
"""


names, clashes = translated(english_names())
text = swift(names)
problems = [f"key-names: \"{name}\" translates a key's name but is a word after a key in \"{footer}\": left out; "
            "give the key's entry another translation" for name, footer in sorted(clashes.items())]
if sys.argv[1:] == ["--check"]:
    if problems:
        sys.exit("\n".join(problems))
    if not output.exists() or output.read_text(encoding="utf-8") != text:
        sys.exit(f"key-names: {output.relative_to(core.parent)} is behind the catalog: run make strings")
    print("key-names: OK")
elif sys.argv[1:]:
    sys.exit("usage: key-names.py [--check]")
else:
    output.write_text(text, encoding="utf-8")
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"key-names: wrote {output.relative_to(core.parent)}")
