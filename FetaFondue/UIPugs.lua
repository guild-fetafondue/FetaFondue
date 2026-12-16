---@class ns
local ns = select(2, ...)
local K = ns.K
local NewWindow, Gray = K.NewWindow, K.Gray
local P = ns.Pugs
local C = ns.Composition

---------------------------------------------------------------------------
-- The PUGs page in Management (the tab is made in UIManagement.lua): friendly pick-ups the guild grouped with.
-- Columns: when added, name, spec (full name, in the colour of its class), who added it, a note, online. Click a row to select it (the
-- buttons below work on the selected row); right click on a row: Whisper, Invite, Edit, Remove. An offline PUG is grayed out.
-- Online: what the game tells us (my group, the guild roster, my friends list) and the result of the last "Check online" (/who).
---------------------------------------------------------------------------
local page = K.NewPanel("FetaFonduePugsPage", K.managementPanel, 800, 590)
page:SetPoint("TOPLEFT", K.managementPanel, "TOPLEFT", 0, 0)
page:Hide()
ns.UI.pugsPage = page

local intro = page:Text("GameFontDisableSmall", 0, -66, 800)
intro:SetWordWrap(true)
intro:SetText("Friendly pick-ups the guild has played with.")

-- columns (x inside a row)
local COL = { date = 8, name = 116, spec = 288, by = 440, note = 540, online = 688 }
local function Header(x, w, text)
    local fs = page:Text("GameFontNormalSmall", x + 6, -98, w)
    fs:SetText(text)
    return fs
end
Header(COL.date, 104, "Added")
Header(COL.name, 168, "Name")
Header(COL.spec, 148, "Spec")
Header(COL.by, 96, "Added by")
Header(COL.note, 140, "Note")
Header(COL.online, 70, "Online")
local countText = page:Text("GameFontDisableSmall", 560, -66, 240, "RIGHT")

local box = CreateFrame("Frame", nil, page, "BackdropTemplate")
box:SetBackdrop(K.BOX_BACKDROP)
box:SetBackdropColor(0.045, 0.045, 0.05, 0.95)
box:SetBackdropBorderColor(0.22, 0.22, 0.25, 1)
box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -116)
box:SetSize(800, 408)

---------------------------------------------------------------------------
-- names of classes and specs
---------------------------------------------------------------------------
local function ClassName(token)
    if not token then return "" end
    if LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token] then return LOCALIZED_CLASS_NAMES_MALE[token] end
    return token:sub(1, 1) .. token:sub(2):lower()
end
P.ClassName = ClassName

---------------------------------------------------------------------------
-- online status: true (online), false (offline) or nil (not known). Only reads; nothing is sent to the game from here.
---------------------------------------------------------------------------
local whoSeen = {}          -- normalized name -> { online = bool, t = ns.Now() } from the last /who check (kept for this session only)
local WHO_VALID = 900       -- seconds a /who result counts

local function SameName(a, b)
    return ns.Squash(a) == ns.Squash(b)
end

