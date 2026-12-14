local _, S = ...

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

function S.RemoveProject(goal)
    if S.RunningTraining(goal) then S.StopTrainingBatch() end
    for i, entry in ipairs(S.Projects()) do
        if entry == goal then
            table.remove(S.Projects(), i)
            S.MaterialPlansChanged()
            return true
        end
    end
end

local lastCast, activeGoal, requested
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
            if activeGoal == goal then target = goal; break end
        end
    end
    if not target then return end
    lastCast = cast
    target.count = target.count - 1
    if target == activeGoal then
        requested = requested - 1
        if requested <= 0 or target.count <= 0 then activeGoal = nil end
    end
    if target.count <= 0 then S.RemoveProject(target) else S.MaterialPlansChanged() end
    return target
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
    return math.min(step.count,available)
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
        if ok and opened ~= false then return browsing and "" or "Choose Next once the profession opens." end
    end
    return "Open " .. (line == 186 and "Smelting" or name) .. " from your spellbook" ..
        (browsing and "." or ", then choose Next.")
end

-- Resolve the first unfinished operation again on click. A bag update may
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
        S.RememberTrainingStep(goal,stage)
    elseif goal.spellID ~= recipe.spellID then return "The crafting steps have changed." end
    local plan = S.Plan(recipe, stage and stage.count or goal.count, useAlts, rows)
    local step = plan.steps[1]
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
        local ok, result = pcall(ts.CraftRecipe, r.spellID, count)
        if not ok or result == false then
            if stage then S.TrainingInterrupted("player",nil,r.spellID) end
            return "The game could not start this craft."
        end
        if not stage and selectedID == goal.spellID then activeGoal, requested = goal, count end
        return ("Making %s × %d."):format(r.name,count)
    end
    return "That step is already covered. Review the updated plan."
end
