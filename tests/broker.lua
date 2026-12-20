-- Exercise the actual login registration and LibDataBroker callbacks without
-- opening a recipe book, touching a reminder or invoking the crafting planner.
local root=arg[1] or "."
local function noop() end
local S={Appearance={ReadHost=noop}}
local eventFrame,broker
function CreateFrame()
    eventFrame={RegisterEvent=noop, UnregisterEvent=noop, RegisterUnitEvent=noop,
        SetScript=function(self,key,fn) self[key]=fn end}
    return eventFrame
end
SlashCmdList={}
function LibStub(name)
    assert(name=="LibDataBroker-1.1")
    return {NewDataObject=function(_,id,object)
        assert(id=="Profession Steward")
        broker=object
    end}
end
local level,city=9,1453
function UnitLevel() return level end
function UnitFactionGroup() return "Alliance" end
C_Map={GetBestMapForUnit=function() return city end, GetMapInfo=function() end}
for _,name in ipairs({"CityTrainers","TrainerReminders","Window"}) do
    assert(loadfile(root.."/"..name..".lua"))("ProfessionSteward",S)
end
eventFrame:OnEvent("PLAYER_LOGIN")
local function hover(titleAlreadyAdded)
    local lines={}
    broker.OnTooltipShow({
        NumLines=function() return titleAlreadyAdded and 1 or 0 end,
        AddLine=function(_,s) lines[#lines+1]=s end,
        AddDoubleLine=function(_,a,b,r,g,blue,r2,g2,b2)
            assert(type(b2)=="number")
            lines[#lines+1]=a.." "..b
        end,
    })
    return table.concat(lines,"\n")
end
local function has(t,s) return t:find(s,1,true) end
assert(has(hover(),"No profession ranks available"))
assert(not has(hover(),"Right-click"))
function GetProfessions() return nil,4,nil,6,8,9 end
local rows={
    [4]={"Alchemy",123,19,75,nil,nil,171},
    [6]={"Gardening",nil,36,75,nil,nil,9999},
    [8]={"First Aid",777,75,75,nil,nil,8111},
}
function GetProfessionInfo(i)
    if not rows[i] then error("loading") end
    return unpack(rows[i],1,7)
end
local text=hover()
assert(has(text,"Profession Steward") and not has(hover(true),"Profession Steward"))
assert(has(text,"Profession Skill / cap") and text:match("|T123:15:15|t Alchemy [^\n]*Train at 50[^\n]* 19/75\n"))
assert(has(text,"Gardening 36/75\n") and has(text,"Gardening")<has(text,"First Aid"))
assert(text:match("First Aid [^\n]*Train now[^\n]* 75/75\n") and has(text,"Shaina Fuller"))
assert(not ProfessionStewardReminders and not ProfessionStewardProjects)
rows[4][3]=50
assert(has(hover(),"Level 10") and not has(hover(),"Lilyssia"))
level=10
assert(has(hover(),"Lilyssia Nightbreeze"))
city=1454
assert(not has(hover(),"Trainers in this city"))
city=1453
ProfessionStewardReminders={enabled=false}
assert(not has(hover(),"Trainers in this city"))
assert(not ProfessionStewardReminders.seen)
ProfessionStewardProjects={
    {name="Bandages",count=3,recipientName="Example"},
    {name="Done",count=0},
    {name="Alchemy training",trainingLine=171,targetRank=75},
    {name="Completed training",trainingLine=129,targetRank=75},
    {name="Gloves",count=1},{name="Boots",count=2},{name="Hat",count=3},
}
text=hover()
assert(has(text,"Bandages (Example) 3 crafts left") and has(text,"Alchemy training Goal 75 · 25 left"))
assert(not has(text,"Done") and not has(text,"Completed training"))
assert(has(text,"Gloves 1 craft left") and has(text,"and 1 more") and not has(text,"Hat"))
assert(#ProfessionStewardProjects==7 and ProfessionStewardProjects[1].count==3)
rows[4][3],rows[4][4]=100,150
assert(has(hover(),"Train at 125") and not has(hover(),"Alchemy training"))
rows[4][3],rows[4][4]=300,300
assert(has(hover(),"Alchemy 300/300\n"))
rows[8][3],rows[8][4]=70,150
ProfessionStewardProjects={{name="First Aid training",trainingLine=129,targetRank=75}}
text=hover()
assert(text:match("First Aid [^\n]*Book at 125[^\n]* 70/150\n"))
assert(has(text,"First Aid training Goal 75 · 5 left") and not has(text,"70/75"))
assert(ProfessionStewardProjects[1].targetRank==75)
rows[8][3]=125
assert(has(hover(),"Use book") and not has(hover(),"First Aid training"))
rows[8][3],rows[8][4]=170,225
assert(has(hover(),"Quest at 225"))
rows[8][3]=225
assert(has(hover(),"Level 35"))
level=35
assert(has(hover(),"Start quest"))
rows[8]=nil
assert(has(hover(),"First Aid training Goal 75"))
local opens=0
S.Open=function() opens=opens+1 end
broker.OnClick(nil,"RightButton")
assert(opens==0)
broker.OnClick(nil,"LeftButton")
assert(opens==1)
print("Profession broker checks passed")
