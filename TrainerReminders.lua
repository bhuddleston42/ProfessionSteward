local _, S = ...

local byName = {
    ["First Aid"]=129, Blacksmithing=164, Leatherworking=165, Alchemy=171, Herbalism=182,
    Cooking=185, Mining=186, Tailoring=197, Engineering=202, Enchanting=333, Fishing=356, Skinning=393,
}
local faction = {
    [1453]="Alliance", [1455]="Alliance", [1457]="Alliance",
    [1454]="Horde", [1456]="Horde", [1458]="Horde",
}

local function settings()
    ProfessionStewardReminders = ProfessionStewardReminders or {}
    return ProfessionStewardReminders
end

function S.TrainerRemindersEnabled()
    return not ProfessionStewardReminders or ProfessionStewardReminders.enabled ~= false
end

local function currentCity(map)
    while map and map > 0 do
        if faction[map] then return map end
        local info = C_Map.GetMapInfo(map)
        if not info or info.parentMapID == map then return end
        map = info.parentMapID
    end
end

-- Keep the profession book's order even with empty primary slots.
function S.ProfessionRows()
    local rows = {}
    if not GetProfessions or not GetProfessionInfo then return rows end
    local function collect(ready, ...)
        if not ready then return end
        for slot = 1, select("#", ...) do
            local index = select(slot, ...)
            if index then
                local ok, name, icon, rank, cap, _, _, reported = pcall(GetProfessionInfo, index)
                if ok and name and name ~= "" and type(rank) == "number" and type(cap) == "number" and cap > 0 then
                    local line = byName[name] or reported
                    if line == 1850 or name == "Smelting" then line = 186 end
                    rows[#rows+1] = {name=name, icon=icon, rank=rank, cap=cap, line=line}
                end
            end
        end
    end
    collect(pcall(GetProfessions))
    return rows
end

function S.TrainerCity()
    if not C_Map or not C_Map.GetBestMapForUnit then return end
    local city = currentCity(C_Map.GetBestMapForUnit("player"))
    if city and faction[city] == UnitFactionGroup("player") then return city end
end

function S.CheckTrainerReminders()
    if not S.TrainerRemindersEnabled() or not GetProfessions or not GetProfessionInfo
        or not C_Map or InCombatLockdown() then return end
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return end
    local city, db = currentCity(map), settings()
    if db.city ~= city then db.city, db.seen = city, nil end
    if not city or faction[city] ~= UnitFactionGroup("player") then return end
    db.seen = db.seen or {}
    local level = UnitLevel("player")
    for _, row in ipairs(S.ProfessionRows()) do
        local name, base, cap, line = row.name, row.rank, row.cap, row.line
        local trainers = S.cityTrainers[city][line]
        local trainer = trainers and trainers[cap]
        local required = trainer and S.trainerLevels[line][cap]
        if required and base == cap and level >= required and db.seen[line] ~= cap then
            local message = ("%s is at %d/%d. Visit %s to train to %d."):format(name, base, cap, trainer, cap+75)
            RaidNotice_AddMessage(RaidWarningFrame, message, ChatTypeInfo.RAID_WARNING)
            db.seen[line] = cap
        end
    end
end

function S.SetTrainerReminders(enabled)
    settings().enabled = enabled
    if enabled then S.CheckTrainerReminders() end
end

local pending
local function schedule()
    if pending then return end
    pending = true
    C_Timer.After(1, function()
        pending = nil
        S.CheckTrainerReminders()
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "SKILL_LINES_CHANGED",
    "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", schedule)
