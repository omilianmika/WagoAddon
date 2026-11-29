--[[ VendorFlip – WeakAura (clients with the modern Auction House API, C_AuctionHouse)
Scans the Auction House for buyouts below vendor sell price, lets you buy them
(one click per item – Blizzard requires a hardware click for every purchase),
and auto-sells exactly what you bought when you open a merchant.

Paste this whole file into: Actions -> On Init -> Custom.
Aura: any "Text" aura, Load: always. (The aura itself only needs to be loaded.)
]]

local env = aura_env
env.saved = env.saved or {}
local S = env.saved
S.bought   = S.bought or {}      -- [itemID] = count bought (to vendor later)
S.profit   = S.profit or 0       -- total expected profit (copper)
S.sortBy   = S.sortBy or "profit" -- "profit" or "roi"
S.minProfit = S.minProfit or 1000 -- copper (default 10 silver)
S.minROI    = S.minROI or 0       -- percent

-------------------------------------------------------------------- settings
-- Min profit (silver) and min ROI (%) are set in the panel and saved.
local MAX_ROWS    = 12           -- rows shown in list
local SCAN_CHUNK  = 2000         -- listings processed per frame (avoids freezing)
local AH = C_AuctionHouse
-- quality filters must be switched ON, otherwise a search returns nothing
local QUALITY_FILTERS = {}
if Enum and Enum.AuctionHouseFilter then
  for name, v in pairs(Enum.AuctionHouseFilter) do
    if name:find("Quality") then table.insert(QUALITY_FILTERS, v) end
  end
end
local SORT_PRICE = { { sortOrder = (Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price) or 0,
                       reverseSort = false } }

-------------------------------------------------------------------- helpers
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
-- own coin formatter (GetCoinTextureString isn't available on every client)
local function money(c)
  c = math.floor(c or 0)
  local g, sv, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then table.insert(out, "|cffffd700" .. g .. "g|r") end
  if sv > 0 then table.insert(out, "|cffc7c7cf" .. sv .. "s|r") end
  if cu > 0 or #out == 0 then table.insert(out, "|cffeda55f" .. cu .. "c|r") end
  return table.concat(out, " ")
end
local me = UnitName("player")

local state = {
  scanning = false, all = {}, candidates = {}, uncached = {},
  target = nil, searching = false, scanToken = 0, searchToken = 0,
}
env.state = state

local function sellPrice(id)
  local p = select(11, GetItemInfo(id))
  return p
end

local function isCommodity(id)
  if AH.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
    local st = AH.GetItemCommodityStatus(id)
    if st == Enum.ItemCommodityStatus.Commodity then return true end
    if st == Enum.ItemCommodityStatus.Item then return false end
  end
  local maxStack = select(8, GetItemInfo(id))
  return (maxStack or 1) > 1
end

-- read one replicate listing (0-based index).
-- returns listing table, or nil + itemID when item data isn't cached yet
local function readListing(i)
  local name, tex, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id, hasAll =
    AH.GetReplicateItemInfo(i)
  if not id or not buyout or buyout <= 0 or owner == me then return end
  local sp = sellPrice(id)
  if sp == nil or not name then return nil, id end
  return { id = id, name = name, tex = tex, count = math.max(count or 1, 1),
           buyout = buyout, sp = sp }
end

local function addCandidate(c) table.insert(state.all, c) end

-- commodities are bought as "N units at the cheapest prices", so all cheap
-- listings of one commodity are merged into a single deal
local commodityAgg = {}
local function addListing(l)
  if isCommodity(l.id) then
    local unit = l.buyout / l.count
    if unit < l.sp then
      local a = commodityAgg[l.id]
      if not a then
        a = { id = l.id, name = l.name, tex = l.tex, count = 0, buyout = 0,
              profit = 0, sp = l.sp, commodity = true }
        commodityAgg[l.id] = a
      end
      a.count = a.count + l.count
      a.buyout = a.buyout + l.buyout
      a.profit = a.sp * a.count - a.buyout
    end
  else
    local profit = l.sp * l.count - l.buyout
    if profit > 0 then
      l.profit = profit
      addCandidate(l)
    end
  end
end

-- rebuild visible list from all scanned deals using current filters
local function sortCandidates()
  wipe(state.candidates)
  for _, c in ipairs(state.all) do
    if not c.done and c.profit >= S.minProfit
       and c.profit / c.buyout * 100 >= S.minROI then
      table.insert(state.candidates, c)
    end
  end
  if S.sortBy == "roi" then
    table.sort(state.candidates, function(a, b)
      return a.profit / a.buyout > b.profit / b.buyout end)
  else
    table.sort(state.candidates, function(a, b) return a.profit > b.profit end)
  end
end

-------------------------------------------------------------------- UI
local f = _G.VendorFlipFrame or CreateFrame("Frame", "VendorFlipFrame", UIParent,
          BackdropTemplateMixin and "BackdropTemplate")
env.frame = f
f:SetSize(360, 134 + MAX_ROWS * 18)
f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 } })
f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()

