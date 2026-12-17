local _, S = ...
local running, finishing

local function candidates(goal,rows)
    local entries={}
    for _, entry in ipairs(S.Training(goal.trainingLine,rows,goal.fast,goal.preferAltStock == true)) do
        local r = entry.recipe
        if r.line == goal.trainingLine and r.known and r.itemID and not r.manual then
            entries[#entries+1]=entry
        end
    end
    return entries
end

-- Score the known recipes at each future rank using the same prices and stock
-- snapshot. Only a change of recipe ends the step; color changes affect quantity.
local function forecast(entries,rank,target,fast,preferred,holdUntil)
    local scores={}
    for i,entry in ipairs(entries) do
        scores[i]={recipe=entry.recipe,cost=entry.cost,outOfPocket=entry.outOfPocket}
    end
    local stage,crafts=nil,0
    for skill=rank,target-1 do
        local best,picked
        for i,entry in ipairs(entries) do
            local p=S.ForecastTrainingChance(entry,skill)
            if p then
                local score=scores[i]
                S.ScoreTraining(score,p)
                if not best or S.TrainingLess(score,best,fast) then best=score end
                if score.recipe.spellID==preferred then picked=score end
            end
        end
        -- Honor a deliberately selected alternative through its current band.
        if skill==rank and picked and picked~=best and not holdUntil then
            holdUntil=target
            for _,threshold in ipairs(picked.recipe.thresholds or {}) do
                if threshold>rank then holdUntil=math.min(holdUntil,threshold) end
            end
        end
        if picked and (skill==rank or (holdUntil and skill<holdUntil)) then best=picked end
        if not best or (stage and stage.recipe~=best.recipe) then break end
        if not stage then stage={recipe=best.recipe,chance=best.chance,entries=entries,target=target} end
        crafts=crafts+1/best.pointsPerCraft
        stage.to=skill+1
    end
    if stage then stage.count=math.min(999,math.ceil(crafts-1e-9)) end
    return stage
end

function S.StartTraining(recipe,fast,target)
    local rank, cap = S.CurrentSkill(recipe.line)
    target = target or cap
    if not rank or not cap or type(target) ~= "number" or target <= rank or target > cap or target ~= math.floor(target) then return end
    local projects = S.Projects()
    local goal
    for _, g in ipairs(projects) do if g.trainingLine == recipe.line then goal = g; break end end
    if running and running.goal == goal then return end
    if not goal then goal = {}; projects[#projects+1] = goal end
    goal.trainingLine, goal.profession = recipe.line, recipe.profession
    goal.name, goal.targetRank, goal.fast = recipe.profession .. " training",target,fast == true
    goal.spellID,goal.milestone,goal.finishedSteps = recipe.spellID,nil,{}
    goal.visitedParts = nil
    S.MaterialPlansChanged()
    return goal
end

function S.RunningTraining(goal)
    if running and (not goal or goal == running.goal) then return running end
end

function S.TrainingAttempt(goal,rows,readOnly)
    local rank, cap = S.CurrentSkill(goal.trainingLine)
    if not rank or not cap then return nil,"Open your own profession to read its current skill." end
    local progress = ("Skill %d / %d · %s"):format(rank,goal.targetRank,goal.fast and "Fewest crafts" or "Lowest spend")
    if running and running.goal == goal then
        local stage=running.stage
        -- The bags already reflect spent reagents. Only completed crafts
        -- of the target (not its components) reduce the remaining plan.
        if running.done>0 and running.spellID==stage.recipe.spellID then
            local remaining={}
            for k,v in pairs(stage) do remaining[k]=v end
            remaining.count=stage.count-running.done
            stage=remaining
        end
        return stage.recipe,progress,stage
    end
    local preferred, milestone = goal.spellID, goal.milestone
    if milestone and rank >= milestone then
        if not readOnly then
            goal.finishedSteps = goal.finishedSteps or {}
            goal.finishedSteps[#goal.finishedSteps+1] = {spellID=preferred,name=goal.stepName,to=milestone}
            goal.spellID,goal.milestone,goal.visitedParts = nil,nil,nil
        end
        preferred, milestone = nil, nil
    end
    if rank >= goal.targetRank then return nil,"Training complete · Skill " .. rank end
    if rank >= cap then return nil,"Learn the next profession rank to continue." end
    rows = rows or S.Recipes()
    local entries=candidates(goal,rows)
    -- When working in another book the previous live difficulty can be the only estimate.
    if milestone and goal.stepChance then
        local found=false
        for _,entry in ipairs(entries) do if entry.recipe.spellID==preferred then found=true; break end end
        if not found then
        for _, r in ipairs(rows) do
            if r.spellID == preferred and r.known and not r.live then
                entries[#entries+1] = {recipe=r,chance=goal.stepChance}; break
            end
        end
        end
    end
    -- A saved milestone describes the previous plan, not a recipe lock.
    -- Keep a supplied subcraft chain intact. Otherwise use the best available
    -- skill-up before requesting materials for a recipe we can no longer make.
    local stocked
    if not goal.fast and not goal.preferAltStock then
        local current
        for _,entry in ipairs(entries) do
            if entry.recipe.spellID==preferred then current=entry end
            if not stocked and (entry.onHand or 0)>0 then stocked=entry end
        end
        if current and current.supplied then
            stocked=(current.onHand or 0)>0 and current or nil
        elseif stocked then
            preferred,milestone=stocked.recipe.spellID,nil
        end
    end
    local stage=forecast(entries,rank,math.min(cap,goal.targetRank),goal.fast,preferred,milestone)
    if stage and stocked and stage.recipe==stocked.recipe and stocked.onHand<stage.count then
        -- A partial batch has no reliable end rank. Re-evaluate after it
        -- finishes before projecting more purchases or reserving materials.
        stage.count,stage.limited=stocked.onHand,true
    end
    if not stage then return nil,progress .. " · Open the profession to check its recipes or learn another skill-up." end
    -- Older saved goals recorded a completed step for each landmark, including
    -- steps still being worked on with the same recipe.
    local history=not readOnly and goal.finishedSteps
    while history and #history>0 do
        local last=history[#history]
        if last.spellID and last.spellID~=stage.recipe.spellID or last.name~=stage.recipe.name then break end
        history[#history]=nil
    end
    return stage.recipe,progress,stage
end

function S.FollowingStep(goal,stage)
    if not stage.limited and stage.to<stage.target then return forecast(stage.entries,stage.to,stage.target,goal.fast) end
end

-- Publish the very same stages shown in In Progress. Spend the shared inventory
-- on every project's next step before projecting any later step.
local function collectDemand(includeLater,previous)
    local result={version=1,projects={},bagCounts={}}
    local projects=S.Projects()
    if #projects==0 then return result end
    local wanted={}
    for _,goal in ipairs(projects) do
        if not goal.trainingLine and goal.spellID then wanted[goal.spellID]=true end
    end
    local rows,bySpell=S.Recipes(wanted),{}
    for _,recipe in ipairs(rows) do bySpell[recipe.spellID]=recipe end
    local planMaterials=S.ProjectMaterialPlanner(rows)
    local work={}
    for _,goal in ipairs(projects) do
        local recipe,stage,count
        local key=goal.trainingLine and ("training:"..goal.trainingLine)
            or ("craft:"..tostring(goal.spellID)..":"..tostring(goal.recipientGUID or ""))
        local entry={name=goal.name,line=goal.trainingLine,target=goal.targetRank or goal.count,
            fast=goal.fast,preferAltStock=goal.preferAltStock==true,stages={}}
        local complete
        if goal.trainingLine then
            local rank=S.CurrentSkill(goal.trainingLine)
            complete=rank and rank>=goal.targetRank
            local reason
            recipe,reason,stage=S.TrainingAttempt(goal,rows,true)
            count=stage and stage.count
        else
            recipe,count=bySpell[goal.spellID],goal.count
        end
        if recipe and count then
            result.projects[key]=entry
            work[#work+1]={goal=goal,recipe=recipe,count=count,stage=stage,entry=entry}
        elseif not complete then
            -- Preserve a previously readable project through a missing book or
            -- transient login read. Its original observation time stays intact.
            local prior=previous and previous.projects[key]
            if prior and prior.target==entry.target and prior.fast==entry.fast and prior.preferAltStock==entry.preferAltStock then
                entry.stages=prior.stages
                entry.at=prior.at or previous.at
            end
            entry.unavailable=true
            result.projects[key]=entry
        end
    end
    while #work>0 do
        local later={}
        for _,w in ipairs(work) do
            local plan=planMaterials(w.recipe,w.count,w.goal.preferAltStock==true,w.goal.trainingLine)
            local part={recipe=w.recipe.name,to=w.stage and w.stage.to,materials={}}
            for id,n in pairs(plan.bagUsed or {}) do
                part.materials[id]={have=n,need=n,shortfall=0}
            end
            for _,m in ipairs(plan.missing or {}) do
                local item=part.materials[m.itemID] or {have=0,need=0,shortfall=0}
                item.need=item.need+m.count
                item.shortfall=item.shortfall+m.count
                part.materials[m.itemID]=item
            end
            if #plan.issues>0 then part.partial=true end
            for id in pairs(part.materials) do
                local counter=C_Item and C_Item.GetItemCount or GetItemCount
                if result.bagCounts[id]==nil and counter then result.bagCounts[id]=counter(id,false,false,false) end
            end
            w.entry.stages[#w.entry.stages+1]=part
            if w.stage and w.stage.limited then w.entry.partial=true end
            if includeLater and w.stage and w.stage.to<w.stage.target then
                local following=S.FollowingStep(w.goal,w.stage)
                if following and following.to>w.stage.to then
                    w.recipe,w.count,w.stage=following.recipe,following.count,following
                    later[#later+1]=w
                else
                    w.entry.partial=true
                end
            end
        end
        work=later
    end
    return result
end

local function materialReservations()
    local reserves={}
    for _,project in pairs(collectDemand(false).projects) do
        local step=project.stages[1]
        for id,item in pairs(step and step.materials or {}) do
            if item.have>0 then
                local reserve=reserves[id]
                if reserve then
                    reserve.quantity=reserve.quantity+item.have
                    if reserve.project~=project.name then reserve.project=nil end
                else
                    reserves[id]={quantity=item.have,project=project.name}
                end
            end
        end
    end
    return reserves
end

local function publishDemand()
    local guid=UnitGUID and UnitGUID("player")
    if not guid then return end
    ProfessionStewardDemandDB=ProfessionStewardDemandDB or {}
    local prior=ProfessionStewardDemandDB[guid]
    local hadProjects=prior and prior.projects and next(prior.projects)~=nil
    local record=collectDemand(true,prior)
    record.at=time()
    ProfessionStewardDemandDB[guid]=record
    -- Lightweight bank characters can run Bag Steward alone. Mirror these
    -- observations into its own account-wide saved data while both are loaded.
    local bank=BagSteward and BagSteward.BankPlanner
    if bank and bank.RecordProjectDemand then
        bank.RecordProjectDemand(guid,record,next(record.projects)~=nil or hadProjects)
    end
    return record
end

ProfessionStewardAPI = {
    GetMaterialReservations=materialReservations,
    GetMaterialDemand=function(guid)
        return ProfessionStewardDemandDB and ProfessionStewardDemandDB[guid]
    end,
    OnMaterialPlansChanged=S.OnMaterialPlansChanged,
}

local queued,dirty,ready=false,false,false
local function flushDemand()
    queued=false
    if ready and dirty then
        dirty=false
        publishDemand()
    end
end
local function queueDemand()
    dirty=true
    if not ready or queued then return end
    queued=true
    if C_Timer and C_Timer.After then C_Timer.After(0.2,flushDemand) else flushDemand() end
end

S.OnMaterialPlansChanged(queueDemand)
if CreateFrame then
    local events=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_LOGIN","PLAYER_LOGOUT","PLAYER_ENTERING_WORLD","BAG_UPDATE_DELAYED",
        "SKILL_LINES_CHANGED","TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_DATA_SOURCE_CHANGED","NEW_RECIPE_LEARNED"}) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent",function(_,event)
        if event=="PLAYER_LOGOUT" then flushDemand(); return end
        if event=="PLAYER_LOGIN" or event=="PLAYER_ENTERING_WORLD" then ready=true end
        if ready then queueDemand() end
    end)
    if IsLoggedIn and IsLoggedIn() then ready=true; queueDemand() end
end

function S.RememberTrainingStep(goal,stage)
    if stage.limited then
        goal.spellID,goal.stepName,goal.milestone,goal.stepChance=nil,nil,nil,nil
        goal.visitedParts=nil
        return
    end
    goal.spellID,goal.stepName,goal.milestone,goal.stepChance = stage.recipe.spellID,stage.recipe.name,stage.to,stage.chance
end

function S.BeginTrainingBatch(goal,stage,step,count,rows)
    local following = S.FollowingStep(goal,stage,rows)
    local keep = 0
    if following and following.recipe.spellID ~= step.recipe.spellID then
        local nextPlan = S.Plan(following.recipe,following.count,goal.preferAltStock == true,rows)
        for _, dependency in ipairs(nextPlan.steps) do
            if dependency.recipe.spellID == step.recipe.spellID then keep = math.min(count,dependency.count); break end
        end
    end
    running = {goal=goal,stage=stage,spellID=step.recipe.spellID,name=step.recipe.name,total=count,done=0,keep=keep}
end

function S.StopTrainingBatch()
    if running then
        if running.cast then finishing = running end
        running = nil
        local stop = C_TradeSkillUI.StopRecipeRepeat or StopTradeSkillRepeat
        if stop then stop() end
    end
end

function S.CheckTrainingBatch()
    if not running then return end
    local rank = S.CurrentSkill(running.goal.trainingLine)
    if rank and rank >= running.stage.to and running.done >= running.keep then S.StopTrainingBatch() end
end

function S.TrainingCastStarted(unit,cast,spellID)
    if unit ~= "player" or (issecretvalue and (issecretvalue(cast) or issecretvalue(spellID))) then return end
    if running and running.spellID == spellID then running.cast = cast end
end

function S.TrainingCraft(spellID,cast)
    if finishing and cast and finishing.cast == cast and finishing.spellID == spellID then
        local goal = finishing.goal
        finishing = nil
        return goal
    end
    if not running or spellID ~= running.spellID then return end
    local goal = running.goal
    running.cast = nil
    running.done = running.done + 1
    if running.done >= running.total then running = nil else S.CheckTrainingBatch() end
    return goal
end

function S.TrainingInterrupted(unit,cast,spellID)
    if unit ~= "player" or (issecretvalue and (issecretvalue(cast) or issecretvalue(spellID))) then return end
    if finishing and cast and finishing.cast == cast then finishing = nil; return end
    if running and spellID == running.spellID and (not cast or not running.cast or cast == running.cast) then
        running = nil
    end
end
