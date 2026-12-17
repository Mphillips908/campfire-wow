-- Campfire: between-quests planning data collector for WoW Forever.
-- Records bags, bank (when open), gold, equipped gear, quest log,
-- professions, talents, XP and rested XP into SavedVariables.
-- The game writes SavedVariables to disk on logout
-- and /reload; your own tools read the file from there.
-- No automation, no combat calls, no network, no client modification.

CampfireDB = CampfireDB or {}
CampfireSettings = CampfireSettings or {}

local GetNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local GetItemInfo = (C_Container and C_Container.GetContainerItemInfo) or nil
local GetItemLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink

local function scanBag(bagID)
    local items = {}
    local slots = GetNumSlots and GetNumSlots(bagID) or 0
    for slot = 1, slots do
        local link, count, itemID
        if GetItemInfo then
            local info = GetItemInfo(bagID, slot)
            if info then
                link, count, itemID = info.hyperlink, info.stackCount, info.itemID
            end
        elseif GetItemLink then
            link = GetItemLink(bagID, slot)
            if link then
                itemID = tonumber(link:match("item:(%d+)"))
                local _, c = GetContainerItemInfo(bagID, slot)
                count = c
            end
        end
        if link then
            local name = link:match("%[(.-)%]")
            items[#items + 1] = {
                bag = bagID, slot = slot, itemID = itemID,
                name = name, count = count or 1, link = link,
            }
        end
    end
    return items
end

local function scanEquipped()
    local gear = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            gear[#gear + 1] = {
                slot = slot,
                itemID = tonumber(link:match("item:(%d+)")),
                name = link:match("%[(.-)%]"),
                link = link,
            }
        end
    end
    return gear
end

local PROFESSIONS = {
    Alchemy = true, Blacksmithing = true, Enchanting = true,
    Engineering = true, Herbalism = true, Leatherworking = true,
    Mining = true, Skinning = true, Tailoring = true,
    Cooking = true, Fishing = true, ["First Aid"] = true,
}

