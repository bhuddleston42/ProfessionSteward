local _, S = ...

local lineNames = {
    [40]="Poisons", [129]="First Aid", [164]="Blacksmithing", [165]="Leatherworking",
    [171]="Alchemy", [185]="Cooking", [186]="Mining", [197]="Tailoring",
    [202]="Engineering", [333]="Enchanting",
}

local function lineOf(line, name)
    if name == "Smelting" or line == 1850 then return 186 end
    return line
end

local function provider()
    local api = DaylightRecipes and DaylightRecipes.API
    if api and api.major == 1 then return api end
end

local function read(fn,...)
    if fn then
        local ok,value=pcall(fn,...)
        if ok then return value end
    end
end

local function ownRecord()
    local guid = UnitGUID and UnitGUID("player")
    local db = AltSteward and AltSteward.db
    return guid and db and db.characters and db.characters[guid]
end

local function ranks(record)
    local skills = {}
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ GetProfessions() }) do
            local name, _, rank, maximum, _, _, line = GetProfessionInfo(index)
            line = lineOf(line, name)
            if line then skills[line] = { name=name, rank=rank, maximum=maximum } end
        end
    end
    if not next(skills) then
        for _, skill in ipairs(record and record.skills or {}) do
            local line = lineOf(skill.line, skill.name)
            if line then skills[line] = skill end
        end
    end
    return skills
end

local function itemName(id)
    local getter = C_Item and C_Item.GetItemInfo or GetItemInfo
    return getter and getter(id) or ("Item #" .. id)
end

local function savedRows(record, skills)
    local rows = {}
    local books = {}
    for _, source in ipairs({record and record.recipes or {},ProfessionStewardRecipeBook or {}}) do
        for key,book in pairs(source) do
            if type(book)=="table" then
                local line=lineOf(book.line or tonumber(key),book.name)
                if line and (not books[line] or (book.at or 0)>=(books[line].at or 0)) then books[line]=book end
            end
        end
    end
    for line, book in pairs(books) do
        if skills[line] then
            for _, r in ipairs(book.items or {}) do
                rows[r.id] = { saved=r, line=line }
            end
        end
    end
    return rows
end

local function liveRows(rows, skills)
    local ts = C_TradeSkillUI
    if not (ts and ts.GetBaseProfessionInfo and ts.GetAllRecipeIDs and ts.GetRecipeInfo) then return end
    if (ts.IsTradeSkillLinked and ts.IsTradeSkillLinked()) or (ts.IsTradeSkillGuild and ts.IsTradeSkillGuild()) then return end
    local book = read(ts.GetBaseProfessionInfo)
    local line = book and lineOf(book.professionID or book.parentProfessionID or book.skillLineID, book.professionName)
    local ids = line and read(ts.GetAllRecipeIDs)
    if not ids or #ids == 0 then return end
    local complete = true
    local observed = {}
    for _, id in ipairs(ids) do
        local info = ts.GetRecipeInfo(id)
        if not info then complete = false
        elseif info.learned then
            observed[id] = true
            rows[id] = { live=info, saved=rows[id] and rows[id].saved, line=line }
        end
    end
    if complete then
        for id, r in pairs(rows) do
            if r.line == line and not observed[id] then rows[id] = nil end
        end
    end
    skills[line] = skills[line] or {name=book.professionName,rank=book.skillLevel,maximum=book.maxSkillLevel}
    return true,line,complete
end

