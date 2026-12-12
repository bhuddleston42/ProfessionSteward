local _, S = ...
local running, finishing

local function candidates(goal,rows)
    local entries={}
    for _, entry in ipairs(S.Training(goal.trainingLine,rows,goal.fast,goal.preferAltStock ~= false)) do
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
    return goal
end

function S.RunningTraining(goal)
    if running and (not goal or goal == running.goal) then return running end
end

function S.TrainingAttempt(goal,rows)
    local rank, cap = S.CurrentSkill(goal.trainingLine)
    if not rank or not cap then return nil,"Open your own profession to read its current skill." end
    local progress = ("Skill %d / %d · %s"):format(rank,goal.targetRank,goal.fast and "Fewest crafts" or "Lowest spend")
    if running and running.goal == goal then return running.stage.recipe,progress,running.stage end
    if goal.milestone and rank >= goal.milestone then
        goal.finishedSteps = goal.finishedSteps or {}
        goal.finishedSteps[#goal.finishedSteps+1] = {spellID=goal.spellID,name=goal.stepName,to=goal.milestone}
        goal.spellID,goal.milestone,goal.visitedParts = nil,nil,nil
    end
    if rank >= goal.targetRank then return nil,"Training complete · Skill " .. rank end
    if rank >= cap then return nil,"Learn the next profession rank to continue." end
    rows = rows or S.Recipes()
    local entries=candidates(goal,rows)
    -- When working in another book the previous live difficulty can be the only estimate.
    if goal.milestone and goal.stepChance then
        local found=false
        for _,entry in ipairs(entries) do if entry.recipe.spellID==goal.spellID then found=true; break end end
        if not found then
        for _, r in ipairs(rows) do
            if r.spellID == goal.spellID and r.known and not r.live then
                entries[#entries+1] = {recipe=r,chance=goal.stepChance}; break
            end
        end
        end
    end
    local stage=forecast(entries,rank,math.min(cap,goal.targetRank),goal.fast,goal.spellID,goal.milestone)
    if not stage then return nil,progress .. " · Open the profession to check its recipes or learn another skill-up." end
    -- Older saved goals recorded a completed step for each landmark, including
    -- steps still being worked on with the same recipe.
    local history=goal.finishedSteps
    while history and #history>0 do
        local last=history[#history]
        if last.spellID and last.spellID~=stage.recipe.spellID or last.name~=stage.recipe.name then break end
        history[#history]=nil
    end
    return stage.recipe,progress,stage
end

function S.FollowingStep(goal,stage)
    if stage.to<stage.target then return forecast(stage.entries,stage.to,stage.target,goal.fast) end
end

function S.RememberTrainingStep(goal,stage)
    goal.spellID,goal.stepName,goal.milestone,goal.stepChance = stage.recipe.spellID,stage.recipe.name,stage.to,stage.chance
end

function S.BeginTrainingBatch(goal,stage,step,count,rows)
    local following = S.FollowingStep(goal,stage,rows)
    local keep = 0
    if following and following.recipe.spellID ~= step.recipe.spellID then
        local nextPlan = S.Plan(following.recipe,following.count,goal.preferAltStock ~= false,rows)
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
