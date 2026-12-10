---@class ns
local ns = select(2, ...)
local K = ns.K
local NewWindow, Gray = K.NewWindow, K.Gray
local T = ns.Taxes

---------------------------------------------------------------------------
-- The Taxes page in Management (the tab is made in UIManagement.lua): one row per player who has to give 50 gold to the guild bank.
-- Not yet paid first. A row is paid when 50 gold were given on or after the day the guild decided on it (T.SINCE): it gets a check mark and
-- a green glow; gold given before that day only shows in the total. Officers can change an amount, add a player and take one off.
---------------------------------------------------------------------------
local page = K.NewPanel("FetaFondueTaxesPage", K.managementPanel, 800, 590)
page:SetPoint("TOPLEFT", K.managementPanel, "TOPLEFT", 0, 0)
page:Hide()
ns.UI.taxesPage = page

local intro = page:Text("GameFontDisableSmall", 0, -66, 800)
intro:SetText("|cff40e060Verified|r = seen in the guild bank log     |cff60b0ffReported|r = the donor's own addon saw it     |cffffd100Manual|r = an officer typed it")
local colName = page:Text("GameFontNormalSmall", 20, -98, 170)
colName:SetText("Player")
-- columns (x inside a row): Player 12 (170 wide), Rank 190, Donated 288, Since <date> 372 (the check mark), Status 452; the headers sit 8 to the RIGHT of the row x (the list box has an inset; measured on a screenshot, 1.1.26)
local colRank = page:Text("GameFontNormalSmall", 198, -98, 90)
colRank:SetText("Rank")
local colGold = page:Text("GameFontNormalSmall", 296, -98, 80)
colGold:SetText("Donated")
local colSince = page:Text("GameFontNormalSmall", 372, -98, 80)
colSince:SetText("Since " .. T.SinceText())
local colStatus = page:Text("GameFontNormalSmall", 460, -98, 70)
colStatus:SetText("Status")
local ignoredCount = page:Text("GameFontNormalSmall", 578, -98, 210)

local box = CreateFrame("Frame", nil, page, "BackdropTemplate")
box:SetBackdrop(K.BOX_BACKDROP)
box:SetBackdropColor(0.045, 0.045, 0.05, 0.95)
box:SetBackdropBorderColor(0.22, 0.22, 0.25, 1)
box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -116)
box:SetSize(560, 380)
local ignoredBox = CreateFrame("Frame", nil, page, "BackdropTemplate")
ignoredBox:SetBackdrop(K.BOX_BACKDROP)
ignoredBox:SetBackdropColor(0.045, 0.045, 0.05, 0.95)
ignoredBox:SetBackdropBorderColor(0.22, 0.22, 0.25, 1)
ignoredBox:SetPoint("TOPLEFT", page, "TOPLEFT", 574, -116)
ignoredBox:SetSize(226, 380)

local selected = nil       -- key of the selected row

local STATUS = {
    V = "|cff40e060Verified|r",
    R = "|cff60b0ffReported|r",
    M = "|cffffd100Manual|r",
}

