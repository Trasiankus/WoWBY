-- WoWBY/core/quests.lua — quest text, DialogueUI quest data, gossip, objectives, quest frames, quest log, tracker.
-- Split from core.lua (tools/split_core.py); shared state lives in the addon namespace W.
local _, W = ...
-- ---------- quest text getters (QuestInfo / QuestFrame call these globals in mainline) ----------
local orig = {}

-- ---------- text variants by the player's sex / race (R510) ----------
-- A field can come in several versions (842's completion: women get another paragraph) and our sources hold one, so a
-- woman would read the Belarusian of the men's text. WoWBY_QSig (tools/quest_sig.py, split + hash must stay identical)
-- = the English each translation was made from: "h,h;h|h,h", per source (|) per paragraph (;) up to 2 sentence hashes.
-- A source is there when each of its paragraphs has a sentence in the live text. No source there → a real variant: the
-- live English is shown and harvested as field#hash, next to the normal entry. Decided once per quest + field + text.
local QSIG = WoWBY_QSig or {}
local SIG_MOD = 2147483647
local SIG_MIN = 20
local function sig_letters(s) return (s:lower():gsub("[^a-z]", "")) end
local function sent_hash(n)
    local h = 0
    for i = 1, #n do h = (h * 31 + n:byte(i)) % SIG_MOD end
    return h
end
local function sent_set(text)
    local set = {}
    for s in text:gsub("%$[Bb]", "\n"):gmatch("[^%.!%?\r\n]+") do
        local n = sig_letters(s)
        if #n >= SIG_MIN then set[tostring(sent_hash(n))] = true end
    end
    return set
end
local function source_there(src, set)
    for para in src:gmatch("[^;]+") do
        local hit = false
        for h in para:gmatch("%d+") do
            if set[h] then hit = true; break end
        end
        if not hit then return false end
    end
    return true
end
local function sig_differs(sig, text)
    if sig_letters(text) == "" then return false end       -- GetProgressText etc. outside their stage can be empty
    local set = sent_set(text)
    for src in sig:gmatch("[^|]+") do
        if source_there(src, set) then return false end
    end
    return true
end
local variant_seen = {}
-- `harvest` only where the text is sure to be the shown one: outside its stage a getter may hold another quest's text
function W.quest_variant(qid, field, text, harvest)
    local en = GetLocale and GetLocale()
    if W.RU or not (en == "enUS" or en == "enGB") then return false end      -- the sources are English
    local q = qid and QSIG[qid]
    local sig = q and q[field]
    local t = sig and plain(text)
    if not t then return false end
    local key = qid .. field
    local c = variant_seen[key]
    if not c or c.t ~= t then
        c = { t = t, v = sig_differs(sig, t) }
        variant_seen[key] = c
    end
    if c.v and harvest and not c.kept then
        c.kept = true
        local tokens = W.player_tokens and W.player_tokens(t) or t
        W.harvest_quest(qid, field .. "#" .. sent_hash(sig_letters(tokens)), t)
    end
    return c.v
end
-- R943: the Belarusian of a known variant (WoWBY_QVar[qid]["d#<hash>"], data/quest_variants_be.tsv): the same key the
-- harvest wrote, so a translated variant shows instead of the live English
function W.variant_be(qid, field, text)
    local v = qid and WoWBY_QVar and WoWBY_QVar[tostring(qid)]
    local t = v and plain(text)
    if not t then return nil end
    local tokens = W.player_tokens and W.player_tokens(t) or t
    local be = v[field .. "#" .. sent_hash(sig_letters(tokens))]
    return be and W.substitute(be, qid, t)
end

local function wrap(name, field)
    orig[name] = _G[name]
    if not orig[name] then return end
    _G[name] = function(...)
        local text = orig[name](...)
        if type(text) == "string" then
            local qid = GetQuestID and GetQuestID()
            if W.needs_harvest(qid, field) then W.harvest_quest(qid, field, text) end
            if W.is_be() then
                local e = W.entry_for(qid)
                if e and e[field] then
                    if not W.quest_variant(qid, field, text) then return W.substitute(e[field], qid, text) end
                    local vb = W.variant_be(qid, field, text)
                    if vb then return vb end
                end
            end
        end
        return text
    end
end
wrap("GetTitleText",     "t")
wrap("GetQuestText",     "d")
wrap("GetObjectiveText", "o")
wrap("GetProgressText",  "p")
wrap("GetRewardText",    "c")

-- the variant harvest (R510) at the stage's own event: the getter holds this quest's text, with or without DialogueUI
local STAGE_FIELD = { QUEST_DETAIL = { "d", "GetQuestText" }, QUEST_PROGRESS = { "p", "GetProgressText" },
                      QUEST_COMPLETE = { "c", "GetRewardText" } }
function W.quest_variant_event(event)
    local st = STAGE_FIELD[event]
    local get = st and orig[st[2]]
    local qid = get and GetQuestID and GetQuestID()
    local e = qid and qid ~= 0 and W.Q[tostring(qid)]
    if e and e[st[1]] then W.quest_variant(qid, st[1], get(), true) end
end

-- ---------- DialogueUI (optional; Peterodox) ----------
-- DialogueUI captures the quest getters before WoWBY loads, so our wraps never reach it. It has an official
-- translator interface instead (DialogueUIAPI.SetTranslator, as WowUkrainizer uses): it shows our text under /
-- instead of the English, with its own toggle button. Everything here is skipped when DialogueUI is absent.
local DUI_FIELDS = { { "title", "t", "GetTitleText" }, { "description", "d", "GetQuestText" },
                     { "objective", "o", "GetObjectiveText" }, { "progress", "p", "GetProgressText" },
                     { "completion", "c", "GetRewardText" } }
function W.dui_quest_data(qid)
    local current = GetQuestID and GetQuestID() == qid
    if current then                                                      -- our wraps harvest untranslated fields
        for _, f in ipairs(DUI_FIELDS) do if _G[f[3]] then pcall(_G[f[3]]) end end
    end
    if not (W.is_be() and W.on("quests")) then return nil end
    local e = W.entry_for(qid)
    if not e then return nil end
    local out = {}
    for _, f in ipairs(DUI_FIELDS) do
        local en = current and orig[f[3]] and orig[f[3]]() or nil
        if e[f[2]] then
            -- no live text (not the quest in the dialog): nothing to compare, the translation stands
            if type(en) == "string" and W.quest_variant(qid, f[2], en) then
                out[f[1]] = W.variant_be(qid, f[2], en) or en   -- R510: DialogueUI shows this field in English (R943: unless translated)
            else
                out[f[1]] = W.substitute(e[f[2]], qid, type(en) == "string" and en or nil)
            end
        end
    end
    return out.title and out or nil
end

-- quest log details / tooltips: GetQuestLogQuestText([questLogIndex]) -> description, objectives
orig.GetQuestLogQuestText = GetQuestLogQuestText
if orig.GetQuestLogQuestText then
    _G.GetQuestLogQuestText = function(idx, ...)
        local desc, obj = orig.GetQuestLogQuestText(idx, ...)
        local qid
        if idx and C_QuestLog.GetQuestIDForLogIndex then qid = C_QuestLog.GetQuestIDForLogIndex(idx) end
        qid = qid or (C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest())
        if W.needs_harvest(qid, "d") then W.harvest_quest(qid, "d", desc) end
        if W.needs_harvest(qid, "o") then W.harvest_quest(qid, "o", obj) end
        if W.is_be() then
            local e = W.entry_for(qid)
            if e then
                if e.d and type(desc) == "string" then
                    if not W.quest_variant(qid, "d", desc, true) then desc = W.substitute(e.d, qid, desc)
                    else desc = W.variant_be(qid, "d", desc) or desc end
                end
                if e.o and type(obj) == "string" then obj = W.substitute(e.o, qid, obj) end
                local box = QuestScrollFrame and QuestScrollFrame.SearchBox
                local q = box and box.GetText and plain(box:GetText())
                if q and q ~= "" and type(obj) == "string" and debugstack and (debugstack(2, 2, 0) or ""):find("Matches") then
                    local t = W.be_title(qid) or ""
                    obj = obj .. "\n" .. t .. "\n" .. cyr_lower(t .. " " .. obj .. " " .. (desc or ""))
                end
            end
        end
        return desc, obj
    end
end

-- ---------- gossip (text by EN match; quest titles by questID) ----------
local function tr_gossip(t)
    if type(t) == "string" and t ~= "" then
        local b = W.gossip_be(t)
        if not b then W.harvest("gossip", t, W.npc_key()) end
        if b and W.on("quests") then return W.substitute(b) end
    end
    return t
end
local function tr_gossip_quests(t)
    if W.is_be() and type(t) == "table" then
        for _, q in ipairs(t) do
            local be = q.questID and W.be_title(q.questID)
            if be then q.title = be end
        end
    end
    return t
end
if C_GossipInfo then
    -- options ("The Bank", "The Inn"…): by exact EN in the gossip table (data/gossip_fix.tsv + translations);
    -- misses are harvested like gossip text
    local function tr_gossip_options(t)
        if type(t) ~= "table" then return t end
        for _, o in ipairs(t) do
            local nm = type(o) == "table" and plain(o.name)
            if nm and nm ~= "" then
                local b = W.gossip_be(nm)
                if not b then W.harvest("gossip", nm, W.npc_key()) end
                if b and W.is_be() and W.on("quests") then o.name = W.substitute(b) end
            end
        end
        return t
    end
    for fn, tr in pairs({ GetText = tr_gossip, GetAvailableQuests = tr_gossip_quests, GetActiveQuests = tr_gossip_quests,
                          GetOptions = tr_gossip_options }) do
        local o = C_GossipInfo[fn]
        if o then C_GossipInfo[fn] = function(...) return tr(o(...)) end end
    end
end

-- ---------- objective lines ("0/7 Gnarlpine Mystic slain", "0/1 Tallonkai's Jewel") ----------
-- Server text, so no stable key: split the counter, translate the name via NPC names / item names.
-- Kills: count first like every other line (owner 2026-10-16, R606; before: RU order «X — забіта: 0/1», R322):
-- «0/6 Забіта: Заклінальнік буры Ал'Акет» — the impersonal «Забіта» never has to agree with the NPC's sex or the
-- number. Items / places: «0/1 X».
W.IE = WoWBY_ItemsEN or {}
local OBJ_VERBS = { slain = "Забіта", killed = "Забіта", destroyed = "Знішчана", defeated = "Пераможана",
                    rescued = "Выратавана", freed = "Вызвалена", captured = "Схоплена", burned = "Спалена",
                    cleansed = "Ачышчана", purified = "Ачышчана", banished = "Выгнана",
                    exterminated = "Знішчана", eliminated = "Знішчана",   -- R633: "0/8 Enchanted Skyhopper Exterminated"
                    healed = "Вылечана", saved = "Выратавана", revived = "Ажыўлена", resurrected = "Уваскрэшана",
                    slaughtered = "Забіта", vanquished = "Пераможана", subdued = "Утаймавана", tamed = "Прыручана",
                    calmed = "Супакоена", fed = "Накормлена", awakened = "Абуджана", released = "Вызвалена" }
                    -- R841: "0/5 Injured Deathguard healed"
-- R846: "<action> <name>" objective lines (Lua patterns; longest first where one is a prefix of another)
local OBJ_ACTIONS = { { "Offer aid to", "Дапамагчы" }, { "Talk to", "Паразмаўляць" }, { "Speak to", "Паразмаўляць" },
                      { "Help", "Дапамагчы" }, { "Aid", "Дапамагчы" }, { "Rescue", "Выратаваць" }, { "Free", "Вызваліць" },
                      { "Heal", "Вылечыць" }, { "Comfort", "Суцешыць" }, { "Protect", "Абараніць" }, { "Defend", "Абараніць" },
                      { "Escort", "Суправаджаць" }, { "Locate", "Знайсці" }, { "Inspect", "Агледзець" },
                      { "Examine", "Агледзець" }, { "Investigate", "Даследаваць" }, { "Kill", "Забіць" }, { "Slay", "Забіць" },
                      { "Defeat", "Перамагчы" }, { "Report to", "Далажыць" }, { "Return to", "Вярнуцца" },
                      { "Visit", "Наведаць" }, { "Greet", "Павітаць" }, { "Wake", "Абудзіць" }, { "Awaken", "Абудзіць" } }
local LOC_VOWEL = {}            -- a name ending in a vowel takes «ў» (UTF-8: each Cyrillic letter is 2 bytes)
for v in ("аеёіоуыэюя"):gmatch("[\208\209][\128-\191]") do LOC_VOWEL[v] = true end
local function verb_line(cnt, word, be) return cnt .. " " .. word .. ": " .. be end
local function obj_name(nm)
    -- WoWBY_Objectives: places / things from the translated harvest ("Darnassus Bank" in "0/1 Darnassus Bank")
    return W.N[nm] or W.IE[nm] or (WoWBY_Objectives or {})[nm] or (W.ui_be and W.ui_be(nm)) or nil
end
local obj_be_core
function W.obj_be(t)
    t = plain(t)
    if not (t and t ~= "" and W.on("quests")) then return nil end
    -- ruRU client (R665): «X – убито: 0/7» → "0/7 X slain" (the RU name inside is found through the aliases)
    if W.RU then
        for _, e in ipairs(W.ru_lines_en(t) or {}) do
            local b = obj_be_core(e)
            if b then return b end
        end
    end
    return obj_be_core(t)
end
function obj_be_core(t)
    local cnt, body = t:match("^(%d+/%d+) (.+)$")
    if not cnt then cnt, body = t:match("^(%d+ x) (.+)$") end        -- quest link tooltips: "1 x Ursal the Mauler" (R313)
    if not cnt then body, cnt = t:match("^(.+): (%d+/%d+)$") end
    if not body then return W.ui_be and W.ui_be(t) or nil end      -- "Ready for turn-in", …
    -- R413: other verbs, same impersonal shape («Бурлівы вецер — знішчана: 4/6»); the objective names the target in the
    -- PLURAL ("Roiling Winds") while the NPC is "Roiling Wind" → a miss is retried without the plural -s
    for verb, word in pairs(OBJ_VERBS) do
        local mob = body:match("^(.+) " .. verb .. "$") or body:match("^(.+) " .. verb:sub(1, 1):upper() .. verb:sub(2) .. "$")
        local be = mob and (obj_name(mob) or (mob:find("s$") and obj_name(mob:sub(1, -2))))
        if be then return verb_line(cnt, word, be) end
    end
    local be = obj_name(body)
    -- "0/1 Speak with Rathiril Sunlance" / "… with the Innkeeper" (R503/R504): «0/1 Паразмаўляць: Ратырыл Сонечная Дзіда»
    -- (the name keeps its nominative; «з» + an unknown name's instrumental can't be built)
    local who = not be and body:match("^Speak with (.+)$")
    if who then
        local wb = obj_name(who) or obj_name((who:gsub("^the ", ""))) or obj_name((who:gsub("^the (%l)", string.upper)))
        if wb then return verb_line(cnt, "Паразмаўляць", wb) end
    end
    -- R639: "0/1 Find Fillion Flamebreeze" → «0/1 Знайсці: Філіян Палымяны Брыз» (same shape, name in the nominative)
    local fw = not be and body:match("^Find (.+)$")
    if fw then
        local wb = obj_name(fw) or obj_name((fw:gsub("^the ", "")))
        if wb then return verb_line(cnt, "Знайсці", wb) end
    end
    -- R846: "0/1 Offer aid to the Frightened Paladin" → «0/1 Дапамагчы: Спалоханы паладзін» (same shape)
    if not be then
        for _, v in ipairs(OBJ_ACTIONS) do
            local nm = body:match("^" .. v[1] .. " (.+)$")
            local wb = nm and (obj_name(nm) or obj_name((nm:gsub("^the ", ""))) or obj_name((nm:gsub("^the (%l)", string.upper))))
            if wb then return verb_line(cnt, v[2], wb) end
            -- "Report to Shari Stilwell in Brill" → «Далажыць: Шары Стылвел (Брыл)»
            local n2, zn
            if nm then n2, zn = nm:match("^(.+) in (.+)$") end
            local zb = zn and ((W.Z or {})[zn] or (WoWBY_POI or {})[zn] or obj_name(zn))
            wb = zb and (obj_name(n2) or obj_name((n2:gsub("^the ", ""))))
            if wb then
                -- R854: «Шары Стылвел у Брыле» where the build learned the locative from our texts, else «(Брыл)»
                local zl = (WoWBY_ZoneLoc or {})[zn]
                if zl then
                    local prep = zl[1]
                    if prep == "у" and LOC_VOWEL[wb:sub(-2)] then prep = "ў" end
                    return verb_line(cnt, v[2], wb .. " " .. prep .. " " .. zl[2])
                end
                return verb_line(cnt, v[2], wb .. " (" .. zb .. ")")
            end
        end
    end
    -- "Use Walk on Air: 1/1" (R436): the ability by its spell name, same impersonal shape
    local sp = not be and body:match("^Use (.+)$")
    local spb = sp and W.spell_name_be and W.spell_name_be(sp)
    if spb then return verb_line(cnt, "Выкарыстана", "«" .. spb .. "»") end
    if not be then return nil end
    return cnt .. " " .. be                               -- count first on every line, also from "X: 0/7" (owner R782)
end
local function norm_line(t) return (t:lower():gsub("[%s%.]+$", ""):gsub("%s+", " ")) end
local obj_line_core
function W.obj_line_be(t, qid)
    -- the quest log marks done lines "… (Complete)" (R446/R447): the line without it, then «(выканана)»
    -- (ruRU, R665: «Цель достигнута: …» / «… (необязательно)» are read in their English form)
    local p = plain(t)
    if p and W.RU then p = W.en_line(p) end
    local base = p and p:match("^(.-) %(Complete%)%.?$")
    if base then
        local be = W.obj_line_be(base, qid)                  -- (may still end in "(Optional)")
        return be and (be .. " (выканана)") or nil
    end
    -- R629: optional objectives "0/1 Listen to Alvarion Windfield's Story (Optional)"
    base = p and p:match("^(.-) %(Optional%)%.?$")
    if base then
        local be = obj_line_core(base, qid)
        return be and (be .. " (неабавязкова)") or nil
    end
    return obj_line_core(t, qid)
end
function obj_line_core(t, qid)
    -- whole objective lines the server sends ("Seek out the Great Bear Spirit and learn…"): exact EN -> BE table
    -- (data/objectives_fix.tsv by hand; later the translated harvest)
    local whole = W.on("quests") and plain(t) and (WoWBY_Objectives or {})[plain(t)]
    if whole then return W.substitute(whole, qid) end
    local be = W.obj_be(t)
    if be then return be end
    if qid and W.on("quests") then
        local e = W.entry_for(qid)
        local idx = e and e.o and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(qid)
        local _, en_o = nil, nil
        if idx and orig.GetQuestLogQuestText then _, en_o = orig.GetQuestLogQuestText(idx) end
        if type(en_o) == "string" and norm_line(en_o) == norm_line(t) then return W.substitute(e.o, qid, en_o) end
    end
    local sk, n = t:match("^Raise your (.+) skill to (%d+)%.?$")            -- profession quests
    if sk then
        local title = sk:gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end)
        local nm = W.ui_be and (W.ui_be(title) or W.ui_be(sk))
        if nm then return "Павысьце навык «" .. nm .. "» да " .. n end
    end
