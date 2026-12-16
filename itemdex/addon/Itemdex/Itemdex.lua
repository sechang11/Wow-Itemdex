-- Itemdex: buys your shopping list and prices your bags at the auction house.
--
-- Prices and the shopping list come from Data.lua, which the Itemdex website makes (Addon page):
-- addons can't reach the internet. Blizzard only lets an addon buy or post as the direct result of
-- a click or key press, so every purchase and every post here is one click of yours.
--
-- Selling rules (change them with /itemdex):
--   no average price for the item              -> not posted
--   nobody else is selling it                  -> posted at `high`% of the average (150%)
--   someone sells at or under average + `band`% -> not posted
--   everyone else is above that                -> posted `undercut` copper under the cheapest of them

local MAX_AGE = 29 * 24 * 3600  -- Blizzard's API terms: the data may be kept at most 30 days
local ROWS = 12
local DEFAULTS = { high = 150, band = 10, undercut = 1, duration = 2 }
local DURATIONS = { [1] = "12 hours", [2] = "24 hours", [3] = "48 hours" }
local BAGS = { [0] = "Backpack", [1] = "Bag 1", [2] = "Bag 2", [3] = "Bag 3", [4] = "Bag 4" }

local AH = C_AuctionHouse
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
local SORTS = (Enum and Enum.AuctionHouseSortOrder)
  and { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } } or {}

local settings                   -- ItemdexSettings, saved between sessions
local ahOpen = false
local ui = { tab = "buy", page = 1, bag = 0 }
local buy = { offers = {}, pending = nil, searching = 0 }
local sell = { items = {}, confirm = nil }
local frame, info, status, actionButton, scanButton, pageText
local rows, tabButtons, bagButtons = {}, {}, {}

local Refresh  -- defined with the window

-- helpers ---------------------------------------------------------------------------------------

local function Say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cfff0c552Itemdex:|r " .. tostring(msg))
end

local function Money(copper)
  return GetMoneyString(math.max(0, math.floor((copper or 0) + 0.5)), true)
end

local function Data()
  local d = ItemdexData
  if type(d) ~= "table" or (d.generated or 0) == 0 then
    return nil, "No prices yet: download Data.lua from the Itemdex website's Addon page, put it in "
      .. "Interface\\AddOns\\Itemdex and type /reload."
  end
  if time() - d.generated > MAX_AGE then
    return nil, "This Data.lua is over 29 days old. Download a fresh one from the Itemdex website."
  end
  return d
end

local function Age(d)
  local s = math.max(0, time() - d.generated)
  if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
  if s < 172800 then return math.floor(s / 3600 + 0.5) .. " h ago" end
  return math.floor(s / 86400 + 0.5) .. " days ago"
end

-- The random suffix ("of the Tiger") in an item link, as its bonus ID. Links look like
-- item:itemID:enchant:gem1:gem2:gem3:gem4:suffixID:uniqueID:level:spec:modifiers:context:numBonusIDs:bonusIDs...
local function SuffixOf(link)
  local d = ItemdexData
  local s = type(link) == "string" and link:match("item:([%-%d:]+)")
  if not s or type(d) ~= "table" or type(d.suffixes) ~= "table" then return nil end
  local f = { strsplit(":", s) }
  for i = 14, 13 + (tonumber(f[13]) or 0) do
    local id = tonumber(f[i])
    if id and d.suffixes[id] then return id end
  end
  return nil
end

local function Key(itemID, suffix)
  return suffix and (itemID .. ":" .. suffix) or tostring(itemID)
end

local function Average(itemID, suffix)
  local d = Data()
  return d and d.prices and d.prices[Key(itemID, suffix)]
end

local function Spent()
  local d = Data()
  return d and settings.spent[d.generated] or 0
end

-- auction house searches, one at a time --------------------------------------------------------

local search = { queue = {}, job = nil }
local Next

local function Finish(job, result)
  if search.job ~= job then return end
  search.job = nil
  local ok, err = pcall(job.done, result)
  if not ok then Say("error: " .. tostring(err)) end
  if Refresh then Refresh() end
  Next()
end

Next = function()
  if search.job or not ahOpen then return end
  local job = table.remove(search.queue, 1)
  if not job then return end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    table.insert(search.queue, 1, job)  -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY calls Next again
    C_Timer.After(1, Next)
    return
  end
  search.job = job
  local ok, err = pcall(job.send)
  if not ok then
    Say("search failed: " .. tostring(err))
    Finish(job, nil)
    return
  end
  C_Timer.After(10, function() Finish(job, nil) end)  -- no answer in 10 seconds: move on
