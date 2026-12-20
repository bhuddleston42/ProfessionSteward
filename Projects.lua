local addonName, S = ...

local materialListeners = {}
function S.OnMaterialPlansChanged(callback)
    materialListeners[callback] = true
end

function S.MaterialPlansChanged()
    for callback in pairs(materialListeners) do callback() end
end

-- Each entry is a number of successful crafts, independent of the recipe's yield.
-- Intermediate progress comes from the next inventory read.
function S.Projects()
    if type(ProfessionStewardProjects) ~= "table" then ProfessionStewardProjects = {} end
    return ProfessionStewardProjects
end

function S.AddProject(recipe, count, recipient)
    if not recipe or type(recipe.spellID) ~= "number" then return nil end
    if not count or count < 1 or count > 999 or count ~= math.floor(count) then return nil end
    local projects = S.Projects()
    for _, goal in ipairs(projects) do
        if not goal.trainingLine and goal.spellID == recipe.spellID and goal.recipientGUID == (recipient and recipient.guid) then
            goal.count = math.min(999, goal.count + count)
            S.MaterialPlansChanged()
            return goal
        end
    end
    local goal = { spellID = recipe.spellID, name = recipe.name, count = count,
        recipientGUID = recipient and recipient.guid, recipientName = recipient and recipient.name }
    projects[#projects + 1] = goal
    S.MaterialPlansChanged()
    return goal
end

local lastCast, batch
function S.RemoveProject(goal)
    if batch and batch.goal == goal then batch = nil end
    if S.RunningTraining(goal) then S.StopTrainingBatch() end
    for i, entry in ipairs(S.Projects()) do
        if entry == goal then
            table.remove(S.Projects(), i)
            S.MaterialPlansChanged()
            return true
        end
    end
end

function S.CraftStarted(unit, cast, spellID)
    if unit ~= "player" or (issecretvalue and (issecretvalue(cast) or issecretvalue(spellID))) then return end
    -- A repeat can reuse the last cast token. Deduplicate within one cast only.
    lastCast = nil
    S.TrainingCastStarted(unit,cast,spellID)
end

local function startBatch(goal, recipe, count)
    local inputs = {}
    for _,m in ipairs(recipe.reagents) do
        local input = inputs[m.itemID] or {before=S.CarriedCount(m.itemID), perCraft=0}
        input.perCraft = input.perCraft + m.count
        inputs[m.itemID] = input
    end
    return {goal=goal, recipe=recipe, count=count, inputs=inputs, before=S.CarriedCount(recipe.itemID),
        successes=0, credited=0}
end

local function credit(goal, count)
    goal.count = math.max(0,goal.count-count)
    if goal.count == 0 then S.RemoveProject(goal) else S.MaterialPlansChanged() end
    return goal
end

local function creditBatch(done)
    local run = batch
    local delta = done-run.credited
    if delta <= 0 then return end
    run.credited = done
    if done >= run.count or delta >= run.goal.count then batch = nil end
    return credit(run.goal,delta)
end

-- A repeated craft can deliver several sets of products in one bag refresh.
-- Require a matching cast plus both output growth and consumption of every
-- fixed input. Never count items owned before this click or a mail delivery.
function S.ReconcileBatch()
    local run = batch
    if not run or run.successes == 0 or not next(run.inputs) then return end
    local gained = S.CarriedCount(run.recipe.itemID)-run.before
    local done = math.min(run.count,math.floor(gained/run.recipe.yield))
    for id, input in pairs(run.inputs) do
        done = math.min(done,math.floor((input.before-S.CarriedCount(id))/input.perCraft))
    end
    return creditBatch(done)
end

function S.CancelCraft(unit,cast,spellID)
    if unit == "player" and batch and not (issecretvalue and issecretvalue(spellID))
        and batch.recipe.spellID == spellID then batch = nil end
    S.TrainingInterrupted(unit,cast,spellID)
end

local dispatching, blocked
function S.CraftBlocked(addon)
    if dispatching and addon == addonName then blocked = true end
end

function S.RecordCraft(unit, cast, spellID)
    if unit ~= "player" or type(spellID) ~= "number" then return end
    if issecretvalue and (issecretvalue(spellID) or issecretvalue(cast)) then return end
    if cast and lastCast == cast then return end
    local target
    local training = S.TrainingCraft(spellID,cast)
    if training then lastCast = cast; return training end
    for _, goal in ipairs(S.Projects()) do
        if not goal.trainingLine and goal.spellID == spellID then
            target = target or goal
            if batch and batch.goal == goal then target = goal; break end
        end
    end
    if not target then return end
    lastCast = cast
    if batch and target == batch.goal then
        batch.successes = batch.successes + 1
        return creditBatch(batch.successes)
    end
    return credit(target,1)
end

local function professionOpen(ts, recipe)
    if ts.IsTradeSkillLinked and ts.IsTradeSkillLinked() then return false end
    if ts.IsTradeSkillGuild and ts.IsTradeSkillGuild() then return false end
    local info = ts.GetBaseProfessionInfo and ts.GetBaseProfessionInfo()
    return info and ((recipe.line and (info.professionID == recipe.line or info.parentProfessionID == recipe.line
        or info.skillLineID == recipe.line)) or (recipe.profession and info.professionName == recipe.profession)
        or (recipe.line == 186 and (info.professionID == 1850 or info.professionName == "Smelting")))
end

local function availableCrafts(step,goal)
    local available = tonumber(C_TradeSkillUI.GetCraftableCount(step.recipe.spellID)) or 0
    if goal.trainingLine and not (C_TradeSkillUI.StopRecipeRepeat or StopTradeSkillRepeat) then
        available = math.min(1,available)
    end
    return math.min(step.ready,available)
end

function S.NextStepLabel(step, goal)
    local r = step.recipe
    if not (C_TradeSkillUI and professionOpen(C_TradeSkillUI, r)) then
        return "Next: Open " .. (r.line == 186 and "Smelting" or r.profession)
    end
    local count = availableCrafts(step,goal)
    if count == 0 then return nil end
    return ("Next: %s × %d"):format(r.name, count), count
end

-- Stay in the current book while it has work. Only open another profession
-- if its next craft has all its inputs in the bags.
function S.NextProjectStep(plan, goal)
    local other
    for _,step in ipairs(plan.steps) do
        if step.ready > 0 and not step.recipe.manual then
            local label,count = S.NextStepLabel(step,goal)
            if count then return step,label,count end
            if label and not other then other = step end
        end
    end
    if other then return other,S.NextStepLabel(other,goal) end
end

function S.TrainingNeedsBook(goal)
    local rank, cap = S.CurrentSkill(goal.trainingLine)
    return (not rank or (rank < goal.targetRank and rank < (cap or goal.targetRank)))
        and C_TradeSkillUI and not professionOpen(C_TradeSkillUI,{line=goal.trainingLine,profession=goal.profession})
end

function S.OpenBook(line, name, browsing)
    if InCombatLockdown and InCombatLockdown() then return "Finish combat to open a profession." end
    local ts = C_TradeSkillUI
    if ts and ts.OpenTradeSkill and line then
        local ok, opened = pcall(ts.OpenTradeSkill, line)
        if ok and opened ~= false then return "",line end
    end
    return "Open " .. (line == 186 and "Smelting" or name) .. " from your spellbook" ..
        (browsing and "." or ", then choose Next.")
end

-- Resolve the next available operation again on click. A bag update may
-- have changed it since the player saw the button.
function S.WorkStep(goal, recipe, selectedID, useAlts)
    local ts = C_TradeSkillUI
    if not ts or not ts.GetRecipeInfo or not ts.GetCraftableCount or not ts.CraftRecipe then
        return "Open your profession window to craft."
    end
    if InCombatLockdown and InCombatLockdown() then return "Finish combat to craft." end
    local found
    for _, saved in ipairs(S.Projects()) do if saved == goal then found = true; break end end
    if not found then return "The crafting steps have changed." end
    if S.RunningTraining() then return "Finish or stop the current batch first." end
    local stage, rows
    if goal.trainingLine then
        rows = S.Recipes()
        local fresh, why
        fresh, why, stage = S.TrainingAttempt(goal,rows)
        if not fresh then return why end
        if fresh.spellID ~= recipe.spellID then return "The training recommendation changed. Review the next step." end
        recipe = fresh
        if stage.bagOnly then useAlts=false end
        S.RememberTrainingStep(goal,stage)
    elseif goal.spellID ~= recipe.spellID then return "The crafting steps have changed." end
    local plan = S.Plan(recipe, stage and stage.count or goal.count, useAlts, rows)
    local step = S.NextProjectStep(plan,goal)
    if step and step.recipe.spellID == selectedID then
        local r = step.recipe
        goal.visitedParts = goal.visitedParts or {}
        local seen
        for _,part in ipairs(goal.visitedParts) do
            if part.id == r.spellID then seen = true; break end
        end
        if not seen then
            goal.visitedParts[#goal.visitedParts+1] = {id=r.spellID,name=r.name}
        end
        if not professionOpen(ts, r) then
            return S.OpenBook(r.line,r.profession)
        end
        local info = ts.GetRecipeInfo(r.spellID)
        if not info or not info.learned then return "Learn " .. r.name .. " before crafting it." end
        local count = availableCrafts(step,goal)
        if count < 1 then return "Check the materials, tools and crafting station for " .. r.name .. "." end
        if r.manual or not r.itemID then return "Use the profession window to choose reagents or a target for this recipe." end
        if stage then S.BeginTrainingBatch(goal,stage,step,count,rows) end
        if not stage and selectedID == goal.spellID then batch = startBatch(goal,r,count) end
        dispatching,blocked = true,false
        local ok, result = pcall(ts.CraftRecipe, r.spellID, count)
        dispatching = false
        if blocked or not ok or result == false then
            S.CancelCraft("player",nil,r.spellID)
            if blocked then return "WoW blocked this craft. Use the original window to make " .. r.name .. "." end
            return "The game could not start this craft. Retry the current step."
        end
        return ("Making %s × %d."):format(r.name,count)
    end
    return "That step is already covered. Review the updated plan."
end