local function OnlineOf(name)
    -- 1. somebody in my group
    local result
    pcall(function()
        local units = { "player" }
        local raid = IsInRaid and IsInRaid()
        local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        for i = 1, n do units[#units + 1] = (raid and "raid" or "party") .. i end
        for _, u in ipairs(units) do
            if UnitExists(u) then
                local un, last = UnitName(u)
                if un then
                    local full = (type(last) == "string" and last ~= "") and (un .. " " .. last) or un
                    if SameName(full, name) or SameName(un, name) then
                        result = UnitIsConnected(u) and true or false
                        return
                    end
                end
            end
        end
    end)
    if result ~= nil then return result end
    -- 2. the guild (a PUG who joined the guild later)
    pcall(function()
        local roster = ns.GetRoster()
        local e = roster and roster.total > 0 and ns.RosterFind(roster, name)
        if e then result = e.online and true or false end
    end)
    if result ~= nil then return result end
    -- 3. my friends list
    pcall(function()
        if C_FriendList and C_FriendList.GetFriendInfo then
            local info, a, b, c, d, connected = C_FriendList.GetFriendInfo(name)
            if type(info) == "table" then result = info.connected and true or false
            elseif info ~= nil then result = connected and true or false end
        end
    end)
    if result ~= nil then return result end
    -- 4. the last /who check
    local w = whoSeen[P.Normalize(name)]
    if w and ns.Now() - w.t < WHO_VALID then return w.online end
    return nil
end
P.OnlineOf = OnlineOf

---------------------------------------------------------------------------
-- the list
---------------------------------------------------------------------------
local selected = nil        -- normalized name of the selected row

local function Fs(row, x, w, font)
    local fs = row:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    fs:SetPoint("LEFT", row, "LEFT", x, 0)
    fs:SetWidth(w)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local CanInvite       -- (below)
local OpenEditor      -- (below)

function ns.UI.PugInvite(e)
    if CanInvite() then K.InviteToGroup(e.name)
    else ns.Print("You have to be the group leader or an assistant to invite.") end
end
function ns.UI.PugRemove(e)
    P.Remove(e.name)
    if selected == P.Normalize(e.name) then selected = nil end
    ns.UI.RefreshPugs()
end

local function OpenRowMenu(e)
    selected = P.Normalize(e.name)
    ns.UI.RefreshPugs()
    local class = P.ClassOf(e.spec)
    K.OpenMenu(K.ClassColored(e.name, class), {
        { text = "Whisper", action = function() K.SendTell(e.name) end },
        { text = "Invite", action = function() ns.UI.PugInvite(e) end },
        { text = "Edit", action = function() OpenEditor(e) end },
        { text = "Remove", action = function() ns.UI.PugRemove(e) end },
    })
end

local function RenderRow(row, item)
    if not row.cDate then
        row.cDate = Fs(row, COL.date, 104, "GameFontHighlightSmall")
        row.cName = Fs(row, COL.name, 168)
        row.cSpec = Fs(row, COL.spec, 148)
        row.cBy = Fs(row, COL.by, 96)
        row.cNote = Fs(row, COL.note, 144)
        row.cOnline = Fs(row, COL.online, 66)
        row.pick = row:CreateTexture(nil, "BACKGROUND")
        row.pick:SetAllPoints()
        row.pick:SetColorTexture(1, 0.82, 0, 0.18)
    end
    row.text:SetText("")
    if item.note then
        row.cDate:SetText("") row.cSpec:SetText("") row.cBy:SetText("") row.cOnline:SetText("")
        row.cNote:SetText("")
        row.cName:SetText(Gray(item.note))
        row.cName:SetWidth(500)
        row.pick:Hide()
        row.onClick, row.onEnter, row.onRightClick = nil, nil, nil
        return
    end
    row.cName:SetWidth(168)
    local e = item.entry
    local spec = C and C.BY_KEY[e.spec]
    local class = spec and spec.class
    local on = OnlineOf(e.name)
    -- the name and the spec in the colour of the class; grayed out when the player is known to be offline
    local function Tint(text)
        if on == false then return Gray(text) end
        return K.ClassColored(text, class)
    end
    row.cDate:SetText(Gray(ns.UI.StampText(e.addedAt)))
    row.cName:SetText(Tint(e.name))
    row.cSpec:SetText(spec and Tint(spec.name) or Gray("-"))
    row.cBy:SetText(e.by and e.by ~= "" and e.by or Gray("unknown"))
    row.cNote:SetText(e.note or "")
    row.cOnline:SetText(on == true and "|cff40e060Online|r" or (on == false and Gray("Offline") or Gray("?")))
    row.pick:SetShown(selected == P.Normalize(e.name))
    row.onClick = function()
        selected = P.Normalize(e.name)
        ns.UI.RefreshPugs()
    end
    row.onRightClick = function() OpenRowMenu(e) end
    row.onEnter = function(r)
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        GameTooltip:SetText(K.ClassColored(e.name, class), 1, 1, 1)
        if spec then GameTooltip:AddLine(K.ClassColored(spec.name, class)) end
        GameTooltip:AddLine(on == true and "Online" or (on == false and "Offline" or "Online status unknown: select him and use Check online."),
            on == true and 0.25 or 0.6, on == true and 0.88 or 0.6, on == true and 0.38 or 0.6, true)
        GameTooltip:AddLine("Added " .. ns.UI.StampText(e.addedAt) .. (e.by and e.by ~= "" and (" by " .. e.by) or ""), 0.6, 0.6, 0.6)
        if e.note and e.note ~= "" then GameTooltip:AddLine(e.note, 1, 0.82, 0, true) end
        GameTooltip:Show()
    end
end
local list = K.CreateScrollList(box, 800 - 8 - 28, 408 - 16, 26, RenderRow, { stripes = true })
list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -8)
ns.UI.pugsList = list

