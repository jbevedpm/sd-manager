#!/usr/bin/env python3
"""Checks the window's sentences before a build. Standard library only.

    python3 app/check_strings.py                   # fails when something is wrong
    python3 app/check_strings.py --report          # also says how far each language is
    python3 app/check_strings.py --english-only    # leaves the Spanish for later

Pierre approved the English on 2026-12-09: since then every language can fail
the check, as English does. `--english-only` is for a pass where the English
is being rewritten and the translations wait.

It reads Resources/Localizable.xcstrings and the Swift sources, and refuses:
- a sentence the window asks for that is not in the file,
- a sentence in the file that the window never asks for,
- a sentence with no translation in Spanish or in English,
- a translation that lost or gained a {word} between braces (a number, a drive name),
- a translation with the wrong plural forms for its language,
- an em dash.

It also reads what macOS shows under its question for a card or a folder (decision 59):
Resources/<language>.lproj/InfoPlist.strings, which must hold the same five sentences in
both languages, and the languages the app declares in build.sh.
"""
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CATALOG = HERE / "Resources" / "Localizable.xcstrings"
SOURCES = HERE / "Sources" / "PTLMuninn"
LANGUAGES = ["en", "es"]
ONE_FORM: set[str] = set()              # languages with a single plural form
# Sentences chosen by a code the engine sends: the window builds their name.
BY_CODE = ("why.", "stop.", "issue.", "missing.", "job.problem.")
FILES = {"gif", "png", "json", "icns", "xcstrings"}     # a file name is not a sentence
PLACEHOLDER = re.compile(r"\{([a-z_]+)\}")
USAGE_KEYS = {"NSRemovableVolumesUsageDescription", "NSDocumentsFolderUsageDescription",
              "NSDesktopFolderUsageDescription", "NSDownloadsFolderUsageDescription",
              "NSNetworkVolumesUsageDescription"}
INFO_LINE = re.compile(r'^"([A-Za-z]+)" = "([^"]*)";$')


def info_plist_errors() -> list[str]:
    """The sentences of macOS's privacy questions, in each language, and the languages the
    app says it has: both of them, the same five keys, no em dash."""
    errors = []
    for lang in LANGUAGES:
        path = HERE / "Resources" / f"{lang}.lproj" / "InfoPlist.strings"
        if not path.is_file():
            errors.append(f"{path.relative_to(HERE)} is missing")
            continue
        found = {}
        for line in path.read_text(encoding="utf-8").splitlines():
            m = INFO_LINE.match(line.strip())
            if m:
                found[m.group(1)] = m.group(2)
        if set(found) != USAGE_KEYS:
            errors.append(f"{lang}.lproj/InfoPlist.strings has {sorted(found)}, "
                          f"not {sorted(USAGE_KEYS)}")
        for key, text in found.items():
            if not text.strip():
                errors.append(f"{lang}.lproj/InfoPlist.strings: {key} is empty")
            if "—" in text:
                errors.append(f"{lang}.lproj/InfoPlist.strings: {key} has an em dash")
    for extra in sorted((HERE / "Resources").glob("*.lproj")):
        if extra.stem not in LANGUAGES:
            errors.append(f"{extra.name}: a language the app does not offer")
    build = (HERE / "build.sh").read_text(encoding="utf-8")
    declared = re.findall(r"<string>([A-Za-z-]+)</string>",
                          build.split("CFBundleLocalizations", 1)[-1].split("</array>", 1)[0])
    if declared != LANGUAGES:
        errors.append(f"build.sh declares the languages {declared}, not {LANGUAGES}")
    return errors


def forms(localization: dict) -> dict:
    """The sentence(s) of one language: {"": text} or {category: text}."""
    if "stringUnit" in localization:
        return {"": localization["stringUnit"]["value"]}
    plural = localization.get("variations", {}).get("plural", {})
    return {category: item["stringUnit"]["value"] for category, item in plural.items()}


def main() -> int:
    strings = json.loads(CATALOG.read_text(encoding="utf-8"))["strings"]
    errors: list[str] = []
    later: list[str] = []       # what is wrong in a language other than English
    strict = "--english-only" not in sys.argv
    spaces = {key.split(".")[0] for key in strings}

    used: set[str] = set()
    for path in sorted(SOURCES.glob("*.swift")):
        for literal in re.findall(r'"([a-z_]+(?:\.[a-z0-9_]+)+)"', path.read_text(encoding="utf-8")):
            if literal.split(".")[0] in spaces and literal.split(".")[-1] not in FILES:
                used.add(literal)
                if literal not in strings:
                    errors.append(f"{path.name} asks for {literal!r}, which is not in the file")
    for key in strings:
        if key not in used and not key.startswith(BY_CODE):
            errors.append(f"{key!r} is in the file but the window never asks for it")

    done = {lang: 0 for lang in LANGUAGES}
    for key, entry in strings.items():
        localizations = entry.get("localizations", {})
        if "en" not in localizations:
            errors.append(f"{key!r} has no English")
            continue
        missing = [lang for lang in LANGUAGES if lang not in localizations]
        if missing:
            (errors if strict else later).append(
                f"{key!r} has no translation in {', '.join(missing)}")
        english = forms(localizations["en"])
        wanted = set().union(*(set(PLACEHOLDER.findall(text)) for text in english.values()))
        for lang, localization in localizations.items():
            if lang not in LANGUAGES:
                errors.append(f"{key!r} has a language the app does not offer: {lang}")
                continue
            done[lang] += 1
            found = errors if lang == "en" or strict else later
            mine = forms(localization)
            plural = "" not in english
            if plural != ("" not in mine):
                found.append(f"{key!r} [{lang}]: must {'have' if plural else 'not have'} plural forms")
                continue
            if plural:
                need = {"other"} if lang in ONE_FORM else {"one", "other"}
                if not need <= set(mine):
                    found.append(f"{key!r} [{lang}]: needs the plural forms {sorted(need)}")
            for category, text in mine.items():
                where = f"{key!r} [{lang}{' ' + category if category else ''}]"
                if not text.strip():
                    found.append(f"{where}: is empty")
                if "—" in text:
                    found.append(f"{where}: has an em dash")
                got = set(PLACEHOLDER.findall(text))
                # A plural form may leave the number out ("photo" under a big number).
                if got - wanted or (wanted - got - ({"n"} if plural else set())):
                    found.append(f"{where}: words between braces differ from English: "
                                  f"{sorted(got)} instead of {sorted(wanted)}")

    errors += info_plist_errors()

    if "--report" in sys.argv:
        for lang in LANGUAGES:
            print(f"{lang:8} {done[lang]:4} of {len(strings)}")
    for line in errors:
        print("strings:", line, file=sys.stderr)
    if not errors:
        print(f"strings: {len(strings)} sentences, all in order"
              + ("" if strict else " in English"))
    if later:
        print(f"strings: {len(later)} to correct in the other languages, left for later "
              "(run without --english-only to list them)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
