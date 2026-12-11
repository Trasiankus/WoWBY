"""Belarusian for small third-party addons whose language tables WoWBY can reach after they load (R1050, owner
2026-12-09): Need (global Need.AddLanguage(locale, {EN = text})), TheFishingLog (global TheFishingLog.L:Add(locale,
{EN = text}), accepted for the client's own locale) and Lorekeeper (global Lorekeeper_API.LK = {KEY = text}).
WoWBY (core/ui.lua W.hook_small_addons) hands them the Belarusian when they are loaded and the language is BY; text an
addon builds while its own files load stays English.
    python tools/build_small_addons.py --dump    out/small_addons/strings_en.json (+ queue.json: untranslated)
    python tools/build_small_addons.py           data/small_addons_be.tsv (addon TAB key TAB be) → addon/WoWBY/data/addons.lua"""
import glob, json, os, re, sys
sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ADD = os.environ.get("WOW_ADDONS", r"C:\Games\World of Warcraft\_forever_\Interface\AddOns")
OUT = os.path.join(ROOT, "out", "small_addons")
EN = os.path.join(OUT, "strings_en.json")
TSV = os.path.join(ROOT, "data", "small_addons_be.tsv")
OUT_LUA = os.path.join(ROOT, "addon", "WoWBY", "data", "addons.lua")
S = r'"((?:[^"\\]|\\.)*)"'
TOK = re.compile(r"%(?:\d+\$)?[-+#0]*\d*(?:\.\d+)?[sdfgixXc]")    # no space flag: "Upgrade % for" is prose


def unesc(s):
    return s.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")


def code_keys(addon, skip):
    """EN keys used as L["…"] / L:Get("…") in the addon's code, with one place each."""
    keys = {}
    for p in sorted(glob.glob(os.path.join(ADD, addon, "**", "*.lua"), recursive=True)):
        rel = os.path.relpath(p, os.path.join(ADD, addon)).replace(os.sep, "/")
        if rel.startswith("Libs/") or skip(rel): continue
        for i, line in enumerate(open(p, encoding="utf-8", errors="replace"), 1):
            for m in re.finditer(r'\bL\[' + S + r'\]|\bL:Get\(' + S, line):
                k = unesc(m.group(1) or m.group(2))
                keys.setdefault(k, "%s:%d  %s" % (rel, i, line.strip()[:70]))
    return keys


def pairs_in(text):
    return {unesc(m.group(1)): unesc(m.group(2)) for m in re.finditer(r'\[\s*' + S + r'\s*\]\s*=\s*' + S, text)}


def dump():
    items = []
    # Need: ruRU file keys (EN) + L["…"] in code; "X|few" keys are a Russian-only plural slot
    ru = pairs_in(open(os.path.join(ADD, "Need", "Locale_ruRU.lua"), encoding="utf-8").read())
    keys = code_keys("Need", lambda r: r.startswith("Locale"))
    for k in sorted(set(keys) | {k for k in ru if not k.endswith("|few")}):
        items.append({"addon": "Need", "key": k, "en": k, "ru": ru.get(k), "few": ru.get(k + "|few"), "ctx": keys.get(k, "")})
    # TheFishingLog: same shape (keys are the English)
    ru = pairs_in(open(os.path.join(ADD, "TheFishingLog", "Locales", "ruRU.lua"), encoding="utf-8").read())
    keys = code_keys("TheFishingLog", lambda r: r.startswith("Locales/"))
    for k in sorted(set(keys) | set(ru)):
        items.append({"addon": "TheFishingLog", "key": k, "en": k, "ru": ru.get(k), "ctx": keys.get(k, "")})
    # Lorekeeper: KEY = English in the enUS block, the Russian block for reference
    src = open(os.path.join(ADD, "Lorekeeper", "Localization.lua"), encoding="utf-8").read()
    def block(loc):
        m = re.search(r'if LOCALE == "%s" then(.*?)\nreturn end' % loc, src, re.S)
        return {k: unesc(v) for k, v in re.findall(r'LK\["(\w+)"\]\s*=\s*' + S, m.group(1))} if m else {}
    en, ru = block("enUS"), block("ruRU")
    for k, v in sorted(en.items()):
        if k.startswith("SlashLoreK") or k.startswith("Contributor"): continue      # slash commands / names
        items.append({"addon": "Lorekeeper", "key": k, "en": v, "ru": ru.get(k), "ctx": ""})
    os.makedirs(OUT, exist_ok=True)
    json.dump(items, open(EN, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    be = load_be()
    q = [{k: v for k, v in i.items() if v and not (k == "en" and v == i["key"])} for i in items if (i["addon"], i["key"]) not in be]
    json.dump(q, open(os.path.join(OUT, "queue.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    for a in ("Need", "TheFishingLog", "Lorekeeper"):
        sel = [i for i in items if i["addon"] == a]
        print("%-14s %4d strings, %6d chars" % (a, len(sel), sum(len(i["en"]) for i in sel)))
    print("queue: %d items, %d chars → out/small_addons/queue.json" % (len(q), sum(len(json.dumps(i, ensure_ascii=False)) for i in q)))


def load_be():
    be = {}
    if os.path.exists(TSV):
        for line in open(TSV, encoding="utf-8"):
            line = line.rstrip("\n")
            parts = line.split("\t")
            if len(parts) == 3 and parts[2]:
                be[(parts[0], parts[1].replace("\\n", "\n"))] = parts[2].replace("\\n", "\n")
    return be


def toks(s):
    return [m.group(0)[-1] for m in TOK.finditer(re.sub(r"\|4[^;]*;", "", s.replace("%%", "")))]


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def build():
    items = {(i["addon"], i["key"]): i["en"] for i in json.load(open(EN, encoding="utf-8"))}
    be = load_be()
    bad = []
    for (a, k), v in be.items():
        if (a, k) not in items: bad.append("%s %r: no such key" % (a, k)); continue
        if toks(v) != toks(items[(a, k)]): bad.append("%s %r: tokens %s != %s" % (a, k, toks(v), toks(items[(a, k)])))
    for b in bad: print("  ERROR", b)
    if bad: sys.exit("%d errors: data/addons.lua not written" % len(bad))
    L = ["-- WoWBY/data/addons.lua: Belarusian for Need / TheFishingLog / Lorekeeper — GENERATED by tools/build_small_addons.py",
         "WoWBY_AddonsBE = {Need = {}, TheFishingLog = {}, Lorekeeper = {}}", "local A = WoWBY_AddonsBE"]
    for (a, k), v in sorted(be.items()):
        L.append("A.%s[%s]=%s" % (a, lua_str(k), lua_str(v)))
    open(OUT_LUA, "w", encoding="utf-8", newline="\n").write("\n".join(L) + "\n")
    print("small addons: %d / %d strings → data/addons.lua" % (len(be), len(items)))


if __name__ == "__main__":
    dump() if "--dump" in sys.argv else build()