end
local obj_en = setmetatable({}, { __mode = "k" })
local function tr_obj_fs(fs, qid)
    local t = fs and fs.GetText and plain(fs:GetText())
    if not t or t == "" then return end
    if W.on("quests") then
        local be = W.obj_line_be(t, qid)
        if be and be ~= t then obj_en[fs] = t; W.set_font(fs); W.swap(fs, be) end
    elseif obj_en[fs] and obj_en[fs] ~= t then
        W.swap(fs, obj_en[fs])
    end
end

-- ---------- quest frame decorations: title in log view, NPC name, section headers, buttons ----------
local function set_header(fs, be, en)
    if fs and fs.SetText then
        W.swap(fs, W.is_be() and be or en)
        if W.is_be() then W.set_font(fs) end
    end
end
local REWARD_MAP = {
    ["You will receive:"]                                = "Вы атрымаеце:",
    ["You will also receive:"]                           = "Вы атрымаеце таксама:",
    ["You will be able to choose one of these rewards:"] = "Вы зможаце выбраць адну з гэтых узнагарод:",
    ["Choose one of these rewards:"]                     = "Выберыце адну з гэтых узнагарод:",
    ["Experience:"]                                      = "Досвед:",
}
if W.ru_alias then W.ru_alias(REWARD_MAP, "ui") end         -- ruRU client: the Russian labels (R665)
local function tr_reward_fs(fs)
    local cur = fs and fs.GetText and plain(fs:GetText())
    if not cur or cur == "" then return end
    if W.is_be() then
        local be = REWARD_MAP[cur] or REWARD_MAP[W.strtrim(cur)]
        if be then fs.wowby_en = fs.wowby_en or cur; W.set_font(fs); W.swap(fs, be) end
    elseif fs.wowby_en then
        W.swap(fs, fs.wowby_en)
    end
