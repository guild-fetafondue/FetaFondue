---@class ns
local ns = select(2, ...)
local K = ns.K
local Gray, BOX_BACKDROP = K.Gray, K.BOX_BACKDROP
local G = ns.GuildBank

---------------------------------------------------------------------------
-- The Guild Bank tab: what is in the guild bank as the last guildie with the addon saw it when he opened the bank (the game only tells
-- the contents while the bank is open). Search box on top, the slots in the layout of the game's bank (14 columns of 7), the tabs of the
-- bank on the right, the gold and when it was last synced below.
---------------------------------------------------------------------------
local panel = K.guildBankPanel
local CELL = 38
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local GRID_W = G.COLS * CELL
local GRID_H = G.ROWS * CELL
-- the whole block (search, slots, tabs, gold) sits in the middle of the page (800 x 620)
local BLOCK_W, BLOCK_H = GRID_W + 20 + 40, 32 + GRID_H + 50
local OX, OY = math.floor((800 - BLOCK_W) / 2), -math.floor((620 - BLOCK_H) / 2)
local SEARCH_Y, GRID_TOP = OY, OY - 32

local QUALITY = {
    [0] = { 0.6, 0.6, 0.6 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 },
}

local selected = 1
local slots = {}                     -- [slot number] = the button
local tabButtons = {}                -- [position] = the button

-- search: whatever does not match is greyed out
local search = K.NewEditBox("FetaFondueGuildBankSearch", panel)
search:SetSize(GRID_W - 26, 24)
search:SetPoint("TOPLEFT", panel, "TOPLEFT", OX + 4, SEARCH_Y)
search:SetAutoFocus(false)
search:SetMaxLetters(40)
local hint = search:CreateFontString(nil, "ARTWORK", "GameFontDisable")
hint:SetPoint("LEFT", search, "LEFT", 8, 0)
hint:SetText("Search")
local clear = CreateFrame("Button", nil, panel)
clear:SetSize(22, 22)
clear:SetPoint("LEFT", search, "RIGHT", 4, 0)
clear.t = clear:CreateFontString(nil, "ARTWORK", "GameFontNormal")
clear.t:SetPoint("CENTER", clear, "CENTER", 0, 0)
clear.t:SetText("x")
clear.t:SetTextColor(1, 0.3, 0.3)
clear:SetScript("OnClick", function() search:SetText("") search:ClearFocus() end)

local function Query()
    return ns.Lower and ns.Lower(search:GetText() or "") or tostring(search:GetText() or ""):lower()
end

local function ShowTip(self)
    local entry = self.entry
    if not entry then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. entry.id)
    local lines = GameTooltip.NumLines and GameTooltip:NumLines() or 0
    if not shown or lines == 0 then
        local name = K.ItemData(entry.id)
        GameTooltip:SetText(name or ("Item " .. entry.id), 1, 1, 1)
    end
    GameTooltip:Show()
end

