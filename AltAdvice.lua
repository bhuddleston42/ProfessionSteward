local _, S = ...

local gearLines = { [164]=true, [165]=true, [197]=true, [202]=true }
local classID = { WARRIOR=1, PALADIN=2, HUNTER=3, ROGUE=4, PRIEST=5, SHAMAN=7, MAGE=8, WARLOCK=9, DRUID=11 }
local sendableBind = { [0]=true, [2]=true, [3]=true }

local function itemInfo(id)
    local getter = C_Item and C_Item.GetItemInfo or GetItemInfo
    if not getter then return end
    local name, link, _, _, level, _, _, _, _, _, _, class, _, bind = getter(id)
    if name and link then return { name=name, link=link, level=level, class=class, bind=bind } end
end

local function altAPI()
    return AltSteward and AltSteward.db and AltSteward.Characters and AltSteward
end

local function age(A, at)
    return A.Age and A.Age(at) or "date unknown"
end

local function advice(kind, recipe, character, title, detail)
    return { kind=kind, recipe=recipe, itemID=recipe and recipe.itemID, spellID=recipe and recipe.spellID,
        guid=character.guid, name=character.name, title=title, detail=detail }
end

local function skillFor(c, line)
    for _, skill in ipairs(c.skills or {}) do
        if skill.line == line then return skill end
    end
end

local function equipmentReason(A, upgrade)
    local previous = upgrade.previousLink and (" · Replaces "..upgrade.previousLink) or ""
    return upgrade.reason..previous.." · Gear "..age(A,upgrade.at)
end

-- These are the trainer gates for the four primary equipment-making professions in Forever.
local rankGates = {
    [75]={skill=50,level=10,cap=150}, [150]={skill=125,level=20,cap=225}, [225]={skill=200,level=35,cap=300},
}

