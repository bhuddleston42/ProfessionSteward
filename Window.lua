local addonName, S = ...
local A = S.Appearance
local tabs = { "Craft", "Skill up", "Help alts", "In Progress" }
local V = { tab = "Craft", query = "", page = 1, rows = {}, widgets = {} }
local MAX_ROWS = 8
local gold = { 1, .82, .38 }
local pale = { .86, .9, .95 }
local muted = { .66, .73, .80 }
local mint = { .48, .92, .78 }

local difficultyColors = {
    [0] = { 1, .5, .25 }, { 1, 1, 0 }, { .25, .9, .25 }, { .6, .6, .6 },
}

local function recipeColor(recipe)
    if not recipe or not recipe.known then return pale end
    local live = recipe.live and recipe.live.relativeDifficulty
    if difficultyColors[live] then return difficultyColors[live] end
    local t, skill = recipe.thresholds, recipe.skill
    if type(skill) ~= "number" or type(t) ~= "table" or type(t[2]) ~= "number"
        or type(t[3]) ~= "number" or type(t[4]) ~= "number"
        or t[2] > t[3] or t[3] > t[4] or t[4] <= 0 then return pale end
    return difficultyColors[skill < t[2] and 0 or skill < t[3] and 1 or skill < t[4] and 2 or 3]
end

local function label(parent, font, text, x, y, width, color)
    local t = A.Text(parent, font)
    t:SetPoint("TOPLEFT", x, y)
    t:SetWidth(width)
    t:SetJustifyH("LEFT")
    t:SetTextColor(unpack(color or pale))
    t:SetText(text)
    return t
end

local button = A.Button

local function money(n)
    if not n then return "price unknown" end
    n = math.ceil(n)
    local g, s, c = math.floor(n / 10000), math.floor(n / 100) % 100, n % 100
    if g > 0 then return ("%dg %ds %dc"):format(g, s, c) end
    if s > 0 then return ("%ds %dc"):format(s, c) end
    return c .. "c"
end

S.FormatMoney=money

local function profitText(estimate)
    if not estimate then return "Profit unknown" end
    if estimate.profit<0 then return "|cffff957dLoss " .. money(-estimate.profit) .. "|r" end
    if estimate.profit==0 then return "Break even" end
    return "|cff80e9acProfit " .. money(estimate.profit) .. "|r"
end

local redraw, detail, changeTab
local function message(text)
    V.status:SetText(text or "")
end

-- The detail column measures wrapped labels and scrolls long plans and reviews.
local function widget(kind)
    V.used[kind] = (V.used[kind] or 0) + 1
    local pool = V.widgets[kind]
    if not pool then pool = {}; V.widgets[kind] = pool end
    local i = V.used[kind]
    if not pool[i] then
        if kind == "action" or kind=="primary" then
            pool[i] = button(V.content,"",408,nil,kind=="primary")
        else
            pool[i] = label(V.content, kind == "heading" and "GameFontNormalLarge" or "GameFontHighlight", "", 0, 0, 426)
            pool[i]:SetWordWrap(true)
        end
    end
    local w = pool[i]
    if kind=="line" or kind=="heading" then w:SetWidth(V.detailWidth) end
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", 3, -V.y)
    w:Show()
    return w
end

local function line(text, heading, color)
    local w = widget(heading and "heading" or "line")
    w:SetTextColor(unpack(color or (heading and gold or pale)))
    w:SetText(text or "")
    V.y = V.y + math.max(15, w:GetStringHeight()) + (heading and 10 or 6)
end

local function action(text, fn, primary, alongside, onAll)
    local b = widget(primary and "primary" or "action")
    b:SetText(text)
    b:SetScript("OnClick", fn)
    b:SetSize(primary and V.detailWidth or math.min(250,V.detailWidth), primary and 33 or 25)
    if alongside and V.detailWidth >= 270 then
        local width = math.floor((V.detailWidth-6)/2)
        b:SetWidth(width)
        local all = widget("action")
        all:ClearAllPoints()
        all:SetPoint("TOPLEFT",b,"TOPRIGHT",6,0)
        all:SetSize(V.detailWidth-width-6,33)
        all:SetText(alongside)
        all:SetScript("OnClick",onAll)
    end
    V.y = V.y + (primary and 42 or 31)
    if alongside and V.detailWidth < 270 then action(alongside,onAll) end
end

