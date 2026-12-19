-- A trainer can teach a better recipe partway through a saved step.
local root=arg[1] or "."
local S,frames,timers={Appearance={}},{},{}
local function noop() end
function CreateFrame()
    local f={events={},RegisterUnitEvent=noop,RegisterEvent=function(self,k) self.events[k]=true end,
        SetScript=function(self,k,fn) self[k]=fn end}
    frames[#frames+1]=f
    return f
end
C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
local function fire(event,...)
    for _,f in ipairs(frames) do if f.events[event] then f:OnEvent(event,...) end end
    while #timers>0 do table.remove(timers,1)() end
end
SlashCmdList={}
for _,file in ipairs({"Planner","Projects","Training","Window"}) do
    assert(loadfile(root.."/"..file..".lua"))("ProfessionSteward",S)
end
local rank,cloth,open,learned=40,18,true,false
local ids={3275}
local data={
    [3275]={129,{1,30,45,60},{2589,1},{1251,1}},
    [3276]={129,{1,50,75,100},{2589,2},{2581,1}},
}
DaylightRecipes={API={major=1,Recipes=function() return data end,BuyCost=function(_,n) return n*24 end}}
function GetProfessions() return 1 end
function GetProfessionInfo() return "First Aid",1,rank,75,nil,nil,129 end
function time() return 100 end
C_Item={GetItemCount=function(id) return id==2589 and cloth or 0 end}
local function name(id) return id==3275 and "Linen Bandage" or "Heavy Linen Bandage" end
C_Spell={GetSpellName=name}
C_TradeSkillUI={
    GetBaseProfessionInfo=function() if open then return {professionID=129} end end,
    GetAllRecipeIDs=function() return ids end,
    GetCraftableCount=function(id) return math.floor(cloth/data[id][3][2]) end,
    GetRecipeInfo=function(id) return {name=name(id),learned=id==3275 or learned,
        relativeDifficulty=id==3275 and 1 or 0} end,
    GetRecipeSchematic=function(id) return {quantityMin=1,outputItemID=data[id][4][1],
        reagentSlotSchematics={{quantityRequired=data[id][3][2],reagents={{itemID=2589}}}}} end,
    CraftRecipe=function() error("stale click crafted the old recipe") end,
    StopRecipeRepeat=noop,
}
fire("TRADE_SKILL_SHOW")
local linen=S.Recipes()[1]
local goal=S.StartTraining(linen,false,75)
local function pick(fast)
    goal.fast=fast
    local r,_,s=S.TrainingAttempt(goal)
    return r.spellID,s
end
local _,before=pick(false)
goal.spellID,goal.milestone,goal.stepName,goal.stepChance=3275,60,linen.name,before.chance
S.BeginTrainingBatch(goal,before,{recipe=linen},2)
learned=true
ids[2]=3276
fire("NEW_RECIPE_LEARNED",3276)
assert(pick(false)==3275,"never change an active craft batch")
S.StopTrainingBatch()
local id,stage=pick(false)
assert(id==3276 and stage.count==9,"prefer a guaranteed point with carried materials after learning Heavy")
assert(S.Training(129)[1].recipe.spellID==3276,"Skill up and In Progress agree")
assert(pick(true)==3276,"Fewest crafts must not be pinned to the old milestone")
assert(pick(false)==3276 and goal.targetRank==75 and #goal.finishedSteps==0)
assert(S.WorkStep(goal,linen,3275,false):find("recommendation changed"))
cloth=1
assert(pick(false)==3275,"still use the last cloth before shopping")
cloth=0
assert(pick(false)==3275,"respect lower expected purchase cost when both require shopping")
cloth=18
assert(frames[#frames].events.NEW_RECIPE_LEARNED,"the open window must observe learning directly")
fire("TRADE_SKILL_CLOSE")
open=false
assert(pick(false)==3276,"keep the updated recipe when the book closes")
-- With no book open, the trainer event can supply knowledge before reopening.
ProfessionStewardRecipeBook[129].items={{id=3275,name=linen.name}}
fire("NEW_RECIPE_LEARNED",3276)
assert(pick(false)==3276,"use newly learned recipes with catalogue data at the trainer")
open=true
learned=false
assert(pick(false)==3275,"a complete own book supersedes earlier observations")
-- A list update may trail both the event and the first deferred capture.
ids[2]=nil
fire("TRADE_SKILL_SHOW")
fire("NEW_RECIPE_LEARNED",3276)
assert(#ProfessionStewardRecipeBook[129].items==1)
learned=true
ids[2]=3276
fire("TRADE_SKILL_LIST_UPDATE")
assert(#ProfessionStewardRecipeBook[129].items==2,"recapture the delayed learned recipe")
fire("TRADE_SKILL_CLOSE")
open=false
ProfessionStewardRecipeBook[129].items={{id=3275,name=linen.name}}
DaylightRecipes=nil
SkillUpForever={API={
    Recipes=function() error("do not enumerate the catalogue for a trainer event") end,
    Recipe=function(id) return {skillLineID=129,output={itemID=data[id][4][1],quantity=1},
        reagents={{itemID=2589,quantity=data[id][3][2]}}} end,
    RecipeSkill=function(id) local t=data[id][2];return {orange=t[1],yellow=t[2],green=t[3],grey=t[4]} end,
}}
fire("NEW_RECIPE_LEARNED",3276)
assert(pick(false)==3276,"support learning with SkillUp Forever alone")
rank=60
goal.milestone=75
assert(pick(false)==3276,"never revive gray Linen from an old milestone")
print("PASS learning, skill-up preview, saved goals, stock, stale clicks and active batches")