end

local function Enqueue(job)
  table.insert(search.queue, job)
  Next()
end

local function Browse(name, done)
  Enqueue({ kind = "browse", done = done, send = function()
    AH.SendBrowseQuery({ searchString = name, sorts = {}, filters = {}, itemClassFilters = {} })
  end })
end

local function Search(itemKey, done)
  Enqueue({ kind = "search", key = itemKey, more = 0, done = done, send = function()
    AH.SendSearchQuery(itemKey, SORTS, true)  -- true: your own auctions come back on their own rows
  end })
end

local function SameKey(a, b)
  return type(a) == "table" and type(b) == "table" and a.itemID == b.itemID
    and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
    and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

-- Commodities (stackable goods) come back as price levels, other items as single auctions.
local function CommodityOffers(itemID)
  local out = {}
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice then
      local mine = r.numOwnerItems or 0
      out[#out + 1] = { commodity = true, itemID = itemID, price = r.unitPrice, qty = r.quantity,
                        others = r.quantity - mine }
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

local function ItemOffers(itemKey)
  local out = {}
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    if r and (r.buyoutAmount or 0) > 0 then
      local qty = r.quantity or 1
      out[#out + 1] = { itemID = itemKey.itemID, auctionID = r.auctionID, price = math.floor(r.buyoutAmount / qty),
                        total = r.buyoutAmount, qty = qty, others = r.containsOwnerItem and 0 or qty,
                        link = r.itemLink, suffix = SuffixOf(r.itemLink) }
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

-- buying ---------------------------------------------------------------------------------------

local function Got(entry)
  local got = settings.got[Key(entry.item, entry.suffix) .. "@" .. ((Data() or {}).generated or 0)]
  return got or 0
end

local function AddGot(entry, qty)
  local id = Key(entry.item, entry.suffix) .. "@" .. ((Data() or {}).generated or 0)
  settings.got[id] = (settings.got[id] or 0) + qty
end

local function Wanted(entry)
  if (entry.units or 0) <= 0 then return math.huge end
  return entry.units - Got(entry)
end

-- What to buy for one list entry from one search: commodities as one purchase of the cheapest
-- units at or under the max price, other items auction by auction.
local function Plan(entry, offers)
  local want = Wanted(entry)
  if want <= 0 or not offers then return end
  if offers[1] and offers[1].commodity then
    local qty, total = 0, 0
    for _, o in ipairs(offers) do
      if o.price > entry.max or want <= 0 then break end
      local take = math.min(o.others, want)
      qty, total, want = qty + take, total + take * o.price, want - take
    end
    if qty > 0 then
      table.insert(buy.offers, { commodity = true, entry = entry, itemID = entry.item, qty = qty, total = total,
                                 price = math.floor(total / qty) })
    end
    return
  end
  for _, o in ipairs(offers) do
    -- a listing whose suffix doesn't match (or can't be told) is never bought for a suffix entry
    if o.others > 0 and o.price <= entry.max and o.suffix == entry.suffix and want >= o.qty then
      o.entry = entry
      table.insert(buy.offers, o)
      want = want - o.qty
    end
  end
end

local function SortOffers()
  table.sort(buy.offers, function(a, b)
    if a.entry.index ~= b.entry.index then return a.entry.index < b.entry.index end
    return a.price < b.price
  end)
end

local function ScanList()
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  wipe(buy.offers)
  buy.pending = nil
  buy.searching = 0
  for i, entry in ipairs(d.shopping or {}) do
    entry.index = i
    if Wanted(entry) > 0 then
      buy.searching = buy.searching + 1
      local name = GetItemInfo(entry.item) or (entry.base ~= "" and entry.base) or entry.name
      Browse(name, function(results)
        local found = false
        for _, r in ipairs(results or {}) do
          if r.itemKey and r.itemKey.itemID == entry.item then
            found = true
            buy.searching = buy.searching + 1
            Search(r.itemKey, function(offers)
              Plan(entry, offers)
              SortOffers()
              buy.searching = buy.searching - 1
            end)
          end
        end
        buy.searching = buy.searching - 1
        if not found then Say((entry.name or entry.item) .. ": none on the auction house now.") end
      end)
    end
  end
  if #(d.shopping or {}) == 0 then
    Say("Your shopping list is empty: pick items on the Itemdex website's Addon page.")
  elseif buy.searching == 0 then
    Say("Everything on the list is bought.")
  end
  Refresh()
