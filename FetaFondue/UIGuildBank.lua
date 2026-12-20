---@class ns
local ns = select(2, ...)
local K = ns.K
local Gray, BOX_BACKDROP = K.Gray, K.BOX_BACKDROP
local G = ns.GuildBank

---------------------------------------------------------------------------
-- The Guild Bank tab: what is in the guild bank as the last guildie with the addon saw it when he opened the bank (the game only tells
-- the contents while the bank is open). Search box on top, the slots in the layout of the game's bank (14 columns of 7), the tabs of the
-- bank on the right, the gold and when it was last synced below. Above all of it (since 1.1.35) a note of what the guild needs:
-- officers and up write it, everybody reads it.
---------------------------------------------------------------------------
local panel = K.guildBankPanel
local CELL = 38
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local GRID_W = G.COLS * CELL
local GRID_H = G.ROWS * CELL
-- the whole block (search, slots, tabs, gold) sits at the bottom of the page (800 x 620), centred sideways; the note is above it
local BLOCK_W, BLOCK_H = GRID_W + 20 + 40, 32 + GRID_H + 50
local OX, OY = math.floor((800 - BLOCK_W) / 2), -(620 - BLOCK_H - 12)
local SEARCH_Y, GRID_TOP = OY, OY - 32
local NOTE_X, NOTE_W, NOTE_Y, NOTE_H = OX + 4, BLOCK_W - 4, -12, 212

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


---------------------------------------------------------------------------
-- the note on top (what the guild needs). Officers and up (ns.CanModerate) can type in it, for everybody else it is only text.
-- Saved by itself two seconds after the typing stops (and when the box loses the focus) and told to the guild.
---------------------------------------------------------------------------
local noteFrame = CreateFrame("Frame", "FetaFondueGuildBankNoteBox", panel, "BackdropTemplate")
noteFrame:SetSize(NOTE_W, NOTE_H)
noteFrame:SetPoint("TOPLEFT", panel, "TOPLEFT", NOTE_X, NOTE_Y)
noteFrame:SetBackdrop(BOX_BACKDROP)
noteFrame:SetBackdropColor(0.04, 0.04, 0.045, 1)
noteFrame:SetBackdropBorderColor(0.2, 0.2, 0.23, 1)

-- the wheel scrolls whichever view is shown (editor or read-only), with the mouse anywhere over the box: no click or focus needed.
-- Every frame in the box listens (an edit box and a child frame would otherwise take the wheel and not hand it on).
local editScroll, readScroll
local function ScrollNote(delta)
    local sf = ns.CanModerate() and editScroll or readScroll
    if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end          -- (the range is worked out again first: never a stale one)
    local cur, max = tonumber(sf:GetVerticalScroll()) or 0, tonumber(sf:GetVerticalScrollRange()) or 0
    sf:SetVerticalScroll(math.max(0, math.min(max, cur - delta * 36)))
end
local function Wheel(frame)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) ScrollNote(delta) end)
end
Wheel(noteFrame)
local NOTE_TEXT_W = NOTE_W - 8 - 20

