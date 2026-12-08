-- WoWBY/core/fonts.lua — patching Blizzard font objects.
-- Split from core.lua (tools/split_core.py); shared state lives in the addon namespace W.
local _, W = ...
-- ---------- Cyrillic-capable font for Blizzard's Friz Quadrata font objects ----------
-- The enUS client's FRIZQT__ has no Cyrillic -> translated zone names showed as boxes (map breadcrumbs,
-- dropdowns). FRIZQT_BY.ttf = Forever's own FRIZQT___CYR (Cyrillic + і/ў); size and flags are kept.
local patched_fonts = {}
function W.patch_fonts()
    for _, obj in pairs(_G) do
        if type(obj) == "table" and type(obj.GetObjectType) == "function" then
            local ok, kind = pcall(obj.GetObjectType, obj)
            if ok and kind == "Font" then
                local file, size, flags = obj:GetFont()
                local by = file and W.by_font(file)
                if by and file ~= by then
                    if pcall(obj.SetFont, obj, by, size, flags or "") then patched_fonts[obj] = true end
                end
            end
        end
    end
end
-- R1041 (2026-12-08, Questie tracker / EllesmereUI map drew boxes): addons pick fonts through LibSharedMedia
-- (LSM:Fetch("font", "Friz Quadrata TT") = the enUS FRIZQT__ without Cyrillic) and SetFont the path directly, so
-- our Font-object patch never reaches them. LSM's font table is repointed to the *_BY faces (they keep Latin);
-- fonts registered later are caught by LSM's own callback. LSM is addon code: no taint.
local lsm_cb
function W.patch_lsm()
    local LibStub = _G.LibStub
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    local t = lsm and lsm.MediaTable and lsm.MediaTable.font
    if type(t) ~= "table" then return end
    for name, path in pairs(t) do
        local by = type(path) == "string" and W.by_font(path)
        if by and path ~= by then t[name] = by end
    end
    if not lsm_cb and lsm.RegisterCallback then
        lsm_cb = {}
        pcall(lsm.RegisterCallback, lsm_cb, "LibSharedMedia_Registered", function(_, mtype)
            if mtype == "font" then W.patch_lsm() end
        end)
    end
end
-- EllesmereUI (owner 2026-12-08: minimap, quest-log list, Esc menu drew boxes): its bundled faces (Expressway…)
-- lack і/ў or Cyrillic. It has its own locale glyph fallback (ruRU → FRIZQT___CYR; every bundled pick then
-- resolves to it). On an English client WoWBY sets that fallback to FRIZQT_BY with a script class of its own
-- ("wowby", so the ruRU-only "bundled face has Russian" branch is skipped) and lets EllesmereUI re-resolve.
-- Runs at WoWBY's ADDON_LOADED: after EllesmereUI's own locale pass, before PLAYER_LOGIN (its modules set fonts then).
function W.patch_ellesmere()
    local E = _G.EllesmereUI
    if type(E) ~= "table" or type(E.RefreshLocaleFontFallback) ~= "function" then return end
    if E.LOCALE and E.LOCALE ~= "enUS" then return end          -- a display locale of its own (ruRU / CJK) wins
    if E._localeFont == W.FONT and E.LOCALE_FONT_FALLBACK == W.FONT and E._FONT_CYR_FILE == W.FONT then return end
    E._localeFont = W.FONT
    E._localeScript = "wowby"
    -- Texts are drawn through font FAMILIES (CreateFontFamily): the "russian" member of a face without Cyrillic is
    -- the hard-wired Fonts\FRIZQT___CYR.TTF, which an English client lacks → boxes (quest-log zone headers, search
    -- box, 2026-12-08). Point it at FRIZQT_BY and drop the families / per-path answers built with the old file.
    E._FONT_CYR_FILE = W.FONT
    -- "Blizzard Default" / "Blizzard Chat" font picks resolve to the client's own file (Fonts\FRIZQT__.TTF) before
    -- the fallback is consulted, and EllesmereUI then SetFonts strings with that path directly (quest-log zone
    -- headers: `/wowby fs` showed font=Fonts\FRIZQT__.TTF). Every path its getters hand out goes through by_font.
    if not E._wowby_wrapped then
        E._wowby_wrapped = true
        local function by(p) return type(p) == "string" and W.by_font(p) or p end
        for _, fn in ipairs({ "GetFontPath", "ResolveFontName", "GetBlizzardFontPath", "GetBlizzardChatFontPath" }) do
            local orig = E[fn]
            if type(orig) == "function" then
                E[fn] = function(...)
                    local p, a, b = orig(...)
                    return by(p), a, b
                end
            end
        end
    end
    if type(E._fontPathCyr) == "table" then wipe(E._fontPathCyr); E._fontPathCyr[W.FONT] = true end
    if type(E._fontFamilies) == "table" then wipe(E._fontFamilies) end
    E.RefreshLocaleFontFallback()
end
-- Cold client start (not /reload): some labels on patched Font objects rendered BLANK (Esc-menu header, Settings
-- tabs, 2026-09-28) until a reload — the font file was still loading when they were first drawn. A few seconds
-- after the first login every patched Font is nudged (size +1, then back) so its FontStrings re-render.
function W.refresh_fonts()
    for obj in pairs(patched_fonts) do
        local file, size, flags = obj:GetFont()
        if file and size and size > 0 then
            pcall(obj.SetFont, obj, file, size + 1, flags or "")
            pcall(obj.SetFont, obj, file, size, flags or "")
        end
    end
end
