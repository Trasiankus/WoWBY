"""Dump ForeverDungeonJournal's localization tables (enUS UI strings, ruRU UI + content, the English DB text) to
out/fdj/*.json, read with lupa from the installed add-on. Used by tools/build_fdj.py (WoWBY's Belarusian FDJ language).
The add-on's code is never copied into WoWBY: only its EN / RU strings are read here to pair them with our translations."""
import json, os, sys
from lupa import LuaRuntime

sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from forever_client import install_dirs  # noqa: E402

FDJ_DIR = os.path.join(install_dirs()[-1], "Interface", "AddOns", "ForeverDungeonJournal")
OUT = os.path.join(ROOT, "out", "fdj")

# Files that only define tables (no frames): enough to get every string FDJ can show.
FILES = ["Core/Bootstrap.lua", "Localization/Localization.lua", "Localization/Locale_ruRU.lua", "Localization/Content_ruRU.lua",
         "Localization/Content_NewDungeons.lua", "Data/Dungeons.lua", "Data/SharedLoot.lua", "Data/Bosses.lua",
         "Data/QuestChains.lua", "Data/QuestRewards.lua", "Data/QuestUpdates.lua", "Localization/Content_Verified.lua"]  # TOC order


def to_py(v, depth=0):
    if depth > 40:
        return None
    if hasattr(v, "items") and not isinstance(v, (str, bytes)):
        d = {}
        for k, x in v.items():
            d[k.decode("utf-8", "replace") if isinstance(k, bytes) else (k if isinstance(k, (str, int, float)) else str(k))] = to_py(x, depth + 1)
        keys = list(d)
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [d[k] for k in range(1, len(keys) + 1)]
        return d
    if isinstance(v, bytes):
        return v.decode("utf-8", "replace")
    if callable(v):
        return None
    return v


def main():
    lua = LuaRuntime(unpack_returned_tuples=True, encoding=None)
    lua.execute(b"""
        FDJ_NS = {}
        _G.ForeverDungeonJournal_NS = FDJ_NS
        GetLocale = function() return "enUS" end
        C_Timer = { After = function() end, NewTicker = function() return {} end }
        CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
        hooksecurefunc = function() end
        issecretvalue = function() return false end
    """)
    loader = lua.eval(b"""function(src, name)
        local f, err = (loadstring or load)(src, name)
        if not f then return err end
        local ok, e = pcall(f, "ForeverDungeonJournal", FDJ_NS)
        if not ok then return e end
    end""")
    for rel in FILES:
        p = os.path.join(FDJ_DIR, rel)
        if not os.path.exists(p):
            print("missing", rel)
            continue
        err = loader(open(p, "rb").read(), ("@" + rel).encode())
        if err:
            print("error in", rel, ":", err.decode("utf-8", "replace")[:200] if isinstance(err, bytes) else err)
    ns = lua.eval(b"FDJ_NS")
    os.makedirs(OUT, exist_ok=True)
    data = {
        "locale_en": to_py(ns[b"Locales"][b"enUS"]) if ns[b"Locales"] else {},
        "locale_ru": to_py(ns[b"Locales"][b"ruRU"]) if ns[b"Locales"] and ns[b"Locales"][b"ruRU"] else {},
        "content_ru": to_py(ns[b"ContentLocales"][b"ruRU"]) if ns[b"ContentLocales"] else {},
        "db": to_py(ns[b"DB"]) if ns[b"DB"] else {},
    }
    for k, v in data.items():
        json.dump(v, open(os.path.join(OUT, k + ".json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        print(k, len(v) if v else 0)
    print("other FDJ fields:", sorted(str(k) for k in ns.keys())[:80])


if __name__ == "__main__":
    main()
