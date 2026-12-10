---@class ns
local ns = select(2, ...)

---------------------------------------------------------------------------
-- Taxes: every level 60 character at rank Big Feta or above gives 50 gold to the guild bank, once. The addon keeps the list.
--
-- Where the amounts come from (every deposit is one record, and the list adds the records of a player's characters together):
--   * "Verified": read from the guild bank's money log. Whoever has the addon and opens the bank asks the game for the log;
--     the donor does not need the addon. The log is short and only says "3 hours ago", so every deposit is kept as a record
--     and a later reading is matched against the records already known (see AddDeposit).
--   * "Reported": the donor's own addon saw the gold leave his bag while the bank was open. It counts at once; when the log
--     shows the same deposit later it becomes Verified.
--   * "Manual": an officer typed the amount. It replaces what the records said up to that moment; deposits that come later
--     are added on top.
-- Every deposit of every guildmate is recorded, whatever his level or rank: a player is only listed once he is level 60 and at the rank
-- (see GetRows), and then his row shows what he has given so far. A row counts as PAID (check mark, green) only when the gold given on
-- or after T.SINCE (6 December 2026) adds up to 50 gold; gold given before that day is shown in the total but does not make it green.
-- Alts: the list has one row per player, named after his main (or after the alt that is level 60 when the main is not), and a
-- donation of any of his characters counts for that row. The links are the ones the dashboard already uses (ns.GetOriginalOf).
--
-- Unverified in the game: which functions this client offers for the bank's money log (/ff taxes shows it).
---------------------------------------------------------------------------
local T = {}
ns.Taxes = T

T.REQUIRED = 500000             -- 50 gold, in copper
T.LEVEL = 60
T.STALE = 12 * 3600             -- officers are reminded when nobody has read the bank log for this long
T.NAG_EVERY = 3 * 3600
T.MAX_DEPOSITS = 1000           -- every deposit of every guildmate is kept (also of players who are not on the list yet), the oldest go first
T.SINCE = 1796515200            -- 6 December 2026, 00:00 UTC: the day the guild decided on the 50 gold; only gold given from then on counts as paid
T.MAX_COPPER = 1000000000       -- 100,000 gold: nothing bigger is believed
T.SETTLE = 3600                 -- the log only says "n hours ago": a deposit this close to an officer's edit may or may not be in it

---------------------------------------------------------------------------
-- The data of this guild: gd.taxes = { deposits = { {n, c, ts, src, o} }, manual = { [guid] = {...} }, logSeen = time }
---------------------------------------------------------------------------
local function Data()
    local g = ns.guildName
    local gd = g and ns.DB and ns.DB.guilds and ns.DB.guilds[g]
    if not gd then return nil end
    gd.taxes = gd.taxes or {}
    local d = gd.taxes
    d.deposits = d.deposits or {}
    d.manual = d.manual or {}
    d.logSeen = d.logSeen or 0
    return d
end

local function CleanName(name)
    name = tostring(name or "")
    if ns.CleanText then name = ns.CleanText(name) end
    name = name:gsub("|", ""):gsub("%c", " ")
    return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "Purple Xtazy", "Purple-Xtazy" and "Purple" are the same character: with a loaded roster they get the roster's spelling
local function Canon(roster, name)
    local e = roster and roster.total and roster.total > 0 and ns.RosterFind(roster, name)
    if e then return e.sq or ns.Squash(e.name) end
    return ns.Squash(name)
end

---------------------------------------------------------------------------
-- Money as text and back ("50", "12.5", "49g 50s", "1g50s3c")
---------------------------------------------------------------------------
function T.GoldText(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
    local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    gs = gs:gsub("^,", "")
    local out = gs .. "g"
    if s > 0 or c > 0 then out = out .. " " .. s .. "s" end
    if c > 0 then out = out .. " " .. c .. "c" end
    return out
end

-- returns copper, or nil and a reason
function T.ParseGold(text)
    text = tostring(text or ""):lower():gsub(",", "."):gsub("%s+", "")
    if text == "" then return nil, "Type an amount in gold, for example 50." end
    local total, used = 0, 0
    for num, unit in text:gmatch("(%d*%.?%d+)([gsc]?)") do
        local n = tonumber(num)
        if not n then return nil, "That is not an amount." end
        local mult = (unit == "s" and 100) or (unit == "c" and 1) or 10000
        total = total + n * mult
        used = used + #num + #unit
    end
    if used ~= #text then return nil, "That is not an amount. Type gold, for example 50 or 12.5." end
    total = math.floor(total + 0.5)
    if total < 0 or total > T.MAX_COPPER then return nil, "That amount is too big." end
    return total
end

---------------------------------------------------------------------------
-- Which rank has to pay: "Big Feta" and everything above it. The rank is found by its name in the roster; /ff taxes rank <number>
-- sets the number by hand (the number the game counts from: 0 is the guild master), /ff taxes rank auto goes back.
---------------------------------------------------------------------------
T.DEFAULT_RANK = 3
function T.MaxRankIndex()
    local forced = ns.DB and tonumber(ns.DB.taxRank)
    if forced then return forced end
    local roster = ns.GetRoster()
    for _, e in ipairs(roster.list or {}) do
        if e.rank and e.rankIndex and ns.Squash(e.rank) == "bigfeta" then return e.rankIndex end
    end
    return T.DEFAULT_RANK
end

---------------------------------------------------------------------------
-- Deposits
---------------------------------------------------------------------------
local function Prune(d)
    if #d.deposits <= T.MAX_DEPOSITS then return end
    table.sort(d.deposits, function(a, b) return a.ts > b.ts end)
    while #d.deposits > T.MAX_DEPOSITS do table.remove(d.deposits) end
end

-- "6 Dec" (the day the 50 gold counts from), for the column and the tooltip
function T.SinceText()
    local z = math.floor(T.SINCE / 86400) + 719468
    local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return ("%d %s"):format(d, MONTHS[m])
end

function T.Changed()
    if T.OnChanged then T.OnChanged() end
end

-- One deposit: who, how much (copper), when (unix time; from the log it is only known to the hour), where it was read:
--   src "L" = read from the bank log (verified), "R" = reported by the donor's own addon.
-- A deposit that matches a record already known (the same character and amount, at about the same time: the older the deposit, the
-- rougher the time) is not added again; a log line that matches an unverified record verifies it. `claimed` is the set of records
-- already matched during this reading, so that two identical log lines are two deposits and not one.
-- `observed` = I saw it myself (read it, or it is my own report): those are the ones I tell the guild about.
-- Returns "new" or "upgraded" (and the record) when something changed, nil when it was known already or refused.
function T.AddDeposit(name, copper, ts, src, observed, claimed)
    local d = Data()
    name = CleanName(name)
    copper, ts = tonumber(copper), tonumber(ts)
    if not (d and name ~= "" and #name <= 48 and copper and ts) then return nil end
    copper = math.floor(copper)
    local now = ns.Time()
    if copper < 1 or copper > T.MAX_COPPER or ts > now + 600 or ts < now - 3 * 365 * 86400 then return nil end
    src = src == "L" and "L" or "R"
    local roster = ns.GetRoster()
    local key = Canon(roster, name)
    for _, r in ipairs(d.deposits) do
        if not (claimed and claimed[r]) and r.c == copper and Canon(roster, r.n) == key then
            local age = math.max(0, now - math.min(r.ts, ts))
            if math.abs(r.ts - ts) <= 7200 + age * 0.1 then
                if claimed then claimed[r] = true end
                local result
                if src == "L" and r.src ~= "L" then r.src, result = "L", "upgraded" end      -- (the report's own time stays: it is exact)
                if observed and not r.o then r.o = true end
                return result, r
            end
        end
    end
    local r = { n = name, c = copper, ts = math.floor(ts), src = src, o = observed and true or nil }
    d.deposits[#d.deposits + 1] = r
    if claimed then claimed[r] = true end
    Prune(d)
    return "new", r
end

-- from a guildmate (see Sync.lua). A report is only believed from the donor himself, unless it is passed on (relayed = true).
function T.ReceiveDeposit(sender, name, copper, ts, src, relayed)
    if src == "R" and not relayed then
        local roster = ns.GetRoster()
        if Canon(roster, sender) ~= Canon(roster, name) then return false end
    end
    local result = T.AddDeposit(name, copper, ts, src, false)
    if result then T.Changed() end
    return result ~= nil
end

---------------------------------------------------------------------------
-- Reading the bank's money log
---------------------------------------------------------------------------
local lastRead = nil          -- what the last reading found (/ff taxes)
local awaiting = -1e9         -- when I last asked the game for the log (only an answer to my own question is read)
local bankOpen = false

local function MoneyTab() return (tonumber(_G.MAX_GUILDBANK_TABS) or 6) + 1 end

function T.QueryLog()
    if type(QueryGuildBankLog) ~= "function" then
        lastRead = { at = ns.Time(), note = "QueryGuildBankLog does not exist on this client" }
        return false
    end
    local ok, err = pcall(QueryGuildBankLog, MoneyTab())
    if not ok then
        lastRead = { at = ns.Time(), note = "QueryGuildBankLog failed: " .. tostring(err) }
        return false
    end
    awaiting = ns.Now()
    return true
end

local function Pack(...) return { n = select("#", ...), ... } end

-- the log is there (the game said so after my question): every deposit in it becomes a record
function T.ReadLog()
    if ns.Now() - awaiting > 20 then return false end
    local d = Data()
    if not d then return false end
    if type(GetNumGuildBankMoneyTransactions) ~= "function" or type(GetGuildBankMoneyTransaction) ~= "function" then
        lastRead = { at = ns.Time(), note = "the money log functions do not exist on this client" }
        return false
    end
    local okN, n = pcall(GetNumGuildBankMoneyTransactions)
    n = okN and tonumber(n) or nil
    if not n then
        lastRead = { at = ns.Time(), note = "GetNumGuildBankMoneyTransactions gave no number" }
        return false
    end
    local now = ns.Time()
    local claimed = {}
    local lines, deposits, added, other = 0, 0, 0, 0
    local shape
    for i = 1, math.min(n, 200) do
        local res = Pack(pcall(GetGuildBankMoneyTransaction, i))
        if res[1] then
            lines = lines + 1
            shape = res.n - 1
            -- type, name, amount, years, months, days, hours: a client that sends no amount (an older shape) cannot be used
            if shape < 7 then
                lastRead = { at = now, n = n, note = ("the money log lines have %d values, not 7: there is no amount in them"):format(shape), shape = shape }
                return false
            end
            local kind, name, amount, y, mo, dd, h = res[2], res[3], res[4], res[5], res[6], res[7], res[8]
            if tostring(kind):lower() == "deposit" and type(name) == "string" and tonumber(amount) and tonumber(amount) > 0 then
                deposits = deposits + 1
                local age = ((((tonumber(y) or 0) * 365 + (tonumber(mo) or 0) * 30 + (tonumber(dd) or 0)) * 24) + (tonumber(h) or 0)) * 3600
                local result, rec = T.AddDeposit(name, amount, now - age, "L", true, claimed)
                if result then
                    added = added + 1
                    if ns.Sync and ns.Sync.SendTaxDeposit then ns.Sync.SendTaxDeposit(rec) end
                end
            else
                other = other + 1
            end
        end
    end
    d.logSeen = math.max(d.logSeen or 0, now)
    lastRead = { at = now, n = n, lines = lines, deposits = deposits, added = added, other = other, shape = shape }
    if ns.Sync and ns.Sync.SendTaxSeen then ns.Sync.SendTaxSeen(d.logSeen) end
    T.Changed()
    return true
end

-- somebody (a guildmate) read the log at this time
function T.NoteLogSeen(ts)
    local d = Data()
    ts = tonumber(ts)
    if not (d and ts) then return false end
    ts = math.min(ts, ns.Time() + 600)
    if ts <= (d.logSeen or 0) then return false end
    d.logSeen = ts
    T.Changed()
    return true
end

-- when the bank log was last read by anybody with the addon, in seconds ago (nil = never)
function T.LogAge()
    local d = Data()
    if not d or (d.logSeen or 0) <= 0 then return nil end
    return math.max(0, ns.Time() - d.logSeen)
end

function T.LogStale()
    local age = T.LogAge()
    return age == nil or age > T.STALE
end

---------------------------------------------------------------------------
-- My own deposits: while the bank window is open, my gold goes down and the bank's goes up. The donor's addon reports it.
---------------------------------------------------------------------------
local lastMoney, outAmount, outAt, bankEventAt = nil, nil, -1e9, -1e9

local function Money()
    local ok, m = pcall(GetMoney)
    return ok and tonumber(m) or nil
end

local function TryReport()
    if not (bankOpen and outAmount and outAmount > 0) then return end
    local now = ns.Now()
    if now - outAt > 5 or now - bankEventAt > 5 then return end
    local amount = outAmount
    outAmount = nil
    if not (ns.me and ns.me ~= "") then return end
    local result, rec = T.AddDeposit(ns.me, amount, ns.Time(), "R", true)
    if result then
        if ns.Sync and ns.Sync.SendTaxDeposit then ns.Sync.SendTaxDeposit(rec) end
        T.Changed()
    end
    ns.After(2, function() T.QueryLog() end)           -- (the log shows it now: that verifies it)
end

local function Opened()
    bankOpen = true
    lastMoney = Money()
    outAmount = nil
    for _, delay in ipairs({ 0.8, 4 }) do ns.After(delay, function() if bankOpen then T.QueryLog() end end) end
end

local function Closed()
    bankOpen = false
    outAmount = nil
end

local function IsBanker(kind) return Enum and Enum.PlayerInteractionType and kind ~= nil and kind == Enum.PlayerInteractionType.GuildBanker end

ns.HookEvent("GUILDBANKFRAME_OPENED", Opened)
ns.HookEvent("GUILDBANKFRAME_CLOSED", Closed)
ns.HookEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if IsBanker(kind) then Opened() end end)
ns.HookEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if IsBanker(kind) then Closed() end end)
ns.HookEvent("GUILDBANKLOG_UPDATE", function() T.ReadLog() end)
ns.HookEvent("PLAYER_MONEY", function()
    local now = Money()
    if not now then return end
    if bankOpen and lastMoney and now < lastMoney then
        outAmount, outAt = lastMoney - now, ns.Now()
        TryReport()
    end
    lastMoney = now
end)
ns.HookEvent("GUILDBANK_UPDATE_MONEY", function()
    bankEventAt = ns.Now()
    TryReport()
end)

-- /ff taxes read: ask for the log again (the bank has to be open)
function T.ReadNow()
    if not bankOpen then return false, "Open the guild bank first: the game only gives the log while the bank is open." end
    if not T.QueryLog() then return false, (lastRead and lastRead.note) or "The game did not take the question." end
    return true
end
function T.BankIsOpen() return bankOpen end

---------------------------------------------------------------------------
-- Officers' changes. st: 0 = this amount (replaces the records up to now), 1 = off the list, 2 = back to automatic.
-- Kept per player under the guid of his main (or of the character an officer used), newest revision wins.
---------------------------------------------------------------------------
function T.ApplyManual(guid, rev, ts, st, amt, by, name)
    local d = Data()
    guid, rev, ts, st, amt = tostring(guid or ""), tonumber(rev), tonumber(ts), tonumber(st), tonumber(amt) or 0
    if not (d and guid ~= "" and rev and ts and (st == 0 or st == 1 or st == 2)) then return false end
    amt = math.max(0, math.min(T.MAX_COPPER, math.floor(amt)))
    local old = d.manual[guid]
    if old and (old.rev or 0) >= rev then return false end
    d.manual[guid] = { st = st, amt = amt, ts = math.floor(ts), rev = math.floor(rev), by = CleanName(by), name = CleanName(name) }
    return true
end

local function SetManual(guid, name, st, amt)
    if not ns.CanModerate() then return false, "Only officers can change the list." end
    local d = Data()
    if not (d and guid) then return false, "The guild is not known yet." end
    local old = d.manual[guid]
    local now = ns.Time()
    local rev = math.max(now, ((old and old.rev) or 0) + 1)
    if not T.ApplyManual(guid, rev, now, st, amt, ns.me or "", name) then return false, "Could not save." end
    if ns.Sync and ns.Sync.SendTaxManual then ns.Sync.SendTaxManual(guid, d.manual[guid]) end
    T.Changed()
    return true
end

function T.MainKey(guid) return (ns.GetOriginalOf and ns.GetOriginalOf(guid)) or guid end

-- row: a row of T.GetRows()
function T.EditRow(row, copper) return SetManual(row.key, row.name, 0, copper) end
function T.RemoveRow(row) return SetManual(row.key, row.name, 1, 0) end
function T.AutoRow(row) return SetManual(row.key, row.name, 2, 0) end

-- add somebody by his character name (he has to be in the guild); an existing row is changed
function T.AddByName(name, copper)
    name = CleanName(name)
    if name == "" then return false, "Type the name of a character." end
    local roster = ns.GetRoster()
    local e = ns.RosterFind(roster, name)
    if not (e and e.guid) then return false, "That character is not in the guild." end
    return SetManual(T.MainKey(e.guid), ns.DisplayName(e.name), 0, copper)
end

---------------------------------------------------------------------------
-- The list: one row per player. Returns rows, paid, total.
--   row = { key, name, class, level, rank, amount (all the gold so far), since (the gold given on or after T.SINCE),
--           status ("V" verified, "R" reported, "M" manual, nil = nothing yet), paid (since >= 50 gold), manual }
-- Not yet paid first, then paid, each in alphabetical order.
---------------------------------------------------------------------------
function T.GetRows()
    local rows = {}
    local d = Data()
    local roster = ns.GetRoster()
    if not d or (roster.total or 0) < 1 then return rows, 0, 0 end
    local maxRank = T.MaxRankIndex()

    -- the players: a main with his alts (the dashboard's links)
    local fams, order, mainOf = {}, {}, {}
    for _, e in ipairs(roster.list) do
        if e.guid then
            local main = T.MainKey(e.guid)
            local f = fams[main]
            if not f then
                f = { key = main, list = {}, deps = {} }
                fams[main] = f
                order[#order + 1] = f
            end
            f.list[#f.list + 1] = e
            mainOf[e.guid] = main
        end
    end
    for _, r in ipairs(d.deposits) do
        local e = ns.RosterFind(roster, r.n)
        local main = e and e.guid and mainOf[e.guid]
        if main then local f = fams[main] f.deps[#f.deps + 1] = r end
    end

    local function Eligible(e) return (tonumber(e.level) or 0) >= T.LEVEL and e.rankIndex ~= nil and e.rankIndex <= maxRank end
    local function ManualFor(f)
        local best
        local function Consider(g)
            local m = g and d.manual[g]
            if m and (not best or (m.rev or 0) > (best.rev or 0)) then best = m end
        end
        Consider(f.key)
        for _, e in ipairs(f.list) do Consider(e.guid) end
        return best
    end

    local function Row(f, who, man)
        local amount, since, hasL, hasR = 0, 0, false, false
        local overriding = man and man.st == 0
        local after = overriding and ((man.ts or 0) + T.SETTLE) or nil
        if overriding then
            amount = man.amt or 0
            -- what an officer typed after the day counts as given since then: he knows what the player gave
            if (man.ts or 0) >= T.SINCE then since = amount end
        end
        for _, r in ipairs(f.deps) do
            if not after or r.ts > after then
                amount = amount + r.c
                if r.ts >= T.SINCE then since = since + r.c end
                if r.src == "L" then hasL = true else hasR = true end
            end
        end
        local status
        if hasR then status = "R" elseif hasL then status = "V" elseif overriding then status = "M" end      -- (an officer's amount stays Manual until gold comes in after it)
        return {
            key = f.key, guid = who and who.guid, name = who and ns.DisplayName(who.name) or (man and man.name) or "?",
            class = who and who.class, level = who and who.level, rank = who and who.rank,
            amount = amount, since = since, status = status, paid = since >= T.REQUIRED, manual = overriding and true or false,
        }
    end

    for _, f in ipairs(order) do
        local best
        for _, e in ipairs(f.list) do
            if Eligible(e) then
                if not best then
                    best = e
                elseif best.guid ~= f.key then
                    if e.guid == f.key or e.rankIndex < best.rankIndex
                        or (e.rankIndex == best.rankIndex and ns.Squash(e.name) < ns.Squash(best.name)) then best = e end
                end
            end
        end
        local man = ManualFor(f)
        if man and man.st == 2 then man = nil end
        if man and man.st == 1 then
            -- taken off the list by an officer
        elseif best then
            rows[#rows + 1] = Row(f, best, man)
        elseif man then
            local who
            for _, e in ipairs(f.list) do if e.guid == f.key then who = e end end
            rows[#rows + 1] = Row(f, who or f.list[1], man)
        end
    end
    -- an officer added somebody who has left the guild (nobody in the roster is linked to that guid)
    for guid, man in pairs(d.manual) do
        if man.st == 0 and not mainOf[guid] and not fams[guid] then
            rows[#rows + 1] = Row({ key = guid, deps = {}, list = {} }, nil, man)
        end
    end

    local paid = 0
    for _, r in ipairs(rows) do if r.paid then paid = paid + 1 end end
    table.sort(rows, function(a, b)
        if a.paid ~= b.paid then return not a.paid end
        local x, y = ns.Squash(a.name), ns.Squash(b.name)
        if x ~= y then return x < y end
        return tostring(a.key) < tostring(b.key)
    end)
    return rows, paid, #rows
end

-- the players an officer took off the list: they are ignored until an officer lets them back (name, class, who, key)
function T.GetIgnored()
    local out = {}
    local d = Data()
    if not d then return out end
    local roster = ns.GetRoster()
    for guid, m in pairs(d.manual) do
        if m.st == 1 then
            local e = roster.byGUID and roster.byGUID[guid]
            out[#out + 1] = { key = guid, name = (e and ns.DisplayName(e.name)) or m.name or "?", class = e and e.class, by = m.by }
        end
    end
    table.sort(out, function(a, b)
        local x, y = ns.Squash(a.name), ns.Squash(b.name)
        if x ~= y then return x < y end
        return a.key < b.key
    end)
    return out
end

---------------------------------------------------------------------------
-- What Sync needs to compare and to tell
---------------------------------------------------------------------------
-- how many records and how new the newest is (the ask of a guildmate who logs in)
function T.Digest()
    local d = Data()
    if not d then return 0, 0 end
    local count, newest = #d.deposits, 0
    for _, r in ipairs(d.deposits) do if r.ts > newest then newest = r.ts end end
    for _, m in pairs(d.manual) do
        count = count + 1
        if (m.rev or 0) > newest then newest = m.rev end
    end
    return count, newest
end

-- the records, newest first (observed = only the ones I saw myself)
function T.Deposits(observedOnly, limit)
    local d = Data()
    local out = {}
    if not d then return out end
    for _, r in ipairs(d.deposits) do
        if not observedOnly or r.o then out[#out + 1] = r end
    end
    table.sort(out, function(a, b)
        if a.ts ~= b.ts then return a.ts > b.ts end
        return tostring(a.n) .. a.c < tostring(b.n) .. b.c
    end)
    while limit and #out > limit do table.remove(out) end
    return out
end

-- the officers' entries, in a fixed order
function T.ManualEntries()
    local d = Data()
    local out = {}
    if not d then return out end
    for guid, m in pairs(d.manual) do out[#out + 1] = { guid = guid, m = m } end
    table.sort(out, function(a, b) return a.guid < b.guid end)
    return out
end

function T.LogSeen()
    local d = Data()
    return d and d.logSeen or 0
end

---------------------------------------------------------------------------
-- The reminder for officers: when nobody has read the bank log for a while, the gold given since then can scroll out of it
---------------------------------------------------------------------------
local function AgeWords(secs)
    if secs < 5400 then return math.max(1, math.floor(secs / 60 + 0.5)) .. " minutes" end
    if secs < 129600 then return math.floor(secs / 3600 + 0.5) .. " hours" end
    return math.floor(secs / 86400 + 0.5) .. " days"
end
T.AgeWords = AgeWords

local lastNag = -1e9
function T.CheckNag()
    if not ns.worldReady then return false end
    if ns.DB and ns.DB.taxNag == false then return false end
    if not ns.CanModerate() then return false end
    if ns.InInstance and ns.InInstance() then return false end
    if not T.LogStale() then return false end
    if ns.Now() - lastNag < T.NAG_EVERY then return false end
    local _, paid, total = T.GetRows()
    if total == 0 or paid >= total then return false end        -- (nothing to lose)
    lastNag = ns.Now()
    local age = T.LogAge()
    ns.Print(("Taxes: %s has looked at the guild bank log %s. %d of %d have paid. Open the guild bank (anybody with the addon) so new donations are not lost when they scroll out of the log."):format(
        "nobody", age and ("for " .. AgeWords(age)) or "yet", paid, total))
    return true
end

local watching = false
function T.StartWatch()
    if watching then return end
    watching = true
    local function Tick()
        T.CheckNag()
        ns.After(1800, Tick)
    end
    ns.After(90, Tick)
end

---------------------------------------------------------------------------
-- /ff taxes: what the client offers and what the last reading found
---------------------------------------------------------------------------
function T.Probe(arg)
    arg = tostring(arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if arg:match("^rank") then
        local value = arg:match("^rank%s+(%S+)")
        if value == "auto" or value == "reset" then
            ns.DB.taxRank = nil
        elseif tonumber(value) then
            ns.DB.taxRank = math.max(0, math.min(9, math.floor(tonumber(value))))
        else
            ns.Print("Usage: /ff taxes rank <number>|auto   (0 = guild master, 1, 2, 3 = Big Feta in this guild)")
            return
        end
        ns.Print(("Taxes: ranks up to index %d pay (%s)."):format(T.MaxRankIndex(), ns.DB.taxRank and "set by hand" or "found by the rank name Big Feta, or 3"))
        T.Changed()
        return
    end
    if arg == "nag" then
        ns.DB.taxNag = not (ns.DB.taxNag ~= false)
        ns.Print("Taxes: the reminder to open the bank is " .. (ns.DB.taxNag == false and "OFF" or "ON") .. ".")
        return
    end
    if arg == "read" then
        local ok, why = T.ReadNow()
        ns.Print(ok and "Taxes: asked the game for the bank log." or ("Taxes: " .. tostring(why)))
        return
    end
    local function Has(f) return type(f) == "function" and "yes" or "MISSING" end
    ns.Print(("Taxes: QueryGuildBankLog %s, GetNumGuildBankMoneyTransactions %s, GetGuildBankMoneyTransaction %s, money log tab %d. Bank open: %s."):format(
        Has(QueryGuildBankLog), Has(GetNumGuildBankMoneyTransactions), Has(GetGuildBankMoneyTransaction), MoneyTab(), tostring(bankOpen)))
    if lastRead then
        if lastRead.note then
            ns.Print("Taxes: last reading: " .. lastRead.note .. ".")
        else
            ns.Print(("Taxes: last reading %s ago: %d lines (%d values each), %d deposits, %d of them new, %d other lines."):format(
                AgeWords(math.max(60, ns.Time() - lastRead.at)), lastRead.lines or 0, lastRead.shape or 0, lastRead.deposits or 0, lastRead.added or 0, lastRead.other or 0))
        end
    else
        ns.Print("Taxes: the log has not been read in this session (open the guild bank, then /ff taxes again).")
    end
    local rows, paid, total = T.GetRows()
    local count = Data() and #Data().deposits or 0
    ns.Print(("Taxes: %d records, %d rows (%d paid), ranks up to index %d pay, level %d and up. Bank log last read by anybody: %s."):format(
        count, total, paid, T.MaxRankIndex(), T.LEVEL, T.LogAge() and (AgeWords(T.LogAge()) .. " ago") or "never"))
    ns.Print("Taxes: /ff taxes read, /ff taxes rank <number>|auto, /ff taxes nag")
end