-- officers: a multi-line box
editScroll = CreateFrame("ScrollFrame", "FetaFondueGuildBankNoteScroll", noteFrame)
editScroll:SetPoint("TOPLEFT", noteFrame, "TOPLEFT", 8, -8)
editScroll:SetPoint("BOTTOMRIGHT", noteFrame, "BOTTOMRIGHT", -20, 8)
Wheel(editScroll)
K.AttachScrollbar(editScroll, noteFrame, NOTE_H - 16, -7, -8)
local NOTE_MIN_H = NOTE_H - 16
-- The scroll frame's child is a plain frame whose height WE set (what the text needs). The edit box fills it by its anchors. A multi-line
-- edit box that is the scroll child itself lays its own height out when the game feels like it (on the first click, for one): until
-- then the scroll range was too small, the note opened scrolled to the end and could only be moved a few lines.
local noteContent = CreateFrame("Frame", "FetaFondueGuildBankNoteContent", editScroll)
noteContent:SetSize(NOTE_TEXT_W, NOTE_MIN_H)
editScroll:SetScrollChild(noteContent)
local noteEdit = CreateFrame("EditBox", "FetaFondueGuildBankNote", noteContent)
noteEdit:SetMultiLine(true)
noteEdit:SetAutoFocus(false)
noteEdit:SetFontObject("ChatFontNormal")
noteEdit:SetPoint("TOPLEFT", noteContent, "TOPLEFT", 0, 0)
noteEdit:SetPoint("BOTTOMRIGHT", noteContent, "BOTTOMRIGHT", 0, 0)
noteEdit:SetMaxLetters(G.NOTE_MAX)
noteEdit:EnableMouse(true)
Wheel(noteContent)
Wheel(noteEdit)
noteEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
-- the height of the box follows the text, so the scroll frame knows how far it can scroll. The height is MEASURED (an invisible
-- text of the same font and width wraps the same way), not guessed from the number of characters: a guess that is too small
-- leaves the end of the text out of reach until a click makes the game lay it out again.
local measure = noteFrame:CreateFontString(nil, "ARTWORK", "ChatFontNormal")
measure:SetPoint("TOPLEFT", noteFrame, "TOPLEFT", 8, -8)
measure:SetWidth(NOTE_TEXT_W - 10)
measure:SetJustifyH("LEFT")
measure:SetJustifyV("TOP")
measure:SetAlpha(0)
local function FitNote()
    local text = noteEdit:GetText() or ""
    local lines = 1
    for _ in text:gmatch("\n") do lines = lines + 1 end
    measure:SetText(text == "" and " " or (text .. "\n "))          -- (a last empty line counts: the cursor can be on it)
    local h = tonumber(measure:GetStringHeight()) or 0
    noteContent:SetHeight(math.max(NOTE_MIN_H, math.max(h, lines * 14) + 24))
    if editScroll.UpdateScrollChildRect then editScroll:UpdateScrollChildRect() end
    -- deleting makes the note shorter: the view must not stay past its new end (the scroll bar's thumb fell out below the box)
    local cur, range = tonumber(editScroll:GetVerticalScroll()) or 0, tonumber(editScroll:GetVerticalScrollRange()) or 0
    if cur > range then editScroll:SetVerticalScroll(math.max(0, range)) end
end
noteEdit:SetScript("OnCursorChanged", function(self, x, y, w, h)
    y, h = tonumber(y), tonumber(h)
    if not (y and h) then return end
    if not self:HasFocus() then return end          -- (only while typing: setting the text from outside must not drag the view to the end)
    local cur, view = tonumber(editScroll:GetVerticalScroll()) or 0, tonumber(editScroll:GetHeight()) or NOTE_MIN_H
    local top = -y
    if top < cur then editScroll:SetVerticalScroll(top)
    elseif top + h > cur + view then editScroll:SetVerticalScroll(top + h - view) end
end)
-- a cursor you can see, and a gold frame while the box has the focus. After the scripts above: it hooks the box's own
-- OnCursorChanged, and setting that script afterwards would throw its hook away (no cursor)
K.AttachCaret(noteEdit, noteFrame)
-- a click in the empty part of the box puts the cursor at the end
local function FocusNoteAtEnd()
    if not ns.CanModerate() then return end
    noteEdit:SetFocus()
    noteEdit:SetCursorPosition(#(noteEdit:GetText() or ""))
end
editScroll:EnableMouse(true)
editScroll:SetScript("OnMouseDown", FocusNoteAtEnd)
noteFrame:EnableMouse(true)
noteFrame:SetScript("OnMouseDown", FocusNoteAtEnd)

-- everybody else: the same text, only to read
readScroll = CreateFrame("ScrollFrame", "FetaFondueGuildBankNoteRead", noteFrame)
readScroll:SetPoint("TOPLEFT", noteFrame, "TOPLEFT", 8, -8)
readScroll:SetPoint("BOTTOMRIGHT", noteFrame, "BOTTOMRIGHT", -20, 8)
Wheel(readScroll)
K.AttachScrollbar(readScroll, noteFrame, NOTE_H - 16, -7, -8)
local readChild = CreateFrame("Frame", nil, readScroll)
readChild:SetSize(NOTE_TEXT_W, NOTE_MIN_H)
readScroll:SetScrollChild(readChild)
Wheel(readChild)
local readText = readChild:CreateFontString(nil, "ARTWORK", "ChatFontNormal")
readText:SetPoint("TOPLEFT", readChild, "TOPLEFT", 6, -6)
readText:SetWidth(NOTE_TEXT_W - 12)
readText:SetJustifyH("LEFT")
readText:SetJustifyV("TOP")
local readEmpty = readChild:CreateFontString(nil, "ARTWORK", "GameFontDisable")
readEmpty:SetPoint("TOPLEFT", readChild, "TOPLEFT", 6, -6)
readEmpty:SetText("Nothing written yet.")

local noteStatus = panel:Text("GameFontDisableSmall", NOTE_X, NOTE_Y - NOTE_H - 4, NOTE_W)

local saveToken = 0
local function SaveNote()
    if not ns.CanModerate() then return end
    if G.SetNote(noteEdit:GetText() or "") then
        if ns.Sync and ns.Sync.AdvertiseGuildNote then ns.Sync.AdvertiseGuildNote() end
        ns.UI.RefreshGuildBank()
    end
end
noteEdit:SetScript("OnTextChanged", function(self, userInput)
    FitNote()
    if not userInput then return end
    saveToken = saveToken + 1
    local token = saveToken
    ns.After(2, function() if token == saveToken then SaveNote() end end)
end)
noteEdit:HookScript("OnEditFocusLost", function() saveToken = saveToken + 1 SaveNote() end)

local function RefreshNote()
    local note = G.Note()
    local canEdit = ns.CanModerate() and true or false
    editScroll:SetShown(canEdit)
    readScroll:SetShown(not canEdit)
    local text = note and note.text or ""
    if canEdit then
        -- never write over what an officer is typing right now
        if not noteEdit:HasFocus() and (noteEdit:GetText() or "") ~= text then
            noteEdit:SetText(text)
            noteEdit:SetCursorPosition(0)
            FitNote()
            editScroll:SetVerticalScroll(0)
        end
    else
        readText:SetText(text)
        readEmpty:SetShown(text == "")
        local h = tonumber(readText:GetStringHeight()) or 0
        readChild:SetHeight(math.max(NOTE_MIN_H, h + 24))
        if readScroll.UpdateScrollChildRect then readScroll:UpdateScrollChildRect() end
    end
    if note and note.by and note.by ~= "" then
        noteStatus:SetText(Gray(("Last edited by %s, %s"):format(note.by, (ns.Time() - (note.rev or 0) < 60) and "<1 minute ago" or K.AgeText(note.rev))))
    else
        noteStatus:SetText("")
    end
end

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
    RefreshNote()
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
-- the note always starts at the top when the tab opens, and is put back at the top when it closes. The sizes are worked out again
-- once the tab is really on screen (heights set while it was hidden leave the scroll range too small until the game lays the
-- frames out again, which is what a click used to do).
local function ResetNoteScroll()
    FitNote()
    for _, sf in ipairs({ editScroll, readScroll }) do
        if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
        sf:SetVerticalScroll(0)
    end
end
panel:SetScript("OnShow", function()
    ns.UI.RefreshGuildBank()
    ResetNoteScroll()
    ns.After(0.05, function() if panel:IsShown() then ns.UI.RefreshGuildBank() ResetNoteScroll() end end)
end)
panel:SetScript("OnHide", function()
    for _, sf in ipairs({ editScroll, readScroll }) do sf:SetVerticalScroll(0) end
end)
