#!/usr/bin/env python3
"""Keeps the String Catalogs in step with the code.

  scripts/localization.py update   add new strings, drop ones no longer used
  scripts/localization.py check    fail if a string is missing or untranslated
  scripts/localization.py missing  print untranslated strings as JSON
  scripts/localization.py import zh-Hans translations.json
                                   add translations from a {"key": "text"} file

Xcode fills a catalog only when you build in the IDE, and `xcodebuild
-exportLocalizations` skips most SwiftUI initialisers (Button, Label,
Section…), so this script finds the literals itself. It understands the
call sites that take a LocalizedStringKey or LocalizedStringResource, and
turns interpolations into the format specifiers SwiftUI uses for the key:
`%lld` for integers and `%@` for everything else.

Catalogs:
  App/Resources/Localizable.xcstrings   app, App Intents and MulticaKit text
  App/Widgets/Localizable.xcstrings     the widget extension
"""

import json
import re
import sys
from collections import OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGUAGES = ["zh-Hans"]

CATALOGS = {
    ROOT / "App/Resources/Localizable.xcstrings": [ROOT / "App/Sources", ROOT / "App/Shared", ROOT / "Sources/MulticaKit"],
    ROOT / "App/Widgets/Localizable.xcstrings": [ROOT / "App/Widgets"],
}

# Calls whose first unlabelled argument, when a literal, is a localization key.
KEY_CALLS = [
    "Text", "Button", "Label", "Section", "Toggle", "TextField", "SecureField", "Picker", "Menu", "NavigationLink",
    "ContentUnavailableView", "LabeledContent", "DisclosureGroup", "Tab", "Link", "Stepper", "DatePicker", "ProgressView",
    "GroupBox", "ControlGroup", "ShareLink", "PhotosPicker", "Gauge", "LocalizedStringKey", "LocalizedStringResource",
    "IntentDescription", "String(localized", "localized", "navigationTitle", "confirmationDialog", "alert", "help",
    "accessibilityLabel", "accessibilityHint", "accessibilityValue", "configurationDisplayName", "description", "badge",
    "Summary", "navigationSubtitle",
]
# Labelled arguments that take a key, e.g. `prompt: "Search"`.
KEY_LABELS = ["prompt", "title", "dialog", "shortTitle", "header", "footer", "message", "titleKey", "label"]

CALL_RE = re.compile(
    r"(?:(?<![\w.])|\.)(?P<name>" + "|".join(re.escape(c) for c in KEY_CALLS) + r")\(\s*(?:(?P<label>\w+)\s*:\s*)?(?=#*\")"
)
LABEL_RE = re.compile(r"(?<![\w.])(?P<label>" + "|".join(KEY_LABELS) + r")\s*:\s*(?=#*\")")
RESOURCE_RE = re.compile(r":\s*LocalizedStringResource\s*=\s*(?=#*\")")
# `description:` and `message:` also take plain strings outside SwiftUI; only
# count them in these call sites.
LABEL_CONTEXT = re.compile(r"(ContentUnavailableView|IntentDescription|\.alert|confirmationDialog|AppShortcut|@Parameter|\.result)\(")

INT_HINT = re.compile(
    r"(^|\W)(count|total|number|index|position|days|hours|minutes|seconds|limit|attempt|remaining|done|open|unread|"
    r"inboxUnread|openIssueCount|unreadCount|useCount|maxUses|runs|replies|size)\w*\s*$|\.count\s*$|\bInt\(|\s[+\-*]\s*\d+\s*$",
    re.IGNORECASE,
)
STRING_HINT = re.compile(r"(name|title|identifier|prefix|host|email|slug|label|text|message|key|id|description)\s*$", re.IGNORECASE)


def read_literal(source: str, start: int):
    """Reads the Swift string literal at `start`; returns (segments, end) or None.

    Segments are ("text", str) and ("expr", str). Raw strings (#"…"#) have no
    interpolation of the plain kind and are taken verbatim."""
    hashes = 0
    i = start
    while source[i] == "#":
        hashes += 1
        i += 1
    if source.startswith('"""', i):
        return None  # multi-line literals aren't used for UI text
    if source[i] != '"':
        return None
    i += 1
    segments, text = [], []
    closing = '"' + "#" * hashes
    escape = "\\" + "#" * hashes
    while i < len(source):
        if source.startswith(closing, i):
            if text:
                segments.append(("text", "".join(text)))
            return segments, i + len(closing)
        if source[i] == "\n":
            return None
        if source.startswith(escape, i):
            j = i + len(escape)
            ch = source[j]
            if ch == "(":
                depth, k = 1, j + 1
                while k < len(source) and depth:
                    if source[k] == '"':
                        inner = read_literal(source, k)
                        if inner is None:
                            return None
                        k = inner[1]
                        continue
                    depth += {"(": 1, ")": -1}.get(source[k], 0)
                    k += 1
                if text:
                    segments.append(("text", "".join(text)))
                    text = []
                segments.append(("expr", source[j + 1 : k - 1]))
                i = k
                continue
            text.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}.get(ch, ch))
            i = j + 1
            continue
        text.append(source[i])
        i += 1
    return None


