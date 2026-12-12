local _, S = ...

local function positive(n)
    return type(n) == "number" and n > 0 and n < math.huge and n == math.floor(n)
end

local function mailAPI()
    local api = MailStewardOrderAPI
    if api and api.MaterialStatus and api.PlaceMaterialOrders then return api end
end

-- Inventory is indexed once per review. A.Inventory chooses the freshest
-- eligible snapshot for each location. Mail and the shared bank have no owner
-- who can promise those units to the requester.
function S.MaterialSourceIndex()
    local api = mailAPI()
    local status = api and api.MaterialStatus() or {outstanding={}, reserved={}}
    local index = {status=status, byItem={}}
    local a = AltSteward
    if not (a and a.db and a.MailRecipients and a.Inventory) then return index end
    for _, alt in ipairs(a.MailRecipients()) do
        local totals, observed = {}, {}
        for _, location in ipairs({"bags", "bank"}) do
            local stock = a.Inventory(alt, location)
            if stock and stock.at and stock.at > 0 and type(stock.items) == "table" then
                for _, item in ipairs(stock.items) do
                    if positive(item.id) and positive(item.count) and not item.bound and not item.isBound then
                        totals[item.id] = (totals[item.id] or 0) + item.count
                        observed[item.id] = math.min(observed[item.id] or stock.at, stock.at)
                    end
                end
            end
        end
        local reserved = status.reserved[alt.guid] or {}
        for id, total in pairs(totals) do
            local free = total - (reserved[id] or 0)
            if free > 0 then
                local sources = index.byItem[id] or {}
                index.byItem[id] = sources
                sources[#sources+1] = {guid=alt.guid, name=alt.name, quantity=free, observedAt=observed[id]}
            end
        end
    end
    for _, sources in pairs(index.byItem) do
        table.sort(sources, function(a,b)
            if a.quantity ~= b.quantity then return a.quantity > b.quantity end
            return a.guid < b.guid
        end)
    end
    return index
end

local function mailable(id)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    if not info then return true end
    local binding = select(14, info(id))
    return binding ~= 1 and binding ~= 4
end

function S.MaterialSources(itemID, index)
    if not mailable(itemID) then return {} end
    return (index or S.MaterialSourceIndex()).byItem[itemID] or {}
end

local function normalized(shortages)
    local items, byID = {}, {}
    for _, row in ipairs(shortages or {}) do
        local id, quantity = row.itemID, row.count or row.quantity
        if positive(id) and positive(quantity) then
            local item = byID[id]
            if not item then
                item = {itemID=id, name=row.name or ("Item "..id), quantity=0}
                byID[id], items[#items+1] = item, item
            end
            item.quantity = item.quantity + quantity
        end
    end
    table.sort(items, function(a,b) return a.itemID < b.itemID end)
    return items
end

function S.MaterialReview(shortages, useAlts)
    local index = S.MaterialSourceIndex()
    local status = index.status
    local result = {lines={}, requests={}, shopping={}, open={}, requesterGUID=status.requesterGUID, useAlts=useAlts ~= false}
    local function add(item, qty, kind, recipient, guid, at)
        local line = {itemID=item.itemID, name=item.name, quantity=qty, kind=kind,
            recipient=recipient, guid=guid, observedAt=at, expected=status.outstanding[item.itemID] or 0}
        result.lines[#result.lines+1] = line
        if kind == "open" then result.open[#result.open+1] = line end
        if kind == "shopping" then result.shopping[#result.shopping+1] = line end
        if kind == "stock" or kind == "shopping" then result.requests[#result.requests+1] = line end
    end
    for _, item in ipairs(normalized(shortages)) do
        local pending = math.min(status.outstanding[item.itemID] or 0, item.quantity)
        if pending > 0 then add(item, pending, "open", "Already requested") end
        local left = item.quantity - pending
        if mailAPI() and status.requesterGUID and left > 0 and mailable(item.itemID) then
            local sources = result.useAlts and S.MaterialSources(item.itemID, index) or {}
            for _, source in ipairs(sources) do
                local take = math.min(left, source.quantity)
                add(item, take, "stock", source.name, source.guid, source.observedAt)
                left = left - take
                if left == 0 then break end
            end
            if left > 0 and status.bankGUID and status.bankGUID ~= status.requesterGUID then
                add(item, left, "shopping", status.bankName, status.bankGUID)
                left = 0
            end
        end
        if left > 0 then
            local reason
            if not mailAPI() then reason = "Enable the updated Mail Steward"
            elseif not mailable(item.itemID) then reason = "Personal or quest item"
            elseif status.bankGUID == status.requesterGUID and status.requesterGUID then reason = "Shop on this character"
            else reason = "Choose a recorded bank alt in Mail Steward" end
            add(item, left, "unassigned", reason)
            result.reason = reason
        end
    end
    return result
end

-- Review clicks may be separated by a bag update, cancellation or bank-alt
-- change. Never quietly place a different request from the one on screen.
function S.PlaceMaterialOrders(previous, shortages)
    if not mailAPI() then return false, "Enable the updated Mail Steward to request materials." end
    local current = S.MaterialReview(shortages, previous and previous.useAlts)
    local changed = not previous or current.requesterGUID ~= previous.requesterGUID or #current.lines ~= #previous.lines
    if not changed then
        for i, row in ipairs(current.lines) do
            local old = previous.lines[i]
            if row.guid ~= old.guid or row.kind ~= old.kind or row.itemID ~= old.itemID
                or row.quantity ~= old.quantity or row.expected ~= old.expected or row.recipient ~= old.recipient then
                changed = true
                break
            end
        end
    end
    if changed then return false, "Materials or suppliers changed. Review the updated list." end
    if #current.requests == 0 then return false, current.reason or "No new materials to request." end
    return mailAPI().PlaceMaterialOrders(current.requests, current.requesterGUID)
end

function S.SaveShoppingList(shortages)
    local api = mailAPI()
    local pending = api and api.MaterialStatus().outstanding or {}
    local items = {}
    for _, row in ipairs(normalized(shortages)) do
        row.quantity = row.quantity - (pending[row.itemID] or 0)
        if row.quantity > 0 and mailable(row.itemID) then items[#items+1] = row end
    end
    local name = UnitName("player")
    if not name then return false, "Waiting for your character information." end
    local listName = "Profession Steward - "..name
    if api and api.ExportShoppingList then return api.ExportShoppingList(listName, items) end
    -- A solo crafter can also export a purchase list with only Auctionator loaded.
    local auction = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (auction and auction.CreateShoppingList and auction.ConvertToSearchString) then
        return false, "Enable Auctionator to save a shopping list."
    end
    if #items == 0 then return false, "Nothing to add to a shopping list." end
    local terms = {}
    for _, row in ipairs(items) do
        local itemName = (C_Item and C_Item.GetItemInfo or GetItemInfo)(row.itemID)
        if not itemName then
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(row.itemID) end
            return false, "Waiting for item details. Try again in a moment."
        end
        local ok, term = pcall(auction.ConvertToSearchString, "Profession Steward",
            {searchString=itemName, isExact=true, quantity=row.quantity})
        if not ok or not term then return false, "Auctionator could not prepare a search for "..itemName.."." end
        terms[#terms+1] = term
    end
    local ok = pcall(auction.CreateShoppingList, "Profession Steward", listName, terms)
    return ok, ok and ("Saved Auctionator list: "..listName) or "Auctionator could not save the shopping list."
end