local function NewSlot(slot)
    local b = CreateFrame("Button", nil, panel, "BackdropTemplate")
    b:SetSize(CELL - 2, CELL - 2)
    local col = math.floor((slot - 1) / G.ROWS)
    local row = (slot - 1) % G.ROWS
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", OX + 4 + col * CELL, GRID_TOP - row * CELL)
    b:SetBackdrop(BOX_BACKDROP)
    b:SetBackdropColor(0.03, 0.03, 0.035, 1)
    b:SetBackdropBorderColor(0.2, 0.2, 0.23, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
    b.slot = slot
    b:SetScript("OnEnter", ShowTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local gold, silver, cu = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local text = tostring(gold):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return ("%s|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:2:0|t %d|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:2:0|t %d|TInterface\\MoneyFrame\\UI-CopperIcon:14:14:2:0|t"):format(text, silver, cu)
end
ns.UI.GuildBankMoneyText = Money

-- below the slots: the gold, and when it was last synced
local goldLine = panel:Text("GameFontHighlightLarge", OX + 6, GRID_TOP - GRID_H - 10, 400)
local syncLine = panel:Text("GameFontDisableSmall", OX + 6, GRID_TOP - GRID_H - 36, 400)

-- on the right: the tabs of the bank, one bag each; hover for the name
local TAB_X, TAB_SIZE = OX + GRID_W + 20, 40
local function NewTabButton(i)
    local b = CreateFrame("Button", nil, panel, "BackdropTemplate")
    b:SetSize(TAB_SIZE, TAB_SIZE)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", TAB_X, GRID_TOP - (i - 1) * (TAB_SIZE + 6))
    b:SetBackdrop(BOX_BACKDROP)
    b:SetBackdropColor(0.045, 0.045, 0.05, 0.95)
    b:SetBackdropBorderColor(0.22, 0.22, 0.25, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
    b.icon:SetTexture(BAG_ICON)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.1)
    b:SetScript("OnClick", function(self)
        selected = self.tabNumber
        ns.UI.RefreshGuildBank()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tabName ~= "" and self.tabName or ("Tab " .. self.tabNumber), 1, 0.82, 0)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function ns.UI.RefreshGuildBank()
    if not panel:IsShown() then return end
    local tabs = G.Tabs()
    local money = ns.GetGuildBank()
    local current
    for _, t in ipairs(tabs) do if t.tab == selected then current = t end end
    if not current then current = tabs[1] if current then selected = current.tab end end
    local query = Query()
    hint:SetShown(query == "" and not search:HasFocus())
    for slot = 1, G.MAX_SLOTS do
        local b = slots[slot]
        if not b then b = NewSlot(slot) slots[slot] = b end
        local entry = current and current.items[slot]
        b.entry = entry
        local matches = true
        if query ~= "" then
            matches = false
            if entry then
                local name = K.ItemData(entry.id)
                local lower = name and (ns.Lower and ns.Lower(name) or name:lower())
                matches = lower ~= nil and lower:find(query, 1, true) ~= nil
            end
        end
        if entry then
            local _, icon, quality = K.ItemData(entry.id)
            b.icon:SetTexture(icon or QUESTION)
            b.icon:SetDesaturated(not matches)
            b.icon:Show()
            b.count:SetText(entry.n > 1 and entry.n or "")
            local q = QUALITY[quality or 1] or QUALITY[1]
            if matches then b:SetBackdropBorderColor(q[1], q[2], q[3], 1) else b:SetBackdropBorderColor(0.2, 0.2, 0.23, 1) end
        else
            b.icon:SetTexture(nil)
            b.icon:Hide()
            b.count:SetText("")
            b:SetBackdropBorderColor(0.2, 0.2, 0.23, 1)
        end
        b:SetAlpha(matches and 1 or 0.25)
        b:Show()
    end
    for i, t in ipairs(tabs) do
        local b = tabButtons[i]
        if not b then b = NewTabButton(i) tabButtons[i] = b end
        b.tabNumber, b.tabName = t.tab, t.name or ""
        local on = current and t.tab == current.tab
        b:SetBackdropBorderColor(on and 1 or 0.22, on and 0.82 or 0.22, on and 0 or 0.25, 1)
        b.icon:SetDesaturated(not on)
        b:Show()
    end
    for i = #tabs + 1, #tabButtons do tabButtons[i]:Hide() end
    goldLine:SetText(money and Money(money) or Gray("Gold: not seen yet"))
    local newest = G.Newest()
    syncLine:SetText(newest > 0 and Gray("Last synced " .. ((ns.Time() - newest < 60) and "<1 minute ago" or K.AgeText(newest))) or Gray("Not synced yet: open the guild bank in the game."))
end

search:SetScript("OnTextChanged", function() ns.UI.RefreshGuildBank() end)
search:SetScript("OnEditFocusGained", function() ns.UI.RefreshGuildBank() end)
search:SetScript("OnEditFocusLost", function() ns.UI.RefreshGuildBank() end)
search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
panel:SetScript("OnShow", function() ns.UI.RefreshGuildBank() end)
