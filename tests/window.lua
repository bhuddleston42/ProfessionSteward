-- Exercise the real builder on a clean UI. Unknown methods must fail here:
-- a permissive frame stub previously masked a broken tooltip registration.
local root=arg[1] or "."
local frames,timers={},{}
local frame={}
frame.__index=frame
for name in ("SetBackdrop SetBackdropColor SetBackdropBorderColor SetClampedToScreen SetFrameStrata SetToplevel SetMovable EnableMouseWheel SetAllPoints SetColorTexture SetTexture SetTexCoord SetJustifyH SetTextColor SetWordWrap SetHighlightTexture SetFontString SetAutoFocus SetNumeric SetMaxLetters SetScrollChild SetVerticalScroll RegisterUnitEvent RegisterForDrag StartMoving StopMovingOrSizing SetAlpha SetScale ClearAllPoints ClearFocus SetEnabled"):gmatch("%S+") do
    frame[name]=function() end
end
function CreateFrame(kind,name,parent)
    local f=setmetatable({kind=kind,parent=parent,scripts={},events={}},frame)
    frames[#frames+1]=f
    if name then _G[name]=f end
    return f
end
function frame:CreateFontString()return CreateFrame("Font",nil,self)end
function frame:CreateTexture()return CreateFrame("Texture",nil,self)end
function frame:SetPoint(point,x,y)self.x,self.y=x,y end
function frame:GetWidth()return self.w end
function frame:GetHeight()return self.h end
function frame:SetSize(w,h)self.w,self.h=w,h end
function frame:SetWidth(w)self.w=w end
function frame:SetHeight(h)self.h=h end
function frame:GetStringHeight()return 16 end
function frame:SetText(s)self.text=s end
function frame:GetText()return self.text end
function frame:SetParent(p)self.parent=p end
function frame:GetParent()return self.parent end
function frame:EnableMouse(on)self.motion=on;self.clicks=on end
function frame:SetMouseClickEnabled(on)self.clicks=on end
function frame:RegisterEvent(name)self.events[name]=true end
function frame:UnregisterEvent(name)self.events[name]=nil end
function frame:SetScript(name,fn)self.scripts[name]=fn end
function frame:HookScript(name,fn)assert(not self.scripts[name]);self.scripts[name]=fn end
function frame:IsShown()return not self.hidden end
function frame:IsVisible()return self:IsShown() and (not self.parent or self.parent:IsVisible())end
function frame:SetShown(on)
    if self:IsShown()==on then return end
    self.hidden=not on
    local run=self.scripts[on and "OnShow" or "OnHide"]
    if run then run(self) end
end
function frame:Show()self:SetShown(true)end
function frame:Hide()self:SetShown(false)end
local function fire(event,...)
    for _,f in ipairs(frames)do
        if f.events[event] then f.scripts.OnEvent(f,event,...) end
    end
    while #timers>0 do table.remove(timers,1)() end
end
UIParent=CreateFrame("Frame")
UIParent:SetSize(1600,900)
SlashCmdList,UISpecialFrames={},{}
C_Timer={After=function(_,fn)timers[#timers+1]=fn end}
function GetProfessions()return 1 end
function GetProfessionInfo()return "Tailoring",123,78,150,nil,nil,197 end
C_Item={GetItemCount=function()return 18 end,GetItemIconByID=function()return 123 end}
local linked,closed=false,0
C_TradeSkillUI={
    GetBaseProfessionInfo=function()return {professionID=197,professionName="Tailoring",skillLevel=78,maxSkillLevel=150}end,
    GetAllRecipeIDs=function()return {2964}end,
    GetRecipeInfo=function()return {name="Bolt of Woolen Cloth",learned=true,relativeDifficulty=2}end,
    GetRecipeItemLink=function()return "item:2997" end,
    GetRecipeSchematic=function()return {outputItemID=2997,quantityMin=1,reagentSlotSchematics={
        {quantityRequired=3,reagents={{itemID=2592}}}}}end,
    GetCraftableCount=function()return 6 end,IsTradeSkillLinked=function()return linked end,
    CloseTradeSkill=function()closed=closed+1 end,
}
local S={}
strmatch=string.match
function time()return 100 end
for _,name in ipairs({"LibStub","CallbackHandler-1.0","LibDataBroker-1.1"})do
    assert(loadfile(root.."/Libs/"..name..".lua"))()
end
for _,name in ipairs({"Planner","Projects","Training","TrainerReminders","Appearance","Disenchant","Window"})do
    assert(loadfile(root.."/"..name..".lua"))("ProfessionSteward",S)
end
local function button(text)
    for _,b in ipairs(frames)do
        if b.kind=="Button" and b:IsVisible() and b.text==text then return b end
    end
    error("missing button "..text)
end
fire("PLAYER_LOGIN")
assert(not ProfessionStewardPage)
fire("TRADE_SKILL_SHOW")
local page=ProfessionStewardPage
assert(page:IsVisible() and page:GetParent()==UIParent)
assert(ProfessionStewardWindow:GetWidth()==800 and ProfessionStewardWindow:GetHeight()==560)
local icons,first=0
for _,b in ipairs(frames)do
    if b.outputTip then
        icons=icons+1
        assert(b.outputTip.motion and b.outputTip.clicks==false)
        if b.row then first=b end
    end
end
assert(icons==8 and first.capacity:GetText()=="6 ready")
local prior=first.row
fire("NEW_RECIPE_LEARNED",2964)
assert(first.row~=prior and first.row.recipe.spellID==2964,"the open window must refresh when recipes are learned")
assert(ProfessionStewardDetailScroll:IsVisible() and button("Create all × 6"))
assert(button("Known recipes").y==button("Refresh").y)
-- A pricing provider and another crafting window must never determine layout.
TSM_API={GetCustomPriceValue=function(_,item)return item=="i:2997" and 200 or 1 end}
DaylightRecipesWindow=CreateFrame("Frame",nil,UIParent)
DaylightRecipesWindow:SetSize(420,560)
fire("BAG_UPDATE_DELAYED")
assert(first.row.estimate.source=="TSM" and DaylightRecipesWindow:GetWidth()==420)
assert(page:GetParent()==UIParent and page:GetWidth()==800 and not next(DaylightRecipesWindow.scripts))
-- A saved project is not a sticky view. Both the profession icon and a
-- profession opened from the spellbook should show the selected recipe list.
local tailoring=S.Recipes()[1]
local aid={name="Linen Bandage",profession="First Aid",line=129,known=true,spellID=3275,itemID=1251,yield=1,reagents={{itemID=2589,count=1}}}
S.Recipes=function()return {tailoring,aid} end
local selected=197
function GetProfessions()return 1,2 end
function GetProfessionInfo(index)
    if index==2 then return "First Aid",321,30,75,nil,nil,129 end
    return "Tailoring",123,78,150,nil,nil,197
end
C_TradeSkillUI.GetBaseProfessionInfo=function()return {professionID=selected} end
C_TradeSkillUI.OpenTradeSkill=function(line)selected=line end
local goal=S.AddProject(tailoring,2)
fire("BAG_UPDATE_DELAYED")
local function click(name)
    local b=button(name)
    b.scripts.OnClick(b)
end
click("Ready only")
assert(button("Show all") and first.row.recipe==tailoring)
local count=S.CarriedCount
S.CarriedCount=function()return 0 end
fire("BAG_UPDATE_DELAYED")
assert(button("Show all known recipes") and not first:IsShown())
S.CarriedCount=count
fire("BAG_UPDATE_DELAYED")
assert(first:IsShown() and first.row.recipe==tailoring)
click("In Progress")
local aidButton
for _,f in ipairs(frames)do if f.skill and f.skill.line==129 then aidButton=f end end
assert(aidButton and aidButton:IsVisible())
aidButton.scripts.OnClick(aidButton)
fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
assert(selected==129 and first.row.recipe==aid and button("Craft").underline:IsShown())
click("In Progress")
selected=197
fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
assert(first.row.recipe==tailoring and button("Craft").underline:IsShown())
assert(S.Projects()[1]==goal and goal.count==2)
click("In Progress")
fire("BAG_UPDATE_DELAYED")
assert(button("In Progress").underline:IsShown(),"bag changes must not kick you out of a project")
fire("TRADE_SKILL_CLOSE")
assert(not page:IsVisible() and closed==0)
ProfessionsFrame=CreateFrame("Frame",nil,UIParent)
ProfessionsFrame:SetSize(660,500)
fire("TRADE_SKILL_SHOW")
assert(page:IsVisible() and ProfessionsFrame:GetParent()~=UIParent and ProfessionsFrame:IsShown())
local original=button("Use original window")
original.scripts.OnClick(original)
fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
assert(not page:IsVisible() and ProfessionsFrame:GetParent()==UIParent and ProfessionsFrame:GetWidth()==660 and closed==0)
fire("TRADE_SKILL_CLOSE")
linked=true
fire("TRADE_SKILL_SHOW")
assert(not page:IsVisible() and ProfessionsFrame:GetParent()==UIParent)
linked=false
fire("TRADE_SKILL_SHOW")
page:Hide()
assert(closed==1 and ProfessionsFrame:GetParent()==UIParent)
print("PASS independent crafting window, native handoff, linked books, optional prices and tooltip clicks")

-- Exercise the secure boundary without performing a real item action.
function frame:SetFrameLevel() end
function frame:GetFrameLevel() return 3 end
function frame:RegisterForClicks(mode) self.mode=mode end
function frame:SetAttribute(k,v) self[k]=v end
function frame:SetEnabled(enabled) self.enabled=enabled end
function GetCVarBool() return true end
local combat,known=false,false
function InCombatLockdown()return combat end
function IsPlayerSpell(id)return known and id==13262 end
function SpellIsTargeting()return false end
function IsModifierKeyDown()return false end
function GetCursorInfo()end
function UnitCastingInfo()end
function UnitChannelInfo()end
C_Spell={GetSpellName=function()return "Disenchant" end}
NUM_BAG_SLOTS=4
local slots={}
local function gear(i,q,bind)
    slots[i]={itemID=i,hyperlink="item:"..i,stackCount=1,isBound=bind,guid="item-"..i,quality=q}
end
gear(1,3,true);gear(2,2,false);gear(3,1);gear(4,2);gear(5,2);gear(6,2);gear(7,2)
slots[4].isLocked=true
slots[7].stackCount=3
C_Container={
    GetContainerNumSlots=function(b)assert(b>=0 and b<=4);return b==0 and 7 or 0 end,
    GetContainerItemInfo=function(b,s)return slots[s] end,
    GetContainerItemQuestInfo=function(b,s)return {isQuestItem=s==5}end
}
ItemLocation={CreateFromBagAndSlot=function(_,b,s)return s end}
C_Item.DoesItemExist=function(s)return slots[s]~=nil end
C_Item.GetItemGUID=function(s)return slots[s].guid end
C_Item.GetItemInfo=function(link)
    local i=tonumber(link:match("%d+"))
    if i~=6 then return link,link,slots[i].quality,1,1,"Armor","Cloth",1,"INVTYPE_HEAD",1,75,4 end
end
SlashCmdList.PROFESSIONSTEWARD("disenchant")
local d=ProfessionStewardDisenchant
local b=d.secure
assert(not b.enabled and b.macrotext=="")
known=true
TSM_API=nil
fire("SPELLS_CHANGED")
assert(d.name.text=="item:2" and d.status.text=="2 in queue" and d.value.text=="Vendor  75c")
click("Skip")
assert(d.name.text=="item:1")
click("Filters")
click("Include bound")
assert(not b.enabled)
click("Restore skipped")
assert(d.name.text=="item:2" and b.enabled)
slots[2].guid="swapped"
b.scripts.PreClick(b)
assert(b.macrotext=="","never act on a different copy of the same item")
combat=true
b.scripts.PreClick(b)
assert(b.macrotext=="")
combat=false
C_Spell.IsSpellUsable=function()return false end
b.scripts.PreClick(b)
assert(b.macrotext=="")
C_Spell.IsSpellUsable=function()return true end
C_Spell.GetSpellCooldown=function()return {duration=1} end
b.scripts.PreClick(b)
assert(b.macrotext=="")
C_Spell.GetSpellCooldown=function()return {duration=0} end
local function prepare()
    b.scripts.PreClick(b)
    assert(b.macrotext=="/cast Disenchant\n/use 0 2")
    b.scripts.PostClick(b)
    assert(b.macrotext=="" and not b.enabled)
end
prepare()
d.scripts.OnEvent(d,"UNIT_SPELLCAST_INTERRUPTED","player","cast1",13262)
fire("BAG_UPDATE_DELAYED")
assert(b.enabled and d.name.text=="item:2")
prepare()
d.scripts.OnEvent(d,"UNIT_SPELLCAST_SUCCEEDED","player","cast2",13262)
slots[2]=nil
fire("BAG_UPDATE_DELAYED")
assert(not b.enabled and b.macrotext=="")
click("Unbound only")
assert(b.enabled and d.name.text=="item:1" and d.status.text:find("Soulbound"))
print("PASS disenchant eligibility, filters, skip, stale GUID, combat, interruption, completion and no automatic cast")
