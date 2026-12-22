-- Itemdex: buys your shopping list and posts your bags at the auction house.
--
-- Data.lua, made by the Itemdex website (Addon page), holds average prices, your shopping list and
-- an optional sell plan: addons can't reach the internet. Itemdex Sync, a program for your PC, puts
-- a new one in this folder after every hourly snapshot; the game reads it on /reload, so the window
-- says when newer prices are in and its Refresh button does that. Blizzard only lets an addon buy or post
-- as the direct result of a click, so every purchase and every post here is one click of yours (or one
-- press of a key you bind to it: Options, Keybindings, AddOns, Itemdex), and one click makes at most one
-- buy or post call. Searching the auction house runs on its own; buying and posting never do.
-- HOW-TO.txt (in this folder) explains every button.
-- A file from Itemdex Sync carries every ready-made list (and your own, sent from the website): the
-- List button on the Buy tab picks the one to buy from. The Sell tab lists your bags, all of them or
-- one (the bag buttons under the list); Post puts up the ticked lines shown, one per click.
-- For the website's Your bags page it also keeps, in its saved file, each character's bags
-- (SaveBags) and auctions: what it posted, and what the auction house's mail said became of it
-- (ReadMail, when you open your mailbox).
--
-- One button (or key) does it all, one thing per press: it lists what's ticked in your bags, then buys
-- down the list, with all your gold but what you keep back for deposits (`keep`), until you have
-- `limit` things to sell.
--
-- What it asks (FastPrice): as much as buyers are likely to pay. A bit under its usual price, or half more
-- than that price when it sells fast and few are up. 1c under a cheaper seller, unless they ask so little that
-- they'll be bought anyway. Came back unsold? That's mostly someone undercutting you, or luck: the same again, until
-- the third time. Never under what a vendor pays, nor, until then, under what Itemdex paid. What a vendor pays
-- nearly as much for goes to a vendor (it says so, there too). The +10% and -10% buttons put your own touch on it,
-- item by item. Every auction is noted down with what its price was based on (RecordPost): the website's Your bags
-- page works out from that whether this works.
-- Until 3.0 it held out for 150% whatever the item, and held back
-- whatever others sold near the average: bags filled up. /itemdex patient on brings that back:
--
-- Patient selling rules, in order (change the numbers with /itemdex):
--   the sell plan has a price for it            -> that price, or `undercut` under a cheaper seller,
--   (patient or not)                               never under the plan's floor
--   no average price for the item               -> for random-suffix gear, the average of similar gear
--                                                  (same suffix stats, slot, type, quality and item
--                                                  level, so exactly the same added stats, and a
--                                                  required level the same or up to 3 lower: never
--                                                  higher, which not every buyer can wear); without
--                                                  one, not posted, but Post anyway offers a rough
--                                                  guess: `high`% of the average of gear with the
--                                                  same suffix up to 3 levels lower (Guess)
--   nobody else lists this item                 -> posted at `high`% of the average (150%)
--   others list it at or under average + `band`% -> not posted
--   all of them are above that                  -> posted `undercut` copper under the cheapest of them
--   either way, similar gear listed above
--   average + `band`% and under that price      -> `undercut` copper under it instead; similar gear at
--                                                  or under the band neither holds it back nor lowers it
-- Never at a price that earns less than a vendor pays, or than Itemdex paid, after the cut.
-- On the Sell tab a check mark means Itemdex posts the line, an X that it holds it back; hovering a
-- line shows why and what it was compared with. A ticked line it won't post comes up after the
-- rest, for you to post anyway (just under the cheapest, or at its average) or skip. Clicking a
-- line makes it the next one, X or not: your call, one click as always.

local ADDON = ...
local DATA_VERSION = 2            -- the newest Data.lua this addon reads; version 1 files still work
local MAX_AGE = 29 * 24 * 3600    -- Blizzard's API terms: the data may be kept at most 30 days
local WIDTH, HEIGHT = 404, 620    -- at first: 12 lines a page, next to the auction house on a 1365 x 768 screen
local MIN_HEIGHT = 500            -- the smallest it gets (8 lines); drag its corner for more lines a page
local MAX_WIDTH, MAX_HEIGHT = 900, 1600
local ROW_H, ROW_TOP = 30, -104
local BOTTOM = 156                -- under the list: the page and bag buttons, what's next, Buy/Post, the message
local DEFAULTS = { high = 150, band = 10, undercut = 1, duration = 3, autoscan = true, gear = false, sort = "ready",
                   patient = false, keep = 30000, limit = 40 }  -- keep: copper; limit: things to sell at once; duration 3: 24 h
local LIMITS = { high = { 101, 500 }, band = { 0, 100 }, undercut = { 1, 10000 }, keep = { 0, 10 ^ 9 }, limit = { 1, 500 } }
local FAST = { start = 0.95,         -- the price to ask: this much of the usual one...
               buyers = 2, scarce = 1.5,  -- ...or this much, with so many buyers a day for each one up, yours too
               over = 1.10,          -- ...or, for things that stack, this much: buyers always take the cheapest
               bargain = 0.8,        -- who asks under this much of it gets bought anyway: no need to go under them
               tries = 3, drop = 0.75,  -- came back unsold this often: time to let it go, for this much of that each time
               vendor = 0.6, slow = 0.3, stack = 0.8,  -- a vendor who pays this much of the usual price is the better
                                     -- deal: for gear, for gear that sells less than once a day, for things that stack
               pause = 1.5,          -- seconds the button rests when it goes from selling to buying, or back
               keeps = { 0, 1, 3, 5, 10, 20, 50, 100 },           -- the Keep button's choices, in gold
               limits = { 10, 20, 30, 40, 60, 80, 100, 150 } }    -- the Limit button's
local My = {}                     -- what you have: gold to spend, things to sell already (helpers)
local WAIT = 10                   -- seconds to wait for the auction house to answer
local STALE = 600                 -- a sell price older than this is checked again before posting
local MORE_PAGES = 3              -- extra pages of results to ask for when an item is busy
local QUOTE_JUMP = 1.05           -- like the game's own buy dialog: refuse a final price 5% over the preview
local SELL_CLASSES = { [0] = true, [7] = true }  -- consumables and trade goods are ticked to sell by default
local LOG_MAX = 1000
local COST_DAYS = 30               -- what Itemdex paid for an item in this many days: never post under it
local LEDGER_DAYS = 30             -- your auctions (posted, sold, back) are kept this long, for the website
local MAIL_DAYS = 30               -- the auction house's mail stays this long: when it came, from its days left
local POST_GAP = 2                 -- seconds Post waits after each post: the auction house refuses posts too fast
local POST_BACKOFF = 30            -- after a refusal the wait doubles, up to this, for the rest of the visit
local SIMILAR_LEVELS = 3           -- similar gear: required levels this far under the item's own, never above
local SIMILAR_VERSION = 2          -- the website's similar table this addon reads (Data.lua's similar_v)
local SIMILAR_FRESH = 12 * 3600    -- the website's listings of similar gear count this long after its snapshot
local STOCK_DAYS = 14              -- an hourly list counts what you bought in this many days and haven't sold
local SYNC_LAG = 240               -- Itemdex Sync has a snapshot's prices in the folder about this long after it's due
local GEAR_CLASSES = { [2] = true, [4] = true }  -- weapons and armor: ticked by default after /itemdex gear on
local GREY, GREEN, RED = "|cff9aa3ad", "|cff53c556", "|cffff6060"
-- the Sell tab's marks: Itemdex posts it, holds it back, or is still checking its price
local MARK_YES = "Interface\\RaidFrame\\ReadyCheck-Ready"
local MARK_NO = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local MARK_WAIT = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local SORTS = { ready = "Sort: ready", bag = "Sort: bags" }
local BAGS = 5                    -- bag numbers 0 (the backpack) to 5 (a reagent bag)

