-- WoWBY/core/events.lua — event wiring.
-- Split from core.lua (tools/split_core.py); shared state lives in the addon namespace W.
local _, W = ...
-- ---------- events ----------
local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "GOSSIP_SHOW", "ADDON_LOADED",
                     "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_FOCUS_CHANGED", "QUEST_LOG_UPDATE",
                     "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING",
                     "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
    f:RegisterEvent(e)
end
pcall(f.RegisterUnitEvent, f, "UNIT_NAME_UPDATE", "target", "focus")
pcall(f.RegisterUnitEvent, f, "UNIT_TARGET", "target", "focus")
f:SetScript("OnEvent", function(_, event, arg1)
    if not WoWBY_DB then WoWBY_DB = { lang = "be" } end
    if event == "NAME_PLATE_UNIT_ADDED" then
        W.plate_added(arg1)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        W.plate_removed(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" or event == "UNIT_NAME_UPDATE"
        or event == "UNIT_TARGET" then
        if event == "PLAYER_TARGET_CHANGED" and WoWBY_DB.nameonly then W.style_all_plates() end
        W.target_name(); C_Timer.After(0.1, W.target_name)   -- ToT is refreshed by Blizzard after UNIT_TARGET too
        if event == "PLAYER_TARGET_CHANGED" then W.unit_static_labels() end
    elseif event == "QUEST_LOG_UPDATE" then
        W.scan_quest_log()
    elseif event == "ADDON_LOADED" and arg1 == "WoWBY" then
        W.patch_fonts()
        W.safe("patch_lsm")
        W.safe("patch_ellesmere")
    elseif event == "ADDON_LOADED" then
        W.safe("patch_lsm")                              -- LibSharedMedia may first arrive with a later addon
        W.safe("patch_ellesmere")                        -- any load order: EllesmereUI's own locale pass may run after ours
        W.hook_panels()                                  -- load-on-demand Blizzard panels (spellbook, …)
        W.safe("hook_tutorial_pointers")                 -- tutorial hint boxes (load-on-demand tutorial addons, R689)
        W.safe("hook_damage_meter")                      -- damage meter window titles (Blizzard_DamageMeter, R702)
        W.safe("hook_lfg_browse_tip")                    -- group finder listing tooltip (Blizzard_GroupFinder_VanillaStyle, R1044)
        W.safe("hook_flbis")                             -- ForeverLevelingBiS windows + dictionary (R1046)
        W.safe("hook_lfgf_window")                       -- LFG Forever window: game names in it (R1048)
        W.safe("hook_small_addons")                      -- Need / The Fishing Log / Lorekeeper language tables (R1050)
        W.hook_tooltips()
        if arg1 == "DialogueUI" then C_Timer.After(0, W.hook_dialogueui) end
        if arg1 == "Questie" then C_Timer.After(0, function() W.safe("hook_questie") end) end
        if arg1 == "ForeverDungeonJournal" then W.safe("hook_fdj") end
        if arg1 == "Blizzard_PlayerSpells" then W.hook_spellbook() end
        if arg1 == "Blizzard_TrainerUI" then W.hook_trainer() end
        if arg1 == "Blizzard_AuctionHouseUI" then W.safe("hook_auction") end
        if arg1 == "Blizzard_Subtitles" then W.safe("hook_subtitles") end
        if arg1 == "Blizzard_DeathRecap" then W.safe("hook_deathrecap") end
        if arg1 == "Blizzard_Calendar" then W.safe("hook_calendar") end
        W.safe("hook_books")                             -- ItemTextFrame may come with a load-on-demand panel addon
    elseif event == "PLAYER_LOGIN" then
        -- each step on its own: one failing step (Lua errors are hidden by default) must not skip the rest —
        -- the chat filter (hook_messages) came last and silently never registered (R5, 2026-09-29)
        -- R1040 bisect (debug, /wowby skip a-b): login steps a..b are not run (0 = hook_messages); WoWBY_DB.skip
        local sk = WoWBY_DB and WoWBY_DB.skip
        local function skipped(i) return sk and sk[1] and i >= sk[1] and i <= sk[2] end
        if sk then print("|cff7799ffWoWBY:|r skip test — login steps " .. sk[1] .. "–" .. sk[2] .. " OFF (/wowby skip off)") end
        if not skipped(0) then W.hook_messages() end
        for i, step in ipairs({ "apply_labels", "apply_standings", "patch_fonts", "create_minimap_button", "hook_panels",
                               "hook_tooltips", "hook_tracker", "hook_bags", "hook_dialogueui", "hook_spellbook",
                               "hook_trainer", "hook_toasts", "hook_castbar", "hook_mail", "hook_loot", "hook_mirror", "hook_merchant", "hook_skills", "hook_auction", "hook_zones", "hook_popups", "hook_shard", "hook_books", "hook_chat_header", "apply_chat_words", "unit_static_labels", "hook_calendar", "hook_bubbles", "hook_subtitles", "hook_buff_times", "hook_helptips", "hook_tutorial_pointers", "hook_damage_meter", "harvest_default", "nameonly_default", "prune_harvest", "hook_tabs", "hook_recipe_toast", "hook_loot_toast", "apply_search_boxes", "apply_chat_tabs", "hook_achievement_toast", "hook_cinematic", "hook_deathrecap", "hook_bag_search", "hook_recipe_tracker", "hook_npc_titles", "hook_egs", "hook_questie", "hook_eui_tracker", "hook_eui_minimap", "hook_lfg_browse_tip", "hook_flbis", "hook_lfgf_window", "hook_small_addons", "hook_fdj", "register_options", "register_emote_cmds", "ru_report" }) do
            if not skipped(i) then W.safe(step) end
        end
        WoWBY_DB.np_players, WoWBY_DB.np_shadow = nil, nil   -- options removed (R224): defaults = labels on, no shadow
        C_Timer.After(1, W.tr_tracker_headers)
        -- R1020 (owner /wowby prof, 54 min: averages tiny, but single calls of 18.9 ms (a tooltip line) and 9.5 ms (an item
        -- tooltip) = the lookup indexes built on FIRST use, mid-play): each index is built after login instead, one per
        -- second, never in combat (a step waits for the fight to end)
        local warm = {
            function() if W.desc_keys_by_start then W.desc_keys_by_start("Increases") end end,
            function() if W.qtitle_be then W.qtitle_be("\1warmup") end end,
            function() if W.gossip_be then W.gossip_be("\1warmup") end end,
            function() if W.book_be then W.book_be("\1warmup") end end,
            function() if W.tooltip_line_be then W.tooltip_line_be("Requires Level 10") end end,
            function() if W.ours then W.ours("Свет") end end,
        }
        local wi = 0
        local function warm_next()
            wi = wi + 1
            local fn = warm[wi]
            if not fn then return end
            if InCombatLockdown() then wi = wi - 1; C_Timer.After(2, warm_next); return end
            pcall(fn)
            C_Timer.After(1, warm_next)
        end
        C_Timer.After(5, warm_next)
        C_Timer.After(2, W.refresh_fonts); C_Timer.After(8, W.refresh_fonts)
        -- re-apply the name-only CVars every login: settings added after the option was switched on
        -- (nameplateMinScale) would otherwise never reach clients that had it on already
        if WoWBY_DB.nameonly and not InCombatLockdown() then W.set_nameonly(true) end
        W.start_np_ticker()
        -- no counts (owner 2026-10-07, R222: "destroys the magic a bit")
        DEFAULT_CHAT_FRAME:AddMessage("|cff8080ffWoWBY:|r /wowby — налады")
    elseif event == "GOSSIP_SHOW" then
        C_Timer.After(0, function() W.npc_title(_G.GossipFrame) end)
    else
        W.apply_buttons()
        C_Timer.After(0, W.tr_zone_text)
        pcall(W.quest_variant_event, event)              -- R510: harvest a live quest text our sources don't have
    end
end)