-- A plan only tests the requested quantity and may include intermediate crafts.
-- Count direct crafts independently, including repeated slots for the same item.
local function capacity(r)
    local materials, byID = {}, {}
    for _,m in ipairs(r.reagents or {}) do
        local item = byID[m.itemID]
        if not item then
            item = {itemID=m.itemID,name=m.name,count=0,held=S.CarriedCount(m.itemID)}
            byID[m.itemID] = item
            materials[#materials+1] = item
        end
        item.count = item.count + m.count
    end
    local result = {materials=materials}
    if not r.known or r.manual or not r.itemID or #materials==0 then return result end
    local limit = math.huge
    for _,m in ipairs(materials) do
        limit = math.min(limit,math.floor(m.held/m.count))
    end
    result.stock = limit
    if C_TradeSkillUI and C_TradeSkillUI.GetCraftableCount then
        local label, n = S.NextStepLabel({recipe=r,ready=limit},{})
        -- An unopened book can only promise materials, not permission to craft.
        if n or not label then result.ready = n or 0 end
    end
    return result
end

local function setRows()
    if V.cached then
        V.list = {}
        local query = V.query:lower()
        for _, row in ipairs(V.cached) do
            if query == "" or row.search:find(query, 1, true) then
                if V.tab~="Craft" or not V.readyOnly or (capacity(row.recipe).ready or 0)>0 then
                    V.list[#V.list+1] = row
                end
            end
        end
        return
    end
    local rows, hint = {}, nil
    local function add(id, title, subtitle, data, recipe)
        rows[#rows + 1] = { id = id, title = title, subtitle = subtitle, data = data, recipe = recipe,
            search = (title .. " " .. (subtitle or "") .. " " .. (data.detail or "")):lower() }
    end
    if V.tab == "Craft" then
        local recipes = S.Recipes(V.catalogue)
        V.recipeRows = recipes
        for _, r in ipairs(recipes) do
            if not V.line or r.line==V.line then
                add(r.spellID, r.name, r.profession .. (r.known and "" or " · Unlearned"), r, r)
            end
        end
        hint = V.readyOnly and "Nothing ready to craft from your bags." or "Choose a profession to see its recipes."
    elseif V.tab == "In Progress" then
        local byID, wanted = {}, {}
        local projects = S.Projects()
        for _, g in ipairs(projects) do
            if not g.trainingLine and g.spellID then wanted[g.spellID]=true end
        end
        V.recipeRows = #projects>0 and S.Recipes(wanted) or {}
        for _, r in ipairs(V.recipeRows) do byID[r.spellID] = r end
        for _, g in ipairs(projects) do
            local subtitle = g.trainingLine and ("Train to skill " .. g.targetRank)
                or (g.count .. (g.count == 1 and " craft left" or " crafts left") .. (g.recipientName and " · " .. g.recipientName or ""))
            add(g, g.name, subtitle, g, byID[g.spellID])
        end
        hint = "Choose a recipe to start crafting."
    elseif V.tab == "Skill up" then
        V.activeTraining = nil
        if V.line then
            for _, goal in ipairs(S.Projects()) do
                if goal.trainingLine == V.line then V.activeTraining = goal; break end
            end
            if not V.activeTraining then
                V.recipeRows = S.Recipes()
                for _, entry in ipairs(S.Training(V.line,V.recipeRows,V.fast)) do
                    local r = entry.recipe
                    if r.line == V.line and r.known and r.cap and r.itemID and not r.manual then
                        add(r.spellID,r.name,r.profession,entry,r)
                        break
                    end
                end
            end
        end
    else
        local advice, why
        if V.altTraining then advice, why = S.AltReadiness(S.Recipes(true))
        else advice, why = S.AltCrafts(S.Recipes()) end
        for _, entry in ipairs(advice) do
            local key = table.concat({entry.guid or entry.name or "", tostring(entry.spellID or entry.itemID or ""), entry.title}, "/")
            add(key, entry.title, entry.name or "", entry, entry.recipe)
        end
        hint = why
    end
    V.cached, V.hint = rows, hint
    setRows()
end

local function addGoal(recipe, n, recipient)
    local goal = S.AddProject(recipe, n, recipient)
    if goal then changeTab("In Progress", goal) end
end

local function qty()
    local n = tonumber(V.qty:GetText())
    if n and n == math.floor(n) and n >= 1 and n <= 999 then return n end
    message("Enter a craft count from 1 to 999.")
end

local function orderText(review)
    local kinds = { stock = "Request from ", shopping = "AH shopping by ", open = "", unassigned = "" }
    for _, l in ipairs(review.lines or {}) do
        line(("%d × %s  ·  %s%s"):format(l.quantity, l.name or ("Item " .. l.itemID), kinds[l.kind] or "", l.recipient or ""))
    end
end

local function coveredParts(plan, visited)
    local remaining, covered = {}, {}
    for _,part in ipairs(plan.steps) do remaining[part.recipe.spellID] = true end
    for _,part in ipairs(visited or {}) do
        if not remaining[part.id] then
            covered[#covered+1]=part
        end
    end
    return covered
end

local function craftSteps(plan,covered,currentStep)
    for i,part in ipairs(covered or {}) do
        line(("%d. %s · Covered"):format(i,part.name),false,muted)
    end
    for i,step in ipairs(plan.steps) do
        local r = step.recipe
        local current = step == currentStep
        line(("%d. %s × %d  ·  %s%s"):format((covered and #covered or 0)+i,r.name,step.count,r.line==186 and "Smelting" or r.profession,current and "  ·  Current" or ""),false,current and mint or pale)
    end
end

local function reserveNote(stage)
    if stage and stage.supplyCount and stage.supplyCount>stage.count then
        local spare=stage.supplyCount-stage.count
        line(("Includes materials for %d extra craft%s in case you miss skill-ups."):format(spare,spare==1 and "" or "s"),false,muted)
    end
end

local function projectBody(row)
    local goal, recipe = row.data, row.recipe
    local stage, rows = nil,V.recipeRows
    local useAlts = goal.preferAltStock == true
    if not goal.trainingLine then
        local left = ("%d craft%s left"):format(goal.count,goal.count==1 and "" or "s")
        if recipe and recipe.itemID then
            left = left .. ("  ·  %d in bags"):format(S.CarriedCount(recipe.itemID))
        end
        line(left, false, muted)
    end
    if goal.trainingLine then
        local progress
        recipe, progress, stage = S.TrainingAttempt(goal,rows)
        line(progress, false, muted)
        local rank = S.CurrentSkill(goal.trainingLine)
        if rank and goal.targetRank > 0 then
            V.progressTrack:Show()
            V.progressTrack:SetPoint("TOPLEFT",3,-V.y)
            V.progressFill:SetWidth(math.max(1,V.detailWidth*math.min(1,rank/goal.targetRank)))
            V.y = V.y+16
        end
    end
    if goal.recipientName then line("Craft for " .. goal.recipientName .. ".", false, mint) end
    if recipe then
        if stage and stage.bagOnly then useAlts=false end
        local plan = S.Plan(recipe, stage and stage.count or goal.count, useAlts,rows)
        local supplies = plan
        if stage and stage.supplyCount and stage.supplyCount>stage.count and #plan.missing>0 then
            supplies=S.Plan(recipe,stage.supplyCount,useAlts,rows)
        end
        if V.review and (#plan.missing==0 or V.review.spellID ~= recipe.spellID) then V.review=nil end
        if V.review then
            local review = S.MaterialReview(supplies.missing,useAlts)
            review.spellID = recipe.spellID
            V.review = review
            line("Get materials", true)
            reserveNote(stage)
            orderText(review)
            if #review.requests > 0 then action("Place reviewed orders", function()
                local currentStage
                if goal.trainingLine then
                    local fresh, progress
                    fresh, progress, currentStage = S.TrainingAttempt(goal)
                    if not fresh or fresh.spellID ~= recipe.spellID then
                        V.review = nil; redraw(); message("Training changed. Review the current materials."); return
                    end
                end
                local current = S.Plan(recipe, currentStage and (currentStage.supplyCount or currentStage.count) or goal.count, useAlts)
                local ok, why = S.PlaceMaterialOrders(review, current.missing)
                V.review = nil
                redraw()
                message(why or (ok and "Orders placed." or "Review the current shortages again."))
            end,true) end
            action("Save Auctionator shopping list", function()
                local current = S.Plan(recipe, stage and (stage.supplyCount or stage.count) or goal.count, useAlts)
                local ok, why = S.SaveShoppingList(current.missing)
                message(why or (ok and "Shopping list saved." or "Shopping list unavailable."))
            end)
            action("Back to steps", function() V.review = nil; detail(row) end)
            return
        end
        local sameStep = not stage or goal.spellID==recipe.spellID
        local covered = coveredParts(plan, sameStep and goal.visitedParts)
        local run = S.RunningTraining(goal)
        local step, nextAction, readyCount
        if recipe.known then step,nextAction,readyCount=S.NextProjectStep(plan,goal) end
        local function reviewMaterials()
            V.review = {spellID=recipe.spellID}
            V.scroll:SetVerticalScroll(0)
            detail(row)
        end
        if stage then
            local number = #(goal.finishedSteps or {})+1
            if stage.limited then
                line(("Step %d · %s"):format(number,recipe.name),true)
                line("Use materials on hand, then check the next skill-up.")
            else
                line(("Step %d · Reach skill %d"):format(number,stage.to),true)
                line(("About %d craft%s of %s"):format(stage.count,stage.count==1 and "" or "s",recipe.name))
            end
            if readyCount and step.recipe.spellID==recipe.spellID then
                nextAction = ("Make %d now"):format(readyCount)
            end
        elseif step and #plan.steps>1 then
            for i,part in ipairs(plan.steps) do
                if part==step then line(("Step %d of %d"):format(#covered+i,#covered+#plan.steps),false,muted) end
            end
        end
        if run then
            line(("Making %s · %d of %d"):format(run.name,run.done,run.total),false,mint)
            action("Stop batch",function() S.StopTrainingBatch(); redraw() end)
        elseif nextAction then
            action(nextAction, function()
                local why,opened = S.WorkStep(goal, recipe, step.recipe.spellID, useAlts)
                V.nextLine=opened
                redraw()
                message(S.RunningTraining(goal) and "" or why)
            end,true)
        elseif recipe.known and #plan.steps>0 then
            if #plan.missing>0 then
                if stage and not goal.fast then
                    for _,other in ipairs(rows) do
                        if other.line==goal.trainingLine and S.NoSkillUps(other) then
                            local ready=capacity(other).ready
                            if ready and ready>0 then
                                line(("%s · %d ready, no skill-ups"):format(other.name,ready),false,muted)
                                break
                            end
                        end
                    end
                end
                action("Get materials",reviewMaterials,true)
            else
                line("Your profession shows 0 craftable. Check the recipe for a required tool, station or cooldown.",false,gold)
            end
        end
        if not recipe.known then
            line("Learn " .. recipe.name .. (recipe.requiredSkill and (" at " .. recipe.profession .. " " .. recipe.requiredSkill) or "") .. ".", false, gold)
            if recipe.skill and recipe.requiredSkill and recipe.skill < recipe.requiredSkill then
                action("Find " .. recipe.profession .. " skill-ups", function()
                    changeTab("Skill up")
                    V.query = recipe.profession
                    V.search:SetText(V.query)
                    V.selected = nil
                    redraw()
                end)
            end
        end
        if #plan.steps + #covered > 1 then
            craftSteps(plan,covered,step)
        end
        for _, issue in ipairs(plan.issues or {}) do if type(issue) == "string" then line(issue, false, gold) end end
        if #plan.missing > 0 then
            reserveNote(stage)
            for _,m in ipairs(supplies.missing) do
                local reason = #plan.steps>1 and (" for " .. m.forRecipes) or ""
                line(("Need %d × %s%s"):format(m.count,m.name or ("Item " .. m.itemID),reason),false,muted)
            end
            if nextAction or run or not recipe.known then action("Get materials",reviewMaterials) end
        end
        if not goal.trainingLine and V.optionsGoal==goal then
            local carried={}
            for id,count in pairs(plan.bagUsed) do
                local name=C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
                    or GetItemInfo and GetItemInfo(id) or ("Item " .. id)
                carried[#carried+1]=("%d × %s"):format(count,name)
            end
            table.sort(carried)
            if #carried>0 then line("Using from bags · " .. table.concat(carried,", "),false,muted) end
        end
    elseif goal.trainingLine then
        V.review=nil
        if S.TrainingNeedsBook(goal) then
            action("Next: Open " .. goal.profession,function()
                local why,opened=S.OpenBook(goal.trainingLine,goal.profession)
                V.nextLine=opened
                message(why)
            end,true)
        end
    elseif not goal.trainingLine then
        line("Open the profession that teaches this recipe to refresh its materials.")
    end
    V.y = V.y + 8
    action(V.optionsGoal == goal and "Fewer options" or "More options",function()
        V.optionsGoal = V.optionsGoal ~= goal and goal or nil
        detail(row)
    end)
    if not goal.trainingLine and recipe and recipe.itemID and S.CarriedCount(recipe.itemID)>=goal.count*recipe.yield then
        action("Mark complete",function()
            S.RemoveProject(goal)
            V.completed,V.selected,V.cached,V.review=goal,nil,nil,nil
            redraw()
        end)
    end
    if stage and V.optionsGoal==goal then
        local following = S.FollowingStep(goal,stage,rows)
        if following then line(("Up next · %s to skill %d"):format(following.recipe.name,following.to),false,muted) end
    end
    local history = goal.finishedSteps or {}
    if #history > 0 and V.optionsGoal==goal then
        action((V.historyGoal == goal and "Hide completed steps" or "Completed steps") .. " (" .. #history .. ")",function()
            V.historyGoal = V.historyGoal ~= goal and goal or nil
            detail(row)
        end)
        if V.historyGoal == goal then
            for i,done in ipairs(history) do line(("Step %d · %s · Reached %d"):format(i,done.name,done.to),false,muted) end
        end
    end
    if V.optionsGoal == goal then
        action(goal.preferAltStock and "Use alt stock first: On" or "Use alt stock first: Off", function()
            goal.preferAltStock = not goal.preferAltStock
            S.MaterialPlansChanged()
            detail(row)
        end)

    end
end

local function trainingMaterials(stage)
    reserveNote(stage)
    for _,m in ipairs(capacity(stage.recipe).materials) do
        local name=m.name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(m.itemID))
        local need=m.count*(stage.supplyCount or stage.count)
        line(("%s  ·  %d in bags  /  %d planned"):format(name or ("Item "..m.itemID),m.held,need),
            false,m.held>=need and mint or gold)
    end
end

local function skillBody(row)
    local active = V.activeTraining
    if active then
        line(active.name,true,pale)
        local _,progress,stage = S.TrainingAttempt(active,nil,true)
        line(progress,false,muted)
        if stage then
            if stage.limited then
                line(("Make %d now · %s"):format(stage.count,stage.recipe.name),true,pale)
            else
                line(("About %d craft%s of %s"):format(stage.count,stage.count==1 and "" or "s",stage.recipe.name))
            end
            trainingMaterials(stage)
        end
        action("Continue " .. active.profession .. " training",function() changeTab("In Progress",active) end,true)
        return
    end
    if not row then
        if not V.line then
            line("Open a profession to plan its training.")
        else
            local rank, cap = S.CurrentSkill(V.line)
            line(rank and cap and rank>=cap and "Learn the next profession rank to continue."
                or "No known recipe can raise this profession right now.")
        end
        return
    end
    local r = row.recipe
    line(r.profession .. " training",true,pale)
    local rank, cap = S.CurrentSkill(r.line)
    local target = tonumber(V.qty:GetText())
    if not (rank and cap and target and target>rank and target<=cap and target==math.floor(target)) then
        line("Choose a target above your current skill and within your trained rank.")
        return
    end
    local _, _, stage = S.TrainingAttempt({
        trainingLine=r.line, targetRank=target, fast=V.fast, spellID=r.spellID
    },V.recipeRows,true)
    if not stage then line("No skill-up plan is available for that target."); return end
    line(("Skill %d  ·  Target %d"):format(rank,target),false,muted)
    if stage.limited then
        line(("Make %d now · %s"):format(stage.count,stage.recipe.name),true,pale)
        line("The next recipe depends on your skill and remaining materials.")
    else
        line(("First step · Reach skill %d"):format(stage.to),true,pale)
        line(("About %d craft%s of %s"):format(stage.count,stage.count==1 and "" or "s",stage.recipe.name))
    end
    trainingMaterials(stage)
    action("Start " .. r.profession .. " training",function()
        local goal = S.StartTraining(r,V.fast,target)
        if goal then changeTab("In Progress",goal) end
    end,true)
end

detail = function(row)
    for _, pool in pairs(V.widgets) do for _, w in ipairs(pool) do w:Hide() end end
    V.used, V.y = {}, 1
    V.progressTrack:Hide()
    local goal = V.tab=="In Progress" and not V.completed and row and row.data
    V.projectTitle:SetShown(not not goal)
    V.stopTracking:SetShown(not not goal)
    V.stopTracking.goal = goal
    local inset = 9
    if goal then
        V.projectTitle:SetWidth(V.detailWidth-20)
        V.projectTitle:SetText(goal.name)
        inset = math.max(39,V.projectTitle:GetStringHeight()+18)
    end
    V.scroll:ClearAllPoints()
    V.scroll:SetPoint("TOPLEFT",10,-inset)
    V.scroll:SetPoint("BOTTOMRIGHT",-29,8)
    if V.completed and V.tab=="In Progress" then
        line("Finished crafting",true,mint)
        line(V.completed.name,true,pale)
        if V.completed.recipientName then line("Ready to mail to " .. V.completed.recipientName .. ".") end
        if #V.list>0 then
            action("Continue crafting",function() V.completed=nil; redraw() end,true)
        else
            action("Browse recipes",function() changeTab("Craft") end,true)
        end
    elseif V.tab == "Skill up" then
        skillBody(row)
    elseif not row then
        line(V.query ~= "" and "No matching results." or (V.hint or "No current recommendations."))
        if V.tab=="Craft" and V.readyOnly then
            action("Show all known recipes",function() V.catalogue=false; changeTab("Craft") end,true)
        elseif V.tab=="Craft" and V.query=="" and GetProfessions and GetProfessionInfo then
            for _,index in pairs({GetProfessions()}) do
                local name,_,rank,cap,_,_,lineID=GetProfessionInfo(index)
                if lineID and name and C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill
                    and lineID~=182 and lineID~=393 and lineID~=356 then
                    action(("%s   %d / %d"):format(name,rank or 0,cap or 0),function()
                        message(S.OpenBook(lineID,name,true))
                    end)
                end
            end
        end
        if V.tab=="In Progress" and V.query=="" then action("Browse recipes",function() changeTab("Craft") end,true) end
    elseif V.tab == "In Progress" then
        projectBody(row)
    else
        local r, entry = row.recipe, row.data
        line(row.title, true, pale)
        if V.tab == "Craft" then
            local supply = capacity(r)
            local ready = supply.ready
            local summary = ready and ("Can craft %d now"):format(ready)
                or supply.stock and ("Materials for %d crafts"):format(supply.stock)
            line(row.subtitle .. (summary and ("  ·  " .. summary) or ""))
            if S.NoSkillUps(r) then line("This recipe no longer gives skill-ups.",false,muted) end
            for _,m in ipairs(supply.materials) do
                local name = m.name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(m.itemID))
                line(("%s  ·  %d in bags  /  %d per craft"):format(name or ("Item " .. m.itemID),m.held,m.count),
                    false,m.held>=m.count and mint or gold)
            end
            if not r.known then line("You can plan this recipe before learning it.", false, gold) end
            local count = tonumber(V.qty:GetText())
            if not count or count<1 or count>999 or count~=math.floor(count) then
                line("Enter 1–999 crafts to see the steps.",false,muted)
                V.content:SetHeight(V.y)
                return
            end

            local existing
            for _,g in ipairs(S.Projects()) do
                if not g.trainingLine and not g.recipientGUID and g.spellID==r.spellID then existing=g; break end
            end
            local plan = S.Plan(r,count,existing and existing.preferAltStock == true,V.recipeRows)
            local multi = #plan.steps > 1
            if existing then
                action("Continue crafting",function() changeTab("In Progress",existing) end,true)
            end
            local step=plan.steps[1]
            local create=not existing and not multi and step and step.recipe.spellID==r.spellID and ready and ready>=count
            local addLabel = existing and ("Add %d more craft%s"):format(count,count==1 and "" or "s")
                or create and ("Create × %d"):format(count) or "Plan craft"
            local function start(n,immediate)
                if not n then return end
                if not existing then
                    for _,goal in ipairs(S.Projects()) do
                        if not goal.trainingLine and goal.spellID==r.spellID and not goal.recipientGUID then
                            changeTab("In Progress",goal)
                            return
                        end
                    end
                end
                if immediate then
                    local goal=S.AddProject(r,n)
                    if goal then
                        changeTab("In Progress",goal)
                        message(S.WorkStep(goal,r,r.spellID,goal.preferAltStock == true))
                    end
                else addGoal(r,n) end
            end
            local maximum = math.min(ready or 0,999)
            local allLabel = not existing and maximum>0 and maximum~=count
                and (ready>999 and "Create × 999" or ("Create all × %d"):format(maximum))
            action(addLabel,function() start(qty(),create) end,not existing,allLabel,function()
                -- Don't silently spend more than the number on the button or
                -- create a shopping project after a last-second bag change.
                if math.min(capacity(r).ready or 0,999)~=maximum then
                    redraw()
                    message("Craftable count changed. Check the updated quantity.")
                    return
                end
                start(maximum,true)
            end)
            local estimate = row.estimate
            if estimate then
                local sale = estimate.source
                if estimate.cut then sale = sale .. (" after %g%% fee"):format(100*estimate.cut) end
                line(profitText(estimate) .. " per craft",false,pale)
                line(("%s for %d · %s  −  %s materials"):format(sale,r.yield,money(estimate.net),money(estimate.cost)),false,muted)
            end
            if multi then
                line("Crafting steps",true)
                craftSteps(plan)
            end
        else
            line(entry.detail)
        end
        if r and V.tab == "Help alts" and not V.altTraining then
            action("Plan craft", function() local n = qty(); if n then addGoal(r,n,entry) end end,true)
        end
    end
    V.content:SetHeight(math.max(1, V.y))
end

local function place(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", x, -y)
end

-- Lay the page out in the host's own UI units so fonts inherit its scale.
local function layout(focus, w, h)
    local narrow = w < 610
    local toolbar = w < 720
    local listTop = toolbar and V.tab~="In Progress" and 148 or 117
    local listWidth = narrow and w-30 or math.min(307,math.floor(w*.37))
    local rowSpace = h-listTop-73
    if narrow then rowSpace = math.min(rowSpace-110,math.floor(rowSpace*.45)) end
    V.pageSize = math.max(1,math.min(MAX_ROWS,math.floor(rowSpace/40)))
    local pagerTop = listTop+V.pageSize*40+3
    local left = (focus or narrow) and 15 or listWidth+30
    local top = focus == "training" and 112 or focus and 84 or (narrow and pagerTop+33 or listTop)
    V.detailWidth = math.max(1,w-left-14-10-29-7)
    V.frame:SetSize(w,h)
    place(V.surface,left,top)
    V.surface:SetPoint("BOTTOMRIGHT",-14,42)
    V.content:SetWidth(V.detailWidth+6)
    V.progressTrack:SetWidth(V.detailWidth)
    local titleLeft = 17
    place(V.title,titleLeft,14)
    local footerOrders = V.orders and w-titleLeft<445
    if V.orders then
        V.orders:ClearAllPoints()
        if footerOrders then V.orders:SetPoint("BOTTOMRIGHT",-15,7)
        else V.orders:SetPoint("TOPRIGHT",-198,-8) end
    end
    V.title:SetWidth(math.max(1,w-titleLeft-(V.orders and not footerOrders and 296 or 198)))
    V.status:SetWidth(w-(footerOrders and 132 or 36))
    V.status:ClearAllPoints()
    V.status:SetPoint("BOTTOMLEFT",18,10)
    local tabWidth = math.min(92,math.floor((w-42)/4))
    for i,name in ipairs(tabs) do
        local tab = V.tabs[name]
        tab:SetWidth(tabWidth)
        place(tab,15+(i-1)*(tabWidth+4),46)
    end
    local searchWidth=toolbar and math.min(200,w-179) or 145
    V.search:SetWidth(searchWidth)
    place(V.filter,toolbar and 15 or 222,toolbar and 114 or 82)
    local countX=toolbar and math.min(243,w-72) or 502
    place(V.ready,328,82)
    if V.disenchant then V.disenchant:SetPoint("TOPRIGHT",-104,-82) end
    place(V.qtyLabel,toolbar and 148 or 418,toolbar and 120 or 89)
    V.qtyLabel:SetWidth(toolbar and countX-150 or 90)
    place(V.qty,countX,toolbar and 114 or 82)
    if focus == "training" then
        place(V.filter,15,82)
        place(V.qtyLabel,128,89)
        V.qtyLabel:SetWidth(90)
        place(V.qty,220,82)
    end
    for i,row in ipairs(V.rows) do
        row:SetWidth(listWidth)
        place(row,15,listTop+(i-1)*40)
        row.title:SetWidth(listWidth-48)
    end
    local pagerWidth=math.min(88,math.floor(listWidth/3)-3)
    V.prev:SetWidth(pagerWidth)
    V.next:SetWidth(pagerWidth)
    place(V.prev,15,pagerTop)
    place(V.next,15+listWidth-pagerWidth,pagerTop)
    place(V.pager,15+pagerWidth+4,pagerTop+6)
    V.pager:SetWidth(listWidth-2*pagerWidth-8)
    V.pager:SetJustifyH("CENTER")
    V.searchTitle:SetShown(not focus); V.search:SetShown(not focus)
    V.refresh:SetShown(not focus)
end

function S.TrainingIcon(lineID)
    if not lineID then return end
    local texture=C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillTexture
    if texture then
        local ok,icon=pcall(texture,lineID)
        if ok and icon and icon~=0 then return icon end
    end
    if GetProfessions and GetProfessionInfo then
        for _,index in pairs({GetProfessions()}) do
            local _,icon,_,_,_,_,id=GetProfessionInfo(index)
            if id==lineID and icon and icon~=0 then return icon end
        end
    end
end

-- Show the finished item, including any bonuses on the recipe output link.
-- Keep keyboard modifiers and the player's global comparison option intact.
local hoveredIcon
local function leaveOutput(icon)
    if hoveredIcon == icon then hoveredIcon = nil end
    if GameTooltip and GameTooltip:IsOwned(icon) then GameTooltip:Hide() end
end

local function showOutput(icon)
    local row = icon:GetParent().row
    local r = row and row.recipe
    if not GameTooltip or not r or not r.itemID or row.data.trainingLine then return leaveOutput(icon) end
    hoveredIcon = icon
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    local link = r.outputLink
    if not link and get then link = select(2, get(r.itemID)) end
    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
    if link then GameTooltip:SetHyperlink(link)
    else GameTooltip:SetItemByID(r.itemID) end
    GameTooltip:Show()
    local equip = C_Item and C_Item.IsEquippableItem or IsEquippableItem
    if equip and not equip(link or r.itemID) then return end
    if link and C_TooltipComparison and C_TooltipComparison.CompareItem then
        C_TooltipComparison.CompareItem({hyperlink=link},GameTooltip)
    elseif GameTooltip_ShowCompareItem then
        GameTooltip_ShowCompareItem(GameTooltip)
    end
end

function S.AttachOutputTip(button)
    local icon = CreateFrame("Frame",nil,button)
    icon:SetAllPoints(button.icon)
    icon:SetScript("OnEnter",showOutput)
    icon:SetScript("OnLeave",leaveOutput)
    icon:SetScript("OnHide",leaveOutput)
    -- Let the row receive clicks even while the icon owns the tooltip.
    if icon.SetMouseClickEnabled then
        icon:EnableMouse(true)
        icon:SetMouseClickEnabled(false)
    elseif icon.EnableMouseMotion then
        icon:EnableMouseMotion(true)
    end
    button.outputTip = icon
end

local function browseBook(skill)
    if skill.line~=V.line or not V.session then
        local why,opened=S.OpenBook(skill.line,skill.name,true)
        if not opened then message(why);return end
        V.line=opened
    end
    changeTab("Craft")
end

local function professionButtons(width)
    local offset=14
    local active
    local n=0
    for _,p in ipairs(S.ProfessionRows()) do
        if p.line and p.line~=182 and p.line~=393 and p.line~=356 then
            if p.line==V.line then active=p end
            n=n+1
            local b=V.books[n]
            if not b then
                b=CreateFrame("Button",nil,V.frame)
                b:SetSize(25,25)
                b.art=b:CreateTexture(nil,"ARTWORK")
                b.art:SetAllPoints()
                b.active=b:CreateTexture(nil,"OVERLAY")
                b.active:SetPoint("TOPLEFT",b,"BOTTOMLEFT",0,-2)
                b.active:SetPoint("TOPRIGHT",b,"BOTTOMRIGHT",0,-2)
                b.active:SetHeight(2)
                b.active:SetColorTexture(unpack(A.accent))
                b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
                b:SetScript("OnEnter",function(self)
                    GameTooltip:SetOwner(self,"ANCHOR_TOP")
                    GameTooltip:SetText(self.skill.name.."  "..self.skill.rank.." / "..self.skill.cap)
                    GameTooltip:Show()
                end)
                b:SetScript("OnLeave",function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
                b:SetScript("OnClick",function(self)
                    browseBook(self.skill)
                end)
                V.books[n]=b
            end
            b.skill=p
            b.active:SetShown(p.line==V.line)
            b.art:SetTexture(p.icon or 134400)
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT",-offset,-45)
            b:SetShown(width-offset-25>405)
            offset=offset+30
        end
    end
    for i=n+1,#V.books do V.books[i]:Hide() end
    local title="Profession Steward"
    if active and width>=750 then
        title=title.."  ·  "..active.name.."  "..active.rank.." / "..active.cap
    end
    V.title:SetText(title)
end

redraw = function()
    if not V.frame or not V.frame:IsShown() then return end
    setRows()
    -- A lone project is a task in progress. Keep its steps together without an empty browser column.
    local focus = V.tab=="Skill up" and "training"
        or (V.tab=="In Progress" and #V.cached<=1 and V.query=="" and "project")
    local w,h=V.body:GetWidth(),V.body:GetHeight()
    if w<=0 or h<=0 then return end
    professionButtons(w)
    if focus~=V.focus or w~=V.width or h~=V.height or V.layoutTab~=V.tab then
        V.layoutTab=V.tab
        V.focus,V.width,V.height=focus,w,h
        layout(focus,w,h)
    end
    local pageSize=V.pageSize
    local pages = math.max(1, math.ceil(#V.list / pageSize))
    V.page = math.max(1, math.min(pages, V.page))
    local selected
    for i, row in ipairs(V.list) do
        if row.id == V.selected then
            selected = row
            V.page = math.ceil(i / pageSize)
            break
        end
    end
    if not V.completed and not selected then
        local first=(V.page-1)*pageSize+1
        selected=V.list[first]
        -- Prefer a usable recipe on entry without moving the list or stealing a selection on bag updates.
        if V.tab=="Craft" and V.query=="" then
            for i=first,math.min(first+pageSize-1,#V.list) do
                if (capacity(V.list[i].recipe).ready or 0)>0 then selected=V.list[i]; break end
            end
        end
    end
    V.selectedRow = selected
    V.selected = selected and selected.id
    V.qtyLabel:SetText(V.tab=="Skill up" and "Target skill" or "Craft count")
    if V.tab=="Skill up" and selected and selected.recipe.line ~= V.qtyFor then
        V.qtyFor=selected.recipe.line
        V.qty:SetText(tostring(selected.recipe.cap or ""))
    end
    local altCraft = V.tab == "Help alts" and not V.altTraining
    if altCraft and selected then
        local e = selected.data
        local suggested = tostring(math.min(999, math.ceil((e.count or 1) / ((e.recipe and e.recipe.yield) or 1))))
        if V.qtyFor ~= selected.id or (V.suggested and V.suggested ~= suggested) then
            V.qty:SetText(suggested)
            V.suggested = suggested
        end
        V.qtyFor = selected.id
    end
    for i, btn in ipairs(V.rows) do
        local row = i<=pageSize and V.list[(V.page - 1) * pageSize + i] or nil
        local oldRecipe = hoveredIcon and hoveredIcon == btn.outputTip and btn.row and btn.row.recipe
        btn.row = row
        if hoveredIcon and hoveredIcon == btn.outputTip and oldRecipe ~= (row and row.recipe) then
            showOutput(hoveredIcon)
        end
        btn:SetShown(row ~= nil and not focus)
        btn.capacity:Hide()
        if row then
            local r = row.recipe
            local icon = S.TrainingIcon(row.data.trainingLine)
                or (r and r.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.itemID))
            if not icon and r and C_Spell and C_Spell.GetSpellTexture then icon=C_Spell.GetSpellTexture(r.spellID) end
            btn.icon:SetTexture(icon or [[Interface\Icons\INV_Misc_Book_09]])
            btn.title:SetText(row.title)
            btn.title:SetTextColor(unpack(recipeColor(r)))
            btn.sub:SetWidth(btn:GetWidth()-48)
            if V.tab=="Craft" then
                row.estimate = S.CraftProfit(r)
                local supply = capacity(r)
                if supply.stock then
                    local available = supply.ready
                    btn.capacity:SetText(available and ("%d ready"):format(available) or ("Mats for %d"):format(supply.stock))
                    btn.capacity:SetTextColor(unpack(available and available>0 and mint or muted))
                    btn.capacity:Show()
                    btn.sub:SetWidth(btn:GetWidth()-48-btn.capacity:GetWidth()-4)
                end
                local prefix = r.known and "" or "Unlearned · "
                if not V.line then prefix = prefix .. r.profession .. " · " end
                btn.sub:SetText(prefix .. profitText(row.estimate))
            else
                btn.sub:SetText(row.subtitle or "")
            end
            local c = A.accent
            btn.bg:SetColorTexture(c[1],c[2],c[3],selected == row and .16 or .025)
            btn.mark:SetShown(selected == row)
        end
    end
    A.Enable(V.prev,V.page > 1)
    A.Enable(V.next,V.page < pages)
    V.pager:SetText(V.page .. " / " .. pages)
    V.listWheel:SetShown(not focus and pages>1)
    V.prev:SetShown(not focus and pages>1); V.next:SetShown(not focus and pages>1); V.pager:SetShown(not focus and pages>1)
    V.filter:SetShown(V.tab == "Craft" or (V.tab == "Skill up" and selected ~= nil) or V.tab == "Help alts")
    V.filter:SetWidth(V.tab=="Help alts" and 126 or 100)
    if V.tab == "Skill up" then V.filter:SetText(V.fast and "Fewest crafts" or "Lowest spend")
    elseif V.tab=="Help alts" then V.filter:SetText(V.altTraining and "Who needs crafts?" or "Who can train?")
    else V.filter:SetText(V.catalogue and "All recipes" or "Known recipes") end
    local quantity = selected~=nil and (V.tab == "Craft" or V.tab == "Skill up" or (altCraft and selected.recipe~=nil))
    V.ready:SetShown(V.tab=="Craft" and w>=720)
    V.ready:SetText(V.readyOnly and "Show all" or "Ready only")
    if V.disenchant then V.disenchant:SetShown(not focus and w>=780 and S.CanDisenchant()) end
    V.qty:SetShown(quantity)
    V.qtyLabel:SetShown(quantity)
    for title, b in pairs(V.tabs) do
        b:SetShown(title~="In Progress" or V.tab=="In Progress" or #S.Projects()>0)
        b.underline:SetShown(title == V.tab)
    end
    detail(selected)
end

changeTab = function(tab, selection)
    V.tab, V.selected, V.page, V.review, V.query = tab, selection, 1, nil, ""
    V.readyOnly=nil
    V.completed,V.nextLine,V.optionsGoal,V.historyGoal=nil,nil,nil,nil
    V.cached, V.qtyFor = nil, nil
    V.search:SetText("")
    V.qty:SetText("1")
    V.scroll:SetVerticalScroll(0)
    message("")
    redraw()
end

-- The crafting session belongs to WoW. Hiding its frame closes the book,
-- so temporarily keep the original shown but out of the mouse's way.
local held, holder
local function locked()
    return InCombatLockdown and InCombatLockdown()
end

local function releaseBook()
    if not held or locked() then return end
    local book=held
    held=nil
    if book:GetParent()==holder then book:SetParent(UIParent) end
end

local function holdBook()
    local book=ProfessionsFrame or TradeSkillFrame
    if not book or not book:IsVisible() or book:GetParent()~=UIParent or locked() then return end
    if not holder then
        holder=CreateFrame("Frame",nil,UIParent)
        holder:SetSize(1,1)
        holder:SetPoint("TOPLEFT")
        holder:SetAlpha(0)
        holder:SetScale(.001)
        holder:EnableMouse(false)
    end
    book:SetParent(holder)
    held=book
end

local function useOriginal()
    V.original=true
    V.body:Hide()
    local book=ProfessionsFrame or TradeSkillFrame
    if not V.session and not (book and book:IsShown()) and ToggleProfessionsBook then
        ToggleProfessionsBook()
    end
end

local function closeWindow()
    releaseBook()
    if V.original or V.dismiss then return end
    local book=ProfessionsFrame or TradeSkillFrame
    if V.session then
        local close=C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill or CloseTradeSkill
        if close then close() end
    end
    if V.session and book and book:IsShown() and not locked() and book:GetParent()==UIParent and HideUIPanel then
        HideUIPanel(book)
    end
end

local function build()
    local body=CreateFrame("Frame","ProfessionStewardPage",UIParent,"BackdropTemplate")
    V.body=body
    body:Hide()
    body:SetSize(math.min(800,UIParent:GetWidth()-30),math.min(560,UIParent:GetHeight()-30))
    body:SetPoint("CENTER")
    body:SetClampedToScreen(true)
    body:SetFrameStrata("HIGH")
    body:SetToplevel(true)
    body:SetMovable(true)
    body:EnableMouse(true)
    body:EnableMouseWheel(true)
    A.Panel(body,true)
    UISpecialFrames[#UISpecialFrames+1]="ProfessionStewardPage"
    local function visibilityChanged()
        if EventRegistry and EventRegistry.TriggerEvent then
            EventRegistry:TriggerEvent("ProfessionSteward.VisibilityChanged")
        end
    end
    body:SetScript("OnShow",visibilityChanged)
    body:SetScript("OnHide",function()
        if body:IsShown() then return end
        closeWindow()
        visibilityChanged()
    end)
    body:SetScript("OnSizeChanged",function()
        if body:IsVisible() then redraw() end
    end)
    local f = CreateFrame("Frame", "ProfessionStewardWindow", body)
    V.frame = f
    f:SetPoint("TOPLEFT",body,"TOPLEFT",0,0)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function() body:StartMoving() end)
    f:SetScript("OnDragStop",function() body:StopMovingOrSizing() end)
    V.title=label(f, "GameFontNormalLarge", "Profession Steward", 17, -14, 320, gold)
    local close=A.Close(f)
    close:SetPoint("TOPRIGHT",-8,-8)
    close:SetScript("OnClick",function() body:Hide() end)
    local native = button(f,"Use original window",146,useOriginal)
    native:SetPoint("TOPRIGHT",-44,-8)
    V.books={}
    local mail = MailStewardOrderAPI
    if mail and mail.ShowMyOrders then
        V.orders = button(f,"My orders",90,mail.ShowMyOrders)
        if mail.OnOrdersChanged then
            mail.OnOrdersChanged(function()
                S.MaterialPlansChanged()
                V.review,V.cached=nil,nil
                if V.body:IsVisible() then redraw() end
            end)
        end
    end
    V.tabs = {}
    local x = 15
    for _, name in ipairs(tabs) do
        local width = 92
        local b = CreateFrame("Button",nil,f)
        b:SetSize(width,25)
        local caption=A.Text(b,"GameFontHighlight")
        b:SetFontString(caption)
        caption:SetPoint("CENTER")
        b:SetText(name)
        b:SetScript("OnClick",function() if V.tab~=name then changeTab(name) end end)
        b.underline = b:CreateTexture(nil,"OVERLAY")
        b.underline:SetPoint("BOTTOMLEFT",3,0); b.underline:SetPoint("BOTTOMRIGHT",-3,0)
        b.underline:SetHeight(2); b.underline:SetColorTexture(unpack(A.accent))
        b:SetPoint("TOPLEFT", x, -46)
        V.tabs[name] = b
        x = x + width + 4
    end
    V.searchTitle=label(f, "GameFontHighlightSmall", "Search", 18, -89, 46, muted)
    V.search = A.Input(f)
    V.search:SetSize(145, 25)
    V.search:SetPoint("TOPLEFT", 70, -82)
    V.search:SetAutoFocus(false)
    V.search:SetScript("OnEscapePressed", V.search.ClearFocus)
    V.search:SetScript("OnTextChanged", function(self, user)
        if user then V.query = self:GetText(); V.page = 1; V.selected = nil; V.review = nil; V.completed=nil; redraw() end
    end)
    V.filter = button(f, "Known recipes", 100, function()
        if V.tab == "Skill up" then V.fast = not V.fast
        elseif V.tab=="Help alts" then
            V.altTraining=not V.altTraining
            changeTab("Help alts")
            return
        else V.catalogue = not V.catalogue end
        V.selected = nil; V.cached = nil; V.page = 1; redraw()
    end)
    V.filter:SetPoint("TOPLEFT", 222, -82)
    V.ready=button(f,"Ready only",84,function()
        V.readyOnly=not V.readyOnly
        V.page,V.selected,V.cached=1,nil,nil
        V.scroll:SetVerticalScroll(0)
        redraw()
    end)
    if S.OpenDisenchant then
        V.disenchant=button(f,"Disenchant",104,S.OpenDisenchant)
    end
    V.qtyLabel = label(f, "GameFontHighlight", "Craft count", 353, -89, 90, muted)
    V.qty = A.Input(f)
    V.qty:SetAutoFocus(false)
    V.qty:SetNumeric(true)
    V.qty:SetMaxLetters(3)
    V.qty:SetSize(57, 24)
    V.qty:SetPoint("TOPLEFT", 445, -82)
    V.qty:SetText("1")
    V.qty:SetScript("OnEnterPressed", V.qty.ClearFocus)
    V.qty:SetScript("OnTextChanged",function(_,user)
        if user then V.suggested=nil end
        if user and (V.tab=="Craft" or V.tab=="Skill up") then detail(V.selectedRow) end
    end)
    V.qty:SetScript("OnEscapePressed", V.qty.ClearFocus)
    local refresh = button(f, "Refresh", 80, function() V.review = nil; V.cached = nil; message(""); redraw() end)
    V.refresh=refresh
    refresh:SetPoint("TOPRIGHT", -18, -82)
    for i = 1, MAX_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(307, 38)
        b:SetPoint("TOPLEFT", 15, -117 - (i - 1) * 40)
        b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints()
        b.mark = b:CreateTexture(nil,"ARTWORK")
        b.mark:SetPoint("TOPLEFT"); b.mark:SetPoint("BOTTOMLEFT"); b.mark:SetWidth(2)
        b.mark:SetColorTexture(unpack(A.accent))
        b.icon=b:CreateTexture(nil,"ARTWORK")
        b.icon:SetSize(27,27); b.icon:SetPoint("LEFT",7,0)
        b.icon:SetTexCoord(.07,.93,.07,.93)
        S.AttachOutputTip(b)
        b.title = label(b, "GameFontHighlight", "", 42, -3, 259)
        b.sub = label(b, "GameFontHighlightSmall", "", 42, -20, 259, muted)
        b.capacity = A.Text(b,"GameFontHighlightSmall")
        b.capacity:SetPoint("TOPRIGHT",-6,-20)
        b.capacity:SetWidth(72)
        b.capacity:SetJustifyH("RIGHT")
        b.capacity:SetWordWrap(false)
        b.title:SetWordWrap(false); b.sub:SetWordWrap(false)
        local hover = b:CreateTexture(nil,"HIGHLIGHT")
        hover:SetAllPoints(); hover:SetColorTexture(1,1,1,.08)
        b:SetScript("OnClick", function(self)
            if not self.row then return end
            V.review = nil
            V.completed=nil
            V.selected = self.row.id
            V.scroll:SetVerticalScroll(0)
            message("")
            redraw()
        end)
        V.rows[i] = b
    end
    local function turn(n)
        if V.focus or not V.list or V.page+n<1 or (V.page+n-1)*V.pageSize>=#V.list then return end
        V.selected, V.review, V.completed = nil, nil, nil
        V.page = V.page + n
        V.scroll:SetVerticalScroll(0); message(""); redraw()
    end
    V.prev = button(f, "Previous", 88, function() turn(-1) end)
    V.prev:SetPoint("TOPLEFT", 16, -444)
    V.pager = label(f, "GameFontHighlight", "", 119, -451, 102, muted)
    V.next = button(f, "Next", 88, function() turn(1) end)
    V.next:SetPoint("TOPLEFT", 234, -444)
    -- Catch the gaps and the empty tail of the last page as well as buttons.
    -- Keep the detail ScrollFrame outside this wheel region.
    V.listWheel = CreateFrame("Frame",nil,f)
    V.listWheel:SetPoint("TOPLEFT",V.rows[1],"TOPLEFT")
    V.listWheel:SetPoint("BOTTOMRIGHT",V.next,"BOTTOMRIGHT")
    local function wheel(_,delta)
        if delta~=0 then turn(delta>0 and -1 or 1) end
    end
    local function enableWheel(widget)
        widget:EnableMouseWheel(true)
        widget:SetScript("OnMouseWheel",wheel)
    end
    enableWheel(V.listWheel)
    for _,row in ipairs(V.rows) do enableWheel(row) end
    enableWheel(V.prev)
    enableWheel(V.next)
    local surface = CreateFrame("Frame", nil, f, "BackdropTemplate")
    V.surface=surface
    surface:SetPoint("TOPLEFT", 337, -112); surface:SetPoint("BOTTOMRIGHT", -14, 42)
    A.Panel(surface,false)
    V.scroll = CreateFrame("ScrollFrame", "ProfessionStewardDetailScroll", surface, "UIPanelScrollFrameTemplate")
    V.projectTitle = label(surface,"GameFontNormalLarge","",13,-11,360,pale)
    V.projectTitle:SetWordWrap(true)
    V.stopTracking = button(surface,"×",26,function(self)
        local goal = self.goal
        if not goal or goal~=V.selected or not S.RemoveProject(goal) then return end
        V.optionsGoal,V.historyGoal,V.review,V.selected,V.cached=nil,nil,nil,nil,nil
        V.scroll:SetVerticalScroll(0)
        redraw()
        message("Stopped tracking " .. goal.name .. ".")
    end)
    V.stopTracking:SetPoint("TOPRIGHT",-8,-6)
    V.stopTracking:HookScript("OnEnter",function(self)
        if not self.goal then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText("Stop tracking " .. self.goal.name)
        GameTooltip:Show()
    end)
    local function hideTip(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    V.stopTracking:HookScript("OnLeave",hideTip)
    V.stopTracking:HookScript("OnHide",hideTip)
    V.content = CreateFrame("Frame", nil, V.scroll)
    V.content:SetSize(438, 1)
    V.scroll:SetScrollChild(V.content)
    V.progressTrack=CreateFrame("Frame",nil,V.content)
    V.progressTrack:SetSize(408,4)
    local track=V.progressTrack:CreateTexture(nil,"BACKGROUND")
    track:SetAllPoints(); track:SetColorTexture(.28,.28,.28,1)
    V.progressFill=V.progressTrack:CreateTexture(nil,"ARTWORK")
    V.progressFill:SetPoint("TOPLEFT"); V.progressFill:SetHeight(4); V.progressFill:SetColorTexture(unpack(A.accent))
    V.status = label(f, "GameFontHighlightSmall", "", 18, -512, 790, mint)
end

-- Show our window from the trade-skill events even if Blizzard's frame
-- hasn't loaded yet. Companion addons are never window owners.
local function dismiss()
    if V.body then
        V.dismiss=true
        V.body:Hide()
        V.dismiss=nil
    end
end

local function showProfession()
    local ts=C_TradeSkillUI
    if V.original or locked() then return end
    if ts and ((ts.IsTradeSkillLinked and ts.IsTradeSkillLinked())
        or (ts.IsTradeSkillGuild and ts.IsTradeSkillGuild())
        or (ts.IsNPCCrafting and ts.IsNPCCrafting())) then
        dismiss()
        return
    end
    if not V.frame then build() end
    local info=ts and ts.GetBaseProfessionInfo and ts.GetBaseProfessionInfo()
    local lineID=info and (info.professionID or info.skillLineID or info.parentProfessionID)
    if lineID==1850 then lineID=186 end
    -- A player opening another book is browsing it. Only a project’s own
    -- Next action may carry its instructions into a different profession.
    local changed=lineID and lineID~=V.line
    local continuing=V.nextLine and V.nextLine==lineID and V.tab=="In Progress"
    if lineID then V.nextLine=nil end
    V.line=lineID
    V.cached=nil
    V.body:Show()
    if changed and not continuing then
        changeTab(V.tab=="Skill up" and "Skill up" or "Craft")
    else
        redraw()
    end
    holdBook()
end

function S.Open(msg)
    if S.OpenDisenchant and type(msg)=="string" and msg:lower():match("^%s*disenchant%s*$") then
        return S.OpenDisenchant()
    end
    V.original=nil
    showProfession()
end

local function watchBook()
    local book=ProfessionsFrame or TradeSkillFrame
    if not book or V.watched==book then return end
    V.watched=book
    book:HookScript("OnShow",function()
        V.session=true
        C_Timer.After(0,function() if book:IsVisible() then showProfession() end end)
    end)
    book:HookScript("OnHide",function()
        if book:IsShown() then return end
        V.session,V.original=nil,nil
        dismiss()
    end)
    if book:IsVisible() then V.session=true;showProfession() end
end

-- Read only the live skill lines and tracked goals. Hovering must not open a
-- recipe book, run the planner, or consume a capital reminder.
-- Book and quest ranks are separate from city trainer reminders.
-- Forever rank requirements from RankBooks and RankQuests in SkillUpForever.
local bookLevels = { [129]=0, [185]=0, [356]=20 }
local function trainingHint(line, rank, cap, level)
    local required = S.trainerLevels[line] and S.trainerLevels[line][cap]
    local threshold, method, action = cap-25, "Train", "Train now"
    if not required then
        if cap==150 and bookLevels[line] then
            required,threshold,method,action = bookLevels[line],125,"Book","Use book"
        elseif cap==225 and (line==129 or line==185) then
            required,threshold,method,action = 35,225,"Quest","Start quest"
        else
            return
        end
    end
    if rank < threshold then return "|cff8cd4ff"..method.." at "..threshold.."|r" end
    if level < required then return "|cffffbd4dLevel "..required.."|r" end
    return "|cff66ff8c"..action.."|r", method=="Train"
end

local function brokerRanks(tip)
    local skills = S.ProfessionRows()
    local ranks, trainers = {}, {}
    local level = UnitLevel("player")
    local city = S.TrainerRemindersEnabled() and S.TrainerCity()
    if #skills == 0 then
        tip:AddLine("No profession ranks available.", .75, .75, .75)
    else
        tip:AddDoubleLine("Profession", "Skill / cap", .4,.85,1, .4,.85,1)
    end
    for _, p in ipairs(skills) do
        local name = p.name
        if p.icon and p.icon ~= 0 then name = ("|T%s:15:15|t %s"):format(p.icon, name) end
        local status = ("%d/%d"):format(p.rank, p.cap)
        local line = p.line
        if line then ranks[line] = p.rank end
        local hint, trainable = trainingHint(line,p.rank,p.cap,level)
        if hint then name = name .. "  " .. hint end
        if trainable and city then
            local npc = S.cityTrainers[city][line] and S.cityTrainers[city][line][p.cap]
            if npc then trainers[#trainers+1] = {p.name, npc} end
        end
        local capped = p.rank >= p.cap
        tip:AddDoubleLine(name, status, 1,1,1, 1,capped and .82 or 1,capped and .35 or 1)
    end
    if #trainers > 0 then
        tip:AddLine(" ")
        tip:AddLine("Trainers in this city", 1,.82,.35)
        for _, row in ipairs(trainers) do tip:AddDoubleLine(row[1], row[2], 1,1,1, .4,1,.55) end
    end
    return ranks
end

local function brokerProjects(tip, ranks)
    local count = 0
    if type(ProfessionStewardProjects) ~= "table" then return end
    for _, goal in ipairs(ProfessionStewardProjects) do
        local progress
        if goal.trainingLine and goal.targetRank then
            local rank = ranks[goal.trainingLine]
            if not rank or rank < goal.targetRank then
                -- The saved goal can be lower than the live cap after training.
                progress = "Goal " .. goal.targetRank
                if rank then progress = progress .. " · " .. (goal.targetRank-rank) .. " left" end
            end
        elseif goal.count and goal.count > 0 then
            progress = goal.count == 1 and "1 craft left" or goal.count .. " crafts left"
        end
        if progress and goal.name then
            count = count + 1
            if count == 1 then
                tip:AddLine(" ")
                tip:AddLine("In Progress", 1,.82,.35)
            end
            if count <= 4 then
                local label = goal.name
                if goal.recipientName then label = label .. " (" .. goal.recipientName .. ")" end
                tip:AddDoubleLine(label, progress, 1,1,1, .55,.83,1)
            end
        end
    end
    if count > 4 then tip:AddLine(("and %d more"):format(count - 4), .75,.75,.75) end
end

local function registerBroker(category)
    local function canOpenSettings()
        return category and Settings and Settings.OpenToCategory and category.GetID
    end
    LibStub("LibDataBroker-1.1"):NewDataObject("Profession Steward", {
        type = "launcher", label = "Profession Steward", text = "Profession Steward",
        icon = "Interface\\Icons\\Trade_Engineering",
        OnClick = function(_, button)
            if button == "RightButton" then
                if canOpenSettings() then Settings.OpenToCategory(category:GetID()) end
            elseif not button or button == "LeftButton" then
                if S.CanDisenchant and S.CanDisenchant() and IsShiftKeyDown() then S.OpenDisenchant()
                else S.Open() end
            end
        end,
        OnTooltipShow = function(tip)
            -- Daylight Info Panel already adds the broker title.
            if not tip.NumLines or tip:NumLines() == 0 then tip:AddLine("Profession Steward") end
            local ranks = brokerRanks(tip)
            brokerProjects(tip, ranks)
            tip:AddLine(" ")
            tip:AddDoubleLine("Left-click", "Open crafting", .8,.8,.8, 1,1,1)
            if S.CanDisenchant and S.CanDisenchant() then
                tip:AddDoubleLine("Shift-left-click", "Disenchant", .8,.8,.8, 1,1,1)
            end
            if canOpenSettings() then
                tip:AddDoubleLine("Right-click", "Settings", .8,.8,.8, 1,1,1)
            end
        end,
    })
end

local function register()
    A.ReadHost()
    gold,pale,muted,mint = A.title,A.text,A.muted,A.accent
    local category
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local page = CreateFrame("Frame")
        label(page, "GameFontNormalLarge", "Profession Steward", 16, -16, 340, gold)
        local open = button(page, "Open Profession Steward", 160, S.Open)
        open:SetPoint("TOPLEFT", 16, -53)
        if S.OpenDisenchant then
            local dust=button(page,"Disenchant",110,S.OpenDisenchant)
            dust:SetPoint("TOPLEFT",310,-53)
        end
        local toggle = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        toggle:SetPoint("TOPLEFT", 16, -88)
        S.reminderToggle = toggle
        if S.ShowProfiles then
            local profiles=button(page,"Profiles",110,S.ShowProfiles)
            profiles:SetPoint("TOPLEFT",190,-53)
        end
        if S.ShowWhatsNew then
            local news=button(page,"What's New",120,S.ShowWhatsNew)
            news:SetPoint("TOPLEFT",310,-12)
        end
        label(page, "GameFontHighlight", "Show a trainer reminder when a profession is capped in a capital", 50, -98, 470, pale)
        toggle:SetScript("OnShow", function(self) self:SetChecked(S.TrainerRemindersEnabled()) end)
        toggle:SetScript("OnClick", function(self) S.SetTrainerReminders(self:GetChecked() == true) end)
        local marks = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        S.materialToggle = marks
        marks:SetPoint("TOPLEFT",16,-120)
        label(page,"GameFontHighlight","Mark reserved materials in bags with profession icons",50,-130,470,pale)
        label(page,"GameFontHighlightSmall","Idea shamelessly stolen from Glowey's Recipes. Thanks, Glowey!",50,-152,490,muted)
        marks:SetScript("OnShow",function(self) self:SetChecked(S.MaterialBadgesEnabled()) end)
        marks:SetScript("OnClick",function(self) S.SetMaterialBadges(self:GetChecked()==true) end)
        page.OnDefault = function()
            S.SetTrainerReminders(true)
            toggle:SetChecked(true)
            S.SetMaterialBadges(true)
        end
        category = Settings.RegisterCanvasLayoutCategory(page, "Profession Steward")
        Settings.RegisterAddOnCategory(category)
    end
    local api = DaylightRecipes and DaylightRecipes.API
    if api and api.RegisterTab then
        api.RegisterTab("skillSteward", "Profession Steward", function(doc)
            local buttons = {{text = "Open Profession Steward", onClick = S.Open}}
            if category and Settings.OpenToCategory then
                buttons[#buttons+1] = {text="Settings", onClick=function() Settings.OpenToCategory(category:GetID()) end}
            end
            if S.ShowProfiles then buttons[#buttons+1]={text="Profiles",onClick=S.ShowProfiles} end
            doc:Buttons(buttons)
        end)
    end
    SLASH_PROFESSIONSTEWARD1 = "/professionsteward"
    SlashCmdList.PROFESSIONSTEWARD = S.Open
    registerBroker(category)
    if S.RegisterMaterialBadges then S.RegisterMaterialBadges() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BAG_UPDATE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_CLOSE")
events:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("NEW_RECIPE_LEARNED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_START","player")
events:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED","player")
events:RegisterUnitEvent("UNIT_SPELLCAST_FAILED","player")
local refreshPending = false
events:SetScript("OnEvent", function(_, event, ...)
    if event=="GET_ITEM_INFO_RECEIVED" and hoveredIcon and GameTooltip:IsOwned(hoveredIcon) then
        local id, loaded = ...
        local row = hoveredIcon:GetParent().row
        if loaded and row and row.recipe and row.recipe.itemID == id then showOutput(hoveredIcon) end
    end
    if event=="ADDON_ACTION_BLOCKED" then S.CraftBlocked(...); return end
    if event == "ADDON_LOADED" then
        if (...) ~= addonName then return end
        events:UnregisterEvent("ADDON_LOADED")
        if not IsLoggedIn() then return end
        event = "PLAYER_LOGIN"
    end
    if event == "PLAYER_LOGIN" then
        events:UnregisterEvent("PLAYER_LOGIN")
        register()
        if EventUtil and EventUtil.ContinueOnAddOnLoaded then
            EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions",watchBook)
        end
        watchBook()
        return
    end
    if event=="PLAYER_REGEN_ENABLED" then
        if held and not (V.body and V.body:IsShown()) then releaseBook() end
        return
    end
    if event=="TRADE_SKILL_CLOSE" then
        V.session,V.original=nil,nil
        S.StopTrainingBatch()
        dismiss()
        return
    end
    if event=="TRADE_SKILL_SHOW" or event=="TRADE_SKILL_DATA_SOURCE_CHANGED" then
        if event=="TRADE_SKILL_SHOW" then V.session=true end
        C_Timer.After(0,function()
            watchBook()
            if V.session then showProfession() end
        end)
        return
    end
    if event == "SKILL_LINES_CHANGED" then S.CheckTrainingBatch() end
    if (event=="NEW_RECIPE_LEARNED" or event=="SKILL_LINES_CHANGED") and V.review
        and V.tab=="In Progress" and V.selected and V.selected.trainingLine then V.review=nil end
    if event == "UNIT_SPELLCAST_START" then S.CraftStarted(...); return end
    if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then S.CancelCraft(...) end
    local target
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        target = S.RecordCraft(...)
        if not target then return end
    elseif event == "BAG_UPDATE_DELAYED" then
        target = S.ReconcileBatch()
    end
    if target then
        if target.count == 0 and V.status then
            if V.tab=="In Progress" and V.selected==target then
                V.completed, V.selected=target,nil
                V.scroll:SetVerticalScroll(0)
                message("")
            else
                message(target.name .. " complete." .. (target.recipientName and (" Mail to " .. target.recipientName .. ".") or ""))
            end
            V.review = nil
        end
    end
    V.cached = nil
    local bags = event=="BAG_UPDATE" or event=="BAG_UPDATE_DELAYED"
    if not V.body or not V.body:IsVisible() or (V.review and not bags) or refreshPending then return end
    refreshPending = true
    C_Timer.After(.2, function()
        refreshPending = false
        V.cached = nil
        redraw()
    end)
end)