local AH = C_AuctionHouse
local SORT = (Enum and Enum.AuctionHouseSortOrder) or {}
local BROWSE_SORTS = { { sortOrder = SORT.Price or 0, reverseSort = false }, { sortOrder = SORT.Name or 1, reverseSort = false } }
local ITEM_SORTS = { { sortOrder = SORT.Buyout or 4, reverseSort = false }, { sortOrder = SORT.Bid or 3, reverseSort = false } }
local FILTER = (Enum and Enum.AuctionHouseFilter) or {}
local QUALITIES = {}  -- every quality, as the game's own search sends by default
for _, name in ipairs({ "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality",
                        "LegendaryQuality", "ArtifactQuality" }) do
  if FILTER[name] then QUALITIES[#QUALITIES + 1] = FILTER[name] end
end
local COMMODITY = (Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Commodity) or 2
local NOT_ENOUGH_MONEY = (Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.NotEnoughMoney) or 0
local IS_BUSY = (Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.IsBusy) or 7

local settings                    -- ItemdexSettings: the game saves it on /reload and logout
local ahOpen = false
local ui = { tab = "buy", page = 1, message = "", rows = 8 }
local visit = { spent = 0, bought = 0, posted = 0 }       -- this visit to the auction house
local buy = { offers = {}, notes = {}, total = 0, done = 0, unsold = {} } -- state, pending, recent, token
local sell = { rows = {}, scanned = false, gap = POST_GAP, readyAt = 0, bagList = {} } -- state, pending, token, chosen
local frame, ahButton
local w = {}                      -- the window's parts
local Refresh                     -- defined with the window

-- helpers ---------------------------------------------------------------------------------------
-- helpers: what later sections use is declared here; the rest lives in the do ... end below. WoW's Lua
-- allows a file's main body 200 local variables alive at once, and a block's go when it ends.
local Say, Print, Money, Clamp, Count, Data, Since, Age
local Newer, SuffixOf, Key, Average, Target, Similar, Guess, ItemName
local Icon, DurationLabel, DurationHours, PostPrice, VendorFloor, CostFloor, NOTHING, Lists
local Picked, ListID, SpentID, Spent, Budget, Left, GotKey, Unsold
local Wanted, Log, Who, RecordPost, PruneLedger, ReadMail, NewToken, ErrorText
do  -- helpers

function Say(msg, quiet)
  ui.message = msg
  if w.message then w.message:SetText(msg) end
  if not quiet then DEFAULT_CHAT_FRAME:AddMessage("|cfff0c552Itemdex:|r " .. msg) end
end

function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cfff0c552Itemdex:|r " .. msg)
end

function Money(copper)
  copper = math.floor((tonumber(copper) or 0) + 0.5)
  return GetMoneyString(math.max(0, copper), true)
end

function Clamp(n, lo, hi)
  return math.max(lo, math.min(hi, n))
end

function Count(n)
  return (n and n > 1) and (n .. " x ") or ""
end

function Data()
  local d = ItemdexData
  if type(d) ~= "table" or (tonumber(d.generated) or 0) <= 0 then
    return nil, "No prices yet. Run Itemdex Sync on your PC (from the Itemdex website's Addon page) and type /reload. Or "
      .. "download Data.lua there, put it in the Itemdex addon folder (replacing the one there), then type /reload."
  end
  if (tonumber(d.version) or 1) > DATA_VERSION then
    return nil, "This Data.lua is newer than your Itemdex addon. Download the addon again from the website."
  end
  if time() - d.generated > MAX_AGE then
    return nil, "This Data.lua is over 29 days old, so Itemdex won't use it. Download a fresh one from the website."
  end
  return d
end

function Since(t)
  local s = math.max(0, time() - (tonumber(t) or 0))
  if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
  if s < 172800 then return math.floor(s / 3600 + 0.5) .. " h ago" end
  return math.floor(s / 86400 + 0.5) .. " days ago"
end

function Age(d)
  return Since(d.generated)
end

-- With Itemdex Sync running on the PC, the next snapshot's prices are in the folder by now: a
-- /reload loads them.
function Newer(d)
  if not (d and d.sync) then return false end
  return time() >= (tonumber(d.due) or (tonumber(d.listed) or 0) + 3600) + SYNC_LAG
end

-- The auction house keeps this share of every sale (Data.lua says; older files don't).
local function Cut(d)
  local c = tonumber(d and d.cut)
  if c and c >= 0 and c < 1 then return c end
  return (d and type(d.house) == "string" and d.house:find("Blackwater")) and 0.15 or 0.05
end

-- The random suffix ("of the Tiger") in an item link, as its bonus ID. Links look like
-- item:itemID:enchant:gem1:gem2:gem3:gem4:suffixID:uniqueID:level:spec:modifiers:context:numBonusIDs:bonusIDs...
function SuffixOf(link)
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

function Key(itemID, suffix)
  return suffix and (itemID .. ":" .. suffix) or tostring(itemID)
end

function Average(itemID, suffix)
  local d = Data()
  local p = d and type(d.prices) == "table" and tonumber(d.prices[Key(itemID, suffix)])
  return (p and p > 0) and p or nil
end

-- The sell plan's price for an item (Data.lua version 2), if it has one.
function Target(itemID, suffix)
  local d = Data()
  local t = d and type(d.targets) == "table" and d.targets[Key(itemID, suffix)]
  if type(t) == "table" and (tonumber(t.price) or 0) >= 1 then return t end
  return nil
end

-- Random-suffix gear like this item, from the website (Data.lua's similar table): a suffix adding
-- the same stats with the same shares of the item's stat budget (not just the same name: "of the
-- Eagle" comes in six sizes), the same slot, armor or weapon type and quality, and the same item
-- level. The game works a suffix's numbers out from the item's level, quality and slot, so these
-- add exactly the same stats: a point more of a stat can be the upgrade someone shops for. Returns
-- the group's gear by item level, then required level, the item's own required level and its item
-- level; or nil and "old" when Data.lua is older than this addon's way of grouping.
local function SimilarGroup(row)
  local d = Data()
  if not d or type(d.similar) ~= "table" or row.commodity or not row.suffix then return nil end
  if (tonumber(d.similar_v) or 1) < SIMILAR_VERSION then return nil, "old" end
  local stats = (type(d.same_stats) == "table" and tonumber(d.same_stats[row.suffix])) or row.suffix
  local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(row.itemID)
  local _, _, quality, itemLevel, minLevel = C_Item.GetItemInfo(row.itemID)
  if not (equipLoc and equipLoc ~= "" and classID and subclassID and quality and itemLevel and minLevel) then
    return nil
  end
  if equipLoc == "INVTYPE_ROBE" then equipLoc = "INVTYPE_CHEST" end
  local group = d.similar[classID .. ":" .. subclassID .. ":" .. equipLoc .. ":" .. quality .. ":" .. stats]
  if type(group) ~= "table" then return nil end
  return group, minLevel, itemLevel
end

-- What similar gear goes for: the average of its items from SIMILAR_LEVELS required levels under the
-- item's own up to its own (each level's average weighted by how many items it has), and the
-- cheapest one the website saw listed, if its snapshot is recent (it may have sold since). Higher
-- levels don't count: not everyone who can wear this item can wear those. The website's listings of
-- this very item don't count either: the scan sees those, fresh, without your own. nil when the
-- website knows nothing similar, with "old" when Data.lua is older than the addon.
function Similar(row)
  local group, level, itemLevel = SimilarGroup(row)
  if not group then return nil, level end
  local levels = group[itemLevel]
  if type(levels) ~= "table" then return nil end
  local listed = tonumber(Data().listed) or 0
  local own = Key(row.itemID, row.suffix)
  local s = { n = 0, sum = 0, listed = listed, fresh = time() - listed < SIMILAR_FRESH,
              from = math.max(0, level - SIMILAR_LEVELS), to = level, itemLevel = itemLevel }
  for l = s.from, s.to do
    local c = levels[l]
    if type(c) == "table" then
      local n, avg = tonumber(c.n) or 0, tonumber(c.avg)
      local low, name = tonumber(c.low), c.name or c.key
      if c.key == own then low, name = tonumber(c.low2), c.name2 or c.key2 end  -- the next cheapest, another item
      if n > 0 and avg then s.n, s.sum = s.n + n, s.sum + avg * n end
      if s.fresh and low and low > 0 and (not s.low or low < s.low) then
        s.low, s.lowName = low, tostring(name or "?")
      end
    end
  end
  if s.n > 0 then s.avg = math.floor(s.sum / s.n + 0.5) end
  if not s.avg and not s.low then return nil end
  return s
end

-- A rough guess at what random-suffix gear goes for when it has no average of its own and nothing
-- adds exactly the same stats: the average of gear with the same suffix stats, slot, armor or
-- weapon type and quality, at any item level, that asks for its required level or up to
-- SIMILAR_LEVELS lower (each level's average weighted by how many items it has). That gear mostly
-- adds the same stats or a point less, so its average is a floor to ask above, not a match: it only
-- ever sets a Post anyway price, never what Itemdex posts on its own. Returns the average and how
-- many items it's over, or nil.
function Guess(row)
  local group, level = SimilarGroup(row)
  if not group then return nil end
  local n, sum = 0, 0
  for _, levels in pairs(group) do
    if type(levels) == "table" then
      for l = math.max(0, level - SIMILAR_LEVELS), level do
        local c = levels[l]
        if type(c) == "table" then
          local cn, avg = tonumber(c.n) or 0, tonumber(c.avg)
          if cn > 0 and avg then n, sum = n + cn, sum + avg * cn end
        end
      end
    end
  end
  if n == 0 then return nil end
  return math.floor(sum / n + 0.5), n
end

function ItemName(itemID, fallback)
  return C_Item.GetItemNameByID(itemID) or fallback or ("item " .. tostring(itemID))
end

function Icon(itemID)
  return C_Item.GetItemIconByID(itemID) or 134400
end

-- Auction lengths are the game's own: 2, 8 or 24 hours on WoW: Forever.
function DurationLabel(i)
  local labels = { AUCTION_DURATION_ONE, AUCTION_DURATION_TWO, AUCTION_DURATION_THREE }
  return labels[i] or ("duration " .. tostring(i))
end

function DurationHours(i)
  return tonumber(tostring(DurationLabel(i)):match("%d+"))
end

-- A price the auction house takes: whole copper, or whole silver where copper isn't allowed.
function PostPrice(p)
  p = math.floor(p)
  if AH.SupportsCopperValues and not AH.SupportsCopperValues() then p = math.floor(p / 100) * 100 end
  return p
end

-- What a vendor pays for one (0: nothing, or the game doesn't know the item yet).
function My.VendorPays(itemID)
  return tonumber((select(11, C_Item.GetItemInfo(itemID)))) or 0
end

-- The lowest price each that still earns what a vendor pays, after the auction house's cut.
function VendorFloor(itemID)
  local vendor = My.VendorPays(itemID)
  if vendor <= 0 then return 1 end
  return math.max(1, math.ceil(vendor / (1 - Cut(Data())) - 1e-6))
end

-- What Itemdex paid for one, on average over the last COST_DAYS days (nil if it bought none).
function My.Paid(key)
  local units, copper, since = 0, 0, time() - COST_DAYS * 86400
  for _, e in ipairs(settings.log or {}) do
    if e.kind == "buy" and e.key == key and (tonumber(e.t) or 0) >= since and (tonumber(e.qty) or 0) > 0 then
      units, copper = units + e.qty, copper + (tonumber(e.total) or 0)
    end
  end
  return units > 0 and copper / units or nil
end

-- The lowest price each that gets that back after the cut: posting under it loses gold.
function CostFloor(key)
  local paid = My.Paid(key)
  return paid and math.ceil(paid / (1 - Cut(Data())) - 1e-6) or nil
end

-- What was bought from a list has to outlive its file: Itemdex Sync brings a new one every hour. So
-- it's kept by the list's own id when it has one (yours, sent from the website), else by the snapshot
-- a synced list was made from (fetched twice, it's the same list), else by the file.
NOTHING = { key = "none", name = "Nothing to buy", text = "Buy nothing: the Sell tab still works.", shopping = {} }

-- The lists the Buy tab can buy from. A file from Itemdex Sync carries every ready-made one and your
-- own (Data.lua's baskets) so you can switch in the game; other files have one.
function Lists(d)
  if not d then return {} end
  if type(d.baskets) ~= "table" or #d.baskets == 0 then
    return { { key = "file", name = type(d.basket) == "string" and d.basket or "Your list", budget = d.budget,
               daily = d.daily, list = d.list, shopping = type(d.shopping) == "table" and d.shopping or {} } }
  end
  local out = { NOTHING }
  for _, b in ipairs(d.baskets) do
    if type(b) == "table" and type(b.key) == "string" and type(b.shopping) == "table" then out[#out + 1] = b end
  end
  return out
end

-- The list in use: the one you picked in the game, until you pick another in Itemdex Sync (the file's
-- pick changes); else the one picked there.
function Picked(d)
  local lists = Lists(d)
  local pick = d and type(d.pick) == "string" and d.pick or "none"
  local want = (settings.basket and settings.basketFrom == pick) and settings.basket or pick
  for _, l in ipairs(lists) do
    if l.key == want then return l end
  end
  for _, l in ipairs(lists) do
    if l.key == pick then return l end
  end
  return lists[1]
end

function ListID()
  local d = Data()
  if not d then return nil end
  return tonumber(Picked(d).list) or (d.sync and tonumber(d.listed)) or d.generated
end

-- What was spent is kept the same way, but a synced list's budget is a day's (Data.lua's daily): then
-- it's kept by your day, whose midnight this is.
function SpentID()
  local d = Data()
  if not (d and Picked(d).daily) then return ListID() end
  local t = date("*t")
  t.hour, t.min, t.sec = 0, 0, 0
  return time(t)
end

function Spent()
  local id = SpentID()
  return id and settings.spent[id] or 0
end

function Budget()
  local d = Data()
  return d and math.max(0, tonumber(Picked(d).budget) or 0) or 0
end

-- What's left of the budget (no budget: no cap).
function Left()
  local budget = Budget()
  if budget <= 0 then return math.huge end
  return math.max(0, budget - Spent())
end

function GotKey(entry)
  return Key(entry.item, entry.suffix) .. "@" .. tostring(ListID() or 0)
end

-- An item's name as a link gives it, suffix and all.
local function LinkName(link)
  return type(link) == "string" and link:match("%[(.-)%]") or nil
end

-- How many of a list entry Itemdex bought in the last STOCK_DAYS days that you haven't sold: what the
-- log says it bought, less what the auction house's mail says sold (any of your characters' sales: one
-- may buy and another sell). What you used or sold to a vendor counts until it's that old. Worked out
-- once per scan, purchase or mailbox visit (buy.unsold is emptied then).
function Unsold(entry)
  local key, since = Key(entry.item, entry.suffix), time() - STOCK_DAYS * 86400
  local n = buy.unsold[key]
  if n then return n end
  n = 0
  for _, e in ipairs(settings.log or {}) do
    if e.kind == "buy" and e.key == key and (tonumber(e.t) or 0) >= since then n = n + (tonumber(e.qty) or 0) end
  end
  if n > 0 then
    for _, l in pairs(type(settings.auctions) == "table" and settings.auctions or {}) do
      for _, a in ipairs(type(l) == "table" and type(l.list) == "table" and l.list or {}) do
        if (tonumber(a.sold) or 0) > 0 and (tonumber(a.t) or 0) >= since
          and (a.name == entry.name or (a.id and Key(a.id, SuffixOf(a.link)) == key)) then
          n = n - a.sold
        end
      end
    end
  end
  buy.unsold[key] = math.max(0, n)
  return buy.unsold[key]
end

-- How many more of a list entry to buy. No count means none: Itemdex never buys without a limit. A
-- synced list also says the most worth having at once (`hold`): with that many unsold it wants no more.
function Wanted(entry)
  local units = math.floor(tonumber(entry.units) or 0)
  if units <= 0 then return 0 end
  units = units - (settings.got[GotKey(entry)] or 0)
  local hold = tonumber(entry.hold) or 0
  if hold > 0 then units = math.min(units, hold - Unsold(entry)) end
  return math.max(0, units)
end

-- A record of what was bought and posted, for your notes (saved with the settings).
function Log(kind, name, key, qty, each, total)
  local d = Data()
  local log = settings.log
  log[#log + 1] = { t = time(), kind = kind, house = d and d.house, list = d and d.generated, name = name,
                    key = key, qty = qty, each = math.floor(each + 0.5), total = math.floor(total + 0.5) }
  while #log > LOG_MAX do table.remove(log, 1) end
end

-- Your auctions, for the website's Your bags page, which reads this addon's saved file: each one
-- Itemdex posts, and what the auction house's mail says became of it ("Auction successful": what it
-- sold for and what came to you after the cut; "Auction expired" or "Auction canceled": it came
-- back). The mail is read when you open your mailbox. One list per character, kept LEDGER_DAYS.
-- Nobody else's name is kept, not even a buyer's.
function Who()
  return tostring(UnitName("player") or "?") .. " - " .. tostring(GetRealmName() or "")
end

local function Ledger()
  if type(settings.auctions) ~= "table" then settings.auctions = {} end
  local l = settings.auctions[Who()]
  if type(l) ~= "table" then
    l = {}
    settings.auctions[Who()] = l
  end
  if type(l.list) ~= "table" then l.list = {} end
  if type(l.mail) ~= "table" then l.mail = {} end  -- mail already counted -> when it goes
  return l
end

-- The gold Itemdex may spend: all but what you keep back for the auction house's deposits.
function My.Purse()
  return math.max(0, GetMoney() - settings.keep)
end

-- Things waiting in your mailbox: as many as your last visit showed, and what was bought since.
function My.Waiting()
  return type(settings.waiting) == "table" and tonumber(settings.waiting[Who()]) or 0
end

function My.SetWaiting(n)
  if type(settings.waiting) ~= "table" then settings.waiting = {} end
  settings.waiting[Who()] = n
end

-- Your auctions still up, by Itemdex's own record: used until the auction house says (My.auctions).
local function Up()
  local n, now = 0, time()
  for _, a in ipairs(Ledger().list) do
    if not a.outside and not a.expired and not a.canceled and (tonumber(a.sold) or 0) < (tonumber(a.qty) or 1)
      and now < (tonumber(a.t) or 0) + (tonumber(a.hours) or 24) * 3600 then
      n = n + 1
    end
  end
  return n
end

-- Everything you have to sell already: auctions up, what's ticked in your bags, what's in your mailbox.
function My.Stock()
  local n = (My.auctions or Up()) + My.Waiting()
  for _, row in ipairs(sell.rows) do
    if row.checked and (row.state == "searching" or row.state == "skipped"
        or (row.state == "ready" and (row.price or settings.patient))) then  -- not what a vendor pays more for
      n = n + 1
    end
  end
  return n
end

-- How often this item came back unsold lately, since the last one that sold.
function My.CameBack(key)
  local n, since = 0, time() - STOCK_DAYS * 86400
  for _, a in ipairs(Ledger().list) do  -- in the order they went up
    if a.id and (tonumber(a.t) or 0) >= since and Key(a.id, SuffixOf(a.link)) == key then
      if (tonumber(a.sold) or 0) > 0 then n = 0 elseif a.expired then n = n + 1 end
    end
  end
  return n
end

-- The lowest price the auction house takes at or over n: some only take whole silvers.
function My.Postable(n)
  local p = PostPrice(n)
  return p < n and PostPrice(n + 99) or p
end

-- The website's word on an item (Data.lua): its usual price, and how many sell a day (0: less than one, or a
-- file from before 3.1). The average is what the middle one sold for: bargains go first, so it sits lower.
function My.Worth(itemID, suffix)
  local d = Data()
  return tonumber(type(d.worth) == "table" and d.worth[Key(itemID, suffix)]) or Average(itemID, suffix)
end

function My.Pace(itemID, suffix)
  local d = Data()
  return tonumber(type(d.pace) == "table" and d.pace[Key(itemID, suffix)]) or 0
end

-- Your gold over time, for the website's Your bags page: a point an hour at most, per character.
function My.SaveGold()
  if type(settings) ~= "table" then return end
  if type(settings.gold) ~= "table" then settings.gold = {} end
  local l = settings.gold[Who()]
  if type(l) ~= "table" then
    l = {}
    settings.gold[Who()] = l
  end
  local last = l[#l]
  if type(last) == "table" and time() - (tonumber(last.t) or 0) < 3600 then
    last.c = GetMoney()
  else
    l[#l + 1] = { t = time(), c = GetMoney() }
  end
  while #l > 500 do table.remove(l, 1) end
end

-- What was posted, and what its price was based on, so the results can say which prices sell: `how` it was
-- set (FastPrice's word for it, "plan", "patient", or "anyway": yours), your own touch (`mine`), its usual
-- price, how many others were up and the cheapest of them, how many sell a day, how often it had come back
-- (row.note), and what Itemdex paid for it.
function RecordPost(p)
  local d, row = Data(), p.row
  local n, list, paid = row.note or {}, Ledger().list, My.Paid(row.key)
  list[#list + 1] = { t = time(), id = row.itemID, link = row.link, name = LinkName(row.link) or ItemName(row.itemID),
                      qty = p.qty, each = p.price, hours = DurationHours(p.duration), deposit = p.deposit,
                      house = d and d.house or nil, anyway = p.anyway or nil, rules = settings.rules,
                      how = p.anyway and "anyway" or row.planned and "plan" or n.how or "patient", mine = n.mine,
                      usual = n.usual or My.Worth(row.itemID, row.suffix), up = n.up, low = n.low, pace = n.pace,
                      back = n.back, stack = row.commodity or nil, paid = paid and math.floor(paid + 0.5) or nil }
end

-- Forget auctions posted over LEDGER_DAYS ago, and mail that has gone.
function PruneLedger()
  if type(settings.auctions) ~= "table" then return end
  local now = time()
  for who, l in pairs(settings.auctions) do
    if type(l) ~= "table" then
      settings.auctions[who] = nil
    else
      local keep = {}
      for _, a in ipairs(type(l.list) == "table" and l.list or {}) do
        if type(a) == "table" and (tonumber(a.t) or 0) >= now - LEDGER_DAYS * 86400 then keep[#keep + 1] = a end
      end
      l.list = keep
      if type(l.mail) ~= "table" then l.mail = {} end
      for k, gone in pairs(l.mail) do
        if (tonumber(gone) or 0) < now then l.mail[k] = nil end
      end
    end
  end
end

-- The auction a mail is about: of those with its name still open (not sold out, expired or
-- canceled), one listed at exactly the price a sale brought, else the one posted first. Or a new
-- line, for one posted some other way (the auction house's own Sell tab): that's yours too.
local function MailAuction(name, count, total, when)
  local list, first = Ledger().list, nil
  for _, a in ipairs(list) do
    if a.name == name and not a.expired and not a.canceled and (tonumber(a.sold) or 0) < (tonumber(a.qty) or 1) then
      if total and count and count > 0 and tonumber(a.each) and a.each * count == total then return a end
      first = first or a
    end
  end
  if first then return first end
  local a = { t = when, name = name, qty = count or 1, outside = true,
              each = total and math.floor(total / (count or 1) + 0.5) or nil }
  list[#list + 1] = a
  return a
end

-- A pattern for one of the game's texts ("Auction expired: %s"): it captures the item's name.
local function Pattern(text, fallback)
  text = type(text) == "string" and text or fallback
  return "^" .. text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
end
local EXPIRED_MAIL = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s")
local CANCELED_MAIL = Pattern(AUCTION_REMOVED_MAIL_SUBJECT, "Auction canceled: %s")

-- The mailbox, whenever it shows the inbox: what sold, for how much, and what came to you after the
-- cut, and what came back. Each mail counts once, however often the mailbox opens: it's known by
-- what it says and when it goes (identical ones by their order). Says what it found that's new.
function ReadMail()
  if type(settings) ~= "table" or not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
  local l, now = Ledger(), time()
  local seen, sold, got, back = {}, 0, 0, 0
  local shown, total = GetInboxNumItems()
  local items = math.max(0, (tonumber(total) or 0) - (tonumber(shown) or 0))  -- mail past what the box shows: things, most likely
  for i = 1, tonumber(shown) or 0 do
    local _, _, _, subject, money, _, daysLeft, holds = GetInboxHeaderInfo(i)
    if (tonumber(holds) or 0) > 0 then items = items + 1 end
    local invoice, itemName, _, bid, _, _, consignment, _, _, _, n = GetInboxInvoiceInfo(i)
    local kind, name, count, total, cut
    if invoice == "seller" and type(itemName) == "string" then  -- "Auction successful" ("Sale Pending" comes first: not it)
      kind, name, count, total, cut = "sold", itemName, tonumber(n), tonumber(bid), tonumber(consignment) or 0
    elseif type(subject) == "string" then
      name = subject:match(EXPIRED_MAIL)
      if name then
        kind = "expired"
      else
        name = subject:match(CANCELED_MAIL)
        kind = name and "canceled" or nil
      end
      local base, num = (name or ""):match("^(.-) %((%d+)%)$")  -- a stack: "Linen Cloth (20)"
      if base then name, count = base, tonumber(num) end
    end
    if kind and name and name ~= "" then
      local gone = now + (tonumber(daysLeft) or 0) * 86400
      local base = table.concat({ kind, name, tostring(total or tonumber(money) or 0), tostring(count or 0) }, "|")
      local bucket = math.floor(gone / 300)
      seen[base .. "|" .. bucket] = (seen[base .. "|" .. bucket] or 0) + 1
      local nth = "|" .. seen[base .. "|" .. bucket]
      if not (l.mail[base .. "|" .. bucket .. nth] or l.mail[base .. "|" .. (bucket - 1) .. nth]
              or l.mail[base .. "|" .. (bucket + 1) .. nth]) then
        l.mail[base .. "|" .. bucket .. nth] = math.floor(gone)
        local came = daysLeft and math.min(now, math.floor(gone - MAIL_DAYS * 86400)) or now
        local a = MailAuction(name, count, total, came)
        local when = math.max(tonumber(a.t) or 0, came)
        if kind == "sold" then
          local each = tonumber(a.each)
          count = count or (total and each and each > 0 and math.floor(total / each + 0.5)) or tonumber(a.qty) or 1
          local net = math.max(0, (total or 0) - cut)
          a.sold = math.min(tonumber(a.qty) or count, (tonumber(a.sold) or 0) + count)
          a.soldAt, a.got = a.soldAt or when, (tonumber(a.got) or 0) + net
          sold, got = sold + count, got + net
        else
          a[kind] = when
          back = back + 1
        end
      end
    end
  end
  My.SetWaiting(items)
  if sold > 0 then wipe(buy.unsold) end
  if sold > 0 or back > 0 then
    local news = {}
    if sold > 0 then news[#news + 1] = ("%d sold, %s to you after the cut"):format(sold, Money(got)) end
    if back > 0 then news[#news + 1] = ("%d came back (expired or canceled)"):format(back) end
    Print("Your auctions, from the mail: " .. table.concat(news, "; ")
      .. ". Log out or /reload to save them for the website's Your bags page.")
  end
end

-- Every scan gets a token; starting a new scan retires the old one and drops its searches.
function NewToken(old)
  if old then old.live = false end
  return { live = true }
end

function ErrorText(err)
  local text = AuctionHouseUtil and AuctionHouseUtil.GetErrorText and AuctionHouseUtil.GetErrorText(err)
  if type(text) == "string" and text ~= "" then return text end
  return "error " .. tostring(err)
end
end  -- helpers

-- auction house searches, one at a time --------------------------------------------------------
-- searches: what later sections use is declared here; the rest lives in the do ... end below. WoW's Lua
-- allows a file's main body 200 local variables alive at once, and a block's go when it ends.
local search, Next, Finish, Retry, Browse, Search, CommodityArrived, ItemArrived
local BrowseArrived
do  -- searches

search = { queue = {}, job = nil, sending = false, retry = false }

function Finish(job, result)
  if search.job ~= job then return end
  search.job = nil
  if job.token.live then
    local ok, err = pcall(job.done, result)
    if not ok then Say("error: " .. tostring(err)) end
  end
  if Refresh then Refresh() end
  Next()
end

-- No answer in WAIT seconds: keep whatever came in and move on.
local function Arm(job)
  job.attempt = (job.attempt or 0) + 1
  local attempt = job.attempt
  C_Timer.After(WAIT, function()
    if search.job == job and job.attempt == attempt then
      Finish(job, job.got and job.read() or nil)
    end
  end)
end

-- Send a search again (someone else's search replaced it, or the game dropped it).
function Retry(job)
  if search.job ~= job then return end
  job.tries = (job.tries or 0) + 1
  if job.tries > 2 then return Finish(job, job.got and job.read() or nil) end
  search.job = nil
  table.insert(search.queue, 1, job)
  C_Timer.After(0.5, function() Next() end)
end

Next = function()
  if search.job or not ahOpen then return end
  local job
  repeat
    job = table.remove(search.queue, 1)
  until not job or job.token.live
  if not job then return end
  local due = My.PressDue()
  if due or (AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady()) then
    table.insert(search.queue, 1, job)  -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY calls Next again
    if not search.retry then
      search.retry = true
      C_Timer.After(due and 0.3 or 1, function()
        search.retry = false
        Next()
      end)
    end
    return
  end
  search.job = job
  job.got, job.pages, job.clobbered, job.awaitingMore = false, 0, false, false
  search.sending = true
  local ok, err = pcall(job.send)
  search.sending = false
  if not ok then
    Say("A search failed (" .. tostring(err) .. "). Skipping it.", true)
    Finish(job, nil)
    return
  end
  Arm(job)
end

local function Enqueue(job)
  table.insert(search.queue, job)
  Next()
end

-- How many auctions you have up, asked of the auction house: like a search, it changes nothing.
function My.AskAuctions()
  if not AH.QueryOwnedAuctions then return end
  Enqueue({ kind = "mine", token = NewToken(nil), send = function() AH.QueryOwnedAuctions({}) end,
            read = function() return nil end, done = function(n) if n then My.auctions = n end end })
end

function My.AuctionsArrived()
  local n = 0
  for i = 1, AH.GetNumOwnedAuctions() or 0 do
    local a = AH.GetOwnedAuctionInfo(i)
    if a and a.status ~= 1 then n = n + 1 end  -- 1: sold, its gold on the way
  end
  My.auctions = n
  if search.job and search.job.kind == "mine" then Finish(search.job, n) end
end

-- Commodities (stackable goods) come back as price levels, other items as single auctions.
-- Your own auctions don't count as others.
local function CommodityOffers(itemID)
  local out = {}
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r and (r.unitPrice or 0) > 0 and (r.quantity or 0) > 0 then
      out[#out + 1] = { commodity = true, itemID = itemID, price = r.unitPrice, qty = r.quantity,
                        others = math.max(0, r.quantity - (r.numOwnerItems or 0)) }
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

local function ItemOffers(itemKey)
  local out = {}
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    if r and (r.buyoutAmount or 0) > 0 and (r.quantity or 0) > 0 then
      local own = r.containsOwnerItem or r.containsAccountItem
      out[#out + 1] = { auctionID = r.auctionID, price = r.buyoutAmount / r.quantity, total = r.buyoutAmount,
                        qty = r.quantity, others = own and 0 or r.quantity, link = r.itemLink,
                        suffix = SuffixOf(r.itemLink) }
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

-- Browse by name, to find the item's auction house key (as the game's own search box does).
function Browse(name, itemID, token, done)
  local job = { kind = "browse", token = token, itemID = itemID, results = {}, done = done }
  job.send = function()
    job.results = {}
    AH.SendBrowseQuery({ searchString = name, sorts = BROWSE_SORTS, filters = QUALITIES, itemClassFilters = {} })
  end
  job.read = function() return job.results end
  job.found = function()
    for _, r in ipairs(job.results) do
      if type(r.itemKey) == "table" and r.itemKey.itemID == itemID then return true end
    end
    return false
  end
  Enqueue(job)
end

-- Every auction for one item key. opts.commodity says which kind it is when known;
-- opts.enough(offers) says when the pages so far are enough (results come cheapest first).
function Search(itemKey, token, opts, done)
  local job = { kind = "search", token = token, key = itemKey, itemID = itemKey.itemID, resultKey = itemKey,
                isCommodity = opts.commodity, enough = opts.enough, done = done }
  job.send = function()
    if job.isCommodity == nil then
      local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(itemKey)
      if info then job.isCommodity = info.isCommodity and true or false end
    end
    AH.SendSearchQuery(itemKey, job.isCommodity and {} or ITEM_SORTS, true)  -- true: your own auctions on rows of their own
  end
  job.read = function()
    if job.isCommodity then return CommodityOffers(job.itemID) end
    return ItemOffers(job.resultKey)
  end
  Enqueue(job)
end

-- Results are in (or more were added): finish, or ask for the next page when the item is busy.
local function Check(job, added)
  if job.awaitingMore and not added then return end
  job.awaitingMore = false
  local n, full
  if job.isCommodity then
    n, full = AH.GetNumCommoditySearchResults(job.itemID) or 0, AH.HasFullCommoditySearchResults(job.itemID)
  else
    n, full = AH.GetNumItemSearchResults(job.resultKey) or 0, AH.HasFullItemSearchResults(job.resultKey)
  end
  if n == 0 and not full then return end  -- nothing in yet: wait for the next event (or the timeout)
  local offers = job.read()
  if full or job.pages >= MORE_PAGES or (job.enough and job.enough(offers)) then return Finish(job, offers) end
  job.pages = job.pages + 1
  job.awaitingMore = true
  search.sending = true
  local ok, isFull
  if job.isCommodity then
    ok, isFull = pcall(AH.RequestMoreCommoditySearchResults, job.itemID)
  else
    ok, isFull = pcall(AH.RequestMoreItemSearchResults, job.resultKey)
  end
  search.sending = false
  if not ok or isFull then Finish(job, job.read()) end
end

function CommodityArrived(itemID, added)
  local job = search.job
  if not (job and job.kind == "search" and job.itemID == itemID) then return end
  job.isCommodity, job.got = true, true
  Check(job, added)
end

function ItemArrived(itemKey, added)
  local job = search.job
  if not (job and job.kind == "search" and type(itemKey) == "table" and itemKey.itemID == job.itemID) then return end
  job.isCommodity, job.resultKey, job.got = false, itemKey, true
  Check(job, added)
end

function BrowseArrived(added)
  local job = search.job
  if not (job and job.kind == "browse") then return end
  if job.clobbered then return Retry(job) end
  job.got = true
  if added then
    for _, r in ipairs(added) do job.results[#job.results + 1] = r end
  else
    job.results = AH.GetBrowseResults() or {}
  end
  if job.found() or AH.HasFullBrowseResults() or job.pages >= MORE_PAGES then return Finish(job, job.results) end
  job.pages = job.pages + 1
  search.sending = true
  local ok = pcall(AH.RequestMoreBrowseResults)
  search.sending = false
  if not ok then Finish(job, job.results) end
end

-- A browse started elsewhere (the game's own window, another addon) replaces ours: send ours again.
local function ForeignBrowse()
  if search.sending then return end
  local job = search.job
  if job and job.kind == "browse" then job.clobbered = true end
end

for _, name in ipairs({ "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys" }) do
  if AH and AH[name] then pcall(hooksecurefunc, AH, name, ForeignBrowse) end
end
end  -- searches

-- buying ---------------------------------------------------------------------------------------
-- buying: what later sections use is declared here; the rest lives in the do ... end below. WoW's Lua
-- allows a file's main body 200 local variables alive at once, and a block's go when it ends.
local DropOffer, OfferName, Fit, NextOffer, NothingToBuy, Uncounted, ListCounts, ScanList
local ClearPurchase, Bought, BuyClick, SkipBuy, QuoteTick
do  -- buying

function DropOffer(o)
  for i, x in ipairs(buy.offers) do
    if x == o then
      table.remove(buy.offers, i)
      return
    end
  end
end

function OfferName(o)
  return o.link or ItemName(o.entry.item, o.entry.name)
end

-- What of an offer can be bought now: what the list still wants, within the budget left and the
-- gold you have. Commodities are cut to fit; a single auction is all or nothing.
-- Returns units, cost and, when it's less than the offer, why.
function Fit(o)
  local left, money = Left(), My.Purse()
  local cap = math.min(left, money)
  local capWhy = left <= money and "over budget" or "not enough gold"
  local want = Wanted(o.entry)
  if want <= 0 then return 0, 0, "bought enough" end
  if not o.commodity then
    if o.qty > want then return 0, 0, "more than the list wants" end
    if o.total > cap then return 0, 0, capWhy end
    return o.qty, o.total
  end
  local qty, total = 0, 0
  for _, l in ipairs(o.levels) do
    local take = math.min(l.qty, want - qty)
    if total + take * l.price > cap then take = math.floor((cap - total) / l.price) end
    if take <= 0 then break end
    qty, total = qty + take, total + take * l.price
  end
  if qty == 0 then return 0, 0, capWhy end
  if qty < math.min(want, o.qty) then return qty, total, (left <= money) and "cut to your budget" or "cut to your gold" end
  return qty, total
end

-- The next purchase: the first offer, in list order, that can be bought now.
function NextOffer()
  if My.Stock() >= settings.limit then return nil end  -- plenty to sell already
  for _, o in ipairs(buy.offers) do
    local qty, total = Fit(o)
    if qty > 0 then return o, qty, total end
  end
  return nil
end

-- Why nothing can be bought now, in words.
function NothingToBuy()
  if My.Stock() >= settings.limit then
    return ("You have %d things to sell already (your limit: %d). Sell those first: buying goes on once you have fewer.")
      :format(My.Stock(), settings.limit)
  end
  if Budget() > 0 and Left() <= 0 then
    return Picked(Data()).daily and "Today's budget is used up." or "Your budget for this list is used up."
  end
  if buy.total == 0 and (buy.stocked or 0) > 0 then
    return "You still have what your list wants, unsold. Sell it first (the Sell tab)."
  end
  local o = buy.offers[1]
  if o then
    local _, _, why = Fit(o)
    if why == "over budget" then
      return "What's left on your list costs more than your budget has left (" .. Money(Left()) .. ")."
    elseif why == "not enough gold" then
      return settings.keep > 0 and ("What's left costs more than the %s you can spend (Itemdex keeps %s for deposits)."):format(
        Money(My.Purse()), Money(settings.keep)) or "You don't have enough gold for what's left on your list."
    end
  end
  return "Nothing to buy at or under your prices right now."
end

local function SortOffers()
  if Picked(Data()).auto then  -- the most profit for the gold and the room to sell each takes, first
    local gold, room = math.max(1, My.Purse()), math.max(1, settings.limit - My.Stock())
    for _, o in ipairs(buy.offers) do
      local gain = (tonumber(o.entry.gain) or 0) * o.qty / math.max(1, tonumber(o.entry.units) or 1)
      o.score = gain / (o.total / gold + 1 / room)
    end
    table.sort(buy.offers, function(a, b)
      if a.score ~= b.score then return a.score > b.score end
      if a.entry.index ~= b.entry.index then return a.entry.index < b.entry.index end
      return a.price < b.price
    end)
    return
  end
  table.sort(buy.offers, function(a, b)
    if a.entry.index ~= b.entry.index then return a.entry.index < b.entry.index end
    return a.price < b.price
  end)
end

-- What to buy for one list entry from one search: commodities as one purchase of the cheapest
-- units at or under the max price, other items auction by auction.
local function Plan(entry, offers, st)
  if not offers then return end
  local want = Wanted(entry) - st.units
  if offers[1] and offers[1].commodity then
    local levels, qty, total = {}, 0, 0
    for _, o in ipairs(offers) do
      if o.others > 0 then
        st.cheapest = math.min(st.cheapest or math.huge, o.price)
        if o.price <= entry.max and qty < want then
          local take = math.min(o.others, want - qty)
          levels[#levels + 1] = { price = o.price, qty = take }
          qty, total = qty + take, total + take * o.price
        end
      end
    end
    if qty > 0 then
      buy.offers[#buy.offers + 1] = { commodity = true, entry = entry, levels = levels, qty = qty, total = total,
                                      price = total / qty }
      st.units, st.planned = st.units + qty, st.planned + 1
    end
    return
  end
  for _, o in ipairs(offers) do
    -- a listing whose suffix doesn't match (or can't be told) is never bought for a suffix entry
    if o.others > 0 and o.suffix == entry.suffix then
      st.cheapest = math.min(st.cheapest or math.huge, o.price)
      if o.price <= entry.max and o.qty <= want then
        o.entry = entry
        buy.offers[#buy.offers + 1] = o
        want = want - o.qty
        st.units, st.planned = st.units + o.qty, st.planned + 1
      end
    end
  end
end

-- Enough pages for buying: past the max price, or enough units at or under it.
local function BuyEnough(entry)
  return function(offers)
    local units = 0
    for _, o in ipairs(offers) do
      if o.price > entry.max then return true end
      if o.commodity or o.suffix == entry.suffix then units = units + o.others end
    end
    return units >= Wanted(entry)
  end
end

local function ScanFinished()
  local n = 0
  for _, o in ipairs(buy.offers) do
    if Fit(o) > 0 then n = n + 1 end
  end
  if n == 0 then
    Say("Scan done: nothing on your list is for sale at or under your prices (and budget) right now.")
  else
    Say(("Scan done: %d to buy. Click Buy to buy them one at a time; the line above shows what's next."):format(n))
  end
  ui.follow = true
end

local function ScanEntry(entry, token)
  local st = { pending = 1, planned = 0, units = 0 }
  local function Done()
    st.pending = st.pending - 1
    if st.pending > 0 then return end
    if st.planned == 0 then
      local text
      if st.missing then
        text = st.missing
      elseif st.cheapest then
        text = ("none at or under %s (cheapest %s)"):format(Money(entry.max), Money(st.cheapest))
      else
        text = "none for sale now"
      end
      buy.notes[#buy.notes + 1] = { entry = entry, text = text }
    end
    buy.done = buy.done + 1
    if buy.done >= buy.total then ScanFinished() end
  end
  local name = C_Item.GetItemNameByID(entry.item) or ((entry.base or "") ~= "" and entry.base) or entry.name
  Browse(name, entry.item, token, function(results)
    if not results then st.missing = "no answer from the auction house (click Scan list to try again)" end
    local seen = {}
    for _, r in ipairs(results or {}) do
      local k = r.itemKey
      if type(k) == "table" and k.itemID == entry.item then
        local id = (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0)
        if not seen[id] then
          seen[id] = true
          st.pending = st.pending + 1
          Search(k, token, { enough = BuyEnough(entry) }, function(offers)
            if not offers then st.missing = "no answer from the auction house (click Scan list to try again)" end
            Plan(entry, offers, st)
            SortOffers()
            Done()
          end)
        end
      end
    end
    Done()
  end)
end

function Uncounted(n)
  return ("Itemdex won't buy %d of your list's items: they have no count (an old Data.lua?). Download a fresh one "
    .. "from the website."):format(n)
end

-- How many list entries still want buying, and how many have no count at all.
function ListCounts(d)
  local wanted, uncounted = 0, 0
  for _, entry in ipairs(d and Picked(d).shopping or {}) do
    if type(entry) == "table" then
      if (tonumber(entry.units) or 0) < 1 then
        uncounted = uncounted + 1
      elseif Wanted(entry) > 0 then
        wanted = wanted + 1
      end
    end
  end
  return wanted, uncounted
end

function ScanList(auto)
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  if buy.state then return Say("Wait for the purchase in progress to finish.") end
  buy.token = NewToken(buy.token)
  buy.scanned = true
  wipe(buy.offers)
  wipe(buy.notes)
  wipe(buy.unsold)
  buy.total, buy.done = 0, 0
  local picked = Picked(d)
  if picked == NOTHING then
    buy.scanned = false
    Say("You picked nothing to buy. Pick a list with the button at the top (the Sell tab still works).", auto)
    return Refresh()
  end
  local list = picked.shopping
  local uncounted, stocked = 0, 0
  for i, entry in ipairs(list) do
    if type(entry) == "table" and tonumber(entry.item) and (tonumber(entry.max) or 0) > 0 then
      entry.index = i
      if (tonumber(entry.units) or 0) < 1 then
        uncounted = uncounted + 1
      elseif Wanted(entry) > 0 then
        buy.total = buy.total + 1
        ScanEntry(entry, buy.token)
      elseif (settings.got[GotKey(entry)] or 0) < entry.units then  -- the list wants it, but you have enough
        stocked = stocked + 1
        buy.notes[#buy.notes + 1] = { entry = entry, text = ("you have %d unsold: sell first"):format(Unsold(entry)) }
      end
      buy.stocked = stocked
    end
  end
  ui.page, ui.follow = 1, true
  if buy.total > 0 then
    Say(("Scanning the %d items your list still wants..."):format(buy.total), true)
  elseif #list == 0 then
    Say("Your shopping list is empty: pick items on the Itemdex website's Addon page. The Sell tab still works.", auto)
  elseif uncounted > 0 then
    Say(Uncounted(uncounted))
  elseif stocked > 0 then
    Say("You still have what your list wants, unsold. Sell it first (the Sell tab).", auto)
  else
    Say("Everything on your shopping list is bought.", auto)
  end
  Refresh()
end

-- The purchase in progress is over (bought, refused or given up): remember it for a while, in
-- case the auction house's answer comes late.
function ClearPurchase(p)
  if p then
    p.ended = GetTime()
    buy.recent = p
  end
  buy.pending, buy.state = nil, nil
  ui.follow = true
end

function Bought(p, cost, note)
  if p.counted then return end
  p.counted = true
  My.SetWaiting(My.Waiting() + 1)  -- it comes by mail
  settings.spent[p.list] = (settings.spent[p.list] or 0) + cost
  settings.got[p.gotKey] = (settings.got[p.gotKey] or 0) + p.qty
  wipe(buy.unsold)
  visit.spent, visit.bought = visit.spent + cost, visit.bought + p.qty
  Log("buy", p.name, p.key, p.qty, cost / p.qty, cost)
  if buy.pending == p then ClearPurchase(p) end
  local o = p.offer
  if o.commodity then  -- the cheapest units are gone now
    local left = p.qty
    while left > 0 and o.levels[1] do
      local l = o.levels[1]
      local take = math.min(l.qty, left)
      l.qty, left = l.qty - take, left - take
      if l.qty <= 0 then table.remove(o.levels, 1) end
    end
    o.qty = o.qty - p.qty
    if o.qty <= 0 or not o.levels[1] then DropOffer(o) end
  else
    DropOffer(o)
  end
  for i = #buy.offers, 1, -1 do  -- drop what the list no longer wants
    local x = buy.offers[i]
    if Wanted(x.entry) <= 0 or (not x.commodity and x.qty > Wanted(x.entry)) then table.remove(buy.offers, i) end
  end
  Say(("Bought %d x %s for %s%s."):format(p.qty, p.name, Money(cost), note or ""))
  if Refresh then Refresh() end
end

-- After a buy call: give up after WAIT seconds. Gold that left your bags counts as bought.
local function WaitForBuy(p)
  p.stage = (p.stage or 0) + 1
  local stage = p.stage
  C_Timer.After(WAIT, function()
    if buy.pending ~= p or p.stage ~= stage then return end
    if buy.state == "quote" then
      pcall(AH.CancelCommoditiesPurchase)
      ClearPurchase(p)
      Say("No final price came back for " .. p.name .. ". Click Buy to try again.")
    elseif buy.state == "buying" then
      local cost = p.quote or p.total
      if GetMoney() <= p.money - cost then
        Bought(p, cost, " (no answer from the auction house, but that much gold left your bags)")
      else
        ClearPurchase(p)
        Say("No answer from the auction house about " .. p.name .. ", and no gold was taken. Click Buy to try again.")
      end
    end
    if Refresh then Refresh() end
  end)
end

-- Pay for a stack: the final price is in. Your click on Buy covers it when it's no more than the button
-- said; when it's more, it takes a click of its own (Confirm).
function buy.Pay(p)
  buy.state = "buying"
  p.money, p.sent = GetMoney(), true
  AH.ConfirmCommoditiesPurchase(p.itemID, p.qty)
  WaitForBuy(p)
end

function BuyClick()  -- runs from your click: at most one buy per click
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  local p = buy.pending
  if buy.state == "confirm" and p then  -- second click on a commodity: pay the quoted price
    if AH.GetQuoteDurationRemaining and (AH.GetQuoteDurationRemaining() or 0) <= 0 then
      pcall(AH.CancelCommoditiesPurchase)
      ClearPurchase(p)
      Say("The price quote ran out. Click Buy for a fresh one.")
      return Refresh()
    end
    if p.quote > Left() or p.quote > My.Purse() then
      pcall(AH.CancelCommoditiesPurchase)
      ClearPurchase(p)
      Say("You can't pay " .. Money(p.quote) .. " for " .. p.name .. " any more (budget or gold). Cancelled.")
      return Refresh()
    end
    buy.Pay(p)
    return Refresh()
  end
  if buy.state or sell.state then return end  -- waiting for the auction house: the button is off anyway
  local o, qty, total = NextOffer()
  if not o then
    Say(NothingToBuy())
    return Refresh()
  end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    return Say("The auction house is busy for a moment. Click Buy again.", true)
  end
  p = { offer = o, entry = o.entry, itemID = o.entry.item, qty = qty, total = total, name = OfferName(o),
        commodity = o.commodity, auctionID = o.auctionID, money = GetMoney(), list = SpentID(),
        gotKey = GotKey(o.entry), key = Key(o.entry.item, o.entry.suffix) }
  buy.pending = p
  if o.commodity then
    buy.state = "quote"   -- the game answers with the final price: COMMODITY_PRICE_UPDATED
    AH.StartCommoditiesPurchase(p.itemID, qty, math.ceil(total / qty))
  else
    buy.state, p.sent = "buying", true  -- the game answers AUCTION_HOUSE_PURCHASE_COMPLETED or AUCTION_HOUSE_SHOW_ERROR
    AH.PlaceBid(o.auctionID, o.total)
  end
  WaitForBuy(p)
  Refresh()
end

function SkipBuy()
  if buy.state == "quote" or buy.state == "buying" then return end
  local o
  if buy.state == "confirm" then
    o = buy.pending.offer
    pcall(AH.CancelCommoditiesPurchase)
    ClearPurchase(buy.pending)
  else
    o = NextOffer()
  end
  if not o then return end
  DropOffer(o)
  ui.follow = true
  Say("Skipped " .. OfferName(o) .. ".", true)
  Refresh()
end

-- While a quote waits for your Confirm: count down, and drop it when the game's quote runs out.
-- While Post waits between posts: count that down on the button.
function QuoteTick(_, elapsed)
  ui.clock = (ui.clock or 0) + elapsed
  if ui.clock >= 15 then  -- the age in the window's top line, and whether newer prices are in
    ui.clock = 0
    Refresh()
  end
  local counting = ui.tab == "sell" and (sell.readyAt or 0) - GetTime() > -0.5
  if buy.state ~= "confirm" and not counting then return end
  ui.tick = (ui.tick or 0) + elapsed
  if ui.tick < 0.25 then return end
  ui.tick = 0
  if buy.state == "confirm" then
    local secs = AH.GetQuoteDurationRemaining and AH.GetQuoteDurationRemaining()
    if secs and secs <= 0 then
      local p = buy.pending
      pcall(AH.CancelCommoditiesPurchase)
      ClearPurchase(p)
      Say("The price quote for " .. p.name .. " ran out. Click Buy for a fresh one.")
    end
  end
  Refresh()
end
end  -- buying

-- selling --------------------------------------------------------------------------------------
-- selling: what later sections use is declared here; the rest lives in the do ... end below. WoW's Lua
-- allows a file's main body 200 local variables alive at once, and a block's go when it ends.
local RowName, ShownBag, Units, InView, Postable, BagName, BagIcon, PostQty
local CheapestOther, SortSell, ScanBags, Revalidate, Chosen, Choose, ClearPost, PostWait
local TooFast, Refused, Posted, HideGamePostWarning, WarningText, Deposit, PostClick, SkipSell
local ToggleSell
do  -- selling

function RowName(row)
  return row.link or ItemName(row.itemID)
end

local function DefaultChecked(row)
  local saved = settings.sell[row.key]
  if saved ~= nil then return saved end
  if Target(row.itemID, row.suffix) then return true end
  if CostFloor(row.key) then return true end  -- Itemdex bought it: to sell
  local classID = select(6, C_Item.GetItemInfoInstant(row.itemID))
  return SELL_CLASSES[classID] == true or (settings.gear and GEAR_CLASSES[classID] == true) or false
end

-- Every bag slot with something the auction house takes.
local function BagSlots()
  local out = {}
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID and not c.isBound then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        local ok, valid = pcall(AH.IsSellItemValid, loc, false)
        if ok and valid then
          out[#out + 1] = { bag = bag, slot = slot, itemID = c.itemID, count = c.stackCount or 1, link = c.hyperlink,
                            icon = c.iconFileID, loc = loc }
        end
      end
    end
  end
  return out
end

local function Same(row, s)
  if s.itemID ~= row.itemID then return false end
  if row.commodity then return SuffixOf(s.link) == row.suffix end
  return s.link == row.link
end

-- The bag the Sell list shows (the bag buttons under it), or nil for all of them. Post only puts up
-- what the list shows. A bag you picked with nothing to sell this time shows them all.
function ShownBag()
  local b = settings.bag
  if b == nil or #sell.bagList < 2 then return nil end
  for _, x in ipairs(sell.bagList) do
    if x == b then return b end
  end
  return nil
end

-- How many of a line the list shows: all of it, or a trade good's units in the bag shown (its stacks
-- make one line, wherever they are).
function Units(row)
  local bag = ShownBag()
  if bag ~= nil and row.commodity then return row.inBag and row.inBag[bag] or 0 end
  return row.count
end

-- Is the line in the bag shown? A trade good's line stays there after that bag's stacks went up.
function InView(row)
  local bag = ShownBag()
  if bag == nil then return true end
  if row.commodity then
    return (row.inBag and (row.inBag[bag] or 0) > 0) or (row.done and row.done[bag] ~= nil) or false
  end
  return row.bag == bag
end

function Postable(row)
  return row.state == "ready" and InView(row) and Units(row) > 0
end

-- A line's units in each bag ({[bag] = units}), and in all of them.
local function CountByBag(row, slots)
  local byBag, n = {}, 0
  for _, s in ipairs(slots or BagSlots()) do
    if Same(row, s) then
      byBag[s.bag] = (byBag[s.bag] or 0) + s.count
      n = n + s.count
    end
  end
  return byBag, n
end

function BagName(bag)
  local ok, name = pcall(C_Container.GetBagName, bag)
  if ok and type(name) == "string" and name ~= "" then return name end
  return bag == 0 and "Backpack" or ("Bag " .. bag)
end

function BagIcon(bag)
  if bag == 0 then return "Interface\\Buttons\\Button-Backpack-Up" end
  local ok, slot = pcall(C_Container.ContainerIDToInventoryID, bag)
  local tex = ok and slot and GetInventoryItemTexture and GetInventoryItemTexture("player", slot)
  return tex or 134400  -- a question mark
end

local function CountInBags(row)
  local n = 0
  for _, s in ipairs(BagSlots()) do
    if Same(row, s) then n = n + s.count end
  end
  return n
end

-- Where the row's item is now, checked slot by slot (same item, same suffix; same link for gear), how
-- many can go up in one post, and how many there are (in the bag shown, if one is). With one bag
-- shown a trade good goes up a stack at a time, so what goes up is that bag's: posting more units
-- than a stack holds, the game may take them from another bag's stacks.
local function Locate(row)
  if row.commodity then
    local bag = ShownBag()
    local first, n = nil, 0
    for _, s in ipairs(BagSlots()) do
      if Same(row, s) and (bag == nil or s.bag == bag) then
        first = first or s
        n = n + s.count
      end
    end
    if not first then return nil, 0, 0 end
    local total = n
    if bag ~= nil then n = first.count end
    local ok, avail = pcall(AH.GetAvailablePostCount, first.loc)
    if ok and tonumber(avail) then n = math.min(n, avail) end
    row.bag, row.slot = first.bag, first.slot
    return first.loc, n, total
  end
  local c = C_Container.GetContainerItemInfo(row.bag, row.slot)
  if c and c.itemID == row.itemID and c.hyperlink == row.link and not c.isBound then
    return ItemLocation:CreateFromBagAndSlot(row.bag, row.slot), c.stackCount or 1, c.stackCount or 1
  end
  for _, s in ipairs(BagSlots()) do  -- moved: find the very same item elsewhere
    if Same(row, s) then
      row.bag, row.slot = s.bag, s.slot
      return s.loc, s.count, s.count
    end
  end
  return nil, 0, 0
end

-- How many the next post of a line puts up: a trade good's units (a stack at a time in the bag
-- shown), else one.
function PostQty(row)
  if not row.commodity then return 1 end
  local loc, n = Locate(row)
  return loc and n or Units(row)
end

-- The price to post at and why, or nil and why not. With a sell plan: the plan's price, or just under
-- the cheapest other seller if that's lower now, but never under the plan's floor. Without one: the
-- selling rules in HOW-TO.txt. Either way, never under what a vendor pays or what Itemdex paid.
-- The cheapest someone else asks for this item now (same suffix for gear), or nil.
function CheapestOther(row, offers)
  local cheapest
  for _, o in ipairs(offers) do
    if o.others > 0 and (o.commodity or o.suffix == row.suffix) and (not cheapest or o.price < cheapest) then
      cheapest = o.price
    end
  end
  return cheapest
end

-- As much as buyers are likely to pay. Replayed on five days of real hourly prices of 629 greens on the live
-- Alliance house (December 2026), knowing only the prices from before each listing and counting fees, real
-- deposits, the wait and two visits a day, all of this together (24-hour auctions and the vendor too) got about a
-- quarter more for each green than 3.0 did. What it does, and why:
--  * it starts from the usual price, what the cheapest are normally listed at, not from the middle sale: where
--    that sits a third lower or more, as many buyers still paid the usual price. Bargains just go first. A bit
--    under it (FAST.start) got 1% more than right at it;
--  * it goes 1c under a cheaper seller, but not under one who asks less than FAST.bargain of its worth: they get
--    bought anyway. More of them than sell in a day is no bargain but the new price;
--  * half more when FAST.buyers buyers a day come for each one up: that got those 8% more. With fewer it got
--    next to nothing, even with none up: the usual price has the scarcity in it already;
--  * it doesn't come down for coming back. Of the ones that didn't sell, 86% had been undercut by then, and what sat
--    there as the cheapest sold as well afterwards as fresh ones: bad luck. Each time it's priced anew by who's
--    there, that's all. Only the FAST.tries-th time does it go cheaper, as it needs to leave your bags;
--  * a vendor who pays FAST.vendor of it gets it: the auction house left less, after its fees, the deposits
--    lost and the wait.
-- Never under what a vendor pays, nor under what Itemdex paid until it came back FAST.tries times: then its
-- gold is worth more than the wait.
local function FastPrice(row, offers)
  local avg, sim, basis = My.Worth(row.itemID, row.suffix), Similar(row), ""
  if not avg and sim and sim.avg then  -- no history of its own: similar gear's
    avg, basis = sim.avg, (sim.n == 1 and " (1 similar item's)" or (" (%d similar items')"):format(sim.n))
  end
  if not avg then return nil, "no usual price yet, for it or anything similar" end
  local vendor, cost = VendorFloor(row.itemID), CostFloor(row.key)
  local pace, pays = My.Pace(row.itemID, row.suffix), My.VendorPays(row.itemID)
  local slow = pace < 1 and type(Data().pace) == "table"  -- (files from before 3.1 don't say)
  if pays >= avg * (row.commodity and FAST.stack or slow and FAST.slow or FAST.vendor) then
    row.vendor = pays
    return nil, ("sell it to a vendor, who pays %s: after fees and waiting, the auction house leaves you less"):format(Money(pays))
  end
  local back, floor, paid = My.CameBack(row.key), vendor, false
  if cost and cost > vendor and back < FAST.tries then floor, paid = cost, true end
  local theirs, up = {}, 0  -- what others have up, the cheapest first
  for _, o in ipairs(offers) do
    if o.others > 0 and (o.commodity or o.suffix == row.suffix) then
      theirs[#theirs + 1] = o
      up = up + o.others
    end
  end
  -- what to ask with nobody cheaper
  local how, times, why = "usual", FAST.start, up == 0 and ": nobody else sells one" or ""
  if row.commodity then
    times = FAST.over
  elseif pace >= FAST.buyers * (up + 1) then
    how, times, why = "scarce", FAST.scarce, ": it sells fast, and " .. (up == 0 and "nobody else has one" or "few are up")
  end
  if back >= FAST.tries and (up == 0 or not row.commodity) then  -- (of what stacks, the cheapest sells: being that is enough)
    how, times, why = "last", times * FAST.drop ^ (back - FAST.tries + 1), (": it came back %d times"):format(back)
  end
  local over = math.floor((times - 1) * 100 + 0.5)
  local price = avg * times
  local reason = (over == 0 and "" or ("%d%% %s "):format(math.abs(over), over > 0 and "over" or "under"))
    .. "its usual price" .. basis .. why
  if price < floor then
    how, price, reason = paid and "paid" or "vendor", floor, paid and "what you paid for it, after the cut" or "what a vendor pays"
  end
  -- the ones who ask less
  local ahead, under = 0, nil
  for _, o in ipairs(theirs) do
    local just = PostPrice(o.price - settings.undercut)
    if just >= price then break end
    if just < floor then
      under = under or o.price
    elseif o.price >= avg * FAST.bargain or ahead + o.others > math.max(1, pace) then
      how, price, reason = "under", just, ("just under the %s, %s"):format((under or ahead > 0) and "next one up" or "cheapest", Money(o.price))
      break
    end
    ahead = ahead + o.others
  end
  price = math.max(PostPrice(price), My.Postable(floor))
  if under then
    reason = reason .. ("; one at %s sells first"):format(Money(under))
  elseif ahead > 0 then
    reason = reason .. ("; %d at a bargain price sell%s first"):format(ahead, ahead == 1 and "s" or "")
  end
  row.note = { how = how, usual = math.floor(avg + 0.5), up = up, low = theirs[1] and theirs[1].price or nil,
               back = back, pace = pace > 0 and pace or nil }
  return price, reason
end

local function Decide(row, offers)
  if not settings.patient and not Target(row.itemID, row.suffix) then return FastPrice(row, offers) end
  local cheapest = CheapestOther(row, offers)
  local vendor, target = VendorFloor(row.itemID), Target(row.itemID, row.suffix)
  local price, reason, planned, similar  -- similar: a similar item's price it went just under
  if target then
    price = PostPrice(target.price)
    if price < vendor then
      return nil, "the plan's price " .. Money(target.price) .. " earns less than a vendor pays, after the cut"
    end
    local note = type(target.note) == "string" and target.note ~= "" and target.note or "the website's sell plan"
    reason, planned = "plan: " .. note, true
    if cheapest and cheapest - settings.undercut < price then  -- someone sells under the plan's price now
      price = PostPrice(cheapest - settings.undercut)
      reason = reason .. "; just under the cheapest, " .. Money(cheapest)
    end
    local planFloor = tonumber(target.floor)
    if planFloor and price < planFloor then
      return nil, cheapest and ("others sell at " .. Money(cheapest) .. ", and the plan's floor is " .. Money(planFloor))
        or ("the plan's floor is " .. Money(planFloor))
    end
  else
    local avg, sim, basis = Average(row.itemID, row.suffix), Similar(row), ""
    if not avg and sim and sim.avg then  -- no history of its own: similar gear's
      avg, basis = sim.avg, (sim.n == 1 and " of 1 similar item" or (" of %d similar items"):format(sim.n))
    end
    if not avg then return nil, "no average price yet, for it or anything similar" end
    local band = avg * (100 + settings.band) / 100
    if cheapest then  -- others list this very item: they set the price
      if cheapest <= band then return nil, "others sell at or near the average (" .. Money(cheapest) .. ")" end
      price, reason = cheapest - settings.undercut, "just under the cheapest, " .. Money(cheapest)
    else  -- nobody else lists it: priced high
      price = avg * settings.high / 100
      reason = ("nobody else lists it: %d%% of the average%s %s"):format(settings.high, basis, Money(avg))
    end
    -- Similar gear the website saw listed counts only above the average's band: then it's the price
    -- to beat, 1c under it. At or under the band it doesn't hold the item back or drag its price down.
    if sim and sim.low and sim.low > band and sim.low - settings.undercut < price then
      price, similar = sim.low - settings.undercut, sim.low
      reason = (cheapest and "" or "nobody else lists it; ")
        .. ("just under a similar one, %s at %s"):format(sim.lowName, Money(sim.low))
    end
    price = PostPrice(price)
  end
  if price < vendor then return nil, "a vendor pays more, after the auction house's cut" end
  local cost = CostFloor(row.key)
  if cost and price < cost then
    return nil, Money(price) .. " is under what you paid: " .. Money(cost) .. " each gets it back after the cut"
  end
  return price, reason, planned, similar
end

-- For a line Itemdex won't post, the price to post it at anyway if you say so (Post anyway): just
-- under the cheapest other seller of this very item, else its average (similar gear's when it has
-- none), else for random-suffix gear a rough guess (Guess) at `high`% of it, as when nobody lists an
-- item. Returns the price, why, and true when it's a rough guess; nil when there's nothing to go on.
local function Override(row, offers)
  local compete = CheapestOther(row, offers)
  if compete and PostPrice(compete - settings.undercut) >= 1 then
    return PostPrice(compete - settings.undercut), "just under the cheapest, " .. Money(compete)
  end
  local sim = Similar(row)
  local avg = Average(row.itemID, row.suffix) or (sim and sim.avg)
  if avg and PostPrice(avg) >= 1 then return PostPrice(avg), "its average, " .. Money(avg) end
  local guess, n = Guess(row)
  if guess and PostPrice(guess * settings.high / 100) >= 1 then
    return PostPrice(guess * settings.high / 100),
      ("a rough guess: %d%% of the average of %d item%s with the same suffix, up to %d levels lower, %s")
        :format(settings.high, n, n == 1 and "" or "s", SIMILAR_LEVELS, Money(guess)), true
  end
  return nil
end

-- 1: Itemdex posts it (check mark), 2: holds it back (X), 3: still checking, 4: posted, skipped or gone.
local function Verdict(row)
  if row.state == "searching" then return 3 end
  if row.state ~= "ready" then return 4 end
  return row.price and 1 or 2
end

-- The Sell list's order: ready to post first (check marks, then X's, ticked first within each), or
-- as your bags hold them (/itemdex sort). It's sorted when a scan starts and once every price is in,
-- so lines don't move under your mouse while you work down the list.
function SortSell()
  local order = {}
  for i, row in ipairs(sell.rows) do order[row] = i end
  local byBag = settings.sort == "bag"
  table.sort(sell.rows, function(a, b)
    if not byBag then
      local va, vb = Verdict(a), Verdict(b)
      if va ~= vb then return va < vb end
      if a.checked ~= b.checked then return a.checked end
    end
    if a.bag ~= b.bag then return a.bag < b.bag end
    if a.slot ~= b.slot then return a.slot < b.slot end
    return order[a] < order[b]
  end)
  ui.follow = true
end

-- A line's price, with your own touch on it (the +10% and -10% buttons).
local function Reprice(row, offers)
  row.alt, row.altWhy, row.guessed, row.note, row.vendor = nil, nil, nil, nil, nil
  row.price, row.reason, row.planned, row.similarLow = Decide(row, offers)
  local mine = tonumber(settings.mine[row.key])
  if row.price and mine then
    row.price = math.max(PostPrice(row.price * mine), My.Postable(VendorFloor(row.itemID)))
    row.reason = ("your call, %d%% %s: "):format(math.floor(math.abs(mine - 1) * 100 + 0.5), mine > 1 and "more" or "less") .. row.reason
    if row.note then row.note.mine = mine end
  end
  if not row.price then row.alt, row.altWhy, row.guessed = Override(row, offers) end
end

-- What a vendor should get is remembered for when you stand at one (MERCHANT_SHOW): the list itself goes when
-- the auction house closes. It names what you ticked and still have; selling it is up to you.
function My.AtVendor()
  local d, names, seen = Data(), {}, {}
  if not d or type(settings.vendor) ~= "table" or not next(settings.vendor) then return end
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      local key = c and c.itemID and not c.isBound and Key(c.itemID, SuffixOf(c.hyperlink))
      if key and settings.vendor[key] and not seen[key] then
        seen[key], names[#names + 1] = true, c.hyperlink or ItemName(c.itemID)
      end
    end
  end
  for key in pairs(settings.vendor) do
    if not seen[key] then settings.vendor[key] = nil end  -- sold, or gone some other way
  end
  if #names > 0 then
    Print("Sell to this vendor: " .. table.concat(names, ", ") .. ". The auction house would leave you less, after its fees and the wait.")
  end
end

local function Decided(row, offers)
  if row.state ~= "searching" then return end
  row.state, row.decidedAt, row.offers = "ready", GetTime(), offers
  row.alt, row.altWhy, row.guessed, row.similarLow, row.note, row.vendor = nil, nil, nil, nil, nil, nil
  if not offers then
    row.price, row.reason, row.planned = nil, "no answer from the auction house (click Scan bags to try again)", nil
  else
    Reprice(row, offers)
    settings.vendor[row.key] = row.vendor and row.checked and true or nil
  end
  if not sell.sorted then  -- the scan's last answer: sort the list once, now every line has its mark
    for _, r in ipairs(sell.rows) do
      if r.state == "searching" then return end
    end
    sell.sorted = true
    SortSell()
  end
end

-- When the pages of a search so far (the cheapest first) are enough to price these rows by. For each one
-- they show another seller of this very suffix who isn't a bargain, or more bargains than sell in a day;
-- and so many up that it isn't scarce for how fast it sells.
local function EnoughFor(rows)
  return function(offers)
    for _, row in ipairs(rows) do
      local pace, line = My.Pace(row.itemID, row.suffix), (My.Worth(row.itemID, row.suffix) or 0) * FAST.bargain
      local up, low = 0, 0
      for _, o in ipairs(offers) do
        if o.commodity or o.suffix == row.suffix then
          up = up + o.others
          if o.price < line then low = low + o.others end
        end
      end
      if up == low and low <= math.max(1, pace) then return false end
      if not row.commodity and pace >= FAST.buyers * (up + 1) then return false end
    end
    return true
  end
end

-- One search per auction house key; every row of that key gets the answer.
local function SearchRows(rows, token)
  local groups = {}
  for _, row in ipairs(rows) do
    local ok, itemKey = pcall(AH.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(row.bag, row.slot))
    if ok and type(itemKey) == "table" then
      local id = itemKey.itemID .. ":" .. (itemKey.itemLevel or 0) .. ":" .. (itemKey.itemSuffix or 0)
      if groups[id] then
        table.insert(groups[id], row)
      else
        local group = { row }
        groups[id] = group
        Search(itemKey, token, { commodity = row.commodity, enough = EnoughFor(group) }, function(offers)
          for _, r in ipairs(group) do Decided(r, offers) end
        end)
      end
    else
      row.state, row.reason = "ready", "the auction house doesn't take it"
    end
  end
end

function ScanBags()
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  if sell.state then return Say("Wait for the post in progress to finish.") end
  sell.token = NewToken(sell.token)
  sell.scanned, sell.sorted, sell.chosen = true, false, nil
  wipe(sell.rows)
  local byKey = {}
  for _, s in ipairs(BagSlots()) do
    local status = AH.GetItemCommodityStatus(s.loc)
    local suffix = SuffixOf(s.link)
    local key = Key(s.itemID, suffix)
    if status == COMMODITY and byKey[key] then
      local row = byKey[key]  -- one line per commodity: every stack goes up in one post
      row.count = row.count + s.count
      row.inBag[s.bag] = (row.inBag[s.bag] or 0) + s.count
    else
      local row = { key = key, itemID = s.itemID, suffix = suffix, link = s.link, icon = s.icon, count = s.count,
                    bag = s.bag, slot = s.slot, commodity = status == COMMODITY, state = "searching",
                    inBag = { [s.bag] = s.count } }
      if status ~= COMMODITY and status ~= ((Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Item) or 1) then
        row.state, row.reason = "ready", "item details still loading (click Scan bags again)"
      end
      row.checked = DefaultChecked(row)
      sell.rows[#sell.rows + 1] = row
      if row.commodity then byKey[key] = row end
    end
  end
  wipe(sell.bagList)  -- the bags with something to sell, for the bag buttons
  local bags = {}
  for _, row in ipairs(sell.rows) do
    for bag in pairs(row.inBag) do bags[bag] = true end
  end
  for bag in pairs(bags) do sell.bagList[#sell.bagList + 1] = bag end
  table.sort(sell.bagList)
  SortSell()  -- ticked first, so Post walks straight down the list; sorted again once the prices are in
  local searching = {}
  for _, row in ipairs(sell.rows) do
    if row.state == "searching" then searching[#searching + 1] = row end
  end
  SearchRows(searching, sell.token)
  if not sell.sorted then
    local waiting = false
    for _, row in ipairs(sell.rows) do
      if row.state == "searching" then waiting = true end
    end
    if not waiting then
      sell.sorted = true
      SortSell()
    end
  end
  ui.page, ui.follow = 1, true
  if #sell.rows == 0 then
    Say("Nothing in your bags can go on the auction house.", true)
  else
    Say(("Checking prices for %d things in your bags..."):format(#searching), true)
  end
  Refresh()
end

-- Bags changed: update amounts, and mark what's gone (moved items are found again when posting).
function Revalidate()
  if sell.state or #sell.rows == 0 then return end
  local slots = BagSlots()
  for _, row in ipairs(sell.rows) do
    if row.state ~= "posted" and row.state ~= "gone" then
      local byBag, n = CountByBag(row, slots)
      if n == 0 then
        row.state = "gone"
      elseif row.commodity then
        row.count, row.inBag = n, byBag
      end
    end
  end
end

-- The next ticked line to post, of those the list shows (all bags, or the one picked): first the ones
-- Itemdex priced, then the ones it held back, for you to post anyway or skip (the second result says
-- it's one of those).
local function NextRow()
  local searching = false
  for _, row in ipairs(sell.rows) do
    if row.checked and row.price and Postable(row) then return row, false end
    if row.checked and row.state == "searching" and InView(row) then searching = true end
  end
  if searching or not settings.patient then return nil end  -- held-back lines: last, once every price is in
  for _, row in ipairs(sell.rows) do
    if row.checked and Postable(row) then return row, true end
  end
  return nil
end

-- The line Post acts on: the one you clicked, ticked or not, while it can still go up; else the
-- next ticked one (NextRow). The second result says Itemdex holds it back: Post anyway.
function Chosen()
  local row = sell.chosen
  if row and Postable(row) then return row, not row.price end
  sell.chosen = nil
  return NextRow()
end

-- You may know a thing better than a week of data does: ask so many percent more (or less) for the one
-- that's next. It counts for this item from now on, until you take it back.
function My.Nudge(percent)
  local row = Chosen()
  if not row or not row.price or not row.offers or sell.state then return end
  local mine = math.floor((tonumber(settings.mine[row.key]) or 1) * 100 + 0.5) + percent
  mine = math.min(math.max(mine, 20), 1000)
  settings.mine[row.key] = mine ~= 100 and mine / 100 or nil
  Reprice(row, row.offers)
  sell.chosen = row  -- it stays the next one
  Say(mine == 100 and ("%s is back at Itemdex's own price, %s."):format(RowName(row), Money(row.price or 0))
    or ("%s goes up at %s now. Itemdex remembers that for this item."):format(RowName(row), Money(row.price or 0)), true)
  Refresh()
end

-- A click on a Sell line makes it the next one to post (again to let go). A skipped line comes back.
function Choose(row)
  if not row or sell.state then return end
  if row.state == "skipped" then row.state = "ready" end
  if row.state == "searching" then
    return Say("Still checking the price of " .. RowName(row) .. ". Click it again in a moment.", true)
  elseif row.state ~= "ready" then
    return
  end
  sell.chosen = sell.chosen ~= row and row or nil
  if Refresh then Refresh() end
end

function ClearPost()
  sell.pending, sell.state = nil, nil
  ui.follow = true
end

-- The auction house turns posts down when they come too fast ("You're doing that too fast", "The
-- Auction House is busy"). So Post waits sell.gap seconds after each post (POST_GAP), and after a
-- refusal twice as long (up to POST_BACKOFF) for the rest of the visit. It only waits: the next
-- post is still your click.
function PostWait()
  return math.max(0, (sell.readyAt or 0) - GetTime())
end

local function Stale(row)
  return row.decidedAt and GetTime() - row.decidedAt > STALE
end

-- The auction house takes one request at a time, and turns down a post while a search is out. So while
-- you're pressing the button, searches run in the waits between posts and leave it free when your next
-- press is due. Stop pressing for a few seconds and they all go on.
function My.PressDue()
  if GetTime() - (ui.pressed or -math.huge) > 6 then return false end
  if ui.tab == "sell" then
    local row = Chosen()
    return not sell.state and PostWait() < 0.7 and row ~= nil and not Stale(row)
  end
  return not buy.state and NextOffer() ~= nil
end

local function Pause()
  local at = GetTime() + sell.gap
  sell.readyAt = at
  C_Timer.After(sell.gap + 0.01, function()  -- the button turns back on the moment the wait is over
    if sell.readyAt == at and Refresh then Refresh() end
  end)
end

function TooFast(text)
  if type(text) ~= "string" then return false end
  if text == ERR_GENERIC_THROTTLE or text == ERR_AUCTION_HOUSE_BUSY then return true end
  local lower = text:lower()
  return (lower:find("too fast", 1, true) or lower:find("too quickly", 1, true) or lower:find("busy", 1, true)) ~= nil
end

-- A post the auction house refused for coming too fast: nothing went up.
function Refused(p)
  ClearPost()
  sell.gap = math.min(POST_BACKOFF, math.max(POST_GAP * 2, sell.gap * 2))
  Pause()
  Say(("The auction house says you're posting too fast, so %s wasn't posted. Post turns back on in %d s; "
    .. "Itemdex waits that long between posts for the rest of this visit."):format(p.name, math.ceil(sell.gap)))
  if Refresh then Refresh() end
end

function Posted(p, note)
  local row = p.row
  if row.commodity and p.bag ~= nil then  -- a stack from the bag shown: the line stays for the rest
    -- from the counts before the post: the bags may have told of it already (Revalidate)
    row.inBag[p.bag] = math.max(0, p.inBag - p.qty)
    row.done = row.done or {}
    row.done[p.bag] = (row.done[p.bag] or 0) + p.qty
    row.count = math.max(0, p.before - p.qty)
    if row.count <= 0 then
      row.state, row.count = "posted", 0
      for _, n in pairs(row.done) do row.count = row.count + n end  -- shown as all it put up
    end
  elseif not row.commodity and row.count > 1 then
    row.count = row.count - 1  -- a stack of non-commodity items goes up one at a time
  else
    row.state = "posted"
  end
  if sell.chosen == row and not Postable(row) then sell.chosen = nil end
  visit.posted = visit.posted + p.qty
  if My.auctions then My.auctions = My.auctions + 1 end
  Log("post", p.name, row.key, p.qty, p.price, p.price * p.qty)
  RecordPost(p)
  ClearPost()
  Pause()  -- the next post waits a moment: the auction house refuses posts that come too fast
  Say(("Posted %d x %s at %s each (%s)%s%s."):format(p.qty, p.name, Money(p.price), DurationLabel(p.duration),
    p.anyway and ", posted anyway" or "", note or ""))
  if Refresh then Refresh() end
end

-- After a post call: give up after WAIT seconds. Items that left your bags count as posted.
local function WaitForPost(p)
  p.stage = (p.stage or 0) + 1
  local stage = p.stage
  C_Timer.After(WAIT, function()
    if sell.pending ~= p or p.stage ~= stage or sell.state ~= "posting" then return end
    if CountInBags(p.row) <= p.before - p.qty then
      Posted(p, " (no answer from the auction house, but the items left your bags)")
    else
      ClearPost()
      Pause()
      Say("No answer from the auction house, and " .. p.name .. " is still in your bags. Click Sell to try again.")
    end
    if Refresh then Refresh() end
  end)
end

-- The game's own "confirm posting" popup can't confirm an addon's post (its Accept only confirms
-- posts made in the game's window), so Itemdex asks in its own window and closes that popup.
function HideGamePostWarning()
  C_Timer.After(0, function()
    if StaticPopup_Visible and StaticPopup_Visible("AUCTION_HOUSE_POST_WARNING") then
      StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING")
    end
  end)
end

function WarningText()
  local text = CONFIRM_AUCTION_POSTING_TEXT or "The game asks you to confirm this post."
  return (text:gsub("|n", " "))
end

function Deposit(row, qty, length)
  local ok, v
  if row.commodity then
    ok, v = pcall(AH.CalculateCommodityDeposit, row.itemID, length, qty)
  else
    ok, v = pcall(AH.CalculateItemDeposit, ItemLocation:CreateFromBagAndSlot(row.bag, row.slot), length, 1)
  end
  return ok and tonumber(v) or nil
end

-- How long the next auction runs, and its deposit: as long as you set, or shorter while you can't pay that much.
-- Rather up for 8 hours than not at all: a day's costs three times as much up front.
function My.Length(row, qty)
  for length = settings.duration, 2, -1 do
    local deposit = Deposit(row, qty, length)
    if not deposit or deposit <= GetMoney() then return length, deposit end
  end
  return 1, Deposit(row, qty, 1)
end

function My.DepositText(length, deposit)
  if not deposit or deposit <= 0 then return "" end
  return " · deposit " .. Money(deposit) .. (length < settings.duration and " · your gold doesn't cover a longer one" or "")
end

local function Recheck(row)
  row.state, row.price, row.reason, row.alt, row.altWhy, row.guessed = "searching", nil, nil, nil, nil, nil
  SearchRows({ row }, sell.token)
end

function PostClick()  -- runs from your click: at most one post call per click
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  local p = sell.pending
  if sell.state == "confirm" and p then  -- the game asked to confirm this post
    local loc, n = Locate(p.row)
    if not loc or n < p.qty then
      ClearPost()
      Say(p.name .. " isn't in your bags as it was any more. Nothing was posted.")
      return Refresh()
    end
    sell.state = "posting"
    p.before = CountInBags(p.row)
    if p.commodity then
      AH.ConfirmPostCommodity(loc, p.duration, p.qty, p.price)
    else
      AH.ConfirmPostItem(loc, p.duration, 1, nil, p.price)
    end
    WaitForPost(p)
    return Refresh()
  end
  if buy.state or sell.state then return end  -- waiting for the auction house: the button is off anyway
  if PostWait() > 0 then  -- the button says "Wait"; a key binding or a quick double click still lands here
    Say(("Wait %d s: the auction house refuses posts that come too fast."):format(math.ceil(PostWait())), true)
    return Refresh()
  end
  local row, anyway = Chosen()
  if not row then
    Say("Nothing ticked is ready to post. Tick items in the list or click a line, or click Scan bags.")
    return Refresh()
  end
  if anyway and not row.alt then
    Say("Itemdex has no price to suggest for " .. RowName(row) .. ". Post it from the auction house's own Sell tab, or Skip it.")
    return Refresh()
  end
  local loc, n, total = Locate(row)
  local bag = ShownBag()
  if not loc then
    local byBag, all = CountByBag(row)
    if row.commodity and all > 0 then  -- not in the bag shown any more, but still in another
      row.count, row.inBag = all, byBag
      Say(RowName(row) .. " isn't in " .. BagName(bag) .. " any more. Click Sell for the next one.")
    else
      row.state = "gone"
      Say(RowName(row) .. " isn't in your bags any more, so it was skipped. Click Sell for the next one.")
    end
    return Refresh()
  end
  if row.commodity and total ~= Units(row) then
    local byBag, all = CountByBag(row)
    row.count, row.inBag = all, byBag
    Say(("You have %d x %s%s now. Check the line above, then click Sell again."):format(Units(row), RowName(row),
      bag ~= nil and (" in " .. BagName(bag)) or ""))
    return Refresh()
  end
  if Stale(row) then  -- this one, and every other as old: all at once
    local n = 0
    for _, r in ipairs(sell.rows) do
      if r == row or (r.checked and r.state == "ready" and Stale(r)) then
        Recheck(r)
        n = n + 1
      end
    end
    Say(n == 1 and ("The price for " .. RowName(row) .. " is over 10 minutes old; checking it again. Click Sell once it shows a price.")
      or ("%d prices are over 10 minutes old; checking them again. Click Sell once the next one shows."):format(n))
    return Refresh()
  end
  local qty = row.commodity and n or 1
  local length, deposit = My.Length(row, qty)
  if deposit and deposit > GetMoney() then
    return Say("You need " .. Money(deposit) .. " for the deposit on " .. RowName(row) .. ".")
  end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    return Say("The auction house is busy for a moment. Click Sell again.")
  end
  p = { row = row, name = RowName(row), commodity = row.commodity, qty = qty, price = anyway and row.alt or row.price,
        anyway = anyway, duration = length, at = GetTime(), before = CountInBags(row),
        deposit = deposit, bag = row.commodity and bag or nil, inBag = total }  -- while the item is still in the bag
  sell.pending = p
  local needsConfirmation
  if row.commodity then
    needsConfirmation = AH.PostCommodity(loc, p.duration, qty, p.price)  -- every stack, price each
  else
    needsConfirmation = AH.PostItem(loc, p.duration, 1, nil, p.price)  -- one at a time
  end
  if needsConfirmation then
    sell.state = "confirm"
    HideGamePostWarning()
    Say("The game asks you to confirm this post: " .. WarningText() .. " Click Confirm post to post it anyway, or Skip.")
  else
    sell.state = "posting"  -- the game answers AUCTION_HOUSE_AUCTION_CREATED, or an error
    WaitForPost(p)
  end
  Refresh()
end

function SkipSell()
  if sell.state == "posting" then return end
  local row
  if sell.state == "confirm" then
    row = sell.pending.row
    ClearPost()
  else
    row = Chosen()
  end
  if not row then return end
  row.state = "skipped"
  if sell.chosen == row then sell.chosen = nil end
  ui.follow = true
  Say("Skipped " .. RowName(row) .. ". Click its line to bring it back.", true)
  Refresh()
end

function ToggleSell(row, checked)
  if not row then return end
  row.checked = checked and true or false
  settings.sell[row.key], settings.vendor[row.key] = row.checked, row.vendor and row.checked and true or nil
  Refresh()
end
end  -- selling

-- the window -----------------------------------------------------------------------------------
-- window: what later sections use is declared here; the rest lives in the do ... end below. WoW's Lua
-- allows a file's main body 200 local variables alive at once, and a block's go when it ends.
local Safely, Help, Act, Skip, MakeWindow, PlaceWindow, Toggle, MakeAHButton
do  -- window

local function BuyLines()
  local out, nextOffer = {}, NextOffer()
  for _, o in ipairs(buy.offers) do
    local qty, total, why = Fit(o)
    local detail
    if qty > 0 then
      detail = Money(total / qty) .. " each" .. (qty > 1 and (" = " .. Money(total)) or "")
        .. (why and (" " .. GREY .. "(" .. why .. ")|r") or "")
    else
      detail = Money(o.price) .. " each " .. GREY .. "(" .. (why or "skipped") .. ")|r"
    end
    out[#out + 1] = { icon = Icon(o.entry.item), name = Count(qty > 0 and qty or o.qty) .. OfferName(o), detail = detail,
                      link = o.link, itemID = o.entry.item, isNext = o == nextOffer, dim = qty == 0 }
  end
  for _, n in ipairs(buy.notes) do
    out[#out + 1] = { icon = Icon(n.entry.item), name = ItemName(n.entry.item, n.entry.name),
                      detail = GREY .. n.text .. "|r", itemID = n.entry.item, dim = true }
  end
  return out
end

-- A Sell line's average: its own, else similar gear's (marked ~), else the rough guess (marked ?)
-- that only a Post anyway price leans on, else nil.
local function LineAverage(row)
  local avg = settings.patient and Average(row.itemID, row.suffix) or My.Worth(row.itemID, row.suffix)
  if avg then return Money(avg) end
  local sim = Similar(row)
  if sim and sim.avg then return "~" .. Money(sim.avg) end
  local guess = Guess(row)
  if guess then return GREY .. "?" .. Money(guess) .. "|r" end
  return nil
end

-- Each line: its mark, then three prices: what it goes up at today (grey: only if you post it
-- anyway), the cheapest someone else asks now, and its average. Why lives in the line's tooltip.
-- With one bag shown, only its lines, and a trade good's units in it.
local function SellLines()
  local out, nextRow = {}, Chosen()
  local none = GREY .. "–|r"
  local bag = ShownBag()
  for _, row in ipairs(sell.rows) do
   if InView(row) then
    local units = Units(row)
    local doneHere = bag ~= nil and row.commodity and units == 0 and row.done and row.done[bag]  -- its stacks there went up
    local detail, mark, cols
    if row.state == "searching" then
      detail, mark = GREY .. "checking the auction house...|r", MARK_WAIT
    elseif row.state == "posted" or doneHere then
      detail, mark = GREEN .. "posted|r", MARK_YES
      if doneHere then units = doneHere end
    elseif row.state == "gone" then
      detail = GREY .. "no longer in your bags|r"
    elseif row.state == "skipped" then
      detail = GREY .. "skipped: click to bring it back|r"
    else
      local low = row.offers and CheapestOther(row, row.offers)
      local list = row.price and Money(row.price) or (row.vendor and "|cffffd100to a vendor|r")
        or (row.alt and (GREY .. (row.guessed and "?" or "") .. Money(row.alt) .. "|r")) or none
      local lowest = (row.similarLow and (not low or row.similarLow < low)) and ("~" .. Money(row.similarLow))  -- similar gear set the price
        or (low and Money(low)) or (row.offers and (GREY .. "none|r")) or none
      cols = { list, lowest, LineAverage(row) or none }
      mark = row.price and MARK_YES or MARK_NO
    end
    out[#out + 1] = { icon = row.icon, name = Count(units) .. RowName(row), detail = detail, mark = mark,
                      cols = cols, link = row.link, itemID = row.itemID, isNext = row == nextRow, row = row,
                      dim = not row.checked or doneHere or (row.state ~= "ready" and row.state ~= "searching"),
                      check = row.state ~= "posted" and row.state ~= "gone" and not doneHere }
   end
  end
  return out
end

-- The box over the list's boxes ticks (or unticks) every line shown: every bag's, or the one shown.
-- Itemdex remembers each, as if you'd ticked it yourself.
local function TickAll(on)
  local n = 0
  for _, line in ipairs(SellLines()) do
    if line.check then
      line.row.checked = on and true or false
      settings.sell[line.row.key], settings.vendor[line.row.key] = line.row.checked, line.row.vendor and line.row.checked and true or nil
      n = n + 1
    end
  end
  ui.follow = true
  Say(on and ("Ticked all %d. Post puts them up one per click, from the top (or one per press of your Itemdex key)."):format(n)
    or ("Unticked all %d."):format(n), true)
  Refresh()
end

-- A bag button: show (and post) only that bag's lines; again, or All, for every bag.
local function ShowBag(bag)
  if sell.state then return end
  settings.bag = (bag ~= nil and ShownBag() ~= bag) and bag or nil
  sell.chosen = nil
  ui.page, ui.follow = 1, true
  local shown = ShownBag()
  Say(shown ~= nil and ("Showing only %s: Post puts up only what's ticked in it."):format(BagName(shown))
    or "Showing every bag.", true)
  Refresh()
end

local function BagTooltip(owner)
  local bag = owner.bag
  if bag == nil then return end
  local lines, ticked = 0, 0
  for _, row in ipairs(sell.rows) do
    local here = row.commodity and (row.inBag[bag] or 0) > 0 or (not row.commodity and row.bag == bag)
    if here and row.state ~= "posted" and row.state ~= "gone" then
      lines = lines + 1
      if row.checked then ticked = ticked + 1 end
    end
  end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(BagName(bag), 1, 1, 1)
  GameTooltip:AddLine(("%d to sell in it, %d ticked."):format(lines, ticked), 1, 0.82, 0, true)
  GameTooltip:AddLine(ShownBag() == bag and "Click to show every bag again."
    or "Click to show only this bag. Post then puts up only what's ticked in it.", 1, 0.82, 0, true)
  GameTooltip:Show()
end

-- Under the item's own tooltip on the Sell tab: what Itemdex compared the line with.
local function CompareTooltip(row)
  local d = Data()
  if not d or row.state ~= "ready" then return end
  local function Line(label, text) GameTooltip:AddLine(label .. "|cffffffff" .. text .. "|r", 1, 0.82, 0, true) end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Itemdex compared it with", 0.4, 0.8, 1)
  local avg = Average(row.itemID, row.suffix)
  Line("Its average: ", avg and Money(avg) or "none yet")
  -- this item on the auction house now (the scan), and its other suffixes
  local same, bySuffix = {}, {}
  for _, o in ipairs(row.offers or {}) do
    if o.others > 0 then
      if o.commodity or o.suffix == row.suffix then
        if #same < 3 then same[#same + 1] = Money(o.price) end
      else
        local name = (o.suffix and type(d.suffixes) == "table" and d.suffixes[o.suffix]) or "no suffix"
        if not bySuffix[name] or o.price < bySuffix[name] then bySuffix[name] = o.price end
      end
    end
  end
  Line("Listed by others now: ", #same > 0 and table.concat(same, ", ") or "none")
  if not row.commodity then
    local others = {}
    for name, price in pairs(bySuffix) do others[#others + 1] = { name = name, price = price } end
    table.sort(others, function(a, b) return a.price < b.price end)
    local shown = {}
    for i = 1, math.min(3, #others) do shown[i] = others[i].name .. " " .. Money(others[i].price) end
    if #shown > 0 then Line("Other suffixes now: ", table.concat(shown, ", ")) end
    local sim, why = Similar(row)
    if sim then
      Line(("Similar gear, item level %d, required level %d to %d: "):format(sim.itemLevel, sim.from, sim.to),
        sim.avg and ("average %s over %d item%s"):format(Money(sim.avg), sim.n, sim.n == 1 and "" or "s") or "no average yet")
      if not sim.fresh then
        Line("Their listings: ", "not used, the website saw them " .. Since(sim.listed))
      elseif sim.low then
        Line("Cheapest listed " .. Since(sim.listed) .. ": ", sim.lowName .. " at " .. Money(sim.low))
      else
        Line("Cheapest listed: ", "none, " .. Since(sim.listed))
      end
    elseif row.suffix then
      Line("Similar gear: ", why == "old" and "your Data.lua is older than the addon: download a fresh one"
        or "nothing with exactly the same stats")
    end
  end
  if row.price then
    Line("So: ", "post at " .. Money(row.price) .. (row.reason and (", " .. row.reason) or ""))
  else
    Line("So: ", "won't post, " .. tostring(row.reason or "?"))
    Line("Post it anyway (click the line, then Post) at: ",
      row.alt and (Money(row.alt) .. ", " .. row.altWhy) or "no price to suggest")
  end
end

-- The legend above the Sell list, on hover: the marks, the columns, and the selling rules' numbers.
local function LegendTooltip(owner)
  local yes, no = "|T" .. MARK_YES .. ":0|t", "|T" .. MARK_NO .. ":0|t"
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText("The Sell list", 1, 1, 1)
  for _, text in ipairs({
    yes .. " Itemdex posts it at List today when you click Sell.",
    no .. " Itemdex holds it back, for now. Hover the line to see why.",
    "Ticked lines go up one per click of Post: " .. yes .. " lines first, then " .. no
      .. " lines, so you can post them anyway (grey List today) or Skip.",
    "Click any line, ticked or not, to make it the next one Post puts up. Click it again to let go.",
    ("Lowest now: the cheapest anyone else asks for this very item (~: a similar item, same stats, slot and type, "
      .. "that set the price). Usual: what it goes for lately (~: similar gear's, when it has none of its own; "
      .. "?: a rough guess from gear with the same suffix up to %d levels lower, which only a grey Post anyway "
      .. "price leans on)."):format(SIMILAR_LEVELS),
    settings.patient and ("Rules: nobody else lists it: %d%% of the average, or 1c under a similar item listed above it "
      .. "· others list it within %d%% of the average or under: wait · else 1c under the cheapest (by %s). /itemdex help "
      .. "lists the commands."):format(settings.high, settings.band, Money(settings.undercut))
      or ("How it sets List today: %d%% under the usual price, or %d%% over it when it sells fast and few are up. 1c under a "
      .. "cheaper seller, unless they ask so little that they'll be bought anyway. Came back unsold? Mostly somebody went under "
      .. "you, or bad luck: the same again. After %d times, %d%% less each time."):format(
      100 - FAST.start * 100 + 0.5, FAST.scarce * 100 - 100, FAST.tries, 100 - FAST.drop * 100),
    "Know better? The +10% and -10% buttons change the price of the one that's next, and Itemdex remembers that for the item.",
    not settings.patient and "To a vendor: one pays so much that the auction house would leave you less, after its fees and the wait." or nil,
  }) do
    GameTooltip:AddLine(text, 1, 0.82, 0, true)
  end
  GameTooltip:Show()
end

-- With nothing left to sell or buy: what to do now.
local function AllDone(d)
  local waiting, forVendor = My.Waiting(), 0
  if waiting > 0 then
    return ("%d thing%s wait%s in your mailbox: take them out, then come back to sell them."):format(waiting,
      waiting == 1 and "" or "s", waiting == 1 and "s" or "")
  end
  for _, row in ipairs(sell.rows) do
    if row.vendor and row.checked and row.state == "ready" then forVendor = forVendor + 1 end
  end
  local also = forVendor > 0 and (" %d thing%s to sell to a vendor."):format(forVendor, forVendor == 1 and "" or "s") or ""
  local due = d and d.sync and (tonumber(d.due) or 0) + SYNC_LAG or 0
  if Newer(d) then return "New prices are in: click Refresh, then open the auction house again." end
  if due > time() then return "All done for now. New prices come at " .. date("%H:%M", due) .. "." .. also end
  return "All done for now." .. also
end

-- What the big button does next, in words: preview text, button label, button on.
local function BuyPreview(d)
  local p = buy.pending
  if buy.state == "quote" then
    return ("Getting the final price for %d x %s..."):format(p.qty, p.name), "Getting price...", false
  elseif buy.state == "confirm" then
    local secs = AH.GetQuoteDurationRemaining and AH.GetQuoteDurationRemaining()
    return ("Final price: %d x %s for %s (%s each).\nClick Confirm to pay it%s, or Skip."):format(p.qty, p.name,
      Money(p.quote), Money(p.quote / p.qty), secs and (" within " .. math.ceil(secs) .. " s") or ""),
      "Confirm " .. Money(p.quote), true
  elseif buy.state == "buying" then
    return ("Buying %d x %s for %s..."):format(p.qty, p.name, Money(p.quote or p.total)), "Buying...", false
  end
  local o, qty, total = NextOffer()
  if o then
    local after = 0
    for _, x in ipairs(buy.offers) do
      if x ~= o and Fit(x) > 0 then after = after + 1 end
    end
    local sells = tonumber(o.entry.sells)
    return ("Next: buy %d x %s at %s each = %s"):format(qty, OfferName(o), Money(total / qty), Money(total))
      .. "\n" .. GREY .. (sells and ("Should sell for about " .. Money(sells) .. " each") or ("Your max: " .. Money(o.entry.max) .. " each"))
      .. (after > 0 and (" · " .. after .. " more after this") or "") .. "|r", "Buy", true
  end
  if not d then return "", "Buy", false end
  if not ahOpen then return "Open the auction house to start.", "Buy", false end
  if buy.done < buy.total then return "Scanning your list...", "Buy", false end
  if not buy.scanned and My.Stock() < settings.limit then return "Click Scan list to look for your shopping list.", "Buy", false end
  return NothingToBuy() .. "\n" .. GREY .. AllDone(d) .. "|r", "Buy", false
end

local function SellPreview(d)
  local p = sell.pending
  if sell.state == "confirm" then
    return ("Confirm: post %d x %s at %s each (%s)?\n"):format(p.qty, p.name, Money(p.price), DurationLabel(p.duration))
      .. GREY .. WarningText() .. "|r", "Confirm", true
  elseif sell.state == "posting" then
    return ("Posting %d x %s at %s each..."):format(p.qty, p.name, Money(p.price)), "Posting...", false
  end
  local row, anyway = Chosen()
  if row and anyway then  -- Itemdex held it back: yours to post anyway, or skip
    local qty = PostQty(row)
    if not row.alt then
      return ("Itemdex won't post %d x %s and has no price to suggest."):format(qty, RowName(row))
        .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?")
        .. ". Post it from the auction house's own Sell tab, or Skip.|r", "Post anyway", false
    end
    local length, deposit = My.Length(row, qty)
    return ("Post anyway? %d x %s at %s each%s (%s)"):format(qty, RowName(row), Money(row.alt),
      row.guessed and ", a rough guess" or "", DurationLabel(length))
      .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?") .. My.DepositText(length, deposit) .. "|r", "Post anyway", true
  end
  if row then
    local qty = PostQty(row)
    local length, deposit = My.Length(row, qty)
    return ("Next: post %d x %s at %s each (%s)"):format(qty, RowName(row), Money(row.price), DurationLabel(length))
      .. "\n" .. GREY .. row.reason .. My.DepositText(length, deposit) .. "|r", "Sell", true
  end
  if not d then return "", "Sell", false end
  if not ahOpen then return "Open the auction house to start.", "Sell", false end
  for _, r in ipairs(sell.rows) do
    if r.state == "searching" then return "Checking prices...", "Sell", false end
  end
  if not sell.scanned then return "Click Scan bags to price what's in your bags.", "Sell", false end
  if visit.posted == 0 and #sell.rows == 0 then return AllDone(d), "Sell", false end
  return "Nothing ticked is left to sell. Tick a line, or click it.\n" .. GREY .. AllDone(d) .. "|r", "Sell", false
end

local function Summary(d)
  if not d then return "" end
  if ui.tab == "buy" then
    local picked = Picked(d)
    if picked == NOTHING then
      return "Nothing to buy: pick a list with the button above.\n" .. GREY .. ("Bought %d this visit"):format(visit.bought) .. "|r"
    end
    local budget = Budget()
    local line = ("You can spend %s · %d of %d things to sell"):format(Money(My.Purse()), My.Stock(), settings.limit)
    if budget > 0 then
      line = ("Budget %s%s · spent %s · left %s"):format(Money(budget), picked.daily and " a day" or "", Money(Spent()), Money(Left()))
    end
    local second = ("Bought %d this visit"):format(visit.bought)
      .. ((#Lists(d) < 2 and type(d.basket) == "string") and (" · list: " .. d.basket) or "")
    if buy.done < buy.total then second = second .. (" · scanning %d/%d..."):format(buy.done, buy.total) end
    return line .. "\n" .. GREY .. second .. "|r"
  end
  local waiting, ticked = 0, 0
  for _, r in ipairs(sell.rows) do
    if r.state == "searching" then waiting = waiting + 1 end
    if r.checked and InView(r) and (r.state == "searching" or Postable(r)) then ticked = ticked + 1 end
  end
  local line = ("%d ticked · %d listed this visit · %d of %d things to sell"):format(ticked, visit.posted, My.Stock(), settings.limit)
  if waiting > 0 then line = ("%d ticked · checking prices, %d to go..."):format(ticked, waiting) end
  return line  -- one line: the list's legend and column names sit under it (hover the legend for the rules)
end

-- One button for everything: when nothing's left to do on this tab and there is on the other, the
-- window goes there by itself, and the button rests a moment so a quick press can't do something you
-- haven't read. Not while you look at a tab you clicked: until your next press.
local function Advance()
  if not (ui.auto and ahOpen) or buy.state or sell.state then return end
  local pricing = false
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "searching" and InView(row) then pricing = true end
  end
  local toSell = pricing or Chosen() ~= nil
  local toBuy = buy.done < buy.total or NextOffer() ~= nil
  local go = ui.tab == "sell" and not toSell and toBuy and "buy" or ui.tab == "buy" and not toBuy and toSell and "sell"
  if not go then return end
  ui.tab, ui.page, ui.follow = go, 1, true
  ui.rest = GetTime() + FAST.pause
  C_Timer.After(FAST.pause + 0.05, function() Refresh() end)
end

Refresh = function()
  if not frame or not frame:IsShown() then return end
  Advance()
  local d, why = Data()
  local busy = (buy.state or sell.state) and true or false
  local newer = Newer(d)
  local selling = ui.tab == "sell"
  w.info:SetText(d and (GREY .. "Prices for|r " .. tostring(d.house or "?") .. GREY .. " · made " .. Age(d) .. "|r"
    .. (newer and (GREEN .. " · newer ones are in|r") or "")) or (RED .. why .. "|r"))
  for name, b in pairs(w.tabs) do
    if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  w.duration:SetShown(selling)
  w.duration:SetText(DurationLabel(settings.duration))
  w.duration:SetEnabled(not sell.state)
  local lists = Lists(d)
  w.list:SetShown(not selling and #lists > 1)  -- a file from Itemdex Sync: every list, to pick from
  w.list:SetText(d and #lists > 1 and Picked(d).name or "")
  w.list:SetEnabled(not busy)
  if selling or busy or #lists < 2 then w.menu:Hide() end
  w.scan:SetText(selling and "Scan bags" or "Scan list")
  w.scan:SetEnabled(ahOpen and d ~= nil and not busy)
  w.summary:SetText(Summary(d))

  local lines = selling and SellLines() or BuyLines()
  local rows = ui.rows
  local pages = math.max(1, math.ceil(#lines / rows))
  if ui.follow then  -- after a scan, buy, post or skip: show the page with the next one
    ui.follow = false
    for i, line in ipairs(lines) do
      if line.isNext then
        ui.page = math.ceil(i / rows)
        break
      end
    end
  end
  ui.page = Clamp(ui.page, 1, pages)
  w.pageText:SetText(ui.page .. " / " .. pages)
  w.prev:SetEnabled(ui.page > 1)
  w.nextPage:SetEnabled(ui.page < pages)
  w.header:SetShown(selling)
  w.keep:SetShown(not selling)
  w.keep:SetText("Keep " .. math.floor(settings.keep / 10000) .. "g")
  w.limit:SetShown(not selling)
  w.limit:SetText("Limit " .. settings.limit)
  w.sort:SetShown(selling)
  w.sort:SetText(SORTS[settings.sort] or SORTS.ready)
  w.sort:SetEnabled(not sell.state)
  -- the bag buttons: every bag with something to sell, the one shown lit
  local shown, bagsShown = ShownBag(), selling and #sell.bagList > 1
  w.allBags:SetShown(bagsShown)
  w.allBags:SetEnabled(not sell.state)
  if shown == nil then w.allBags:LockHighlight() else w.allBags:UnlockHighlight() end
  for i, b in ipairs(w.bags) do
    local bag = bagsShown and sell.bagList[i] or nil
    b.bag = bag
    b:SetShown(bag ~= nil)
    if bag ~= nil then
      b.icon:SetTexture(BagIcon(bag))
      b.icon:SetDesaturated(shown ~= nil and shown ~= bag)
      if shown == bag then b:LockHighlight() else b:UnlockHighlight() end
      b:SetEnabled(not sell.state)
    end
  end
  -- the box over the list's boxes: ticked when every line shown is
  local tickable, ticked = 0, 0
  for _, line in ipairs(selling and lines or {}) do
    if line.check then
      tickable = tickable + 1
      if line.row.checked then ticked = ticked + 1 end
    end
  end
  w.all:SetChecked(tickable > 0 and ticked == tickable)
  w.all:SetEnabled(tickable > 0 and not busy)
  for r = 1, rows do
    local row, line = w.rows[r], lines[(ui.page - 1) * rows + r]
    if line then
      row.icon:SetTexture(line.icon or 134400)
      row.icon:SetDesaturated(line.dim and true or false)
      row.name:SetText(line.name)
      row.name:SetAlpha(line.dim and 0.6 or 1)
      row.detail:SetText(line.detail or "")
      row.detail:SetPoint("BOTTOMLEFT", line.mark and 68 or 52, 2)
      row.detail:SetShown(line.cols == nil)
      row.mark:SetShown(line.mark ~= nil)
      if line.mark then row.mark:SetTexture(line.mark) end
      for c = 1, 3 do
        row.cols[c]:SetText(line.cols and line.cols[c] or "")
        row.cols[c]:SetShown(line.cols ~= nil)
        row.cols[c]:SetAlpha(line.dim and 0.6 or 1)
      end
      row.bg:SetShown(line.isNext and true or false)
      row.check:SetShown(line.check and true or false)
      row.check:SetChecked(line.row and line.row.checked or false)
      row.check:SetEnabled(not busy)
      row.link, row.itemID, row.data = line.link, line.itemID, line.row
      row:Show()
    else
      row:Hide()
    end
  end

  local text, label, enabled
  if ui.tab == "buy" then
    text, label, enabled = BuyPreview(d)
    if sell.state then enabled = false end
  else
    text, label, enabled = SellPreview(d)
    if buy.state then enabled = false end
    if enabled and not sell.state and PostWait() > 0 then  -- a moment between posts (POST_GAP)
      label, enabled = ("Wait %d s"):format(math.ceil(PostWait())), false
    end
  end
  if enabled and (ui.rest or 0) > GetTime() then  -- just here from the other tab
    label, enabled = ui.tab == "buy" and "Now buying..." or "Now selling...", false
  end
  local own = selling and not sell.state and Chosen()
  for _, b in ipairs({ w.more, w.less }) do
    b:SetShown(selling)
    b:SetEnabled(own and own.price ~= nil and own.offers ~= nil or false)
  end
  w.preview:SetText(text)
  w.action:SetText(label)
  w.action:SetEnabled(enabled and ahOpen and d ~= nil)
  local skippable
  if ui.tab == "buy" then
    skippable = buy.state == "confirm" or (not buy.state and NextOffer() ~= nil)
  else
    skippable = sell.state == "confirm" or (not sell.state and Chosen() ~= nil)
  end
  w.skip:SetEnabled(skippable and ahOpen)
  w.save:SetShown(newer or visit.bought > 0 or visit.posted > 0)
  w.save:SetText(newer and "Refresh" or "Save")
  w.save:SetEnabled(not busy)
  w.message:SetText(ui.message)
end

local function Button(parent, text, width, height, name)
  local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
  b:SetSize(width, height or 22)
  b:SetText(text)
  return b
end

local function Tooltip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Click handlers report errors in chat instead of leaving the window half-updated.
function Safely(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      Say("error: " .. tostring(err))
      if Refresh then Refresh() end
    end
  end
end


local function ShowTab(tab)
  ui.tab, ui.page, ui.follow, ui.auto, ui.rest = tab, 1, true, false, 0  -- you're looking: stay here
  w.menu:Hide()
  if tab == "sell" and ahOpen and not sell.scanned and not sell.state and Data() then ScanBags() end
  Refresh()
end

-- The big button, and Skip: what they do on the tab shown. A key bound to them does the same (ItemdexNext).
function Act()
  if (ui.rest or 0) > GetTime() then return end
  ui.auto, ui.pressed = true, GetTime()
  if ui.tab == "buy" then BuyClick() else PostClick() end
end

function Skip()
  ui.auto = true
  if ui.tab == "buy" then SkipBuy() else SkipSell() end
end

-- The List button's menu (Buy tab): which list Buy buys from. Itemdex Sync makes the ready-made ones
-- anew every hour, and puts them all in the file.
local function PickList(key)
  local d = Data()
  w.menu:Hide()
  if not d or buy.state then return end
  settings.basket, settings.basketFrom = key, type(d.pick) == "string" and d.pick or "none"
  buy.token = NewToken(buy.token)  -- the last list's searches no longer count
  wipe(buy.offers)
  wipe(buy.notes)
  buy.total, buy.done, buy.scanned = 0, 0, false
  ui.page, ui.follow = 1, true
  local picked = Picked(d)
  if picked == NOTHING then
    Say("Buying nothing. The Sell tab still works.", true)
  elseif ahOpen then
    Say("Buying from " .. picked.name .. ".", true)
    return ScanList()
  else
    Say("Buying from " .. picked.name .. " at the auction house.", true)
  end
  Refresh()
end

local function ListMenu()
  local d = Data()
  local lists = Lists(d)
  local picked = d and Picked(d)
  for i, l in ipairs(lists) do
    local b = w.menuItems[i]
    if not b then
      b = Button(w.menu, "", 236, 22)
      b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
      b:SetScript("OnClick", Safely(function(self) PickList(self.key) end))
      b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.name, 1, 1, 1)
        if self.about then GameTooltip:AddLine(self.about, 1, 0.82, 0, true) end
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      w.menuItems[i] = b
    end
    local n = #l.shopping
    b.key, b.name, b.about = l.key, l.name, type(l.text) == "string" and l.text or nil
    b:SetText(l == NOTHING and "Nothing: only sell" or ("%s: %d to buy"):format(l.name, n))
    if l == picked then b:LockHighlight() else b:UnlockHighlight() end
    b:Show()
  end
  for i = #lists + 1, #w.menuItems do w.menuItems[i]:Hide() end
  w.menu:SetHeight(12 + #lists * 24)
  w.menu:Show()
end

local function ListTooltip(owner)
  local d = Data()
  if not d then return end
  local picked = Picked(d)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText("Buying from: " .. picked.name, 1, 1, 1)
  if type(picked.text) == "string" then GameTooltip:AddLine(picked.text, 1, 0.82, 0, true) end
  GameTooltip:AddLine("Click to pick another list. Itemdex Sync makes the ready-made ones anew every hour "
    .. "(its window picks one too).", 1, 0.82, 0, true)
  GameTooltip:Show()
end

local function MakeRow(r)
  local row = CreateFrame("Button", nil, frame)
  row:SetHeight(ROW_H - 2)
  row:SetPoint("TOPLEFT", 14, ROW_TOP - (r - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", -14, ROW_TOP - (r - 1) * ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(1, 0.82, 0, 0.14)  -- the next one up
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(22, 22)
  row.check:SetPoint("LEFT", -2, 0)
  row.check:SetScript("OnClick", Safely(function(self) ToggleSell(row.data, self:GetChecked()) end))
  Tooltip(row.check, "Ticked: Post sells it. Itemdex remembers your choice for this item.")
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(22, 22)
  row.icon:SetPoint("LEFT", 24, 0)
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("TOPLEFT", 52, -2)
  row.name:SetPoint("RIGHT", -2, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.detail:SetPoint("BOTTOMLEFT", 52, 2)
  row.detail:SetPoint("RIGHT", -2, 0)
  row.detail:SetJustifyH("LEFT")
  row.detail:SetWordWrap(false)
  row.mark = row:CreateTexture(nil, "ARTWORK")  -- check mark: posts; X: held back
  row.mark:SetSize(12, 12)
  row.mark:SetPoint("BOTTOMLEFT", 52, 2)
  row.cols = {}
  for c = 1, 3 do  -- List today, Lowest now, Average: right-aligned under the header's names
    local col = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    col:SetSize(96, 12)
    col:SetPoint("BOTTOMRIGHT", -4 - (3 - c) * 100, 2)
    col:SetJustifyH("RIGHT")
    col:SetWordWrap(false)
    row.cols[c] = col
  end
  row:SetScript("OnClick", Safely(function(self)
    if ui.tab ~= "sell" or not self.data then return end
    if IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick and HandleModifiedItemClick(self.link) then
      return  -- shift-click links the item in chat, as anywhere in the game
    end
    Choose(self.data)
  end))
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.link then GameTooltip:SetHyperlink(self.link) elseif self.itemID then GameTooltip:SetItemByID(self.itemID) end
    if self.data and ui.tab == "sell" then pcall(CompareTooltip, self.data) end  -- a slip here mustn't lose the tooltip
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row:Hide()
  return row
end

-- Lines a page: as many as the window's height holds. Drag its corner to make it taller.
local function Layout()
  local height = tonumber(frame:GetHeight()) or HEIGHT
  ui.rows = Clamp(math.floor((height + ROW_TOP - BOTTOM) / ROW_H), 1, 60)
  for r = #w.rows + 1, ui.rows do w.rows[r] = MakeRow(r) end
  for r = ui.rows + 1, #w.rows do w.rows[r]:Hide() end
end

function MakeWindow()
  frame = CreateFrame("Frame", "ItemdexFrame", UIParent, "BasicFrameTemplateWithInset")
  local size = type(settings.size) == "table" and settings.size or {}
  frame:SetSize(Clamp(tonumber(size[1]) or WIDTH, WIDTH, MAX_WIDTH), Clamp(tonumber(size[2]) or HEIGHT, MIN_HEIGHT, MAX_HEIGHT))
  frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -100)
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:SetResizable(true)
  if frame.SetResizeBounds then frame:SetResizeBounds(WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT) end
  frame:EnableMouse(true)
  frame:EnableMouseWheel(true)
  frame:RegisterForDrag("LeftButton")
  if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint(1)
    settings.pos = { point, relPoint, x, y }  -- remembered for next time
  end)
  frame:SetScript("OnShow", function() Refresh() end)
  frame:SetScript("OnHide", function() if w.menu then w.menu:Hide() end end)
  frame:SetScript("OnUpdate", QuoteTick)
  frame:SetScript("OnMouseWheel", function(_, delta)  -- the mouse wheel turns the list's pages
    ui.page = ui.page - (delta > 0 and 1 or -1)
    Refresh()
  end)
  frame:Hide()
  if UISpecialFrames then tinsert(UISpecialFrames, "ItemdexFrame") end  -- Escape closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Itemdex")

  w.info = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  w.info:SetPoint("TOPLEFT", 14, -30)
  w.info:SetPoint("TOPRIGHT", -14, -30)
  w.info:SetJustifyH("LEFT")
  w.info:SetWordWrap(false)

  w.tabs = {}
  w.tabs.sell = Button(frame, "Sell", 62)
  w.tabs.sell:SetPoint("TOPLEFT", 12, -46)
  w.tabs.sell:SetScript("OnClick", Safely(function() ShowTab("sell") end))
  w.tabs.buy = Button(frame, "Buy", 62)
  w.tabs.buy:SetPoint("LEFT", w.tabs.sell, "RIGHT", 4, 0)
  w.tabs.buy:SetScript("OnClick", Safely(function() ShowTab("buy") end))

  w.duration = Button(frame, DurationLabel(DEFAULTS.duration), 84)
  w.duration:SetPoint("LEFT", w.tabs.buy, "RIGHT", 12, 0)
  w.duration:SetScript("OnClick", Safely(function()
    settings.duration = settings.duration % 3 + 1
    Say("New auctions last " .. DurationLabel(settings.duration) .. ".", true)
    Refresh()
  end))
  Tooltip(w.duration, "How long your auctions last. 24 hours is best when you come by once or twice a day: more of them sell, "
    .. "for a bigger deposit (you get that back when they do). Click to change.")

  -- on the Buy tab, in the same place: the list Buy buys from, and its menu
  w.list = Button(frame, "", 124)
  w.list:SetPoint("LEFT", w.tabs.buy, "RIGHT", 12, 0)
  w.list:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ListMenu() end
  end))
  w.list:SetScript("OnEnter", function(self) ListTooltip(self) end)
  w.list:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local arrow = w.list:CreateTexture(nil, "OVERLAY")  -- it opens a menu
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -5, -1)
  arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  w.menu = CreateFrame("Frame", nil, frame)
  w.menu:SetPoint("TOPLEFT", w.list, "BOTTOMLEFT", 0, -2)
  w.menu:SetSize(248, 36)
  w.menu:SetFrameStrata("DIALOG")
  w.menu:EnableMouse(true)
  local shade = w.menu:CreateTexture(nil, "BACKGROUND")
  shade:SetAllPoints()
  shade:SetColorTexture(0.06, 0.06, 0.06, 0.96)
  w.menu:Hide()
  w.menuItems = {}

  w.help = Button(frame, "?", 24)
  w.help:SetPoint("TOPRIGHT", -12, -46)
  w.help:SetScript("OnClick", Safely(function() Help() end))
  Tooltip(w.help, "Prints the settings and the commands that change them in chat.")

  w.scan = Button(frame, "Scan list", 92)
  w.scan:SetPoint("RIGHT", w.help, "LEFT", -4, 0)
  w.scan:SetScript("OnClick", Safely(function()
    if ui.tab == "buy" then ScanList() else ScanBags() end
  end))
  Tooltip(w.scan, "Searches the auction house again: your shopping list on Buy, your bags on Sell. It never buys or posts.")

  w.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  w.summary:SetPoint("TOPLEFT", 14, -74)
  w.summary:SetPoint("TOPRIGHT", -14, -74)
  w.summary:SetJustifyH("LEFT")

  -- the Sell list's box that ticks every line, its legend and column names, over its three prices
  -- (hover the legend for more)
  w.header = CreateFrame("Frame", nil, frame)
  w.header:SetHeight(14)
  w.header:SetPoint("TOPLEFT", 14, ROW_TOP + 15)
  w.header:SetPoint("TOPRIGHT", -14, ROW_TOP + 15)
  w.all = CreateFrame("CheckButton", nil, w.header, "UICheckButtonTemplate")
  w.all:SetSize(22, 22)
  w.all:SetPoint("LEFT", -2, 0)
  w.all:SetScript("OnClick", Safely(function(self) TickAll(self:GetChecked()) end))
  Tooltip(w.all, "Ticks every line shown (every bag's, or the one bag shown), or unticks them all. Post then puts "
    .. "the ticked ones up from the top, one per click.")
  local legend = CreateFrame("Frame", nil, w.header)
  legend:SetSize(96, 14)
  legend:SetPoint("LEFT", 24, 0)
  legend:EnableMouse(true)
  legend:SetScript("OnEnter", function(self) LegendTooltip(self) end)
  legend:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local key = legend:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  key:SetPoint("LEFT", 2, 0)
  key:SetText("|T" .. MARK_YES .. ":12|t posts  |T" .. MARK_NO .. ":12|t waits")
  for c, label in ipairs({ "List today", "Lowest now", "Usual" }) do
    local name = w.header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("RIGHT", -4 - (3 - c) * 100, 0)
    name:SetJustifyH("RIGHT")
    name:SetText(label)
  end

  w.rows = {}
  Layout()

  -- under the list: its pages, the bags (Sell tab), and its order
  w.prev = Button(frame, "<", 24, 20)
  w.prev:SetPoint("BOTTOMLEFT", 12, BOTTOM - 22)
  w.prev:SetScript("OnClick", function()
    ui.page = ui.page - 1
    Refresh()
  end)
  w.pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  w.pageText:SetPoint("LEFT", w.prev, "RIGHT", 2, 0)
  w.pageText:SetWidth(44)
  w.nextPage = Button(frame, ">", 24, 20)
  w.nextPage:SetPoint("LEFT", w.pageText, "RIGHT", 2, 0)
  w.nextPage:SetScript("OnClick", function()
    ui.page = ui.page + 1
    Refresh()
  end)
  w.allBags = Button(frame, "All", 34, 20)
  w.allBags:SetPoint("BOTTOMLEFT", 116, BOTTOM - 22)
  w.allBags:SetScript("OnClick", Safely(function() ShowBag(nil) end))
  Tooltip(w.allBags, "Shows every bag's things to sell. Click a bag beside it to show only that bag's: Post then "
    .. "puts up only what's ticked in it.")
  w.bags = {}
  for i = 1, BAGS + 1 do
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(20, 20)
    b:SetPoint("LEFT", w.allBags, "RIGHT", 4 + (i - 1) * 22, 0)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", Safely(function(self) ShowBag(self.bag) end))
    b:SetScript("OnEnter", function(self) BagTooltip(self) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    w.bags[i] = b
  end
  -- on the Buy tab, in the same place: how much gold to keep, and how much to have for sale at once
  local function Choice(name, width, choices, scale, tip)  -- a click takes the next one up, a right-click the one down
    local b = Button(frame, "", width, 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", Safely(function(_, button)
      local now = settings[name] / scale
      local up, down = choices[1], choices[#choices]
      for i = #choices, 1, -1 do if choices[i] > now then up = choices[i] end end
      for _, c in ipairs(choices) do if c < now then down = c end end
      settings[name] = (button == "RightButton" and down or up) * scale
      ui.follow = true
      Refresh()
    end))
    Tooltip(b, tip)
    return b
  end
  w.keep = Choice("keep", 84, FAST.keeps, 10000, "The gold Itemdex never spends on buying, so you can pay the "
    .. "deposits when you sell. Click for more, right-click for less, or type /itemdex keep 7.")
  w.keep:SetPoint("BOTTOMLEFT", 116, BOTTOM - 22)
  w.limit = Choice("limit", 84, FAST.limits, 1, "Itemdex stops buying once you have this many things to sell: "
    .. "auctions up, what's ticked in your bags and what's in your mailbox. Click for more, right-click for less, or "
    .. "type /itemdex limit 25.")
  w.limit:SetPoint("LEFT", w.keep, "RIGHT", 6, 0)
  w.sort = Button(frame, SORTS.ready, 88, 20)
  w.sort:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 22)
  w.sort:SetScript("OnClick", Safely(function()
    settings.sort = settings.sort == "bag" and "ready" or "bag"
    if not sell.state then SortSell() end
    Refresh()
  end))
  Tooltip(w.sort, "How the Sell list is ordered: ready to post first (check marks, then X's), or the way your "
    .. "bags hold them. Click to switch.")

  w.preview = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  w.preview:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 14, BOTTOM - 26)
  w.preview:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -64, BOTTOM - 26)
  -- beside it, on the Sell tab: your own touch on the next one's price
  local function Touch(label, sign, tip)
    local b = Button(frame, label, 48, 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", Safely(function(_, button) My.Nudge(sign * (button == "RightButton" and 50 or 10)) end))
    Tooltip(b, tip)
    return b
  end
  w.more = Touch("+10%", 1, "Think it's worth more? Asks 10% more for the one that's next (right-click: 50%), and remembers "
    .. "that for this item. The website's Your bags page shows how your own prices do.")
  w.more:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -12, BOTTOM - 26)
  w.less = Touch("-10%", -1, "Asks 10% less for the one that's next (right-click: 50%), and remembers that for this item.")
  w.less:SetPoint("TOP", w.more, "BOTTOM", 0, -4)
  w.preview:SetHeight(56)
  w.preview:SetJustifyH("LEFT")
  w.preview:SetJustifyV("TOP")

  -- named, so a macro can click it too: /click ItemdexActionButton
  w.action = Button(frame, "Buy", 210, 30, "ItemdexActionButton")
  w.action:SetPoint("BOTTOMLEFT", 12, 36)
  w.action:SetScript("OnClick", Safely(Act))
  w.skip = Button(frame, "Skip", 80, 30)
  w.skip:SetPoint("LEFT", w.action, "RIGHT", 6, 0)
  w.skip:SetScript("OnClick", Safely(Skip))
  Tooltip(w.skip, "Leaves out the one shown above (for this visit) and moves on to the next.")
  w.save = Button(frame, "Save", 74, 22)
  w.save:SetPoint("BOTTOMRIGHT", -12, 40)
  w.save:SetScript("OnClick", function()
    local d = Data()
    settings.reloaded = { t = time(), listed = d and d.listed or nil }  -- to say if nothing newer came
    ReloadUI()
  end)
  Tooltip(w.save, "Reloads the interface, same as /reload. The game then saves what Itemdex bought, spent and posted, "
    .. "and loads the newest prices and list Itemdex Sync has put in the folder (\"Refresh\": newer ones are in). The "
    .. "game only does either on /reload or logout. The auction house closes: open it again.")

  w.message = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  w.message:SetPoint("BOTTOMLEFT", 14, 4)
  w.message:SetPoint("BOTTOMRIGHT", -22, 4)
  w.message:SetHeight(28)
  w.message:SetJustifyH("LEFT")
  w.message:SetJustifyV("TOP")

  -- the corner: drag it for a bigger window, and more lines a page
  local grip = CreateFrame("Button", nil, frame)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    settings.size = { math.floor(frame:GetWidth() + 0.5), math.floor(frame:GetHeight() + 0.5) }
    local point, _, relPoint, x, y = frame:GetPoint(1)
    settings.pos = { point, relPoint, x, y }
  end)
  Tooltip(grip, "Drag for a bigger window: more lines a page. The mouse wheel turns the pages.")
  frame:SetScript("OnSizeChanged", function()
    Layout()
    Refresh()
  end)
end

-- Next to the auction house when it fits on screen, unless you've moved the window before.
function PlaceWindow()
  frame:ClearAllPoints()
  local pos = settings.pos
  if type(pos) == "table" and type(pos[1]) == "string" then
    frame:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
    return
  end
  local ah = AuctionHouseFrame
  local right = ah and ah:IsShown() and ah:GetRight()
  if right and UIParent:GetRight() and right + 8 + (tonumber(frame:GetWidth()) or WIDTH) <= UIParent:GetRight() then
    frame:SetPoint("TOPLEFT", ah, "TOPRIGHT", 8, 0)
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -100)
  end
end

function Toggle()
  if frame:IsShown() then
    frame:Hide()
  else
    if ahOpen then PlaceWindow() end
    frame:Show()
  end
end

-- A button under the auction house window opens and closes Itemdex (same as /itemdex).
function MakeAHButton()
  if ahButton or not AuctionHouseFrame then return end
  ahButton = Button(AuctionHouseFrame, "Itemdex", 90)
  ahButton:SetPoint("TOPRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, -2)
  ahButton:SetScript("OnClick", Safely(Toggle))
  Tooltip(ahButton, "Opens or closes the Itemdex window (same as typing /itemdex).")
end
end  -- window

-- events and the slash command -----------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

handlers.ADDON_LOADED = function(name)
  if name ~= ADDON then return end
  if type(ItemdexSettings) ~= "table" then ItemdexSettings = {} end
  settings = ItemdexSettings
  for k, v in pairs(DEFAULTS) do
    if settings[k] == nil then settings[k] = v end
  end
  for k, r in pairs(LIMITS) do  -- older versions took any number
    settings[k] = Clamp(math.floor(tonumber(settings[k]) or DEFAULTS[k]), r[1], r[2])
  end
  local rules = tonumber(settings.rules) or 0
  if rules < 4 then  -- from an older Itemdex: 24-hour auctions from now on (8 hours were what 3.0 used), and what's new
    settings.duration, settings.news = DEFAULTS.duration, rules < 3 and 3 or 4
  end
  settings.rules = 4
  if settings.duration ~= 1 and settings.duration ~= 2 and settings.duration ~= 3 then settings.duration = DEFAULTS.duration end
  if not SORTS[settings.sort] then settings.sort = DEFAULTS.sort end
  if type(settings.bag) ~= "number" or settings.bag < 0 or settings.bag > BAGS then settings.bag = nil end
  if type(settings.basket) ~= "string" then settings.basket, settings.basketFrom = nil, nil end
  for _, t in ipairs({ "spent", "got", "sell", "log", "auctions", "mine", "vendor" }) do  -- auctions: the website reads it (2.7)
    if type(settings[t]) ~= "table" then settings[t] = {} end
  end
  -- forget spending on lists too old to use
  local cutoff = time() - 2 * MAX_AGE
  for id in pairs(settings.spent) do
    if (tonumber(id) or 0) < cutoff then settings.spent[id] = nil end
  end
  for k in pairs(settings.got) do
    if (tonumber(tostring(k):match("@(%d+)$")) or 0) < cutoff then settings.got[k] = nil end
  end
  PruneLedger()
  MakeWindow()
end

handlers.AUCTION_HOUSE_SHOW = function()
  ahOpen = true
  visit = { spent = 0, bought = 0, posted = 0 }
  sell.gap, sell.readyAt = POST_GAP, 0  -- a new visit starts with the short wait between posts
  wipe(search.queue)
  search.job = nil
  MakeAHButton()
  local d, why = Data()
  local _, uncounted = ListCounts(d)
  ui.tab, ui.page, ui.auto, ui.rest, My.auctions = "sell", 1, true, 0, nil  -- sell first: that makes room, and gold
  PlaceWindow()
  frame:Show()
  if settings.news == 4 then  -- once, after 3.1 came
    settings.news = nil
    Print("New prices: a bit under what the cheapest are usually listed at, or half more for what sells fast with few up. "
      .. "Auctions last 24 hours now, so coming by twice a day is enough. What's better sold to a vendor says so, there too. "
      .. "And it notes down every auction: the website's Your bags page shows how our experiment is going.")
  elseif settings.news then  -- once, after 3.0 came
    settings.news = nil
    Print(("Now one button does it all, one thing per press: it sells what's ticked in your bags, then buys what sells fast. "
      .. "It keeps %s of your gold for deposits, and stops buying once you have %d things to sell (both buttons on the Buy "
      .. "tab). Give it a key: Options, Keybindings, AddOns, Itemdex."):format(Money(settings.keep), settings.limit))
  end
  if not d then
    Say(why)
  elseif uncounted > 0 then
    Say(Uncounted(uncounted))
  end
  if d and settings.autoscan then
    C_Timer.After(1, function()  -- let the game's own window send its first search
      if not ahOpen then return end
      My.AskAuctions()
      if not sell.scanned then ScanBags() end
      if My.Stock() < settings.limit then ScanList(true) end  -- while you sell, it looks for what to buy
    end)
  end
  Refresh()
end

handlers.AUCTION_HOUSE_CLOSED = function()
  if not ahOpen then return end  -- the game can send this twice
  ahOpen = false
  My.SaveGold()
  local p = buy.pending
  if buy.state == "quote" or buy.state == "confirm" then
    pcall(AH.CancelCommoditiesPurchase)
    ClearPurchase(p)
  elseif buy.state == "buying" then
    ClearPurchase(p)  -- its answer may still come; if it doesn't, gold that left your bags counts
    C_Timer.After(3, function()
      if not p.counted and GetMoney() <= p.money - (p.quote or p.total) then
        Bought(p, p.quote or p.total, " (the auction house closed before it answered, but that much gold left your bags)")
      end
    end)
  end
  ClearPost()
  wipe(search.queue)
  search.job = nil
  buy.token, sell.token = NewToken(buy.token), NewToken(sell.token)
  wipe(buy.offers)
  wipe(buy.notes)
  buy.total, buy.done, buy.scanned = 0, 0, false
  wipe(sell.rows)  -- bag contents change while you're away: scan again next time
  wipe(sell.bagList)
  sell.scanned, sell.chosen = false, nil
  frame:Hide()
  if visit.bought > 0 or visit.posted > 0 then
    Print(("This visit: bought %d for %s, posted %d. Type /reload to save Itemdex's record of it now "
      .. "(the game saves addon data only on /reload or logout)."):format(visit.bought, Money(visit.spent), visit.posted))
  end
end

handlers.MERCHANT_SHOW = function() My.AtVendor() end

handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function() Next() end

handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function()
  local job = search.job
  if job and not job.got then Retry(job) end
end

handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() BrowseArrived(nil) end
handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added) BrowseArrived(type(added) == "table" and added or {}) end
handlers.AUCTION_HOUSE_BROWSE_FAILURE = function()
  local job = search.job
  if job and job.kind == "browse" then Finish(job, nil) end
end

-- The first page of a search arrives with _UPDATED (and, for commodities, _RECEIVED); more pages
-- arrive with _ADDED.
handlers.COMMODITY_SEARCH_RESULTS_UPDATED = function(itemID) CommodityArrived(itemID, false) end
handlers.COMMODITY_SEARCH_RESULTS_ADDED = function(itemID) CommodityArrived(itemID, true) end
handlers.COMMODITY_SEARCH_RESULTS_RECEIVED = function()
  local job = search.job  -- this one doesn't say which item: only take it when the item has results
  if job and job.kind == "search" and job.isCommodity ~= false
    and (job.isCommodity or (AH.GetNumCommoditySearchResults(job.itemID) or 0) > 0) then
    CommodityArrived(job.itemID, false)
  end
end
handlers.ITEM_SEARCH_RESULTS_UPDATED = function(itemKey) ItemArrived(itemKey, false) end
handlers.ITEM_SEARCH_RESULTS_ADDED = function(itemKey) ItemArrived(itemKey, true) end

-- buying: the final price of a commodity, then the outcome
handlers.COMMODITY_PRICE_UPDATED = function(unitPrice, totalPrice)
  local p = buy.pending
  if not (p and p.commodity and (buy.state == "quote" or buy.state == "confirm")) then return end
  unitPrice, totalPrice = tonumber(unitPrice) or 0, tonumber(totalPrice) or 0
  local why
  if unitPrice > p.entry.max then
    why = "the price went up to " .. Money(unitPrice) .. " each, over your max of " .. Money(p.entry.max)
  elseif unitPrice > (p.total / p.qty) * QUOTE_JUMP then
    why = "the price jumped from " .. Money(p.total / p.qty) .. " to " .. Money(unitPrice) .. " each (over 5%)"
  elseif totalPrice > Left() then
    why = "the final price, " .. Money(totalPrice) .. ", is more than your budget has left"
  elseif totalPrice > My.Purse() then
    why = "the final price, " .. Money(totalPrice) .. ", is more gold than you can spend"
  end
  if why then
    pcall(AH.CancelCommoditiesPurchase)
    DropOffer(p.offer)
    ClearPurchase(p)
    Say(p.name .. ": " .. why .. ". Skipped; click Scan list to check prices again.")
  else
    p.quote = totalPrice
    if buy.state == "quote" and totalPrice <= p.total and not settings.twoclicks then
      buy.Pay(p)
    else
      buy.state = "confirm"
    end
  end
  Refresh()
end

-- Should the game want a click for that last step after all: ask for one, from now on.
local function Blocked(addon, what)
  if addon ~= ADDON or not tostring(what):find("ConfirmCommoditiesPurchase", 1, true) then return end
  settings.twoclicks = true
  if buy.pending and buy.pending.commodity and buy.state == "buying" then
    buy.state = "confirm"
    Say("Stacks take a second click here: click Confirm to pay.")
    Refresh()
  end
end
handlers.ADDON_ACTION_BLOCKED, handlers.ADDON_ACTION_FORBIDDEN = Blocked, Blocked

handlers.OWNED_AUCTIONS_UPDATED = function()
  My.AuctionsArrived()
  Refresh()
end

handlers.COMMODITY_PRICE_UNAVAILABLE = function()
  local p = buy.pending
  if not (p and p.commodity and (buy.state == "quote" or buy.state == "confirm")) then return end
  pcall(AH.CancelCommoditiesPurchase)
  DropOffer(p.offer)
  ClearPurchase(p)
  Say(p.name .. " isn't for sale at that price any more. Skipped.")
  Refresh()
end

handlers.COMMODITY_PURCHASE_SUCCEEDED = function()
  local p = buy.pending
  if p and p.commodity and buy.state == "buying" then return Bought(p, p.quote or p.total) end
  local r = buy.recent  -- a late answer to a purchase already given up on
  if r and r.commodity and r.sent and r.quote and not r.counted and GetTime() - (r.ended or 0) < 60 then
    Bought(r, r.quote, " (the auction house answered late)")
  end
end

handlers.COMMODITY_PURCHASE_FAILED = function()
  local p = buy.pending
  if not (p and p.commodity and buy.state == "buying") then return end
  DropOffer(p.offer)
  ClearPurchase(p)
  Say("Buying " .. p.name .. " didn't go through (someone may have bought it first). No gold was taken. "
    .. "Skipped; click Scan list to check again.")
  Refresh()
end

handlers.AUCTION_HOUSE_PURCHASE_COMPLETED = function(auctionID)
  local p = buy.pending
  if p and not p.commodity and buy.state == "buying" and p.auctionID == auctionID then return Bought(p, p.total) end
  local r = buy.recent
  if r and not r.commodity and r.sent and not r.counted and r.auctionID == auctionID and GetTime() - (r.ended or 0) < 60 then
    Bought(r, r.total, " (the auction house answered late)")
  end
end

handlers.AUCTION_HOUSE_SHOW_ERROR = function(err)
  if buy.state == "quote" or buy.state == "buying" then
    local p = buy.pending
    if buy.state == "quote" then pcall(AH.CancelCommoditiesPurchase) end
    if err ~= NOT_ENOUGH_MONEY then DropOffer(p.offer) end
    ClearPurchase(p)
    Say("The auction house refused " .. p.name .. ": " .. ErrorText(err) .. " Nothing was bought.")
  elseif sell.state == "posting" then
    local p = sell.pending
    if err == IS_BUSY then return Refused(p) end  -- "The Auction House is busy": too fast
    ClearPost()
    Say("The auction house refused " .. p.name .. ": " .. ErrorText(err) .. " Nothing was posted.")
  end
  Refresh()
end

-- The game's red error text, or a system line in chat, saying a post came too fast.
local function PostTooFast(text)
  local p = sell.pending
  if p and sell.state == "posting" and GetTime() - p.at < WAIT and TooFast(text) then Refused(p) end
end
handlers.UI_ERROR_MESSAGE = function(a, b) PostTooFast(type(b) == "string" and b or a) end  -- (type, text)
handlers.CHAT_MSG_SYSTEM = function(text) PostTooFast(text) end

-- posting: the outcome. AUCTION_HOUSE_AUCTION_CREATED doesn't say which item; Itemdex posts one
-- thing at a time, so it's the one waiting.
handlers.AUCTION_HOUSE_AUCTION_CREATED = function()
  local p = sell.pending
  if p and sell.state == "posting" then Posted(p) end
end

handlers.AUCTION_HOUSE_POST_WARNING = function()
  -- Only Itemdex's own post that just asked for confirmation; warnings about posts made in the
  -- game's window are left to the game.
  local p = sell.pending
  if p and sell.state == "confirm" and GetTime() - p.at < WAIT then HideGamePostWarning() end
end

handlers.AUCTION_HOUSE_POST_ERROR = function()
  local p = sell.pending
  if p and (sell.state == "posting" or sell.state == "confirm") and GetTime() - p.at < WAIT then
    ClearPost()
    Say("The auction house isn't taking new auctions right now (it's about to update). Nothing was posted; "
      .. "try again after the weekly maintenance.")
    Refresh()
  end
end

-- Your bags, for the website's My bags page, which reads this addon's saved file
-- (WTF\Account\<account>\SavedVariables\Itemdex.lua; the game writes it on /reload or logout).
-- One list per character: what's in the bags (not the bank), as the item links have it.
local function SaveBags()
  if type(settings) ~= "table" then return end
  local items = {}
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID then
        items[#items + 1] = { bag = bag, slot = slot, id = c.itemID, n = c.stackCount or 1, link = c.hyperlink,
                              bound = c.isBound or nil }
      end
    end
  end
  if type(settings.bags) ~= "table" then settings.bags = {} end
  -- the faction says which auction house is the character's own (Blackwater is everyone's)
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  settings.bags[Who()] = { t = time(), items = items, faction = type(faction) == "string" and faction or nil }
end

-- Your auctions: the mailbox says what sold and what came back (ReadMail).
handlers.MAIL_INBOX_UPDATE = function() ReadMail() end

-- After the Refresh button: what it brought, or that nothing newer was there.
local function Reloaded()
  local r, d = settings.reloaded, Data()
  settings.reloaded = nil
  if type(r) ~= "table" or not (d and d.sync) or time() - (tonumber(r.t) or 0) > 300 then return end
  if (tonumber(d.listed) or 0) > (tonumber(r.listed) or 0) then
    local wanted = ListCounts(d)
    Print("Newer prices are in" .. (wanted > 0 and (", and %d thing%s to buy"):format(wanted, wanted == 1 and "" or "s") or "")
      .. ". Open the auction house.")
  elseif Newer(d) then
    Print("No newer prices were there. Is Itemdex Sync running on this PC? Its window says when it last got some.")
  end
end

handlers.PLAYER_ENTERING_WORLD = function()
  SaveBags()
  My.SaveGold()
  Reloaded()
end
handlers.PLAYER_LOGOUT = function() SaveBags() My.SaveGold() end  -- also on /reload: the last word before the file is written

handlers.BAG_UPDATE_DELAYED = function()
  SaveBags()
  if not ahOpen then return end
  Revalidate()
  Refresh()
end

handlers.PLAYER_MONEY = function() Refresh() end

events:SetScript("OnEvent", function(_, event, ...)
  local ok, err = pcall(handlers[event], ...)
  if not ok then Say(event .. ": " .. tostring(err)) end
end)
for event in pairs(handlers) do
  pcall(events.RegisterEvent, events, event)  -- an event this game version doesn't have is skipped
end

local function Setting(name, value, text, scale)
  local n = tonumber(value)
  local r = LIMITS[name]
  if scale then  -- given in gold
    if not n or n * scale < r[1] or n * scale > r[2] then
      return Print(("%s is %s now; pick a number of gold."):format(name, Money(settings[name])))
    end
    settings[name] = math.floor(n * scale + 0.5)
    return Print(text:format(Money(settings[name])))
  end
  if not n or n < r[1] or n > r[2] then
    return Print(("%s is %d now; pick a number from %d to %d."):format(name, settings[name], r[1], r[2]))
  end
  settings[name] = math.floor(n)
  Print(text:format(name == "undercut" and Money(settings[name]) or settings[name]))
end

Help = function()
  local hours = {}
  for i = 1, 3 do hours[#hours + 1] = tostring(DurationHours(i) or i) end
  Print("Itemdex settings (the defaults are in brackets):")
  Print("  /itemdex - open or close the window (the Itemdex button under the auction house does the same)")
  Print("  /itemdex scan - search for your shopping list and price your bags (the Scan button)")
  Print(("  /itemdex keep %s - gold never spent on buying, for the deposits [3]"):format(settings.keep / 10000))
  Print(("  /itemdex limit %d - stop buying with this many things to sell [40]"):format(settings.limit))
  Print(("  /itemdex patient %s - on: hold out for more than the average, as before 3.0 [off]"):format(settings.patient and "on" or "off"))
  Print(("  /itemdex high %d - patient: nobody else lists it, post at this %% of the average [150]"):format(settings.high))
  Print(("  /itemdex band %d - patient: don't post when someone sells within this %% above the average, or cheaper [10]"):format(settings.band))
  Print(("  /itemdex undercut %d - post this many copper under the cheapest [1]"):format(settings.undercut))
  Print(("  /itemdex duration %s - auction length in hours: %s [%s] (the button on the Sell tab)"):format(
    tostring(DurationHours(settings.duration) or settings.duration), table.concat(hours, ", "), hours[DEFAULTS.duration] or "?"))
  Print(("  /itemdex autoscan %s - scan by itself when the auction house opens [on]"):format(settings.autoscan and "on" or "off"))
  Print(("  /itemdex gear %s - tick weapons and armor to sell, like trade goods [off]"):format(settings.gear and "on" or "off"))
  Print(("  /itemdex sort %s - order the Sell list: ready (check marks first, then X's) or bag (as your bags hold them) "
    .. "[ready] (the button under the list)"):format(settings.sort))
  Print("  On the Sell tab: |T" .. MARK_YES .. ":0|t Itemdex posts it at List today; |T" .. MARK_NO
    .. ":0|t it holds it back (hover the line to see why). Click any line, then Post, to post it now: an X line goes "
    .. "up at its grey List today price. The box over the list ticks every line; the bag buttons under it show one bag.")
  Print("  A key for Buy/Post: Options, Keybindings, AddOns, Itemdex. Each press buys or posts one, like a click: the "
    .. "game allows no more. Drag the window's corner for more lines a page.")
  Print("  /itemdex reset - forget what you bought from the current list (its spending and counts)")
end

-- Key bindings (Bindings.xml; in the game: Options, Keybindings, AddOns, Itemdex). A key press counts as
-- a click: one press does what one click on the button does, at most one buy or post, and only with
-- the auction house and this window open.
BINDING_HEADER_ITEMDEX = "Itemdex"
BINDING_NAME_ITEMDEX_NEXT = "Sell or buy the next thing (the big button)"
BINDING_NAME_ITEMDEX_SKIP = "Skip the next one"
BINDING_NAME_ITEMDEX_TOGGLE = "Open or close the Itemdex window"

local warned = -math.huge
local function KeyReady()
  if frame and frame:IsShown() and ahOpen then return true end
  if GetTime() - warned > 10 then  -- pressed away from the auction house: say so, but not on every press
    warned = GetTime()
    Print("Open the auction house first: the Itemdex key buys or posts there.")
  end
  return false
end

function ItemdexNext()
  if KeyReady() then Safely(Act)() end
end

function ItemdexSkip()
  if KeyReady() then Safely(Skip)() end
end

function ItemdexToggle()
  if frame then Safely(Toggle)() end
end

SLASH_ITEMDEX1 = "/itemdex"
SlashCmdList.ITEMDEX = function(msg)
  local cmd, value = strtrim(msg or ""):lower():match("^(%S*)%s*(%S*)")
  if cmd == "" then
    Toggle()
  elseif cmd == "scan" then
    if not ahOpen then
      Print("Open the auction house first.")
    else
      if not frame:IsShown() then Toggle() end
      ScanList()
      if not sell.state then ScanBags() end
    end
  elseif cmd == "keep" then
    Setting("keep", value, "Itemdex keeps %s of your gold for deposits, and buys with the rest.", 10000)
  elseif cmd == "limit" then
    Setting("limit", value, "Itemdex stops buying once you have %s things to sell.")
  elseif cmd == "patient" and (value == "on" or value == "off") then
    settings.patient = value == "on"
    Print(settings.patient and "Patient: holds out for more than the average, and holds back what others sell near it. Bags fill up faster."
      or "Prices that sell: the usual price, or just under the cheapest.")
    if ahOpen and not sell.state then ScanBags() end
  elseif cmd == "high" then
    Setting("high", value, "Nobody else selling: post at %s%% of the average.")
  elseif cmd == "band" then
    Setting("band", value, "Don't post when someone sells within %s%% above the average, or cheaper.")
  elseif cmd == "undercut" then
    Setting("undercut", value, "Undercut by %s.")
  elseif cmd == "duration" then
    local chosen
    for i = 1, 3 do
      if DurationHours(i) and DurationHours(i) == tonumber(value) then chosen = i end
    end
    if chosen then
      settings.duration = chosen
      Print("New auctions last " .. DurationLabel(chosen) .. ".")
    else
      Print(("Pick an auction length in hours: %s, %s or %s."):format(tostring(DurationHours(1)), tostring(DurationHours(2)),
        tostring(DurationHours(3))))
    end
  elseif cmd == "autoscan" and (value == "on" or value == "off") then
    settings.autoscan = value == "on"
    Print("Scanning by itself when the auction house opens: " .. value .. ".")
  elseif cmd == "sort" and SORTS[value] then
    settings.sort = value
    if not sell.state then SortSell() end
    Print(value == "bag" and "The Sell list follows your bags." or "The Sell list shows what's ready to post first.")
  elseif cmd == "gear" and (value == "on" or value == "off") then
    settings.gear = value == "on"
    Print("Weapons and armor ticked to sell: " .. value .. ". It counts from the next bag scan; what you tick or "
      .. "untick yourself stays as you left it.")
  elseif cmd == "reset" then
    local id = ListID()
    if id then
      settings.spent[SpentID()] = nil
      for k in pairs(settings.got) do
        if tostring(k):match("@(%d+)$") == tostring(id) then settings.got[k] = nil end
      end
    end
    Print("Forgot what you bought from the current list: its budget and counts start over.")
  else
    Help()
  end
  if Refresh then Refresh() end
end
