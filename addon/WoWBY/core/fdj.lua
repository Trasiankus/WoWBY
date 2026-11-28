-- WoWBY/core/fdj.lua — Belarusian language for ForeverDungeonJournal (owner 2026-11-27).
local _, W = ...
-- FDJ keeps its text in plain add-on tables: FDJ.Locales[lang] (UI strings by key, FDJ.L falls back to enUS) and
-- FDJ.ContentLocales[lang] (dungeons / bosses / quests / places / replacements / slotParts), and every caller asks
-- FDJ.GetLanguage() at run time. WoWBY adds lang "beBY" from data/fdj.lua (tools/build_fdj.py: our names / quest
-- texts paired by English + data/fdj_be.tsv) and answers "beBY" while WoWBY is in Belarusian and the player has not
-- picked a journal language (/dj lang). Plain add-on tables only: no Blizzard frame or global is touched (no taint).
-- Its fonts are font FAMILIES (roman / russian … members): the Cyrillic member is FRIZQT___CYR / MORPHEUS_CYR, and
-- MORPHEUS_CYR lacks і/ў -> the Cyrillic members are repointed to our *_BY faces.
local done

local function fix_fonts(FDJ)
    for _, font in pairs(FDJ.OwnFontObjects or {}) do
        if type(font) == "table" and font.GetFontObjectForAlphabet then
            local ok, member = pcall(font.GetFontObjectForAlphabet, font, "russian")
            if ok and member and member.GetFont then
                local file, size, flags = member:GetFont()
                local by = file and W.by_font(file)
                if by and by ~= file and size and size > 0 then pcall(member.SetFont, member, by, size, flags or "") end
            end
        end
    end
end

function W.hook_fdj()
    if done then return end
    local FDJ = _G.ForeverDungeonJournal_NS
    if type(FDJ) ~= "table" or type(FDJ.GetLanguage) ~= "function" or type(WoWBY_FDJ) ~= "table" then return end
    done = true
    FDJ.Locales = FDJ.Locales or {}
    FDJ.ContentLocales = FDJ.ContentLocales or {}
    FDJ.Locales.beBY = WoWBY_FDJ.L
    FDJ.ContentLocales.beBY = WoWBY_FDJ.C
    local orig = FDJ.GetLanguage
    FDJ.GetLanguage = function(...)
        local db = ForeverDungeonJournalDB
        local own = db and db.language
        if W.is_be() and (own == nil or own == "" or own == "auto") then return "beBY" end
        return orig(...)
    end
    pcall(fix_fonts, FDJ)
end