-- Preserve only mandatory, fixed reagents. Player-selected alternatives require
-- a manual recipe choice; treating the first candidate as required would order the wrong item.
local function ingredients(schematic, data, saved)
    local mats = {}
    if schematic and schematic.reagentSlotSchematics then
        for _, slot in ipairs(schematic.reagentSlotSchematics) do
            local required = tonumber(slot.quantityRequired) or 0
            if (slot.reagentType == nil or slot.reagentType == 1) and required > 0 then
                local choices = slot.reagents or {}
                if #choices ~= 1 or not choices[1].itemID then return mats, true end
                mats[#mats+1] = {itemID=choices[1].itemID,count=required}
            end
        end
        if #mats > 0 then return mats end
    end
    if data and type(data[3]) == "table" then
        for i=1,#data[3],2 do
            local id, qty = data[3][i], data[3][i+1]
            if not id or not qty or qty < 1 then return mats, true end
            mats[#mats+1] = {itemID=id,count=qty}
        end
        return mats, #mats == 0
    end
    for _, slot in ipairs(saved and saved.reagents or {}) do
        if not slot.ids or #slot.ids ~= 1 or not slot.quantity or slot.quantity < 1 then return mats, true end
        mats[#mats+1] = {itemID=slot.ids[1],count=slot.quantity}
    end
    return mats, #mats == 0
end

-- Keep separate learned profession books on this character. The profession API
-- exposes a different list after switching from Engineering to Mining.
-- Trainers can teach a recipe while its profession book is closed.
local learned = {}
local function captureBook()
    local entries={}
    local ok,line,complete=liveRows(entries,{})
    if not ok or not complete or not next(entries) then return end
    local ts=C_TradeSkillUI
    local book={line=line,at=time(),items={}}
    for id,entry in pairs(entries) do
        local schema=read(ts.GetRecipeSchematic,id,false)
        if not schema or type(schema.reagentSlotSchematics)~="table" then return end
        local link=read(ts.GetRecipeItemLink,id)
        local mats,manual=ingredients(schema)
        local saved={id=id,name=entry.live.name,link=link,outputItemID=schema.outputItemID,
            minYield=schema.quantityMin,reagents={},manual=manual}
        for _,m in ipairs(mats) do saved.reagents[#saved.reagents+1]={ids={m.itemID},quantity=m.count} end
        book.items[#book.items+1]=saved
    end
    ProfessionStewardRecipeBook=ProfessionStewardRecipeBook or {}
    ProfessionStewardRecipeBook[line]=book
    for id in pairs(entries) do learned[id]=nil end
    return true
end

if CreateFrame and C_Timer and C_Timer.After then
    local frame=CreateFrame("Frame")
    local opened,pending,scheduled=false,false,false
    for _,event in ipairs({"TRADE_SKILL_SHOW","TRADE_SKILL_LIST_UPDATE","TRADE_SKILL_DATA_SOURCE_CHANGED",
        "TRADE_SKILL_CLOSE","NEW_RECIPE_LEARNED"}) do frame:RegisterEvent(event) end
    frame:SetScript("OnEvent",function(_,event,id)
        if event=="NEW_RECIPE_LEARNED" and type(id)=="number" then learned[id]=true end
        if opened and event=="TRADE_SKILL_LIST_UPDATE" and not pending and next(learned) then
            -- The learn event can precede the update to GetAllRecipeIDs.
            local ts=C_TradeSkillUI
            for _,spell in ipairs(read(ts and ts.GetAllRecipeIDs) or {}) do
                if learned[spell] then
                    local info=read(ts.GetRecipeInfo,spell)
                    if info and info.learned then pending=true; break end
                end
            end
        end
        if event=="TRADE_SKILL_CLOSE" then opened=false;pending=false;return end
        if event=="TRADE_SKILL_SHOW" then opened=true end
        if opened and event~="TRADE_SKILL_LIST_UPDATE" then pending=true end
        if pending and not scheduled then
            scheduled=true
            C_Timer.After(0.15,function()
                scheduled=false
                if opened and pending and captureBook() then pending=false end
            end)
        end
    end)
end

local function recipeRow(id, data, entry, skills)
    local line = data and data[1] or entry.line
    local skill = skills[line] or {}
    local live, saved = entry and entry.live, entry and entry.saved
    local ts = C_TradeSkillUI
    local schematic = live and read(ts.GetRecipeSchematic,id,false)
    local out = data and data[4]
    local link=live and read(ts.GetRecipeItemLink,id) or saved and saved.link
    local item = schematic and schematic.outputItemID or saved and saved.outputItemID or
        (type(out) == "table" and out[1]) or (link and tonumber(link:match("item:(%d+)")))
    local api=provider()
    local name = live and live.name or saved and saved.name or C_Spell and read(C_Spell.GetSpellName,id)
    if not name and api and api.RecipeName then name=api.RecipeName(id) end
    local yield = schematic and schematic.quantityMin or saved and saved.minYield
    if not yield and type(out) == "table" then
        -- Data expresses the average output. Only the game supplies a guaranteed
        -- minimum for variable batches; an integral data value is used as the estimate.
        yield = out[2] and out[2] == math.floor(out[2]) and out[2] or 1
    end
    local mats, manual = ingredients(schematic, data, saved)
    if not schematic and saved and saved.manual then manual=true end
    local thresholds = data and data[2]
    local required
    if data and data.requirementChecked then
        required=data.requiredSkill
    elseif api and api.LearnAt then
        required=api.LearnAt(id)
    elseif type(thresholds)=="table" and thresholds[1] and thresholds[1]>0 then
        required=thresholds[1]
    end
    local outputLink = link and item and tonumber(link:match("item:(%d+)")) == item and link or nil
    return { spellID=id, itemID=item, outputLink=outputLink, name=name or (item and itemName(item)) or ("Recipe #" .. id),
        profession=skill.name or lineNames[line] or ("Profession #" .. tostring(line)), line=line,
        known=entry ~= nil, yield=math.max(1,yield or 1), reagents=mats, manual=manual,
        skill=skill.rank, cap=skill.maximum, thresholds=thresholds,
        requiredSkill=required,
        live=live, cooldownAt=saved and saved.cooldownAt }
end

local function recipeLess(a,b)
    if a.name ~= b.name then return a.name < b.name end
    return a.spellID < b.spellID
end

-- SkillUp Forever publishes copied recipe and skill-band records, including a
-- catalogue when Glowey's Recipes is absent. Never depend on the provider's private tables.
local function skillUpData(includeUnlearned,entries)
    local api=SkillUpForever and SkillUpForever.API
    local data={}
    if not (api and api.Recipe and api.Recipes) then return data end
    local ids
    if includeUnlearned==true then ids=api.Recipes() else
        ids={}
        for id in pairs(entries) do ids[#ids+1]=id end
        for id in pairs(learned) do if not entries[id] then ids[#ids+1]=id end end
        if type(includeUnlearned)=="table" then
            for id in pairs(includeUnlearned) do if not entries[id] and not learned[id] then ids[#ids+1]=id end end
        end
    end
    for _,id in ipairs(ids or {}) do
        local r=api.Recipe(id)
        if r then
            local bands=api.RecipeSkill and api.RecipeSkill(id)
            local learn=api.RecipeRequirement and api.RecipeRequirement(id)
            local d={r.skillLineID,bands and {bands.orange,bands.yellow,bands.green,bands.grey},{}}
            if r.output then d[4]={r.output.itemID,r.output.quantity} end
            for _,m in ipairs(r.reagents or {}) do
                d[3][#d[3]+1]=m.itemID
                d[3][#d[3]+1]=m.quantity
            end
            d.requiredSkill=learn and learn.skill
            d.requirementChecked=api.RecipeRequirement~=nil
            data[id]=d
        end
    end
    return data
end

-- Mutations of recipes and prices can arrive while a profession window is open.
-- A caller may reuse the returned list for one render; subsequent reads are fresh.
function S.Recipes(includeUnlearned)
    local record, api = ownRecord(), provider()
    local skills = ranks(record)
    local entries = savedRows(record,skills)
    local saved = next(entries) ~= nil
    local live,activeLine,complete = liveRows(entries,skills)
    local data = api and api.Recipes and api.Recipes() or {}
    if not next(data) then data=skillUpData(includeUnlearned,entries) end
    local faction = api and api.Faction and api.Faction()
    local ts=C_TradeSkillUI
    local external=ts and ((ts.IsTradeSkillLinked and ts.IsTradeSkillLinked()) or
        (ts.IsTradeSkillGuild and ts.IsTradeSkillGuild()))
    local function addKnown(source)
        for id,known in pairs(source) do
            local d=data[id]
            if known and d and skills[d[1]] and not entries[id] and (not complete or activeLine~=d[1]) then
                entries[id]={line=d[1]}
            end
        end
    end
    if not external then
        addKnown(learned)
        if api and api.Known then addKnown(api.Known() or {}) end
    end
    local rows = {}
    for id, entry in pairs(entries) do rows[#rows+1] = recipeRow(id,data[id],entry,skills) end
    if includeUnlearned then
        for id, d in pairs(data) do
            if not entries[id] and (includeUnlearned==true or includeUnlearned[id]) then
                local variant = api and api.VariantFaction and api.VariantFaction(id)
                if not variant or variant == faction then rows[#rows+1] = recipeRow(id,d,nil,skills) end
            end
        end
    end
    table.sort(rows, recipeLess)
    return rows, {catalogue=next(data) ~= nil, saved=saved, live=live == true}
end

local function context(rows,useAlts)
    local ctx = {makers={}, bag={}, alt={}, prices={}, api=provider()}
    for _, recipe in ipairs(rows) do
        if recipe.known and recipe.itemID and not recipe.manual then
            local makers = ctx.makers[recipe.itemID] or {}
            makers[#makers+1] = recipe
            ctx.makers[recipe.itemID] = makers
        end
    end
    for _, makers in pairs(ctx.makers) do
        table.sort(makers,function(a,b) return a.spellID < b.spellID end)
    end
    if useAlts and S.MaterialSourceIndex and S.MaterialSources then ctx.sources = S.MaterialSourceIndex() end
    return ctx
end

function S.CarriedCount(id)
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    return count and count(id,false,false,false) or 0
end

local function held(ctx,id,kind)
    local cache = ctx[kind]
    if cache[id] == nil then
        local n = 0
        if kind == "bag" then
            n = S.CarriedCount(id)
        elseif ctx.sources then
            -- The source index subtracts reservations. An intermediate already on
            -- order for this requester still satisfies this part of the shopping plan.
            local status=ctx.sources.status
            n=status and status.outstanding and status.outstanding[id] or 0
            for _, row in ipairs(S.MaterialSources(id,ctx.sources) or {}) do n = n + row.quantity end
        end
        cache[id] = n
    end
    return cache[id]
end

local function quote(ctx,id,n)
    if n == 0 then return 0 end
    local prices = ctx.prices[id] or {}
    ctx.prices[id] = prices
    if prices[n] == nil then
        local api = ctx.api
        local cost = api and api.BuyCost and api.BuyCost(id,n)
        if not cost then
            local unit = api and api.Unit and api.Unit(id)
            local auction = Auctionator and Auctionator.API and Auctionator.API.v1
            if not unit and auction and auction.GetAuctionPriceByItemID then
                unit = auction.GetAuctionPriceByItemID("Profession Steward",id)
            end
            cost = unit and unit > 0 and unit*n
        end
        prices[n] = cost or false
    end
    return prices[n] or nil
end

-- Price one craft at replacement cost, independent of carried and ordered stock.
local function price(fn,...)
    local n = read(fn,...)
    if type(n)=="number" and n>0 and n<1e13 then return n end
end

local function marketPrice(api,id)
    local value = price(api and api.Price,id)
    if value then return value,"AH" end
    local tsm = TSM_API and TSM_API.GetCustomPriceValue
    value = price(tsm,"DBMarket","i:"..id) or price(tsm,"DBRecent","i:"..id)
    if value then return value,"TSM" end
    local auction = Auctionator and Auctionator.API and Auctionator.API.v1
    return price(auction and auction.GetAuctionPriceByItemID,"ProfessionSteward",id),"Auctionator"
end

function S.MarketPrice(id)
    return marketPrice(provider(),id)
end

function S.CraftProfit(recipe)
    if recipe.manual or not recipe.itemID or #recipe.reagents==0 then return end
    local api = provider()
    local cost = 0
    for _,m in ipairs(recipe.reagents) do
        local amount = price(api and api.BuyCost,m.itemID,m.count)
        if not amount then
            local unit = price(api and api.Unit,m.itemID) or marketPrice(api,m.itemID)
            if not unit then return end
            amount = unit*m.count
        end
        cost = cost+amount
    end
    local getter = C_Item and C_Item.GetItemInfo or GetItemInfo
    local vendor,bind
    if getter then
        local _,_,_,_,_,_,_,_,_,_,sell,_,_,binding = getter(recipe.itemID)
        vendor,bind = sell,binding
    end
    local net,source,cut
    if bind~=1 and bind~=4 then
        local unit
        unit,source = marketPrice(api,recipe.itemID)
        cut = read(api and api.AHCut) or 0.05
        if unit then net = math.floor(unit*recipe.yield*(1-cut)+0.5) end
    end
    if vendor and vendor>0 and vendor*recipe.yield>(net or 0) then
        net,source,cut = vendor*recipe.yield,"Vendor",nil
    end
    if not net then return end
    cost = math.ceil(cost)
    return {profit=net-cost,cost=cost,net=net,source=source,cut=cut}
end

local function copyMap(map)
    local out={}
    for k,v in pairs(map) do out[k]=v end
    return out
end

local function fork(state)
    local missing={}
    for id,row in pairs(state.missing) do missing[id]=copyMap(row) end
    return { stock=copyMap(state.stock), made=copyMap(state.made), bagUsed=copyMap(state.bagUsed), alts=copyMap(state.alts), missing=missing,
        steps=copyMap(state.steps), issues=copyMap(state.issues) }
end

local function take(pool,id,available,n)
    if pool[id]==nil then pool[id]=available end
    local use=math.min(pool[id],n)
    pool[id]=pool[id]-use
    return use
end

local function shortage(state,id,n,fromAlt)
    local row=state.missing[id]
    if not row then
        row={itemID=id,name=itemName(id),count=0,fromAlts=0}
        state.missing[id]=row
    end
    row.count=row.count+n
    if fromAlt then row.fromAlts=row.fromAlts+n end
end

local function prices(ctx,state)
    local total,purchase=0,0
    for id,row in pairs(state.missing) do
        local value,outlay=quote(ctx,id,row.count),quote(ctx,id,row.count-row.fromAlts)
        total=total and value and total+value
        purchase=purchase and outlay and purchase+outlay
    end
    return total,purchase
end

local function build(recipe,count,ctx,useBags,useAlts,pool)
    local state={stock=copyMap(pool and pool.stock or {}),made=copyMap(pool and pool.made or {}),
        bagUsed={},alts=copyMap(pool and pool.alts or {}),missing={},steps={},issues={}}
    local ancestors={}
    local craft
    local function need(id,n)
        n=n-take(state.made,id,0,n)
        if n<=0 then return end
        local carried=useBags and held(ctx,id,"bag") or 0
        local used=take(state.stock,id,carried,n)
        if used>0 then state.bagUsed[id]=(state.bagUsed[id] or 0)+used end
        n=n-used
        if useAlts and n>0 then
            local supplied=take(state.alts,id,held(ctx,id,"alt"),n)
            if supplied>0 then shortage(state,id,supplied,true); n=n-supplied end
        end
        if n<=0 then return end
        local candidates={}
        for _,r in ipairs(ctx.makers[id] or {}) do
            -- A reversible conversion must not order its own finished product.
            local cycle=ancestors[r.itemID]
            for _,m in ipairs(r.reagents) do if ancestors[m.itemID] then cycle=true end end
            if not cycle then candidates[#candidates+1]=r end
        end
        if #candidates==0 then shortage(state,id,n); return end
        local initial,best,bestCost,bestTotal=state,nil,nil,nil
        for _,maker in ipairs(candidates) do
            -- Only branch when a character actually knows multiple ways to make the same item.
            if #candidates>1 then state=fork(initial) end
            local crafts=math.ceil(n/maker.yield)
            craft(maker,crafts)
            state.made[id]=state.made[id]+crafts*maker.yield-n
            if #candidates>1 then
                local total,cost=prices(ctx,state)
                total,cost=total or math.huge,cost or math.huge
                if not best or cost<bestCost or (cost==bestCost and total<bestTotal) then
                    best,bestCost,bestTotal=state,cost,total
                end
            end
        end
        if best then state=best end
    end
    craft=function(r,n)
        if r.itemID then ancestors[r.itemID]=true end
        if r.manual then
            state.issues[#state.issues+1]="Check required reagents in the profession window for " .. r.name .. "."
        else
            for _,m in ipairs(r.reagents) do need(m.itemID,m.count*n) end
        end
        if r.itemID then ancestors[r.itemID]=nil end
        state.steps[#state.steps+1]={recipe=r,count=n}
    end
    craft(recipe,count)
    local missing={}
    for _,row in pairs(state.missing) do missing[#missing+1]=row end
    table.sort(missing,function(a,b) return a.itemID<b.itemID end)

    -- Move the total quantity to the first occurrence. Derive the order from
    -- all selected producers first, since a later batch may have added a new dependency.
    local grouped,producers={},{}
    for _,step in ipairs(state.steps) do
        local r=step.recipe
        local total=grouped[r.spellID]
        if total then total.count=total.count+step.count
        else
            grouped[r.spellID]={recipe=r,count=step.count}
            if r.itemID then
                local list=producers[r.itemID] or {}
                list[#list+1]=r.spellID
                producers[r.itemID]=list
            end
        end
    end
    local steps,seen={},{}
    local function emit(step)
        local r=step.recipe
        if seen[r.spellID] then return end
        seen[r.spellID]=true
        for _,m in ipairs(r.reagents) do
            for _,spell in ipairs(producers[m.itemID] or {}) do emit(grouped[spell]) end
        end
        steps[#steps+1]=step
    end
    for _,step in ipairs(state.steps) do emit(grouped[step.recipe.spellID]) end

    local total,purchase=prices(ctx,state)
    if #state.issues>0 then total=nil;purchase=nil end
    if pool and #state.issues==0 then
        pool.stock,pool.alts,pool.made=state.stock,state.alts,state.made
    end
    return {steps=steps,missing=missing,issues=state.issues,cost=total,purchaseCost=purchase,bagUsed=state.bagUsed}
end

function S.Plan(recipe,count,useAlts,rows)
    if not recipe or type(count)~="number" or count~=math.floor(count) or count<1 or count>999 then
        return {steps={},missing={},issues={"Choose a recipe and 1–999 crafts."}}
    end
    local ctx=context(rows or S.Recipes(),useAlts)
    local plan=build(recipe,count,ctx,true,useAlts)
    -- Evaluate each possible next click against the same physical bags. A later
    -- branch can run even when an earlier branch lacks an ingredient.
    local consumers={}
    for _,step in ipairs(plan.steps) do
        local required={}
        for _,m in ipairs(step.recipe.reagents) do
            required[m.itemID]=(required[m.itemID] or 0)+m.count
        end
        step.ready=step.count
        for id,amount in pairs(required) do
            step.ready=math.min(step.ready,math.floor(held(ctx,id,"bag")/amount))
            local list=consumers[id] or {}
            list[#list+1]=step.recipe.name
            consumers[id]=list
        end
    end
    for _,m in ipairs(plan.missing) do
        m.forRecipes=table.concat(consumers[m.itemID] or {},", ")
    end
    return plan
end

-- A project portfolio spends each held unit once. Training outputs can supply a
-- later stage; items being made for a fixed project belong to that project.
function S.ProjectMaterialPlanner(rows)
    local ctx,pool=context(rows,true),{stock={},alts={},made={}}
    return function(recipe,count,useAlts,training,expectedCrafts)
        local plan=build(recipe,count,ctx,true,useAlts,pool)
        if training and recipe.itemID and #plan.issues==0 then
            -- Spare materials are not promised output for a later step.
            pool.made[recipe.itemID]=(pool.made[recipe.itemID] or 0)+(expectedCrafts or count)*(recipe.yield or 1)
        end
        return plan
    end
end

-- An unknown difficulty is different from a confirmed gray recipe.
function S.NoSkillUps(r)
    if not r.known then return false end
    local live=r.live
    if live and live.canSkillUp==false then return true end
    if live and live.relativeDifficulty~=nil then return live.relativeDifficulty==3 end
    local gray=r.thresholds and r.thresholds[4]
    return type(gray)=="number" and gray>0 and r.skill and r.skill>=gray
end

-- The native color wins over stale database thresholds. Intermediate colors
-- interpolate between the yellow and gray thresholds as a base estimate.
local function chance(r,skill,live)
    local t = r.thresholds
    if not skill or (r.cap and skill>=r.cap) then return end
    local color=live and live.relativeDifficulty
    if live and (live.canSkillUp==false or color==3) then return end
    if color==0 then return 1 end
    if type(t)=="table" and t[2] and t[4] and t[4]>t[2] then
        local p=math.min(1,(t[4]-skill)/(t[4]-t[2]))
        local expected=skill>=t[4] and 3 or skill<t[2] and 0 or (t[3] and skill>=t[3]) and 2 or 1
        if p>0 and (color==nil or color==expected) then return p end
    end
    if color==1 then return 0.75 end
    if color==2 then return 0.25 end
end

-- Only the current rank has an observed difficulty color. Reuse today's
-- estimate when the recipe has no recorded difficulty curve.
function S.ForecastTrainingChance(entry,skill)
    local r=entry.recipe
    if skill==r.skill then return entry.chance end
    local t=r.thresholds
    if t and t[2] and t[4] and t[4]>t[2] and (not r.skill or r.skill<t[4]) then
        return chance(r,skill,nil)
    end
    return entry.chance
end

function S.TrainingLess(a,b,fast,preferred)
    local readyA,readyB=(a.onHand or 0)>0,(b.onHand or 0)>0
    if not fast then
        if readyA~=readyB then return readyA end
        if (not not a.supplied)~=(not not b.supplied) then return a.supplied == true end
    end
    -- When both casts are already paid for, favor the better skill gain
    -- before comparing the replacement value of carried materials.
    if (fast or (readyA and readyB)) and a.pointsPerCraft~=b.pointsPerCraft then
        return a.pointsPerCraft>b.pointsPerCraft
    end
    local priorA,priorB=a.recipe.spellID==preferred,b.recipe.spellID==preferred
    if fast and priorA~=priorB then return priorA end
    local ac,bc=a.expectedOutOfPocket or math.huge,b.expectedOutOfPocket or math.huge
    if ac~=bc then return ac<bc end
    ac,bc=a.expectedCost or math.huge,b.expectedCost or math.huge
    if ac~=bc then return ac<bc end
    if a.chance~=b.chance then return a.chance>b.chance end
    if priorA~=priorB then return priorA end
    return recipeLess(a.recipe,b.recipe)
end

function S.ScoreTraining(entry,p)
    entry.chance=p
    entry.pointsPerCraft=p*math.max(1,tonumber(entry.recipe.live and entry.recipe.live.numSkillUps) or 1)
    entry.expectedCost=entry.cost and entry.cost/entry.pointsPerCraft
    entry.expectedOutOfPocket=entry.outOfPocket and entry.outOfPocket/entry.pointsPerCraft
end

function S.Training(profession,rows,fast,useAlts)
    rows=rows or S.Recipes()
    useAlts = useAlts == true
    local ctx,out=context(rows,useAlts),{}
    for _,r in ipairs(rows) do
        local p = chance(r,r.skill,r.live)
        if r.known and p and (not profession or profession==r.profession or profession==r.line) then
            local waiting=ctx.api and ctx.api.ReadyIn and ctx.api.ReadyIn(r.spellID)
            if not (waiting and waiting>0) and not (r.cooldownAt and time and r.cooldownAt>time()) then
                local total=build(r,1,ctx,false,false)
                local actual=build(r,1,ctx,true,useAlts)
                local entry={recipe=r,cost=total.cost,outOfPocket=actual.purchaseCost}
                -- An alt can supply an intermediate even when we could make
                -- it locally. Check our own bags independently of that option.
                local localPlan = useAlts and not fast and build(r,1,ctx,true,false) or actual
                if not fast and not r.manual and r.itemID and #r.reagents>0
                    and #localPlan.issues==0 and #localPlan.missing==0 then
                    local required={}
                    for _,m in ipairs(r.reagents) do
                        required[m.itemID]=(required[m.itemID] or 0)+m.count
                    end
                    local n=999
                    for id,amount in pairs(required) do
                        n=math.min(n,math.floor(held(ctx,id,"bag")/amount))
                    end
                    entry.onHand=n
                    entry.supplied=true
                    entry.outOfPocket=0
                end
                S.ScoreTraining(entry,p)
                out[#out+1]=entry
            end
        end
    end
    table.sort(out,function(a,b) return S.TrainingLess(a,b,fast) end)
    return out
end

function S.CurrentSkill(line)
    local skill = ranks(nil)[line]
    if skill then return skill.rank, skill.maximum end
    local ts = C_TradeSkillUI
    if not ts or read(ts.IsTradeSkillLinked) or read(ts.IsTradeSkillGuild) then return end
    local book = read(ts.GetBaseProfessionInfo)
    if book and lineOf(book.professionID or book.parentProfessionID or book.skillLineID, book.professionName) == line then
        return book.skillLevel, book.maxSkillLevel
    end
end
