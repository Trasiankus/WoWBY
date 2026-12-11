"""ForeverLevelingBiS UI strings (English keys) → out/flbis/strings_en.json (R1046, owner 2026-12-08).
FLBiS keys its UI strings by their English text (L["Best in slot"]) in a private table, filled per client locale
(Locales/<locale>.lua) — no way for another addon to add a language. So WoWBY translates what its windows DRAW:
this collects every key (L["…"] in its code, ns.Plural(n, one, many) forms, the ruRU file's keys) with one place it
is used (context for the translator), plus the Title Case display forms (Locale.lua TITLES). Then
tools/build_flbis.py --queue / build (data/flbis_be.tsv → addon/WoWBY/data/flbis.lua)."""
import glob, json, os, re, sys
sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SRC = os.path.join(os.environ.get("WOW_ADDONS", r"C:\Games\World of Warcraft\_forever_\Interface\AddOns"),
                   "ForeverLevelingBiS")
OUT = os.path.join(ROOT, "out", "flbis")
STR = r'"((?:[^"\\]|\\.)*)"'


def unesc(s):
    return s.encode("latin-1", "backslashreplace").decode("unicode_escape") if "\\" in s else s


def main():
    keys, ctx, ru = {}, {}, {}
    for p in sorted(glob.glob(os.path.join(SRC, "**", "*.lua"), recursive=True)):
        rel = os.path.relpath(p, SRC).replace(os.sep, "/")
        if rel.startswith("Libs/") or (rel.startswith("Locales/") and not rel.endswith("ruRU.lua")) \
                or re.match(r"Data/Names_", rel):
            continue
        for i, line in enumerate(open(p, encoding="utf-8", errors="replace"), 1):
            if rel == "Locales/ruRU.lua":
                m = re.match(r'^L\[' + STR + r'\]\s*=\s*' + STR, line)
                if m: ru[unesc(m.group(1))] = unesc(m.group(2))
                m = re.match(r'^\s*\[' + STR + r'\]\s*=\s*' + STR, line)          # ns.PluralFew = { ["%d x"] = "…" }
                if m: ru.setdefault(unesc(m.group(1)), unesc(m.group(2)))
                continue
            found = [m.group(1) for m in re.finditer(r'\bL\[' + STR + r'\]', line)]
            m = re.search(r'Plural\([^,]+,\s*' + STR + r'\s*,\s*' + STR, line)
            if m: found += [m.group(1), m.group(2)]
            for k in found:
                k = unesc(k)
                keys[k] = keys.get(k, 0) + 1
                ctx.setdefault(k, "%s:%d  %s" % (rel, i, line.strip()[:100]))
    for k in ru: keys.setdefault(k, 0)
    titles = dict(re.findall(r'\[' + STR + r'\]\s*=\s*' + STR, open(os.path.join(SRC, "Locale.lua"), encoding="utf-8").read()
                             .split("local TITLES", 1)[1].split("}", 1)[0]))
    items = [{"en": k, "ctx": ctx.get(k, ""), "ru": ru.get(k), "title": titles.get(k)} for k in sorted(keys)]
    os.makedirs(OUT, exist_ok=True)
    json.dump(items, open(os.path.join(OUT, "strings_en.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("%d strings (%d with Russian, %d Title Case forms), %d chars → out/flbis/strings_en.json" % (
        len(items), sum(1 for i in items if i["ru"]), len(titles), sum(len(i["en"]) for i in items)))


if __name__ == "__main__":
    main()