local function scanProfessions()
    local profs = {}
    -- Modern API first (Forever client), Classic skill lines as fallback.
    if GetProfessions and GetProfessionInfo then
        for _, idx in ipairs({ GetProfessions() }) do
            if idx then
                local name, _, rank, maxRank = GetProfessionInfo(idx)
                if name and PROFESSIONS[name] then
                    profs[#profs + 1] = { name = name, rank = rank, maxRank = maxRank }
                end
            end
        end
        if #profs > 0 then return profs end
    end
    if not GetNumSkillLines then return profs end
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
        if name and not isHeader and PROFESSIONS[name] then
            profs[#profs + 1] = { name = name, rank = rank, maxRank = maxRank }
        end
    end
    return profs
end

local function scanQuests()
    local quests = {}
    -- Modern API first (Forever client), Classic quest log as fallback.
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local numEntries, numQuests = C_QuestLog.GetNumQuestLogEntries()
        for i = 1, numEntries or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and info.title and not info.isHeader then
                quests[#quests + 1] = {
                    title = info.title, level = info.level,
                    questID = info.questID,
                    complete = info.isComplete and true or false,
                }
            end
        end
        if #quests > 0 then return quests, numQuests end
    end
    if not GetNumQuestLogEntries then return quests end
    local _, numQuests = GetNumQuestLogEntries()
    for i = 1, GetNumQuestLogEntries() do
        local title, level, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
        if title and not isHeader then
            quests[#quests + 1] = {
                title = title, level = level, questID = questID,
                complete = isComplete and true or false,
            }
        end
    end
    return quests, numQuests
end

local function scanTalents()
    local tabs = {}
    -- Retail traits system (C_ClassTalents / C_Traits): walk the active
    -- config's trees and record every node's purchased ranks.
    if C_ClassTalents and C_Traits and C_ClassTalents.GetActiveConfigID then
        -- Scan EVERY config for this spec, not just the active one:
        -- extra trees (e.g. a legacy tree) may live in their own config.
        local configIDs = {}
        local okActive, activeID = pcall(C_ClassTalents.GetActiveConfigID)
        if okActive and activeID then configIDs[#configIDs + 1] = activeID end
        if C_ClassTalents.GetConfigIDsBySpecID and C_SpecializationInfo
            and C_SpecializationInfo.GetSpecialization then
            local okSpec, specIndex = pcall(C_SpecializationInfo.GetSpecialization)
            if okSpec and specIndex and C_SpecializationInfo.GetSpecializationInfo then
                local okInfo, specID = pcall(C_SpecializationInfo.GetSpecializationInfo, specIndex)
                if okInfo and specID then
                    local okIDs, ids = pcall(C_ClassTalents.GetConfigIDsBySpecID, specID)
                    if okIDs and ids then
                        for _, id in ipairs(ids) do
                            if id ~= activeID then configIDs[#configIDs + 1] = id end
                        end
                    end
                end
            end
        end
        -- Every config type, too: extra systems (legacy tree) may be
        -- registered under a different TraitConfigType entirely.
        if C_Traits.GetConfigsByType then
            for configType = 1, 8 do
                local okIDs, ids = pcall(C_Traits.GetConfigsByType, configType)
                if okIDs and ids then
                    for _, id in ipairs(ids) do
                        local dup = false
                        for _, existing in ipairs(configIDs) do
                            if existing == id then dup = true break end
                        end
                        if not dup then configIDs[#configIDs + 1] = id end
                    end
                end
            end
        end
        local seenTrees = {}
        for _, configID in ipairs(configIDs) do
            local okCfg, cfg = pcall(C_Traits.GetConfigInfo, configID)
            if okCfg and cfg and cfg.treeIDs then
                for _, treeID in ipairs(cfg.treeIDs) do
                  if not seenTrees[treeID] then
                    seenTrees[treeID] = true
                    local talents = {}
                    local okNodes, nodes = pcall(C_Traits.GetTreeNodes, treeID)
                    if okNodes and nodes then
                        for _, nodeID in ipairs(nodes) do
                            local okNode, node = pcall(C_Traits.GetNodeInfo, configID, nodeID)
                            if okNode and node then
                                local spellID, spellName
                                local entryID = node.activeEntry and node.activeEntry.entryID
                                    or (node.entryIDs and node.entryIDs[1])
                                if entryID then
                                    local okEntry, entry = pcall(C_Traits.GetEntryInfo, configID, entryID)
                                    if okEntry and entry and entry.definitionID then
                                        local okDef, def = pcall(C_Traits.GetDefinitionInfo, entry.definitionID)
                                        if okDef and def then spellID = def.spellID end
                                    end
                                end
                                if spellID and C_Spell and C_Spell.GetSpellName then
                                    local okName, n = pcall(C_Spell.GetSpellName, spellID)
                                    if okName then spellName = n end
                                end
                                talents[#talents + 1] = {
                                    nodeID = nodeID,
                                    name = spellName,
                                    spellID = spellID,
                                    rank = node.ranksPurchased or 0,
                                    maxRank = node.maxRanks,
                                    posX = node.posX, posY = node.posY,
                                }
                            end
                        end
                    end
                    if #talents > 0 then
                        tabs[#tabs + 1] = { name = "Tree " .. treeID, treeID = treeID,
                            configID = configID, talents = talents }
                    end
                  end
                end
            end
        end
        if #tabs > 0 then return tabs end
    end
    -- Retail grid API (tier/column) if the Classic tab API is absent.
    if not GetNumTalentTabs and GetTalentInfo then
        local talents = {}
        for tier = 1, 10 do
            for column = 1, 4 do
                local ok, name, _, _, selected, available = pcall(GetTalentInfo, tier, column, 1)
                if ok and name then
                    talents[#talents + 1] = {
                        name = name, tier = tier, column = column,
                        rank = selected and 1 or 0, maxRank = 1,
                        available = available and true or false,
                    }
                end
            end
        end
        if #talents > 0 then
            tabs[#tabs + 1] = { name = "Talents", talents = talents }
            return tabs
        end
    end
    if not GetNumTalentTabs then return tabs end
    for tab = 1, GetNumTalentTabs() do
        local tabName, _, pointsSpent = GetTalentTabInfo(tab)
        local talents = {}
        for i = 1, GetNumTalents(tab) do
            local name, _, tier, column, rank, maxRank = GetTalentInfo(tab, i)
            if name then
                talents[#talents + 1] = {
                    name = name, tier = tier, column = column,
                    rank = rank, maxRank = maxRank,
                }
            end
        end
        tabs[#tabs + 1] = { name = tabName, pointsSpent = pointsSpent, talents = talents }
    end
    return tabs
end

-- Known recipes, only readable while a profession window has been
-- opened this session; stored per profession, never overwritten empty.
local function scanRecipes(entry)
    -- Retail tradeskill UI: readable while a profession window is open.
    if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
        local okIDs, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
        if okIDs and ids and #ids > 0 then
            local line
            if C_TradeSkillUI.GetBaseProfessionInfo then
                local okInfo, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
                if okInfo and info then line = info.professionName end
            end
            local recipes = {}
            for _, recipeID in ipairs(ids) do
                local name
                if C_TradeSkillUI.GetRecipeInfo then
                    local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
                    if okInfo and info then name = info.name end
                end
                recipes[#recipes + 1] = { recipeID = recipeID, name = name }
            end
            if #recipes > 0 and line then
                entry.recipes = entry.recipes or {}
                entry.recipes[line] = recipes
                return
            end
        end
    end
    if not GetNumTradeSkills or not GetTradeSkillLine then return end
    local ok, line = pcall(GetTradeSkillLine)
    if not ok or not line then return end
    local recipes = {}
    for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" then
            recipes[#recipes + 1] = name
        end
    end
    if #recipes > 0 then
        entry.recipes = entry.recipes or {}
        entry.recipes[line] = recipes
    end
end

local function scan(includeBank)
    local name, realm = UnitFullName("player")
    local key = (name or "?") .. "-" .. (realm or "?")
    local bags = {}
    for bagID = 0, 4 do
        for _, item in ipairs(scanBag(bagID)) do bags[#bags + 1] = item end
    end
    local entry = CampfireDB[key] or {}
    entry.name = name
    entry.realm = realm
    entry.class = select(2, UnitClass("player"))
    entry.level = UnitLevel("player")
    local money = GetMoney() -- copper; reads 0 during logout/reload
    if money > 0 or not entry.money then entry.money = money end
    -- During logout/reload the bag/gear APIs read empty; never let an
    -- empty scan overwrite good data (same trap as GetMoney reading 0).
    if #bags > 0 or not entry.bags then entry.bags = bags end
    local equipped = scanEquipped()
    if #equipped > 0 or not entry.equipped then entry.equipped = equipped end
    -- XP / rested: the real in-game values (the API only estimates rested).
    entry.xp = UnitXP("player")
    entry.xpMax = UnitXPMax("player")
    entry.restedXP = GetXPExhaustion and GetXPExhaustion() or nil
    entry.resting = IsResting and IsResting() and true or false
    -- Same empty-scan guard as bags: quest/profession/talent APIs can
    -- read empty during login transitions; keep the last good copy.
    local quests, numQuests = scanQuests()
    if #quests > 0 or not entry.quests then
        entry.quests = quests
        entry.questCount = numQuests
    end
    local profs = scanProfessions()
    if #profs > 0 or not entry.professions then entry.professions = profs end
    local talents = scanTalents()
    if #talents > 0 or not entry.talents then entry.talents = talents end
    scanRecipes(entry)
    -- Diagnostics: which APIs this client actually exposes, so an
    -- empty scan explains itself instead of failing silently.
    entry.debug = {
        questEntries = (C_QuestLog and C_QuestLog.GetNumQuestLogEntries
            and select(1, C_QuestLog.GetNumQuestLogEntries()))
            or (GetNumQuestLogEntries and select(1, GetNumQuestLogEntries())) or -1,
        skillLines = GetNumSkillLines and GetNumSkillLines() or -1,
        hasGetProfessions = GetProfessions and true or false,
        talentTabs = GetNumTalentTabs and GetNumTalentTabs() or -1,
        hasGetTalentInfo = GetTalentInfo and true or false,
        hasClassTalents = C_ClassTalents and true or false,
        hasTraits = C_Traits and true or false,
        hasSpecInfo = C_SpecializationInfo and true or false,
        hasTradeSkillUI = C_TradeSkillUI and true or false,
    }
    -- Name every function the talent namespaces expose, so a tree
    -- living outside the active config can be found by name.
    local function fnNames(ns)
        local names = {}
        if type(ns) == "table" then
            for k in pairs(ns) do names[#names + 1] = tostring(k) end
            table.sort(names)
        end
        return names
    end
    entry.debug.classTalentsFns = fnNames(C_ClassTalents)
    entry.debug.traitsFns = fnNames(C_Traits)
    entry.updatedAt = time()
    if includeBank then
        local bank = {}
        for _, bagID in ipairs({-1, 5, 6, 7, 8, 9, 10, 11}) do
            for _, item in ipairs(scanBag(bagID)) do bank[#bank + 1] = item end
        end
        entry.bank = bank
        entry.bankUpdatedAt = time()
    end
    CampfireDB[key] = entry
    return entry
end

local VERSION = "0.2.9"
local button -- assigned below; re-shown on entering world

-- A scan error must never kill the addon silently: report it in chat
-- once and keep the button/slash command alive.
local scanErrorShown = false
local function safeScan(includeBank)
    local ok, entry = pcall(scan, includeBank)
    if not ok then
        if not scanErrorShown then
            scanErrorShown = true
            print("Campfire: scan error (please report): " .. tostring(entry))
        end
        return nil
    end
    return entry
end

local frame = CreateFrame("Frame")
-- pcall each registration: one unknown event name on a given client
-- must not abort the rest of the file (button, slash command).
for _, event in ipairs({
    "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_MONEY",
    "BANKFRAME_OPENED", "UNIT_INVENTORY_CHANGED", "QUEST_LOG_UPDATE",
    "SKILL_LINES_CHANGED", "CHARACTER_POINTS_CHANGED",
    "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "TRADE_SKILL_UPDATE",
    -- No PLAYER_LOGOUT scan: APIs read empty then; the table is
    -- already current and SavedVariables writes it as-is.
    "PLAYER_ENTERING_WORLD",
}) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        print("Campfire v" .. VERSION .. " loaded. Button at top center, or /campfire.")
        safeScan(false)
    elseif event == "BANKFRAME_OPENED" then
        safeScan(true)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if button then button:Show() end
        -- Quest/profession/talent APIs can read empty in the first
        -- moments after login; scan again once the world settles.
        if C_Timer and C_Timer.After then
            C_Timer.After(3, function() safeScan(false) end)
        else
            safeScan(false)
        end
    else
        safeScan(false)
    end
end)

local function summary(entry)
    return ("Campfire: recorded %d bag items, %d quests, %d professions, %d talent trees, rested %d XP, %dg %ds %dc."):format(
        #(entry.bags or {}), #(entry.quests or {}), #(entry.professions or {}),
        #(entry.talents or {}), entry.restedXP or 0,
        math.floor((entry.money or 0) / 10000),
        math.floor((entry.money or 0) / 100) % 100,
        (entry.money or 0) % 100)
end

-- The Campfire button: one press checks EVERYTHING (bags, bank if
-- open, gold, equipped, quests, professions, talents, XP/rested,
-- known recipes), prints what it found, then reloads so the game
-- writes SavedVariables to disk for your planning tools to read.
button = CreateFrame("Button", "CampfireReloadButton", UIParent, "UIPanelButtonTemplate")
button:SetSize(140, 24)
if CampfireSettings.buttonX and CampfireSettings.buttonY then
    button:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
        CampfireSettings.buttonX, CampfireSettings.buttonY)
else
    button:SetPoint("TOP", UIParent, "TOP", 0, -8)
end
button:SetFrameStrata("DIALOG")
button:SetFrameLevel(100)
button:SetText("Campfire: Check All")
-- Draggable: click-and-hold to move it anywhere; position is saved
-- and restored next login. A drag doesn't count as a press.
button:SetMovable(true)
button:RegisterForDrag("LeftButton")
local dragMoved = false
button:SetScript("OnDragStart", function(self)
    dragMoved = false
    self:StartMoving()
end)
button:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    if x and y then
        CampfireSettings.buttonX = x
        CampfireSettings.buttonY = y
    end
    dragMoved = true
end)
button:SetScript("OnClick", function()
    if dragMoved then dragMoved = false return end
    local bankOpen = BankFrame and BankFrame:IsShown()
    local entry = safeScan(bankOpen and true or false)
    if entry then print(summary(entry) .. " Saving to disk...") end
    ReloadUI()
end)
button:Show()

SLASH_CAMPFIRE1 = "/campfire"
SlashCmdList["CAMPFIRE"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "button" then
        if button:IsShown() then button:Hide() else button:Show() end
        print("Campfire: save button " .. (button:IsShown() and "shown" or "hidden") .. ".")
    elseif msg == "save" then
        local entry = safeScan(BankFrame and BankFrame:IsShown() and true or false)
        if entry then print(summary(entry) .. " Saving to disk...") end
        ReloadUI()
    else
        local entry = safeScan(false)
        if entry then
            print(summary(entry) .. " Press the Campfire button or /campfire save to write it to disk; logout also saves.")
        end
    end
end
