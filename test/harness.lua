-- Minimal WoW client stub for AHProfit. Run: lua test/harness.lua (from the project directory)
-- The clock sits 10 minutes after the bundled price file, whatever its feed time is (the file is rebuilt hourly).
local seedTime = tonumber(assert(io.open("AHProfit/Data.lua")):read("*a"):match("ns%.seed = { t = (%d+)"))
local S = { time = seedTime + 600, faction = "Alliance", realm = "TestRealm", ready = true, pages = {}, page = 0, sent = 0, more = 0, count = {} }
local items = {}  -- id -> {vendor, bind, quality}
local handlers, tipcb, timers, chat = nil, nil, {}, {}
function GetServerTime() return S.time end
time = function() return S.time end
function GetRealmName() return S.realm end
function UnitFactionGroup() return S.faction, S.faction end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
C_Item = {
    GetItemInfo = function(id) local i = items[id]; if not i then return nil end
        return "n", "l", i[3], 1, 1, "t", "st", 20, "", 1, i[1], 7, 0, i[2] end,
    GetItemCount = function(id) return S.count[id] or 0 end,
}
Enum = { TooltipDataType = { Item = 0 }, AuctionHouseSortOrder = { Price = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(t, fn) assert(t == 0); tipcb = fn end }
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return S.ready end,
    SendBrowseQuery = function(q) assert(q.searchString == "" and q.sorts[1].sortOrder == 0); S.sent = S.sent + 1; S.page = 1 end,
    GetBrowseResults = function() return S.pages[1] or {} end,
    HasFullBrowseResults = function() return S.page >= #S.pages end,
    RequestMoreBrowseResults = function() S.more = S.more + 1; S.page = S.page + 1 end,
}
local frame = { Hide = function() end, RegisterEvent = function() end, SetScript = function(_, _, fn) handlers = fn end }
function CreateFrame() return frame end
SlashCmdList = {}
local ns = {}
local function load(f) local fn = assert(loadfile("AHProfit/" .. f)); fn("AHProfit", ns) end
local function fire(ev, a) handlers(frame, ev, a) end
local function tip(id) local out = {}
    local tt = { AddDoubleLine = function(_, l, r) out[#out + 1] = (l .. " => " .. r):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end }
    tipcb(tt, { id = id }); return out end
local function R(id, price, q) return { itemKey = { itemID = id }, minPrice = price, totalQuantity = q } end
local pass, fail = 0, 0
local function ok(name, cond, extra) if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. " " .. tostring(extra or "")) end end
local function has(lines, s) for _, l in ipairs(lines) do if l:find(s, 1, true) then return true end end return false end

load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "Other"); ok("ignores other addons", AHProfitDB == nil)
fire("ADDON_LOADED", "AHProfit")
ok("defaults", AHProfitDB.enabled and AHProfitDB.autoscan == true and AHProfitDB.cut == 5)
ok("seed loaded", ns.seed.n > 2000 and #ns.seed.flat == ns.seed.n * 3)
ok("money", ns.money(12345):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == "1g 23s 45c" and ns.money(-7):find("^-"))

-- the user's own example: vendor 5s, AH 6s -> 5s70c after 5% cut -> +70c
local f, id1 = ns.seed.flat, nil
id1 = f[1]; local seedPrice = f[2]
items[id1] = { 500, 0, 1 }
AHProfitDB.live["TestRealm|Alliance"] = { p = { [id1] = 600 }, q = { [id1] = 3 }, t = { [id1] = S.time }, full = 0 }
local l = tip(id1)
ok("exactly three lines, in order: vendor, AH, profit", #l == 3 and l[1] == "Vendor price (each) => 5s 0c" and l[2] == "AH price (each)  scan just now, 3 listed => 6s 0c" and l[3] == "AH profit  after 5% cut => +70c", table.concat(l, " / "))
local colors = {}
ns.addLines({ AddDoubleLine = function(_, _, _, r, g, b) colors[#colors + 1] = { r, g, b } end }, id1)
ok("a gain is green", colors[3][2] == 1 and colors[3][1] < 1)
AHProfitDB.cut = 15; l = tip(id1)
ok("15% cut still beats vendor by 10c", l[3] == "AH profit  after 15% cut => +10c" and #l == 3, table.concat(l, " / ")); AHProfitDB.cut = 5
items[id1] = { 580, 0, 1 }; l = tip(id1)
ok("vendor pays more: a minus", l[1] == "Vendor price (each) => 5s 80c" and l[3] == "AH profit  after 5% cut => -10c" and #l == 3, table.concat(l, " / "))
colors = {}; ns.addLines({ AddDoubleLine = function(_, _, _, r, g, b) colors[#colors + 1] = { r, g, b } end }, id1)
ok("a loss is red", colors[3][1] == 1 and colors[3][2] < 1); items[id1] = { 500, 0, 1 }
S.count[id1] = 20; l = tip(id1); ok("no extra lines without Shift", #l == 3, table.concat(l, " / "))
function IsShiftKeyDown() return true end
l = tip(id1); ok("stack line with Shift", #l >= 4 and has(l, "Your 20 on the AH, after cut => 1g 14s 0c"), table.concat(l, " / ")); S.count[id1] = 0
IsShiftKeyDown = nil

-- feed fallback, newer feed beats older scan (one over 2 hours old: a scan under 2 hours wins whatever the feed)
AHProfitDB.live["TestRealm|Alliance"].t[id1] = ns.seed.t - 7300
l = tip(id1); ok("newer feed beats older scan", has(l, "AH price (each)  feed 10m ago"), table.concat(l, " / "))
AHProfitDB.live["TestRealm|Alliance"].t[id1] = ns.seed.t - 10
l = tip(id1); ok("a scan under 2 hours old beats a newer feed", has(l, "AH price (each)  scan 10m ago"), table.concat(l, " / "))
AHProfitDB.live["TestRealm|Alliance"].t[id1] = ns.seed.t - 7300
-- binding / unknown / uncached / no vendor value
items[900001] = { 100, 1, 2 }; ok("bind on pickup hidden", #tip(900001) == 0)
items[900002] = { 100, 4, 1 }; ok("quest item hidden", #tip(900002) == 0)
items[900003] = { 250, 0, 1 }; l = tip(900003); ok("unknown price shows vendor without a profit claim", #l == 2 and l[1] == "Vendor price (each) => 2s 50c" and l[2] == "AH price (each) => unknown", table.concat(l, " / "))
items[900004] = { 0, 0, 1 }; ok("unlisted, no vendor: nothing", #tip(900004) == 0)
local id2 = f[4]; l = tip(id2); ok("uncached item: price only, no profit claim", #l == 1 and has(l, "AH price (each)") and not has(l, "profit"), table.concat(l, " / "))
items[id2] = { 0, 0, 1 }; l = tip(id2); ok("no vendor value: profit is the whole amount after the cut", #l == 3 and l[1] == "Vendor price (each) => none" and has(l, "AH profit  after 5% cut => +"), table.concat(l, " / "))
ok("non-number id ignored", pcall(tipcb, { AddDoubleLine = function() error("x") end }, { id = "a" }))
ok("nil data ignored", pcall(tipcb, {}, nil))
S.faction = "Horde"; ok("other faction never sees Alliance feed", #tip(id2) == 0); S.faction = "Alliance"
AHProfitDB.enabled = false; ok("off", #tip(id1) == 0); AHProfitDB.enabled = true

-- scanning
SlashCmdList.AHPROFIT("scan"); ok("no scan when closed", S.sent == 0 and chat[#chat]:find("open the auction house"))
S.pages = { {}, {} }
for i = 1, 150 do S.pages[1][i] = R(1000 + i, 100 + i, 2) end
for i = 151, 300 do S.pages[2][i - 150] = R(1000 + i, 100 + i, 2) end
S.pages[2][151] = R(1001, 50, 5)   -- duplicate key for an item already seen: keep lowest, add quantity
S.pages[2][152] = R(1002, 0, 1)    -- zero price ignored
local function runTimers() local due = timers; timers = {}; for _, fn in ipairs(due) do fn() end return #due end   -- only what was due; new timers wait
fire("AUCTION_HOUSE_SHOW"); ok("autoscan deferred", S.sent == 0 and #timers == 1); runTimers()
ok("query sent", S.sent == 1)
fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); ok("an automatic scan leaves a gap before the next page", S.more == 0 and #timers == 1, S.more)
runTimers(); ok("asked for more", S.more == 1)
fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", S.pages[2])
local L = AHProfitDB.live["TestRealm|Alliance"]
ok("scan complete", L.full == S.time and chat[#chat]:find("300 items priced"), chat[#chat])
ok("dup keeps lowest and sums", L.p[1001] == 50 and L.q[1001] == 7)
ok("zero price not stored", L.p[1002] == 102)
ok("stale item pruned by full scan", L.p[id1] == nil)
items[id1] = { 500, 0, 1 }; l = tip(id1); ok("full scan overrides older feed", has(l, "AH price (each) => unknown"), table.concat(l, " / "))
-- a narrow manual search must not wipe anything
S.pages = { { R(1005, 1, 1) } }; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ok("narrow search keeps the rest", L.p[1300] == 400 and L.p[1005] == 1)
-- throttle handling
fire("AUCTION_HOUSE_CLOSED"); L.full = 0; S.ready = false; S.sent = 0
fire("AUCTION_HOUSE_SHOW"); runTimers(); ok("waits for throttle", S.sent == 0)
S.ready = true; fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); ok("starts when ready", S.sent == 1)
fire("AUCTION_HOUSE_CLOSED"); S.sent = 0; L.full = S.time; fire("AUCTION_HOUSE_SHOW"); ok("no rescan within 15 min", S.sent == 0 and #timers == 0, #timers)
-- selling: the scan must not send anything while a Sell tab is showing or an item is on the cursor
do
    local sell = { shown = false, IsShown = function(self) return self.shown end }
    AuctionHouseFrame = { ItemSellFrame = sell, CommoditiesSellFrame = { IsShown = function() return false end } }
    local cursor
    function GetCursorInfo() return cursor end
    S.pages = { {}, {}, {} }
    for p = 1, 3 do for i = 1, 100 do S.pages[p][i] = R(2000 + p * 100 + i, 10 + i, 1) end end
    fire("AUCTION_HOUSE_CLOSED"); L.full = 0; S.sent, S.more = 0, 0
    sell.shown = true
    fire("AUCTION_HOUSE_SHOW"); runTimers()
    ok("no scan starts while the Sell tab is showing", S.sent == 0 and #timers == 1, S.sent)
    runTimers(); runTimers(); ok("it keeps waiting, sending nothing", S.sent == 0 and S.more == 0)
    sell.shown = false; runTimers()
    ok("it starts once the Sell tab is left", S.sent == 1)
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); sell.shown = true; runTimers()
    ok("mid-scan, opening the Sell tab stops the requests", S.more == 0 and #timers == 1, S.more)
    for _ = 1, 30 do runTimers() end
    ok("nothing is sent however long the player sells", S.more == 0 and S.sent == 1)
    sell.shown = false; cursor = "item"; runTimers()
    ok("an item on the cursor holds the scan too", S.more == 0)
    cursor = nil; runTimers()
    ok("the scan goes on from where it stood", S.more == 1)
    fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", S.pages[2]); runTimers()
    fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", S.pages[3])
    ok("and finishes with every page", S.more == 2 and L.full == S.time and L.p[2301] == 11 and chat[#chat]:find("300 items priced"), chat[#chat])
    -- a scan asked for by hand runs at full speed, but still yields to selling
    fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW"); S.sent, S.more = 0, 0
    SlashCmdList.AHPROFIT("scan"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    ok("manual scan asks for the next page at once", S.sent == 1 and S.more == 1 and #timers == 0)
    sell.shown = true; fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", S.pages[2])
    ok("manual scan also stands still while selling", S.more == 1 and #timers == 1)
    SlashCmdList.AHPROFIT("scan stop"); sell.shown = false; runTimers()
    ok("scan stop ends it", S.more == 1 and chat[#chat - 0]:find("scan stopped", 1, true), chat[#chat])
    fire("AUCTION_HOUSE_CLOSED"); AuctionHouseFrame, GetCursorInfo = nil, nil
end
SlashCmdList.AHPROFIT("cut 15"); ok("slash cut", AHProfitDB.cut == 15); SlashCmdList.AHPROFIT("cut 99"); ok("bad cut ignored", AHProfitDB.cut == 15)
SlashCmdList.AHPROFIT(""); ok("status prints", chat[#chat]:find("/ahp farm | scan", 1, true))
-- ---- PR-B: daily history of your own scans (AHProfitDB.hist), Auctionator's day rules
do
    local hasHist = type(ns.histOwn) == "function" and type(ns.scanDay) == "function"
    ok("history: saved data version 3 with a history table", AHProfitDB.v == 3 and type(AHProfitDB.hist) == "table", tostring(AHProfitDB.v))
    ok("history: scan day = whole UTC days since 2020-01-01", hasHist and ns.scanDay(1577836800) == 0 and ns.scanDay(1577836800 + 86399) == 0 and ns.scanDay(1577836800 + 86400) == 1 and ns.scanDay(1794385517) == 2506)
    local own = function(id) return hasHist and ns.histOwn(id) or {} end
    local function query(rows) S.pages = { rows }; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
    fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW"); timers = {}
    local day = hasHist and ns.scanDay(S.time) or 0
    query({ R(7001, 300, 4), R(7001, 200, 3), R(7002, 50, 1) })   -- one search: 7001 at two item levels
    fire("AUCTION_HOUSE_CLOSED")
    local h = own(7001)
    ok("history: a search is recorded once it ends, with its lowest price and total listed", #h == 1 and h[1].d == day and h[1].p == 200 and h[1].l == 200 and h[1].a == 7, h[1] and (h[1].p .. " " .. h[1].a))
    local HH = (AHProfitDB.hist or {})["TestRealm|Alliance"]
    local d7001 = HH and HH[7001] and ns.histDecode(HH[7001], day)
    ok("history: saved as one string per item", type(HH and HH[7001]) == "string", type(HH and HH[7001]))
    ok("history: a lone price has no separate low", d7001 and #d7001 == 1 and d7001[1][3] == 0)
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    query({ R(7001, 250, 2) }); query({ R(7001, 260, 9) }); query({ R(7001, 180, 1) }); fire("AUCTION_HOUSE_CLOSED")
    h = own(7001)
    local e = (AHProfitDB.hist or {})["TestRealm|Alliance"]; e = e and e[7001] and ns.histDecode(e[7001], day)
    ok("history: same day keeps the highest low, the lowest low and the most listed", #h == 1 and h[1].p == 260 and h[1].l == 180 and h[1].a == 9 and e and e[1][3] == 180, h[1] and (h[1].p .. "/" .. h[1].l .. "/" .. h[1].a))
    S.time = S.time + 86400
    fire("AUCTION_HOUSE_SHOW"); timers = {}; query({ R(7001, 100, 2) }); fire("AUCTION_HOUSE_CLOSED")
    h = own(7001)
    ok("history: a new day starts a new entry", #h == 2 and h[2].d == day + 1 and h[2].p == 100 and h[1].p == 260)
    -- a full scan records too, before it forgets unlisted items
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { {} }; for i = 1, 700 do S.pages[1][i] = R(7100 + i, 1000 + i, 1) end
    SlashCmdList.AHPROFIT("scan"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    local function recorded() local n = 0; for i = 7101, 7800 do if #own(i) == 1 then n = n + 1 end end return n end
    ok("history: a big scan is written over several frames, 400 items per frame", recorded() == 400 and #timers == 1, recorded())
    local frames = 0
    while #timers > 0 and frames < 10 do runTimers(); frames = frames + 1 end
    ok("history: a full scan records every item", recorded() == 700 and frames == 1 and own(7350)[1].p == 1250 and AHProfitDB.live["TestRealm|Alliance"].full == S.time, recorded() .. " in " .. frames)
    -- logout or /reload in the middle: everything still waiting is written before the game saves
    S.time = S.time + 1
    for i = 1, 700 do S.pages[1][i] = R(7100 + i, 2000 + i, 1) end
    SlashCmdList.AHPROFIT("scan"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    timers = {}                                                  -- the next frame never comes
    fire("PLAYER_LOGOUT")
    ok("history: logout writes everything still waiting", own(7800)[1] and own(7800)[1].p == 2700 and own(7101)[1].p == 2001, tostring(own(7800)[1] and own(7800)[1].p) .. " " .. tostring(own(7101)[1] and own(7101)[1].p) .. " n=" .. #own(7101))
    ok("history: items missing from the full scan keep their history", #own(7001) == 2 and AHProfitDB.live["TestRealm|Alliance"].p[7001] == nil)
    fire("AUCTION_HOUSE_CLOSED")
    -- encoding: round trip, and a corrupt string is dropped and started over on the next write
    do
        local enc, dec = ns.histEncode, ns.histDecode
        local list = { { 2490, 1, 0, 0 }, { 2491, 31, 30, 32 }, { 2495, 1e12, 999999999999, 1e9 }, { 2506, 33, 0, 7 } }
        local back = dec(enc(list), 2506)
        local same = back and #back == #list
        for i = 1, #list do for k = 1, 4 do if not (same and back[i][k] == list[i][k]) then same = false end end end
        ok("history: encoding round trip, including 0, 31/32 digit edges and the 1e12 price cap", same and #enc(list) < 60, enc(list))
        local Hh = AHProfitDB.hist["TestRealm|Alliance"]
        Hh[7001] = "ZZ!"
        ok("history: a corrupt string reads as no history", #own(7001) == 0)
        fire("AUCTION_HOUSE_SHOW"); timers = {}; query({ R(7001, 120, 3) }); fire("AUCTION_HOUSE_CLOSED")
        h = own(7001)
        ok("history: ...and the next write starts it over", #h == 1 and h[1].p == 120 and h[1].a == 3 and h[1].d == day + 1, #h)
        Hh[7001] = enc({ { day, 260, 180, 9 }, { day + 1, 100, 0, 2 } })     -- back to what the checks below expect
    end
    -- 21 days kept: older days drop out when the item is written again
    S.time = S.time + 20 * 86400
    fire("AUCTION_HOUSE_SHOW"); timers = {}; query({ R(7001, 90, 1) }); fire("AUCTION_HOUSE_CLOSED")
    h = own(7001)
    ok("history: days older than 21 are pruned", #h == 2 and h[1].d == day + 1 and h[2].d == day + 21, #h)
    -- item cap
    local cap = ns.HIST_ITEMS
    local H = (AHProfitDB.hist or {})["TestRealm|Alliance"]
    local ids = {}; for id in pairs(H or {}) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do own(id) end                      -- reading gives back the places of expired items
    local n0 = 0; for _ in pairs(H or {}) do n0 = n0 + 1 end
    ns.HIST_ITEMS = n0 + 1
    fire("AUCTION_HOUSE_SHOW"); timers = {}; query({ R(9601, 5, 1), R(9602, 5, 1), R(7001, 80, 1) }); fire("AUCTION_HOUSE_CLOSED")
    local n1 = 0; for _ in pairs(H or {}) do n1 = n1 + 1 end
    ok("history: item cap stops new items, known items still update", cap == 10000 and n1 == n0 + 1 and own(7001)[2] and own(7001)[2].l == 80, n1 - n0)
    ns.HIST_ITEMS = cap
    -- guild-received prices never enter the history (only browse results do)
    AHProfitDB.live["TestRealm|Alliance"].p[7999] = 5
    fire("AUCTION_HOUSE_SHOW"); timers = {}; fire("AUCTION_HOUSE_CLOSED")
    ok("history: prices not from your own browsing are not recorded", #own(7999) == 0)
end
-- ---- review round 2 (PR-B): the write queue loses nothing, survives errors, keeps house and day; expired items
-- give their place back
do
    local T0 = S.time
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    local key = "TestRealm|Alliance"
    local function nHist(k) local n = 0; for _ in pairs((AHProfitDB.hist or {})[k or key] or {}) do n = n + 1 end return n end
    local function fullScan(n, base, price)
        fire("AUCTION_HOUSE_SHOW"); timers = {}
        S.pages = { {} }; for i = 1, n do S.pages[1][i] = R(base + i, price + i, 1) end
        SlashCmdList.AHPROFIT("scan"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end
    local function drain() local f = 0; while #timers > 0 and f < 200 do runTimers(); f = f + 1 end return f end
    for _, n in ipairs({ 401, 1000, 5800, 10000 }) do
        boot({})
        fullScan(n, 100000, 100)
        drain()
        ok("history queue: a full scan of " .. n .. " items records every one", nHist() == n, nHist())
        fire("AUCTION_HOUSE_CLOSED")
    end
    -- an error on one row skips that row only; the queue does not stick and logout still writes
    boot({})
    AHProfitDB.hist[key] = setmetatable({}, { __newindex = function(t, k, v) if k == 200500 then error("boom") end rawset(t, k, v) end })
    local ok1 = pcall(fullScan, 1000, 200000, 100)
    local ok2 = pcall(drain)
    ok("history queue: an error on one row does not stop the rest", ok1 and ok2 and nHist() == 999, nHist())
    fire("AUCTION_HOUSE_CLOSED")
    pcall(fullScan, 50, 300000, 100); pcall(drain); fire("AUCTION_HOUSE_CLOSED")
    ok("history queue: ...and is not left busy (the next scan is written)", nHist() == 1049, nHist())
    pcall(fullScan, 1000, 200000, 500)
    timers = {}                                                  -- logout before the next frame
    local ok3 = pcall(fire, "PLAYER_LOGOUT")
    local Hk = AHProfitDB.hist[key]
    local h1 = ns.histOwn(201000)
    ok("history queue: logout with a failing row still writes the rest, without an error", ok3 and h1[1] and h1[1].p == 1500, ok3 and h1[1] and h1[1].p)
    fire("AUCTION_HOUSE_CLOSED")
    -- rows go to the house they were scanned on, even if the house changes before they are written
    boot({})
    fullScan(1000, 400000, 100)                                  -- 400 written, 600 waiting
    fire("AUCTION_HOUSE_CLOSED")
    S.realm = "OtherRealm"
    drain()
    S.realm = "TestRealm"
    ok("history queue: waiting rows go to the house they were scanned on", nHist() == 1000 and nHist("OtherRealm|Alliance") == 0, nHist() .. " " .. nHist("OtherRealm|Alliance"))
    -- a query seen before midnight counts for that day even if written after it
    boot({})
    local mid = 1577836800 + (ns.scanDay(S.time) + 1) * 86400
    S.time = mid - 5
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(500001, 77, 1) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    S.time = mid + 5
    fire("AUCTION_HOUSE_CLOSED")
    local hm = ns.histOwn(500001)
    ok("history: a query seen before midnight counts for that day", hm[1] and hm[1].d == ns.scanDay(mid - 5), hm[1] and hm[1].d)
    S.time = T0
    -- at the item cap, items whose days have all expired give their place to new ones
    local today = ns.scanDay(S.time)
    local enc = ns.histEncode
    local old = {}
    for i = 1, 10000 do old[600000 + i] = enc({ { today - 30, 5, 0, 1 } }) end
    boot({ v = 2, hist = { [key] = old } })
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(700001, 9, 1), R(700002, 9, 1) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fire("AUCTION_HOUSE_CLOSED"); drain()
    ok("history: at the cap, expired items give their place to new ones", #ns.histOwn(700001) == 1 and #ns.histOwn(700002) == 1 and nHist() <= 10000, nHist())
    -- ...but items with a recent day keep theirs
    local fresh = {}
    for i = 1, 10000 do fresh[800000 + i] = enc({ { today - 1, 5, 0, 1 } }) end
    boot({ v = 2, hist = { [key] = fresh } })
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(900001, 9, 1) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fire("AUCTION_HOUSE_CLOSED"); drain()
    ok("history: at the cap, items with recent days keep their place", #ns.histOwn(900001) == 0 and nHist() == 10000, nHist())
    -- the logout flush also gives back places of expired items, a bounded number at a time
    boot({ v = 2, hist = { [key] = (function() local t = {}; for i = 1, 3000 do t[600000 + i] = enc({ { today - 30, 5, 0, 1 } }) end; return t end)() } })
    fire("PLAYER_LOGOUT")
    ok("history: logout frees expired items, at most 1,000 looked at", nHist() == 2000, nHist())
end

-- ---- review round 3 (PR-B): at the cap rows wait for the sweep; a future-dated string is kept; rows checked
do
    local T0 = S.time
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    local key = "TestRealm|Alliance"
    local function nHist() local n = 0; for _ in pairs((AHProfitDB.hist or {})[key] or {}) do n = n + 1 end return n end
    local function fullScan(n, base, price)
        fire("AUCTION_HOUSE_SHOW"); timers = {}
        S.pages = { {} }; for i = 1, n do S.pages[1][i] = R(base + i, price + i, 1) end
        SlashCmdList.AHPROFIT("scan"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end
    local function drain() local f = 0; while #timers > 0 and f < 2000 do runTimers(); f = f + 1 end return f end
    -- the reviewer's case: 10,000 scanned, 21 days pass, 5,000 rescanned, 1,000 new
    boot({})
    fullScan(10000, 100000, 100); drain(); fire("AUCTION_HOUSE_CLOSED")
    S.time = S.time + 21 * 86400
    fullScan(5000, 100000, 200); drain(); fire("AUCTION_HOUSE_CLOSED")
    fullScan(1000, 200000, 300); local frames = drain(); fire("AUCTION_HOUSE_CLOSED")
    local H = AHProfitDB.hist[key]
    local got, live = 0, 0
    for id = 200001, 201000 do if H[id] then got = got + 1 end end
    for id = 100001, 105000 do if H[id] then live = live + 1 end end
    ok("history cap: after 21 days, 1,000 new items all find a place freed by expired ones", got == 1000 and live == 5000 and nHist() <= 10000 and frames < 2000, got .. " " .. live .. " " .. nHist())
    -- a house that is really full (every item recent): the new row is dropped and the queue ends
    boot({})
    fullScan(10000, 100000, 100); drain(); fire("AUCTION_HOUSE_CLOSED")
    fullScan(1, 300000, 100); frames = drain(); fire("AUCTION_HOUSE_CLOSED")
    ok("history cap: a house full of recent items drops the new row and stops", #ns.histOwn(300001) == 0 and nHist() == 10000 and #timers == 0 and frames < 200, frames)
    -- one expired item among 9,999 recent ones: a single new item gets its place in the same scan
    do
        local today0 = ns.scanDay(S.time)
        local t = {}
        for i = 1, 10000 do t[100000 + i] = ns.histEncode({ { i == 10000 and today0 - 30 or today0, 5, 0, 1 } }) end
        boot({ v = 2, hist = { [key] = t } })
        fullScan(1, 600000, 100); frames = drain(); fire("AUCTION_HOUSE_CLOSED")
        ok("history cap: the one expired item among 9,999 gives its place in the same scan", #ns.histOwn(600001) == 1 and AHProfitDB.hist[key][110000] == nil and nHist() == 10000, frames)
    end
    S.time = T0
    -- a string dated after today (the server clock went back) is unreadable for now, never deleted
    boot({})
    local today = ns.scanDay(S.time)
    local Hf = ns.histHouse()
    Hf[42] = ns.histEncode({ { today - 2, 5, 0, 1 }, { today + 1, 6, 0, 1 } })
    local saved = Hf[42]
    local r1 = ns.histOwn(42)
    fire("PLAYER_LOGOUT")                                        -- the logout sweep looks at it too
    ok("history: a string dated after today reads as nothing but stays on disk", #r1 == 0 and Hf[42] == saved)
    S.time = S.time + 86400
    local r2 = ns.histOwn(42)
    ok("history: ...and reads again once the clock is past it", #r2 == 2, #r2)
    S.time = T0
    -- a queued row with a bad field takes no place
    boot({})
    local cap = ns.HIST_ITEMS
    ns.HIST_ITEMS = 1000
    local function up(f, name) for i = 1, 200 do local k, v = debug.getupvalue(f, i); if k == nil then break end; if k == name then return v end end end
    local stepF = up(ns.histFinish, "histStep") or up(up(ns.histFinish, "flushHist") or function() end, "histStep")
    fullScan(1000, 400000, 100)                                  -- 400 written, 600 waiting
    local q, qh = up(stepF, "queue"), up(stepF, "qh") or up(stepF, "qi")
    if q and qh and q[qh + 10] then q[qh + 10][2] = nil end      -- one waiting row loses its price
    drain(); fire("AUCTION_HOUSE_CLOSED")
    fullScan(1, 500000, 100); drain(); fire("AUCTION_HOUSE_CLOSED")
    ok("history: a row with a bad field takes no place in the cap", nHist() == 1000 and #ns.histOwn(500001) == 1, nHist())
    ns.HIST_ITEMS = cap
end

-- ---- a row older than the item's newest day is placed in day order; a string it cannot place is kept
do
    local T0 = S.time
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    boot({})
    local d = ns.scanDay(S.time)
    local mid = 1577836800 + (d + 1) * 86400
    -- a query seen before midnight is written after a newer day was already stored for the item
    S.time = mid - 5
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(610001, 70, 3) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")                 -- seen on day d, written at close
    S.time = mid + 5
    local H = ns.histHouse()
    H[610001] = ns.histEncode({ { d - 1, 50, 0, 1 }, { d + 1, 90, 0, 2 } })
    fire("AUCTION_HOUSE_CLOSED")
    local h = ns.histOwn(610001)
    ok("history: an older row is placed in day order, the newer day kept", #h == 3 and h[1].d == d - 1 and h[2].d == d and h[2].p == 70 and h[3].d == d + 1 and h[3].p == 90, #h .. " " .. tostring(h[2] and h[2].d))
    -- the same day again merges into that day
    S.time = mid - 1
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(610001, 60, 9) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    S.time = mid + 6
    fire("AUCTION_HOUSE_CLOSED")
    h = ns.histOwn(610001)
    ok("history: ...and a second row for that day merges into it", #h == 3 and h[2].d == d and h[2].p == 70 and h[2].l == 60 and h[2].a == 9, #h)
    -- the server clock stepped back a day: the stored string has a day after today; it is kept unchanged
    S.time = T0
    local today = ns.scanDay(S.time)
    H[610002] = ns.histEncode({ { today - 3, 40, 0, 1 }, { today + 1, 45, 0, 1 } })
    local saved = H[610002]
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(610002, 41, 1) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fire("AUCTION_HOUSE_CLOSED")
    ok("history: a string with a day after today is never reset by a write", H[610002] == saved)
    S.time = T0 + 86400
    h = ns.histOwn(610002)
    ok("history: ...and reads with all its days once the clock is past it", #h == 2 and h[2].p == 45, #h)
    -- a row whose day is already older than the 21 kept takes no place
    S.time = T0
    fire("AUCTION_HOUSE_SHOW"); timers = {}
    S.pages = { { R(610003, 30, 1) } }
    fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    S.time = T0 + 22 * 86400
    fire("AUCTION_HOUSE_CLOSED")
    ok("history: a row already older than 21 days takes no place", H[610003] == nil)
    S.time = T0
end

-- ---- Auctionator as an optional price source (mocked Auctionator.API.v1)
do
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    local realTime = time
    issecretvalue = function(v) return S.secret ~= nil and S.secret[v] == true end
    time = function(t) if type(t) == "table" then return 1577836800 - 4 * 3600 end return S.time end   -- local midnight = 20:00 UTC
    local A = { age = {}, price = {}, calls = 0, ids = {} }
    local function api()
        Auctionator = { API = { v1 = {
            GetAuctionAgeByItemID = function(caller, id) A.calls = A.calls + 1; A.ids[#A.ids + 1] = caller; if A.boom then error("broken") end return A.age[id] end,
            GetAuctionPriceByItemID = function(caller, id) A.ids[#A.ids + 1] = caller; return A.price[id] end } } }
    end
    local fid, fp = ns.seed.flat[1], ns.seed.flat[2]
    Auctionator = nil
    boot({})
    local p, q, t, src = ns.lookup(fid)
    ok("auctionator: without it, the feed as before", p == fp and src == "feed")
    api(); A.age[fid], A.price[fid] = 0, fp + 7
    boot({})
    p, q, t, src = ns.lookup(fid)
    local dayStart = S.time - (S.time - (1577836800 - 4 * 3600)) % 86400
    ok("auctionator: a price seen today fills in when there is no scan of yours or the guild's", p == fp + 7 and q == nil and src == "auctionator"
        and t == dayStart and t <= S.time and S.time - t < 86400, tostring(src) .. " " .. tostring(t) .. " " .. dayStart)
    ok("auctionator: called with the addon's name", A.ids[1] == "AHProfit" and A.ids[2] == "AHProfit")
    local lines = tip(fid)
    ok("auctionator: the tooltip says where the price is from, without a listed count", has(lines, "Auctionator, today") and not has(lines, "listed"), table.concat(lines, " | "))
    A.calls = 0; ns.lookup(fid); ns.lookup(fid)
    ok("auctionator: answers are kept for a minute", A.calls == 0)
    S.time = S.time + 61; ns.lookup(fid)
    ok("auctionator: ...and asked again after it", A.calls == 1)
    A.age[fid] = 1; S.time = S.time + 61
    p, _, _, src = ns.lookup(fid)
    ok("auctionator: a price seen yesterday is not used", src == "feed" and p == fp)
    A.age[fid] = 0; S.time = S.time + 61
    local L, H = ns.live(), ns.shared()
    L.p[fid], L.q[fid], L.t[fid] = 300, 4, S.time - 3600
    A.calls = 0
    p, q, _, src = ns.lookup(fid)
    ok("auctionator: your scan up to 2 hours old wins, Auctionator not asked", p == 300 and src == "scan" and A.calls == 0)
    L.t[fid] = S.time - 20 * 3600
    p, _, _, src = ns.lookup(fid)
    ok("auctionator: your scan up to 24 hours old still wins", p == 300 and src == "scan" and A.calls == 0, src)
    L.t[fid] = S.time - 25 * 3600
    p, _, _, src = ns.lookup(fid)
    ok("auctionator: your scan over 24 hours old gives way to today's Auctionator price", p == fp + 7 and src == "auctionator", src)
    H.p[fid], H.q[fid], H.t[fid], H.from[S.time - 5 * 3600] = 280, 2, S.time - 5 * 3600, "Ahmed"
    p, _, _, src = ns.lookup(fid)
    ok("auctionator: a guild price under 24 hours old wins", p == 280 and src == "guild", src)
    H.p[fid], H.q[fid], H.t[fid] = nil, nil, nil
    L.p[fid], L.q[fid], L.t[fid] = nil, nil, nil
    -- broken or odd answers are ignored
    local function fresh() S.time = S.time + 61 end
    for _, case in ipairs({ { "an error", function() A.boom = true end }, { "a zero price", function() A.price[fid] = 0 end },
        { "a fractional price", function() A.price[fid] = 1.5 end }, { "a text price", function() A.price[fid] = "100" end },
        { "a text age", function() A.age[fid] = "0" end }, { "a secret price", function() A.price[fid] = 4242; S.secret = { [4242] = true } end },
        { "no price", function() A.price[fid] = nil end } }) do
        A.boom, A.age[fid], A.price[fid], S.secret = false, 0, fp + 7, nil
        case[2](); fresh()
        p, _, _, src = ns.lookup(fid)
        ok("auctionator: " .. case[1] .. " is ignored", src == "feed" and p == fp, tostring(src))
    end
    A.boom, A.age[fid], A.price[fid], S.secret = false, 0, fp + 7, nil
    -- the setting
    fresh(); SlashCmdList.AHPROFIT("auctionator off")
    p, _, _, src = ns.lookup(fid)
    ok("auctionator: /ahp auctionator off stops it and is saved", src == "feed" and AHProfitDB.useAuctionator == false)
    boot(AHProfitDB); fresh()
    ok("auctionator: ...and stays off after a reload", select(4, ns.lookup(fid)) == "feed")
    SlashCmdList.AHPROFIT("auctionator on"); fresh()
    ok("auctionator: /ahp auctionator on brings it back", select(4, ns.lookup(fid)) == "auctionator" and AHProfitDB.useAuctionator == true)
    -- a complete scan of yours or the guild's newer than Auctionator's day start, without the item: not listed
    do
        local L2, H2 = ns.live(), ns.shared()
        local ds = S.time - (S.time - (1577836800 - 4 * 3600)) % 86400
        S.time = ds + 7200; fresh()
        local sf, hf = L2.full, H2.full
        L2.full = ds + 60
        p, _, _, src = ns.lookup(fid)
        ok("auctionator: your complete scan after its day start without the item means not listed", src ~= "auctionator", tostring(src))
        L2.full, H2.full = 0, ds + 60; fresh()
        p, _, _, src = ns.lookup(fid)
        ok("auctionator: ...and the same for a guild member's complete scan", src ~= "auctionator", tostring(src))
        L2.full, H2.full = ds - 60, ds - 60; fresh()
        p, _, _, src = ns.lookup(fid)
        ok("auctionator: a complete scan from before its day start still lets it fill in", src == "auctionator", tostring(src))
        L2.full, H2.full = sf, hf
        -- around midnight: a price cached just before is not shown as today's after it
        fresh(); S.time = ds + 86400 - 5                         -- fresh() moves the clock: set it after
        A.age[fid] = 0
        p, _, _, src = ns.lookup(fid)
        local before = src
        S.time = S.time + 10; A.age[fid] = 1                     -- Auctionator now says it was seen yesterday
        p, _, _, src = ns.lookup(fid)
        ok("auctionator: after midnight a cached answer from yesterday is asked again (age 1: not used)", before == "auctionator" and src ~= "auctionator", tostring(before) .. " " .. tostring(src))
        A.age[fid] = 0; fresh()
    end
    -- the server clock 3 hours ahead of the computer's: the day start is Auctionator's (computer clock), never later
    -- than the sighting
    do
        local anchor = 1577836800 - 4 * 3600
        local base = anchor + 2500 * 86400
        local pc = base + 23 * 3600 + 1800
        local st = S.time
        fresh(); S.time = pc + 3 * 3600
        time = function(x) if type(x) == "table" then return anchor end return pc end
        p, _, t, src = ns.lookup(fid)
        ok("auctionator: its day start comes from the computer's clock, as Auctionator counts days", src == "auctionator" and t == base, tostring(src) .. " " .. tostring(t and t - base))
        time = function(x) if type(x) == "table" then return 1577836800 - 4 * 3600 end return S.time end
        S.time = st; fresh()
    end
    -- a partial API (an older or newer Auctionator) is left alone
    Auctionator = { API = { v1 = { GetAuctionAgeByItemID = function() return 0 end } } }; fresh()
    ok("auctionator: without both API functions nothing is asked", select(4, ns.lookup(fid)) == "feed")
    Auctionator = nil
    time, issecretvalue = realTime, nil
end

-- ---- TradeSkillMaster as the main price source (mocked TSM_API)
do
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    issecretvalue = function(v) return S.secret ~= nil and S.secret[v] == true end
    local T = { v = {}, calls = 0, asked = {} }
    local function api()
        TSM_API = { GetCustomPriceValue = function(src, s) T.calls = T.calls + 1; T.asked[#T.asked + 1] = src .. " " .. s
            if T.boom then error("broken") end return T.v[src .. " " .. s] end }
    end
    local function fresh() S.time = S.time + 61 end
    local fid, fp = ns.seed.flat[1], ns.seed.flat[2]
    TSM_API = nil
    boot({})
    ok("tsm: without it, the feed as before", select(4, ns.lookup(fid)) == "feed")
    api(); T.v["DBMinBuyout i:" .. fid], T.v["DBMarket i:" .. fid] = fp + 11, fp + 50
    boot({}); fresh()
    local p, q, t, src, from = ns.lookup(fid)
    ok("tsm: its minimum buyout comes before the feed", p == fp + 11 and q == nil and src == "tsm" and from == "TSM min buyout" and t == S.time,
        tostring(src) .. " " .. tostring(p))
    ok("tsm: asked with TSM's item string", T.asked[1] == "DBMinBuyout i:" .. fid, T.asked[1])
    local lines = tip(fid)
    ok("tsm: the tooltip says the price is TSM's, without a listed count", has(lines, "TSM min buyout") and not has(lines, "listed"), table.concat(lines, " | "))
    T.calls = 0; ns.lookup(fid); ns.lookup(fid)
    ok("tsm: answers are kept for a minute", T.calls == 0)
    fresh(); ns.lookup(fid)
    ok("tsm: ...and asked again after it", T.calls == 1)
    -- your own scan: only one from the last 30 minutes beats TSM
    local L, H = ns.live(), ns.shared()
    L.p[fid], L.q[fid], L.t[fid] = 300, 4, S.time - 600
    p, q, _, src = ns.lookup(fid)
    ok("tsm: your scan from 10 minutes ago beats it", p == 300 and q == 4 and src == "scan")
    L.t[fid] = S.time - 3600
    p, _, _, src = ns.lookup(fid)
    ok("tsm: your scan from an hour ago gives way to TSM", p == fp + 11 and src == "tsm", tostring(src))
    H.p[fid], H.q[fid], H.t[fid], H.from[S.time - 120] = 280, 2, S.time - 120, "Ahmed"
    p, _, _, src = ns.lookup(fid)
    ok("tsm: it beats a guild member's price", p == fp + 11 and src == "tsm", tostring(src))
    H.p[fid], H.q[fid], H.t[fid] = nil, nil, nil
    L.p[fid], L.q[fid], L.t[fid] = nil, nil, nil
    -- nothing listed in TSM's last data: its market value fills in
    T.v["DBMinBuyout i:" .. fid] = nil; fresh()
    p, _, _, src, from = ns.lookup(fid)
    ok("tsm: no minimum buyout, its market value fills in", p == fp + 50 and src == "tsm" and from == "TSM market", tostring(from))
    T.v["DBMarket i:" .. fid] = nil; fresh()
    ok("tsm: no TSM value at all, the feed as before", select(4, ns.lookup(fid)) == "feed")
    T.v["DBMinBuyout i:" .. fid], T.v["DBMarket i:" .. fid] = fp + 11, fp + 50
    -- /ahp tsm market: market value first
    SlashCmdList.AHPROFIT("tsm market"); fresh()
    p, _, _, src, from = ns.lookup(fid)
    ok("tsm: /ahp tsm market asks its market value first", p == fp + 50 and from == "TSM market" and AHProfitDB.tsmSource == "market")
    SlashCmdList.AHPROFIT("tsm min"); fresh()
    ok("tsm: /ahp tsm min goes back to the minimum buyout", (ns.lookup(fid)) == fp + 11)
    -- broken or odd answers are ignored
    for _, case in ipairs({ { "an error", function() T.boom = true end }, { "a zero price", function() T.v["DBMinBuyout i:" .. fid] = 0 end },
        { "a text price", function() T.v["DBMinBuyout i:" .. fid] = "100" end }, { "a secret price", function() T.v["DBMinBuyout i:" .. fid] = 4242; S.secret = { [4242] = true } end } }) do
        T.boom, S.secret = false, nil
        T.v["DBMinBuyout i:" .. fid], T.v["DBMarket i:" .. fid] = fp + 11, nil
        case[2](); fresh()
        p, _, _, src = ns.lookup(fid)
        ok("tsm: " .. case[1] .. " is ignored", src == "feed" and p == fp, tostring(src) .. " " .. tostring(p))
    end
    T.boom, S.secret = false, nil
    T.v["DBMinBuyout i:" .. fid], T.v["DBMarket i:" .. fid] = fp + 11, fp + 50
    -- the setting
    SlashCmdList.AHPROFIT("tsm off"); fresh()
    ok("tsm: /ahp tsm off stops it and is saved", select(4, ns.lookup(fid)) == "feed" and AHProfitDB.useTSM == false)
    boot(AHProfitDB); fresh()
    ok("tsm: ...and stays off after a reload", select(4, ns.lookup(fid)) == "feed")
    SlashCmdList.AHPROFIT("tsm on"); fresh()
    ok("tsm: /ahp tsm on brings it back", select(4, ns.lookup(fid)) == "tsm" and AHProfitDB.useTSM == true)
    -- a partial API is left alone
    TSM_API = { ToItemString = function() return "i:1" end }; fresh()
    ok("tsm: without GetCustomPriceValue nothing is asked", select(4, ns.lookup(fid)) == "feed")
    TSM_API = nil
    issecretvalue = nil
end

-- ---- AH Profit's own market value (History.lua's 4th part), the house price without TSM
do
    local function boot(saved) AHProfitDB = saved; ns = {}; load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); AHProfitDB.autoscan = false; timers = {}; return AHProfitDB end
    local fid, fp, fq, ft = ns.seed.flat[1], ns.seed.flat[2], ns.seed.flat[3], ns.seed.t
    local function hist(t, fac, flat) return { t, { 1, 1 }, {}, { t, fac, flat } } end
    TSM_API = nil
    S.time = ft + 600
    boot({})
    ok("market: without one, the feed as before", select(4, ns.lookup(fid)) == "feed")
    ns.hist = hist(ft, 1, { fid, fp, fp + 70, 999999, 0, 1234 })
    local p, q, t, src = ns.lookup(fid)
    ok("market: without TSM it comes first by default", p == fp + 70 and src == "market" and t == ft, tostring(src) .. " " .. tostring(p))
    ok("market: the same snapshot as the feed lends its listed count", q == fq, tostring(q))
    ok("market: labelled as a market value", ns.srcLabel(src, t):find("^market value, ") ~= nil, ns.srcLabel(src, t))
    p, q, t, src = ns.lookup(999999)
    ok("market: an item not listed now still has one", p == 1234 and src == "market" and q == nil, tostring(src))
    ns.hist = hist(ft + 3600, 1, { fid, fp, fp + 70 })
    ok("market: a different snapshot gives no listed count", select(2, ns.lookup(fid)) == nil and select(4, ns.lookup(fid)) == "market")
    ok("market: deals and undercut checks still get the lowest listing", select(4, ns.lookup(fid, "min")) == "feed" and (ns.lookup(fid, "min")) == fp)
    ok("market: ...and nothing when only a market value is known", ns.lookup(999999, "min") == nil)
    -- your own scan: only one from the last 30 minutes beats it
    local L = AHProfitDB.live and select(2, next(AHProfitDB.live)) or ns.live()
    L.p[fid], L.q[fid], L.t[fid] = 300, 4, S.time - 600
    p, q, _, src = ns.lookup(fid)
    ok("market: your scan from 10 minutes ago beats it", p == 300 and src == "scan")
    L.t[fid] = S.time - 3600
    ok("market: your scan from an hour ago gives way to it", select(4, ns.lookup(fid)) == "market")
    L.p[fid], L.q[fid], L.t[fid] = nil, nil, nil
    -- the setting, without TSM
    ns.hist = hist(ft, 1, { fid, fp, fp + 70, 999999, 0, 1234 })
    chat = {}
    SlashCmdList.AHPROFIT("tsm min")
    ok("market: /ahp tsm min without TSM: the lowest listing first", select(4, ns.lookup(fid)) == "feed" and AHProfitDB.tsmSource == "min", tostring(select(4, ns.lookup(fid))))
    ok("market: ...says so", chat[#chat]:find("not loaded", 1, true) and chat[#chat]:find("lowest listing", 1, true), chat[#chat])
    ok("market: ...and fills in when nothing else knows the item", (ns.lookup(999999)) == 1234 and select(4, ns.lookup(999999)) == "market")
    SlashCmdList.AHPROFIT("tsm market")
    ok("market: /ahp tsm market brings it back", select(4, ns.lookup(fid)) == "market", chat[#chat])
    SlashCmdList.AHPROFIT("tsm off")
    ok("market: /ahp tsm off turns it off", select(4, ns.lookup(fid)) == "feed" and ns.lookup(999999) == nil)
    boot(AHProfitDB); ns.hist = hist(ft, 1, { fid, fp, fp + 70 })
    ok("market: ...and stays off after a reload", select(4, ns.lookup(fid)) == "feed")
    SlashCmdList.AHPROFIT("tsm on")
    ok("market: /ahp tsm on brings it back", select(4, ns.lookup(fid)) == "market")
    chat = {}; SlashCmdList.AHPROFIT("")
    local said = table.concat(chat, " | ")
    ok("market: the status says what comes first", said:find("House price: AH Profit's 14-day market value", 1, true) ~= nil, said)
    -- the other faction's numbers, or a broken part, are never used
    ns.hist = hist(ft, 2, { fid, fp, fp + 70 })
    ok("market: the other faction's is ignored", select(4, ns.lookup(fid)) == "feed")
    for _, bad in ipairs({ { ft, 1, "x" }, { "x", 1, { fid, fp, fp + 70 } }, "x", { ft, 1, { fid, fp, 0 } }, { ft, 1, { fid, fp } } }) do
        ns.hist = { ft, { 1, 1 }, {}, bad }
        local okc, r = pcall(function() return select(4, ns.lookup(fid)) end)
        ok("market: a broken part is ignored", okc and r == "feed", tostring(r))
    end
    -- with TSM loaded: TSM first, the minimum buyout by default; ours only fills in where TSM has nothing
    ns.hist = hist(ft, 1, { fid, fp, fp + 70, 999999, 0, 1234 })
    local tv = { ["DBMinBuyout i:" .. fid] = fp + 11, ["DBMarket i:" .. fid] = fp + 50 }
    TSM_API = { GetCustomPriceValue = function(src, s) return tv[src .. " " .. s] end }
    boot({}); ns.hist = hist(ft, 1, { fid, fp, fp + 70, 999999, 0, 1234 })
    p, _, _, src = ns.lookup(fid)
    ok("market: with TSM, its minimum buyout by default", p == fp + 11 and src == "tsm", tostring(src))
    ok("market: ...ours fills in where TSM has nothing", (ns.lookup(999999)) == 1234)
    SlashCmdList.AHPROFIT("tsm market"); S.time = S.time + 61
    ok("market: TSM market chosen gives TSM's market value", (ns.lookup(fid)) == fp + 50)
    p, _, _, src = ns.lookup(fid, "min")
    ok("market: ...while deals still get TSM's minimum buyout", p == fp + 11 and src == "tsm", tostring(p))
    tv["DBMinBuyout i:" .. fid] = nil; S.time = S.time + 61
    p, _, _, src = ns.lookup(fid, "min")
    ok("market: ...or the feed's lowest when TSM has no minimum buyout", p == fp and src == "feed", tostring(src))
    TSM_API = nil
end

-- ---- saved history checked at load
do
    local function boot(saved)
        AHProfitDB = saved
        local n3 = {}
        ns = n3
        load("Data.lua"); load("Core.lua"); fire("ADDON_LOADED", "AHProfit")
        return AHProfitDB, n3
    end
    local today = math.floor((S.time - 1577836800) / 86400)
    local db1 = boot({ v = 1, shared = { ["TestRealm|Alliance"] = { p = { [5] = 9 }, q = { [5] = 1 }, t = { [5] = S.time }, full = 0, from = {} } } })
    ok("load: a version 1 save gets a history table and keeps its guild prices", db1.v == 3 and type(db1.hist) == "table" and db1.shared and db1.shared["TestRealm|Alliance"].p[5] == 9)
    -- a separate encoder, so these strings do not come from the code under test
    local A = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
    local function digits(v) local o = {}; while v >= 32 do local d = v % 32; o[#o + 1] = A:sub(d + 33, d + 33); v = (v - d) / 32 end o[#o + 1] = A:sub(v + 1, v + 1); return table.concat(o) end
    local function enc(list) local o, prev = {}, 0; for _, e in ipairs(list) do o[#o + 1] = digits(e[1] - prev) .. digits(e[2]) .. digits(e[3]) .. digits(e[4]); prev = e[1] end return table.concat(o) end
    local db2 = boot({ v = 2, hist = { ["TestRealm|Alliance"] = {
        [10] = enc({ { today - 30, 5, 0, 1 }, { today - 1, 90, 80, 4 }, { today, 100, 0, 2 } }),
        [11] = enc({ { today - 40, 1, 0, 1 } }), [12] = "bad", [14] = enc({ { today + 3, 7, 0, 1 } }), [15] = enc({ { today, 50, 60, 1 } }),
        [16] = string.rep("1", 2000), [17] = { h = {} }, ["13"] = enc({ { today, 1, 0, 1 } }) }, [7] = {} } })
    local e = (db2.hist or {})["TestRealm|Alliance"]
    local h10 = ns.histOwn(10)
    ok("load: a stored string decodes, days older than 21 are dropped", #h10 == 2 and h10[1].d == today - 1 and h10[1].p == 90 and h10[1].l == 80 and h10[1].a == 4 and h10[2].p == 100 and h10[2].l == 100, #h10)
    ok("load: wrong types, string keys and over-long strings are dropped at load", e and e[16] == nil and e[17] == nil and e["13"] == nil and (db2.hist or {})[7] == nil)
    ok("load: strings are not decoded at load (checked when read)", e and e[12] == "bad" and e[14] ~= nil)
    ok("load: corrupt, future-day and low-above-high strings read as no history", #ns.histOwn(12) == 0 and #ns.histOwn(14) == 0 and #ns.histOwn(15) == 0 and #ns.histOwn(11) == 0)
    local many = { v = 2, hist = {} }
    for i = 1, 10 do many.hist["R" .. i .. "|Alliance"] = { [1] = enc({ { today - 10 + i, 5, 0, 1 } }) } end
    local db3 = boot(many)
    local nh = 0; for _ in pairs(db3.hist or {}) do nh = nh + 1 end
    ok("load: at most 8 houses, the most recently scanned kept", nh == 8 and db3.hist["R10|Alliance"] and db3.hist["R1|Alliance"] == nil, nh)
    local db4 = boot({ v = 4, hist = { x = 1 }, ledger = { y = 2 } })
    ok("load: a save from a newer version is left alone", db4.v == 4 and db4.hist and db4.hist.x == 1 and db4.ledger.y == 2 and db4.sessions == nil)
end
-- ---- owned tooltip contract: synthetic prices and public-API mocks only
-- No Auctionator source is loaded. Hovered stack size and total owned are deliberately different.
do
    local oldTime, oldClock, oldShift, oldContainer = S.time, time, IsShiftKeyDown, C_Container
    local oldGameTip, oldRefTip, oldHook = GameTooltip, ItemRefTooltip, hooksecurefunc
    local id, label = 910001, "AH price (each)"
    local rows, stack, shift = {}, 1, false
    local writes, clears, sets, hooks, configSets, apiCalls = 0, 0, 0, 0, 0, 0
    local methods = {
        AddDoubleLine = function(_, ...) rows[#rows + 1] = { ... } end,
        ClearLines = function() clears = clears + 1 end,
        SetText = function() sets = sets + 1 end,
        HookScript = function() hooks = hooks + 1 end,
        SetScript = function() hooks = hooks + 1 end,
        GetItem = function() return "n", "item:" .. id end,
    }
    -- Money-frame access (the game's own Sell Price line) is counted, never expected.
    local moneyKeys = { SetMoney = true, AddMoney = true, ClearMoney = true, shownMoneyFrames = true,
        hasMoney = true, numMoneyFrames = true, MoneyFrame = true }
    local moneyTouch = 0
    local tt = setmetatable({}, {
        __index = function(_, k) if moneyKeys[k] then moneyTouch = moneyTouch + 1 end return methods[k] end,
        __newindex = function() writes = writes + 1 end })
    local oldClearMoney, oldSetTooltipMoney, oldAddMoney = GameTooltip_ClearMoney, SetTooltipMoney, GameTooltip_OnTooltipAddMoney
    GameTooltip_ClearMoney = function() moneyTouch = moneyTouch + 1 end
    SetTooltipMoney = function() moneyTouch = moneyTouch + 1 end
    GameTooltip_OnTooltipAddMoney = function() moneyTouch = moneyTouch + 1 end
    GameTooltip, ItemRefTooltip = tt, tt
    local postCall = TooltipDataProcessor.AddTooltipPostCall
    -- Core registers exactly one tooltip callback and one browse post-hook per load; anything more is counted.
    local boots, registrations, browseHooks = 0, 0, 0
    TooltipDataProcessor.AddTooltipPostCall = function(t, fn) registrations = registrations + 1; return postCall(t, fn) end
    hooksecurefunc = function(owner, method)
        if owner == C_AuctionHouse and method == "SendBrowseQuery" then browseHooks = browseHooks + 1
        else hooks = hooks + 1 end
    end
    -- Auctionator's saved settings: any write or replacement is counted, never expected.
    local foreignWrites = 0
    local oldAccount, oldCharacter = AUCTIONATOR_CONFIG, AUCTIONATOR_CHARACTER_CONFIG
    -- Proxies keep their data in a backing table, so even rewriting an existing key reaches __newindex.
    local function guarded(t)
        return setmetatable({}, { __index = t, __newindex = function() foreignWrites = foreignWrites + 1 end })
    end
    local account = guarded({ auction_tooltips = false })
    local character = guarded({})
    AUCTIONATOR_CONFIG, AUCTIONATOR_CHARACTER_CONFIG = account, character
    IsShiftKeyDown = function() return shift end
    C_Container = { GetContainerItemInfo = function() return { itemID = id, stackCount = stack } end }
    S.time = 1800000000
    time = function(t) if type(t) == "table" then return 1577836800 end return S.time end
    local foreignTip = function() end
    local foreignSet = function() configSets = configSets + 1 end
    local preference = { auction_tooltips = false }
    local provider = guarded({
        API = { v1 = {
            GetAuctionAgeByItemID = function(caller, item)
                assert(caller == "AHProfit" and item == id); apiCalls = apiCalls + 1; return 0
            end,
            GetAuctionPriceByItemID = function(caller, item)
                assert(caller == "AHProfit" and item == id); apiCalls = apiCalls + 1; return 353
            end,
        } },
        Config = { Options = { AUCTION_TOOLTIPS = "auction_tooltips" },
            Get = function(option) return preference[option] end, Set = foreignSet },
        Tooltip = { AddAuctionTip = foreignTip },
    })
    rawget(getmetatable(provider), "__index").Config = guarded(provider.Config)
    rawget(getmetatable(provider), "__index").Tooltip = guarded(provider.Tooltip)
    local function boot(auc, feed)
        boots = boots + 1
        Auctionator, AHProfitDB, ns = auc, {}, {}
        if feed then ns.seed = { t = S.time - 3600, faction = "Alliance", flat = { id, 410, 70 } } end
        load("Core.lua"); fire("ADDON_LOADED", "AHProfit"); timers = {}
        AHProfitDB.autoscan = false
        items[id], S.count[id] = { 60, 0, 1 }, 240
        stack, shift = 1, false
        return ns.live(), ns.shared()
    end
    local function hover(n, held, foreign)
        stack, shift, rows = n or 1, held or false, {}
        if foreign then tt:AddDoubleLine("Other addon", "untouched", .1, .2, .3, .4, .5, .6) end
        tipcb(tt, { id = id, stackCount = stack })
        local text = {}
        for i, r in ipairs(rows) do text[i] = (r[1] .. " => " .. r[2]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
        return text
    end
    local function check(name, cond, text) ok("tooltip contract: " .. name, cond, text and table.concat(text, " | ")) end
    local function colorsAt(i, want)
        local r = rows[i]
        for c = 1, 6 do if not r or r[c + 2] ~= want[c] then return false end end
        return true
    end
    local L, H = boot(provider, true)
    local gt = S.time - 3540
    H.p[id], H.q[id], H.t[id], H.from[gt] = 338, 40, gt, "Example Scout"
    local text = hover()
    check("guild 338 beats fallback 353; vendor 60 gives profit 261", #text == 3
        and text[1] == "Vendor price (each) => 60c"
        and text[2] == label .. "  guild (Example Scout, 59m ago), 40 listed => 3s 38c"
        and text[3] == "AH profit  after 5% cut => +2s 61c" and apiCalls == 0, text)
    check("owned line colors and grey provenance are unchanged", colorsAt(1, {1, 1, 1, 1, 1, 1})
        and colorsAt(2, {1, 1, 1, 1, 1, 1}) and colorsAt(3, {.25, 1, .25, .25, 1, .25})
        and rows[2][1] == label .. "  |cff999999guild (Example Scout, 59m ago), 40 listed|r", text)
    local toolCalls, extraCalls, extraPrice = 0, 0, nil
    ns.tools = { tipLine = function(tip, item)
        assert(tip == tt and item == id); toolCalls = toolCalls + 1; tip:AddDoubleLine("Deposit fixture", "unchanged")
    end }
    ns.extra = { tipLine = function(tip, item, price)
        assert(tip == tt and item == id); extraCalls = extraCalls + 1; extraPrice = price; tip:AddDoubleLine("Record fixture", "unchanged")
    end }
    for _, n in ipairs({ 1, 20, 200 }) do
        for _, held in ipairs({ false, true }) do
            local tc, ec = toolCalls, extraCalls
            text = hover(n, held)
            check("per-unit price/profit, hover " .. n .. ", Shift " .. tostring(held), #text == (held and 6 or 3)
                and text[2] == label .. "  guild (Example Scout, 59m ago), 40 listed => 3s 38c"
                and text[3] == "AH profit  after 5% cut => +2s 61c", text)
            check("total-owned Shift extras, hover " .. n .. ", Shift " .. tostring(held), held
                and text[4] == "Your 240 on the AH, after cut => 7g 70s 40c"
                and colorsAt(4, {.6, .6, .6, 1, 1, 1})
                and text[5] == "Deposit fixture => unchanged" and text[6] == "Record fixture => unchanged"
                and toolCalls == tc + 1 and extraCalls == ec + 1 and extraPrice == 338
                or not held and toolCalls == tc and extraCalls == ec, text)
        end
    end
    ns.tools, ns.extra = nil, nil
    for _, n in ipairs({ 1, 11, 20 }) do
        text = hover(n)
        check("per-item vendor stays 60c for hovered stack " .. n, #text == 3
            and text[1] == "Vendor price (each) => 60c"
            and text[2] == label .. "  guild (Example Scout, 59m ago), 40 listed => 3s 38c"
            and text[3] == "AH profit  after 5% cut => +2s 61c", text)
    end
    L.p[id], L.q[id], L.t[id] = 300, 8, S.time - 7200
    text = hover()
    check("own at exactly two hours beats newer guild and feed", text[2] == label .. "  scan 2h ago, 8 listed => 3s 0c"
        and text[3] == "AH profit  after 5% cut => +2s 25c", text)
    L.t[id] = S.time - 7201
    text = hover()
    check("outside fresh-own window the newer guild still wins", text[2] == label .. "  guild (Example Scout, 59m ago), 40 listed => 3s 38c", text)
    text = hover(20, false, true)
    check("pre-existing foreign line is neither removed nor repositioned", #text == 4 and text[1] == "Other addon => untouched"
        and colorsAt(1, {.1, .2, .3, .4, .5, .6}) and text[2] == "Vendor price (each) => 60c"
        and text[3] == label .. "  guild (Example Scout, 59m ago), 40 listed => 3s 38c", text)
    boot(nil, true); text = hover()
    check("absent Auctionator keeps feed provenance age and quantity", #text == 3
        and text[2] == label .. "  feed 60m ago, 70 listed => 4s 10c", text)
    L = boot(nil, false)
    L.p[id], L.q[id], L.t[id] = 338, 40, S.time - 3 * 86400
    text = hover()
    check("known old price keeps its actual age, without a live claim", text[2] == label .. "  scan 3d ago, 40 listed => 3s 38c"
        and not has(text, "live"), text)
    boot(provider, false); apiCalls = 0; text = hover()
    check("Auctionator display preference off does not disable API fallback", #text == 3 and apiCalls == 2
        and text[2] == label .. "  Auctionator, today => 3s 53c" and not has(text, "listed")
        and preference.auction_tooltips == false, text)
    boot(nil, false)
    text = hover()
    check("unknown has no numeric price or profit", #text == 2 and text[1] == "Vendor price (each) => 60c"
        and text[2] == label .. " => unknown" and colorsAt(2, {1, 1, 1, .6, .6, .6}), text)
    Auctionator = provider; text = hover()
    check("late API availability works without reloading AHProfit", text[2] == label .. "  Auctionator, today => 3s 53c", text)
    for _, failure in ipairs({ "missing age", "missing price", "throwing age", "throwing price" }) do
        local api = { GetAuctionAgeByItemID = function() return 0 end, GetAuctionPriceByItemID = function() return 353 end }
        if failure == "missing age" then api.GetAuctionAgeByItemID = nil
        elseif failure == "missing price" then api.GetAuctionPriceByItemID = nil
        elseif failure == "throwing age" then api.GetAuctionAgeByItemID = function() error("unavailable") end
        else api.GetAuctionPriceByItemID = function() error("unavailable") end end
        boot({ API = { v1 = api } }, false)
        local safe, result = pcall(hover)
        check(failure .. " is safe and leaves the price unknown", safe and #result == 2 and result[2] == label .. " => unknown", safe and result or nil)
    end
    for _, known in ipairs({ false, true }) do
        L = boot(nil, false)
        if known then L.p[id], L.q[id], L.t[id] = 338, 40, S.time end
        for _, bind in ipairs({ 1, 4 }) do
            items[id] = {60, bind, 1}
            check("binding " .. bind .. " suppressed, known price " .. tostring(known), #hover() == 0)
        end
        items[id] = {0, 0, 1}; text = hover()
        check("zero vendor, known price " .. tostring(known), known
            and #text == 3 and text[1] == "Vendor price (each) => none" and text[3] == "AH profit  after 5% cut => +3s 21c"
            or not known and #text == 0, text)
        items[id] = nil; text = hover()
        check("uncached vendor, known price " .. tostring(known), known
            and #text == 1 and text[1] == label .. "  scan just now, 40 listed => 3s 38c"
            or not known and #text == 0, text)
        items[id] = {60, 0, 1}; AHProfitDB.enabled = false
        check("disabled emits nothing, known price " .. tostring(known), #hover() == 0)
    end
    boot(nil, false); items[id] = {60, 0, 0}
    check("unknown grey item remains suppressed", #hover() == 0)
    items[id] = {60, 0, nil}
    check("unknown quality remains suppressed", #hover() == 0)
    check("zero foreign configuration calls and no tooltip writes or hooks", configSets == 0 and writes == 0
        and clears == 0 and sets == 0 and hooks == 0 and preference.auction_tooltips == false)
    check("foreign tooltip functions and callback registration are not replaced", GameTooltip == tt and ItemRefTooltip == tt
        and tt.AddDoubleLine == methods.AddDoubleLine and tt.ClearLines == methods.ClearLines and tt.SetText == methods.SetText
        and registrations == boots and provider.Tooltip.AddAuctionTip == foreignTip
        and provider.Config.Set == foreignSet)
    check("no read or write of the tooltip money frame or game Sell Price helpers", moneyTouch == 0)
    check("one tooltip callback and one browse hook per load, nothing extra", boots > 0
        and registrations == boots and browseHooks == boots, { boots .. " boots", registrations .. " registrations", browseHooks .. " browse hooks" })
    check("no write to Auctionator tables or its saved settings, and none replaced", foreignWrites == 0
        and AUCTIONATOR_CONFIG == account and AUCTIONATOR_CHARACTER_CONFIG == character
        and account.auction_tooltips == false)
    TooltipDataProcessor.AddTooltipPostCall = postCall
    AUCTIONATOR_CONFIG, AUCTIONATOR_CHARACTER_CONFIG = oldAccount, oldCharacter
    GameTooltip_ClearMoney, SetTooltipMoney, GameTooltip_OnTooltipAddMoney = oldClearMoney, oldSetTooltipMoney, oldAddMoney
    S.time, time, IsShiftKeyDown, C_Container = oldTime, oldClock, oldShift, oldContainer
    GameTooltip, ItemRefTooltip, hooksecurefunc, Auctionator = oldGameTip, oldRefTip, oldHook, nil
end
print(("%d passed, %d failed"):format(pass, fail)); os.exit(fail == 0 and 0 or 1)
