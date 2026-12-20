local _, S = ...
local A, spell = S.Appearance, 13262
local ui, current, pending
local skipped, filter = {}, {}
local function blocked()
    return InCombatLockdown and InCombatLockdown()
end

function S.CanDisenchant()
    return (IsPlayerSpell and IsPlayerSpell(spell)) or (IsSpellKnown and IsSpellKnown(spell)) or false
end

-- Never scan worn gear, bank slots or a cursor item. Re-read this exact
-- bag slot in PreClick, even if a bag event is still queued.
local function candidate(bag,slot)
    local info=C_Container.GetContainerItemInfo(bag,slot)
    if not info or info.isLocked or info.stackCount~=1 or not info.hyperlink then return end
    local name,_,quality,_,_,_,_,_,equip,icon,sell,class,_,bind=C_Item.GetItemInfo(info.hyperlink)
    if not name or not quality or quality<2 or quality>4 or (class~=2 and class~=4)
        or not equip or equip=="" or equip=="INVTYPE_BODY" or equip=="INVTYPE_TABARD"
        or equip=="INVTYPE_THROWN" or bind==4 or info.hasNoValue or not sell or sell<=0 then return end
    if filter.green and quality~=2 or filter.unbound and info.isBound~=false then return end
    if C_Container.GetContainerItemQuestInfo then
        local quest=C_Container.GetContainerItemQuestInfo(bag,slot)
        if quest and (quest.isQuestItem or quest.questID) then return end
    end
    local location=ItemLocation:CreateFromBagAndSlot(bag,slot)
    if C_Item.IsItemDisenchantable and not C_Item.IsItemDisenchantable(info.hyperlink) then return end
    local guid=C_Item.GetItemGUID(location)
    if not guid or skipped[guid] then return end
    return {bag=bag,slot=slot,guid=guid,id=info.itemID,link=info.hyperlink,icon=icon,
        quality=quality,sell=sell,bound=info.isBound}
end

