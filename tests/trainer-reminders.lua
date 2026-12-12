local S, warnings = {}, {}
local map, side, level, name, skill, cap = 1456, "Horde", 25, "Herbalism", 75, 75
local combat = false
function CreateFrame() return {RegisterEvent=function() end,SetScript=function() end} end
function GetProfessions() return nil, 2 end
function GetProfessionInfo() return name, 0, skill, cap, nil, nil, 8167, 15 end
function UnitFactionGroup() return side end
function UnitLevel() return level end
function InCombatLockdown() return combat end
C_Map = {GetBestMapForUnit=function() return map end, GetMapInfo=function() return {parentMapID=0} end}
ChatTypeInfo = {RAID_WARNING={}}
function RaidNotice_AddMessage(_, text) warnings[#warnings+1]=text end
for _,file in ipairs({"CityTrainers.lua","TrainerReminders.lua"}) do
    assert(loadfile(arg[1].."/"..file))("ProfessionSteward",S)
end
local function check(count)
    S.CheckTrainerReminders()
    assert(#warnings==count, tostring(#warnings).." warnings, expected "..count)
end
check(1)
assert(warnings[1]:find("Komin Winterhoof",1,true) and warnings[1]:find("75/75",1,true))
check(1)
map=nil; check(1); map=1456; check(1)
map=1412; check(1); map=1456; skill=60; check(1)
skill=75; combat=true; check(1); combat=false; check(2)
cap=150; check(2); skill=150; check(3)
name="First Aid"; check(3)
name="Blacksmithing"; cap=75; skill=75; level=9; check(3); level=10; check(4)
map=1453; check(4); side="Alliance"; check(5)
map=1412; check(5); S.SetTrainerReminders(false); map=1453; check(5)
S.SetTrainerReminders(true); check(6)
skill=300; cap=300; check(6)
print("Capital trainer reminder checks passed")
