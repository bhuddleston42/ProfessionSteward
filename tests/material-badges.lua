local root=arg[1] or "."
local S={}
local frames, pending={},{}
local function noop() end
local function frame()
    local f={RegisterEvent=noop, SetScript=function(self,k,fn)self[k]=fn end,SetSize=noop}
    function f:CreateTexture(_,layer,_,sub)
        local t={SetSize=noop, SetAllPoints=noop, SetTexCoord=noop,layer=layer,sub=sub}
        function t:SetPoint(point) self.point=point end
        function t:SetTexture(id) self.texture=id end
        function t:Show() self.shown=true end
        function t:Hide() self.shown=false end
        self.icon=t
        return t
    end
    return f
end
function CreateFrame() local f=frame(); frames[#frames+1]=f; return f end
C_Timer={After=function(_,fn)pending[#pending+1]=fn end}
local function flush() while #pending>0 do table.remove(pending,1)() end end
function UnitGUID() return "test" end
function time() return 1 end
for _,name in ipairs({"Planner","Projects","Training","MaterialBadges"}) do
    assert(loadfile(root.."/"..name..".lua"))("ProfessionSteward",S)
end
local events=frames[#frames]
local changed,daylight,opened
local surplus=false
BagSteward={
    Decision=function(bag,slot,id)
        if bag==0 and slot==1 and id==2589 and surplus then return {allocations={}} end
    end,
    OnDecisionsChanged=function(fn) changed=fn end,
}
DaylightUI={API={For=function()return {Paint=function(kind,fn)assert(kind=="bagslot");daylight=fn end}end,
    Attach=function(f)return f end}}
Baganator={DaylightUI=true,API={RegisterCornerWidget=function()error("duplicate shim")end}}
EventRegistry={RegisterCallback=function(_,name,fn)if name=="ContainerFrame.OpenBag" then opened=fn end end}
local game=frame()
function game:GetBagID()return 0 end
function game:GetID()return 1 end
local combinedVisits=0
ContainerFrameCombinedBags={IsShown=function()return true end,EnumerateValidItems=function()
    combinedVisits=combinedVisits+1
    local nextButton=game
    return function() local b=nextButton;nextButton=nil;return b end
end}
-- Forever returns an index first. Exercise both iterator shapes in the same pass.
local separate=frame()
function separate:GetBagID()return 1 end
function separate:GetID()return 2 end
local split={IsShown=function()return true end,EnumerateValidItems=function()
    return ipairs({{},separate})
end}
local hidden={IsShown=function()return false end,EnumerateValidItems=function()error("hidden bag")end}
function ContainerFrameUtil_EnumerateContainerFrames()
    return ipairs({split,hidden,ContainerFrameCombinedBags})
end
local liveID=2589
C_Container={GetContainerItemID=function() return liveID end}
S.TrainingIcon=function(line)return line*100 end
S.RegisterMaterialBadges()
local host=frame()
daylight(host,nil,{bag=0,slot=1,itemID=2589})
assert(not host.icon)
local bag={[2589]=5}
C_Item={GetItemCount=function(id) return bag[id] or 0 end}
local function craft(spell,line,n)
    return {name="Test"..spell,line=line,known=true,itemID=9000+spell,spellID=spell,
        yield=1,reagents={{itemID=2589,count=n}}}
end
local bandage,cloth=craft(10,129,2),craft(11,197,1)
S.Recipes=function()return {bandage,cloth} end
local rank=70
S.CurrentSkill=function()return rank,150 end
S.TrainingAttempt=function()
    if rank<75 then return bandage,nil,{recipe=bandage,count=2,to=75,target=75} end
end
ProfessionStewardProjects={{trainingLine=129,name="First Aid training",targetRank=75}}
S.AddProject(cloth,1)
events:OnEvent("PLAYER_LOGIN")
flush()
assert(host.icon.texture==12900 and host.icon.shown and game.icon.shown)
assert(separate.icon.shown and separate.icon.texture==12900 and combinedVisits==1)
for i=1,85 do opened();flush() end
assert(combinedVisits==86 and separate.icon.shown)
function ContainerFrameUtil_EnumerateContainerFrames()
    local first=split
    return function() local f=first;first=nil;return f end
end
assert(host.icon.point=="TOPLEFT" and host.icon.layer=="OVERLAY" and host.icon.sub<7)
local first=host.icon
surplus=true;changed()
assert(not host.icon.shown and not game.icon.shown)
surplus=false;changed()
assert(host.icon.shown)
liveID=1;opened();flush()
assert(not game.icon.shown and not separate.icon.shown)
daylight(host,nil,{bag=1001,slot=1,itemID=2589})
assert(not host.icon.shown)
daylight(host,nil,{bag=0,slot=1,itemID=1})
assert(not host.icon.shown)
daylight(host,nil,{bag=0,slot=1,itemID=2589})
assert(first==host.icon and first.shown)
S.SetMaterialBadges(false);assert(not first.shown)
S.SetMaterialBadges(true);assert(first.shown)
rank=75;events:OnEvent("SKILL_LINES_CHANGED");flush()
assert(first.shown and first.texture==19700,"craft remains after training completes")
bag[2589]=0;events:OnEvent("BAG_UPDATE_DELAYED");flush()
assert(not first.shown,"shortfall is not reserved")
bag[2589]=5;events:OnEvent("BAG_UPDATE_DELAYED");flush()
assert(first.shown)
S.RemoveProject(ProfessionStewardProjects[2]);flush()
assert(not first.shown)
local init,update
DaylightUI=nil
Baganator={API={RegisterCornerWidget=function(_,_,paint,make,position)
    assert(position.corner=="top_right");init=make;update=paint
end}}
S.RegisterMaterialBadges()
local widget=init(frame())
local function project(line,n)
    return {stages={{line=line,materials={[2589]={have=n}}},{line=197,materials={[2589]={have=80}}}}}
end
local stale=project(197,40);stale.unavailable=true
S.UpdateMaterialBadges({projects={project(129,1),project(129,2),project(197,3),stale}})
assert(not update(widget,{itemID=2589}))
assert(update(widget,{itemID=2589,itemLocation={bagID=0,slotIndex=1}}) and widget.icon.texture==12900)
BagSteward=nil
S.UpdateMaterialBadges({projects={project(197,1)}})
assert(update(widget,{itemID=2589,itemLocation={bagID=0,slotIndex=1}}) and widget.icon.texture==19700)
S.UpdateMaterialBadges({projects={}})
assert(not update(widget,{itemID=2589,itemLocation={bagID=0,slotIndex=1}}))
print("Profession bag marks passed: training, crafting, allocation, reuse, visibility, settings and host integration.")
