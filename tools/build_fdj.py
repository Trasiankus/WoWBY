"""Belarusian language for the ForeverDungeonJournal add-on (owner 2026-11-27).

FDJ keeps its text in plain add-on tables: FDJ.Locales[lang] (UI strings by key) and FDJ.ContentLocales[lang]
(dungeons / bosses / quests / places / replacements / slotParts). WoWBY adds lang "beBY" (core/fdj.lua) from
addon/WoWBY/data/fdj.lua, written here:
  * names, zones, quest titles / objectives, factions, UI words: paired by the English text with what WoWBY already
    ships (translations/*: the review export of data/be, so hand fixes are in);
  * FDJ's own prose (UI strings, dungeon descriptions, map notes, quest summaries that are not the game's objective
    text): data/fdj_be.tsv (EN TAB BE), hand / agent translated.
Input: out/fdj/*.json from tools/fdj_dump.py (EN + RU tables of the installed FDJ).
--missing writes out/fdj/missing.json (EN strings still without Belarusian), the queue for data/fdj_be.tsv."""
import json, os, re, sys

sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
FDJ = os.path.join(ROOT, "out", "fdj")
TR = os.path.join(ROOT, "translations")
HAND = os.path.join(ROOT, "data", "fdj_be.tsv")
OUT_LUA = os.path.join(ROOT, "addon", "WoWBY", "data", "fdj.lua")


def jl(path):
    out = []
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            line = line.strip()
            if line:
                out.append(json.loads(line))
    return out


def load_maps():
    names, zones, ui = {}, {}, {}
    for g in ("vanilla", "forever"):
        for r in jl(os.path.join(TR, g, "names.jsonl")):
            if r.get("bel"): names.setdefault(r["en"], r["bel"])
        for f in ("zones.jsonl", "poi.jsonl", "wmo.jsonl"):
            for r in jl(os.path.join(TR, g, f)):
                if r.get("bel"): zones.setdefault(r["en"], r["bel"])
        for r in jl(os.path.join(TR, g, "factions.jsonl")):
            if r.get("bel"): zones.setdefault(r["en"], r["bel"])
    for r in jl(os.path.join(TR, "ui", "ui.jsonl")):
        if r.get("bel"): ui.setdefault(r["en"], r["bel"])
    quests = {}
    for g in ("vanilla", "forever"):
        p = os.path.join(TR, g, "quests.json")
        if os.path.exists(p):
            for k, v in json.load(open(p, encoding="utf-8")).items():
                if v.get("bel"):
                    quests.setdefault(k, v)
    items = {}
    for g in ("vanilla", "forever"):
        for r in jl(os.path.join(TR, g, "item_names.jsonl")):
            if r.get("bel"): items.setdefault(r["en"], r["bel"])
    return names, zones, ui, quests, items


def load_hand():
    hand = {}
    if os.path.exists(HAND):
        for line in open(HAND, encoding="utf-8"):
            if not line.strip() or line.startswith("#"):
                continue
            p = line.rstrip("\n").split("\t")
            if len(p) >= 2 and p[1]:
                hand[p[0].replace("\\n", "\n")] = p[1].replace("\\n", "\n")
    return hand


def norm_q(s):
    return re.sub(r"\s+", " ", (s or "").replace("$B", " ").replace("\n", " ")).strip().rstrip(".").lower()


def merge(draft):
    """--merge out/fdj/draft_N.tsv: add a checked agent draft to data/fdj_be.tsv (existing rows win)"""
    have = load_hand()
    add = []
    for line in open(draft, encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) >= 2 and p[0] and p[1] and p[0].replace("\\n", "\n") not in have:
            add.append("%s\t%s\n" % (p[0], p[1]))
    new = not os.path.exists(HAND)
    with open(HAND, "a", encoding="utf-8", newline="\n") as f:
        if new:
            f.write("# ForeverDungeonJournal strings: EN <TAB> BE (tools/build_fdj.py). Names / quest texts WoWBY already\n"
                    "# ships are paired automatically and need no row here; a row here wins over them.\n")
        f.writelines(add)
    print("merged %d rows from %s" % (len(add), draft))


