local _, S = ...
local A = {}
S.Appearance = A
local daylight, forge, ellesmere

function A.ReadHost()
    local d = DaylightUI and DaylightUI.API
    daylight = d and d.major == 1 and d.Skin and d.Text and d.Button and d
    forge = not daylight and ForeverForge and ForeverForge.Media and ForeverForge.Widgets
        and C_AddOns and C_AddOns.IsAddOnLoaded("ForeverForge_UI") and ForeverForge
    ellesmere = not daylight and not forge and EllesmereUI
    local palette = forge and forge.Media:Palette() or {}
    local ink = daylight and daylight.Colors() or {}
    A.accent = daylight and {daylight.Accent()} or palette.accent
        or (ellesmere and ellesmere.GetAccentColor and {ellesmere.GetAccentColor()}) or {1,.82,.38}
    A.text = ink.TEXT or palette.text or {.96,.94,.89}
    A.muted = ink.LABEL or palette.textDim or {.77,.75,.71}
    A.title = ink.TITLE or A.accent
    A.host = daylight and "Daylight" or forge and "ForeverForge" or ellesmere and "Ellesmere UI" or "Blizzard"
end

local white = [[Interface\Buttons\WHITE8X8]]
function A.Panel(f, window)
    if daylight then daylight.Skin(f,{window=window,noBevel=not window,bgAlpha=.98}); return end
    if forge then
        forge.Media:CreatePanel(f,window and "hud" or "inset")
        local fill = f:CreateTexture(nil,"BACKGROUND",nil,-8)
        fill:SetPoint("TOPLEFT",2,-2); fill:SetPoint("BOTTOMRIGHT",-2,2)
        fill:SetColorTexture(.035,.037,.041,.98)
        return
    end
    f:SetBackdrop({bgFile=white,edgeFile=ellesmere and white or [[Interface\Tooltips\UI-Tooltip-Border]],
        edgeSize=ellesmere and 1 or 12,insets={left=2,right=2,top=2,bottom=2}})
    f:SetBackdropColor(.065,.06,.058,.98)
    f:SetBackdropBorderColor(.48,.44,.38,1)
    if ellesmere and window then
        local rule = f:CreateTexture(nil,"BORDER")
        rule:SetPoint("TOPLEFT",1,-1); rule:SetPoint("TOPRIGHT",-1,-1); rule:SetHeight(2)
        rule:SetColorTexture(unpack(A.accent))
    end
end

local sizes = {GameFontNormalLarge={"title",19}, GameFontHighlightSmall={"small",12}, GameFontHighlight={"body",13}}
function A.Text(parent, font)
    local size = sizes[font]
    if daylight then return daylight.Text(parent,size[1],"LEFT") end
    local t = parent:CreateFontString(nil,"OVERLAY",font)
    local path = forge and forge.Media:FontFor(size[1]=="title" and "display" or "body")
        or ellesmere and size[1]=="title" and ellesmere.GetFontPath and ellesmere.GetFontPath()
    if path then t:SetFont(path,size[2],ellesmere and ellesmere.GetFontOutlineFlag and ellesmere.GetFontOutlineFlag() or "") end
    return t
end

function A.Button(parent, text, width, fn, primary)
    local b, hostAction
    if daylight then
        b = daylight.Button(parent,text,25)
        b.SetText = function(self, value) self.text:SetText(value) end
        hostAction = primary and daylight.MainButton and daylight.MainButton(b,true)
    elseif forge then
        b = forge.Widgets:Button(parent,text,primary and "primary" or "ghost",width,25)
        hostAction = primary and not (forge.Media.IsBlizzard and forge.Media:IsBlizzard())
    elseif ellesmere then
        b = CreateFrame("Button",nil,parent,"BackdropTemplate")
        A.Panel(b,false)
        local caption = A.Text(b,"GameFontHighlight")
        caption:SetPoint("CENTER"); caption:SetJustifyH("CENTER")
        b:SetFontString(caption)
        local hl = b:CreateTexture(nil,"HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(A.accent[1],A.accent[2],A.accent[3],.23)
    else
        b = CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    end
    b:SetSize(width,25); b:SetText(text); b:SetScript("OnClick",fn)
    if primary and not hostAction then
        local wash = b:CreateTexture(nil,"ARTWORK")
        wash:SetPoint("TOPLEFT",3,-3); wash:SetPoint("BOTTOMRIGHT",-3,3)
        wash:SetColorTexture(A.accent[1],A.accent[2],A.accent[3],.20)
        local mark = b:CreateTexture(nil,"OVERLAY")
        mark:SetPoint("TOPLEFT",3,-3); mark:SetPoint("BOTTOMLEFT",3,3)
        mark:SetWidth(3); mark:SetColorTexture(unpack(A.accent))
    end
    return b
end

function A.Enable(b, enabled)
    if daylight then b.SetOff(not enabled)
    elseif forge and b.SetEnabledState then b:SetEnabledState(enabled); b:SetEnabled(enabled)
    else b:SetEnabled(enabled) end
    if ellesmere then b:SetAlpha(enabled and 1 or .60) end
end

function A.Input(parent)
    if daylight and daylight.Input then return daylight.Input(parent,{height=25}) end
    if not (forge or ellesmere) then return CreateFrame("EditBox",nil,parent,"InputBoxTemplate") end
    local box = CreateFrame("EditBox",nil,parent,"BackdropTemplate")
    A.Panel(box,false); box:SetFontObject(GameFontHighlight)
    local font = forge and forge.Media:FontFor("body") or ellesmere and ellesmere.GetFontPath and ellesmere.GetFontPath()
    if font then box:SetFont(font,13,"") end
    box:SetTextInsets(7,7,0,0)
    return box
end

function A.Close(parent)
    local hide = function() parent:Hide() end
    if daylight and daylight.Close then return daylight.Close(parent,hide,23) end
    if forge and forge.Widgets.CloseButton then
        local close = forge.Widgets:CloseButton(parent)
        close:SetScript("OnClick",hide)
        return close
    end
    if ellesmere then return A.Button(parent,"×",25,hide) end
    return CreateFrame("Button",nil,parent,"UIPanelCloseButton")
end
