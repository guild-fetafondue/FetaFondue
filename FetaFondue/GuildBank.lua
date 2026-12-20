---@class ns
local ns = select(2, ...)

---------------------------------------------------------------------------
-- The guild bank contents. The game only tells what is in the bank while somebody has it open, so: whoever opens the bank with the
-- addon saves what he sees (every tab he may view: name, picture, and per slot the item and the count), and shares it with the guild.
-- Everybody keeps the newest snapshot of every tab and passes it on (like the gold in the bank, see Stats.lua).
--   GH|time|tab|parts|icon|by|name   the header of one tab (parts = how many GD messages follow; 0 = the tab is empty)
--   GD|time|tab|part|slot.item.count,slot.item.count,...   a piece of the items of the tab
--   GQ|newest                        a guildmate who logs in asks: this is the newest snapshot I have
-- UNVERIFIED in the game (client 1.60.1): the bank item functions below (GetNumGuildBankTabs, GetGuildBankTabInfo, GetGuildBankItemLink,
-- GetGuildBankItemInfo, QueryGuildBankTab) and the event GUILDBANKBAGSLOTS_CHANGED. /ff gbank says which exist and what was read.
---------------------------------------------------------------------------
local G = {}
ns.GuildBank = G

G.MAX_TABS, G.MAX_SLOTS = 8, 98
-- how the game lays the slots out (seen in the game's bank window): 14 columns of 7 rows; slots 1..7 are the first column, 8..14 the second, ...
G.COLS, G.ROWS = 14, 7

local function GuildData()
    return ns.guildName and ns.DB and ns.DB.guilds and ns.DB.guilds[ns.guildName] or nil
end

-- { ts = newest, tabs = { [tab number] = { name, icon, ts, by, items = { [slot] = { id, n } } } } } or nil when nobody has looked yet
function G.Get()
    local gd = GuildData()
    local gb = gd and gd.gbank
    if gb and gb.tabs and next(gb.tabs) then return gb end
    return nil
end

local function Store()
    local gd = GuildData()
    if not gd then return nil end
    gd.gbank = gd.gbank or { ts = 0, tabs = {} }
    gd.gbank.tabs = gd.gbank.tabs or {}
    return gd.gbank
end

-- the tabs in order: { { tab = 1, name, icon, ts, by, items, count } ... }
function G.Tabs()
    local gb = G.Get()
    local out = {}
    if not gb then return out end
    for tab, rec in pairs(gb.tabs) do
        local n = 0
        for _ in pairs(rec.items or {}) do n = n + 1 end
        out[#out + 1] = { tab = tab, name = rec.name, icon = rec.icon, ts = rec.ts, by = rec.by, items = rec.items or {}, count = n }
    end
    table.sort(out, function(a, b) return a.tab < b.tab end)
    return out
end

-- the newest snapshot of any tab (0 = nothing known)
function G.Newest()
    local gb = G.Get()
    local newest = 0
    if gb then for _, rec in pairs(gb.tabs) do if (rec.ts or 0) > newest then newest = rec.ts end end end
    return newest
end

-- what is in a slot as a comparable text (to tell whether a tab changed)
local function Signature(rec)
    local keys = {}
    for slot in pairs(rec.items or {}) do keys[#keys + 1] = slot end
    table.sort(keys)
    local parts = { tostring(rec.name or ""), tostring(rec.icon or "") }
    for _, slot in ipairs(keys) do parts[#parts + 1] = ("%d.%d.%d"):format(slot, rec.items[slot].id, rec.items[slot].n) end
    return table.concat(parts, ",")
end

-- Keep one tab (mine or from a guildmate): only when it is newer than what we have. Returns true when something changed.
function G.SetTab(tab, name, icon, items, ts, by)
    local store = Store()
    tab, ts = tonumber(tab), tonumber(ts)
    if not (store and tab and ts) or tab < 1 or tab > G.MAX_TABS then return false end
    local old = store.tabs[tab]
    if old and (old.ts or 0) >= ts then return false end
    local rec = { name = tostring(name or ""):sub(1, 30), icon = tonumber(icon) or nil, ts = ts, by = tostring(by or ""):sub(1, 30), items = items or {} }
    local changed = not old or Signature(old) ~= Signature(rec)
    store.tabs[tab] = rec
    if ts > (store.ts or 0) then store.ts = ts end
    return true, changed
end

---------------------------------------------------------------------------
-- reading the bank (only while it is open)
---------------------------------------------------------------------------
local function Has(f) return type(f) == "function" end

local readLog = {}
local function Note(text)
    readLog[#readLog + 1] = ("%s %s"):format(date and date("%H:%M:%S") or "", text)
    while #readLog > 14 do table.remove(readLog, 1) end
end

local function NumTabs()
    if not Has(GetNumGuildBankTabs) then return 0 end
    local ok, n = pcall(GetNumGuildBankTabs)
    return ok and tonumber(n) or 0
end

-- one tab as the game shows it now: name, icon, items. nil when the tab may not be viewed or the functions are missing.
function G.ReadTab(tab)
    if not (Has(GetGuildBankTabInfo) and Has(GetGuildBankItemLink)) then return nil end
    local ok, name, icon, viewable = pcall(GetGuildBankTabInfo, tab)
    if not ok or viewable == false or name == nil then return nil end
    local items, count = {}, 0
    for slot = 1, G.MAX_SLOTS do
        local okL, link = pcall(GetGuildBankItemLink, tab, slot)
        local id = okL and link and tonumber(tostring(link):match("item:(%d+)"))
        if id and id > 0 then
            local n = 1
            if Has(GetGuildBankItemInfo) then
                local okI, _, c = pcall(GetGuildBankItemInfo, tab, slot)
                if okI and tonumber(c) and tonumber(c) > 0 then n = math.floor(tonumber(c)) end
            end
            items[slot] = { id = id, n = n }
            count = count + 1
        end
    end
    return { name = tostring(name or ""), icon = tonumber(icon), items = items, count = count }
end

local isOpen = false
local queried = {}            -- [tab] = when the game was asked for it (this visit)
local emptyReads = {}         -- [tab] = how many times in a row it looked empty (a tab that is still loading looks empty too)

-- Read the tabs that were asked for. A tab that looks empty is only believed after it looked empty twice (it may still be loading).
local function ReadAll(final)
    if not isOpen and not final then return end
    local changedTabs = {}
    local now = ns.Time()
    for tab = 1, math.min(NumTabs(), G.MAX_TABS) do
        if queried[tab] then
            local data = G.ReadTab(tab)
            if data then
                local believe = data.count > 0
                if not believe then
                    emptyReads[tab] = (emptyReads[tab] or 0) + 1
                    believe = emptyReads[tab] >= 2
                else
                    emptyReads[tab] = 0
                end
                if believe then
                    local ok, changed = G.SetTab(tab, data.name, data.icon, data.items, now, ns.me or "")
                    if ok then
                        -- the same content a moment later only renews the time here (nothing to tell the guild); a change is sent
                        if changed then changedTabs[#changedTabs + 1] = tab end
                    end
                end
                Note(("tab %d '%s': %d items"):format(tab, data.name, data.count))
            end
        end
    end
    if #changedTabs > 0 then
        if ns.RefreshUI then ns.RefreshUI() end
        if ns.Sync and ns.Sync.OnGuildBankItems then ns.Sync.OnGuildBankItems(changedTabs) end
    end
    return changedTabs
end
G.ReadAll = ReadAll

local readQueued = false
local function QueueRead(delay)
    if readQueued then return end
    readQueued = true
    ns.After(delay or 1, function()
        readQueued = false
        ReadAll(false)
    end)
end

local function Opened()
    isOpen = true
    queried, emptyReads = {}, {}
    Note("bank opened")
    local n = math.min(NumTabs(), G.MAX_TABS)
    for tab = 1, n do
        -- ask the game for every tab, one after the other (it only sends the tab that is asked for), then look
        ns.After(0.4 * tab, function()
            if not isOpen then return end
            queried[tab] = ns.Now()
            if Has(QueryGuildBankTab) then pcall(QueryGuildBankTab, tab) end
        end)
    end
    for _, delay in ipairs({ 0.4 * n + 1.5, 0.4 * n + 4, 0.4 * n + 9 }) do
        ns.After(delay, function() ReadAll(false) end)
    end
end

local function Closed()
    if not isOpen then return end
    ReadAll(false)
    isOpen = false
    Note("bank closed")
end

local function IsBanker(kind) return Enum and Enum.PlayerInteractionType and kind ~= nil and kind == Enum.PlayerInteractionType.GuildBanker end

ns.HookEvent("GUILDBANKFRAME_OPENED", Opened)
ns.HookEvent("GUILDBANKFRAME_CLOSED", Closed)
ns.HookEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if IsBanker(kind) then Opened() end end)
ns.HookEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if IsBanker(kind) then Closed() end end)
ns.HookEvent("GUILDBANKBAGSLOTS_CHANGED", function() if isOpen then QueueRead(1) end end)

function G.IsOpen() return isOpen end

---------------------------------------------------------------------------
-- sharing: the messages of a snapshot, and taking in the ones of a guildmate
---------------------------------------------------------------------------
local function Clean(s, max) return (tostring(s or ""):gsub("[|;~,%c]", ""):sub(1, max or 30)) end

-- the messages for these tabs (default: all of them), each as a header and its pieces
function G.Messages(only)
    local out = {}
    local want
    if only then want = {} for _, t in ipairs(only) do want[t] = true end end
    for _, t in ipairs(G.Tabs()) do
        if not want or want[t.tab] then
            local slots = {}
            for slot in pairs(t.items) do slots[#slots + 1] = slot end
            table.sort(slots)
            local chunks, cur = {}, ""
            for _, slot in ipairs(slots) do
                local token = ("%d.%d.%d"):format(slot, t.items[slot].id, t.items[slot].n)
                if #cur + #token + 1 > 190 and cur ~= "" then chunks[#chunks + 1] = cur cur = "" end
                cur = (cur == "") and token or (cur .. "," .. token)
            end
            if cur ~= "" then chunks[#chunks + 1] = cur end
            out[#out + 1] = ("GH|%d|%d|%d|%d|%s|%s"):format(t.ts, t.tab, #chunks, tonumber(t.icon) or 0, Clean(t.by, 20), Clean(t.name, 30))
            for i, piece in ipairs(chunks) do out[#out + 1] = ("GD|%d|%d|%d|%s"):format(t.ts, t.tab, i, piece) end
        end
    end
    return out
end

local pending = {}            -- [tab] = a snapshot that is arriving: { ts, parts, got, count, by, name, icon, skip }

local function Commit(tab, p)
    local items = {}
    for i = 1, p.parts do
        for slotText, idText, nText in tostring(p.got[i] or ""):gmatch("(%d+)%.(%d+)%.(%d+)") do
            local slot, id, n = tonumber(slotText), tonumber(idText), tonumber(nText)
            if slot >= 1 and slot <= G.MAX_SLOTS and id >= 1 and id < 10000000 and n >= 1 and n <= 100000 then items[slot] = { id = id, n = n } end
        end
    end
    pending[tab] = nil
    return G.SetTab(tab, p.name, p.icon, items, p.ts, p.by)
end

-- returns true when something was taken in
function G.ReceiveHeader(ts, tab, parts, icon, by, name)
    ts, tab, parts, icon = tonumber(ts), tonumber(tab), tonumber(parts), tonumber(icon)
    if not (ts and tab and parts and icon) or tab < 1 or tab > G.MAX_TABS or parts < 0 or parts > 12 then return false end
    ts = math.min(ts, ns.Time() + 600)                  -- (a time that has not come yet is not believed)
    local store = Store()
    if not store then return false end
    local old = store.tabs[tab]
    if old and (old.ts or 0) >= ts then pending[tab] = { ts = ts, skip = true } return false end
    local p = { ts = ts, parts = parts, got = {}, count = 0, by = ns.CleanText and ns.CleanText(by) or by, name = ns.CleanText and ns.CleanText(name) or name, icon = icon > 0 and icon or nil }
    pending[tab] = p
    if parts == 0 then return (Commit(tab, p)) end
    return false
end

function G.ReceiveChunk(ts, tab, part, text)
    ts, tab, part = tonumber(ts), tonumber(tab), tonumber(part)
    if not (ts and tab and part) then return false end
    ts = math.min(ts, ns.Time() + 600)
    local p = pending[tab]
    if not p or p.skip or p.ts ~= ts or part < 1 or part > p.parts or p.got[part] then return false end
    p.got[part] = text
    p.count = p.count + 1
    if p.count >= p.parts then return (Commit(tab, p)) end
    return false
end

---------------------------------------------------------------------------
-- The note on top of the Guild Bank tab: what the guild needs. Officers and up write it, everybody reads it. One text for the whole guild;
-- the newest revision wins (a revision is the time of the save, always at least one more than the one it replaces). It travels on the
-- guild channel in pieces:
--   GN|rev|part|parts|by|text   a piece of the note (backslash and new line escaped, cut only between characters)
--   GA|rev                      somebody who logs in asks: this is the newest revision I have (0 = none)
-- Only an officer's pieces are believed (ns.IsOfficerSender) and only an officer answers an ask, like the raid calendar.
---------------------------------------------------------------------------
G.NOTE_MAX, G.NOTE_PIECE, G.NOTE_PARTS = 600, 150, 12

local function NoteStore()
    local gd = GuildData()
    return gd
end

-- { text, rev, by } or nil when nobody has written one
function G.Note()
    local gd = NoteStore()
    local n = gd and gd.gbankNote
    if n and (n.rev or 0) > 0 then return n end
    return nil
end

-- the text cut to what the guild can hold (G.NOTE_MAX letters, G.NOTE_PARTS pieces) and the pieces it travels in
function G.NotePieces(text)
    text = (tostring(text or ""):gsub("\r\n?", "\n"))
    local pieces, cur, kept, chars = {}, "", {}, 0
    local i, n = 1, #text
    while i <= n and chars < G.NOTE_MAX do
        local b = text:byte(i)
        local len = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
        local ch = text:sub(i, i + len - 1)
        local esc = ch
        if ch == "\\" then esc = "\\\\" elseif ch == "\n" then esc = "\\n" end
        if #cur + #esc > G.NOTE_PIECE then
            pieces[#pieces + 1] = cur
            cur = ""
            if #pieces >= G.NOTE_PARTS then break end
        end
        cur = cur .. esc
        kept[#kept + 1] = ch
        chars = chars + 1
        i = i + len
    end
    if cur ~= "" and #pieces < G.NOTE_PARTS then pieces[#pieces + 1] = cur end
    return pieces, table.concat(kept)
end

local function NoteBy(by) return (tostring(by or ""):gsub("[|%c]", ""):sub(1, 25)) end

-- I write the note (officers and up). Returns true when it changed; the caller then tells the guild (ns.Sync.AdvertiseGuildNote).
function G.SetNote(text)
    if not (ns.CanModerate and ns.CanModerate()) then return false end
    local gd = NoteStore()
    if not gd then return false end
    local clean = ns.CleanText and ns.CleanText(text, true) or tostring(text or "")
    local _, kept = G.NotePieces(clean)
    local old = gd.gbankNote
    if old and (old.rev or 0) > 0 then
        if old.text == kept then return false end
    elseif kept == "" then
        return false
    end
    gd.gbankNote = { text = kept, rev = math.max(ns.Time(), ((old and old.rev) or 0) + 1), by = NoteBy(ns.DisplayName and ns.DisplayName(ns.me) or ns.me) }
    return true
end

-- the messages of the note (nil when there is none)
function G.NoteMessages()
    local n = G.Note()
    if not n then return nil end
    local pieces = G.NotePieces(n.text)
    if #pieces == 0 then pieces = { "" } end
    local out = {}
    for i, piece in ipairs(pieces) do
        out[#out + 1] = ("GN|%d|%d|%d|%s|%s"):format(n.rev, i, #pieces, NoteBy(n.by), piece)
    end
    return out
end

local noteIncoming, noteIncomingCount = {}, 0          -- [rev] = { parts, got, total, by }

-- one piece of a guildmate's note (the caller has checked that the sender is an officer). Returns true when the note changed.
function G.ReceiveNotePiece(rev, part, total, by, piece)
    rev, part, total = tonumber(rev), tonumber(part), tonumber(total)
    if not (rev and part and total) or total < 1 or total > G.NOTE_PARTS or part < 1 or part > total then return false end
    if rev < 1100000000 or rev > ns.Time() + 86400 then return false end
    piece = tostring(piece or "")
    if #piece > G.NOTE_PIECE + 40 then return false end
    local gd = NoteStore()
    if not gd then return false end
    if rev <= ((gd.gbankNote and gd.gbankNote.rev) or 0) then return false end
    local inc = noteIncoming[rev]
    if not inc then
        if noteIncomingCount >= 4 then noteIncoming, noteIncomingCount = {}, 0 end          -- (a flood of made-up revisions)
        inc = { parts = {}, got = 0, total = total, by = by }
        noteIncoming[rev] = inc
        noteIncomingCount = noteIncomingCount + 1
    end
    if inc.total ~= total then return false end
    if not inc.parts[part] then
        inc.parts[part] = piece
        inc.got = inc.got + 1
    end
    if inc.got < inc.total then return false end
    noteIncoming[rev] = nil
    local ordered = {}
    for i = 1, inc.total do ordered[i] = inc.parts[i] end
    local text = (table.concat(ordered):gsub("\\(.)", function(c) if c == "n" then return "\n" end return c end))
    if ns.CleanText then text = ns.CleanText(text, true) end
    local _, kept = G.NotePieces(text)
    gd.gbankNote = { text = kept, rev = rev, by = NoteBy(ns.CleanText and ns.CleanText(inc.by) or inc.by) }
    return true
end

---------------------------------------------------------------------------
-- /ff gbank
---------------------------------------------------------------------------
function G.Probe()
    local function Yes(f) return Has(f) and "available" or "MISSING" end
    ns.Print(("Guild bank contents: GetNumGuildBankTabs %s, GetGuildBankTabInfo %s, GetGuildBankItemLink %s, GetGuildBankItemInfo %s, QueryGuildBankTab %s. Bank open: %s. Tabs the game reports: %d."):format(
        Yes(GetNumGuildBankTabs), Yes(GetGuildBankTabInfo), Yes(GetGuildBankItemLink), Yes(GetGuildBankItemInfo), Yes(QueryGuildBankTab), tostring(isOpen), NumTabs()))
    local tabs = G.Tabs()
    if #tabs == 0 then
        ns.Print("Nothing saved yet: nobody has opened the guild bank with the addon since this version.")
    else
        for _, t in ipairs(tabs) do
            ns.Print(("  tab %d '%s': %d items, seen %s by %s"):format(t.tab, t.name, t.count, date and date("%Y-%m-%d %H:%M", t.ts) or tostring(t.ts), tostring(t.by)))
        end
    end
    for _, line in ipairs(readLog) do ns.Print("  " .. line) end
end
