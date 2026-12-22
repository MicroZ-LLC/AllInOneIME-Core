#!/usr/bin/env python3
import sys
import unicodedata
import xml.etree.ElementTree as ElementTree
from pathlib import Path

LOCALES = ["en", "zh", "zh_Hant"]
NEWEST_EMOJI = (15, 0)
WIDEST = 8
SKIN_TONES = {chr(code) for code in range(0x1F3FB, 0x1F400)}
GENDER_SIGNS = {"\u2640", "\u2642"}
MAN_AND_WOMAN = {"\U0001f468", "\U0001f469"}
NEVER_AS_EMOJI = {"\u00a9", "\u00ae", "\u2122"} | {chr(code) for code in range(0x2190, 0x2200)}
JOINER, AS_EMOJI = "\u200d", "\ufe0f"


def read_emoji(path):
    known = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("#") or ";" not in line:
            continue
        codes, rest = line.split(";", 1)
        status, comment = rest.split("#", 1)
        if status.strip() != "fully-qualified":
            continue
        text = "".join(chr(int(code, 16)) for code in codes.split())
        version = tuple(int(part) for part in comment.split()[1].lstrip("E").split("."))
        known[text.replace(AS_EMOJI, "")] = (text, version)
    return known


def shown(glyph, emoji):
    if any(c in SKIN_TONES or c.isspace() for c in glyph):
        return None
    if JOINER in glyph and (GENDER_SIGNS | MAN_AND_WOMAN) & set(glyph):
        return None
    if glyph not in emoji:
        return glyph
    text, version = emoji[glyph]
    if version > NEWEST_EMOJI:
        return None
    return glyph if glyph in NEVER_AS_EMOJI else text


def normalized(term):
    folded = "".join(chr(ord(c) - 0xFEE0) if 0xFF01 <= ord(c) <= 0xFF5E else c for c in term)
    term = " ".join(unicodedata.normalize("NFC", folded).lower().split())
    if not term or term.isdigit() or (len(term) == 1 and term.isascii()) or term.startswith("#\t"):
        return None
    return term


def read_locale(path, emoji):
    terms = {}
    for annotation in ElementTree.parse(path).getroot().iter("annotation"):
        glyph = shown(annotation.get("cp").replace(AS_EMOJI, ""), emoji)
        if glyph is None:
            continue
        named = annotation.get("type") == "tts"
        for word in [annotation.text] if named else annotation.text.split("|"):
            term = normalized(word)
            if term is None:
                continue
            names, keywords = terms.setdefault(term, ([], []))
            wanted = names if named else keywords
            if glyph not in wanted:
                wanted.append(glyph)
    return terms


def our_terms(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    split = [line.split("\t" if "\t" in line else " ", 1) for line in lines if line]
    return {normalized(term) for term, glyphs in split if len(glyphs.split()) == 1}


def main(data, output):
    ours = our_terms(output.parent / "NamedGlyphsOwn.txt")
    emoji = read_emoji(data / "emoji-test.txt")
    sections = [(locale, read_locale(data / f"{locale}.xml", emoji)) for locale in LOCALES]
    everywhere = {}
    for _, terms in sections:
        for term, (names, keywords) in terms.items():
            everywhere.setdefault(term, set()).update(names, keywords)
    lines = []
    for locale, terms in sections:
        lines.append(f"#{locale}")
        for term in sorted(terms):
            names, keywords = terms[term]
            if len(everywhere[term]) > WIDEST and term not in ours:
                keywords = []
            words = ["=" + glyph for glyph in names] + [glyph for glyph in keywords if glyph not in names]
            if words:
                lines.append(term + "\t" + " ".join(words))
    output.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(lines)} lines, {output.stat().st_size} bytes")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(f"usage: make-named-glyphs.py <folder with {', '.join(l + '.xml' for l in LOCALES)} and emoji-test.txt>")
    main(Path(sys.argv[1]), Path(__file__).resolve().parent.parent / "Sources/AllInOneIMECore/Resources/NamedGlyphs.txt")
