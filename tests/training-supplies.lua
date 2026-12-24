local S={}
for _,name in ipairs({"Planner","Projects","Training","Orders"}) do
    assert(loadfile(arg[1].."/"..name..".lua"))("ProfessionSteward",S)
end
local cloth=0
C_Item={GetItemCount=function(id)assert(id==2589);return cloth end}
local heavy={name="Heavy Linen Bandage",spellID=3276,itemID=2581,line=129,profession="First Aid",
    skill=79,cap=150,yield=1,known=true,reagents={{itemID=2589,count=2}},live={relativeDifficulty=2}}
local rows={heavy}
local goal={trainingLine=129,targetRank=80,fast=false}
S.Recipes=function()return rows end
S.CurrentSkill=function()return heavy.skill,heavy.cap end
local function stage()
    local r,_,s=S.TrainingAttempt(goal,rows,true)
    assert(r==heavy and s and s.to==goal.targetRank)
    return s
end
-- Native colors only. One green point at estimated p=.25 needs 9 attempts
-- to reach 90% under this model, though the mean is only 4.
local s=stage()
assert(s.count==4 and s.supplyCount==9)
heavy.live.relativeDifficulty=0
s=stage()
assert(s.count==1 and s.supplyCount==1)
heavy.live.numSkillUps=2
goal.targetRank=82
s=stage()
assert(s.count==2 and s.supplyCount==2)
heavy.live.numSkillUps=nil
goal.targetRank=80
heavy.live.relativeDifficulty=2
heavy.thresholds={40,50,75,100}
s=stage()
assert(s.count==3 and s.supplyCount==5,"79 to 80 with 42% success needs five attempts for 90% coverage")
-- A reproducible 51-cloth shortfall with a known curve and 3 in bags.
heavy.skill,heavy.live.relativeDifficulty,cloth,goal.fast=66,1,3,true
s=stage()
local function missing(n)return S.Plan(heavy,n,false,rows).missing end
assert(s.count==27 and missing(s.count)[1].count==51)
assert(s.supplyCount==32 and missing(s.supplyCount)[1].count==61)
local pending=0
MailStewardOrderAPI={
    MaterialStatus=function()return {outstanding={[2589]=pending},requesterGUID="one",bankGUID="two",bankName="Bank"} end,
    PlaceMaterialOrders=function(orders)assert(#orders==1 and orders[1].quantity==61);return true end
}
local review=S.MaterialReview(missing(s.supplyCount),false)
assert(S.PlaceMaterialOrders(review,missing(s.supplyCount)))
pending=56
assert(not S.PlaceMaterialOrders(review,missing(s.supplyCount)))
assert(S.MaterialReview(missing(s.supplyCount),false).requests[1].quantity==5)
goal.fast=false
s=stage()
assert(s.limited and s.count==1 and s.supplyCount==1,"no shopping while using carried materials")
cloth=64
s=stage()
assert(s.count==27 and s.supplyCount==32)
local stopped=false
C_TradeSkillUI={StopRecipeRepeat=function()stopped=true end}
S.BeginTrainingBatch(goal,s,{recipe=heavy},s.count,rows)
assert(S.RunningTraining().total==27)
heavy.skill=80
S.CheckTrainingBatch()
assert(stopped and not S.RunningTraining() and not S.TrainingAttempt(goal,rows,true))
print("Training supply budgets passed native colors, First Aid, guaranteed and multi-point gains, outstanding mail, bags and skill cap.")