local function RenderRow(row, item)
    if not row.cName then
        row.cName = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.cName:SetPoint("LEFT", row, "LEFT", 12, 0)
        row.cName:SetWidth(170)
        row.cName:SetJustifyH("LEFT")
        row.cName:SetWordWrap(false)
        row.cRank = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.cRank:SetPoint("LEFT", row, "LEFT", 190, 0)
        row.cRank:SetWidth(90)
        row.cRank:SetJustifyH("LEFT")
        row.cRank:SetWordWrap(false)
        row.cGold = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.cGold:SetPoint("LEFT", row, "LEFT", 288, 0)
        row.cGold:SetWidth(80)
        row.cGold:SetJustifyH("LEFT")
        row.cGold:SetWordWrap(false)
        row.check = row:CreateTexture(nil, "OVERLAY")
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.check:SetSize(20, 20)
        row.check:SetPoint("LEFT", row, "LEFT", 380, 0)
        row.cStatus = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.cStatus:SetPoint("LEFT", row, "LEFT", 452, 0)
        row.cStatus:SetWidth(70)
        row.cStatus:SetJustifyH("LEFT")
        row.glow = row:CreateTexture(nil, "BACKGROUND")
        row.glow:SetAllPoints()
        row.glow:SetColorTexture(0.1, 0.9, 0.25, 0.20)
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(1, 0.82, 0, 0.18)
    end
    row.text:SetText("")
    if item.note then
        row.cName:SetText(Gray(item.note))
        row.cRank:SetText("") row.cGold:SetText("") row.cStatus:SetText("")
        row.glow:Hide() row.sel:Hide() row.check:Hide()
        row.onClick, row.onEnter, row.onRightClick = nil, nil, nil
        return
    end
    if item.ignored then
        local ig = item.ignored
        row.cName:SetWidth(170)
        row.cName:SetText(K.ClassColored(ig.name, ig.class))
        row.cRank:SetText("") row.cGold:SetText("") row.cStatus:SetText("")
        row.glow:Hide() row.sel:Hide() row.check:Hide()
        row.onClick, row.onEnter = nil, nil
        row.onRightClick = function()
            if not ns.CanModerate() then return end
            K.OpenMenu(K.ClassColored(ig.name, ig.class), {
                { text = "Stop ignoring", action = function() T.AutoRow(ig) ns.UI.RefreshTaxes() end },
            })
        end
        return
    end
    row.cName:SetWidth(170)
    local r = item.row
    row.cName:SetText(K.ClassColored(r.name, r.class))
    row.cRank:SetText(Gray(r.rank or ""))
    local gold = T.GoldText(r.amount)
    row.cGold:SetText(r.paid and ("|cff40e060" .. gold .. "|r") or (r.amount > 0 and ("|cffffa040" .. gold .. "|r") or Gray(gold)))
    row.cStatus:SetText(STATUS[r.status or ""] or Gray("-"))
    row.glow:SetShown(r.paid)
    row.check:SetShown(r.paid)
    row.sel:SetShown(selected == r.key)
    row.onClick = function()
        selected = r.key
        ns.UI.RefreshTaxes()
    end
    row.onRightClick = function()
        selected = r.key
        ns.UI.RefreshTaxes()
        if not ns.CanModerate() then return end
        K.OpenMenu(K.ClassColored(r.name, r.class), {
            { text = "Edit", action = function() ns.UI.OpenTaxesEditor(r) end },
            { text = "Remove", action = function() T.RemoveRow(r) if selected == r.key then selected = nil end ns.UI.RefreshTaxes() end },
        })
    end
    row.onEnter = function(f)
        GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
        GameTooltip:SetText(r.name, 1, 1, 1)
        GameTooltip:AddLine(("%s of %s since %s"):format(T.GoldText(r.since or 0), T.GoldText(T.REQUIRED), T.SinceText()), 0.6, 0.6, 0.6)
        if r.amount > (r.since or 0) then
            GameTooltip:AddLine(("%s given before that"):format(T.GoldText(r.amount - (r.since or 0))), 0.6, 0.6, 0.6)
        end
        if r.manual then GameTooltip:AddLine("Set by an officer", 1, 0.82, 0) end
        GameTooltip:Show()
    end
end
local list = K.CreateScrollList(box, 560 - 8 - 28, 380 - 16, 26, RenderRow, { stripes = true })
list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -8)
local ignoredList = K.CreateScrollList(ignoredBox, 226 - 8 - 28, 380 - 16, 26, RenderRow, { stripes = true })
ignoredList.frame:SetPoint("TOPLEFT", ignoredBox, "TOPLEFT", 6, -8)

local warning = page:Text("GameFontNormalSmall", 0, -502, 800)
warning:SetWordWrap(true)

local addButton = K.NewButton(page, "Add")
addButton:SetSize(100, 26)
addButton:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -540)
local removeButton = K.NewButton(page, "Remove")
removeButton:SetSize(100, 26)
removeButton:SetPoint("LEFT", addButton, "RIGHT", 8, 0)

local summary = page:Text("GameFontDisableSmall", 360, -546, 200, "RIGHT")

local rowsNow = {}
local function Selected()
    if not selected then return nil end
    for _, r in ipairs(rowsNow) do if r.key == selected then return r end end
    selected = nil
    return nil
end