f.title = f.title or f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
f.title:SetPoint("TOP", 0, -8); f.title:SetText("VendorFlip")
f.status = f.status or f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
f.status:SetPoint("TOPLEFT", 10, -26); f.status:SetJustifyH("LEFT")

f.rows = f.rows or {}
for r = 1, MAX_ROWS do
  local fs = f.rows[r] or f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", 10, -44 - (r - 1) * 18)
  fs:SetWidth(340); fs:SetJustifyH("LEFT")
  f.rows[r] = fs
end

f.total = f.total or f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
f.total:SetPoint("BOTTOMLEFT", 10, 38); f.total:SetJustifyH("LEFT")

-- filter inputs: min profit (silver) and min ROI (%)
local applyFilters -- defined below
local function numBox(key, label, x, get, set)
  local lbl = f[key .. "Lbl"] or f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lbl:SetPoint("BOTTOMLEFT", x, 64); lbl:SetText(label)
  f[key .. "Lbl"] = lbl
  local eb = f[key] or CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  eb:SetSize(50, 18); eb:SetPoint("LEFT", lbl, "RIGHT", 8, 0)
  eb:SetAutoFocus(false); eb:SetNumeric(true); eb:SetMaxLetters(6)
  eb:SetText(tostring(get()))
  local function commit(self)
    set(tonumber(self:GetText()) or 0)
    self:SetText(tostring(get())); self:ClearFocus()
    if applyFilters then applyFilters() end
  end
  eb:SetScript("OnEnterPressed", commit)
  eb:SetScript("OnEditFocusLost", commit)
  eb:SetScript("OnEscapePressed", function(self) self:SetText(tostring(get())); self:ClearFocus() end)
  f[key] = eb
end
numBox("minProfitBox", "Min profit (s):", 10,
  function() return math.floor(S.minProfit / 100) end,
  function(v) S.minProfit = v * 100 end)
numBox("minRoiBox", "Min ROI %:", 190,
  function() return S.minROI end,
  function(v) S.minROI = v end)

local function button(key, text, x)
  local b = f[key] or CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  b:SetSize(110, 22); b:SetPoint("BOTTOMLEFT", x, 8); b:SetText(text)
  f[key] = b
  return b
end
local sortBtn = f.sortBtn or CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
f.sortBtn = sortBtn
sortBtn:SetSize(80, 18); sortBtn:SetPoint("TOPRIGHT", -6, -6)

local scanBtn = button("scanBtn", "Scan", 8)
local buyBtn  = button("buyBtn", "Buy next", 124)
local skipBtn = button("skipBtn", "Skip", 240)

local function setStatus(t) f.status:SetText(t) end

