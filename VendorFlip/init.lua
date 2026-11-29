--[[ VendorFlip – WeakAura (Classic Era / 1.15.x)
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
local MAX_PAGES   = 5            -- pages to search when buying a target

-------------------------------------------------------------------- helpers
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local function money(c) return GetCoinTextureString(math.floor(c or 0)) end
local me = UnitName("player")

local state = {
  scanning = false, page = 0, getAll = false,
  all = {}, candidates = {}, awaiting = false, uncached = {},
  target = nil, searching = false, searchPage = 0,
}
env.state = state

local function sellPrice(id)
  local p = select(11, GetItemInfo(id))
  return p
end

-- evaluate one listing, returns candidate table or nil
local function evaluate(i)
  local name, tex, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id =
    GetAuctionItemInfo("list", i)
  if not id or not buyout or buyout <= 0 or owner == me then return end
  count = math.max(count or 1, 1)
  local sp = sellPrice(id)
  if sp == nil then return nil, id end          -- item not cached yet
  local profit = sp * count - buyout
  if profit > 0 then
    return { id = id, name = name, tex = tex, count = count,
             buyout = buyout, profit = profit }
  end
end

local function addCandidate(c) table.insert(state.all, c) end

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
    f.rows[r]:SetText(c and string.format("|T%s:14|t %s x%d  %s  |cff00ff00+%s|r |cffffd100%d%%|r",
      c.tex or "", c.name or "?", c.count, money(c.buyout), money(c.profit),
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
  if state.target and state.target.index then
    buyBtn:SetText("BUY " .. money(state.target.buyout))
  else
    buyBtn:SetText(state.searching and "Searching..." or "Find next")
  end
end
env.refresh = refresh

-------------------------------------------------------------------- scanning
local function retryUncached()
  -- items whose vendor price wasn't cached during the scan: re-check once
  if state.scanning or state.searching or state.target or #state.uncached == 0 then return end
  local n, added = GetNumAuctionItems("list"), 0
  for _, i in ipairs(state.uncached) do
    if i <= n then
      local c = evaluate(i)
      if c then addCandidate(c); added = added + 1 end
    end
  end
  wipe(state.uncached)
  if added > 0 then
    sortCandidates()
    setStatus(string.format("+%d late deals (item cache). Total %d.", added, #state.candidates))
    refresh()
  end
end

local function finishScan()
  state.scanning = false
  if state.getAll then C_Timer.After(3, retryUncached) end
  sortCandidates()
  setStatus(string.format("Scan done: %d deals. Session profit: %s",
    #state.candidates, money(S.profit)))
  refresh()
end

local function processPage()
  local n = GetNumAuctionItems("list")
  for i = 1, n do
    local c, uncached = evaluate(i)
    if c then addCandidate(c)
    elseif uncached then GetItemInfo(uncached); table.insert(state.uncached, i) end
  end
  return n
end

local function queryPage()
  if not state.scanning then return end
  if CanSendAuctionQuery() then
    state.awaiting = true
    QueryAuctionItems("", nil, nil, state.page, false, nil, false, false)
  else
    C_Timer.After(0.3, queryPage)
  end
end

local function startScan()
  if state.scanning then return end
  wipe(state.all); wipe(state.candidates); wipe(state.uncached)
  state.target = nil; state.scanning = true; state.page = 0
  local canQuery, canGetAll = CanSendAuctionQuery()
  if canGetAll then
    state.getAll = true
    setStatus("Full scan (getAll) – may freeze a few seconds...")
    state.awaiting = true
    QueryAuctionItems("", nil, nil, 0, false, nil, true, false)
  else
    state.getAll = false
    setStatus("Page scan (getAll on cooldown)...")
    queryPage()
  end
  refresh()
end

local function onScanUpdate()
  local n = processPage()
  if state.getAll then
    finishScan()
    return
  end
  local _, total = GetNumAuctionItems("list")
  local pages = math.ceil((total or 0) / 50)
  setStatus(string.format("Scanning page %d/%d – %d deals",
    state.page + 1, math.max(pages, 1), #state.all))
  state.page = state.page + 1
  if #state.uncached > 0 and not state.getAll then
    -- give the item cache a moment, re-check this page, then continue
    local pageUncached = state.uncached
    state.uncached = {}
    C_Timer.After(0.5, function()
      for _, i in ipairs(pageUncached) do
        local c = evaluate(i); if c then addCandidate(c) end
      end
      if n == 0 or state.page >= pages then finishScan() else queryPage() end
      refresh()
    end)
    return
  end
  if n == 0 or state.page >= pages then finishScan() else queryPage() end
  refresh()
end

-------------------------------------------------------------------- buying
local function findOnPage(c)
  for i = 1, GetNumAuctionItems("list") do
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id =
      GetAuctionItemInfo("list", i)
    if id == c.id and math.max(count or 1, 1) == c.count
       and buyout == c.buyout and owner ~= me then
      return i
    end
  end
end

local function searchTarget()
  local c = state.candidates[1]
  state.target = c
  if not c then refresh(); return end
  c.index = nil
  if not CanSendAuctionQuery() then C_Timer.After(0.3, searchTarget); return end
  state.searching = true
  state.awaiting = true
  QueryAuctionItems(c.name, nil, nil, state.searchPage, false, nil, false, true)
  refresh()
end

local function dropTarget(msg)
  local c = table.remove(state.candidates, 1)
  if c then c.done = true end
  state.target = nil; state.searchPage = 0
  if msg then setStatus(msg) end
  refresh()
end

local function onSearchUpdate()
  local c = state.target
  if not c then state.searching = false; return end
  local idx = findOnPage(c)
  if idx then
    state.searching = false
    c.index = idx
    setStatus(string.format("Ready: %s x%d – click BUY (+%s)",
      c.name, c.count, money(c.profit)))
  else
    local _, total = GetNumAuctionItems("list")
    state.searchPage = state.searchPage + 1
    if state.searchPage < math.min(MAX_PAGES, math.ceil((total or 0) / 50)) then
      searchTarget(); return
    end
    state.searching = false
    dropTarget(c.name .. " is gone – next.")
    searchTarget(); return
  end
  refresh()
end

buyBtn:SetScript("OnClick", function()
  local c = state.target
  if c and c.index then
    -- verify again right before buying
    local idx = findOnPage(c)
    if idx and GetMoney() >= c.buyout then
      PlaceAuctionBid("list", idx, c.buyout)        -- hardware click = allowed
      S.bought[c.id] = (S.bought[c.id] or 0) + c.count
      S.profit = S.profit + c.profit
      dropTarget(string.format("Bought %s x%d. Session profit: %s",
        c.name, c.count, money(S.profit)))
    else
      dropTarget(idx and "Not enough gold." or (c.name .. " is gone."))
    end
    C_Timer.After(0.5, searchTarget)
  else
    state.searchPage = 0
    searchTarget()
  end
end)

skipBtn:SetScript("OnClick", function()
  dropTarget("Skipped."); state.searching = false
end)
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
local missing = {}
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
                     "AUCTION_ITEM_LIST_UPDATE", "MERCHANT_SHOW" }) do
  local valid = not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(e)
  if valid then ev:RegisterEvent(e) else table.insert(missing, e) end
end
if #missing > 0 or not QueryAuctionItems then
  print(string.format("|cffff8000VendorFlip|r: unsupported client. Missing events: %s. QueryAuctionItems=%s C_AuctionHouse=%s",
    #missing > 0 and table.concat(missing, ", ") or "none",
    tostring(QueryAuctionItems ~= nil), tostring(C_AuctionHouse ~= nil)))
end
ev:SetScript("OnEvent", function(_, e)
  if e == "AUCTION_HOUSE_SHOW" then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", AuctionFrame or UIParent, "TOPRIGHT", 0, -12)
    f:Show(); setStatus("Press Scan."); refresh()
  elseif e == "AUCTION_HOUSE_CLOSED" then
    f:Hide(); state.scanning = false; state.searching = false; state.target = nil
  elseif e == "AUCTION_ITEM_LIST_UPDATE" then
    if not state.awaiting then return end   -- event fires repeatedly; handle once per query
    state.awaiting = false
    if state.scanning then onScanUpdate()
    elseif state.searching then onSearchUpdate() end
  elseif e == "MERCHANT_SHOW" then
    sellBought()
  end
end)

print("|cff00ff00VendorFlip|r loaded – open the Auction House to start.")