end
local function npc_title_fs(fs)
    local be = fs and W.on("names") and W.name_be_unit(plain(fs:GetText()), "npc")
    if be then W.set_font(fs); W.swap(fs, be) end
end
function W.npc_title(frame)       -- QuestFrame / GossipFrame portrait title = NPC name
    if frame and frame.GetTitleText then npc_title_fs(frame:GetTitleText()) end
end
-- R295 (2026-10-09): the title is re-set by Blizzard on every update (SetGossipTitle / MerchantFrame:SetTitle), after
-- our GOSSIP_SHOW timer had run → post-hook the title FontString itself (feminine name for a female NPC)
function W.hook_npc_titles()
    for _, n in ipairs({ "GossipFrame", "MerchantFrame", "QuestFrame" }) do
        local f = _G[n]
        local fs = f and f.GetTitleText and f:GetTitleText()
        if fs then hooksecurefunc(fs, "SetText", W.timed("npc title", function(self) pcall(npc_title_fs, self) end)) end
    end
end
local reward_hooked, reward_busy = setmetatable({}, { __mode = "k" }), false   -- R911: reward-name FontString hooks
local function quest_info_post()
    local log = QuestInfoFrame and QuestInfoFrame.questLog
    local qid = log and C_QuestLog.GetSelectedQuest() or (GetQuestID and GetQuestID())
    if log then W.swap_title(_G.QuestInfoTitleHeader, qid) end       -- dialog title comes via GetTitleText
    set_header(_G.QuestInfoObjectivesHeader, "Мэты задання", QUEST_OBJECTIVES or "Quest Objectives")
    set_header(_G.QuestInfoDescriptionHeader, "Апісанне", QUEST_DESCRIPTION or "Description")
    local rf = _G.QuestInfoRewardsFrame
    if rf then
        set_header(rf.Header, "Узнагароды", REWARDS or "Rewards")
        tr_reward_fs(rf.ItemChooseText); tr_reward_fs(rf.ItemReceiveText)
        tr_reward_fs(rf.XPFrame and rf.XPFrame.ReceiveText)      -- static XML label "Experience:"
    end
    if W.is_be() then
        for _, n in ipairs({ "QuestInfoTitleHeader", "QuestInfoDescriptionText", "QuestInfoObjectivesText",
                             "QuestInfoRewardText", "QuestProgressText", "QuestProgressTitleText", "GreetingText" }) do
            W.set_font(_G[n])
        end
    end
    W.npc_title(_G.QuestFrame)
    if W.on("spells") then                       -- item names on the buttons (by EN name, WoWBY_ItemsEN)
        local function tr_btn(btn)
            local fs = btn and (btn.Name or (btn.GetName and btn:GetName() and _G[btn:GetName() .. "Name"]))
            if not fs then return end
            -- R911 (QA screenshot 2026-11-11: «Mining for Dummies» etc. stayed English on the reward buttons): Blizzard
            -- sets the name inside Item:ContinueOnItemLoad, i.e. LATER for an item not cached yet — after this pass. So
            -- each reward / progress name FontString also gets a SetText post-hook (once) that swaps the late name.
            if not reward_hooked[fs] and fs.SetText then
                reward_hooked[fs] = true
                hooksecurefunc(fs, "SetText", function(self)
                    if reward_busy or not (W.is_be() and W.on("spells")) then return end
                    local s = plain(self:GetText()); local b = s and W.IE[s]
                    if b then reward_busy = true; pcall(W.set_font, self); pcall(W.swap, self, b); reward_busy = false end
                end)
            end
            local t = fs.GetText and plain(fs:GetText())
            local be = t and W.IE[t]
            if be then W.set_font(fs); W.swap(fs, be) end
        end
        for i = 1, 8 do tr_btn(_G["QuestProgressItem" .. i]) end
        local rf = QuestInfoFrame and QuestInfoFrame.rewardsFrame
        for _, b in ipairs(rf and rf.RewardButtons or {}) do tr_btn(b) end
    end
    local of = _G.QuestInfoObjectivesFrame
    for _, fs in ipairs(of and of.Objectives or {}) do if fs:IsShown() then tr_obj_fs(fs) end end