def specifier(expr: str, known: dict) -> str:
    expr = expr.strip()
    if "format:" in expr or ".formatted" in expr or "Text(" in expr:
        return "%@"
    if expr in known:
        return known[expr]
    if STRING_HINT.search(expr):
        return "%@"
    if INT_HINT.search(expr) or re.fullmatch(r"[\w.]+\s*[+\-]\s*\d+", expr):
        return "%lld"
    return "%@"


def key_for(segments, known):
    parts = []
    for kind, value in segments:
        if kind == "text":
            parts.append(value.replace("%", "%%"))
        else:
            parts.append(specifier(value, known))
    return "".join(parts)


def literals_in(path: Path, known):
    source = path.read_text(encoding="utf-8")
    found = []
    starts = set()
    for match in CALL_RE.finditer(source):
        label = match.group("label")
        if match.group("name") in ("Text", "Label", "Button", "Toggle", "Link") and label in ("verbatim",):
            continue
        if label and label not in ("localized", "title", "titleKey", "prompt") and match.group("name") != "String(localized":
            continue
        starts.add(match.end())
    for match in LABEL_RE.finditer(source):
        line_start = source.rfind("\n", 0, match.start()) + 1
        context = source[max(0, line_start - 400) : match.start()]
        if match.group("label") in ("title", "prompt", "dialog", "shortTitle", "titleKey"):
            starts.add(match.end())
        elif LABEL_CONTEXT.search(context[-200:]):
            starts.add(match.end())
    for match in RESOURCE_RE.finditer(source):
        starts.add(match.end())
    for start in sorted(starts):
        literal = read_literal(source, start)
        if literal is None:
            continue
        segments, _ = literal
        if not segments or not any(kind == "text" and value.strip() for kind, value in segments):
            continue
        key = key_for(segments, known)
        if key.strip() and not re.fullmatch(r"[\w.\-]+\.[\w.\-]+", key):  # skip SF Symbol names
            found.append(key)
    return found


def keys_for(directories, known):
    keys = OrderedDict()
    for directory in directories:
        for path in sorted(directory.rglob("*.swift")):
            for key in literals_in(path, known):
                keys[key] = True
    return list(keys)


SYMBOL_LIKE = re.compile(r"^[a-z0-9]+(\.[a-z0-9]+)+$")


def load(path: Path):
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=OrderedDict)
    return OrderedDict(sourceLanguage="en", strings=OrderedDict(), version="1.0")


def save(path: Path, catalog):
    catalog["strings"] = OrderedDict(sorted(catalog["strings"].items(), key=lambda item: item[0].lower()))
    text = json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", " : "))
    path.write_text(text + "\n", encoding="utf-8")


def translation(entry, language):
    unit = entry.get("localizations", {}).get(language, {}).get("stringUnit")
    if unit and unit.get("value"):
        return unit["value"]
    variations = entry.get("localizations", {}).get(language, {}).get("variations")
    return "variations" if variations else None


def needs_translation(key: str) -> bool:
    # Pure placeholders and punctuation read the same in every language.
    return bool(re.search(r"[A-Za-z]", re.sub(r"%(\d\$)?(lld|@|%)", "", key)))


def known_specifiers():
    """Specifiers Xcode chose for interpolations, kept next to this script."""
    path = ROOT / "scripts/localization-types.json"
    return json.loads(path.read_text()) if path.exists() else {}


def import_translations(language, path):
    translations = json.loads(Path(path).read_text(encoding="utf-8"))
    added = 0
    for catalog_path in CATALOGS:
        catalog = load(catalog_path)
        for key, entry in catalog["strings"].items():
            text = translations.get(key)
            if text is None or entry.get("shouldTranslate") is False:
                continue
            entry.setdefault("localizations", OrderedDict())[language] = OrderedDict(
                stringUnit=OrderedDict(state="translated", value=text))
            added += 1
        save(catalog_path, catalog)
    print(f"Imported {added} {language} translations.")
    return 0


def main(argv):
    command = argv[1] if len(argv) > 1 else "check"
    if command == "import":
        return import_translations(argv[2], argv[3])
    known = known_specifiers()
    problems, missing = [], {}
    for catalog_path, directories in CATALOGS.items():
        catalog = load(catalog_path)
        strings = catalog.setdefault("strings", OrderedDict())
        keys = [k for k in keys_for(directories, known) if not SYMBOL_LIKE.match(k)]
        relative = catalog_path.relative_to(ROOT)
        if command == "update":
            for key in keys:
                entry = strings.setdefault(key, OrderedDict())
                if not needs_translation(key):
                    entry["shouldTranslate"] = False
            for key in list(strings):
                if key not in keys:
                    del strings[key]
            save(catalog_path, catalog)
            print(f"{relative}: {len(keys)} strings")
        for key in keys:
            entry = strings.get(key)
            if entry is None:
                problems.append(f"{relative}: not in the catalog: {key!r}")
                continue
            if entry.get("shouldTranslate") is False:
                continue
            for language in LANGUAGES:
                if not translation(entry, language):
                    missing.setdefault(str(relative), []).append(key)
                    problems.append(f"{relative}: no {language} translation: {key!r}")
    if command == "missing":
        print(json.dumps(missing, ensure_ascii=False, indent=2))
        return 0
    if command == "check" and problems:
        for problem in problems[:200]:
            print(problem)
        print(f"\n{len(problems)} problem(s). Run scripts/localization.py update, then add the translations.")
        return 1
    if command == "check":
        print("All strings are in the catalogs and translated.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
