-- From the project root: lua tests/planner.lua [path/to/Planner.lua]
local modulePath=arg and arg[1] or "ProfessionSteward/Planner.lua"
local S={}
local event, timer
CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) event=fn end} end
C_Timer={After=function(_,fn) timer=fn end}
assert(loadfile(modulePath))("ProfessionSteward",S)
local function eq(value, expected, what)
    assert(value==expected,what .. ": expected " .. tostring(expected) .. ", got " .. tostring(value))
end
local function byID(rows,id)
    for _,r in ipairs(rows) do if r.spellID==id or r.itemID==id then return r end end
end
local bag,alt,price={},{},{}
C_Item={GetItemCount=function(id,bank,uses,reagentBank)
    assert(not bank and not uses and not reagentBank)
    return bag[id] or 0
end}
S.MaterialSourceIndex=function() return {} end
S.MaterialSources=function(id,index)
    assert(index)
    return alt[id] and {{quantity=alt[id]}} or {}
end
local data={
    [3934]={202,{100,130,145,160},{2318,6,818,2},{4368,1}},
    [3926]={202,{65,95,110,125},{4359,2,2840,1,2589,2},{4363,1}},
    [3922]={202,{30,45,52,60},{2840,1},{4359,1}},
    [2657]={186,{1,25,47,70},{2770,1},{2840,1}},
}
DaylightRecipes={API={major=1,Recipes=function() return data end,BuyCost=function(id,n)
    return price[id] and price[id]*n
end}}
local c={skills={{line=202,name="Engineering",rank=101,maximum=150},{line=186,name="Mining",rank=83,maximum=150}},
    recipes={[202]={line=202,name="Engineering",items={{id=3934,name="Flying Tiger Goggles"},
        {id=3926,name="Copper Modulator"},{id=3922,name="Handful of Copper Bolts"}}},
        [186]={line=186,name="Mining",items={{id=2657,name="Smelt Copper"}}}}}
