local _, S = ...

-- Bag badge idea shamelessly stolen from Glowey's Recipes. Thanks, Glowey!
-- Cache only the live allocation for each project's first step. In particular,
-- don't label items on the strength of a shopping list or a saved alt's plan.
local icons, slots = {}, setmetatable({}, {__mode="k"})
local widgetAPI
local function carried(bag)
    return type(bag)=="number" and bag>=0 and bag<=(NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
end

function S.MaterialBadgesEnabled()
    return not ProfessionStewardReminders or ProfessionStewardReminders.materialBadges~=false
end

local function iconFor(id,bag,index)
    local icon=id and icons[id]
    if not icon or not S.MaterialBadgesEnabled() then return end
    -- Match Bag Steward's allocation across multiple stacks, when known.
    if BagSteward and BagSteward.Decision then
        local row=BagSteward.Decision(bag,index,id)
        if row and row.allocations and (row.professionReserve or 0)<=0 then return end
    end
    return icon
end

local function newIcon(parent, corner)
    -- Daylight shares a holder with other painters. Use a lower sublayer in
    -- the same round footprint so a visible Glowey mark stays on top.
    local icon=parent:CreateTexture(nil,"OVERLAY",nil,5)
    if corner then
        icon:SetSize(14,14)
        icon:SetPoint("TOPLEFT",parent,"TOPLEFT",1,-1)
    else
        icon:SetAllPoints(parent)
    end
    icon:SetTexCoord(.08,.92,.08,.92)
    if parent.CreateMaskTexture and icon.AddMaskTexture then
        local mask=parent:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end
    return icon
end

local function paint(parent,id,bag,index)
    local slot=slots[parent]
    if not slot and not id then return end
    if not slot then slot={}; slots[parent]=slot end
    slot.id,slot.bag,slot.index=id,bag,index
    local texture=iconFor(id,bag,index)
    if texture then
        slot.icon=slot.icon or newIcon(parent,true)
        slot.icon:SetTexture(texture)
        slot.icon:Show()
    elseif slot.icon then
        slot.icon:Hide()
    end
end

-- Forever iterators can yield (index, object) or the object alone.
-- Keep the first return untouched as the loop's control variable.
local function bagObject(first,second)
    if type(first)=="table" then return first end
    if type(second)=="table" then return second end
end

local function paintBlizzard()
    local getID=C_Container and C_Container.GetContainerItemID
    if not getID then return end
    local function visit(frame)
        if not (frame and frame.EnumerateValidItems and frame.IsShown and frame:IsShown()) then return end
        for first,second in frame:EnumerateValidItems() do
            local button=bagObject(first,second)
            if button and button.GetBagID and button.GetID then
                local bag,index=button:GetBagID(),button:GetID()
                local id=carried(bag) and type(index)=="number" and index>0 and getID(bag,index)
                paint(button,id or nil,bag,index)
            end
        end
    end
    if ContainerFrameUtil_EnumerateContainerFrames then
        for first,second in ContainerFrameUtil_EnumerateContainerFrames() do
            local frame=bagObject(first,second)
            if frame~=ContainerFrameCombinedBags then visit(frame) end
        end
    end
    visit(ContainerFrameCombinedBags)
end

local function refresh()
    for parent,slot in pairs(slots) do paint(parent,slot.id,slot.bag,slot.index) end
    paintBlizzard()
    if widgetAPI and widgetAPI.RequestItemButtonsRefresh then widgetAPI.RequestItemButtonsRefresh() end
end

function S.SetMaterialBadges(enabled)
    ProfessionStewardReminders=ProfessionStewardReminders or {}
    ProfessionStewardReminders.materialBadges=enabled
    if S.materialToggle then S.materialToggle:SetChecked(enabled) end
    refresh()
end

function S.UpdateMaterialBadges(record)
    local totals, nextIcons = {}, {}
    for _,project in pairs(record.projects) do
        local step=not project.unavailable and project.stages[1]
        local line=step and (project.line or step.line)
        if line then
            for id,item in pairs(step.materials) do
                if item.have>0 then
                    local byLine=totals[id] or {}
                    totals[id]=byLine
                    byLine[line]=(byLine[line] or 0)+item.have
                end
            end
        end
    end
    local textures={}
    for id,byLine in pairs(totals) do
        local best,quantity=nil,0
        for line,n in pairs(byLine) do
            if n>quantity or (n==quantity and line<best) then best,quantity=line,n end
        end
        if textures[best]==nil then
            local ok,texture=pcall(S.TrainingIcon,best)
            if (not ok or not texture) and S.ProfessionRows then
                for _,skill in ipairs(S.ProfessionRows()) do
                    if skill.line==best and skill.icon and skill.icon~=0 then texture=skill.icon; ok=true; break end
                end
            end
            textures[best]=ok and texture or false
        end
        if textures[best] then nextIcons[id]=textures[best] end
    end
    local previous=icons
    icons=nextIcons
    for id,icon in pairs(previous) do if icons[id]~=icon then return refresh() end end
    for id in pairs(icons) do if not previous[id] then return refresh() end end
end

function S.RegisterMaterialBadges()
    local api=DaylightUI and DaylightUI.API
    local plugin=api and api.For and api.For("ProfessionSteward")
    if plugin and plugin.Paint and api.Attach then
        plugin.Paint("bagslot",function(button,_,info)
            local holder=api.Attach(button)
            if holder then
                local id=info and carried(info.bag) and info.itemID or nil
                paint(holder,id,info and info.bag,info and info.slot)
            end
        end)
    end
    -- Daylight also emulates Baganator. Only register with the real bag host.
    local bag=Baganator and not Baganator.DaylightUI and Baganator.API
    if bag and bag.RegisterCornerWidget then
        local route=bag.GetCurrentCornerForWidget and bag.GetCurrentCornerForWidget("bagsteward_route")
        local right=route=="top_left" or (not route and BagSteward)
        bag.RegisterCornerWidget("Profession Steward: reserved materials","professionsteward_materials",
            function(frame,details)
                local loc=details.itemLocation
                local texture=loc and carried(loc.bagID) and iconFor(details.itemID,loc.bagID,loc.slotIndex)
                if not texture then return false end
                frame.mark:SetTexture(texture)
                return true
            end,
            function(parent)
                local frame=CreateFrame("Frame",nil,parent)
                frame:SetSize(14,14)
                frame.mark=newIcon(frame,false)
                return frame
            end,{corner=right and "top_right" or "top_left",priority=2},true)
        widgetAPI=bag
    end
    if BagSteward and BagSteward.OnDecisionsChanged then
        BagSteward.OnDecisionsChanged(function()
            if next(icons) and S.MaterialBadgesEnabled() then refresh() end
        end)
    end
    local pending
    local function afterLayout()
        if pending then return end
        pending=true
        C_Timer.After(0,function() pending=nil; paintBlizzard() end)
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("ContainerFrame.OpenBag",afterLayout,S)
    end
    local events=CreateFrame("Frame")
    events:RegisterEvent("BAG_UPDATE_DELAYED")
    events:SetScript("OnEvent",afterLayout)
end
