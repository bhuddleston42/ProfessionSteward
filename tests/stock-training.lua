-- A remembered milestone must not turn into a shopping requirement.
local root=arg[1] or "."
local S={}
for _,file in ipairs({"Planner","Projects","Training"}) do
    assert(loadfile(root.."/"..file..".lua"))("ProfessionSteward",S)
end
local bag={[6889]=5,[2678]=2}
C_Item={GetItemCount=function(id,bank,uses,reagentBank)
    assert(not bank and not uses and not reagentBank)
    return bag[id] or 0
end}
local function cook(name,spell,output,ids)
    local r={name=name,spellID=spell,itemID=output,line=185,profession="Cooking",skill=63,
        cap=75,thresholds={1,45,65,85},yield=1,known=true,reagents={},live={relativeDifficulty=1}}
    for _,id in ipairs(ids) do table.insert(r.reagents,{itemID=id,count=1}) end
    return r
end
local boar=cook("Roasted Boar Meat",2540,2681,{769})
local egg=cook("Herb Baked Egg",8604,6888,{6889,2678})
local rows={boar,egg}
S.Recipes=function() return rows end
S.CurrentSkill=function()return 63,75 end
local goal={name="Cooking training",trainingLine=185,targetRank=75,fast=false,
    spellID=2540,milestone=75,stepChance=.625,stepName=boar.name,finishedSteps={}}
ProfessionStewardProjects={goal}
local function pick()return S.TrainingAttempt(goal,rows,true) end
local r,_,stage=pick()
assert(r==egg,"Lowest spend should offer Herb Baked Egg before shopping for boar meat")
assert(stage.count==2 and stage.limited and not S.FollowingStep(goal,stage))
assert(goal.spellID==2540 and goal.milestone==75 and not next(goal.finishedSteps))
local held=ProfessionStewardAPI.GetMaterialReservations()
assert(held[6889].quantity==2 and held[2678].quantity==2 and not held[769])
goal.fast=true
assert(pick()==boar,"Fewest crafts retains its milestone")
goal.fast=false
egg.live.canSkillUp=false
assert(pick()==boar,"exclude gray recipes")
egg.live.canSkillUp=nil
egg.known=false
assert(pick()==boar,"exclude unknown recipes")
egg.known=true
egg.cooldownAt=100
time=function()return 50 end
assert(pick()==boar,"exclude cooldowns")
egg.cooldownAt=nil
bag[2678]=0
assert(pick()==boar,"require both reagents")
bag[2678]=2
local made
C_TradeSkillUI={
    GetBaseProfessionInfo=function()return {professionID=185} end,
    GetRecipeInfo=function()return {learned=true} end,
    GetCraftableCount=function(id)return id==8604 and bag[2678] or (bag[769] or 0) end,
    StopRecipeRepeat=function()end,
    CraftRecipe=function(id,n)assert(id==8604 and n==2);made=n end,
}
assert(pick()==egg)
bag[2678]=0
S.WorkStep(goal,egg,egg.spellID,false)
assert(not made,"revalidate on click")
bag[2678]=2
S.WorkStep(goal,egg,egg.spellID,false)
assert(made==2,"craft only the available batch")
bag[2678]=1
assert(pick()==egg,"do not switch mid-batch")
S.TrainingCraft(8604,"first")
local _,_,remaining=pick()
assert(remaining.count==1 and S.RunningTraining(goal).total==2,"only remaining crafts need materials")
local reserves=ProfessionStewardAPI.GetMaterialReservations()
assert(reserves[6889].quantity==1 and reserves[2678].quantity==1,"release the spent reagents")
bag[2678]=0
S.TrainingCraft(8604,"second")
bag[769]=1
r,_,stage=pick()
assert(r==boar and stage.count==1,"recheck remaining supplies even without a skill gain")
assert(goal.targetRank==75)
print("PASS Cooking 63/75, limited batches, reservations, stale clicks and re-planning")
