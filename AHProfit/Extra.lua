-- AH Profit extras: bank contents, deals, profit of the recipes you know, gathering nodes seen by you and your guild,
-- and what became of your own auctions. Everything is read from the game. Nothing is bought, sold, listed or moved.
local _, ns = ...
local X = {}
ns.extra = X
local Tl = ns.tools

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function num(v) return type(v) == "number" and not secret(v) end
local function str(v) return type(v) == "string" and not secret(v) end
local function tab(v) return type(v) == "table" and not secret(v) end
local function whole(v) return num(v) and v > 0 and v % 1 == 0 end
local function sub(t, k) if tab(t) and tab(t[k]) then return t[k] end end
local function db() return ns.db() end
local function after(d, fn) if C_Timer and C_Timer.After then C_Timer.After(d, fn) end end
local function notify(kind) if ns.ui and ns.ui.OnExtra then ns.ui:OnExtra(kind) end end
local function me()
    local n, r = UnitName and UnitName("player"), GetRealmName and GetRealmName()
    return (str(n) and n or "?") .. "-" .. (str(r) and r or "?")
end
X.me = me
-- Legacy books have no faction until that character logs in; never infer it from the viewer.
local function saveHouse()
    local D = db()
    if not (tab(D) and UnitFactionGroup) then return end
    local ok, faction = pcall(UnitFactionGroup, "player")
    if ok and str(faction) and faction ~= "" then
        if not tab(D.house) then D.house = {} end
        D.house[me()] = faction
    end
end
local function itemName(id)
    local n = C_Item.GetItemInfo(id)
    return str(n) and n or ("item " .. id)
end
local function afterCut(p, C) return math.floor(p * (100 - C) / 100) end

-- ----------------------------------------------------------------------------------------------- carried bags --
-- Without a reagent bag, container 5 can be a bank bag. Only include it when the client identifies it as carried.
local function reagentBag()
    local id = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if whole(id) and id > 4 then return id end
    if (num(NUM_TOTAL_EQUIPPED_BAG_SLOTS) and NUM_TOTAL_EQUIPPED_BAG_SLOTS == 5)
        or (num(NUM_REAGENTBAG_SLOTS) and NUM_REAGENTBAG_SLOTS > 0) then return 5 end
end
local function carried()
    if not Tl then return end
    local ids = { 0, 1, 2, 3, 4, reagentBag() }
    local ok, list, _, complete = pcall(Tl.bags, ids)
    if ok and complete and tab(list) then return list end
