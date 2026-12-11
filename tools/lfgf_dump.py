"""LFG Forever (third-party group finder) English strings → out/lfgf/strings_en.json (R1045, owner 2026-12-08).
Its core/locale.lua builds one table LFGF.L {KEY = English}; this runs that file in a sandboxed Lua (lupa) with the
two helpers stubbed to their English fallback (Blizzard(global, en) / ClassName(token, en)) and the language-pack
search switched off, then also records which keys reuse a Blizzard GlobalString (their Belarusian can come from
WoWBY's UI dictionary). After an LFG Forever update: run this, then tools/build_lfgf.py --missing."""
import json, os, re, sys
sys.stdout.reconfigure(encoding="utf-8")
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SRC = os.path.join(os.environ.get("WOW_ADDONS", r"C:\Games\World of Warcraft\_forever_\Interface\AddOns"),
                   "LFGForever", "core", "locale.lua")
OUT = os.path.join(ROOT, "out", "lfgf")


def main():
    from lupa import LuaRuntime
    src = open(SRC, encoding="utf-8").read()
    # cut the language-pack search (needs C_AddOns): everything after "LFGF.L = L"
    cut = src.index("LFGF.L = L")
    body = src[:cut] + "LFGF.L = L\nreturn L\n"
    globals_used = dict(re.findall(r'(\w+)\s*=\s*Blizzard\("(\w+)"', src))
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("LOCALIZED_CLASS_NAMES_MALE = nil")
    fn = lua.eval("function(code) local f = assert(load(code, 'locale.lua')); "
                  "return f('LFGForever', {}) end")
    L = fn(body)
    strings = {k: v for k, v in L.items() if isinstance(v, str)}
    os.makedirs(OUT, exist_ok=True)
    json.dump({"strings": dict(sorted(strings.items())), "blizzard": globals_used},
              open(os.path.join(OUT, "strings_en.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("%d strings (%d from Blizzard globals), %d chars → out/lfgf/strings_en.json" % (
        len(strings), len(globals_used), sum(len(v) for v in strings.values())))


if __name__ == "__main__":
    main()