local function scan()
    local rows={}
    if S.CanDisenchant() then
        for bag=0,NUM_BAG_SLOTS do
            for slot=1,C_Container.GetContainerNumSlots(bag) do
                local item=candidate(bag,slot)
                if item then rows[#rows+1]=item end
            end
        end
    end
    table.sort(rows,function(a,b)
        if a.quality~=b.quality then return a.quality<b.quality end
        if a.sell~=b.sell then return a.sell<b.sell end
        if a.bag~=b.bag then return a.bag<b.bag end
        return a.slot<b.slot
    end)
    return rows
end

local function render()
    if not ui or not ui:IsShown() then return end
    if not blocked() then ui.secure:SetEnabled(false) end
    if GameTooltip and GameTooltip:IsOwned(ui.preview) then GameTooltip:Hide() end
    if blocked() then
        ui.status:SetText("Paused in combat")
        return
    end
    if pending then
        ui.status:SetText("Waiting for the cast and loot…")
        ui.secure:SetEnabled(false)
        A.Enable(ui.action,false)
        A.Enable(ui.skip,false)
        return
    end
    local rows=scan()
    local first=rows[1]
    -- A new drop or price refresh must not jump ahead of the item being read.
    for _,item in ipairs(rows) do
        if current and item.guid==current.guid then first=item; break end
    end
    current=first
    ui.icon:SetTexture(first and first.icon or 132853)
    ui.name:SetText(first and first.link or (S.CanDisenchant() and "No matching gear in your bags" or "Learn Disenchant to use this tool"))
    local price,source
    if first then price,source=S.MarketPrice(first.id) end
    ui.value:SetText(first and ("Vendor  "..S.FormatMoney(first.sell)
        ..(price and ("    "..source.."  "..S.FormatMoney(price)) or "")) or "")
    ui.status:SetText(#rows.." in queue"..(first and first.bound and "   ·   Soulbound" or ""))
    ui.nextItem:SetText(rows[2] and ("Next   "..(rows[2]==first and rows[1] or rows[2]).link) or "")
    local ready=first~=nil and not pending
    A.Enable(ui.action,ready)
    ui.secure:SetEnabled(ready)
    A.Enable(ui.skip,ready)
    ui.undo:SetShown(next(skipped)~=nil)
    ui.green:SetText(filter.green and "Greens only" or "All qualities")
    ui.unbound:SetText(filter.unbound and "Unbound only" or "Include bound")
end

local function prepare(self)
    if blocked() then return end
    self:SetAttribute("macrotext","")
    if not current or pending or not S.CanDisenchant() or SpellIsTargeting() or GetCursorInfo()
        or UnitCastingInfo("player") or UnitChannelInfo("player") or IsModifierKeyDown() then return end
    if C_Spell.IsSpellUsable and not C_Spell.IsSpellUsable(spell) then return end
    local cooldown=C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(spell)
    if cooldown and (cooldown.isEnabled==false or (cooldown.duration or 0)>0) then return end
    local item=candidate(current.bag,current.slot)
    local spellName=C_Spell.GetSpellName(spell)
    if not item or current.guid~=item.guid or current.link~=item.link or not spellName then
        render()
        return
    end
    -- Arm just this hardware click. There is no stored macro or automatic retry.
    pending=item
    self:SetAttribute("macrotext",("/cast %s\n/use %d %d"):format(spellName,item.bag,item.slot))
    C_Timer.After(6,function()
        if pending==item then pending=nil; render() end
    end)
end

local function build()
    ui=CreateFrame("Frame","ProfessionStewardDisenchant",UIParent,"BackdropTemplate")
    ui:Hide()
    ui:SetSize(364,191)
    ui:SetPoint("CENTER",UIParent,"CENTER",0,52)
    ui:SetClampedToScreen(true)
    ui:SetFrameStrata("DIALOG")
    ui:EnableMouse(true)
    ui:SetMovable(true)
    ui:RegisterForDrag("LeftButton")
    ui:SetScript("OnDragStart",function() if not blocked() then ui:StartMoving() end end)
    ui:SetScript("OnDragStop",function() ui:StopMovingOrSizing() end)
    A.Panel(ui,true)
    local close=A.Close(ui)
    close:SetPoint("TOPRIGHT",-7,-7)
    close:SetScript("OnClick",function() if not blocked() then ui:Hide() end end)
    local function text(x,y,w,font,color)
        local t=A.Text(ui,font or "GameFontHighlight")
        t:SetPoint("TOPLEFT",x,-y)
        t:SetWidth(w)
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        t:SetTextColor(unpack(color or A.text))
        return t
    end
    text(15,13,315,"GameFontNormalLarge",A.title):SetText("Profession Steward  ·  Disenchant")
    local item=CreateFrame("Frame",nil,ui)
    ui.preview=item
    item:SetPoint("TOPLEFT",15,-40)
    item:SetSize(332,42)
    item:EnableMouse(true)
    item:SetScript("OnEnter",function(frame)
        if not current then return end
        GameTooltip:SetOwner(frame,"ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(current.link)
        GameTooltip:Show()
    end)
    item:SetScript("OnLeave",function() if GameTooltip:IsOwned(item) then GameTooltip:Hide() end end)
    ui.icon=item:CreateTexture(nil,"ARTWORK")
    ui.icon:SetSize(40,40)
    ui.icon:SetPoint("LEFT")
    ui.name=text(65,42,284)
    ui.value=text(65,63,284,"GameFontHighlightSmall",A.muted)
    ui.status=text(15,91,335,nil,A.accent)
    ui.nextItem=text(15,111,335,"GameFontHighlightSmall",A.muted)
    ui.action=A.Button(ui,"Disenchant",198,function() end,true)
    ui.action:SetPoint("TOPLEFT",15,-133)
    local secure=CreateFrame("Button",nil,ui,"SecureActionButtonTemplate")
    ui.secure=secure
    secure:SetEnabled(false)
    secure:SetAllPoints(ui.action)
    secure:SetFrameLevel(ui.action:GetFrameLevel()+2)
    secure:SetAttribute("type","macro")
    secure:SetAttribute("macrotext","")
    secure:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
    secure:SetScript("PreClick",prepare)
    secure:SetScript("PostClick",function(self)
        if not blocked() then self:SetAttribute("macrotext",""); render() end
    end)
    ui.skip=A.Button(ui,"Skip",128,function()
        if not blocked() and current and not pending then skipped[current.guid]=true; render() end
    end)
    ui.skip:SetPoint("TOPLEFT",221,-133)
    ui.undo=A.Button(ui,"Restore skipped",128,function()
        if not blocked() then skipped={}; render() end
    end)
    ui.undo:SetPoint("TOPLEFT",221,-161)
    local options=A.Button(ui,"Filters",100,function()
        if blocked() then return end
        local show=not ui.green:IsShown()
        ui.green:SetShown(show)
        ui.unbound:SetShown(show)
        ui:SetHeight(show and 225 or 191)
    end)
    options:SetPoint("TOPLEFT",15,-161)
    local function selector(key,x)
        local b=A.Button(ui,"",162,function()
            if not blocked() then filter[key]=not filter[key]; render() end
        end)
        b:SetPoint("TOPLEFT",x,-192)
        b:Hide()
        return b
    end
    ui.green=selector("green",15)
    ui.unbound=selector("unbound",187)
    ui:SetScript("OnHide",function() current=nil; skipped={} end)
    for _,event in ipairs({"BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED","GET_ITEM_INFO_RECEIVED",
            "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","LOOT_CLOSED","SPELLS_CHANGED"}) do
        ui:RegisterEvent(event)
    end
    for _,suffix in ipairs({"FAILED","INTERRUPTED","SUCCEEDED"}) do
        ui:RegisterUnitEvent("UNIT_SPELLCAST_"..suffix,"player")
    end
    ui:SetScript("OnEvent",function(_,event,unit,cast,id)
        if event:find("^UNIT_") then
            if not pending or id~=spell then return end
            if event=="UNIT_SPELLCAST_SUCCEEDED" then pending.done=true
            else pending=nil end
        end
        if pending and pending.done and (event=="BAG_UPDATE_DELAYED" or event=="LOOT_CLOSED") then
            local loc=ItemLocation:CreateFromBagAndSlot(pending.bag,pending.slot)
            if not C_Item.DoesItemExist(loc) or C_Item.GetItemGUID(loc)~=pending.guid then pending=nil end
        end
        if ui:IsShown() and not ui.queued then
            ui.queued=true
            C_Timer.After(0,function() ui.queued=nil; render() end)
        end
    end)
end

function S.OpenDisenchant()
    if blocked() then return end
    if not ui then build() end
    ui.secure:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "LeftButtonDown" or "LeftButtonUp")
    ui:Show()
    render()
end