end
local lastBags, bagPending
-- Save just the totals needed for crafting. An unavailable reader must not clear a good snapshot.
local function saveBags()
    local D, list = db(), carried()
    if not (tab(D) and list) then return end
    local items = {}
    for _, it in ipairs(list) do items[#items + 1] = { it.id, it.n } end
    if not tab(D.bags) then D.bags = {} end
    lastBags = ns.now()
    D.bags[me()] = { t = lastBags, items = items }
    return true
end
-- Coalesce bag changes into one read per three seconds. Login and logout always take an immediate snapshot.
local function bagsChanged()
    if bagPending then return end
    if not (C_Timer and C_Timer.After) then
        if (not lastBags or ns.now() - lastBags >= 3) and saveBags() then notify("rec") end
        return
    end
    bagPending = true
    after(3, function()
        if not bagPending then return end
        bagPending = false
        if saveBags() then notify("rec") end
    end)
end
-- A snapshot is usable only when both the contents and the time they were read are known.
local function snapshot(store, who)
    local s = sub(store, who)
    if s and tab(s.items) and num(s.t) and s.t >= 0 and s.t < math.huge then return s end
end

-- ------------------------------------------------------------------------------------------------------- bank --
-- The bank can only be read while it is open. What was in it is saved per character with the time it was seen.
local bankOpen = false
local function bankBagIds()
    local ids = {}
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType then
        local ok, t = pcall(C_Bank.FetchPurchasedBankTabIDs, Enum.BankType.Character)
        if ok and tab(t) then
            for _, b in ipairs(t) do if num(b) then ids[#ids + 1] = b end end
        end
    end
    if #ids == 0 and num(BANK_CONTAINER) and num(NUM_BAG_SLOTS) and num(NUM_BANKBAGSLOTS) then
        ids[1] = BANK_CONTAINER
        local last = reagentBag() or NUM_BAG_SLOTS
        for b = last + 1, last + NUM_BANKBAGSLOTS do ids[#ids + 1] = b end
    end
    return ids
end
function X.scanBank()
    local D = db()
    if not (D and bankOpen and Tl) then return false end
    local ids = bankBagIds()
    if #ids == 0 then return false end
    local list, _, complete = Tl.bags(ids)
    if not complete then return false end
    local items = {}
    for _, it in ipairs(list) do items[#items + 1] = { it.id, it.n, it.bound } end
    if not tab(D.bank) then D.bank = {} end
    D.bank[me()] = { t = ns.now(), items = items }
    if ns.tools and ns.tools.noteItems then local ids = {}; for i, it in ipairs(items) do ids[i] = it[1] end; ns.tools.noteItems(ids) end
    return true
end
-- Returns the saved bank of this character as a list for the bag advisor, and when it was seen. nil: never seen.
function X.bank()
    local D = db()
    local b = snapshot(sub(D, "bank"), me())
    if not b then return nil end
    local list = {}
    for _, x in ipairs(b.items) do
        if tab(x) and whole(x[1]) and whole(x[2]) then
            list[#list + 1] = { id = x[1], n = x[2], bound = num(x[3]) and x[3] or 0 }
        end
    end
    return list, b.t
end

-- ------------------------------------------------------------------------------------------------------ deals --
-- Vendor prices are asked from the game, a few at a time, and remembered (they never change). No price list of our own.
local function pricedIds()
    local ids, seen = {}, {}
    for id in pairs(ns.live().p) do
        if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    for id in pairs(ns.shared().p) do
        if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    local S = ns.seed
    if S and S.flat and not (S.faction and UnitFactionGroup and UnitFactionGroup("player") ~= S.faction) then
        for i = 1, #S.flat, 3 do
            local id = S.flat[i]
            if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
        end
    end
    table.sort(ids)
    return ids
end
local scan
local function step()
    local s, D = scan, db()
    if not s or not D then scan = nil; return end
    local stop = math.min(#s.ids, s.i + 49)
    for k = s.i, stop do
        local id = s.ids[k]
        local name, vendor = Tl.info(id)
        if type(name) == "string" and type(vendor) == "number" then D.vend[id] = vendor
        else
            s.miss[#s.miss + 1] = id
            if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        end
    end
    s.i = stop + 1
    if s.i <= #s.ids then return after(0.1, step) end
    if #s.miss > 0 and s.pass < 4 then
        s.ids, s.miss, s.i, s.pass = s.miss, {}, 1, s.pass + 1
        return after(2, step)
    end
    scan = nil
    notify("deals")
end
-- Starts asking the game for the vendor price of every priced item it has not told us yet. false: nothing to ask.
function X.vendorScan()
    local D = db()
    if not D or not Tl then return false end
    if scan then return true end
    D.vend = D.vend or {}
    local todo = {}
    for _, id in ipairs(pricedIds()) do if D.vend[id] == nil then todo[#todo + 1] = id end end
    if #todo == 0 then return false end
    scan = { ids = todo, i = 1, pass = 1, miss = {}, total = #todo }
    step()
    return true
end
-- known = items whose vendor price the game has told us, unknown = priced items it has not, busy = still asking.
function X.vendorState()
    local D = db()
    local V = D and D.vend or {}
    local known, unknown = 0, 0
    for _, id in ipairs(pricedIds()) do if V[id] ~= nil then known = known + 1 else unknown = unknown + 1 end end
    return known, unknown, scan ~= nil
end
local function median(ps)
    table.sort(ps)
    local n = #ps
    return n % 2 == 1 and ps[(n + 1) / 2] or (ps[n / 2] + ps[n / 2 + 1]) / 2
end
X.DIP = 0.75
-- kind "vendor": the lowest auction is below what a vendor pays, so buying it and vendoring it gains `gain` each.
-- kind "dip": an item is at or below 75% of its own usual price (the middle of its daily prices, 5 days or more).
-- Daily prices come from your own scans (ns.histOwn, the day's highest low) when they cover 5 days or more, else
-- from the bundled History.lua; own = true says which.
-- The usual price (median of 5 or more daily prices) of every item that has one. Decoding every history string is
-- the slow part, so the result is kept until the next history write, a house change, a new day or another bundled
-- history table.
local usual = {}
local function usualKey()
    local H = ns.histHouse and ns.histHouse()
    return tostring(H) .. "|" .. (ns.histVersion and ns.histVersion() or 0) .. "|" .. (ns.scanDay and ns.scanDay(ns.now()) or 0) .. "|" .. tostring(ns.hist)
end
-- Per item, the decoded own prices are also kept with the string they came from (strings are interned, so the
-- comparison is cheap): after a write only the items whose string changed are decoded again.
local ownMemo = setmetatable({}, { __mode = "k" })               -- house table -> { [id] = { s, day, n, med } }
local bundledMemo = {}                                           -- { hist = table, [idx] = { n, med } }
local function usualOf(ps) return { n = #ps, med = #ps >= 5 and median(ps) or nil } end
local function ownUsual(H, id, today)
    local m = ownMemo[H]
    if not m then m = {}; ownMemo[H] = m end
    local e, s = m[id], H[id]
    if e and e.s == s and e.day == today then return e end
    local ps = {}
    for i, p in ipairs(ns.histOwn and ns.histOwn(id) or {}) do ps[i] = p.p end
    e = usualOf(ps)
    e.s, e.day = H[id], today
    m[id] = H[id] and e or nil                                   -- (an expired item may have just been dropped)
    return e
end
local function bundledUsual(idx)
    if bundledMemo.hist ~= ns.hist then bundledMemo = { hist = ns.hist } end
    local e = bundledMemo[idx]
    if not e then
        local ps, s = {}, Tl.histSeries(idx)
        if s then for i, p in ipairs(s.pts) do ps[i] = p.p end end
        e = usualOf(ps)
        bundledMemo[idx] = e
    end
    return e
end
-- A copy is handed out, so a caller changing it cannot change the next answer.
local function copyList(list)
    local out = {}
    for i, u in ipairs(list) do out[i] = { id = u.id, name = u.name, med = u.med, days = u.days, own = u.own } end
    return out
end
function X.usualPrices()
    if usual.key == usualKey() then return copyList(usual.list) end
    local list, cands, done = {}, {}, {}
    local H = ns.histHouse and ns.histHouse()
    local today = ns.scanDay and ns.scanDay(ns.now()) or 0
    if H then for id in pairs(H) do cands[#cands + 1] = { id = id } end end
    for _, m in ipairs(Tl.histList()) do cands[#cands + 1] = { id = m.id, name = m.name, idx = m.idx } end
    for _, c in ipairs(cands) do
        if not done[c.id] then
            local u, own = nil, false
            local mine = (H and H[c.id]) and ownUsual(H, c.id, today)
            if mine and mine.med then
                u, own = mine, true
            elseif c.idx then
                u = bundledUsual(c.idx)
            end
            if u and u.med then
                done[c.id] = true
                list[#list + 1] = { id = c.id, name = c.name, med = u.med, days = u.n, own = own }
            end
        end
    end
    usual.key, usual.list = usualKey(), list                     -- after the reads above (they may drop expired items)
    return copyList(list)
end
function X.deals()
    local D, out = db(), {}
    if not D or not Tl then return out end
    local V = D.vend or {}
    for _, id in ipairs(pricedIds()) do
        local v = V[id]
        if v and v > 0 then
            local p, q, t, src, from = ns.lookup(id, "min")
            if p and p < v then out[#out + 1] = { kind = "vendor", id = id, name = itemName(id), price = p, vendor = v, gain = v - p, qty = q, t = t, src = src, from = from } end
        end
    end
    for _, u in ipairs(X.usualPrices()) do
        local now, q, t, src, from = ns.lookup(u.id, "min")
        if now and now <= u.med * X.DIP then
            out[#out + 1] = { kind = "dip", id = u.id, name = u.name or itemName(u.id), price = now, usual = u.med, days = u.days, own = u.own,
                below = 1 - now / u.med, qty = q, t = t, src = src, from = from }
        end
    end
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind == "vendor" end
        if a.kind == "vendor" then if a.gain ~= b.gain then return a.gain > b.gain end
        elseif a.below ~= b.below then return a.below > b.below end
        return a.id < b.id
    end)
    return out
end

-- ---------------------------------------------------------------------------------------------------- recipes --
-- What a vendor charged this character for one unit, recorded whenever a vendor window is open.
local function readMerchant()
    local D = db()
    local n = GetMerchantNumItems and GetMerchantNumItems()
    if not D or not num(n) or not GetMerchantItemID then return end
    local changed = false
    if not tab(D.buy) then D.buy = {} end
    for i = 1, n do
        local id = GetMerchantItemID(i)
        local price, stack, ext
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
            if ok and type(info) == "table" then price, stack, ext = info.price, info.stackCount, info.hasExtendedCost end
        elseif GetMerchantItemInfo then
            local _, _, p, s, _, _, _, e = GetMerchantItemInfo(i)
            price, stack, ext = p, s, e
        end
        if num(id) and num(price) and price > 0 and num(stack) and stack >= 1 and not secret(ext) and ext ~= true then
            D.buy[id] = { price / stack, ns.now() }
            changed = true
        end
    end
    if changed then notify("rec") end
end
X.readMerchant = readMerchant
-- Cheapest known way to get one unit: the lowest auction, or a vendor that showed it to this character.
local function cheapest(id, p)
    local b = sub(sub(db(), "buy"), id)
    local bp = b and num(b[1]) and b[1] > 0 and b[1] < math.huge and b[1] or nil
    if bp and (not p or bp <= p) then return bp, "vendor" end
    if p then return p, "ah" end
end
-- An unreadable price entry is unknown, not a free material.
local function recipePrice(id)
    local ok, p, q, t, src, from = pcall(ns.lookup, id)
    if ok and num(p) and p > 0 and p < math.huge and num(t) then
        return p, num(q) and q or nil, t, str(src) and src or nil, str(from) and from or nil
    end
end
function X.unitCost(id) return cheapest(id, recipePrice(id)) end
-- An absent, restricted or failing ownership check cannot establish a personal book.
local function flagIs(fn, expected)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn)
    return ok and not secret(v) and v == expected
end
-- Recipe and slot lists must be arrays without gaps; ipairs would silently stop at the first missing row.
local function dense(t)
    if not tab(t) then return false end
    local n, hi = 0, 0
    for k in pairs(t) do
        if not whole(k) then return false end
        n, hi = n + 1, math.max(hi, k)
    end
    return n == hi
end
-- Read one learned schematic. false: incomplete; true without a recipe: no costable item/basic materials.
local function schematic(TS, rid, info, prof)
    local ok, sc = pcall(TS.GetRecipeSchematic, rid, false)
    if not ok or not tab(sc) or not num(sc.outputItemID) then return false end
    if sc.outputItemID == 0 then return true end
    if not whole(sc.outputItemID) or not dense(sc.reagentSlotSchematics) then return false end
    local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
    local mats = {}
    for _, slot in ipairs(sc.reagentSlotSchematics) do
        if not tab(slot) or not num(slot.reagentType) then return false end
        if slot.reagentType == basic then
            local r = tab(slot.reagents) and slot.reagents[1]
            if not (tab(r) and whole(r.itemID) and whole(slot.quantityRequired)) then return false end
            mats[#mats + 1] = r.itemID; mats[#mats + 1] = slot.quantityRequired
        end
    end
    if #mats == 0 then return true end
    local lo = whole(sc.quantityMin) and sc.quantityMin or 1
    local hi = whole(sc.quantityMax) and sc.quantityMax >= lo and sc.quantityMax or lo
    return true, { n = str(info.name) and info.name or (str(sc.name) and sc.name) or ("recipe " .. rid), out = sc.outputItemID, lo = lo, hi = hi, mats = mats, prof = prof }
end
-- Reads the open personal profession. Partial results may add recipes but never remove any.
function X.readRecipes()
    local TS, D = C_TradeSkillUI, db()
    if not (TS and D and TS.GetAllRecipeIDs and TS.GetRecipeInfo and TS.GetRecipeSchematic) then return 0 end
    -- A check this client lacks can't veto the read (that would stop recipe capture entirely), but it can't prove
    -- ownership either, so such a read may add recipes and never prunes. A check that exists must say "personal".
    local owned = true
    for _, k in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting", "IsTradeSkillGuildMember" }) do
        if TS[k] == nil then owned = false elseif not flagIs(TS[k], false) then return 0 end
    end
    local ready = flagIs(TS.IsTradeSkillReady, true)
    if TS.IsTradeSkillReady and not ready then return 0 end
    local ok, ids = pcall(TS.GetAllRecipeIDs)
    if not ok or not dense(ids) or #ids == 0 then return 0 end
    local prof = ""
    if TS.GetBaseProfessionInfo then
        local okP, pi = pcall(TS.GetBaseProfessionInfo)
        if okP and tab(pi) and str(pi.professionName) then prof = pi.professionName end
    end
    if not tab(D.rec) then D.rec = {} end
    local key = me()
    local mine = sub(D.rec, key)
    if not mine then mine = {}; D.rec[key] = mine end
    local n, seen, complete, removed = 0, {}, ready and owned, false
    for _, rid in ipairs(ids) do
        if not whole(rid) then complete = false
        else
            local okI, info = pcall(TS.GetRecipeInfo, rid)
            if not okI or not tab(info) or secret(info.learned) or type(info.learned) ~= "boolean" then complete = false
            elseif info.learned then
                local read, r = schematic(TS, rid, info, prof)
                if not read then complete = false end
                if r then
                    if prof == "" and tab(mine[rid]) and str(mine[rid].prof) then r.prof = mine[rid].prof end
                    mine[rid] = r; n = n + 1
                end
                seen[rid] = true
            end
        end
    end
    if complete and prof ~= "" then
        for rid, r in pairs(mine) do
            if whole(rid) and tab(r) and str(r.prof) and r.prof == prof and not seen[rid] then mine[rid] = nil; removed = true end
        end
    end
    if n > 0 or removed then notify("rec") end
    return n
end
-- Prefer the dedicated profession roster. Its index returns may have holes (especially secondary professions).
-- Without it, trust only an entirely readable skill list with no collapsed headings and a ranked profession.
-- An empty roster may just be loading; on clients without either reliable source, keep the book as-is.
local profIDs = { [164]=true, [165]=true, [171]=true, [182]=true, [185]=true, [186]=true, [197]=true,
    [202]=true, [333]=true, [356]=true, [393]=true, [129]=true }
local function roster()
    local names = {}
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local indices = { pcall(GetProfessions) }
        if not indices[1] then return end
        indices[1] = nil
        for _, i in pairs(indices) do
            if not whole(i) then return end
            local ok, name = pcall(GetProfessionInfo, i)
            if not ok or not str(name) or name == "" then return end
            names[name] = true
        end
        if next(names) then return names end
        return
    end
    local S = C_SkillInfo
    if not (S and S.GetNumSkillLines and S.GetSkillLineInfo) then return end
    local ok, n = pcall(S.GetNumSkillLines)
    if not ok or not whole(n) then return end
    local profession
    for i = 1, n do
        local read, line = pcall(S.GetSkillLineInfo, i)
        if not read or not tab(line) or secret(line.isHeader) then return end
        if line.isHeader then
            if secret(line.isExpanded) or line.isExpanded ~= true then return end
        else
            if not (str(line.name) and line.name ~= "" and whole(line.skillID) and whole(line.rank)) then return end
            names[line.name] = true
            if profIDs[line.skillID] then profession = true end
        end
    end
    if profession then return names end
end
local function pruneProfessions()
    local mine = sub(sub(db(), "rec"), me())
    if not mine or not next(mine) then return end
    local names = roster()
    if not names then return end
    local removed
    for rid, r in pairs(mine) do
        if tab(r) and str(r.prof) and r.prof ~= "" and not names[r.prof] then mine[rid] = nil; removed = true end
    end
    if removed then notify("rec") end
end
-- Only complete recipes can be costed. Never treat a broken slot as a free material.
local function recipeID(id) return whole(id) and id < 1e7 end
local function recipeQty(q) return whole(q) and q <= 1e6 end
local function validRecipe(rid, r)
    if not (recipeID(rid) and tab(r) and str(r.n) and str(r.prof) and recipeID(r.out) and recipeQty(r.lo) and recipeQty(r.hi)
        and r.hi >= r.lo and tab(r.mats)) then return false end
    local n = 0
    for _ in pairs(r.mats) do n = n + 1 end                     -- # can hide pairs after a gap in a corrupt save
    if n == 0 or n % 2 ~= 0 then return false end
    for i = 1, n, 2 do if not (recipeID(r.mats[i]) and recipeQty(r.mats[i + 1])) then return false end end
    return true
end
-- Characters with readable recipes, and always the player. A bag or bank snapshot alone does not add an alt.
function X.chars()
    local D, player, rows = db(), me(), {}
    local books, houses = sub(D, "rec"), sub(D, "house")
    local here, realm = houses and houses[player], player:match("^[^-]+%-(.+)$")
    local function add(key, recipes)
        local name = str(key) and key:match("^([^-]+)%-.+$")
        if not name then return end
        local profs, seen, n = {}, {}, 0
        if tab(recipes) then
            for rid, r in pairs(recipes) do
                if validRecipe(rid, r) then
                    n = n + 1
                    if r.prof ~= "" and not seen[r.prof] then seen[r.prof] = true; profs[#profs + 1] = r.prof end
                end
            end
        end
        if n == 0 and key ~= player then return end
        table.sort(profs)
        local bags, bank = snapshot(sub(D, "bags"), key), snapshot(sub(D, "bank"), key)
        local faction, same = houses and houses[key], nil
        if not str(faction) or faction == "" then faction = nil end
        if faction and str(here) and here ~= "" then same = faction == here and key:match("^[^-]+%-(.+)$") == realm end
        rows[#rows + 1] = { key = key, name = name, me = key == player, faction = faction, sameHouse = same,
            profs = profs, recipes = n, bagsT = bags and bags.t, bankT = bank and bank.t }
    end
    add(player, sub(books, player))
    if books then for key, recipes in pairs(books) do if str(key) and key ~= player then add(key, recipes) end end end
    table.sort(rows, function(a, b) if a.me ~= b.me then return a.me end return a.key < b.key end)
    return rows
end
-- Resolve the selection before reading stock. An unknown key must never fall back to the player's book.
local function book(who)
    if secret(who) then return end
    local player = me()
    if who == nil then who = player end
    if str(who) and who:match("^[^-]+%-.+$") then return sub(sub(db(), "rec"), who), who, who == player end
end
-- Read the live bags once for the whole list. The bank, and an alt's bags, are the last snapshots for that key.
local function stock(who, player)
    local D, counts, at = db(), {}, nil
    local function add(s)
        if not s then return end
        at = at and math.min(at, s.t) or s.t
        for slot, it in pairs(s.items) do
            if whole(slot) and tab(it) and whole(it[1]) and whole(it[2]) then counts[it[1]] = (counts[it[1]] or 0) + it[2] end
        end
    end
    local bags = player and carried()
    if bags then
        for _, it in ipairs(bags) do counts[it.id] = it.n end
    else add(snapshot(sub(D, "bags"), who)) end
    add(snapshot(sub(D, "bank"), who))
    return counts, at, not not bags
end
-- One recipe in numbers. value = what the output fetches (auction after the cut, or the vendor when that pays more),
-- cost = buying every material the cheapest known way, raw = what the materials would fetch if you sold them instead.
-- profit is nil while any material has no known price; own is nil while the output has no price.
local function calc(rid, r, C, counts, at, bagsLive)
    local used = {}                                               -- stock is shared across slots, not across recipes
    local makes = (r.lo + r.hi) / 2
    local price, qty, t, src, from = recipePrice(r.out)
    local _, _, vendor = pcall(Tl.info, r.out)
    local net = price and afterCut(price, C) or 0
    local each, how = 0, nil
    if net > 0 and net >= (num(vendor) and vendor or 0) then each, how = net, "ah"
    elseif num(vendor) and vendor > 0 then each, how = vendor, "vendor" end
    local row = { rid = rid, name = r.n, prof = r.prof, out = r.out, makes = makes, lo = r.lo, hi = r.hi, each = each, how = how, value = each * makes,
        price = price, listed = qty, t = t, src = src, from = from, mats = {}, cost = 0, raw = 0, known = true, missing = 0, stockT = at, bagsLive = bagsLive }
    for k = 1, #r.mats, 2 do
        local id, q = r.mats[k], r.mats[k + 1]
        local mp = recipePrice(id)
        local c, from = cheapest(id, mp)
        local ok, name, mv = pcall(Tl.info, id)
        local rawEach = math.max(mp and afterCut(mp, C) or 0, num(mv) and mv or 0)
        local have = math.min(q, (counts[id] or 0) - (used[id] or 0))
        used[id] = (used[id] or 0) + have
        row.mats[#row.mats + 1] = { id = id, q = q, have = have, name = ok and str(name) and name or ("item " .. id), each = c, from = from }
        if have < q and row.missing then row.missing = c and row.missing + c * (q - have) or nil end
        if c then row.cost = row.cost + c * q else row.known = false end
        row.raw = row.raw + rawEach * q
    end
    if how and row.known then row.profit = row.value - row.cost end
    if how and row.missing then row.profitHave = row.value - row.missing end
    if how then row.own = row.value - row.raw end
    return row
end
-- A single recipe has the same stock and prices as its list row.
function X.recipe(rid, C, who)
    local mine, key, player = book(who)
    local r = whole(rid) and sub(mine, rid)
    if Tl and validRecipe(rid, r) then return calc(rid, r, C, stock(key, player)) end
end
-- Every saved recipe of the selected character, best buy-everything profit first; incomplete prices come last.
function X.recipes(C, who)
    local rows = {}
    local mine, key, player = book(who)
    if not mine or not Tl then return rows end
    local counts, at, bagsLive = stock(key, player)
    for rid, r in pairs(mine) do
        if validRecipe(rid, r) then rows[#rows + 1] = calc(rid, r, C, counts, at, bagsLive) end
    end
    table.sort(rows, function(a, b)
        if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
        if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
        if a.name ~= b.name then return a.name < b.name end
        return a.rid < b.rid
    end)
    return rows
end
local function signed(v) return (v >= 0 and "+" or "-") .. ns.money(math.floor(math.abs(v) + 0.5)) end
-- Two lines for the profession window.
function X.profText(rid, C)
    local r = X.recipe(rid, C)
    if not r then return "|cffffd100AH Profit|r  This recipe is not read yet." end
    local makes = r.lo == r.hi and ("x" .. r.lo) or ("x" .. r.lo .. "-" .. r.hi)
    local a = "|cffffd100AH Profit|r  " .. r.name .. " " .. makes .. ": "
    if not r.how then return a .. "no auction listing and no vendor value for what it makes." end
    a = a .. "sells for " .. ns.money(math.floor(r.value + 0.5)) .. (r.how == "ah" and (" on the AH after the " .. C .. "% cut (" .. (r.listed and (r.listed .. " listed, ") or "") .. ns.srcLabel(r.src, r.t, r.from) .. ")") or " at a vendor")
    local b
    if r.profit then
        b = "Materials " .. ns.money(math.floor(r.cost + 0.5)) .. ".  Profit " .. (r.profit >= 0 and "|cff40ff40" or "|cffff5050") .. signed(r.profit) .. "|r"
    else
        local miss = {}
        for _, m in ipairs(r.mats) do if not m.each then miss[#miss + 1] = m.name end end
        b = "No price known for " .. table.concat(miss, ", ") .. ". Open a vendor that sells it once."
    end
    b = b .. "   With your own materials, against selling them: " .. signed(r.own)
    return a .. "\n" .. b
end
local profLine
local function showProf(rid)
    local fr = ProfessionsFrame
    if not (fr and CreateFrame and num(rid)) then return end
    if not profLine then
        local h = CreateFrame("Frame", nil, fr, BackdropTemplateMixin and "BackdropTemplate" or nil)
        h:SetPoint("TOPLEFT", fr, "BOTTOMLEFT", 0, -2); h:SetPoint("TOPRIGHT", fr, "BOTTOMRIGHT", 0, -2); h:SetHeight(40)
        if h.SetBackdrop then
            h:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
            h:SetBackdropColor(0.06, 0.05, 0.04, 0.94); h:SetBackdropBorderColor(0.78, 0.59, 0.18, 1)
        end
        profLine = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        profLine:SetPoint("TOPLEFT", 10, -7); profLine:SetPoint("TOPRIGHT", -10, -7); profLine:SetJustifyH("LEFT")
        X.profLine = profLine
    end
    X.profRecipe = rid
    profLine:SetText(X.profText(rid, (db() and db().cut) or 5))
end
X.showProf = showProf

-- -------------------------------------------------------------------------------------------- gathering nodes --
-- A node is recorded when your own gathering cast on it succeeds: which node, which map, where you stood, when.
-- Guild members running the addon receive it at once. Saved as { name hash, x, y, time, who }, x and y in 1/1000 of the map.
local byName, byHash
local NEAR = 12
function X.hash(s)
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 1000003 end
    return h
end
local function index()
    if byName then return true end
    local d = ns.farmData
    if type(d) ~= "table" or type(d[3]) ~= "table" then return false end
    byName, byHash = {}, {}
    for _, n in ipairs(d[3]) do
        local h = X.hash(n[1])
        byName[n[1]] = h
        if byHash[h] == nil then byHash[h] = n[1] else byHash[h] = false end
    end
    return true
end
function X.nodeHash(name) return index() and byName[name] or nil end
function X.nodeName(h) return index() and byHash[h] or nil end
-- Returns "new" or "again" (a node of that kind is already known within a few yards) and the time it was last seen.
function X.addNode(map, h, x, y, t, who)
    local D = db()
    if not D then return nil end
    D.nodes = D.nodes or {}
    local list = D.nodes[map]
    if not list then list = {}; D.nodes[map] = list end
    for _, n in ipairs(list) do
        if n[1] == h and math.abs(n[2] - x) <= NEAR and math.abs(n[3] - y) <= NEAR then
            local was = n[4]
            if t > was then n[4], n[5] = t, who end
            return "again", was
        end
    end
    if #list >= 800 then
        local old = 1
        for i = 2, #list do if list[i][4] < list[old][4] then old = i end end
        table.remove(list, old)
    end
    list[#list + 1] = { h, x, y, t, who }
    return "new"
end
function X.nodeCount()
    local D, n = db(), 0
    for _, list in pairs(D and D.nodes or {}) do n = n + #list end
    return n
end
-- Nodes seen on one map, newest first: { name, x, y (map %), t, who }.
function X.nodesOn(map)
    local D, out = db(), {}
    for _, n in ipairs(D and D.nodes and D.nodes[map] or {}) do
        out[#out + 1] = { name = X.nodeName(n[1]) or "node", x = n[2] / 10, y = n[3] / 10, t = n[4], who = n[5] }
    end
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end if a.x ~= b.x then return a.x < b.x end return a.y < b.y end)
    return out
end
-- Every node as { map, hash, x, y, t }, newest first, for sending to a guild member who has fewer.
function X.nodeList()
    local D, out = db(), {}
    for map, list in pairs(D and D.nodes or {}) do
        for _, n in ipairs(list) do out[#out + 1] = { map, n[1], n[2], n[3], n[4] } end
    end
    table.sort(out, function(a, b)
        for _, k in ipairs({ 5, 1, 2, 3, 4 }) do if a[k] ~= b[k] then if k == 5 then return a[k] > b[k] end return a[k] < b[k] end end
        return false
    end)
    return out
end
local function position()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not num(map) then return end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if not ok2 or type(pos) ~= "table" then return end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    if not (num(x) and num(y)) or x <= 0 or y <= 0 or x > 1 or y > 1 then return end
    return map, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end
local cast
local function gathered(h)
    local D = db()
    local map, x, y = position()
    if not D or not map then return end
    local t = ns.now()
    local who = UnitName and UnitName("player")
    local res, was = X.addNode(map, h, x, y, t, str(who) and who or "you")
    if res == "again" and t - was < 120 then return end          -- the second cast on the same vein, not another node
    local S = D.session
    if S and S.on then S.nodes = (S.nodes or 0) + 1 end
    if ns.sync and ns.sync.node then ns.sync.node(map, h, x, y, t) end
    notify("nodes")
end
-- Called by the guild sync for nodes another member gathered.
function X.shared(n) if n > 0 then notify("nodes") end end

-- ------------------------------------------------------------------------------------------------ own auctions --
-- Your auctions as the game lists them (open the Auctions tab of the auction house), and a count per item of how
-- often the game told you one sold or expired. A posted auction is never counted as income.
local soldPat, expPat
local function pattern(g)
    if not str(g) or not g:find("%s", 1, true) then return nil end
    local p = g:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    p = p:gsub("%%%%s", "(.+)")
    return "^" .. p .. "$"
end
local function stat(name)
    local D = db()
    D.auc = D.auc or {}
    D.auc.stat = D.auc.stat or {}
    local s = D.auc.stat[name]
    if not s then s = { 0, 0 }; D.auc.stat[name] = s end
    return s
end
local function system(text)
    if not str(text) or not db() then return end
    if soldPat == nil then soldPat = pattern(ERR_AUCTION_SOLD_S) or false end
    if expPat == nil then expPat = pattern(ERR_AUCTION_EXPIRED_S) or false end
    local n = soldPat and text:match(soldPat)
    if n then local s = stat(n); s[1] = s[1] + 1; return notify("auc") end
    n = expPat and text:match(expPat)
    if n then local s = stat(n); s[2] = s[2] + 1; return notify("auc") end
end
X.system = system
-- sold, expired for an item name; nil when the game never reported either.
function X.sellThrough(name)
    local D = db()
    local s = D and D.auc and D.auc.stat and D.auc.stat[name]
    if type(s) == "table" and type(s[1]) == "number" and type(s[2]) == "number" then return s[1], s[2] end
end
local function readOwned()
    local A, D = C_AuctionHouse, db()
    if not (A and D and A.GetOwnedAuctions) then return end
    local ok, list = pcall(A.GetOwnedAuctions)
    if not ok or type(list) ~= "table" then return end
    local SOLD = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1
    local own = {}
    for _, a in ipairs(list) do
        local id = type(a) == "table" and type(a.itemKey) == "table" and a.itemKey.itemID
        if num(id) and num(a.quantity) and a.quantity >= 1 then
            own[#own + 1] = { id, a.quantity, num(a.buyoutAmount) and a.buyoutAmount or 0, (not secret(a.status) and a.status == SOLD) and 1 or 0 }
        end
    end
    D.auc = D.auc or {}
    D.auc.own = D.auc.own or {}
    D.auc.own[me()] = { t = ns.now(), list = own }
    if ns.tools and ns.tools.noteItems then local ids = {}; for i, it in ipairs(own) do ids[i] = it[1] end; ns.tools.noteItems(ids) end
    notify("auc")
end
X.readOwned = readOwned
-- Rows: { id, name, q, each (your buyout per unit), net (all of it after the cut), sold, low (lowest listing now),
-- under (someone is cheaper), sold/expired history }. Totals: n, asking (after cut, unsold only), soldN, t. nil: never read.
function X.auctions(C)
    local D = db()
    local o = D and D.auc and D.auc.own and D.auc.own[me()]
    if type(o) ~= "table" or type(o.list) ~= "table" then return nil end
    local rows, tot = {}, { n = 0, asking = 0, soldN = 0, under = 0, t = o.t }
    for _, a in ipairs(o.list) do
        if type(a) == "table" and type(a[1]) == "number" and type(a[2]) == "number" and type(a[3]) == "number" then
            local name = itemName(a[1])
            local low, _, lt, src, from = ns.lookup(a[1], "min")
            local r = { id = a[1], name = name, q = a[2], each = a[3], net = afterCut(a[3], C) * a[2], sold = a[4] == 1, low = low, lowT = lt, src = src, from = from }
            r.under = (not r.sold) and low ~= nil and a[3] > 0 and low < a[3]
            r.soldN, r.expiredN = X.sellThrough(name)
            if r.sold then tot.soldN = tot.soldN + 1
            else
                tot.n, tot.asking = tot.n + 1, tot.asking + r.net
                if r.under then tot.under = tot.under + 1 end
            end
            rows[#rows + 1] = r
        end
    end
    table.sort(rows, function(a, b)
        if a.sold ~= b.sold then return a.sold end
        if a.net ~= b.net then return a.net > b.net end
        return a.id < b.id
    end)
    return rows, tot
end

-- Tooltip lines under the profit lines.
function X.tipLine(tt, id, price)
    local name, vendor = Tl.info(id)
    if price and type(vendor) == "number" and vendor > price then
        tt:AddDoubleLine("Below vendor price: buy it, vendor it", "+" .. ns.money(vendor - price), .25, 1, .25, .25, 1, .25)
    end
    if type(name) == "string" then
        local s, e = X.sellThrough(name)
        if s then tt:AddDoubleLine("Your auctions of this", s .. " sold, " .. e .. " expired", .6, .6, .6, .6, .6, .6) end
    end
end

-- ------------------------------------------------------------------------------------------------------ events --
local lastRead = 0
function X.event(ev, a1, a2, a3)
    if not db() then return end
    if ev == "PLAYER_LOGOUT" then bagPending = false; saveBags()
    elseif ev == "SKILL_LINES_CHANGED" then pruneProfessions()
    elseif ev == "BANKFRAME_OPENED" then bankOpen = true; after(0.5, function() if X.scanBank() then notify("bags"); notify("rec") end end)
    elseif ev == "BANKFRAME_CLOSED" then bankOpen = false
    elseif ev == "BAG_UPDATE_DELAYED" or ev == "PLAYERBANKSLOTS_CHANGED" then
        if ev == "BAG_UPDATE_DELAYED" then bagsChanged() end
        if bankOpen and X.scanBank() then
            notify("bags")
            if ev == "PLAYERBANKSLOTS_CHANGED" then notify("rec") end
        end
    elseif ev == "MERCHANT_SHOW" or ev == "MERCHANT_UPDATE" then readMerchant()
    elseif ev == "TRADE_SKILL_SHOW" or ev == "TRADE_SKILL_LIST_UPDATE" then
        if ns.now() ~= lastRead then
            lastRead = ns.now()
            after(0.3, function() X.readRecipes(); if X.profRecipe then showProf(X.profRecipe) end end)
        end
    elseif ev == "OWNED_AUCTIONS_UPDATED" then readOwned()
    elseif ev == "CHAT_MSG_SYSTEM" then system(a1)
    elseif ev == "UNIT_SPELLCAST_SENT" then
        cast = nil
        if a1 == "player" and str(a2) and str(a3) then
            local h = X.nodeHash(a2)
            if h then cast = { guid = a3, h = h } end
        end
    elseif ev == "UNIT_SPELLCAST_SUCCEEDED" then
        if a1 == "player" and cast and str(a2) and a2 == cast.guid then
            local h = cast.h
            cast = nil
            gathered(h)
        end
    end
end
X.events = { "PLAYER_LOGOUT", "SKILL_LINES_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "MERCHANT_SHOW", "MERCHANT_UPDATE",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "OWNED_AUCTIONS_UPDATED", "CHAT_MSG_SYSTEM" }
local f = CreateFrame("Frame")
f:Hide()
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, ev, ...)
    if ev == "PLAYER_LOGIN" then
        saveHouse(); pruneProfessions(); saveBags()
        for _, e in ipairs(X.events) do pcall(f.RegisterEvent, f, e) end   -- an event this client does not have is skipped
        for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }) do
            if f.RegisterUnitEvent then pcall(f.RegisterUnitEvent, f, e, "player") else pcall(f.RegisterEvent, f, e) end
        end
        if EventRegistry and EventRegistry.RegisterCallback then
            pcall(EventRegistry.RegisterCallback, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected", function(_, a, b)
                local info = (type(a) == "table" and a.recipeID and a) or (type(b) == "table" and b.recipeID and b)
                if info and num(info.recipeID) then
                    local mine = book()
                    if not validRecipe(info.recipeID, sub(mine, info.recipeID)) then X.readRecipes() end
                    showProf(info.recipeID)
                end
            end, X)
        end
        return
    end
    X.event(ev, ...)
end)