local BUTTON_Y = -540
local addButton = K.NewButton(page, "Add")
addButton:SetSize(88, 26)
addButton:SetPoint("TOPLEFT", page, "TOPLEFT", 0, BUTTON_Y)
local inviteButton = K.NewButton(page, "Invite")
inviteButton:SetSize(88, 26)
inviteButton:SetPoint("LEFT", addButton, "RIGHT", 6, 0)
local editButton = K.NewButton(page, "Edit")
editButton:SetSize(88, 26)
editButton:SetPoint("LEFT", inviteButton, "RIGHT", 6, 0)
local removeButton = K.NewButton(page, "Remove")
removeButton:SetSize(88, 26)
removeButton:SetPoint("LEFT", editButton, "RIGHT", 6, 0)
local checkButton = K.NewButton(page, "Check online")
checkButton:SetSize(120, 26)
checkButton:SetPoint("LEFT", removeButton, "RIGHT", 14, 0)
local checkStatus = page:Text("GameFontDisableSmall", 590, -547, 210)

-- the entry of the selected row, nil when nothing is selected (or it is gone)
local function Selected()
    return selected and P.Find(selected) or nil
end
P.Selected = Selected

function ns.UI.RefreshPugs()
    local entries = P.List()
    if selected and not Selected() then selected = nil end
    local items = {}
    for _, e in ipairs(entries) do items[#items + 1] = { entry = e } end
    if #items == 0 then items = { { note = "Nobody is on the PUG list. Add the pick-ups you played with." } } end
    list:Render(items, true)
    countText:SetText(#entries == 1 and "1 PUG" or (#entries .. " PUGs"))
    local has = selected ~= nil
    inviteButton:SetEnabled(has)
    editButton:SetEnabled(has)
    removeButton:SetEnabled(has)
    checkButton:SetEnabled(has)
end
function P.OnChanged() if page:IsShown() then ns.UI.RefreshPugs() end end

---------------------------------------------------------------------------
-- invite rights: not in a group (the invite makes one), or the leader or an assistant
---------------------------------------------------------------------------
function CanInvite()
    local ok, can = pcall(function()
        if not IsInGroup() then return true end
        return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
    end)
    return ok and can and true or false
end
P.CanInvite = CanInvite

---------------------------------------------------------------------------
-- "Check online": a /who for every PUG that the game does not already tell us about, one every few seconds.
-- Only the results of OUR own question are read (a question is pending), and every call is protected.
---------------------------------------------------------------------------
local WHO_GAP, WHO_TIMEOUT = 6, 8
local queue, pending, running = {}, nil, false
local PendingDone

local function ReadWho()
    local found = {}
    pcall(function()
        local n = 0
        if C_FriendList and C_FriendList.GetNumWhoResults then n = C_FriendList.GetNumWhoResults() or 0 end
        n = math.min(n, 50)
        for i = 1, n do
            local info = C_FriendList.GetWhoInfo(i)
            local name = type(info) == "table" and (info.fullName or info.name) or info
            if type(name) == "string" then found[#found + 1] = name end
        end
    end)
    return found
end

local function Next()
    pending = nil
    local name = table.remove(queue, 1)
    if not name then
        running = false
        checkStatus:SetText("Check finished.")
        ns.UI.RefreshPugs()
        return
    end
    checkStatus:SetText(("Checking %s (%d left)"):format(name, #queue))
    local sent = pcall(function()
        if C_FriendList and C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(true) end
        local origin = Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.SOCIAL
        C_FriendList.SendWho('n-"' .. name .. '"', origin)
    end)
    if not sent then
        whoSeen[P.Normalize(name)] = nil
        ns.After(WHO_GAP, Next)
        return
    end
    pending = { name = name, t = ns.Now() }
    local mine = pending
    ns.After(WHO_TIMEOUT, function()
        if pending == mine then PendingDone(mine, {}) end        -- no answer: counted as not found
    end)
end

function PendingDone(p, found)
    if pending ~= p then return end
    pending = nil
    local online = false
    for _, n in ipairs(found) do if SameName(n, p.name) then online = true end end
    whoSeen[P.Normalize(p.name)] = { online = online, t = ns.Now() }
    pcall(function() if C_FriendList and C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(false) end end)
    ns.UI.RefreshPugs()
    ns.After(WHO_GAP, Next)
end

ns.HookEvent("WHO_LIST_UPDATE", function()
    if not pending then return end
    PendingDone(pending, ReadWho())
end)

-- asks about one PUG (name); without a name about all of them
function P.CheckOnline(only)
    if running then return false end
    queue = {}
    for _, e in ipairs(P.List()) do
        if not only or P.Normalize(e.name) == P.Normalize(only) then
            local passive
            -- (what the group, the guild or the friends list says needs no question)
            local saved = whoSeen[P.Normalize(e.name)]
            whoSeen[P.Normalize(e.name)] = nil
            passive = OnlineOf(e.name)
            whoSeen[P.Normalize(e.name)] = saved
            if passive == nil then queue[#queue + 1] = e.name end
        end
    end
    if #queue == 0 then
        checkStatus:SetText(only and "Already shown: the game tells us." or "Everybody who can be seen is already shown.")
        ns.UI.RefreshPugs()
        return false
    end
    running = true
    Next()
    return true
end
checkButton:SetScript("OnClick", function()
    local e = Selected()
    if e then P.CheckOnline(e.name) end
end)
checkButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Check online", 1, 1, 1)
    GameTooltip:AddLine("Asks the game (/who) whether the selected player is online. Players in your group, guild or friends list are shown without this.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
checkButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

---------------------------------------------------------------------------
-- Add / edit
---------------------------------------------------------------------------
local EDIT_W = 440
local edit = NewWindow("FetaFonduePugEdit", EDIT_W, 226)
edit:SetFrameStrata(K.STRATA_ALERT)
edit:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
edit:SetMovable(true)
edit:RegisterForDrag("LeftButton")
edit:SetScript("OnDragStart", edit.StartMoving)
edit:SetScript("OnDragStop", edit.StopMovingOrSizing)

-- the name and the specialization side by side: the name box is as wide as the longest name (12 letters, a space, 12 letters)
local NAME_W = 196
local nameLabel = edit:Text("GameFontNormal", 20, -44, NAME_W)
nameLabel:SetText("Name")
local nameBox = K.NewEditBox("FetaFonduePugName", edit)
nameBox:SetSize(NAME_W, 24)
nameBox:SetPoint("TOPLEFT", edit, "TOPLEFT", 20, -64)
nameBox:SetMaxLetters(P.MAX_NAME)

local specLabel = edit:Text("GameFontNormal", 20 + NAME_W + 8, -44, 200)
specLabel:SetText("Specialization")
local specButton = K.NewButton(edit, "Choose a specialization")
specButton:SetSize(EDIT_W - 40 - NAME_W - 8, 24)
specButton:SetPoint("TOPLEFT", edit, "TOPLEFT", 20 + NAME_W + 8, -64)

-- the note: a taller box (several lines), so that it does not look like the name
local noteLabel = edit:Text("GameFontNormal", 20, -104, 400)
noteLabel:SetText("Note")
local noteBox = K.NewEditBox("FetaFonduePugNote", edit)
noteBox:SetSize(EDIT_W - 40, 46)
noteBox:SetPoint("TOPLEFT", edit, "TOPLEFT", 20, -124)
noteBox:SetMultiLine(true)
noteBox:SetTextInsets(6, 6, 6, 6)
noteBox:SetMaxLetters(P.MAX_NOTE)

local errorText = edit:Text("GameFontNormal", 20, -176, EDIT_W - 40)
local save = K.NewButton(edit, "Save")
save:SetSize(110, 26)
save:SetPoint("BOTTOMLEFT", edit, "BOTTOMLEFT", 20, 16)
local cancel = K.NewButton(edit, "Cancel")
cancel:SetSize(110, 26)
cancel:SetPoint("BOTTOMRIGHT", edit, "BOTTOMRIGHT", -20, 16)
cancel:SetScript("OnClick", function() edit:Hide() end)

local editing = nil           -- the entry being changed (nil when adding)
local chosenSpec = nil        -- the spec key chosen in the drop-down

local function ShowChoice()
    local spec = chosenSpec and C.BY_KEY[chosenSpec]
    if spec then
        specButton:SetText("|T" .. spec.icon .. ":16|t " .. K.ClassColored(spec.name, spec.class))
    else
        specButton:SetText("Choose a specialization")
    end
end

-- the drop-down: a list of all specializations (grouped by class, with their icons) under the button
local picker = CreateFrame("Frame", "FetaFonduePugSpecPicker", edit, "BackdropTemplate")
picker:SetBackdrop(K.BOX_BACKDROP)
picker:SetBackdropColor(0.05, 0.05, 0.055, 1)
picker:SetBackdropBorderColor(0.4, 0.4, 0.44, 1)
picker:SetFrameStrata(K.STRATA_ALERT)
picker:SetFrameLevel(edit:GetFrameLevel() + 20)
picker:SetSize(EDIT_W - 40 - NAME_W - 8, 262)
picker:SetPoint("TOPRIGHT", specButton, "BOTTOMRIGHT", 0, -2)
picker:EnableMouse(true)
picker:Hide()

local function RenderSpec(row, item)
    row.text:SetText("")
    if not row.label then
        row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.label:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.label:SetJustifyH("LEFT")
        row.label:SetWordWrap(false)
    end
    local spec = item.spec
    row.label:SetText("|T" .. spec.icon .. ":16|t " .. K.ClassColored(spec.name, spec.class))
    row.onClick = function()
        chosenSpec = spec.key
        ShowChoice()
        picker:Hide()
    end
    row.onEnter, row.onRightClick = nil, nil
end
local pickList = K.CreateScrollList(picker, EDIT_W - 40 - NAME_W - 8 - 8 - 14, 262 - 12, 22, RenderSpec, { stripes = true })
pickList.frame:SetPoint("TOPLEFT", picker, "TOPLEFT", 4, -6)

local function SpecItems()
    local items = {}
    for _, class in ipairs(C.CLASS_ORDER) do
        for _, spec in ipairs(C.BY_CLASS[class] or {}) do items[#items + 1] = { spec = spec } end
    end
    return items
end
P.SpecItems = SpecItems

specButton:SetScript("OnClick", function()
    if picker:IsShown() then picker:Hide() return end
    picker:Show()
    pickList:Render(SpecItems())
end)
edit:HookScript("OnHide", function() picker:Hide() end)

local function Save()
    local okay, err
    if editing then
        okay, err = P.Edit(editing.name, nameBox:GetText(), chosenSpec, noteBox:GetText())
    else
        okay, err = P.Add(nameBox:GetText(), chosenSpec, noteBox:GetText())
    end
    if okay then
        edit:Hide()
        ns.UI.RefreshPugs()
    else
        errorText:SetText("|cffff5050" .. tostring(err or "Could not save.") .. "|r")
    end
end
save:SetScript("OnClick", Save)
nameBox:SetScript("OnEnterPressed", function() noteBox:SetFocus() end)

-- the player I have targeted, when it is a player who is not in the guild (his name goes into the form)
local function TargetedStranger()
    local name
    pcall(function()
        if not (UnitExists("target") and UnitIsPlayer("target")) then return end
        if UnitIsUnit("target", "player") then return end
        local n, last = UnitName("target")
        if not n then return end
        local full = (type(last) == "string" and last ~= "") and (n .. " " .. last) or n
        local guid = UnitGUID("target")
        local roster = ns.GetRoster()
        if roster and roster.total > 0 and ((guid and roster.byGUID[guid]) or ns.RosterFind(roster, full) or ns.RosterFind(roster, n)) then return end
        name = full
    end)
    return name
end
P.TargetedStranger = TargetedStranger

-- entry: an existing entry to change, or nil to add a new one
function OpenEditor(entry)
    if not ns.CanModerate() then return end
    editing = entry
    errorText:SetText("")
    picker:Hide()
    if entry then
        edit:SetTitle("Edit PUG")
        nameBox:SetText(entry.name)
        chosenSpec = entry.spec
        noteBox:SetText(entry.note or "")
    else
        edit:SetTitle("Add a PUG")
        nameBox:SetText(TargetedStranger() or "")
        chosenSpec = nil
        noteBox:SetText("")
    end
    ShowChoice()
    edit:Show()
    if nameBox:GetText() == "" then nameBox:SetFocus() else noteBox:SetFocus() end
end
ns.UI.OpenPugEditor = OpenEditor
addButton:SetScript("OnClick", function() OpenEditor(nil) end)
inviteButton:SetScript("OnClick", function() local e = Selected() if e then ns.UI.PugInvite(e) end end)
editButton:SetScript("OnClick", function() local e = Selected() if e then OpenEditor(e) end end)
removeButton:SetScript("OnClick", function() local e = Selected() if e then ns.UI.PugRemove(e) end end)

ns.UI.PugsUI = {
    page = page, list = list, add = addButton, invite = inviteButton, editBtn = editButton, remove = removeButton, check = checkButton, edit = edit, nameBox = nameBox, noteBox = noteBox,
    specButton = specButton, picker = picker, pickList = pickList, save = save, error = errorText, status = checkStatus,
    OpenRowMenu = OpenRowMenu,
    Select = function(name) selected = name and P.Normalize(name) or nil ns.UI.RefreshPugs() end,     -- (for the tests)
}

-- the online column and the status text stay current while the page is open
local ticking = false
local function Tick()
    if not page:IsShown() then ticking = false return end
    ns.UI.RefreshPugs()
    ns.After(15, Tick)
end
function ns.UI.ShowPugsPage()
    ns.UI.RefreshPugs()
    if not ticking then ticking = true ns.After(15, Tick) end
end

K.RegisterCloser(function() edit:Hide() end)