def main():
    if "--merge" in sys.argv:
        return merge(sys.argv[sys.argv.index("--merge") + 1])
    want_missing = "--missing" in sys.argv
    loc_en = json.load(open(os.path.join(FDJ, "locale_en.json"), encoding="utf-8"))
    content_ru = json.load(open(os.path.join(FDJ, "content_ru.json"), encoding="utf-8"))
    db = json.load(open(os.path.join(FDJ, "db.json"), encoding="utf-8"))
    names, zones, ui, quests, items = load_maps()
    hand = load_hand()
    missing = {}

    loc_ru = json.load(open(os.path.join(FDJ, "locale_ru.json"), encoding="utf-8"))
    ru_places = dict(content_ru.get("places", {}))
    ru_places.update(content_ru.get("bosses", {}))
    for pair in content_ru.get("replacements", []):
        ru_places[pair[0].replace("%%", "%").replace("%-", "-").replace("%.", ".").replace("%(", "(").replace("%)", ")")] = pair[1]
    for k, v in content_ru.get("slotParts", {}).items():
        ru_places[k] = v
    for dn, dv in content_ru.get("dungeons", {}).items():
        if dn in db:
            ru_places[dn] = dv.get("name", "")
            if db[dn].get("description") and dv.get("description"):
                ru_places[db[dn]["description"]] = dv["description"]

    def miss(kind, en, ru=None):
        e = missing.setdefault(kind, {}).setdefault(en, {"n": 0})
        e["n"] += 1
        ru = ru or ru_places.get(en)
        if ru and isinstance(ru, str): e["ru"] = ru

    def place(en):
        """a name / place / 'NPC, Place' list: every comma part known, or nothing"""
        if not en:
            return None
        if en in hand: return hand[en]
        for m in (names, zones, items):
            if en in m: return m[en]
        parts = [p.strip() for p in en.split(",")]
        if len(parts) > 1:
            out = []
            for p in parts:
                b = hand.get(p) or names.get(p) or zones.get(p) or items.get(p)
                cm = re.match(r"^(.*?)\s*(\([\d.]+, [\d.]+\))$", p)          # "Азшара (43.4, 17.4)"
                if not b and cm:
                    b2 = hand.get(cm.group(1)) or names.get(cm.group(1)) or zones.get(cm.group(1))
                    b = b2 and (b2 + " " + cm.group(2))
                if not b:
                    return None
                out.append(b)
            return ", ".join(out)
        return None

    # --- UI strings
    L = {}
    for k, en in loc_en.items():
        if not isinstance(en, str):
            continue
        be = hand.get(en) or ui.get(en)
        if be: L[k] = be
        else: miss("ui", en, loc_ru.get(k))

    # --- content
    C = {"dungeons": {}, "bosses": {}, "quests": {}, "places": {}, "replacements": [], "slotParts": {}}
    for dname, d in db.items():
        e = {}
        be = place(dname) or hand.get(dname)
        if be: e["name"] = be
        else: miss("dungeon", dname)
        if d.get("description"):
            b = hand.get(d["description"])
            if b: e["description"] = b
            else: miss("prose", d["description"])
        if e: C["dungeons"][dname] = e
        for boss in d.get("bosses") or []:
            if not isinstance(boss, dict) or not boss.get("name"):
                continue
            n = boss["name"]
            b = place(n)
            if b: C["bosses"][n] = b
            elif n != "Trash Drops": miss("boss", n)
        for q in d.get("quests") or []:
            if not isinstance(q, dict):
                continue
            qid, qe = q.get("id"), {}
            tr_t = quests.get("%s.t" % qid)
            if tr_t and q.get("name") and norm_q(tr_t["en"]) == norm_q(q["name"]):
                qe["name"] = tr_t["bel"]
            elif q.get("name"):
                b = hand.get(q["name"])
                if b: qe["name"] = b
                else: miss("quest_title", q["name"], (content_ru.get("quests", {}).get(str(qid)) or {}).get("name"))
            if q.get("objective"):
                tr_o = quests.get("%s.o" % qid)
                if tr_o and norm_q(tr_o["en"]) == norm_q(q["objective"]):
                    qe["objective"] = tr_o["bel"]
                else:
                    b = hand.get(q["objective"])
                    if b: qe["objective"] = b
                    else: miss("objective", q["objective"], (content_ru.get("quests", {}).get(str(qid)) or {}).get("objective"))
            if qe and qid: C["quests"][qid] = qe
    # places: FDJ translates "NPC, Subzone, Zone (x, y)" part by part (LocalizeFreeText), so every comma part is a key
    parts = set(content_ru.get("places", {}))
    for d in db.values():
        if d.get("location"): parts.add(d["location"])
        for q in d.get("quests") or []:
            if isinstance(q, dict):
                for f in ("pickup", "turnin"):
                    if q.get(f): parts.add(q[f])
    for s in sorted(parts):
        if place(s):
            C["places"][s] = place(s)
            continue
        # FDJ splits on " — " and then on every comma: those pieces are the keys it looks up
        pieces = []
        for seg in s.split(" — "):
            pieces.append(seg)
            pieces += [x.strip() for x in seg.split(",")]
        whole_needed = False
        for p in pieces:
            if not p or p in C["places"]:
                continue
            b = place(p)
            if b:
                C["places"][p] = b
            elif "," not in p and p.count("(") == p.count(")") and not re.match(r"^[\d.() ]+$", p):
                miss("place", p)
            else:
                whole_needed = True
        if whole_needed and "(" in s:
            miss("place", s)                   # a piece with coordinates: FDJ needs the whole string
    for pair in content_ru.get("replacements", []):
        en = pair[0].replace("%%", "%").replace("%-", "-").replace("%.", ".").replace("%(", "(").replace("%)", ")")
        b = hand.get(en)
        if b: C["replacements"].append([pair[0], b.replace("%", "%%")])
        else: miss("prose", en)
    slots = set(content_ru.get("slotParts", {}))
    for d in db.values():                              # loot rows: {id, name, "Main Hand, Mace", quality}
        for boss in d.get("bosses") or []:
            for it in (boss.get("loot") or []) if isinstance(boss, dict) else []:
                if isinstance(it, list) and len(it) > 2 and isinstance(it[2], str):
                    slots.update(x.strip() for x in it[2].split(",") if x.strip())
    for en in sorted(slots):
        b = hand.get(en) or ui.get(en)
        if b: C["slotParts"][en] = b
        else: miss("ui", en)
    for en in content_ru.get("bosses", {}):
        if en not in C["bosses"]:
            b = place(en)
            if b: C["bosses"][en] = b
            elif en != "Trash Drops": miss("boss", en)

    if want_missing:
        json.dump(missing, open(os.path.join(FDJ, "missing.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        # translation queue: batches of <= 90k characters as the agent reads them (owner rule R1025)
        rows = [{"kind": k, "en": en, "ru": e.get("ru", "")} for k, v in missing.items() for en, e in v.items()]
        batches, cur, size = [], [], 0
        for r in rows:
            n = len(json.dumps(r, ensure_ascii=False))
            if cur and size + n > 90000:
                batches.append(cur); cur, size = [], 0
            cur.append(r); size += n
        if cur: batches.append(cur)
        for f in os.listdir(FDJ):
            if f.startswith("queue_"): os.remove(os.path.join(FDJ, f))
        for i, b in enumerate(batches, 1):
            json.dump(b, open(os.path.join(FDJ, "queue_%d.json" % i), "w", encoding="utf-8"), ensure_ascii=False, indent=0)
        print("queue:", ", ".join("queue_%d.json (%d)" % (i, len(b)) for i, b in enumerate(batches, 1)))
    for k, v in missing.items():
        print("missing %-12s %d" % (k, len(v)))
    print("ui %d/%d, dungeons %d, bosses %d, quests %d, places %d, replacements %d, slotParts %d" % (
        len(L), len(loc_en), len(C["dungeons"]), len(C["bosses"]), len(C["quests"]), len(C["places"]),
        len(C["replacements"]), len(C["slotParts"])))
    write_lua(L, C)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def lua_val(v, ind=""):
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, list):
        return "{" + ", ".join(lua_val(x, ind) for x in v) + "}"
    if isinstance(v, dict):
        items = []
        for k in sorted(v, key=lambda k: (isinstance(k, str), str(k))):
            key = "[%s]" % k if isinstance(k, int) else "[%s]" % lua_str(str(k))
            items.append("%s %s = %s" % (ind, key, lua_val(v[k], ind + " ")))
        return "{\n" + ",\n".join(items) + "\n" + ind + "}"
    return str(v)


def write_lua(L, C):
    C = dict(C)
    C["quests"] = {int(k): v for k, v in C["quests"].items()}
    s = ("-- Belarusian language for ForeverDungeonJournal (generated by tools/build_fdj.py; do not edit by hand:\n"
         "-- names / quests come from data/be, FDJ's own prose from data/fdj_be.tsv)\n"
         "WoWBY_FDJ = {\nL = " + lua_val(L) + ",\nC = " + lua_val(C) + "\n}\n")
    open(OUT_LUA, "w", encoding="utf-8", newline="\n").write(s)


if __name__ == "__main__":
    main()
