---@class ns
local ns = select(2, ...)

-- PUGs: friendly pick-ups the guild grouped with, kept by the officers (everybody who can see the Management screen).
--  * One entry per character name: name, specialization (a planner spec key), a note, when it was added and by whom.
--  * Anybody who can moderate (officers, guild master) adds, edits and removes. The entries travel between officers over the OFFICER
--    channel only (Sync.lua: PG / PQ); the newest revision wins, a removal stays as a tombstone so that it reaches everybody.
--  * Online status is only what the game tells us (group, guild roster, friends list) plus the result of a manual /who check (UIPugs.lua).

local P = {}
ns.Pugs = P

local MAX_NAME, MAX_NOTE, MAX_ENTRIES = 25, 100, 150        -- (a name: 12 letters, a space, 12 letters)
P.MAX_NAME, P.MAX_NOTE = MAX_NAME, MAX_NOTE

-- "Ghost Mage " -> "ghostmage" (case and spaces do not matter; a realm part stays part of the name)
function P.Normalize(name)
    name = tostring(name or ""):gsub("%s+", "")
    return name:lower()
end

local function Store()
    local g = ns.guildName
    if not (ns.DB and g) then return nil end
    local gd = ns.DB.guilds[g]
    if not gd then
        gd = { members = {} }
        ns.DB.guilds[g] = gd
    end
    gd.pugs = gd.pugs or {}
    return gd.pugs
end

-- a planner spec key is a few capital letters and underscores (DRUID_BEAR); anything else is refused
local function ValidSpec(spec)
    spec = tostring(spec or "")
    if spec == "" or #spec > 20 or not spec:match("^[A-Z_]+$") then return false end
    local C = ns.Composition
    if C and C.BY_KEY and not C.BY_KEY[spec] then return false end
    return true
end
P.ValidSpec = ValidSpec

-- the entries that are on the list now, newest first
function P.List()
    local out = {}
    for _, e in pairs(Store() or {}) do
        if not e.gone then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        if (a.addedAt or 0) ~= (b.addedAt or 0) then return (a.addedAt or 0) > (b.addedAt or 0) end
        return P.Normalize(a.name) < P.Normalize(b.name)
    end)
    return out
end

function P.Find(name)
    local store = Store()
    if not store then return nil end
    local e = store[P.Normalize(name)]
    if e and not e.gone then return e end
    return nil
end

-- every entry including the removed ones (officers repeat these so that removals reach everybody)
function P.All()
    local out = {}
    for _, e in pairs(Store() or {}) do out[#out + 1] = e end
    return out
end

-- how many entries there are (removed ones too) and the newest revision: what an officer compares when asking
function P.Digest()
    local n, newest = 0, 0
    for _, e in pairs(Store() or {}) do
        n = n + 1
        if (e.rev or 0) > newest then newest = e.rev end
    end
    return n, newest
end

-- Put an entry in (from an officer's own change, or a message from an officer). Newer revisions win.
function P.Apply(name, spec, note, addedAt, gone, rev, by)
    local store = Store()
    if not store then return false end
    name = ns.CleanText(name):gsub("^%s+", ""):gsub("%s+$", "")
    name = name:sub(1, MAX_NAME):gsub("%s+$", "")
    note = ns.CleanText(note or "", true):gsub("[\r\n]+", " "):gsub("|", "")
    by = by and ns.CleanText(by) or nil
    local key = P.Normalize(name)
    if key == "" or not ValidSpec(spec) then return false end
    local old = store[key]
    if old and (old.rev or 0) >= rev then return false end
    store[key] = {
        name = name:sub(1, MAX_NAME), spec = spec, note = note:sub(1, MAX_NOTE),
        addedAt = addedAt, gone = gone and true or false, rev = rev,
        by = (by and by ~= "" and by:sub(1, MAX_NAME)) or (old and old.by) or nil,
    }
    if ns.RefreshUI then ns.RefreshUI() end
    if P.OnChanged then P.OnChanged() end
    return true
end

local function NextRev(key)
    local old = (Store() or {})[key]
    return math.max(ns.Time(), ((old and old.rev) or 0) + 1)
end

local function Share(entry)
    if entry and ns.Sync and ns.Sync.SendPugEntry then ns.Sync.SendPugEntry(entry) end
end

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local DENIED = "Only officers and the guild master can change the PUG list."

-- Add a PUG. Adding a name that is already there changes that entry (the date and the one who added it stay).
function P.Add(name, spec, note)
    if not ns.CanModerate() then return false, DENIED end
    name, note = Trim(Trim(name):sub(1, MAX_NAME)), Trim(note)
    local key = P.Normalize(name)
    if key == "" then return false, "Enter the player's name." end
    if not ValidSpec(spec) then return false, "Choose a specialization." end
    local store = Store() or {}
    local count = 0
    for _ in pairs(store) do count = count + 1 end
    if count >= MAX_ENTRIES and not store[key] then return false, "The list is full." end
    local old = store[key]
    local addedAt = (old and not old.gone and old.addedAt) or ns.Time()
    local by = (old and not old.gone and old.by) or ns.DisplayName(ns.me or "?")
    if P.Apply(name, spec, note, addedAt, false, NextRev(key), by) then Share(store[key]) end
    return true
end

-- Change an entry: the name, the specialization and the note. A new name moves the entry (the old name is removed for everybody).
function P.Edit(oldName, name, spec, note)
    if not ns.CanModerate() then return false, DENIED end
    local e = P.Find(oldName)
    if not e then return false, "That player is not on the list." end
    name, note = Trim(Trim(name):sub(1, MAX_NAME)), Trim(note)
    local newKey, oldKey = P.Normalize(name), P.Normalize(e.name)
    if newKey == "" then return false, "Enter the player's name." end
    if not ValidSpec(spec) then return false, "Choose a specialization." end
    local store = Store() or {}
    if newKey ~= oldKey and store[newKey] and not store[newKey].gone then return false, "Another PUG has that name." end
    local addedAt, by = e.addedAt, e.by
    if newKey ~= oldKey then
        if P.Apply(e.name, e.spec, e.note, e.addedAt, true, NextRev(oldKey), e.by) then Share(store[oldKey]) end
    end
    if P.Apply(name, spec, note, addedAt, false, NextRev(newKey), by) then Share(store[newKey]) end
    return true
end

function P.Remove(name)
    if not ns.CanModerate() then return false end
    local e = P.Find(name)
    if not e then return false end
    local key = P.Normalize(name)
    if P.Apply(e.name, e.spec, e.note, e.addedAt, true, NextRev(key), e.by) then Share((Store() or {})[key]) end
    return true
end

-- the class of a spec key (for the colour of the name), from the planner's spec table
function P.ClassOf(spec)
    local C = ns.Composition
    local s = C and C.BY_KEY and C.BY_KEY[spec]
    return s and s.class or nil
end
