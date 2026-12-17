-- Campfire: between-quests planning data collector for WoW Forever.
-- Records bags, bank (when open), gold, equipped gear, quest log,
-- professions, talents, XP and rested XP into SavedVariables.
-- The game writes SavedVariables to disk on logout
-- and /reload; your own tools read the file from there.
-- No automation, no combat calls, no network, no client modification.

CampfireDB = CampfireDB or {}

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

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_MONEY")
frame:RegisterEvent("BANKFRAME_OPENED")
frame:RegisterEvent("UNIT_INVENTORY_CHANGED")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:RegisterEvent("SKILL_LINES_CHANGED")
frame:RegisterEvent("CHARACTER_POINTS_CHANGED")
frame:RegisterEvent("PLAYER_XP_UPDATE")
frame:RegisterEvent("UPDATE_EXHAUSTION")
frame:RegisterEvent("TRADE_SKILL_UPDATE")
-- No PLAYER_LOGOUT scan: APIs read empty then; the table is already
-- current from the events above and SavedVariables writes it as-is.
frame:SetScript("OnEvent", function(_, event)
    if event == "BANKFRAME_OPENED" then
        scan(true)
    else
        scan(false)
    end
end)

-- Small reload button: writes SavedVariables to disk on demand so a
-- companion app can pick up fresh data without logging out.
local button = CreateFrame("Button", "CampfireReloadButton", UIParent, "UIPanelButtonTemplate")
button:SetSize(120, 24)
button:SetPoint("TOP", UIParent, "TOP", 0, -8)
button:SetText("Campfire: Save")
button:SetScript("OnClick", function()
    scan(false)
    ReloadUI()
end)
button:Hide()

SLASH_CAMPFIRE1 = "/campfire"
SlashCmdList["CAMPFIRE"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "button" then
        if button:IsShown() then button:Hide() else button:Show() end
        print("Campfire: save button " .. (button:IsShown() and "shown" or "hidden") .. ".")
    elseif msg == "save" then
        scan(false)
        ReloadUI()
    else
        local entry = scan(false)
        print(("Campfire: recorded %d bag items, %d quests, %d professions, %dg %ds %dc. /campfire save writes it to disk now; logout also saves."):format(
            #entry.bags, #(entry.quests or {}), #(entry.professions or {}),
            math.floor(entry.money / 10000),
            math.floor(entry.money / 100) % 100,
            entry.money % 100))
    end
end