function S.AltReadiness(recipes)
    local A = altAPI()
    if not A then return {}, "Enable Alt Steward to compare recorded professions and equipment." end
    local rows, craftLines, record = {}, {}, {}
    for _, c in ipairs(A.Characters()) do
        for _, skill in ipairs(c.skills or {}) do
            if gearLines[skill.line] and c.level and skill.rank and skill.maximum and (c.skillsAt or c.professionsAt) then
                craftLines[skill.line] = true
                local gate = rankGates[skill.maximum]
                if gate and c.level >= gate.level then
                    local step = skill.rank >= gate.skill and ("Train the next rank for a cap of "..gate.cap)
                        or ("Reach "..gate.skill.." skill for the next rank")
                    local row = advice("rank", nil, c, c.name.." · "..skill.name, step..
                        (" · Level %d · %d/%d skill · %s"):format(c.level,skill.rank,skill.maximum,age(A,c.skillsAt or c.professionsAt)))
                    row.profession = skill.name
                    rows[#rows+1] = row
                end
            end
        end
    end

    local pool = A.EquipmentUpgradeRecipients and A.EquipmentUpgradeRecipients()
    -- Compare only outputs from a profession an observed character has. Keep the closest
    -- useful skill milestone for each character/profession, including two-slot upgrades.
    for _, recipe in ipairs(recipes or {}) do
        if pool and #pool > 0 and recipe.itemID and craftLines[recipe.line] and recipe.requiredSkill then
            local eligible = { facts=pool.facts, scores=pool.scores }
            for _, recipient in ipairs(pool) do
                local c = recipient.character
                local skill = skillFor(c,recipe.line)
                if skill and skill.rank and skill.maximum and (c.skillsAt or c.professionsAt)
                    and recipe.requiredSkill > skill.rank and recipe.requiredSkill <= skill.maximum then
                    eligible[#eligible+1] = recipient
                end
            end
            local info = #eligible > 0 and itemInfo(recipe.itemID)
            if info and (info.class == 2 or info.class == 4) then
                for _, upgrade in ipairs(A.EquipmentUpgradeSlots(info.link,eligible)) do
                    local key = upgrade.guid..":"..recipe.line
                    local best = record[key]
                    if not best or recipe.requiredSkill < best.recipe.requiredSkill or
                        (recipe.requiredSkill == best.recipe.requiredSkill and (upgrade.gain > best.gain or
                        (upgrade.gain == best.gain and recipe.spellID < best.spellID))) then
                        local c
                        for _, recipient in ipairs(eligible) do
                            if recipient.character.guid == upgrade.guid then c = recipient.character; break end
                        end
                        local skill = skillFor(c,recipe.line)
                        local detail = ("Level %d · %s %d to %d · %s"):format(c.level,skill.name,skill.rank,
                            recipe.requiredSkill,equipmentReason(A,upgrade))
                        record[key] = advice("skill",recipe,c,c.name.." · "..info.name,detail)
                        record[key].gain, record[key].profession = upgrade.gain, skill.name
                    end
                end
            end
        end
    end
    for _, row in pairs(record) do rows[#rows+1] = row end
    table.sort(rows,function(a,b) if a.name ~= b.name then return a.name < b.name end return a.title < b.title end)
    return rows, "No next-rank or self-gear milestone found in recorded professions. Open each alt’s profession to update it."
end

local function inventory(A,c)
    local ids, bagsAt = {}, nil
    for _, location in ipairs({"bags","bank","mail"}) do
        local snapshot = A.Inventory(c,location)
        if snapshot and snapshot.at and snapshot.at > 0 and type(snapshot.items) == "table" then
            if location=="bags" then bagsAt = snapshot.at end
            for _, item in ipairs(snapshot.items) do
                if item.id and (item.count or 0) > 0 and (not item.expires or item.expires > A.Now()) then ids[item.id]=true end
            end
        end
    end
    return ids,bagsAt
end

-- ItemTree's player verdict belongs to the person logged in. Use its structured food
-- effects with the recipient's recorded class, skill and level instead.
local function supplies()
    local C = ItemTree and ItemTree.Consumables
    if not (C and C.Facts and C.BuffFood and C.WantedBuffKinds and C.UsableNow and C.Module) then return end
    local module = C.Module()
    if not module then return end
    local cache = {}
    local function effect(id)
        if cache[id] == nil then
            local facts = C.Facts(id,module)
            local useful = facts and ((facts.kind=="potion" and (facts.health or 0)>0)
                or facts.kind=="food" or facts.kind=="drink")
            if useful then
                local row = ItemTree.Data and ItemTree.Data.GetItem and ItemTree.Data:GetItem(id)
                local info = not row and itemInfo(id)
                cache[id]={facts=facts,row=row or (info and {rl=info.level})}
            else cache[id]=false end
        end
        return cache[id]
    end
    return function(id,c)
        local value=effect(id)
        if not value or not c.level then return end
        local facts,row=value.facts,value.row
        if not row then return nil,nil,nil,true end
        if not C.UsableNow(facts,row,c.level,function(line) local s=skillFor(c,line);return s and s.rank end) then return end
        if facts.kind=="potion" then return "health",facts.health,"healing potion" end
        local class = classID[c.class]
        if not class or not C.BuffFood(facts,class,c.level,row,{}) then return end
        local kinds=C.WantedBuffKinds(facts,class,{})
        local kind=kinds[1]
        if not kind then return end
        local intellect = C.STAT_KINDS and C.STAT_KINDS[5]
        local label = kind==intellect and "Intellect food" or "class-useful buff food"
        return "food:"..table.concat(kinds,","),facts.amounts and facts.amounts[kind] or 1,label
    end
end

function S.AltCrafts(recipes)
    local A=altAPI()
    if not (A and A.MailRecipients) then return {}, "Enable Alt Steward and visit your alts to find useful crafts." end
    local rows, byGUID, stock, candidates, orders = {}, {}, {}, {}, {}
    local classify=supplies()
    local status=MailStewardOrderAPI and MailStewardOrderAPI.MaterialStatus and MailStewardOrderAPI.MaterialStatus()
    local bankGUID=status and status.bankGUID
    for _,c in ipairs(A.MailRecipients()) do
        byGUID[c.guid]=c
        local ids,at=inventory(A,c)
        local have,unresolved={},false
        if classify and at then
            for id in pairs(ids) do
                local family,strength,_,pending=classify(id,c)
                unresolved=unresolved or pending
                if family then have[family]=math.max(have[family] or 0,strength) end
            end
        end
        stock[c.guid]={ids=ids,at=at,have=have,unresolved=unresolved}
    end
    for _,order in ipairs(MailStewardOrderAPI and MailStewardOrderAPI.OpenOrders and MailStewardOrderAPI.OpenOrders() or {}) do
        if order.fulfiller and byGUID[order.requesterGUID] and order.kind~="shopping" and order.kind~="craftSupply" and (order.remaining or 0)>0 then
            local key=order.requesterGUID..":"..order.itemID
            orders[key]=(orders[key] or 0)+math.max(0,order.remaining-(order.carried or 0)-(order.staged or 0))
            if classify then
                local family=classify(order.itemID,byGUID[order.requesterGUID])
                if family then stock[order.requesterGUID].have[family]=true end
            end
        end
    end
    local pool=A.EquipmentUpgradeRecipients and A.EquipmentUpgradeRecipients()
    local seen={}
    for _,recipe in ipairs(recipes or {}) do
        local id=recipe.itemID
        if recipe.known and id and not seen[id] then
            local info=itemInfo(id)
            if info and sendableBind[info.bind] then
                seen[id]=true
                local done={}
                for guid,c in pairs(byGUID) do
                    local required=orders[guid..":"..id]
                    if required then
                        done[guid]=true
                        if required>0 then
                            local row=advice("order",recipe,c,info.name.." for "..c.name,
                                "Mail Steward order · "..required.." still to provide")
                            row.count=required
                            rows[#rows+1]=row
                        end
                    elseif guid~=bankGUID and classify and info.class==0 and stock[guid].at and not stock[guid].unresolved and not stock[guid].ids[id] then
                        local family,strength,label=classify(id,c)
                        if family and not stock[guid].have[family] then
                            local key=guid..":"..family
                            local prior=candidates[key]
                            if not prior or strength>prior.strength or strength==prior.strength and id<prior.itemID then
                                local row=advice("supply",recipe,c,info.name.." for "..c.name,
                                    ("%s · None of this item recorded · Bags %s"):format(label,age(A,stock[guid].at)))
                                row.strength=strength
                                candidates[key]=row
                            end
                        end
                    end
                end
                if pool and (info.class==2 or info.class==4) then
                    for _,u in ipairs(A.EquipmentUpgradeSlots(info.link,pool)) do
                        if byGUID[u.guid] and not done[u.guid] then
                            done[u.guid]=true
                            rows[#rows+1]=advice("gear",recipe,byGUID[u.guid],info.name.." for "..u.name,equipmentReason(A,u))
                        end
                    end
                end
            end
        end
    end
    for _,row in pairs(candidates) do rows[#rows+1]=row end
    local priority={order=1,gear=2,supply=3}
    table.sort(rows,function(a,b)
        if a.kind~=b.kind then return priority[a.kind]<priority[b.kind] end
        if a.name~=b.name then return a.name<b.name end
        return a.title<b.title
    end)
    return rows,"No matching orders or upgrades in recorded gear and supplies. ItemTree adds potion and buff-food checks."
end
