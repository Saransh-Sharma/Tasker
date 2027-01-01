"""Check storefront copy and Apple territory mappings. Pass --partial while writing."""

import argparse
import json
from pathlib import Path
import re
import unicodedata


ROOT = Path(__file__).resolve().parent
LIMITS = {"name": 30, "subtitle": 30, "promotional_text": 170,
          "description": 4000, "release_notes": 4000}
FIELDS = set(LIMITS) | {"keywords", "interface", "screens"}
errors, warnings = [], []


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate key {key!r}")
        result[key] = value
    return result


def read(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)
        if not isinstance(data, dict):
            raise ValueError("expected a JSON object")
        return data
    except (OSError, ValueError) as exc:
        errors.append(f"{path.name} {exc}")
        return None


def clean(value):
    return (isinstance(value, str) and bool(value) and value.strip() == value
            and not re.search(r"[\x00-\x09\x0b-\x1f\ud800-\udfff]", value))


def fold(value):
    return unicodedata.normalize("NFC", value.casefold())


def words(value):
    # Keep vowel signs and other combining marks attached to their words.
    return set("".join(c if unicodedata.category(c)[0] in "LMN" else " "
                       for c in fold(value)).split()) - {"lifeboard"}


def check_listing(code, data, descriptions):
    def fail(message):
        errors.append(f"{code} {message}")

    if set(data) != FIELDS:
        fail(f"missing {sorted(FIELDS - set(data))}, unexpected {sorted(set(data) - FIELDS)}")
        return
    for field in sorted(FIELDS - {"screens"}):
        if not clean(data[field]):
            fail(f"{field} must be nonempty text without outer whitespace")
            return
        if field not in {"name", "keywords"} and re.search(r"(?<!\d)[:：]", data[field]):
            warnings.append(f"{code} check colon in {field}")
        if field in {"name", "subtitle", "interface"} and "\n" in data[field]:
            fail(f"{field} must be a single line")
    for field, limit in LIMITS.items():
        if len(data[field]) > limit:
            fail(f"{field} {len(data[field])}/{limit} characters")
    name, subtitle = data["name"], data["subtitle"]
    if "LifeBoard" not in name or not words(name):
        fail("name needs LifeBoard and a local term")
    if fold(name) == fold(subtitle):
        fail("identical title and subtitle")
    title_words, sub_words = words(name), words(subtitle)
    repeated = title_words & sub_words
    if repeated:
        warnings.append(f"{code} title/subtitle overlap {sorted(repeated)}")

    raw = data["keywords"]
    size = len(raw.encode("utf-8"))
    if size > 100:
        fail(f"keywords {size}/100 UTF-8 bytes")
    seen = set()
    for term in raw.split(","):
        key = fold(term)
        if not clean(term) or len(term) < 3 or re.search(r"[、،，;；\n\r]", term):
            fail(f"invalid keyword {term!r}, use 3+ characters and ASCII commas")
        elif key in seen or key == "lifeboard":
            fail(f"duplicate or brand keyword {term!r}")
        elif key in title_words | sub_words:
            warnings.append(f"{code} keyword also in title/subtitle {term!r}")
        seen.add(key)

    desc = data["description"]
    if not code.startswith("en-") and desc[:230].find(data["interface"]) <= 0:
        fail("put the exact English-interface disclosure after the hook within 230 characters")
    other = descriptions.setdefault(fold(desc), code)
    if other != code:
        fail(f"duplicate description from {other}")
    screens = data["screens"]
    if not isinstance(screens, list) or len(screens) != 8:
        fail("expected 8 screen triples")
        return
    seen = set()
    for i, row in enumerate(screens, 1):
        if (not isinstance(row, list) or len(row) != 3
                or not all(clean(text) and "\n" not in text for text in row)):
            fail(f"screen {i} needs 3 nonempty strings")
            continue
        key = tuple(map(fold, row))
        if key in seen:
            fail(f"duplicate screen {i}")
        seen.add(key)
        for label, text, limit in zip(("line 1", "line 2", "bubble"), row, (19, 19, 44)):
            if len(text) > limit:
                warnings.append(f"{code} screen {i} {label} {len(text)}/{limit}")


def check_markets(data):
    locales, territories = data.get("locales"), data.get("territories")
    if not isinstance(locales, dict) or not isinstance(territories, dict):
        errors.append("markets.json needs locales and territories objects")
        return set(), {}
    # Pin this release's Apple snapshot so deleting a country cannot silently pass.
    if len(locales) != 50 or len(territories) != 175:
        errors.append(f"markets.json {len(locales)}/50 locales, {len(territories)}/175 territories")
    for code, name in locales.items():
        if not clean(name) or not re.fullmatch(r"[a-z]{2}(?:-[A-Z]{2}|-[A-Z][a-z]{3})?", code):
            errors.append(f"invalid locale {code!r}")
    mapped, names = {}, set()
    for code, row in territories.items():
        if (not re.fullmatch("[A-Z]{3}", code) or not isinstance(row, list)
                or len(row) < 2 or not all(map(clean, row))):
            errors.append(f"invalid territory {code!r}")
            continue
        name, *codes = row
        if len(codes) != len(set(codes)) or fold(name) in names:
            errors.append(f"{code} duplicate territory name or locale")
        names.add(fold(name))
        mapped[code] = set(codes)
    diff = set(locales) ^ set().union(*mapped.values())
    if diff:
        errors.append(f"unknown or unmapped locales {sorted(diff)}")
    return set(locales), mapped


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--partial", action="store_true", help="allow missing listings")
    args = parser.parse_args()
    locales, mapped = check_markets(read(ROOT / "markets.json") or {})
    files = {p.stem: p for p in (ROOT / "listings").glob("*.json")}
    if set(files) - locales:
        errors.append(f"unknown listings {sorted(set(files) - locales)}")
    if not args.partial and locales - set(files):
        errors.append(f"missing listings {sorted(locales - set(files))}")
    descriptions = {}
    for code, path in sorted(files.items()):
        data = read(path)
        if data is not None:
            check_listing(code, data, descriptions)
    covered = sum(codes <= set(files) for codes in mapped.values())
    if not args.partial and covered != len(mapped):
        errors.append("incomplete territory coverage")
    for message in errors:
        print("ERROR", message)
    for message in warnings:
        print("WARN", message)
    print(f"{len(locales & set(files))}/{len(locales)} listings, "
          f"{covered}/{len(mapped)} territories with all locales present, "
          f"{len(errors)} errors, {len(warnings)} warnings")
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