local function refresh()
  for r = 1, MAX_ROWS do
    local c = state.candidates[r]
    f.rows[r]:SetText(c and string.format("|T%s:14|t %s %s  %s  |cff00ff00+%s|r |cffffd100%d%%|r",
      c.tex or "", c.name or "?", c.estimate and "(1 st)" or ("x" .. c.count), money(c.buyout), money(c.profit),
      math.floor(c.profit / c.buyout * 100)) or "")
  end
  -- potential: buy everything in the list and vendor it
  local cost, gain = 0, 0
  for _, c in ipairs(state.candidates) do
    cost = cost + c.buyout; gain = gain + c.profit
  end
  f.total:SetText(string.format("Potential (%d deals): |cff00ff00+%s|r  cost %s  ROI |cffffd100%d%%|r",
    #state.candidates, money(gain), money(cost), cost > 0 and math.floor(gain / cost * 100) or 0))
  sortBtn:SetText(S.sortBy == "roi" and "Sort: ROI" or "Sort: Profit")
  local t = state.candidates[1]
  buyBtn:SetEnabled(t ~= nil and not state.scanning)
  skipBtn:SetEnabled(t ~= nil)
  if state.target and state.target.ready then
    buyBtn:SetText("BUY " .. money(state.target.price))
  else
    buyBtn:SetText(state.searching and "Searching..." or "Find next")
  end
end
env.refresh = refresh

-------------------------------------------------------------------- scanning
local function finishScan()
  state.scanning = false; state.processing = false
  for _, a in pairs(commodityAgg) do addCandidate(a) end
  wipe(commodityAgg)
  sortCandidates()
  setStatus(string.format("Scan done: %d deals. Session profit: %s",
    #state.candidates, money(S.profit)))
  refresh()
end

-- process the replicate list in chunks so the game doesn't freeze
local function processFrom(start, token)
  if token ~= state.scanToken then return end
  local n = AH.GetNumReplicateItems()
  local stop = math.min(start + SCAN_CHUNK, n) - 1
  for i = start, stop do
    local l, uncached = readListing(i)
    if l then addListing(l)
    elseif uncached then GetItemInfo(uncached); table.insert(state.uncached, i) end
  end
  setStatus(string.format("Processing %d / %d listings...", stop + 1, n))
  if stop + 1 < n then
    C_Timer.After(0, function() processFrom(stop + 1, token) end)
  elseif #state.uncached > 0 then
    -- give the item cache a moment, then re-check the uncached listings once
    local retry = state.uncached
    state.uncached = {}
    C_Timer.After(2, function()
      if token ~= state.scanToken then return end
      for _, i in ipairs(retry) do
        local l = readListing(i); if l then addListing(l) end
      end
      finishScan()
    end)
  else
    finishScan()
  end
end

local function refineNext()
  local c = table.remove(state.refineQueue or {}, 1)
  state.refining = c
  if not c then finishScan(); return end
  setStatus(string.format("Checking stackable goods %d / %d...",
    state.refineTotal - #state.refineQueue, state.refineTotal))
  AH.SendSearchQuery(c.key, SORT_PRICE, true)
  local token = state.scanToken
  C_Timer.After(5, function()   -- no answer: keep the 1-unit estimate
    if state.refining == c and token == state.scanToken then refineNext() end
  end)
end

local function onRefineResults(itemID)
  local c = state.refining
  if not c or c.id ~= itemID then return false end
  local qty, cost = 0, 0
  for i = 1, AH.GetNumCommoditySearchResults(c.id) or 0 do
    local r = AH.GetCommoditySearchResultInfo(c.id, i)
    if r and r.unitPrice and r.unitPrice < c.sp then
      local q = r.quantity - (r.numOwnerItems or 0)
      if q > 0 then qty = qty + q; cost = cost + q * r.unitPrice end
    end
  end
  if qty > 0 then
    c.count, c.buyout, c.profit, c.estimate = qty, cost, c.sp * qty - cost, nil
  else
    c.done = true
  end
  state.refining = nil
  C_Timer.After(0.2, refineNext)
  return true
end

-- fallback scan: normal AH search, one item category at a time. Gives the
-- cheapest price per item; exact quantities are worked out afterwards.
local CLASSES = { 7, 2, 4, 0, 15, 9, 1, 5, 12, 6, 11 }   -- trade goods, weapons, armor, ...
local browseSeen = {}

local function takeBrowse(r, retry)
  local id = r.itemKey and r.itemKey.itemID
  if not id or not r.minPrice or r.minPrice <= 0 or browseSeen[id] then return end
  local sp = sellPrice(id)
  local name, _, _, _, _, _, _, _, _, tex = GetItemInfo(id)
  if sp == nil or not name then
    if retry then GetItemInfo(id); table.insert(retry, r) end
    return
  end
  browseSeen[id] = true
  if r.minPrice < sp then
    addCandidate({ id = id, name = name, tex = tex, count = 1, buyout = r.minPrice,
                   profit = sp - r.minPrice, sp = sp, key = r.itemKey,
                   commodity = isCommodity(id), estimate = true })
  end
end

local function browseDone()
  local token = state.scanToken
  local retry = state.browseRetry or {}
  C_Timer.After(#retry > 0 and 2 or 0, function()
    if token ~= state.scanToken then return end
    for _, r in ipairs(retry) do takeBrowse(r) end
    -- commodities: look up how many units are actually below vendor price
    state.refineQueue = {}
    for _, c in ipairs(state.all) do
      if c.commodity then table.insert(state.refineQueue, c) end
    end
    state.refineTotal = #state.refineQueue
    refineNext()
  end)
end

-- poll the browse results (doesn't rely on events)
local browseClass
local function pollBrowse(token, idx, lastCount, still, waited)
  if token ~= state.scanToken then return end
  local results = AH.GetBrowseResults() or {}
  local n = #results
  local full = AH.HasFullBrowseResults and AH.HasFullBrowseResults()
  if n > 0 and not full and n ~= lastCount and AH.RequestMoreBrowseResults then
    AH.RequestMoreBrowseResults()
  end
  still = (n == lastCount) and still + 1 or 0
  setStatus(string.format("Searching category %d / %d... %d items", idx, #CLASSES, n))
  if (full and n > 0) or still >= 6 or waited >= 30 then   -- done, or 3 s without change
    for _, r in ipairs(results) do takeBrowse(r, state.browseRetry) end
    C_Timer.After(0.5, function() browseClass(token, idx + 1) end)
  else
    C_Timer.After(0.5, function() pollBrowse(token, idx, n, still, waited + 1) end)
  end
end

browseClass = function(token, idx)
  if token ~= state.scanToken then return end
  if idx > #CLASSES then browseDone(); return end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    C_Timer.After(0.5, function() browseClass(token, idx) end); return
  end
  AH.SendBrowseQuery({ searchString = "", sorts = SORT_PRICE, filters = QUALITY_FILTERS,
                       itemClassFilters = { { classID = CLASSES[idx] } } })
  C_Timer.After(0.5, function() pollBrowse(token, idx, -1, 0, 0) end)
end

local function startBrowse()
  wipe(browseSeen); state.browseRetry = {}
  setStatus("Searching the AH category by category...")
  browseClass(state.scanToken, 1)
end

local function startScan()
  if state.scanning then return end
  wipe(state.all); wipe(state.candidates); wipe(state.uncached); wipe(commodityAgg)
  state.target = nil; state.scanning = true; state.processing = false; state.browsing = false
  state.scanToken = state.scanToken + 1
  local token = state.scanToken
  local canReplicate = not S.noReplicate and (S.lastScan or 0) + 15 * 60 <= time()
  if canReplicate then
    setStatus("Full scan requested – waiting for the server...")
    AH.ReplicateItems()
    C_Timer.After(10, function()
      if state.scanning and token == state.scanToken and not state.processing then
        S.noReplicate = true          -- server doesn't answer: use normal search from now on
        startBrowse()
      end
    end)
  else
    startBrowse()
  end
  refresh()
end

local function onReplicateReady()
  if not state.scanning or state.processing then return end
  state.processing = true
  S.lastScan = time()
  processFrom(0, state.scanToken)
end

-------------------------------------------------------------------- buying
local function dropTarget(msg)
  local c = table.remove(state.candidates, 1)
  if c then c.done = true end
  if state.target and state.target.commodity and AH.CancelCommoditiesPurchase then
    AH.CancelCommoditiesPurchase()
  end
  state.target = nil; state.searching = false
  if msg then setStatus(msg) end
  refresh()
end

local searchTarget
local function nextTarget(msg)
  dropTarget(msg)
  C_Timer.After(0.3, function() searchTarget() end)
end

local function itemKeyFor(c, withLevel)
  local ilvl = withLevel and select(4, GetItemInfo(c.id)) or 0
  return AH.MakeItemKey(c.id, ilvl or 0)
end

searchTarget = function()
  local c = state.candidates[1]
  state.target = c
  if not c then refresh(); return end
  c.ready, c.auctionID, c.price = nil, nil, nil
  state.searching = true
  state.searchToken = state.searchToken + 1
  local token = state.searchToken
  if not c.key or c.triedLevel then c.key = itemKeyFor(c, c.triedLevel) end
  AH.SendSearchQuery(c.key, SORT_PRICE, true)
  setStatus("Searching " .. c.name .. "...")
  C_Timer.After(6, function()
    if state.searching and token == state.searchToken and state.target == c then
      state.searching = false
      setStatus("No answer from AH (throttled?) – click Find next again.")
      state.target = nil
      refresh()
    end
  end)
  refresh()
end

-- non-commodity: pick the cheapest profitable auction from search results
local function onItemResults()
  local c = state.target
  if not (state.searching and c and not c.commodity) then return end
  local n = AH.GetNumItemSearchResults(c.key) or 0
  if n == 0 and not c.triedLevel and not c.estimate then
    c.triedLevel = true; searchTarget(); return     -- gear: retry with item level
  end
  for i = 1, n do
    local r = AH.GetItemSearchResultInfo(c.key, i)
    if r and r.buyoutAmount and not r.containsOwnerItem then
      local qty = r.quantity or 1
      local profit = c.sp * qty - r.buyoutAmount
      if profit > 0 then
        state.searching = false
        c.ready, c.auctionID, c.price, c.count, c.profit = true, r.auctionID, r.buyoutAmount, qty, profit
        c.estimate, c.buyout = nil, r.buyoutAmount
        setStatus(string.format("Ready: %s x%d – click BUY (+%s)", c.name, qty, money(profit)))
        refresh()
        return
      end
    end
  end
  nextTarget(c.name .. " is gone – next.")
end

-- commodity: count cheap units, then ask the server for a price quote
local function onCommodityResults(itemID)
  if onRefineResults(itemID) then return end
  local c = state.target
  if not (state.searching and c and c.commodity and itemID == c.id) or c.quoting then return end
  local qty, cost = 0, 0
  for i = 1, AH.GetNumCommoditySearchResults(c.id) or 0 do
    local r = AH.GetCommoditySearchResultInfo(c.id, i)
    if r and r.unitPrice and r.unitPrice < c.sp then
      local q = r.quantity - (r.numOwnerItems or 0)
      if q > 0 then qty = qty + q; cost = cost + q * r.unitPrice end
    end
  end
  if qty == 0 then nextTarget(c.name .. " is gone – next."); return end
  c.count, c.quoting = qty, true
  AH.StartCommoditiesPurchase(c.id, qty)
end

local function onCommodityQuote(unitPrice, totalPrice)
  local c = state.target
  if not (c and c.commodity and c.quoting) then return end
  c.quoting = nil
  state.searching = false
  local profit = c.sp * c.count - (totalPrice or 0)
  if profit <= 0 then nextTarget(c.name .. ": price went up – next."); return end
  c.ready, c.price, c.profit = true, totalPrice, profit
  c.estimate, c.buyout = nil, totalPrice
  setStatus(string.format("Ready: %s x%d – click BUY (+%s)", c.name, c.count, money(profit)))
  refresh()
end

local function recordBuy(c)
  S.bought[c.id] = (S.bought[c.id] or 0) + c.count
  S.profit = S.profit + c.profit
end

buyBtn:SetScript("OnClick", function()
  local c = state.target
  if c and c.ready then
    if GetMoney() < c.price then nextTarget("Not enough gold."); return end
    if c.commodity then
      c.confirming = true
      AH.ConfirmCommoditiesPurchase(c.id, c.count)     -- hardware click = allowed
      setStatus("Buying " .. c.name .. "...")
    else
      AH.PlaceBid(c.auctionID, c.price)                -- hardware click = allowed
      recordBuy(c)
      nextTarget(string.format("Bought %s x%d. Session profit: %s", c.name, c.count, money(S.profit)))
    end
  else
    searchTarget()
  end
end)

skipBtn:SetScript("OnClick", function() dropTarget("Skipped.") end)
scanBtn:SetScript("OnClick", startScan)
applyFilters = function()
  sortCandidates(); state.target = nil; state.searching = false
  setStatus(string.format("Filter: min %s, ROI >= %d%% – %d deals",
    money(S.minProfit), S.minROI, #state.candidates))
  refresh()
end
sortBtn:SetScript("OnClick", function()
  S.sortBy = (S.sortBy == "roi") and "profit" or "roi"
  sortCandidates(); state.target = nil; refresh()
end)

-------------------------------------------------------------------- vendor
local GetContainerNumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetContainerItemID   = C_Container and C_Container.GetContainerItemID or GetContainerItemID
local UseContainerItem     = C_Container and C_Container.UseContainerItem or UseContainerItem
local function slotCount(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    return info and info.stackCount or 1
  end
  return select(2, GetContainerItemInfo(bag, slot)) or 1
end

local function sellBought()
  local queue = {}
  for bag = 0, 4 do
    for slot = 1, GetContainerNumSlots(bag) or 0 do
      local id = GetContainerItemID(bag, slot)
      local left = id and S.bought[id]
      if left and left > 0 then
        local n = slotCount(bag, slot)
        if n <= left then
          S.bought[id] = left - n
          if S.bought[id] <= 0 then S.bought[id] = nil end
          table.insert(queue, { bag, slot })
        end
      end
    end
  end
  for i, q in ipairs(queue) do
    C_Timer.After(i * 0.2, function()
      if MerchantFrame and MerchantFrame:IsShown() then UseContainerItem(q[1], q[2]) end
    end)
  end
  if #queue > 0 then print("|cff00ff00VendorFlip|r: selling " .. #queue .. " stacks.") end
end

-------------------------------------------------------------------- events
local ev = _G.VendorFlipEvents or CreateFrame("Frame", "VendorFlipEvents")
ev:UnregisterAllEvents()
-- register only events this client knows (unknown events throw an error)
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
                     "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED",
                     "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
                     "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED", "MERCHANT_SHOW" }) do
  if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(e) then
    ev:RegisterEvent(e)
  end
end
ev:SetScript("OnEvent", function(_, e, ...)
  if e == "AUCTION_HOUSE_SHOW" then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", AuctionHouseFrame or AuctionFrame or UIParent, "TOPRIGHT", 0, -12)
    f:Show(); setStatus("Press Scan."); refresh()
  elseif e == "AUCTION_HOUSE_CLOSED" then
    f:Hide(); state.scanning = false; state.processing = false; state.browsing = false
    state.refining = nil; state.refineQueue = nil
    state.searching = false; state.target = nil
    state.scanToken = state.scanToken + 1
  elseif e == "REPLICATE_ITEM_LIST_UPDATE" then
    onReplicateReady()
  elseif e == "ITEM_SEARCH_RESULTS_UPDATED" then
    onItemResults()
  elseif e == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    onCommodityResults(...)
  elseif e == "COMMODITY_PRICE_UPDATED" then
    onCommodityQuote(...)
  elseif e == "COMMODITY_PRICE_UNAVAILABLE" then
    local c = state.target
    if c and c.commodity then c.quoting = nil; nextTarget(c.name .. ": no price – next.") end
  elseif e == "COMMODITY_PURCHASE_SUCCEEDED" then
    local c = state.target
    if c and c.confirming then
      recordBuy(c)
      nextTarget(string.format("Bought %s x%d. Session profit: %s", c.name, c.count, money(S.profit)))
    end
  elseif e == "COMMODITY_PURCHASE_FAILED" then
    local c = state.target
    if c and c.confirming then nextTarget(c.name .. ": purchase failed – next.") end
  elseif e == "MERCHANT_SHOW" then
    sellBought()
  end
end)

if not AH or not AH.ReplicateItems then
  print("|cffff8000VendorFlip|r: this client has no C_AuctionHouse API – not supported.")
else
  print("|cff00ff00VendorFlip|r loaded – open the Auction House to start.")
end