UnitGUID=function() return "player" end
AltSteward={db={characters={player=c}}}
local rows,status=S.Recipes()
eq(#rows,4,"cross-profession known recipes")
data[98111],data[98112]=data[3922],data[3922]
local targeted=S.Recipes({[98111]=true})
eq(#targeted,5,"only the requested unlearned project joins the known recipes")
assert(byID(targeted,98111) and not byID(targeted,98112))
data[98111],data[98112]=nil,nil
assert(status.catalogue and status.saved and not status.live)
local goggles=byID(rows,3934)
local mod=byID(rows,3926)
local g=S.Plan(goggles,1)
eq(#g.steps,1,"goggles are a direct recipe")
eq(byID(g.missing,2318).count,6,"goggles leather")
eq(byID(g.missing,818).count,2,"goggles gems")
eq(g.cost,nil,"missing prices remain unknown")
local p=S.Plan(mod,1)
eq(#p.steps,3,"three independent operations")
eq(p.steps[1].recipe.line,186,"smelt first")
eq(p.steps[1].count,3,"one smelting batch for bars and bolts")
eq(p.steps[2].count,2,"bolts next")
eq(p.steps[3].recipe.spellID,3926,"modulator last")
eq(byID(p.missing,2770).count,3,"ore shortage")
eq(byID(p.missing,2589).count,2,"linen shortage")
bag[4359]=1; bag[2770]=1; alt[2840]=1; alt[2589]=1
price[2589]=10; price[2770]=5; price[2840]=12; price[818]=30; price[2318]=20
p=S.Plan(mod,1,true)
eq(#p.steps,3,"known Mining work still needed")
eq(p.steps[1].count,1,"one ore remaining to smelt")
eq(byID(p.missing,2840).count,1,"request alt's intermediate")
eq(byID(p.missing,2589).count,2,"combined linen shortage")
eq(byID(p.missing,2589).fromAlts,1,"from eligible alt bags or bank")
eq(p.purchaseCost,10,"one linen left to buy")
local localTraining=S.Training("Engineering")
eq(localTraining[1].outOfPocket,25,"default training uses only carried stock")
local savedOre,savedLinen=bag[2770],bag[2589]
bag[2770],bag[2589]=3,2
local localPlan=S.Plan(mod,1)
eq(#localPlan.missing,0,"craftable intermediate uses this character's ore even when an alt has finished bars")
eq(localPlan.steps[1].recipe.spellID,2657,"smelt locally by default")
bag[2770],bag[2589]=savedOre,savedLinen
local t=S.Training("Engineering",nil,false,true)
eq(t[1].recipe.spellID,3926,"cheapest estimated next skill point")
eq(t[1].cost,35,"replacement cost for raw ingredients")
eq(t[1].outOfPocket,10,"own and mail-eligible supplies discounted")
eq(t[1].chance,0.8,"base skill-up estimate")
eq(t[1].expectedOutOfPocket,12.5,"expected cost")
eq(#t,2,"gray bolts excluded")
c.skills[1].rank=150
eq(#S.Training("Engineering"),0,"rank cap")
c.skills[1].rank=101
-- Alternate known conversion paths. The second one is cheaper, and an earlier
-- failed candidate must not spend the same stack from the player's bag.
local function row(id,out,amount,mats)
    local reagents={}
    for i=1,#mats,2 do reagents[#reagents+1]={itemID=mats[i],count=mats[i+1]} end
    return {spellID=id,itemID=out,known=true,yield=amount,reagents=reagents,name="r"..id}
end
local final=row(50,500,1,{600,3,600,1})
local first=row(51,600,1,{700,2})
local second=row(52,600,2,{800,1})
local reverse=row(49,600,3,{500,1})
price[700]=13;price[800]=1;bag[800]=1
p=S.Plan(final,1,false,{final,first,second,reverse})
eq(#p.steps,2,"alternative with quantity and surplus")
eq(p.steps[1].recipe.spellID,52,"cheapest producible alternative")
eq(p.steps[1].count,2,"two batches produce the four required")
eq(byID(p.missing,800).count,1,"one held input applied once")
eq(p.cost,1,"price follows selected alternative")
eq(S.Plan(final,0).issues[1]~=nil,true,"reject zero")
-- Competitor books are never read as knowledge of the logged-in character.
C_TradeSkillUI={IsTradeSkillLinked=function() return true end,
    GetBaseProfessionInfo=function() error("linked") end,GetAllRecipeIDs=function() error("linked ids") end,
    GetRecipeInfo=function() error("linked recipe") end}
eq(#S.Recipes(),4,"linked book leaves saved skills alone")
local manualId=111
C_TradeSkillUI={GetBaseProfessionInfo=function() return {professionID=202,professionName="Engineering"} end,
    GetAllRecipeIDs=function() return {manualId} end,GetRecipeInfo=function() return {name="Select reagents",learned=true,relativeDifficulty=3} end,
    GetRecipeSchematic=function() return {outputItemID=9,quantityMin=1,quantityMax=4,
        reagentSlotSchematics={{quantityRequired=1,reagents={{itemID=47},{itemID=48}}}}} end}
rows=S.Recipes()
eq(#rows,2,"live complete book supersedes old profession while retaining Mining")
local manual=byID(rows,manualId)
eq(manual.yield,1,"variable batch uses minimum amount")
eq(#S.Plan(manual,1).issues,1,"ambiguous required reagent needs manual selection")
eq(#S.Training("Engineering"),0,"native gray difficulty")
DaylightRecipes=nil;C_TradeSkillUI=nil
rows,status=S.Recipes()
eq(#rows,4,"standalone Alt Steward observations")
eq(status.catalogue,false,"catalogue absent")
-- A standalone install can retain both native books and plan a dependency
-- after leaving the profession window, without either optional data provider.
AltSteward=nil;time=function() return 20 end
GetProfessions=function() return 1,2 end
GetProfessionInfo=function(i)
    return i==1 and "Engineering" or "Mining",1,60,150,nil,nil,i==1 and 202 or 186
end
local line=202
C_TradeSkillUI={
    GetBaseProfessionInfo=function() return {professionID=line} end,
    GetAllRecipeIDs=function() return {line==202 and 60 or 61} end,
    GetRecipeInfo=function() return {name=line==202 and "Device" or "Smelt",learned=true} end,
    GetRecipeItemLink=function(id) return "|Hitem:"..(id==60 and 600 or 610).."::::|h[Item]|h" end,
    GetRecipeSchematic=function(id) return {quantityMin=1,reagentSlotSchematics={
        {quantityRequired=2,reagents={{itemID=id==60 and 610 or 611}}}}} end}
event(nil,"TRADE_SKILL_SHOW");timer()
eq(byID(S.Recipes(),60).itemID,600,"output from native link")
line=186
event(nil,"TRADE_SKILL_DATA_SOURCE_CHANGED");timer()
event(nil,"TRADE_SKILL_CLOSE")
C_TradeSkillUI=nil
rows,status=S.Recipes()
eq(#rows,2,"saved both books without Alt Steward")
local project=S.Plan(byID(rows,60),1)
eq(project.steps[1].recipe.spellID,61,"smelting knowledge persisted")
eq(byID(project.missing,611).count,4,"native-only cross-profession dependency")
DaylightRecipes={API={major=1,Recipes=function() return data end,Known=function() return {[3934]=true} end}}
eq(byID(S.Recipes(),3934).known,true,"optional provider can establish current known recipes")
local sale=row(99,1001,2,{1002,3,1003,1})
local quotes={[1001]=500,[1002]=200,[1003]=100}
TSM_API={GetCustomPriceValue=function(source,key)
    assert(source=="DBMarket" or source=="DBRecent")
    return quotes[tonumber(key:match("^i:(%d+)$"))]
end}
bag[1002],bag[1003]=10,10
local profit=S.CraftProfit(sale)
eq(profit.cost,700,"carried stock still has replacement cost")
eq(profit.net,950,"both units less auction cut")
eq(profit.profit,250,"per-craft profit")
quotes[1001]=100
eq(S.CraftProfit(sale).profit,-510,"loss")
quotes[1003]=nil
eq(S.CraftProfit(sale),nil,"unpriced materials do not look free")
quotes[1003]=100
DaylightRecipes.API.AHCut=function() return .15 end
eq(S.CraftProfit(sale).net,170,"configured AH cut")
C_Item.GetItemInfo=function() return "Test",nil,nil,nil,nil,nil,nil,nil,nil,nil,40,nil,nil,1 end
eq(S.CraftProfit(sale).net,80,"bound output gets vendor price")
sale.manual=true
eq(S.CraftProfit(sale),nil,"no estimate for optional inputs")
print("Planner regressions passed")