function ns.UI.RefreshTaxes()
    local rows, paid, total = T.GetRows()
    rowsNow = rows
    local items = {}
    for _, r in ipairs(rows) do items[#items + 1] = { row = r } end
    if #items == 0 then items = { { note = "Nobody to list yet (the guild roster has to be loaded)." } } end
    list:Render(items)
    local ig = {}
    for _, e in ipairs(T.GetIgnored()) do ig[#ig + 1] = { ignored = e } end
    ignoredCount:SetText("Ignored (" .. #ig .. ")")
    if #ig == 0 then ig[1] = { note = "Nobody is ignored." } end
    ignoredList:Render(ig)
    summary:SetText(("%d of %d have paid"):format(paid, total))
    if T.LogStale() then
        local age = T.LogAge()
        warning:SetText("|cffffa040Nobody has looked at the guild bank log " .. (age and ("for " .. T.AgeWords(age)) or "yet") .. ". Open the guild bank (anybody with the addon) so donations are not lost when they scroll out of the log.|r")
    else
        warning:SetText(Gray("The guild bank log was last read " .. T.AgeWords(math.max(60, T.LogAge())) .. " ago."))
    end
    local sel = Selected()
    local can = ns.CanModerate()
    addButton:SetEnabled(can)
    removeButton:SetEnabled(can and sel ~= nil)
end
function T.OnChanged() if page:IsShown() then ns.UI.RefreshTaxes() end end

---------------------------------------------------------------------------
-- Add / change an amount
---------------------------------------------------------------------------
local edit = NewWindow("FetaFondueTaxesEdit", 420, 222)
edit:SetFrameStrata(K.STRATA_ALERT)
edit:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
edit:SetMovable(true)
edit:RegisterForDrag("LeftButton")
edit:SetScript("OnDragStart", edit.StartMoving)
edit:SetScript("OnDragStop", edit.StopMovingOrSizing)

local nameLabel = edit:Text("GameFontNormal", 24, -48, 300)
nameLabel:SetText("Character name")
local nameBox = K.NewEditBox("FetaFondueTaxesName", edit)
nameBox:SetSize(370, 24)
nameBox:SetPoint("TOPLEFT", edit, "TOPLEFT", 24, -68)
nameBox:SetMaxLetters(40)
local goldLabel = edit:Text("GameFontNormal", 24, -104, 370)
goldLabel:SetText("Gold donated (for example 50 or 12.5)")
local goldBox = K.NewEditBox("FetaFondueTaxesGold", edit)
goldBox:SetSize(370, 24)
goldBox:SetPoint("TOPLEFT", edit, "TOPLEFT", 24, -124)
goldBox:SetMaxLetters(16)
local errorText = edit:Text("GameFontNormal", 24, -154, 370)
local editing = nil

local save = K.NewButton(edit, "Save")
save:SetSize(110, 26)
save:SetPoint("BOTTOMLEFT", edit, "BOTTOMLEFT", 24, 16)
local cancel = K.NewButton(edit, "Cancel")
cancel:SetSize(110, 26)
cancel:SetPoint("BOTTOMRIGHT", edit, "BOTTOMRIGHT", -24, 16)
cancel:SetScript("OnClick", function() edit:Hide() end)

local function Save()
    local copper, why = T.ParseGold(goldBox:GetText())
    if not copper then
        errorText:SetText("|cffff5050" .. tostring(why) .. "|r")
        return
    end
    local okay, err
    if editing then okay, err = T.EditRow(editing, copper) else okay, err = T.AddByName(nameBox:GetText(), copper) end
    if okay then
        edit:Hide()
        ns.UI.RefreshTaxes()
    else
        errorText:SetText("|cffff5050" .. tostring(err or "Could not save.") .. "|r")
    end
end
save:SetScript("OnClick", Save)
nameBox:SetScript("OnEnterPressed", function() goldBox:SetFocus() end)
goldBox:SetScript("OnEnterPressed", Save)

function ns.UI.OpenTaxesEditor(row)
    if not ns.CanModerate() then return end
    editing = row
    errorText:SetText("")
    if row then
        edit:SetTitle("Change the amount")
        nameBox:SetText(row.name)
        nameBox:EnableMouse(false)
        nameBox:SetTextColor(0.6, 0.6, 0.6)
        goldBox:SetText(tostring(row.amount / 10000))
    else
        edit:SetTitle("Add to the taxes list")
        nameBox:SetText("")
        nameBox:EnableMouse(true)
        nameBox:SetTextColor(1, 1, 1)
        goldBox:SetText("0")
    end
    edit:Show()
    if row then goldBox:SetFocus() else nameBox:SetFocus() end
end

addButton:SetScript("OnClick", function() ns.UI.OpenTaxesEditor(nil) end)
removeButton:SetScript("OnClick", function()
    local r = Selected()
    if not r then return end
    T.RemoveRow(r)                      -- (to the ignore list on the right: nothing is lost, "Stop ignoring" brings the player back)
    selected = nil
    ns.UI.RefreshTaxes()
end)

function ns.UI.ShowTaxesPage()
    ns.UI.RefreshTaxes()
end

K.RegisterCloser(function() edit:Hide() end)