end

local function Bought(o, cost)
  settings.spent[Data().generated] = Spent() + cost
  AddGot(o.entry, o.qty)
  for i, x in ipairs(buy.offers) do
    if x == o then table.remove(buy.offers, i) break end
  end
  -- drop what the list no longer wants
  for i = #buy.offers, 1, -1 do
    local x = buy.offers[i]
    if Wanted(x.entry) < (x.commodity and 1 or x.qty) then table.remove(buy.offers, i) end
  end
end

local function BuyNext()  -- runs from your click: Blizzard needs one per purchase
  local d, why = Data()
  if not d then return Say(why) end
  local o = buy.pending
  if o then  -- second click on a commodity: confirm the quoted price
    if not o.quote then return Say("Still waiting for the final price...") end
    AH.ConfirmCommoditiesPurchase(o.itemID, o.qty)
    return
  end
  local left = (d.budget or 0) > 0 and (d.budget - Spent()) or math.huge
  while buy.offers[1] and buy.offers[1].total > left do
    Say((buy.offers[1].entry.name or "") .. " skipped: over your budget.")
    table.remove(buy.offers, 1)
  end
  o = buy.offers[1]
  if not o then
    Refresh()
    return Say("Nothing left to buy under your prices" .. (left < math.huge and " and budget." or "."))
  end
  if o.commodity then
    buy.pending = o
    AH.StartCommoditiesPurchase(o.itemID, o.qty)  -- COMMODITY_PRICE_UPDATED brings the final price
  else
    AH.PlaceBid(o.auctionID, o.total)
    Say("Bought " .. (o.link or o.entry.name) .. " for " .. Money(o.total) .. ".")
    Bought(o, o.total)
  end
  Refresh()
end

-- selling --------------------------------------------------------------------------------------

