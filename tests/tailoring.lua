local root=arg[1] or "."
local S={Appearance={}}
for _,file in ipairs({"Planner","Projects","Training","Orders"}) do
    assert(loadfile(root.."/"..file..".lua"))("ProfessionSteward",S)
end
local bag={[2592]=18,[2996]=5}
C_Item={GetItemCount=function(id)return bag[id] or 0 end}
local wool={spellID=2964,name="Bolt of Woolen Cloth",itemID=2997,line=197,profession="Tailoring",skill=78,
    cap=150,thresholds={1,70,77,85},known=true,yield=1,reagents={{itemID=2592,count=3}},live={relativeDifficulty=2}}
local boots={spellID=3845,name="Soft-soled Linen Boots",itemID=4312,line=197,profession="Tailoring",skill=78,
    cap=150,thresholds={1,80,97,115},known=true,yield=1,live={relativeDifficulty=0},
    reagents={{itemID=2996,count=5},{itemID=2318,count=2},{itemID=2321,count=1}}}
local rows={boots,wool}
S.CurrentSkill=function()return 78,150 end
local goal={trainingLine=197,targetRank=150,spellID=3845,milestone=90,stepName=boots.name,visitedParts={{id=2963}},finishedSteps={}}
local function pick()return S.TrainingAttempt(goal,rows,true)end
local function altStock(id)return {{quantity=99}}end
S.MaterialSources=altStock
for _,alt in ipairs({false,true}) do
    goal.preferAltStock=alt
    local r,_,stage=pick()
    assert(r==wool and stage.bagOnly and stage.count==6,"use all 18 wool before buying leather or requesting anything")
end
wool.live.canSkillUp=false
assert(pick()==boots,"ignore grey wool")
wool.live.canSkillUp=nil
bag[2318],bag[2321]=2,1
assert(pick()==boots,"prefer orange when both are paid for")
bag[2321]=nil
assert(pick()==wool,"resume wool when thread runs out")
local bolt={spellID=2963,name="Bolt of Linen Cloth",itemID=2996,line=197,profession="Tailoring",skill=78,
    cap=150,known=true,yield=1,live={relativeDifficulty=3},reagents={{itemID=2589,count=2}}}
rows[3]=bolt
bag[2996],bag[2589],bag[2592],bag[2321]=0,10,0,1
local r,_,stage=pick()
assert(r==boots and stage.bagOnly and stage.count==1,"prefer a locally craftable component over an alt")
assert(S.Plan(r,stage.count,false,rows).steps[1].recipe==bolt)
local function noop()end
local pending={}
C_Timer={After=function(_,fn)pending[#pending+1]=fn end}
SlashCmdList={}
function CreateFrame(_,_,parent)
    return {RegisterEvent=function(f,e)f[e]=true end,RegisterUnitEvent=noop,SetAllPoints=noop,
        SetMouseClickEnabled=function(f,v)f.click=v end,EnableMouseMotion=function(f,v)f.motion=v end,
        EnableMouse=function(f,v)f.motion=v;f.click=v end,
        GetParent=function()return parent end,SetScript=function(f,k,fn)f[k]=fn end}
end
local file=assert(io.open(root.."/Window.lua","r"))
local source=file:read("*a");file:close()
local V,events,render,capacity=assert(loadstring(source..[[
    line=function()end
    action=function(label) S.actions[label]=true end
    redraw=function() S.draw() end
    return V,events,projectBody,capacity
]]))("ProfessionSteward",S)
assert(events.BAG_UPDATE and events.BAG_UPDATE_DELAYED)
V.body={IsVisible=function()return true end}
V.recipeRows=rows
V.review={spellID=3845}
V.cached={}
local row={recipe=boots,data={count=2}}
bag[2589],bag[2996],bag[2318],bag[2321]=0,10,4,0
C_TradeSkillUI={GetBaseProfessionInfo=function()return {professionID=197} end,GetCraftableCount=function()return bag[2321] end}
function S.draw()
    assert(not V.cached)
    V.y,S.actions=0,{}
    render(row)
end
local function refresh()
    events:OnEvent("BAG_UPDATE",0)
    events:OnEvent("BAG_UPDATE_DELAYED")
    assert(#pending==1 and not V.cached)
    table.remove(pending,1)()
end
refresh()
assert(V.review.lines[1].itemID==2321 and V.review.lines[1].quantity==2)
assert(capacity(boots).ready==0)
bag[2321]=1
refresh()
assert(V.review.lines[1].quantity==1 and capacity(boots).ready==1)
bag[2321]=2
refresh()
assert(not V.review and S.actions["Next: Soft-soled Linen Boots × 2"],"buying fine thread returns directly to crafting")
assert(capacity(boots).ready==2)
local compared
GameTooltip={IsOwned=function(t,o)return t.owner==o end,Hide=function(t)t.owner=nil end,
    SetOwner=function(t,o)t.owner=o end,SetHyperlink=function(t,l)t.link=l end,Show=noop}
C_TooltipComparison={CompareItem=function(info,t)assert(t==GameTooltip);compared=info.hyperlink end}
C_Item.IsEquippableItem=function()return true end
boots.outputLink="item:4312:1"
local button={icon={},row=row}
S.AttachOutputTip(button)
local icon=button.outputTip
icon:OnEnter()
assert(icon.motion and icon.click==false and compared==boots.outputLink and GameTooltip.link==compared)
icon:OnLeave()
assert(not GameTooltip.owner)
print("PASS tailoring, alt stock, intermediate crafts, bag event review, equipment tooltip")