end
if _G.QuestInfo_Display then hooksecurefunc("QuestInfo_Display", function(...) pcall(quest_info_post, ...) end) end
-- progress panel (R208): Blizzard fills the required-item buttons and the "Required items:" header (TURN_IN_ITEMS) in
-- QuestFrameProgressItems_Update, after the panel's OnShow hook ran → «Naga Spinefin» and the header stayed English
if _G.QuestFrameProgressItems_Update then
    hooksecurefunc("QuestFrameProgressItems_Update", function()
        if not W.is_be() then return end
        local h = _G.QuestProgressRequiredItemsText
        local ht = h and plain(h:GetText())
        local hb = ht and W.ui_be(ht)
        if hb and hb ~= ht then W.set_font(h); W.swap(h, hb) end
        if not W.on("spells") then return end
        for i = 1, 8 do
            local btn = _G["QuestProgressItem" .. i]
            local fs = btn and (btn.Name or _G["QuestProgressItem" .. i .. "Name"])
            local t = fs and fs.GetText and plain(fs:GetText())
            local be = t and W.IE[t]
            if be then W.set_font(fs); W.swap(fs, be) end
        end
    end)
end
-- spell rewards ("You will learn the following:" headers + Bear Form / Growl buttons): pooled frames filled in
-- QuestInfo_ShowRewards (called through the template's element table, so hooked via QuestInfo_Display, which ends it)
local function tr_spell_rewards_in(rf)
    if not rf or not W.is_be() then return end
    if rf.spellHeaderPool and W.on("ui") then
        for h in rf.spellHeaderPool:EnumerateActive() do
            local t = plain(h:GetText())
            local be = t and W.ui_be(t)
            if be and be ~= t then W.set_font(h); W.swap(h, be) end
        end
    end
    if rf.spellRewardPool and W.on("spells") then
        for f in rf.spellRewardPool:EnumerateActive() do
            local fs = f.Name
            local t = fs and plain(fs:GetText())
            local sid = W.sid_ok(f.rewardSpellID)
            -- R644: by the spell's own EN name (C_Spell), not the label — another pass may already have swapped
            -- "Maul" by the ITEM name («Кувалда», the weapon) before this one runs
            local en = sid and C_Spell and C_Spell.GetSpellName and plain(C_Spell.GetSpellName(sid))
            local be = (sid and W.SN[sid]) or (en and W.spell_name_be(en)) or (t and W.spell_name_be(t))
            if be and be ~= t then W.set_font(fs); W.swap(fs, be) end
        end
    end
end
-- R643: the quest LOG details (world map side panel) fill MapQuestInfoRewardsFrame, not QuestInfoRewardsFrame
local function tr_spell_rewards()
    tr_spell_rewards_in(_G.QuestInfoRewardsFrame)
    tr_spell_rewards_in(_G.MapQuestInfoRewardsFrame)
end
if _G.QuestInfo_Display then hooksecurefunc("QuestInfo_Display", function() pcall(tr_spell_rewards) end) end
if _G.QuestFrameProgressPanel_OnShow then hooksecurefunc("QuestFrameProgressPanel_OnShow", function(...) pcall(quest_info_post, ...) end) end

local BTN = {
    QuestFrameAcceptButton        = { be = "Прыняць",    en = "Accept" },
    QuestFrameDeclineButton       = { be = "Адхіліць",   en = "Decline" },
    QuestFrameCompleteButton      = { be = "Працягнуць", en = "Continue" },
    QuestFrameCompleteQuestButton = { be = "Завяршыць",  en = "Complete Quest" },
    QuestFrameGoodbyeButton       = { be = "Бывай",      en = "Goodbye" },
    QuestFrameGreetingGoodbyeButton = { be = "Бывай",    en = "Goodbye" },
}
function W.apply_buttons()
    for name, t in pairs(BTN) do
        local b = _G[name]
        if b and b.SetText then W.swap(b, W.is_be() and t.be or t.en) end
    end
end
if _G.QuestFrame_OnEvent then hooksecurefunc("QuestFrame_OnEvent", function() pcall(W.apply_buttons); pcall(W.npc_title, _G.QuestFrame) end) end

-- ---------- quest log list (QuestMapFrame side panel) ----------
-- Objective lines (R192): Blizzard measures each line (GetStringHeight) right after its SetText and stacks the rows
-- with that height — swapping the longer BE text afterwards made it run into the next zone header. A SetText post-hook
-- on each pooled line puts the BE text in before the measure (as the tracker's trk_hook). Pool frames are hooked when
-- first seen; that first pass re-runs the update once so the new rows are measured with the hook in place.
local log_obj_hooked, log_obj_busy = {}, false
local function log_obj_hook(ob)
    local fs = ob and ob.Text
    if not fs or log_obj_hooked[fs] then return false end
    log_obj_hooked[fs] = true
    hooksecurefunc(fs, "SetText", function(self)
        if log_obj_busy or not W.is_be() then return end
        log_obj_busy = true
        pcall(tr_obj_fs, self, ob.questID)
        log_obj_busy = false
    end)
    return true
end
local log_rerun = false
-- R811: Forever's row tag "(Dungeon)" (QuestUtilsOverrides.GetQuestTagText: Elite / Dungeon / PvP / Raid in brackets)
function W.quest_tag_be(t)
    local inner = t and t:match("^%((.+)%)$")
    local be = inner and W.ui_be(inner)
    return be and be ~= inner and ("(" .. be .. ")") or nil
end
local function log_list_post()
    if not (W.is_be() and QuestScrollFrame and QuestScrollFrame.titleFramePool) then return end
    local grew = false
    -- objective lines first (R1042, 2026-12-08 overlap in the map's quest list): a line our SetText hook did not hold
    -- yet was measured by Blizzard in English; the swap below makes it taller (a completion text is a whole
    -- paragraph) → that line and its quest row grow by the difference, like the title swap below.
    local obj_grow = {}
    local new_hooks = false
    if QuestScrollFrame.objectiveFramePool then
        for ob in QuestScrollFrame.objectiveFramePool:EnumerateActive() do
            if log_obj_hook(ob) then new_hooks = true end
            local before = ob.Text and ob.Text:GetStringHeight() or 0
            tr_obj_fs(ob.Text, ob.questID)
            local after = ob.Text and ob.Text:GetStringHeight() or 0
            if ob.questID and after - before > 1 then
                ob:SetHeight(after)
                obj_grow[ob.questID] = (obj_grow[ob.questID] or 0) + (after - before)
            end
        end
    end
    for button in QuestScrollFrame.titleFramePool:EnumerateActive() do
        local g = button.questID and obj_grow[button.questID]
        if g then button:SetHeight(button:GetHeight() + g); grew = true end
        local tag = button.TagText and button.TagText:IsShown() and W.quest_tag_be(plain(button.TagText:GetText()))
        if tag then W.swap(button.TagText, tag) end
        if button.questID and button.Text and W.be_title(button.questID) then
            local before = button.Text:GetStringHeight() or 0
            W.swap_title(button.Text, button.questID)
            local delta = (button.Text:GetStringHeight() or 0) - before
            if delta > 1 then button:SetHeight(button:GetHeight() + delta); grew = true end
        end
    end
    -- zone headers ("Darnassus"): button:SetText(info.title) bypasses the FontString hooks, so the 1 s ticker swapped
    -- them later → EN/BE blink (R76). Swap here, in the same update.
    if QuestScrollFrame.headerFramePool and W.on("zones") then
        for hb in QuestScrollFrame.headerFramePool:EnumerateActive() do
            local t = hb.GetText and plain(hb:GetText())
            local be = t and t ~= "" and (W.Z[t] or W.ui_be(t))
            if be and be ~= t then W.swap(hb, be) end
        end
    end
    if grew and not InCombatLockdown() and QuestScrollFrame.Contents and QuestScrollFrame.Contents.Layout then
        QuestScrollFrame.Contents:Layout()
    end
    -- R978 (taint.log 2026-11-13): the re-measure pass that CALLED QuestLogQuests_Update() from our timer ran Blizzard's
    -- whole quest-log rebuild tainted → its POI buttons (questID, style, …) were written by WoWBY → in combat their
    -- SetPassThroughButtons was blocked ("Interface action failed", ADDON_ACTION_BLOCKED, tracker gaps). Never call it:
    -- rows hooked just now get their Belarusian on Blizzard's next own update.
    local _ = new_hooks or log_rerun
end
if _G.QuestLogQuests_Update then hooksecurefunc("QuestLogQuests_Update", function(...) pcall(log_list_post, ...) end) end

-- ---------- objective tracker: quest block headers ----------
-- Hook the live MODULE frames (not the block mixins: ObjectiveTrackerQuestPOIBlockMixin copied SetHeader
-- at Blizzard load time, before we could hook it). LayoutContents runs after every block update;
-- swap_title is idempotent (no EN title left in the text -> no-op).
-- Longer Belarusian lines overlapped the next quest: the tracker measures each line right after SetText, and we
-- swapped only after LayoutContents. So each tracker line / header FontString also gets a SetText post-hook (like
-- the panels): the BE text is in place when Blizzard measures it. The hook remembers the quest id of its block.
local trk_fs = setmetatable({}, { __mode = "k" })       -- FontString -> { qid = , header = bool }
local trk_busy = false
local function trk_set(fs)
    if trk_busy then return end
    local info = trk_fs[fs]
    if not info then return end
    trk_busy = true
    if info.header then pcall(W.swap_title, fs, info.qid) else pcall(tr_obj_fs, fs, info.qid) end
    trk_busy = false
end
W.trk_set_t = W.timed("tracker line", trk_set)       -- R1015 profiler
local function trk_hook(fs, qid, header)
    if not fs then return end
    local info = trk_fs[fs]
    if not info then
        info = {}
        trk_fs[fs] = info
        pcall(hooksecurefunc, fs, "SetText", W.trk_set_t)
    end
    info.qid, info.header = qid, header                   -- pooled lines move between quests: keep current
end
-- R832 (owner 2026-11-08, screenshot: tracker «0/8 Рыла баявога дзіка» while the unit tooltip said 6/8): a looted item
-- did not always redraw the tracker. Every 2 s out of combat each visible tracker objective line is compared with the
-- live leaderboard text (the same getter Blizzard's tracker uses) and re-set when it is behind; our SetText hook then
-- translates it. Display-only: only the FontString's text, never a Blizzard tracker update (taint, R156).
local function trk_refresh()
    if InCombatLockdown() or not (W.is_be() and W.on("quests")) or not GetQuestLogLeaderBoard then return end
    for fs, info in pairs(trk_fs) do
        if not info.header and info.qid and type(info.key) == "number" and fs:IsVisible() then
            local idx = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(info.qid)
            local live = idx and plain((GetQuestLogLeaderBoard(info.key, idx)))
            local cur = plain(fs:GetText())
            -- up to date = the line shows the live English, or our translation of it
            if live and live ~= "" and cur and cur ~= live and obj_en[fs] ~= live then pcall(fs.SetText, fs, live) end
        end
    end
end
C_Timer.NewTicker(2, function() pcall(trk_refresh) end)
local function tracker_post(module)
    if not (W.is_be() and module and module.usedBlocks) then return end
    for _, blocks in pairs(module.usedBlocks) do
        for id, block in pairs(blocks) do
            local qid = type(id) == "number" and id or nil
            if qid and block.HeaderText then trk_hook(block.HeaderText, qid, true); W.swap_title(block.HeaderText, id) end
            for key, line in pairs(block.usedLines or {}) do
                trk_hook(line.Text, qid, false)
                if trk_fs[line.Text] then trk_fs[line.Text].key = key end
                tr_obj_fs(line.Text, qid)
            end
        end
    end
end
-- R889: re-text the tracker after a language switch WITHOUT running Blizzard's tracker update from addon code (that ran
-- the whole update tainted → ShouldShowMawBuffs errored → the quest module was never laid out: finished quests stayed
-- «8/8» without the turn-in line, owner 2026-11-11)
function W.tracker_retext()
    for _, m in ipairs({ _G.QuestObjectiveTracker, _G.CampaignQuestObjectiveTracker }) do pcall(tracker_post, m) end
    if W.tr_tracker_headers then pcall(W.tr_tracker_headers) end
end
for _, m in ipairs({ _G.QuestObjectiveTracker, _G.CampaignQuestObjectiveTracker }) do
    -- pcall (R741, owner screenshot 2026-10-23: an abandoned quest stayed in the tracker until the language switch):
    -- an error here propagates into Blizzard's module Update, which then skips EndLayout — where unused blocks are freed
    if m and m.LayoutContents then hooksecurefunc(m, "LayoutContents", W.timed("tracker layout", function(mod) pcall(tracker_post, mod) end)) end
end

-- ---------- quest log details pane: buttons + "Rewards" header (exact-label swap) ----------
local DETAILS_TR = { Back = "Назад", Abandon = "Адмовіцца", Share = "Падзяліцца", Track = "Адсочваць",
                     Untrack = "Не адсочваць", Rewards = "Узнагароды", ["Show Map"] = "Паказаць карту" }
if W.ru_alias then W.ru_alias(DETAILS_TR, "ui") end
local details_en = setmetatable({}, { __mode = "k" })
local function retext_detail_fs(r)
    local t = plain(r:GetText())
    if W.is_be() then
        local be = t and DETAILS_TR[t]
        if be then details_en[r] = t; W.set_font(r); W.swap(r, be) end
    elseif details_en[r] and t == DETAILS_TR[details_en[r]] then
        W.swap(r, details_en[r])
    end
end
function W.details_post()
    local df = QuestMapFrame and QuestMapFrame.DetailsFrame
    if df and df:IsShown() then W.each_fs(df, 8, retext_detail_fs) end
end
if _G.QuestMapFrame_UpdateQuestDetailsButtons then hooksecurefunc("QuestMapFrame_UpdateQuestDetailsButtons", function(...) pcall(W.details_post, ...) end) end
if _G.QuestInfo_Display then hooksecurefunc("QuestInfo_Display", function(...) pcall(W.details_post, ...) end) end

-- quest greeting panel (R936, QA 2026-11-11: Gar'Thok — an NPC with several quests shows a greeting + "Current Quests" /
-- "Available Quests" lists — all stayed English in Blizzard's QuestFrame; DialogueUI users never saw it). OnShow fills it
-- from GetGreetingText / GetActiveTitle / GetAvailableTitle → post-hook (HookScript, display only): greeting via
-- WoWBY_Gossip, the two headers via the UI words, each title button's EN title swapped for the BE one, height refit.
local function tr_greeting()
    if not (W.is_be() and W.on("quests")) then return end
    local gt = _G.GreetingText
    local t = gt and plain(gt:GetText())
    local be = t and t ~= "" and W.gossip_be(t)
    if be and be ~= t then W.set_font(gt); W.swap(gt, be) end
    for _, n in ipairs({ "CurrentQuestsText", "AvailableQuestsText" }) do
        local fs = _G[n]
        local h = fs and plain(fs:GetText())
        local hb = h and W.ui_be(h)
        if hb and hb ~= h then W.set_font(fs); W.swap(fs, hb) end
    end
    local panel = _G.QuestFrameGreetingPanel
    local pool = panel and panel.titleButtonPool
    if not (pool and pool.EnumerateActive) then return end
    local nact = GetNumActiveQuests and GetNumActiveQuests() or 0
    for btn in pool:EnumerateActive() do
        local id = btn.GetID and btn:GetID()
        local en, qid
        if btn.isActive == 1 then
            en = GetActiveTitle and GetActiveTitle(id)
            qid = GetActiveQuestID and GetActiveQuestID(id)
        elseif id and GetAvailableTitle then
            -- available buttons already carry the index within the AVAILABLE list (SetID(i - numActiveQuests))
            en = GetAvailableTitle(id)
            qid = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(id))
        end
        en = plain(en)
        local fs = btn.GetFontString and btn:GetFontString()
        local cur = fs and plain(fs:GetText())
        local tb = en and ((W.sid_ok(qid) and W.be_title(qid)) or (W.qtitle_be and W.qtitle_be(en)))
        if cur and tb and tb ~= en then
            local s, e = cur:find(en, 1, true)
            if s then
                W.set_font(fs)
                W.swap(fs, cur:sub(1, s - 1) .. tb .. cur:sub(e + 1))
                if btn.Icon and btn.GetTextHeight then
                    btn:SetHeight(math.max(btn:GetTextHeight() + 2, btn.Icon:GetHeight()))
                end
            end
        end
    end
end
if _G.QuestFrameGreetingPanel then
    QuestFrameGreetingPanel:HookScript("OnShow", function() pcall(tr_greeting) end)
end
-- (R981 had hooked QuestFrameGreetingPanel_OnShow a second time — removed in R1017: the R950 hook below does it)
-- R950 (owner screenshot: after accepting one quest the list went English): QUEST_LOG_UPDATE redraws the open greeting by
-- calling QuestFrameGreetingPanel_OnShow directly, not through OnShow → post-hook the function too
if _G.QuestFrameGreetingPanel_OnShow then
    hooksecurefunc("QuestFrameGreetingPanel_OnShow", function() pcall(tr_greeting) end)
end

-- Questie map / minimap icon tooltips (owner 2026-11-26 screenshots: "(Hold Shift)", "(Available)", quest titles, NPC
-- names, objective sentences, "+100 Undercity" English). Questie renders them into GameTooltip in
-- MapIconTooltip.ShowOnTooltip (a plain addon table → wrapped; nothing is written on GameTooltip itself, R156 rule);
-- holding Shift rebuilds the lines (Questie's own MODIFIER_STATE_CHANGED) → our own event frame re-runs the pass.
local QM_WORDS = { ["Hold Shift"] = "Утрымлівайце Shift", Available = "Даступна", Dungeon = "Падзямелле", Raid = "Рэйд",
                   Active = "Выконваецца", Complete = "Выканана", Repeatable = "Паўтаральнае", Daily = "Штодзённае",
                   Weekly = "Штотыднёвае", Instance = "Падзямелле", ["Next in chain"] = "Наступнае ў ланцужку",
                   ["Breadcrumb Quests"] = "Заданні-падказкі", ["Shift-click to hide"] = "Shift+клік — схаваць" }
local function qm_word(w)
    return QM_WORDS[w] or (W.ui_be and W.ui_be(w)) or nil
end
local function qm_right(t)
    -- "(Hold Shift)", "(1,350xp) (Available)", "(Dungeon)": every "(…)" piece on its own
    return (t:gsub("%((.-)%)", function(w)
        local n = w:match("^([%d,%.]+)%s*xp$")
        if n then return "(" .. n .. " досв.)" end
        local be = qm_word(w)
        return be and be ~= w and ("(" .. be .. ")") or nil
    end))
end
-- split a line into indent + icon (|T…|t texture or |A…|a atlas), colour code, core
local function qm_split(t)
    -- leading spaces, icons and colour codes in ANY order («|cFF8080FF|T…|t +100 Undercity|r»), trailing |r
    local pre, core = "", t
    while true do
        local p, rest = core:match("^(%s+)(.*)$")
        if not p then p, rest = core:match("^(|[TA][^|]*|[ta])(.*)$") end
        if not p then p, rest = core:match("^(|c%x%x%x%x%x%x%x%x)(.*)$") end
        if not p then break end
        pre, core = pre .. p, rest
    end
    local post = ""
    while true do                                   -- trailing |r and icons («Whispering Horror |T…|t», an elite mark)
        local rest, p = core:match("^(.-)(%s*|r%s*)$")
        if not rest then rest, p = core:match("^(.-)(%s*|[TA][^|]*|[ta]%s*)$") end
        if not rest or rest == "" then break end
        core, post = rest, p .. post
    end
    return pre, "", core, post
end
-- Belarusian quest title → id, built once (a title the general tooltip pass already translated; Questie's tooltip
-- does not always carry questOrder)
local qm_be_rev
local function qm_be_id(be)
    if not qm_be_rev then
        qm_be_rev = {}
        local function add(id) local b = W.be_title(id); if b and not qm_be_rev[b] then qm_be_rev[b] = id end end
        for id in pairs(W.QT or {}) do pcall(add, tonumber(id)) end
        for _, id in pairs(WoWBY_QTitleFV or {}) do pcall(add, id) end
    end
    return qm_be_rev[be]
end
-- cur = { id = quest id of the title above, o_done = its objective sentence already used }; titles = {EN/BE title → id}
-- (Questie's tooltip.questOrder lists the quests shown; a title WoWBY's general pass already made Belarusian still
-- tells which quest the lines below belong to — 2026-11-26: "Bring the Crest of Lordaeron…" stayed English)
local function qm_left(t, cur, titles)
    local pre, c1, core, c2 = qm_split(t)
    local lvl, title = core:match("^(%[[^%]]+%]%s*)(.+)$")
    local key = title or core
    local qid = (titles and titles[key]) or (W.ours(key) and qm_be_id(key)) or (not W.ours(key) and W.qtitle_id(key))
    if qid then
        local be = W.be_title(qid)
        return be and be ~= key and (pre .. c1 .. (lvl or "") .. be .. c2) or nil, { id = qid }
    end
    if W.ours(core) then return nil, cur end
    local label, colon, val = core:match("^(.-)(:%s*)(.*)$")            -- "Instance: Shadowfang Keep", "Next in chain: "
    if label and QM_WORDS[label] then
        local v = val ~= "" and ((W.zone_be and W.zone_be(val)) or (W.name_be and W.name_be(val, true))) or val
        return pre .. c1 .. QM_WORDS[label] .. colon .. (v or val) .. c2, cur
    end
    if core:find("^[%+%-]%d") then                                       -- "+100 Undercity", "+100 Ironforge / +100 Gnomeregan Exiles"
        local parts, ok = {}, false
        for piece in (core .. " / "):gmatch("(.-) / ") do
            local rep, fac = piece:match("^([%+%-]%d+ )(.+)$")
            local b = fac and W.ui_be(fac)
            if b and b ~= fac then parts[#parts + 1] = rep .. b; ok = true else parts[#parts + 1] = piece end
        end
        return ok and (pre .. c1 .. table.concat(parts, " / ") .. c2) or nil, cur
    end
    -- (true = no harvest: Questie lines are wrapped objective fragments / reputation rows, not names — 2026-11-27
    -- paste had 160 of them)
    local nm = W.name_be and W.name_be(core, true)                        -- quest giver / mob name
    if nm and nm ~= core then return pre .. c1 .. nm .. c2, cur end
    if cur then                                                           -- a line under a quest: objective / text
        -- Questie wraps a long objective over several lines: the first got the whole Belarusian sentence, the
        -- English continuation («within the Undercity.», lowercase start) is emptied
        local b = W.obj_line_be(core, cur.id)
        -- the wrapped tail may start with a name too («Thistlenettle in Stormwind.»): after the sentence is placed,
        -- an English line that is no progress line («0/4 …») and no objective of its own is the continuation
        if not b and cur.o_done == true and not core:find("%d+%s*/%s*%d+") then return " ", cur end
        -- the quest's objective sentence: only the FIRST long line (3 lines had all become the same sentence)
        if not b and not cur.o_done and #core > 20 and not core:find(":%s*$") then
            local e = W.entry_for(cur.id)
            b = e and e.o and W.substitute(e.o, cur.id)
            if b then cur.o_done = true end
        end
        if b and b ~= "" then
            if #core > 20 then cur.o_done = true end                    -- either path: the wrapped tail follows
            return pre .. c1 .. b .. c2, cur
        end
    end
    local w = qm_word(core)
    if w and w ~= core then return pre .. c1 .. w .. c2, cur end
    return nil, cur
end
local function qm_titles(tt)
    local m = {}
    for qid in pairs(type(tt.questOrder) == "table" and tt.questOrder or {}) do
        if type(qid) == "number" then
            local en = (C_QuestLog.GetTitleForQuestID and plain(C_QuestLog.GetTitleForQuestID(qid))) or W.QT[qid] or W.QT[tostring(qid)]
            if en then m[en] = qid end
            local be = W.be_title(qid)
            if be then m[be] = qid end
        end
    end
    return m
end
local function qm_pass(tt)
    if not (tt and tt.ShownAsMapIcon and tt:IsShown() and W.is_be() and W.on("quests")) then return end
    local name = tt:GetName()
    local cur, changed, titles = nil, false, qm_titles(tt)
    for i = 1, tt:NumLines() do
        local L, R = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
        local t = L and plain(L:GetText())
        if t and t ~= "" then
            local be, q = qm_left(t, cur, titles)
            cur = q
            if be and be ~= t then L:SetText(be); changed = true end
        end
        local r = R and R:IsShown() and plain(R:GetText())
        if r and r ~= "" then
            local be = qm_right(r)
            if be ~= r then R:SetText(be); changed = true end
        end
    end
    if changed then tt:Show() end
end
W._qm_left, W._qm_right = qm_left, qm_right            -- addon_probe
function W.hook_questie_map()
    local ok, MT = pcall(QuestieLoader.ImportModule, QuestieLoader, "MapIconTooltip")
    if not (ok and type(MT) == "table" and MT.ShowOnTooltip) or W.questie_map_hooked then return end
    W.questie_map_hooked = true
    local orig = MT.ShowOnTooltip
    MT.ShowOnTooltip = function(icon, tt, ...)
        local r = orig(icon, tt, ...)
        pcall(qm_pass, tt or GameTooltip)
        return r
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("MODIFIER_STATE_CHANGED")
    f:SetScript("OnEvent", function()
        C_Timer.After(0, function() pcall(qm_pass, GameTooltip) end)    -- after Questie's own rebuild
    end)
end

-- Questie tracker (owner 2026-11-26: "Questie Tracker: 10/40 / Elwynn Forest / [5+] Book Return" English). Questie
-- (a plain addon, nothing secure) builds every line through LineBuilder.AddHeader / AddTitle / AddObjective: the
-- wrappers translate options.text BEFORE Questie draws and measures the line (widths fit the Belarusian). Colour codes
-- around the text are kept. The header "Questie Tracker: n/m" gets a SetText post-hook on its label.
local function strip_colour(s)
    local pre, core, post = s:match("^(|c%x%x%x%x%x%x%x%x)(.-)(|r)$")
    if pre then return pre, core, post end
    -- Questie 12.18 objectives: QuestieLib:GetRGBForObjective(..) .. Description = colour code with no closing |r
    pre, core = s:match("^(|c%x%x%x%x%x%x%x%x)(.*)$")
    if pre then return pre, core, "" end
    return "", s, ""
end
function W.hook_questie()
    if W.questie_hooked or not (_G.QuestieLoader and QuestieLoader.ImportModule) then return end
    local ok, LB = pcall(QuestieLoader.ImportModule, QuestieLoader, "LineBuilder")
    if not (ok and type(LB) == "table" and LB.AddTitle and LB.AddObjective and LB.AddHeader) then return end
    W.questie_hooked = true
    local function on() return W.is_be() and W.on("quests") end
    local orig_h, orig_t, orig_o = LB.AddHeader, LB.AddTitle, LB.AddObjective
    LB.AddHeader = function(o, ...)
        if on() and type(o) == "table" and type(o.text) == "string" then
            local be = W.on("zones") and W.zone_be and W.zone_be(o.text)
            if be and be ~= o.text then o.text = be end
        end
        return orig_h(o, ...)
    end
    LB.AddTitle = function(o, ...)
        local q = type(o) == "table" and o.target
        if on() and type(o.text) == "string" and type(q) == "table" and q.Id and type(q.name) == "string" and q.name ~= "" then
            local be = W.be_title(q.Id)
            local s, e = o.text:find(q.name, 1, true)
            if be and s then o.text = o.text:sub(1, s - 1) .. be .. o.text:sub(e + 1) end
        end
        return orig_t(o, ...)
    end
    LB.AddObjective = function(o, ...)
        local q = type(o) == "table" and o.target
        if on() and type(o.text) == "string" and o.text ~= "" then
            local pre, core, post = strip_colour(o.text)
            local be = W.obj_line_be(core, type(q) == "table" and q.Id or nil)
            if be and be ~= core then o.text = pre .. be .. post end
        end
        return orig_o(o, ...)
    end
    -- header label: "Questie Tracker: 10/40" / "Questie Tracker +"
    -- (Questie 12.18 creates the header frame later, in TrackerHeaderFrame.Initialize → hook the label once it exists;
    -- Update sets the text and measures the width right after, so the SetText hook keeps the width right.)
    local okh, TH = pcall(QuestieLoader.ImportModule, QuestieLoader, "TrackerHeaderFrame")
    local hooked_lbl
    local function hook_label()
        local hf = okh and type(TH) == "table" and TH.headerFrame
        local lbl = hf and hf.trackedQuests and hf.trackedQuests.label
        if not (lbl and lbl.SetText) or hooked_lbl == lbl then return end
        hooked_lbl = lbl
        local busy
        hooksecurefunc(lbl, "SetText", function(self, t)
            t = plain(t)
            if busy or not (t and on()) then return end
            local rest = t:match("^Questie Tracker(.*)$")
            if rest then busy = true; W.swap(self, "Трэкер Questie" .. rest); busy = false end
        end)
    end
    hook_label()
    if okh and type(TH) == "table" and type(TH.Initialize) == "function" then
        hooksecurefunc(TH, "Initialize", hook_label)
    end
    W.hook_questie_map()
    -- redraw once so the tracker built before this hook gets Belarusian too
    local okq, QT = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieTracker")
    if okq and type(QT) == "table" and QT.Update then C_Timer.After(1, function() pcall(QT.Update, QT) end) end
end

-- EllesmereUI's own quest tracker (owner 2026-12-08: "Quests / Elwynn Forest / [10] Report to Gryan…" English).
-- EllesmereUIQuestTracker_Custom.lua (a plain addon, frame EUI_CustomQuestTracker) draws every row through a local
-- AcquireLine(kind, id, text…): row Button l {kind = "zone"|"quest"|"obj"|…, id = zone name / quest id, text = FS},
-- l.text:SetText(text) and RIGHT AFTER that l.text:GetStringHeight() sizes the row. So each row's FontString gets a
-- SetText post-hook that swaps in the Belarusian at once (the row is measured with it). Rows are pooled and only
-- grow: a 1 s ticker hooks new ones, clears their lastText cache and asks EQT.RefreshCustom() for a re-render.
-- Other FontStrings in the frame (header "Quests") go through ui_be.
local eui_hooked = setmetatable({}, { __mode = "k" })
local eui_busy = false
local function eui_row_be(l, t)
    local kind, id = l.kind, l.id
    if kind == "zone" then
        return W.on("zones") and (W.zone_be and W.zone_be(t) or W.Z[t]) or nil
    elseif kind == "quest" and type(id) == "number" and W.on("quests") then
        local be = W.be_title(id)
        local en = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
        if not (be and en and en ~= "") then return nil end
        local s, e = t:find(en, 1, true)
        if not s then return nil end
        local tail = t:sub(e + 1)
        local tag = tail:match("^ (%(.+%))$")
        local tag_be = tag and W.quest_tag_be(tag)
        return t:sub(1, s - 1) .. be .. (tag_be and (" " .. tag_be) or tail)
    elseif kind == "obj" and W.on("quests") then
        local dash, rest = t:match("^(%- )(.+)$")
        local be = W.obj_line_be(rest or t, type(id) == "number" and id or nil)
        return be and ((dash or "") .. be) or nil
    end
end
local function eui_fs_hook(fs, row)
    if eui_hooked[fs] then return false end
    eui_hooked[fs] = true
    hooksecurefunc(fs, "SetText", function(self, t)
        if eui_busy or not W.is_be() then return end
        t = plain(t)
        if not t or t == "" then return end
        local be
        local ok, r
        if row then ok, r = pcall(eui_row_be, row, t) else ok, r = pcall(W.ui_be, t) end
        be = ok and r or nil
        if be and be ~= t then eui_busy = true; pcall(W.swap, self, be); eui_busy = false end
    end)
    return true
end
local function eui_scan(f, depth, new)
    if depth > 5 or not f or (f.IsForbidden and f:IsForbidden()) then return new end
    local is_row = type(f.kind) == "string" and f.text and f.text.SetText
    if is_row then
        if eui_fs_hook(f.text, f) then f.lastText = nil; new = true end
    end
    if f.GetRegions then
        for _, r in ipairs({ f:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "FontString" and not (is_row and r == f.text) then
                if eui_fs_hook(r, nil) then
                    local cur = plain(r:GetText())
                    if cur and cur ~= "" then r:SetText(cur) end    -- through the hook now
                end
            end
        end
    end
    if f.GetChildren then
        for _, c in ipairs({ f:GetChildren() }) do new = eui_scan(c, depth + 1, new) end
    end
    return new
end
function W.hook_eui_tracker()
    if W.eui_tracker_ticker then return end
    W.eui_tracker_ticker = C_Timer.NewTicker(1, function()
        local f = _G.EUI_CustomQuestTracker
        if not (f and f:IsShown() and W.is_be()) or InCombatLockdown() then return end
        local ok, new = pcall(eui_scan, f, 0, false)
        if ok and new then
            local E = _G.EllesmereUI
            local ns = type(E) == "table" and E._ModuleNS and E._ModuleNS.EllesmereUIQuestTracker
            local eqt = ns and ns.EQT
            if eqt and type(eqt.RefreshCustom) == "function" then pcall(eqt.RefreshCustom) end
        end
    end)
end