local function Decide(item, offers)
  local avg = Average(item.itemID, item.suffix)
  if not avg then return nil, "no average price yet" end
  local others = {}
  for _, o in ipairs(offers or {}) do
    if o.others > 0 and (o.commodity or o.suffix == item.suffix) then others[#others + 1] = o.price end
  end
  table.sort(others)
  local price, reason
  if #others == 0 then
    price, reason = math.floor(avg * settings.high / 100), "nobody else is selling"
  elseif others[1] <= avg * (100 + settings.band) / 100 then
    return nil, "others sell at or near average (" .. Money(others[1]) .. ")"
  else
    price, reason = others[1] - settings.undercut, "under the cheapest (" .. Money(others[1]) .. ")"
  end
  local vendor = select(11, GetItemInfo(item.itemID))
  if vendor and vendor > 0 and price <= vendor then return nil, "a vendor pays more" end
  return price, reason
end

local function BagItems(bag)
  local out = {}
  for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
    local c = C_Container.GetContainerItemInfo(bag, slot)
    if c and c.itemID and not c.isBound then
      out[#out + 1] = { bag = bag, slot = slot, itemID = c.itemID, count = c.stackCount or 1, link = c.hyperlink,
                        icon = c.iconFileID, suffix = SuffixOf(c.hyperlink), state = "waiting" }
    end
  end
  return out
end

local function ScanBag()
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  sell.items, sell.confirm = BagItems(ui.bag), nil
  local groups = {}
  for _, item in ipairs(sell.items) do
    local ok, key = pcall(AH.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(item.bag, item.slot))
    if ok and key then
      local id = key.itemID .. ":" .. (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0)
      if groups[id] then
        table.insert(groups[id], item)
      else
        groups[id] = { item }
        Search(key, function(offers)
          for _, it in ipairs(groups[id]) do
            if offers then it.price, it.reason = Decide(it, offers) else it.reason = "no answer from the auction house" end
            it.state = "done"
          end
        end)
      end
    else
      item.state, item.reason = "done", "can't go on the auction house"
    end
  end
  ui.page = 1
  Refresh()
end

local function PostArgs(item)
  local loc = ItemLocation:CreateFromBagAndSlot(item.bag, item.slot)
  if not C_Item.DoesItemExist(loc) then return nil end
  local commodity = Enum.ItemCommodityStatus and AH.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity
  return loc, commodity
end

local function PostNext()  -- runs from your click: Blizzard needs one per post
  if not ahOpen then return Say("Open the auction house first.") end
  local item = sell.confirm
  if item then  -- the game asked to confirm this post
    local loc, commodity = PostArgs(item)
    sell.confirm = nil
    if loc and commodity then
      AH.ConfirmPostCommodity(loc, settings.duration, item.count, item.price)
    elseif loc then
      AH.ConfirmPostItem(loc, settings.duration, 1, nil, item.price)
    end
    Refresh()
    return
  end
  for _, it in ipairs(sell.items) do
    if it.price and not it.posted then
      local loc, commodity = PostArgs(it)
      if not loc then
        it.posted, it.reason = true, "moved or gone"
      else
        sell.last = it
        if commodity then
          AH.PostCommodity(loc, settings.duration, it.count, it.price)  -- the whole stack, price each
          it.posted = true
        else
          AH.PostItem(loc, settings.duration, 1, nil, it.price)  -- one at a time
          it.count = it.count - 1
          it.posted = it.count <= 0
        end
        Say("Posted " .. (it.link or it.itemID) .. " at " .. Money(it.price) .. " each.")
        Refresh()
        return
      end
    end
  end
  Say("Nothing left to post in " .. BAGS[ui.bag] .. ".")
  Refresh()
end

-- the window -----------------------------------------------------------------------------------

local function RowText(i)
  if ui.tab == "buy" then
    local o = buy.offers[i]
    if not o then return end
    local name = o.link or o.entry.name or ("Item " .. o.itemID)
    return GetItemIcon(o.itemID or o.entry.item), name,
      o.qty .. " x " .. Money(o.price) .. " = " .. Money(o.total), o.link, o.itemID or o.entry.item
  end
  local it = sell.items[i]
  if not it then return end
  local avg = Average(it.itemID, it.suffix)
  local text
  if it.state ~= "done" then
    text = "|cff9aa3adsearching...|r"
  elseif it.posted then
    text = "|cff53c556posted|r"
  elseif it.price then
    text = "post at " .. Money(it.price) .. " |cff9aa3ad(" .. it.reason .. ")|r"
  else
    text = "|cff9aa3addon't post: " .. (it.reason or "") .. "|r"
  end
  if avg then text = text .. "\n|cff9aa3adaverage " .. Money(avg) .. "|r" end
  return it.icon, (it.count > 1 and (it.count .. " x ") or "") .. (it.link or ("Item " .. it.itemID)), text, it.link, it.itemID
end

Refresh = function()
  if not frame or not frame:IsShown() then return end
  local d, why = Data()
  info:SetText(d and ("Prices for |cffffffff" .. (d.house or "?") .. "|r, made " .. Age(d)) or ("|cffff6060" .. why .. "|r"))
  for name, b in pairs(tabButtons) do
    if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  for bag, b in pairs(bagButtons) do
    b:SetShown(ui.tab == "sell")
    if bag == ui.bag then b:LockHighlight() else b:UnlockHighlight() end
  end
  local total
  if ui.tab == "buy" then
    total = #buy.offers
    scanButton:SetText("Scan list")
    actionButton:SetText(buy.pending and (buy.pending.quote and ("Confirm " .. Money(buy.pending.quote)) or "Waiting...")
      or "Buy next")
    local budget = d and d.budget or 0
    local line = d and (#(d.shopping or {}) .. " on the list") or ""
    if budget > 0 then
      line = line .. "  |  budget " .. Money(budget) .. ", spent " .. Money(Spent()) .. ", left " .. Money(budget - Spent())
    elseif d then
      line = line .. "  |  spent " .. Money(Spent())
    end
    if buy.searching > 0 or #search.queue > 0 then line = line .. "  |  searching..." end
    status:SetText(line)
  else
    total = #sell.items
    scanButton:SetText("Scan bag")
    actionButton:SetText(sell.confirm and "Confirm post" or "Post next")
    status:SetText("Nobody selling: " .. settings.high .. "% of average  |  near average: within "
      .. settings.band .. "%  |  undercut " .. Money(settings.undercut) .. "  |  " .. DURATIONS[settings.duration])
  end
  local pages = math.max(1, math.ceil(total / ROWS))
  ui.page = math.min(ui.page, pages)
  pageText:SetText(ui.page .. " / " .. pages)
  for r = 1, ROWS do
    local row = rows[r]
    local icon, name, detail, link, itemID = RowText((ui.page - 1) * ROWS + r)
    if name then
      row.icon:SetTexture(icon or 134400)
      row.name:SetText(name)
      row.detail:SetText(detail or "")
      row.link, row.itemID = link, itemID
      row:Show()
    else
      row:Hide()
    end
  end
end

local function Button(parent, text, width)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  return b
end

local function MakeWindow()
  frame = CreateFrame("Frame", "ItemdexFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(600, 470)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("HIGH")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetScript("OnShow", function() Refresh() end)
  frame:Hide()
  tinsert(UISpecialFrames, "ItemdexFrame")  -- Escape closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Itemdex")

  info = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  info:SetPoint("TOPLEFT", 14, -32)
  info:SetPoint("TOPRIGHT", -14, -32)
  info:SetJustifyH("LEFT")

  local x = 12
  for _, t in ipairs({ { "buy", "Buy" }, { "sell", "Sell" } }) do
    local b = Button(frame, t[2], 70)
    b:SetPoint("TOPLEFT", x, -50)
    b:SetScript("OnClick", function()
      ui.tab, ui.page = t[1], 1
      Refresh()
    end)
    tabButtons[t[1]] = b
    x = x + 74
  end
  x = x + 10
  for bag = 0, 4 do
    local b = Button(frame, BAGS[bag], bag == 0 and 74 or 52)
    b:SetPoint("TOPLEFT", x, -50)
    b:SetScript("OnClick", function()
      ui.bag = bag
      ScanBag()
    end)
    bagButtons[bag] = b
    x = x + (bag == 0 and 78 or 56)
  end

  scanButton = Button(frame, "Scan list", 90)
  scanButton:SetPoint("TOPRIGHT", -12, -50)
  scanButton:SetScript("OnClick", function()
    if ui.tab == "buy" then ScanList() else ScanBag() end
  end)

  for r = 1, ROWS do
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(572, 26)
    row:SetPoint("TOPLEFT", 14, -78 - (r - 1) * 28)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 0, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(236)
    row.name:SetJustifyH("LEFT")
    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.detail:SetPoint("RIGHT", 0, 0)
    row.detail:SetWidth(300)
    row.detail:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self.link then GameTooltip:SetHyperlink(self.link) elseif self.itemID then GameTooltip:SetItemByID(self.itemID) end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[r] = row
  end

  local prev = Button(frame, "<", 28)
  prev:SetPoint("BOTTOMLEFT", 12, 34)
  prev:SetScript("OnClick", function()
    ui.page = math.max(1, ui.page - 1)
    Refresh()
  end)
  pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pageText:SetPoint("LEFT", prev, "RIGHT", 8, 0)
  local nextPage = Button(frame, ">", 28)
  nextPage:SetPoint("LEFT", pageText, "RIGHT", 8, 0)
  nextPage:SetScript("OnClick", function()
    ui.page = ui.page + 1
    Refresh()
  end)

  actionButton = Button(frame, "Buy next", 160)
  actionButton:SetPoint("BOTTOMRIGHT", -12, 32)
  actionButton:SetScript("OnClick", function()
    if ui.tab == "buy" then BuyNext() else PostNext() end
  end)

  status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  status:SetPoint("BOTTOMLEFT", 14, 12)
  status:SetPoint("BOTTOMRIGHT", -14, 12)
  status:SetJustifyH("LEFT")
end

-- events and the slash command -----------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

handlers.ADDON_LOADED = function(name)
  if name ~= "Itemdex" then return end
  ItemdexSettings = ItemdexSettings or {}
  settings = ItemdexSettings
  for k, v in pairs(DEFAULTS) do
    if settings[k] == nil then settings[k] = v end
  end
  settings.spent = settings.spent or {}
  settings.got = settings.got or {}
  MakeWindow()
end

handlers.AUCTION_HOUSE_SHOW = function()
  ahOpen = true
  if AuctionHouseFrame then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 6, 0)
  end
  frame:Show()
  Next()
end

handlers.AUCTION_HOUSE_CLOSED = function()
  ahOpen = false
  wipe(search.queue)
  search.job = nil
  buy.pending, buy.searching = nil, 0
  frame:Hide()
end

handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function() Next() end

handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function()
  local job = search.job
  if job and job.kind == "browse" then Finish(job, AH.GetBrowseResults()) end
end

handlers.AUCTION_HOUSE_BROWSE_FAILURE = function()
  local job = search.job
  if job and job.kind == "browse" then Finish(job, nil) end
end

handlers.COMMODITY_SEARCH_RESULTS_UPDATED = function(itemID)
  local job = search.job
  if not (job and job.kind == "search" and job.key.itemID == itemID) then return end
  if AH.HasFullCommoditySearchResults and not AH.HasFullCommoditySearchResults(itemID) and job.more < 3 then
    job.more = job.more + 1
    AH.RequestMoreCommoditySearchResults(itemID)
    return
  end
  Finish(job, CommodityOffers(itemID))
end

handlers.ITEM_SEARCH_RESULTS_UPDATED = function(itemKey)
  local job = search.job
  if not (job and job.kind == "search" and SameKey(job.key, itemKey)) then return end
  if AH.HasFullItemSearchResults and not AH.HasFullItemSearchResults(itemKey) and job.more < 3 then
    job.more = job.more + 1
    AH.RequestMoreItemSearchResults(itemKey)
    return
  end
  Finish(job, ItemOffers(itemKey))
end

handlers.COMMODITY_PRICE_UPDATED = function(unitPrice, totalPrice)
  local o = buy.pending
  if not o then return end
  if totalPrice > o.total * 1.02 or unitPrice > o.entry.max then
    AH.CancelCommoditiesPurchase()
    buy.pending = nil
    table.remove(buy.offers, 1)
    Say((o.entry.name or "") .. ": the price went up to " .. Money(totalPrice) .. ". Skipped; scan again to re-check.")
  else
    o.quote = totalPrice
  end
  Refresh()
end

handlers.COMMODITY_PRICE_UNAVAILABLE = function()
  if buy.pending then
    Say((buy.pending.entry.name or "") .. " is gone. Skipped.")
    table.remove(buy.offers, 1)
    buy.pending = nil
    Refresh()
  end
end

handlers.COMMODITY_PURCHASE_SUCCEEDED = function()
  local o = buy.pending
  if not o then return end
  Say("Bought " .. o.qty .. " x " .. (o.entry.name or "") .. " for " .. Money(o.quote or o.total) .. ".")
  buy.pending = nil
  Bought(o, o.quote or o.total)
  Refresh()
end

handlers.COMMODITY_PURCHASE_FAILED = function()
  if buy.pending then
    Say("That purchase didn't go through. Scan again to re-check prices.")
    buy.pending = nil
    Refresh()
  end
end

handlers.AUCTION_HOUSE_POST_WARNING = function()
  if sell.last then
    sell.last.posted = false
    sell.confirm = sell.last
    Say("The game asks you to confirm that post: click Confirm post.")
    Refresh()
  end
end

handlers.AUCTION_HOUSE_POST_ERROR = function()
  Say("The auction house didn't accept that post.")
end

handlers.BAG_UPDATE_DELAYED = function()
  if ui.tab == "sell" then Refresh() end
end

events:SetScript("OnEvent", function(_, event, ...)
  local ok, err = pcall(handlers[event], ...)
  if not ok then Say(event .. ": " .. tostring(err)) end
end)
for event in pairs(handlers) do
  pcall(events.RegisterEvent, events, event)  -- an event this game version doesn't have is skipped
end

SLASH_ITEMDEX1 = "/itemdex"
SlashCmdList.ITEMDEX = function(msg)
  local cmd, value = (msg or ""):lower():match("^(%S*)%s*(%S*)")
  local n = tonumber(value)
  if cmd == "" then
    frame:SetShown(not frame:IsShown())
  elseif cmd == "high" and n and n > 100 then
    settings.high = math.floor(n)
    Say("Nobody else selling: post at " .. settings.high .. "% of the average.")
  elseif cmd == "band" and n and n >= 0 then
    settings.band = n
    Say("Don't post when someone sells within " .. n .. "% above the average or cheaper.")
  elseif cmd == "undercut" and n and n >= 1 then
    settings.undercut = math.floor(n)
    Say("Undercut by " .. Money(settings.undercut) .. ".")
  elseif cmd == "duration" and (value == "12" or value == "24" or value == "48") then
    settings.duration = ({ ["12"] = 1, ["24"] = 2, ["48"] = 3 })[value]
    Say("Auctions last " .. DURATIONS[settings.duration] .. ".")
  elseif cmd == "reset" then
    wipe(settings.spent)
    wipe(settings.got)
    Say("Spending and bought counts reset.")
  else
    Say("/itemdex opens the window. Settings: /itemdex high 150 (percent of average when nobody else sells), "
      .. "/itemdex band 10 (percent above average that still counts as average), /itemdex undercut 1 (copper), "
      .. "/itemdex duration 12|24|48, /itemdex reset (forget what you bought from this list).")
  end
  if Refresh then Refresh() end
end
