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
-- What it asks (FastPrice): 1c under the cheapest other seller of the very same thing. When that's less than it
-- sells for on average, Itemdex holds it back (an X) until it's worth selling. Nobody else sells one? Then it's
-- scarce, and goes up for half more than its usual price; for the usual price once it came back unsold. Never under
-- what a vendor pays. What a vendor pays nearly as much for goes to a vendor (it says so, there too). The +10% and
-- -10% buttons put your own touch on it, item by item. Every auction is noted down with what its price was based on
-- (RecordPost): the website's Your bags page works out from that whether this works.
-- You can start at any line and press on: the next one is the line under it (NextRow), and the card under the list shows it.
-- The Buy tab: every line has a Buy button of its own (buy.Now), a click on a line makes it the next one (buy.Clicked), and a double
-- click looks for it in the auction house's own window (ui.LookFor). What was looked up is remembered until a /reload, for an hour at
-- most (search.Remember): it shows at once when you come back, and what's over ten minutes old is checked again quietly (search.Ahead).
-- The Unsold tab lists what hasn't sold yet, and how long you've had it (My.Track), the longest first.
-- The Wealth tab shows what you're worth (My.Count: your gold, and about what your things would bring) and how it grows. The
-- same goes in the saved file, under the id the game gives each character: Itemdex Sync can put it on the website, next to
-- your friends', but only when you join in there.
-- The Corner tab is an experiment, there only when you switch it on in Itemdex Sync: it buys up every cheap green of one suffix, one
-- armor type and ten levels, and puts them up for double, with a purse, prices and books of its own (`corner`).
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
local WIDTH, HEIGHT = 460, 686    -- at first: 12 lines a page, next to the auction house on a 1365 x 768 screen
local MIN_HEIGHT = 536            -- the smallest it gets (7 lines); drag its corner for more lines a page
local MAX_WIDTH, MAX_HEIGHT = 900, 1600
local ROW_H, ROW_TOP = 30, -104
local CARD = 62                   -- the next thing's card, as high as this
local BOTTOM = 160 + CARD         -- under the list: the page and bag buttons, that card, what's next, Buy/Post, the message
local DEFAULTS = { high = 150, band = 10, undercut = 1, duration = 3, autoscan = true, gear = false, sort = "ready",
                   patient = false, keep = 30000, limit = 40 }  -- keep: copper; limit: things to sell at once; duration 3: 24 h
local LIMITS = { high = { 101, 500 }, band = { 0, 100 }, undercut = { 1, 10000 }, keep = { 0, 10 ^ 9 }, limit = { 1, 500 } }
local FAST = { scarce = 1.5,         -- nobody else sells one: ask this much of its usual price. Never more, whoever is up
               gear = 0.75, plain = 0.9,  -- too few sold last week for an average: about this much of its usual price
                                     -- (gear with a suffix, everything else)
               stacks = 0.9,         -- the cheapest of what stacks is a hair under its average most of the time: an X
                                     -- only when it's under this much of it
               tries = 3, days = 3,  -- less than you paid is an X too, until it came back this often, or you've had it
                                     -- for this many days
               grace = 3 * 86400,    -- what left your bags unexplained is forgotten after so many seconds (My.Track)
               vendor = 0.6, slow = 0.3, stack = 0.8,  -- a vendor who pays this much of the usual price is the better
                                     -- deal: for gear, for gear that sells less than once a day, for things that stack
               most = 10, goods = 50,  -- with too few sold to know a price, a thing counts for so many times what a vendor
                                     -- pays at most, in what you're worth: gear, everything else (My.Value)
               pause = 1.5,          -- seconds the button rests when it goes from selling to buying, or back
               keeps = { 0, 1, 3, 5, 10, 20, 50, 100 },           -- the Keep button's choices, in gold
               limits = { 10, 20, 30, 40, 60, 80, 100, 150 } }    -- the Limit button's
local My = { version = "3.5.0" }  -- what you have: gold to spend, things to sell already (helpers). (The version: as in the .toc)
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
local SORTS = { ready = true, waits = true, alone = true, price = true, average = true, old = true, level = true, name = true,
                bag = true }  -- the Sell list's orders (the Sort button, a click on a column's name, /itemdex sort)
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
local buy = { offers = {}, notes = {}, todo = {}, looked = {}, skipped = {}, total = 0, done = 0, unsold = {} } -- state, pending, recent, token
-- (and what your clicks picked: chosen, the line; on, where it goes on after it; want, one still being looked up)
local sell = { rows = {}, scanned = false, gap = POST_GAP, readyAt = 0, bagList = {} } -- state, pending, token, chosen
local corner = { rows = {}, offers = {}, books = {}, seen = {}, skipped = {}, -- cornering a suffix (helpers). looking, lookedAt, token
                 every = 60, life = 5 * 86400, pages = 12, steps = 150 }      -- a look a minute; five days; what one look may take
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

-- The same for something Itemdex saw this session (GetTime).
function My.Ago(at)
  local s = GetTime() - (at or 0)
  return s < 60 and "just now" or Since(time() - s)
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

-- The same for everything it bought: key -> what one cost.
function My.PaidFor()
  local sums, since = {}, time() - COST_DAYS * 86400
  for _, e in ipairs(settings.log or {}) do
    if e.kind == "buy" and e.key and (tonumber(e.t) or 0) >= since and (tonumber(e.qty) or 0) > 0 then
      local p = sums[e.key] or { 0, 0 }
      sums[e.key], p[1], p[2] = p, p[1] + e.qty, p[2] + (tonumber(e.total) or 0)
    end
  end
  local paid = {}
  for key, p in pairs(sums) do paid[key] = math.floor(p[2] / p[1] + 0.5) end
  return paid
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

-- A record of what was bought and posted, for your notes (saved with the settings). `at`: the corner it's for (corner.Of).
function Log(kind, name, key, qty, each, total, at)
  local d = Data()
  local log = settings.log
  log[#log + 1] = { t = time(), kind = kind, house = d and d.house, list = d and d.generated, name = name,
                    key = key, qty = qty, each = math.floor(each + 0.5), total = math.floor(total + 0.5), corner = at }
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

-- Everything you have to sell already: auctions up, what's ticked in your bags (the X's too: they take up room
-- just the same), what's in your mailbox. Not what goes to a vendor, nor what a corner holds: that has a purse of its own.
function My.Stock()
  local n = math.max(0, (My.auctions or Up()) + My.Waiting() - corner.Away())
  for _, row in ipairs(sell.rows) do
    if row.checked and not row.vendor and (row.state == "searching" or row.state == "skipped" or row.state == "ready") then
      n = n + 1
    end
  end
  return n
end

-- An auction's item, as Itemdex keys them (older notes don't have it).
function My.KeyOf(a)
  if not a.key and a.id and type(ItemdexData) == "table" and type(ItemdexData.suffixes) == "table" then
    a.key = Key(a.id, SuffixOf(a.link))
  end
  return a.key
end

-- How often this item came back unsold lately, since the last one that sold.
function My.CameBack(key)
  local n, since = 0, time() - STOCK_DAYS * 86400
  for _, a in ipairs(Ledger().list) do  -- in the order they went up
    if (tonumber(a.t) or 0) >= since and My.KeyOf(a) == key then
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

-- What an item sells for on average: what the middle one of last week's sales went for. With too few sold to say,
-- an estimate from its usual price, as sales sit under that: the middle one of 779 greens with a suffix at 73% of
-- it, of 646 without one at 91% (December 2026). The second result says it's an estimate. (Data.lua's `sales` says that
-- everything with a sales average has a usual price of its own in there. Files from before 3.2 don't tell.)
function My.Avg(itemID, suffix)
  local d, avg = Data(), Average(itemID, suffix)
  if avg and d.sales and not (type(d.worth) == "table" and d.worth[Key(itemID, suffix)]) then
    return math.max(1, math.floor(avg * (suffix and FAST.gear or FAST.plain))), true
  end
  return avg, false
end

-- How long you've had what hasn't sold yet (settings.held, one list per character): for each thing, when its units
-- came, the oldest first. A unit counts while it's in your bags, up for sale or in your mailbox. What sells is the
-- oldest one. What leaves any other way (a vendor, the bank, another character) is forgotten after FAST.grace,
-- unless it's back by then: so nothing that's read a moment too early or too late loses its date.
function My.HeldList()
  if type(settings.held) ~= "table" then settings.held = {} end
  local l = settings.held[Who()]
  if type(l) ~= "table" or type(l.items) ~= "table" then
    l = { items = {}, first = true }
    settings.held[Who()] = l
  end
  if type(l.mail) ~= "table" then l.mail = {} end      -- what your mailbox held when it was last open
  if type(l.bought) ~= "table" then l.bought = {} end  -- what Itemdex bought since: that comes by mail
  return l
end

-- Since when you've had the oldest of these, and what else is known (nil: Itemdex hasn't seen any).
function My.Since(key)
  local e = My.HeldList().items[key]
  local lot = type(e) == "table" and type(e.lots) == "table" and e.lots[1]
  if not lot then return nil end
  return tonumber(lot.t), e
end

-- "3 days", redder the longer it's been.
function My.HadFor(since)
  local hours = math.max(0, time() - since) / 3600
  local days = math.floor(hours / 24)
  local text = hours < 1 and "new" or days < 1 and (math.floor(hours) .. " h") or days == 1 and "1 day" or (days .. " days")
  return (days >= 7 and RED or days >= FAST.days and "|cffffa040" or days >= 1 and "|cffffffff" or GREY) .. text .. "|r"
end

-- So many units left: the oldest first.
function My.Drop(e, n)
  while n > 0 and e.lots[1] do
    local lot = e.lots[1]
    local k = math.min(n, tonumber(lot.n) or 1)
    lot.n, n = (tonumber(lot.n) or 1) - k, n - k
    if lot.n <= 0 then table.remove(e.lots, 1) end
  end
end

-- The first time only: since when you've had it, from what Itemdex noted before 3.2. It bought it, or put it up for the
-- first time, after the last one that sold.
function My.Evidence(key)
  local first, sold = nil, 0
  for _, a in ipairs(Ledger().list) do
    if not a.outside and My.KeyOf(a) == key then
      if (tonumber(a.sold) or 0) > 0 then first, sold = nil, tonumber(a.t) or 0 else first = first or tonumber(a.t) end
    end
  end
  for _, e in ipairs(settings.log) do
    local t = tonumber(e.t) or 0
    if e.kind == "buy" and e.key == key and t > sold and (not first or t < first) then first = t end
  end
  return first or time()
end

-- Looks where everything is and brings the dates up to date.
function My.Track()
  if type(settings) ~= "table" or type(ItemdexData) ~= "table" or type(ItemdexData.suffixes) ~= "table"
    or (C_Container.GetContainerNumSlots(0) or 0) == 0 then return end  -- the suffixes tell one green from another
  local l, now, have = My.HeldList(), time(), {}
  local function Add(place, key, id, link, n)
    local h = have[key] or { id = id, n = 0 }
    have[key], h.link = h, h.link or link
    h.n, h[place] = h.n + n, (h[place] or 0) + n
    return h
  end
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID and c.hyperlink and not c.isBound then
        Add("bag", Key(c.itemID, SuffixOf(c.hyperlink)), c.itemID, c.hyperlink, c.stackCount or 1)
      end
    end
  end
  for _, box in ipairs({ l.mail, l.bought }) do
    for key, m in pairs(box) do Add("mail", key, m.id, m.link, tonumber(m.n) or 1) end
  end
  local back, paid = {}, My.PaidFor()
  for _, a in ipairs(Ledger().list) do
    local key, sold, t = My.KeyOf(a), tonumber(a.sold) or 0, tonumber(a.t) or 0
    if key and not a.outside then
      if sold > 0 then
        back[key] = nil
      elseif a.expired and t >= now - STOCK_DAYS * 86400 then
        back[key] = (back[key] or 0) + 1
      end
      local left, ends = (tonumber(a.qty) or 1) - sold, t + (tonumber(a.hours) or 24) * 3600
      -- over, and no word of it in the mail when the whole mailbox was read two hours later: Itemdex missed it
      local missed = l.looked and ends + 7200 < l.looked
      if left > 0 and not a.expired and not a.canceled and not missed then
        local h = Add(now < ends and "up" or "over", key, a.id, a.link, left)
        if now < ends and (not h.ends or ends < h.ends) then h.ends, h.each = ends, tonumber(a.each) end
      end
    end
  end
  for key, h in pairs(have) do
    local e = l.items[key]
    if type(e) ~= "table" or type(e.lots) ~= "table" then
      e = { lots = {} }
      l.items[key] = e
    end
    local known, lots = 0, e.lots
    for _, lot in ipairs(lots) do known = known + (tonumber(lot.n) or 1) end
    local last = lots[#lots]
    if h.n > known then
      lots[#lots + 1] = { t = l.first and My.Evidence(key) or now, n = h.n - known }
      e.short = nil
    elseif h.n == known then
      e.short = nil
    elseif #lots > 1 and now - last.t < 120 and last.n >= known - h.n then  -- counted twice a moment ago
      last.n = last.n - (known - h.n)
      if last.n <= 0 then table.remove(lots) end
    else
      e.short = e.short or now
      if now - e.short > FAST.grace then
        My.Drop(e, known - h.n)
        e.short = nil
      end
    end
    e.id, e.link, e.n, e.bag, e.mail, e.up, e.over, e.ends, e.each = h.id, h.link, h.n, h.bag, h.mail, h.up, h.over, h.ends, h.each
    e.back, e.paid = back[key], paid[key]
    local vendor = My.VendorPays(h.id)
    if vendor > 0 then e.vendor = vendor end  -- kept: the game may not know the item right after you log in
    e.sale = (h.n > (h.bag or 0) or My.ForSale(key, h.id, SuffixOf(h.link), paid[key] ~= nil)) or nil  -- on the Unsold list, and the website's
  end
  for key, e in pairs(l.items) do
    if not have[key] then
      if type(e) ~= "table" or now - (tonumber(e.short) or now) > FAST.grace then
        l.items[key] = nil
      else
        e.short, e.n, e.bag, e.mail, e.up, e.over, e.ends, e.each = e.short or now, 0, nil, nil, nil, nil, nil, nil
      end
    end
  end
  l.first = nil
end

-- The same, once things have been quiet for a second: a thing on its way from one place to another is in both, or in
-- neither, for a moment.
function My.TrackSoon()
  local ask = {}
  My.asked = ask
  C_Timer.After(1, function()
    if My.asked ~= ask then return end
    if sell.state or buy.state then return My.TrackSoon() end
    My.ReadBank()
    My.Track()
    My.SaveGold()
    if Refresh then Refresh() end
  end)
end

-- A weapon's or armor's item level (false: it's something else; nil: the game doesn't know the item yet).
function My.ItemLevel(link, itemID)
  if not GEAR_CLASSES[select(6, C_Item.GetItemInfoInstant(itemID)) or -1] then return false end
  local ok, level
  if C_Item.GetDetailedItemLevelInfo and link then ok, level = pcall(C_Item.GetDetailedItemLevelInfo, link) end
  return ok and tonumber(level) or tonumber((select(4, C_Item.GetItemInfo(itemID))))
end

-- What one of these counts for in what you're worth, and what it would bring if it sold: its average less the auction
-- house's cut, or what a vendor pays when that's more. With too few sold to know an average, what others ask says little,
-- as asking is free (greens nobody buys, up for 100g): of 7,749 pieces of gear with 1 to 4 sales, those estimates came to 37%
-- more than was paid for them. Held to FAST.most times what a vendor pays it was 4% (December 2026). What Itemdex bought
-- counts at what it `paid` until it sells, unless it would bring less: buying doesn't make you richer, selling does.
-- `vendor`: what a vendor paid when last seen, for when the game doesn't know the item right now.
function My.Value(itemID, suffix, paid, vendor)
  local pays = My.VendorPays(itemID)
  if pays <= 0 then pays = vendor or 0 end
  local avg, about = My.Avg(itemID, suffix)
  if not avg and suffix then
    local s = Similar({ itemID = itemID, suffix = suffix })
    avg, about = s and s.avg and s.avg * FAST.gear, true
  end
  local brings = avg and avg * (1 - Cut(Data())) or 0
  if about then
    local gear = GEAR_CLASSES[select(6, C_Item.GetItemInfoInstant(itemID)) or -1]
    brings = math.min(brings, pays > 0 and pays * (gear and FAST.most or FAST.goods) or paid or 0)
  end
  brings = math.max(brings, pays)
  return paid and math.max(pays, math.min(paid, brings)) or brings, brings
end

-- The same for a list of things (key -> its id, link, n, paid, vendor).
function My.Sum(items)
  local things, all = 0, 0
  for key, e in pairs(items) do
    local n = type(e) == "table" and tonumber(e.n) or 0
    local id, suffix = strsplit(":", key)
    if n > 0 and tonumber(id) then
      local counts, brings = My.Value(tonumber(id), tonumber(suffix), tonumber(e.paid), tonumber(e.vendor))
      things, all = things + counts * n, all + brings * n
    end
  end
  return math.floor(things), math.floor(all)
end

-- What this character is worth now: its gold, with what waits in the mailbox; its things (in the bags, the mailbox, up for
-- sale, and in the bank as you last saw it; not what's bound to you: that can't be sold); and what all of it would bring if
-- everything sold. No things (nil) without prices to go by, and until Itemdex has seen your bags and your whole mailbox
-- once: else what was there all along would look like something you earned. The fourth: whether it has.
function My.Count()
  local gold, held = GetMoney() + (tonumber(settings.mailed[Who()]) or 0), My.HeldList()
  local seen = held.looked ~= nil and not held.first
  if not Data() then return gold, nil, nil, seen end
  local things, all = My.Sum(held.items)
  local bank = settings.bank[Who()]
  if type(bank) == "table" and type(bank.items) == "table" then
    local t, a = My.Sum(bank.items)
    things, all = things + t, all + a
  end
  return gold, things, all, seen
end

-- Your bank, while it's open: nobody can look into it from afar, so it counts as you last saw it. The first time, for the
-- time before as well: you had it all along. (Not the bank all your characters share: it isn't this one's.)
function My.ReadBank()
  if not (My.banking and C_Bank and C_Bank.FetchPurchasedBankTabIDs and type(settings) == "table") then return end
  if type(ItemdexData) ~= "table" or type(ItemdexData.suffixes) ~= "table" then return end
  local tabs = C_Bank.FetchPurchasedBankTabIDs(Enum.BankType and Enum.BankType.Character or 0)
  local items, slots, paid = {}, 0, My.PaidFor()
  for _, bag in ipairs(type(tabs) == "table" and tabs or {}) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      slots = slots + 1
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID and c.hyperlink and not c.isBound then
        local key, vendor = Key(c.itemID, SuffixOf(c.hyperlink)), My.VendorPays(c.itemID)
        items[key] = items[key] or { id = c.itemID, link = c.hyperlink, n = 0, paid = paid[key], vendor = vendor > 0 and vendor or nil }
        items[key].n = items[key].n + (c.stackCount or 1)
      end
    end
  end
  if slots == 0 then return end  -- not here yet
  local first = type(settings.bank[Who()]) ~= "table"
  settings.bank[Who()] = { t = time(), items = items }
  if first and Data() then
    local things, all = My.Sum(items)
    for _, p in ipairs(type(settings.gold[Who()]) == "table" and settings.gold[Who()] or {}) do
      if p.v then p.v, p.w = p.v + things, (p.w or p.v) + all end
    end
  end
end

-- What you're worth over time, per character (settings.gold), for the Wealth tab and the website: when, the gold on you (c) and
-- in your mailbox (m), what your things count for (v), and what they'd bring (w). The last point is always now's; the others are
-- an hour apart, and once it's two weeks ago one a day is enough.
function My.SaveGold()
  if type(settings) ~= "table" then return end
  local l = settings.gold[Who()]
  if type(l) ~= "table" then
    l = {}
    settings.gold[Who()] = l
  end
  local now, gold = time(), GetMoney()
  local all, things, ifSold, seen = My.Count()
  local p = { t = now, c = gold, m = all > gold and all - gold or nil, v = seen and things or nil, w = seen and ifSold or nil }
  local before = l[#l - 1]
  if type(before) == "table" and now - (tonumber(before.t) or 0) < 3600 then l[#l] = p else l[#l + 1] = p end
  if #l > 500 then
    local keep = {}
    for i, x in ipairs(l) do
      local after = l[i + 1]
      if i == 1 or not after or x.t > now - 14 * 86400 or date("%x", x.t) ~= date("%x", after.t) then keep[#keep + 1] = x end
    end
    while #keep > 500 do table.remove(keep, 2) end  -- never the first: that's where you started
    settings.gold[Who()] = keep
  end
end

-- Every character's points that say what it was worth, the oldest first; the richest character first.
function My.Worths()
  local out = {}
  for who, l in pairs(settings.gold) do
    local points = {}
    for _, p in ipairs(type(l) == "table" and l or {}) do
      if type(p) == "table" and tonumber(p.t) and tonumber(p.v) then
        points[#points + 1] = { t = p.t, gold = (tonumber(p.c) or 0) + (tonumber(p.m) or 0), things = p.v, all = tonumber(p.w) or p.v }
      end
    end
    if #points > 0 then out[#out + 1] = { who = who, points = points, last = points[#points] } end
  end
  table.sort(out, function(a, b)
    local x, y = a.last.gold + a.last.things, b.last.gold + b.last.things
    if x ~= y then return x > y end
    return a.who < b.who
  end)
  return out
end

-- What a character had at a time: its last point by then (nil: Itemdex didn't know it yet).
function My.At(points, t)
  local found
  for _, p in ipairs(points) do
    if p.t > t then break end
    found = p
  end
  return found
end

-- How much richer you got since then: each character against itself, so one that joins later doesn't count as earned.
function My.Grown(worths, since)
  local sum = 0
  for _, c in ipairs(worths) do
    local from = My.At(c.points, since) or c.points[1]
    sum = sum + c.last.gold + c.last.things - from.gold - from.things
  end
  return sum
end

-- An amount as exactly as it matters: whole gold from 100g on, whole silver from 1g on.
function My.Round(copper)
  local unit = math.abs(copper) >= 1000000 and 10000 or math.abs(copper) >= 10000 and 100 or 1
  return math.floor(copper / unit + 0.5) * unit
end

-- Who this is: the game gives every character an id of its own, so two with the same name, or two players' characters, never
-- get mixed up.
function My.Me()
  local _, class = UnitClass("player")
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local me = { id = UnitGUID("player"), class = class, level = UnitLevel("player"), faction = faction }
  settings.who[Who()] = me
  return me
end

-- This character's journey as one line of text, for Itemdex Sync: it sends it to the website if you join in there, and leaves
-- the realm's name out. The format's number, who it is, then each point: when, gold, things, what they'd bring.
function My.Journey()
  local me, l = My.Me(), settings.gold[Who()]
  if type(me.id) ~= "string" or type(l) ~= "table" then return end
  local parts = { "1" }
  for _, x in ipairs({ UnitName("player") or "?", GetRealmName() or "", me.class or "", me.level or 0, me.faction or "" }) do
    parts[#parts + 1] = (tostring(x):gsub("[;\"\\\n]", ""))
  end
  for i = math.max(1, #l - 399), #l do
    local p = l[i]
    if type(p) == "table" and tonumber(p.v) then  -- (%.0f: whole numbers over 2^31 too)
      parts[#parts + 1] = ("%.0f,%.0f,%.0f,%.0f"):format(p.t, (tonumber(p.c) or 0) + (tonumber(p.m) or 0), p.v, tonumber(p.w) or p.v)
    end
  end
  settings.journeys[me.id] = table.concat(parts, ";")
end

-- Cornering a suffix: an experiment of its own (the Lab's E6), off unless it's switched on in Itemdex Sync. The website picks a shelf:
-- one suffix, one armor type, ten levels. For two days Itemdex buys every green on it that's up under its usual price, with a
-- purse of its own (10g), and puts them up for double; what comes back unsold goes up for half more than usual, then for its usual
-- price. It has a tab and books of its own: what it holds isn't on the Sell tab, doesn't count as things to sell, and doesn't
-- follow the selling rules. settings.corners has a record of each: the shelf as it was given, with that day's usual prices (its
-- own sales, at double, mustn't push them up), since when it's on (t), until when it was (over), and what it bought. Its auctions are in
-- the ledger with the others, marked (a.corner: when the shelf was given, which says which one).
local function FromFile(f)
  if type(f) ~= "table" or type(f.items) ~= "table" or type(f.key) ~= "string" or not tonumber(f.at) then return nil end
  if corner.file and corner.file.at == f.at then return corner.file end
  local c = { at = f.at, key = f.key, name = tostring(f.name or f.key), suffix = tostring(f.suffix or ""), type = tonumber(f.type), low = tonumber(f.low),
              high = tonumber(f.high), purse = tonumber(f.purse) or 0, hours = tonumber(f.hours) or 48, asks = {}, usual = {}, names = {} }
  for i, times in ipairs(type(f.asks) == "table" and f.asks or { 2, 1.5, 1 }) do c.asks[i] = tonumber(times) or 1 end
  for _, i in ipairs(f.items) do
    if type(i) == "table" and tonumber(i.item) and tonumber(i.suffix) and (tonumber(i.usual) or 0) > 0 then
      local key = Key(i.item, i.suffix)
      c.usual[key], c.names[key] = i.usual, tostring(i.name or "")
    end
  end
  corner.file = c
  return c
end

-- This character's corner, from its first buy on until it's over.
function corner.Now()
  local c = settings.corners[#settings.corners]
  return c and not c.over and c.who == Who() and c or nil
end

-- The shelf the Corner tab is about: the one that's on, else the one in the file, unless that one has been.
function corner.Shelf()
  local c, d = corner.Now(), Data()
  if c or not d then return c end
  c = FromFile(d.corner)
  for _, old in ipairs(settings.corners) do
    if c and old.at == c.at then return nil end
  end
  return c
end

-- Does it buy? For so many hours from its first buy on, and as long as it's switched on in Itemdex Sync: then its shelf is in the file.
function corner.Buying(c)
  local d = Data()
  return c ~= nil and d ~= nil and type(d.corner) == "table" and d.corner.at == c.at and (not c.t or time() < c.t + c.hours * 3600)
end

-- A corner's books: what it paid, the deposits it lost, what came back after the auction house's cut, and of each green how many
-- it still has, how many came back unsold and what one cost. Emptied (corner.books) when something's bought, posted or in the mail.
function corner.Books(c)
  local b = corner.books[c.at]
  if b then return b end
  b = { spent = 0, lost = 0, back = 0, n = 0, sold = 0, left = {}, over = {}, paid = {}, links = {} }
  for _, x in ipairs(type(c.buys) == "table" and c.buys or {}) do
    b.spent, b.n, b.left[x.key], b.paid[x.key], b.links[x.key] = b.spent + x.each, b.n + 1, (b.left[x.key] or 0) + 1, x.each, x.link
  end
  for _, l in pairs(settings.auctions) do
    for _, a in ipairs(type(l) == "table" and type(l.list) == "table" and l.list or {}) do
      local n = a.corner == c.at and (tonumber(a.sold) or 0) or nil
      if n and n > 0 then
        b.back, b.sold, b.left[a.key] = b.back + (tonumber(a.got) or 0), b.sold + n, math.max(0, (b.left[a.key] or 0) - n)
      elseif n and (a.expired or a.canceled) then
        b.lost, b.over[a.key] = b.lost + (tonumber(a.deposit) or 0), (b.over[a.key] or 0) + (a.expired and 1 or 0)
      end
    end
  end
  corner.books[c.at] = b
  return b
end

-- What's in it now: of each corner, what it paid and hasn't got back. It never buys past the purse with that, so all of them together
-- can't lose more; and what one earned doesn't make the next one's purse any bigger.
function corner.In()
  local sum = 0
  for _, c in ipairs(settings.corners) do
    local b = corner.Books(c)
    sum = sum + math.max(0, b.spent + b.lost - b.back)
  end
  return sum
end

function corner.Left(c)
  return math.max(0, c.purse - corner.In())
end

-- Your gold that's set aside for it: what it may still spend, while it buys. The Buy tab spends what's over (My.Spare).
function corner.Aside()
  local c = corner.Now()
  return c and corner.Buying(c) and math.min(corner.Left(c), My.Purse()) or 0
end

function My.Spare()
  return math.max(0, My.Purse() - corner.Aside())
end

-- Of your auctions and your mail, how many things are the corner's: they don't count as things to sell (My.Stock).
function corner.Away()
  local c, n = corner.Now(), 0
  for key, left in pairs(c and corner.Books(c).left or {}) do
    local e = My.HeldList().items[key]
    n = n + math.max(0, left - (type(e) == "table" and tonumber(e.bag) or 0))
  end
  return n
end

-- Is a green the corner's to buy? Then the Buy tab leaves it alone.
function corner.Has(key)
  local c = corner.Now()
  return c ~= nil and c.usual[key] ~= nil and corner.Buying(c)
end

-- The corner that left a thing over, if any: it's back on the Sell tab, but what it brings still goes in that one's books.
function corner.Of(key)
  for i = #settings.corners, 1, -1 do
    local c = settings.corners[i]
    if c.over and (corner.Books(c).left[key] or 0) > 0 then return c end
  end
  return nil
end

-- Its auctions, with how each stands: "up", "over" (look in the mailbox), "sold", or "back".
function corner.Auctions(c)
  local out = {}
  for _, a in ipairs(Ledger().list) do
    if a.corner == c.at then
      local ends = (tonumber(a.t) or 0) + (tonumber(a.hours) or 24) * 3600
      out[#out + 1] = { a = a, ends = ends, how = (tonumber(a.sold) or 0) > 0 and "sold" or (a.expired or a.canceled) and "back"
        or time() < ends and "up" or "over" }
    end
  end
  return out
end

-- Another visit to the auction house: it looks anew. Corners as old as the ledger's oldest auctions are forgotten with them.
function corner.Reset()
  corner.token = NewToken(corner.token)
  corner.looking, corner.lookedAt, corner.scanned, corner.offers = false, nil, nil, {}
  for _, t in ipairs({ corner.rows, corner.seen, corner.skipped, corner.books }) do wipe(t) end
  local keep = {}
  for _, c in ipairs(settings.corners) do
    if type(c) == "table" and type(c.usual) == "table" and type(c.names) == "table" and type(c.asks) == "table" and tonumber(c.at)
      and (tonumber(c.t) or 0) >= time() - LEDGER_DAYS * 86400 then keep[#keep + 1] = c end
  end
  settings.corners = keep
end

-- It begins with its first buy.
function corner.Begin(c)
  if not c.t then
    c.t, c.who, c.buys = time(), Who(), {}
    settings.corners[#settings.corners + 1] = c
  end
  return c
end

-- It's over when it buys no more and nothing's left to sell, or after five days: what's left then goes back to the Sell tab.
function corner.Check(stop)
  local c, left = corner.Now(), 0
  if not c or not Data() then return end
  local b = corner.Books(c)
  for _, n in pairs(b.left) do left = left + n end
  if not stop and (left > 0 or corner.Buying(c)) and time() < c.t + corner.life then return end
  c.over = time()
  local made = b.back - b.spent - b.lost
  Print(("The corner (%s) is over: %s paid for %d, %s back for %d that sold, so %s %s so far%s. See how it went on the website, Lab, Corner."):format(
    c.name, Money(b.spent + b.lost), b.n, Money(b.back), b.sold, Money(math.abs(made)), made >= 0 and "earned" or "lost",
    left > 0 and (" (%d left: they're on your Sell tab now)"):format(left) or ""))
end

-- One line about it for Itemdex Sync, which asks the website for the same shelf every hour, and for another one when this one is over: the
-- format's number, when it was given, its key, how it stands, since when, what it paid, lost and got back, how many it bought and sold.
function corner.Save()
  local c = settings.corners[#settings.corners]
  local b = c and corner.Books(c)
  settings.cornerline = c and table.concat({ "1", c.at, (c.key:gsub("[;\"\\\n]", "")), c.over and "over" or corner.Buying(c) and "buying" or "selling",
    c.t, b.spent, b.lost, b.back, b.n, b.sold }, ";") or nil
end

-- What was posted, and what its price was based on, so the results can say which prices sell: `how` it was
-- set (FastPrice's word for it, "plan", "patient", "corner", or "anyway": yours), your own touch (`mine`), its usual
-- price and its average, how many others were up and the cheapest of them, how many sell a day, how often it had
-- come back (row.note), what Itemdex paid for it, since when you had it, and the corner it's from, with which try it is.
function RecordPost(p)
  local d, row = Data(), p.row
  local n, list, paid, from = row.note or {}, Ledger().list, My.Paid(row.key), row.corner or corner.Of(row.key)
  list[#list + 1] = { t = time(), id = row.itemID, link = row.link, name = LinkName(row.link) or ItemName(row.itemID),
                      qty = p.qty, each = p.price, hours = DurationHours(p.duration), deposit = p.deposit,
                      house = d and d.house or nil, anyway = p.anyway or nil, rules = settings.rules,
                      how = p.anyway and "anyway" or row.planned and "plan" or n.how or "patient", mine = n.mine,
                      usual = n.usual or My.Worth(row.itemID, row.suffix), up = n.up, low = n.low, pace = n.pace,
                      back = n.back, stack = row.commodity or nil, paid = paid and math.floor(paid + 0.5) or nil,
                      key = row.key, avg = n.avg or My.Avg(row.itemID, row.suffix) or nil, had = My.Since(row.key),
                      corner = from and from.at or nil, try = n.try }
  wipe(corner.books)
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
  local held, box, gold = My.HeldList(), {}, 0
  local shown, total = GetInboxNumItems()
  local items = math.max(0, (tonumber(total) or 0) - (tonumber(shown) or 0))  -- mail past what the box shows: things, most likely
  for i = 1, tonumber(shown) or 0 do
    local _, _, _, subject, money, _, daysLeft, holds = GetInboxHeaderInfo(i)
    gold = gold + (tonumber(money) or 0)
    if (tonumber(holds) or 0) > 0 then
      items = items + 1
      for j = 1, GetInboxItemLink and GetInboxItem and (ATTACHMENTS_MAX_RECEIVE or 16) or 0 do
        local link = GetInboxItemLink(i, j)
        local _, id, _, n = GetInboxItem(i, j)
        id = tonumber(id) or type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        if link and id then
          local key = Key(id, SuffixOf(link))
          box[key] = box[key] or { id = id, link = link, n = 0 }
          box[key].n = box[key].n + (tonumber(n) or 1)
        end
      end
    end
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
          local had = tonumber(a.sold) or 0
          a.sold = math.min(tonumber(a.qty) or count, had + count)
          local e = My.KeyOf(a) and held.items[My.KeyOf(a)]
          if type(e) == "table" and type(e.lots) == "table" then My.Drop(e, a.sold - had) end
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
  held.mail, held.bought = box, {}
  settings.mailed[Who()] = gold > 0 and gold or nil
  if (tonumber(total) or 0) <= (tonumber(shown) or 0) then held.looked = now end  -- all of it was there to see
  if sold > 0 then wipe(buy.unsold) end
  if sold > 0 or back > 0 then
    wipe(corner.books)
    local news = {}
    if sold > 0 then news[#news + 1] = ("%d sold, %s to you after the cut"):format(sold, Money(got)) end
    if back > 0 then news[#news + 1] = ("%d came back (expired or canceled)"):format(back) end
    Print("Your auctions, from the mail: " .. table.concat(news, "; ")
      .. ". Log out or /reload to save them for the website's Your bags page.")
  end
  corner.Check()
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

search = { queue = {}, job = nil, sending = false, retry = false, keys = {}, names = {}, keep = 3600 }

-- What it looked up stays in mind: whoever goes to the mailbox and comes back finds the same prices at once, and nothing is
-- searched twice in ten minutes (STALE; the game allows 100 searches a minute). What's older shows, too, up to search.keep
-- seconds, and gets a quiet second look meanwhile (search.Ahead). Loading newer prices (/reload) starts afresh.
-- search.keys: the auctions of each auction house key; search.names: the keys of each item.
function search.ID(k)
  return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0)
end

function search.Remember(job, result)
  if job.kind == "browse" and job.itemID then
    local lines = {}
    for _, r in ipairs(result) do
      if type(r.itemKey) == "table" and r.itemKey.itemID == job.itemID then lines[#lines + 1] = r end
    end
    search.names[job.itemID] = { at = GetTime(), lines = lines }
  elseif job.kind == "search" then
    local k, d = job.key, Data()
    local id = search.ID(k)
    search.keys[id] = { at = GetTime(), offers = result, full = job.full }
    sell.Heard(id, search.keys[id])
    -- the game has a number of its own for every suffix: which one is which, its auctions tell
    for _, o in ipairs((tonumber(k.itemSuffix) or 0) ~= 0 and d and type(d.suffixes) == "table" and result or {}) do
      if o.suffix and d.suffixes[o.suffix] then settings.suffixIDs[k.itemSuffix] = d.suffixes[o.suffix] break end
    end
  end
end

-- What it remembers of a key: { at, offers }, when it's not too old and tells enough (`enough`, as for Search); else nil.
function search.Recall(k, enough)
  local m = search.keys[search.ID(k)]
  if m and GetTime() - m.at <= search.keep and (m.full or enough and enough(m.offers)) then return m end
  return nil
end

-- Is what it knows since `at` old enough for another look?
function search.Old(at)
  return GetTime() - at > STALE
end

-- What's too old to use goes (at every visit).
function search.Tidy()
  for _, list in ipairs({ search.keys, search.names }) do
    for id, m in pairs(list) do
      if GetTime() - m.at > search.keep then list[id] = nil end
    end
  end
end

-- Bought, or somebody was faster: that auction is gone. Of what stacks: look it up again next time.
function search.Gone(o)
  if o.commodity then
    search.keys[search.ID({ itemID = o.entry.item })] = nil
    return
  end
  for _, m in pairs(search.keys) do
    for i, x in ipairs(m.offers) do
      if x.auctionID == o.auctionID then return table.remove(m.offers, i) end
    end
  end
end

-- The name of a key's suffix ("of the Owl"), when that can be told without looking at its auctions: by its number, or by the
-- name the auction house has for it. nil: only its auctions can tell. The second result: the game is still looking its name up.
function search.Suffix(k, base)
  local known = (tonumber(k.itemSuffix) or 0) ~= 0 and settings.suffixIDs[k.itemSuffix]
  if known then return known end
  local info = AH.GetItemKeyInfo and AH.GetItemKeyInfo(k)
  local name = info and info.itemName
  base = C_Item.GetItemNameByID(k.itemID) or base
  if type(name) == "string" and type(base) == "string" and #name > #base + 1 and name:sub(1, #base) == base then
    return name:sub(#base + 2)
  end
  return nil, info == nil
end

function Finish(job, result)
  if search.job ~= job then return end
  search.job, search.idle = nil, GetTime()
  if result then search.Remember(job, result) end
  if job.token.live then
    local ok, err = pcall(job.done, result, GetTime())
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
  for i = #search.queue, 1, -1 do
    if not search.queue[i].token.live then table.remove(search.queue, i) end
  end
  -- you're looking at something in the auction house's own window (ui.LookFor): a search by name would take its list away
  local at, held = 1, GetTime() < (search.hold or 0)
  while held and search.queue[at] and search.queue[at].kind == "browse" do at = at + 1 end
  local job = search.queue[at]
  if not (job or search.queue[1]) then return end
  local due = not job or My.PressDue()
  if due or (AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady()) then
    if not search.retry then  -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY calls Next again, too
      search.retry = true
      C_Timer.After(due and 0.3 or 1, function()
        search.retry = false
        Next()
      end)
    end
    return
  end
  table.remove(search.queue, at)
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
  table.insert(search.queue, job.first and 1 or #search.queue + 1, job)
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

-- Browse by name, to find the item's auction house key (as the game's own search box does). `again`: also when it's remembered.
function Browse(name, itemID, token, done, again)
  local known = not again and search.names[itemID]
  if known and GetTime() - known.at <= search.keep then return done(known.lines, known.at) end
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

-- Browse a shelf (corner): the greens of one armor type and ten levels, with `text` in their name if it's given, the cheapest
-- first, until they cost more than anything on it sells for.
function corner.Browse(text, c, most, token, done)
  local job = { kind = "browse", token = token, results = {}, done = done, most = corner.pages, first = text == "" }  -- (the second try)
  job.send = function()
    job.results = {}
    AH.SendBrowseQuery({ searchString = text, sorts = BROWSE_SORTS, minLevel = c.low, maxLevel = c.high,
                         filters = FILTER.UncommonQuality and { FILTER.UncommonQuality } or QUALITIES,
                         itemClassFilters = { { classID = 4, subClassID = c.type } } })
  end
  job.read = function() return job.results end
  job.found = function()
    local last = job.results[#job.results]
    return type(last) == "table" and (tonumber(last.minPrice) or 0) >= most
  end
  Enqueue(job)
end

-- Every auction for one item key, and when that was: done(offers, at). opts.commodity says which kind it is when known;
-- opts.enough(offers) says when the pages so far are enough (results come cheapest first). What it remembers is given back at
-- once, unless opts.again wants to know how it is now. The offers are what's remembered: copy them before you change them.
function Search(itemKey, token, opts, done)
  local known = not opts.again and search.Recall(itemKey, opts.enough)
  if known then return done(known.offers, known.at) end
  local job = { kind = "search", token = token, key = itemKey, itemID = itemKey.itemID, resultKey = itemKey, first = opts.first,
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
  job.full = full and true or nil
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
  if ok and isFull then job.full = true end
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
  if job.found() or AH.HasFullBrowseResults() or job.pages >= (job.most or MORE_PAGES) then return Finish(job, job.results) end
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
  search.foreign = GetTime()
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

-- `why`: it isn't up any more, so what's remembered forgets it, too, and its line in the list says so.
function DropOffer(o, why)
  if why then search.Gone(o) end
  for i, x in ipairs(buy.offers) do
    if x == o then
      table.remove(buy.offers, i)
      if why then buy.Went(o.entry, why) end
      if o == buy.chosen then  -- the line you clicked: it goes on with the one below
        buy.chosen, buy.on = nil, buy.offers[i]
      elseif o == buy.on then
        buy.on = buy.offers[i]
      end
      return
    end
  end
  for i, x in ipairs(corner.offers) do  -- (it may have looked again since: the same auction, not the same table)
    if x.auctionID == o.auctionID then
      table.remove(corner.offers, i)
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
  local left, money = Left(), My.Spare()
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

-- The next purchase: the line you clicked, else the first one in the list that can be bought now, from the line below the
-- last one you clicked and bought on down. A line you clicked is yours to buy with plenty to sell already, too: units, cost and,
-- when it can't be (0 units), why.
function NextOffer()
  if buy.want then return nil end  -- the one you clicked is still being looked up
  local n, from = #buy.offers, 1
  for i, o in ipairs(buy.offers) do
    if o == buy.chosen then return o, Fit(o) end
    if o == buy.on then from = i end
  end
  buy.chosen = nil
  if My.Stock() >= settings.limit then return nil end  -- plenty to sell already
  for k = 0, n - 1 do
    local o = buy.offers[(from + k - 1) % n + 1]
    local qty, total = Fit(o)
    if qty > 0 then return o, qty, total end
  end
  return nil
end

-- Was it up a moment ago? Looked up this visit, and not long since. If not, it's looked up once more before it's bought.
function buy.Fresh(o)
  return (o.at or 0) >= (visit.at or 0) and GetTime() - (o.at or 0) <= STALE
end

-- What you can spend, and what's kept back of your gold.
function buy.Spare()
  local aside = corner.Aside()
  return Money(My.Spare()) .. ((settings.keep > 0 or aside > 0) and (" (Itemdex keeps %s for deposits%s)"):format(Money(settings.keep),
    aside > 0 and (" and " .. Money(aside) .. " for the corner") or "") or "")
end

-- Why a line you clicked can't be bought, in words.
function buy.WhyNot(o, why)
  if why == "over budget" then
    return ("It costs %s, and your budget has %s left."):format(Money(o.total), Money(Left()))
  elseif why == "not enough gold" then
    return ("It costs %s, and you can spend %s."):format(Money(o.total), buy.Spare())
  end
  return "You have as many of it as your list wants."
end

-- Why nothing can be bought now, in words.
function NothingToBuy()
  if My.Stock() >= settings.limit then
    return ("You have %d things to sell already (your limit: %d). Sell those first%s"):format(My.Stock(), settings.limit,
      #buy.offers > 0 and ", or buy one from the list anyway: click Buy on its line." or ": buying goes on once you have fewer.")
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
      local kept = buy.Spare():match("%(.*$")
      return kept and ("What's left costs more than the %s you can spend %s."):format(Money(My.Spare()), kept)
        or "You don't have enough gold for what's left on your list."
    end
  end
  return "Nothing to buy at or under your prices right now."
end

local function SortOffers()
  if Picked(Data()).auto then  -- the most profit for the gold and the room to sell each takes, first
    local gold, room = math.max(1, My.Spare()), math.max(1, settings.limit - My.Stock())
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

-- What to buy for one list entry from one search (of an auction house key, `at` that time): commodities as one purchase of the
-- cheapest units at or under the max price, other items auction by auction.
local function Plan(entry, offers, st, key, at)
  local out = {}
  if not offers then return out end
  local want, id = Wanted(entry) - st.units, search.ID(key)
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
    if qty > 0 and buy.skipped[id] then
      st.skipped = true
    elseif qty > 0 then
      out[1] = { commodity = true, entry = entry, levels = levels, qty = qty, total = total, price = total / qty, key = key, id = id, at = at }
      st.units, st.planned = st.units + qty, st.planned + 1
    end
    return out
  end
  local last
  for _, x in ipairs(offers) do
    -- a listing whose suffix doesn't match (or can't be told) is never bought for a suffix entry
    if x.others > 0 and x.suffix == entry.suffix then
      if last then last.next = x.price end  -- what the next one for sale asks, for ui.BuyTooltip
      last = nil
      st.cheapest = math.min(st.cheapest or math.huge, x.price)
      if x.price <= entry.max and buy.skipped[x.auctionID] then
        st.skipped = true
      elseif x.price <= entry.max and x.qty <= want then
        last = { auctionID = x.auctionID, price = x.price, total = x.total, qty = x.qty, link = x.link, entry = entry, key = key, id = id, at = at }
        out[#out + 1] = last
        want = want - x.qty
        st.units, st.planned = st.units + x.qty, st.planned + 1
      end
    end
  end
  return out
end

-- What there is of an entry that can't be bought, in words, and its line in the list (no text: it has none).
local function NoneText(entry, st)
  if st.missing then return st.missing end
  if st.skipped then return "skipped: click to bring it back" end
  if not st.cheapest then return "none for sale now" end
  return ("none at or under %s (cheapest %s)"):format(Money(entry.max), Money(st.cheapest))
end

function buy.Note(entry, text)
  for i = #buy.notes, 1, -1 do
    if buy.notes[i].entry == entry then table.remove(buy.notes, i) end
  end
  if text then buy.notes[#buy.notes + 1] = { entry = entry, text = text } end
end

-- One of an entry's offers went: was it the last one, its line stays and says why.
function buy.Went(entry, why)
  for _, o in ipairs(buy.offers) do
    if o.entry == entry then return end
  end
  if Wanted(entry) > 0 then buy.Note(entry, why) end
end

-- What's on the list, by its own name: with its suffix, which the game only knows from a link.
function buy.Name(entry)
  return entry.suffix and type(entry.name) == "string" and entry.name or ItemName(entry.item, entry.name)
end

-- Surely another suffix than the list wants? Then its auctions needn't be looked at. (By the names the website knows, so it
-- holds in any language of the game: what isn't one of those is looked at.)
local function OtherSuffix(entry, k)
  local d = Data()
  local names = d and entry.suffix and type(d.suffixes) == "table" and d.suffixes or {}
  local is = names[entry.suffix] and search.Suffix(k, entry.base)
  if not is or is == names[entry.suffix] then return false end
  for _, name in pairs(names) do
    if name == is then return true end
  end
  return false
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
  if buy.quiet then  -- all of it remembered: a word about that, where you see the list
    if ui.tab == "buy" and not buy.byHand then
      Say(("%d to buy. Prices from your last look, %s%s."):format(n, My.Ago(buy.from), search.Old(buy.from)
        and ": Itemdex checks them again while you go on" or ""), true)
    end
  elseif n == 0 then
    Say("Scan done: nothing on your list is for sale at or under your prices (and budget) right now.")
  else
    Say(("Scan done: %d to buy. Buy at the end of a line buys that one, the big button buys the lit one."):format(n))
  end
  if not (buy.chosen or ui.turned and ui.tab == "buy") then ui.follow = true end
end

-- The line you clicked while it was still being looked up: it's the next one now, or why not.
local function Found(entry)
  buy.want = nil
  for _, o in ipairs(buy.offers) do
    if o.entry == entry then
      buy.chosen, buy.on = o, nil
      return
    end
  end
  for _, n in ipairs(buy.notes) do
    if n.entry == entry then Say(buy.Name(entry) .. ": " .. n.text .. ".", true) end
  end
end

-- Looks an entry up: under which keys the auction house has it (`names`: asks that again, too), then the auctions of each
-- (`again`: anew), and what of those to buy: done(st, offers) once all of it is in. st.at: since when it's known.
local function LookUp(entry, token, names, again, done)
  local st, out = { pending = 1, planned = 0, units = 0 }, {}
  local function Part(answer, at)
    if not answer then st.missing = "no answer from the auction house (click Scan list to try again)" end
    st.at = math.min(st.at or at, at)
    st.pending = st.pending - 1
    if st.pending == 0 then done(st, out) end
  end
  local name = C_Item.GetItemNameByID(entry.item) or ((entry.base or "") ~= "" and entry.base) or entry.name
  Browse(name, entry.item, token, function(results, since)
    local seen = {}
    for _, r in ipairs(results or {}) do
      local k = r.itemKey
      if type(k) == "table" and k.itemID == entry.item then
        local id = search.ID(k)
        if not seen[id] and not OtherSuffix(entry, k) then
          seen[id] = true
          st.pending = st.pending + 1
          Search(k, token, { enough = BuyEnough(entry), again = again, first = buy.want == entry }, function(offers, at)
            for _, o in ipairs(Plan(entry, offers, st, k, at)) do out[#out + 1] = o end
            Part(offers, at)
          end)
        end
      end
    end
    Part(results, next(seen) and math.huge or since)  -- (its auctions tell how old it is; with none, the list of keys does)
  end, names)
end

local function ScanEntry(entry, token, again)
  LookUp(entry, token, again, again, function(st, offers)
    for _, o in ipairs(offers) do buy.offers[#buy.offers + 1] = o end
    if not buy.byHand then SortOffers() end  -- (you've picked a line already: what comes in now goes under the rest)
    buy.todo[entry], buy.looked[entry] = nil, st.at
    buy.Note(entry, st.planned == 0 and NoneText(entry, st) or nil)
    buy.from = math.min(buy.from or st.at, st.at)  -- how old what it remembers is, at the most
    buy.done = buy.done + 1
    if buy.want == entry then Found(entry) end
    if buy.done >= buy.total then ScanFinished() end
  end)
end

-- What a second look at an entry found (`id`: under that key of it only), in the place of what was known. The line you clicked stays
-- the next one while it's still there. Is something else next now, or for another price? The big button rests a moment.
function buy.Put(entry, id, look)
  local st, place, chosen, on, had = { planned = 0, units = 0 }, nil, nil, nil, {}
  local was, _, cost = NextOffer()
  for i = #buy.offers, 1, -1 do
    local x = buy.offers[i]
    if x.entry == entry and (not id or x.id == id) then
      place, chosen, on, had[x.auctionID or 0] = i, x == buy.chosen and x or chosen, on or x == buy.on, true
      table.remove(buy.offers, i)
    elseif x.entry == entry then
      st.units = st.units + x.qty
    end
  end
  local new, still, cheaper
  new, st = look(st)
  for i, x in ipairs(new) do
    table.insert(buy.offers, place and place + i - 1 or #buy.offers + 1, x)
    if chosen and (x.commodity or x.auctionID == chosen.auctionID) then still = x end
    if chosen and not cheaper and not had[x.auctionID or 0] and x.total <= chosen.total then cheaper = x end
  end
  if cheaper and not still then  -- one came up for less (or as much) since: then that's the one
    still = cheaper
    if cheaper.total < chosen.total then Say("There's a cheaper " .. OfferName(cheaper) .. " now, for " .. Money(cheaper.total) .. ".", true) end
  end
  if chosen then
    buy.chosen, buy.on = still, not still and buy.offers[place] or nil
    if not still then
      Say(OfferName(chosen) .. " is gone: somebody was faster." .. (new[1] and (" There's another one, for " .. Money(new[1].total) .. ".") or ""), true)
      ui.follow = true
    end
  elseif on then
    buy.on = buy.offers[place]
  end
  if not place and new[1] and not buy.byHand then SortOffers() end  -- there was none: it takes its place in the list
  buy.Note(entry, st.units == 0 and NoneText(entry, st) or nil)
  local now, _, costs = NextOffer()
  if ui.tab == "buy" and (was or now) and (not (was and now) or costs ~= cost or (now.auctionID or now.entry) ~= (was.auctionID or was.entry)) then
    ui.Rest("Look: it changed")
  end
end

-- One look at what's up right now of what an offer is of: from an earlier visit, or a while ago, it may be gone.
function buy.Check(o)
  if o.checking then return end
  local entry, id, mine = o.entry, o.id, {}
  for _, x in ipairs(buy.offers) do
    if x.entry == entry and x.id == id then x.checking, mine[#mine + 1] = true, x end
  end
  Search(o.key, buy.token, { commodity = o.commodity, first = true, again = true, enough = BuyEnough(entry) }, function(offers, at)
    for _, x in ipairs(mine) do x.checking, x.at = nil, offers and x.at or at end  -- (no answer: the purchase itself will tell)
    if not offers then return end
    buy.looked[entry] = at
    buy.Put(entry, id, function(st) return Plan(entry, offers, st, o.key, at), st end)
  end)
end

-- Of what your list still wants, what was looked up the longest ago, when that's a while: a cheap one may have come up since.
function buy.Old()
  if ui.tab ~= "buy" and My.Stock() >= settings.limit then return nil end
  local entry, at
  for e, t in pairs(buy.looked) do
    if search.Old(t) and (not at or t < at) and not buy.todo[e] and Wanted(e) > 0 then entry, at = e, t end
  end
  return entry
end

-- A quiet second look at one of those. It knows its key? Then that's all it asks for.
function buy.Again(entry)
  local known, mine = search.names[entry.item], {}
  local has = false
  for _, r in ipairs(known and known.lines or {}) do has = has or not OtherSuffix(entry, r.itemKey) end
  for _, x in ipairs(buy.offers) do
    if x.entry == entry then x.checking, mine[#mine + 1] = true, x end
  end
  buy.looked[entry] = GetTime()
  LookUp(entry, buy.token, not has, true, function(st, offers)
    for _, x in ipairs(mine) do x.checking = nil end
    if not st.missing then buy.Put(entry, nil, function() return offers, st end) end
  end)
end

-- What's to be looked at again before it's bought (search.Ahead): the line under your mouse, the next one, and the two after that.
-- The second result: that can't wait, you're about to buy it. (Still selling? Then nothing here is that urgent.)
function buy.Due()
  local here = ui.tab == "buy"
  local o, n, from, seen = here and ui.over and ui.over.offer, #buy.offers, 1, 0
  if o and not buy.Fresh(o) and Fit(o) > 0 then return o, true end
  if n == 0 or not here and My.Stock() >= settings.limit then return nil end
  o = NextOffer()
  for i, x in ipairs(buy.offers) do
    if x == o then from = i end
  end
  for k = 0, n - 1 do
    local x = buy.offers[(from + k - 1) % n + 1]
    if Fit(x) > 0 then
      if not buy.Fresh(x) then return x, here and x == o end
      seen = seen + 1
      if seen >= 3 then return nil end
    end
  end
  return nil
end

-- The list starts over: nothing looked up, no line clicked.
function buy.Clear()
  for _, t in ipairs({ buy.offers, buy.notes, buy.todo, buy.looked, buy.skipped, buy.unsold }) do wipe(t) end
  buy.total, buy.done, buy.chosen, buy.on, buy.want, buy.byHand, buy.from = 0, 0, nil, nil, nil, nil, nil
end

-- No more hand-picking: from here on it buys down the list by itself again, one per press.
function buy.LetGo()
  buy.chosen, buy.on, buy.want = nil, nil, nil
end

-- What's with something on your list: "want" (to be looked up), "stocked" (you have enough of it, unsold), "corner" (its own tab
-- buys it), "uncounted" (it has no count: never bought), "done" (bought). nil: it isn't an item.
function buy.Kind(entry)
  if not (type(entry) == "table" and tonumber(entry.item) and (tonumber(entry.max) or 0) > 0) then return nil end
  if (tonumber(entry.units) or 0) < 1 then return "uncounted" end
  if corner.Has(Key(entry.item, entry.suffix)) then return "corner" end
  if Wanted(entry) > 0 then return "want" end
  return (settings.got[GotKey(entry)] or 0) < entry.units and "stocked" or "done"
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

-- Looks up what's on your list. `auto`: by itself, so without a word in chat. `again`: also what it remembers.
function ScanList(auto, again)
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  if buy.state then return Say("Wait for the purchase in progress to finish.") end
  buy.token = NewToken(buy.token)
  buy.scanned = true
  buy.Clear()
  local picked = Picked(d)
  if picked == NOTHING then
    buy.scanned = false
    Say("You picked nothing to buy. Pick a list with the button at the top (the Sell tab still works).", auto)
    return Refresh()
  end
  local list, entries = picked.shopping, {}
  local uncounted, stocked = 0, 0
  for i, entry in ipairs(list) do
    local kind = buy.Kind(entry)
    if kind then entry.index = i end
    if kind == "uncounted" then
      uncounted = uncounted + 1
    elseif kind == "corner" then
      buy.Note(entry, "on your corner's shelf: the Corner tab buys it")
    elseif kind == "want" then
      entries[#entries + 1], buy.todo[entry] = entry, true
    elseif kind == "stocked" then  -- the list wants it, but you have enough
      stocked = stocked + 1
      buy.Note(entry, ("you have %d unsold: sell first"):format(Unsold(entry)))
    end
  end
  buy.total, buy.stocked = #entries, stocked
  ui.page, ui.follow = 1, true
  if buy.total > 0 then
    buy.quiet = true  -- what it remembers is there at once: no news
    for _, entry in ipairs(entries) do ScanEntry(entry, buy.token, again) end
    buy.quiet = nil
    local left = buy.total - buy.done
    if left > 0 then Say(("Looking up %d thing%s on your list..."):format(left, left == 1 and "" or "s"), true) end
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

-- A click on a line of the Buy list: that one's next, even with plenty to sell already. One that's still to be looked up goes first
-- then, and one you skipped comes back. A second click right after it looks for the thing in the auction house's own window.
function buy.Clicked(o, entry)
  if buy.state or sell.state then return end
  entry = entry or o.entry
  local what, now, name = o and o.auctionID or entry, GetTime(), o and OfferName(o) or buy.Name(entry)
  local twice = ui.clicked == what and now - ui.clickedAt < 0.5
  ui.clicked, ui.clickedAt, ui.auto = not twice and what or nil, now, false  -- you're picking: it stays on this tab
  if not ahOpen then return Say("Open the auction house to buy " .. name .. ".", true) end
  if twice then
    Say(ui.LookFor(entry) and "The auction house's own window looks for " .. name .. " now."
      or "Look for " .. name .. " in the auction house's own window.", true)
    return Refresh()
  end
  buy.byHand = true
  if o then
    buy.LetGo()
    buy.chosen = o
    if not buy.Fresh(o) and Fit(o) > 0 then buy.Check(o) end
    return Refresh()
  end
  local skipped
  for id, e in pairs(buy.skipped) do
    if e == entry then buy.skipped[id], skipped = nil, true end
  end
  if buy.todo[entry] or skipped then
    buy.LetGo()
    buy.want = entry
    if skipped then
      buy.total, buy.todo[entry], buy.quiet = buy.total + 1, true, true
      ScanEntry(entry, buy.token)
      buy.quiet = nil
    end
    for i, job in ipairs(search.queue) do
      if job.token == buy.token and job.itemID == entry.item then
        table.insert(search.queue, 1, table.remove(search.queue, i))
        break
      end
    end
    if buy.want then Say("Looking up " .. name .. " first.", true) end
  else
    local why
    for _, n in ipairs(buy.notes) do why = n.entry == entry and n.text or why end
    Say(name .. ": " .. (why or "not on your list any more") .. ". Double-click to look for it in the auction house's own window.", true)
  end
  Refresh()
end

-- The Buy button at the end of a line: that one, now. Your click, one purchase, even with plenty to sell already.
function buy.Now(o)
  if buy.state == "confirm" then
    if buy.pending.offer == o then BuyClick() end
    return
  elseif buy.state or sell.state then
    return
  end
  buy.LetGo()
  buy.chosen, buy.byHand, ui.auto, ui.pressed, ui.clicked = o, true, false, GetTime(), nil
  BuyClick()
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
  local coming = My.HeldList().bought
  coming[p.key] = coming[p.key] or { id = p.entry.item, link = p.offer.link, n = 0 }
  coming[p.key].n = coming[p.key].n + p.qty
  My.TrackSoon()
  if p.corner then  -- its own books, and its first buy begins it
    local c = corner.Begin(p.corner)
    c.buys[#c.buys + 1] = { t = time(), key = p.key, each = cost, link = p.offer.link }
    wipe(corner.books)
  else
    settings.spent[p.list] = (settings.spent[p.list] or 0) + cost
    settings.got[p.gotKey] = (settings.got[p.gotKey] or 0) + p.qty
  end
  wipe(buy.unsold)
  visit.spent, visit.bought = visit.spent + cost, visit.bought + p.qty
  Log("buy", p.name, p.key, p.qty, cost / p.qty, cost, p.corner and p.corner.at or nil)
  if buy.pending == p then ClearPurchase(p) end
  local o = p.offer
  search.Gone(o)
  sell.Gone(p.key, p.auctionID)
  if o.commodity then  -- the cheapest units are gone now
    local left = p.qty
    while left > 0 and o.levels[1] do
      local l = o.levels[1]
      local take = math.min(l.qty, left)
      l.qty, left = l.qty - take, left - take
      if l.qty <= 0 then table.remove(o.levels, 1) end
    end
    o.qty = o.qty - p.qty
    if o.qty <= 0 or not o.levels[1] then
      DropOffer(o)
    elseif o == buy.chosen then  -- as many as your gold bought: on with the line below
      for i, x in ipairs(buy.offers) do
        if x == o then buy.chosen, buy.on = nil, buy.offers[i + 1] break end
      end
    end
  else
    DropOffer(o)
  end
  for i = #buy.offers, 1, -1 do  -- drop what the list no longer wants
    local x = buy.offers[i]
    if Wanted(x.entry) <= 0 or (not x.commodity and x.qty > Wanted(x.entry)) then DropOffer(x) end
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
    if p.quote > Left() or p.quote > My.Spare() then
      pcall(AH.CancelCommoditiesPurchase)
      ClearPurchase(p)
      Say("You can't pay " .. Money(p.quote) .. " for " .. p.name .. " any more (budget or gold). Cancelled.")
      return Refresh()
    end
    buy.Pay(p)
    return Refresh()
  end
  if buy.state or sell.state then return end  -- waiting for the auction house: the button is off anyway
  if buy.want then return Say("Looking up " .. buy.Name(buy.want) .. " first. A moment.", true) end
  local o, qty, total, why = NextOffer()
  if not o or qty <= 0 then
    Say(o and buy.WhyNot(o, why) or NothingToBuy())
    return Refresh()
  end
  if not buy.Fresh(o) then  -- one look first; nearly always that's been done while you got here (search.Ahead)
    buy.Check(o)
    Say("One moment: is " .. OfferName(o) .. " still there? Click again to buy it.", true)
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

-- Cornering: what's up of the shelf. By item: its name without the suffix, and what each size of the suffix sells for.
function corner.Index(c)
  local x = corner.index
  if x and x.at == c.at then return x end
  x = { at = c.at, items = {}, most = 0 }
  for key, usual in pairs(c.usual) do
    local item, suffix = strsplit(":", key)
    item, suffix = tonumber(item), tonumber(suffix)
    local e = x.items[item] or { base = c.names[key], sizes = {}, most = 0 }
    x.items[item], e.sizes[suffix], e.most, x.most = e, usual, math.max(e.most, usual), math.max(x.most, usual)
  end
  corner.index = x
  return x
end

-- Is a line of the auction house's list one of the shelf's? true, false, or nil: only its auctions can tell. The second result:
-- the game is still looking its name up.
function corner.Which(c, k)
  local e = type(k) == "table" and corner.Index(c).items[tonumber(k.itemID)]
  if not e then return false end
  local name, wait = search.Suffix(k, e.base)
  if name then return name == c.suffix end
  return nil, wait
end

-- Looks for everything of the shelf that's up under its usual price: by the suffix's name first. Should the game not find
-- anything by a suffix's name, then through all greens of that armor type and those levels, the cheapest first. After that a look at
-- each one's auctions, one by one. `again`: it looks by itself, for what came in since.
function corner.Scan(again)
  local c = corner.Shelf()
  if not (ahOpen and corner.Buying(c)) or corner.looking and GetTime() - corner.began < 300 then return end
  local token, x, found, todo, steps = NewToken(corner.token), corner.Index(c), {}, {}, 0
  corner.token, corner.looking, corner.began, corner.scanned = token, true, GetTime(), true
  local function Step()
    local r = table.remove(todo, 1)
    while r and corner.Which(c, r.itemKey) == false do r = table.remove(todo, 1) end  -- it knows that one by now
    steps = steps + 1
    if not r or steps > corner.steps then
      corner.looking, corner.lookedAt = false, GetTime()
      return corner.Take(found, again)
    end
    local e = x.items[tonumber(r.itemKey.itemID)]
    Search(r.itemKey, token, { commodity = false, first = true, again = true, enough = function(offers)
      return #offers > 0 and offers[#offers].price >= e.most
    end }, function(offers)
      for _, o in ipairs(offers or {}) do
        local usual = o.suffix and e.sizes[o.suffix]
        local name = usual and c.suffix or o.suffix and Data() and type(Data().suffixes) == "table" and Data().suffixes[o.suffix]
        if name and (tonumber(r.itemKey.itemSuffix) or 0) ~= 0 then settings.suffixIDs[r.itemKey.itemSuffix] = name end
        if usual and o.others > 0 and o.price < usual and not corner.skipped[o.auctionID] then
          o.usual, o.itemID, o.key = usual, r.itemKey.itemID, Key(r.itemKey.itemID, o.suffix)
          found[#found + 1] = o
        end
      end
      Step()
    end)
  end
  local function Lines(lines, all, tries)
    local unsure, loading = {}, false
    wipe(todo)
    for _, r in ipairs(lines or {}) do
      local ours, wait = corner.Which(c, r.itemKey)
      if ours ~= false then
        loading = loading or wait
        if (tonumber(r.minPrice) or 0) < x.items[tonumber(r.itemKey.itemID)].most then
          local list = ours and todo or unsure
          list[#list + 1] = r
        end
      end
    end
    if loading and tries < 4 then  -- the game is looking names up: a moment
      return C_Timer.After(0.4, function()
        if not token.live then return end
        local ok, err = pcall(Lines, lines, all, tries + 1)
        if not ok then
          corner.looking = false
          Say("error: " .. tostring(err))
        end
      end)
    end
    if not all and lines and #lines > 0 then
      settings.suffixSearch = true  -- the game does find things by their suffix's name
    elseif not all and not settings.suffixSearch then
      return corner.Browse("", c, x.most, token, function(r) Lines(r, true, 0) end)
    end
    for _, r in ipairs(unsure) do todo[#todo + 1] = r end
    Step()
  end
  corner.Browse(c.suffix, c, x.most, token, function(r) Lines(r, false, 0) end)
  if Refresh then Refresh() end
end

-- The look is over: what to buy, the furthest under its usual price first, and word of what came in since the last one.
function corner.Take(found, again)
  table.sort(found, function(a, b)
    local x, y = a.price / a.usual, b.price / b.usual
    if x ~= y then return x < y end
    return a.auctionID < b.auctionID
  end)
  local new, cost, all = 0, 0, 0
  for _, o in ipairs(found) do
    all = all + o.total
    if not corner.seen[o.auctionID] then new, cost, corner.seen[o.auctionID] = new + 1, cost + o.total, true end
  end
  corner.offers = found
  if ui.tab == "corner" then ui.follow = true end
  if again and new > 0 then
    Say(("Corner: %d came in, %s%s."):format(new, Money(cost), new > 1 and " for all" or ""))
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.AUCTION_WINDOW_OPEN, "Master") end
    if FlashClientIcon then pcall(FlashClientIcon) end  -- the game's button on the taskbar, when you're in another window
  elseif not again and #found > 0 then
    Say(("Corner: %d up under what they usually sell for, %s for all."):format(#found, Money(all)), true)
  end
  if Refresh then Refresh() end
end

-- The next one to buy: the first one that what's left of its purse and your gold can pay.
function corner.Next()
  local c = corner.Shelf()
  if not (ahOpen and corner.Buying(c)) then return nil end
  local most = math.min(corner.Left(c), My.Purse())
  for _, o in ipairs(corner.offers) do
    if o.total <= most then return o end
  end
  return nil
end

function corner.Buy()  -- runs from your click: at most one buy per click
  local c, o = corner.Shelf(), corner.Next()
  if buy.state or sell.state or not o then return Refresh() end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    return Say("The auction house is busy for a moment. Click Buy again.", true)
  end
  local p = { offer = o, entry = { item = o.itemID, suffix = o.suffix }, itemID = o.itemID, qty = o.qty, total = o.total, corner = c, sent = true,
              name = o.link or ItemName(o.itemID, c.names[o.key]), auctionID = o.auctionID, money = GetMoney(), key = o.key }
  buy.pending, buy.state = p, "buying"
  AH.PlaceBid(o.auctionID, o.total)
  WaitForBuy(p)
  Refresh()
end

-- Skip on its tab: not that one, this visit.
function corner.Skip()
  local o = corner.Next()
  if not o or buy.state or sell.state then return end
  corner.skipped[o.auctionID] = true
  DropOffer(o)
  ui.follow = true
  Say("Skipped " .. (o.link or ItemName(o.itemID)) .. " for this visit.", true)
  Refresh()
end

-- With the Corner tab open at the auction house, it looks again every minute (but not while you search for something yourself).
function corner.Tick()
  if ui.tab ~= "corner" or not ahOpen or not corner.lookedAt or GetTime() - corner.lookedAt < corner.every then return end
  if buy.state or sell.state or search.job or #search.queue > 0 or GetTime() - (search.foreign or -math.huge) < corner.every then return end
  corner.Scan(true)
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
  buy.skipped[o.auctionID or o.id] = o.entry
  DropOffer(o)
  buy.Went(o.entry, "skipped: click to bring it back")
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
  corner.Tick()
  ui.aheadAt = (ui.aheadAt or 0) + elapsed
  if ui.aheadAt >= 0.25 then
    ui.aheadAt = 0
    search.Ahead()
  end
  local counting = (ui.tab == "sell" or ui.tab == "corner") and (sell.readyAt or 0) - GetTime() > -0.5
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

-- Is a thing for sale? As you ticked it last; else what the sell plan prices, what Itemdex bought (that's to sell),
-- and consumables and trade goods.
function My.ForSale(key, itemID, suffix, bought)
  local saved = settings.sell[key]
  if saved ~= nil then return saved end
  if bought or Target(itemID, suffix) then return true end
  local classID = select(6, C_Item.GetItemInfoInstant(itemID))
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
  if row.corner then return true end  -- on the Corner tab, whichever bag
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

-- The price rule, the player's own (22 December 2026): 1c under the cheapest other seller, and an X when that's less
-- than it sells for on average. Nobody else sells one? It's scarce, so more than usual. Replayed on five days of real
-- hourly prices of 629 greens on the live Alliance house, knowing only what was known before each listing and counting
-- fees, real deposits, the wait and two visits a day:
--  * the average is what the middle one sold for in a week. A quarter of them start as an X that way, half of those
--    have a price above it again within a day, and 86% are sold within 62 hours. That earned 1% to 6% less than 3.1,
--    which asked its own price over somebody cheaper. Measured against the usual asking price instead, 58% would
--    be an X, for 4% to 18% less gold;
--  * with nobody else up, anything from the usual price to double it came out within 3% of each other: half more is the
--    middle. Once it came back unsold, the plain usual price did 1% better than half more again. The same half more is
--    the most to ask when the cheapest wants something silly;
--  * the cheapest of what stacks sits a hair under its average most of the time (58%), and still sells: an X only when
--    it's under FAST.stacks of it;
--  * a vendor who pays FAST.vendor of the usual price gets it: the auction house left less, after its fees, the
--    deposits lost and the wait. And never for less than a vendor pays.
-- Less than Itemdex paid is an X too, but not forever: from FAST.tries returns or FAST.days days on, the gold in it is
-- worth more than the wait.
local function FastPrice(row, offers)
  local usual, like = My.Worth(row.itemID, row.suffix), ""
  local avg = My.Avg(row.itemID, row.suffix)
  if not usual then  -- no history of its own: similar gear's
    local sim = Similar(row)
    if sim and sim.avg then
      usual, avg, like = sim.avg, math.max(1, math.floor(sim.avg * FAST.gear)), " (similar gear's)"
    end
  end
  if not usual then return nil, "no average yet, for it or anything similar" end
  avg = avg or usual
  local pace, pays = My.Pace(row.itemID, row.suffix), My.VendorPays(row.itemID)
  local slow = pace < 1 and type(Data().pace) == "table"  -- (files from before 3.1 don't say)
  if pays >= usual * (row.commodity and FAST.stack or slow and FAST.slow or FAST.vendor) then
    row.vendor = pays
    return nil, ("sell it to a vendor, who pays %s: after fees and waiting, the auction house leaves you less"):format(Money(pays))
  end
  local low, up, back = CheapestOther(row, offers), 0, My.CameBack(row.key)
  for _, o in ipairs(offers) do
    if o.others > 0 and (o.commodity or o.suffix == row.suffix) then up = up + o.others end
  end
  local how, price, reason
  local most = math.max(1, PostPrice(math.max(usual * FAST.scarce, avg)))
  if low then
    how, price, reason = "under", PostPrice(low - settings.undercut), Money(settings.undercut) .. " under the cheapest, " .. Money(low)
    if price > most then
      how, price, reason = "most", most, "half more than its usual price" .. like .. ": the cheapest wants even more, " .. Money(low)
    end
  elseif back > 0 then
    how, price, reason = "again", math.max(1, PostPrice(math.max(usual, avg))), "nobody else sells one. It came back unsold, so its usual price" .. like
  else
    how, price, reason = "alone", most, "nobody else sells one: half more than its usual price" .. like
  end
  row.note = { how = how, usual = math.floor(usual + 0.5), avg = math.floor(avg + 0.5), up = up, low = low,
               back = back, pace = pace > 0 and pace or nil }
  if low and price < avg * (row.commodity and FAST.stacks or 1) then
    return nil, "the cheapest asks " .. Money(low) .. ", and it sells for more than that on average: wait for a better day"
  end
  if low and price < avg then reason = reason .. ". A bit under its average, as usual for what stacks" end
  local floor, cost = VendorFloor(row.itemID), CostFloor(row.key)
  if price < floor then
    if low then return nil, "a vendor pays more than that, after the auction house's cut" end
    row.note.how, price, reason = "vendor", My.Postable(floor), "what a vendor pays"
  end
  if cost and price < cost and back < FAST.tries and time() - (My.Since(row.key) or time()) < FAST.days * 86400 then
    if low then return nil, "that's less than you paid: " .. Money(cost) .. " gets it back after the cut. Wait for a better day" end
    row.note.how, price, reason = "paid", My.Postable(cost), "what you paid for it, after the cut"
  end
  return price, reason
end

-- What a corner asks: double the usual price, half more once it came back unsold, and then its usual price. Somebody else asks less
-- than that for the same one? 1c under. But never under its usual price: then it waits until that one is gone.
function corner.Price(row, offers)
  local c, low = row.corner, CheapestOther(row, offers)
  local b, usual = corner.Books(c), c.usual[row.key]
  local try = math.min(#c.asks, 1 + math.floor((b.over[row.key] or 0) / math.max(1, b.left[row.key] or 1)))
  local times = c.asks[try]
  local price = PostPrice(usual * times)
  local reason = (times == 2 and "double its usual price, " or times == 1.5 and "half more than its usual price, " or times == 1
    and "its usual price, " or times .. " times its usual price, ") .. Money(usual)
  row.note = { how = "corner", usual = usual, low = low, back = b.over[row.key] or 0, try = try }
  if low and low <= usual then
    local so = corner.Buying(c) and corner.Left(c) >= low and "buy that one first" or "it waits until that one is gone"
    row.brief = ("somebody asks %s: %s"):format(Money(low), so)
    return nil, ("somebody asks %s for one, and it usually sells for %s: %s"):format(Money(low), Money(usual), so)
  elseif low and PostPrice(low - settings.undercut) < price then
    price, reason = math.max(PostPrice(usual), PostPrice(low - settings.undercut)), Money(settings.undercut) .. " under the cheapest, " .. Money(low)
  end
  local floor = My.Postable(VendorFloor(row.itemID))
  if price < floor then price, reason = floor, "what a vendor pays" end
  return price, reason
end

-- The next of the corner's things to put up.
function corner.Row()
  for _, row in ipairs(corner.rows) do
    if row.state == "ready" and row.price then return row end
  end
  return nil
end

-- Is there something to do on its tab: one to put up or to buy, or its first look of this visit still going?
function corner.Busy()
  for _, row in ipairs(corner.rows) do
    if row.state == "searching" then return true end
  end
  return corner.Row() ~= nil or corner.Next() ~= nil or corner.looking and not corner.lookedAt or false
end

local function Decide(row, offers)
  if row.corner then return corner.Price(row, offers) end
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

-- 1: Itemdex posts it (check mark), 2: it waits (X), 3: for a vendor, 4: still checking, 5: posted, skipped or gone.
local function Verdict(row)
  if row.state == "searching" then return 4 end
  if row.state ~= "ready" then return 5 end
  return row.price and 1 or row.vendor and 3 or 2
end

-- Nobody else sells one now (its Lowest now says "none"). Not known yet while its price is being checked.
function My.Alone(row)
  return row.state == "ready" and row.offers ~= nil and not row.similarLow and not CheapestOther(row, row.offers)
end

-- Where a line goes in the order `by`: its group, then its place in it, the lowest on top.
local function Place(row, by)
  local v = Verdict(row)
  if by == "ready" or by == "waits" then
    return (by == "waits" and v == 2 and 0 or v) * 2 + (row.checked and 0 or 1), 0
  elseif by == "bag" then
    return 0, 0
  elseif v == 5 then  -- done: at the end
    return 9, 0
  elseif by == "old" then
    return 0, My.Since(row.key) or math.huge
  elseif by == "level" then
    if row.level == nil then row.level = My.ItemLevel(row.link, row.itemID) end
    return 0, -(row.level or 0)
  elseif by == "name" then
    return 0, (type(row.link) == "string" and row.link:match("%[(.-)%]") or ItemName(row.itemID)):lower()
  elseif by == "average" then
    return 0, -(My.Avg(row.itemID, row.suffix) or 0)
  elseif v == 4 then  -- no price yet
    return 8, 0
  end
  local asks = -(row.price or row.alt or 0)
  if by == "alone" then return My.Alone(row) and v or 4, asks end  -- nobody else's: what goes up now, what waits, for a vendor
  return v == 3 and 1 or 0, asks
end

-- The Sell list's order (the Sort button, a click on a column's name, /itemdex sort). It's sorted when a scan starts and
-- once every price is in, so lines don't move under your mouse while you work down the list.
function SortSell()
  local order, group, place = {}, {}, {}
  for i, row in ipairs(sell.rows) do
    order[row] = i
    group[row], place[row] = Place(row, settings.sort)
  end
  table.sort(sell.rows, function(a, b)
    if group[a] ~= group[b] then return group[a] < group[b] end
    if place[a] ~= place[b] then return place[a] < place[b] end
    if a.bag ~= b.bag then return a.bag < b.bag end
    if a.slot ~= b.slot then return a.slot < b.slot end
    return order[a] < order[b]
  end)
  sell.last, sell.waits, sell.loose = nil, nil, nil  -- from the top again
  ui.follow = true
end

-- Tidy bags (a button): what's ticked trades places inside your bags, so that what's ready to go up sits together, then
-- the X's, then what's for a vendor. Everything else stays where it is, and so does a reagent bag. It only moves
-- things around: nothing is sold. A few at a time, as the game locks a thing while it moves.
local TidyStep
local function TidyDone(text)
  sell.tidy = nil
  local taken, slots = {}, BagSlots()
  for _, row in ipairs(sell.rows) do  -- where each piece of gear is now
    if not row.commodity and row.state ~= "posted" and row.state ~= "gone" then
      for i, s in ipairs(slots) do
        if not taken[i] and Same(row, s) then
          taken[i], row.bag, row.slot, row.inBag = true, s.bag, s.slot, { [s.bag] = s.count }
          break
        end
      end
    end
  end
  Revalidate()
  SortSell()  -- the list in the same order as the bags now
  Say(text, true)
  if Refresh then Refresh() end
end

TidyStep = function()
  local run = sell.tidy
  if not run then return end
  if not ahOpen then sell.tidy = nil return end
  if CursorHasItem and CursorHasItem() then return TidyDone("Stopped tidying: you're holding something.") end
  local places, count = {}, { 0, 0, 0 }
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local ok, _, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
    for slot = 1, ok and (family or 0) == 0 and C_Container.GetContainerNumSlots(bag) or 0 do  -- bags that hold anything
      local c = C_Container.GetContainerItemInfo(bag, slot)
      local group = c and c.itemID and not c.isBound and run.groups[Key(c.itemID, SuffixOf(c.hyperlink))]
      if group then
        places[#places + 1] = { bag = bag, slot = slot, group = group, locked = c.isLocked }
        count[group] = count[group] + 1
      end
    end
  end
  for i, p in ipairs(places) do p.want = i <= count[1] and 1 or i <= count[1] + count[2] and 2 or 3 end
  local wrong, moves = false, 0
  for i, a in ipairs(places) do
    if a.group ~= a.want and not a.moved then
      wrong = true
      local other
      for j = i + 1, #places do
        local b = places[j]
        if b.group == a.want and b.want ~= b.group and not b.moved and not b.locked then
          other = other or b
          if b.want == a.group then other = b break end  -- both in their place at once
        end
      end
      if other and not a.locked and moves < 6 then
        a.moved, other.moved, moves = true, true, moves + 1
        C_Container.PickupContainerItem(a.bag, a.slot)
        C_Container.PickupContainerItem(other.bag, other.slot)
        if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
      end
    end
  end
  run.steps, run.moves = run.steps + 1, run.moves + moves
  if not wrong then
    local parts = {}
    for g, text in ipairs({ "%d ready to sell", "%d with an X", "%d for a vendor" }) do
      if count[g] > 0 then parts[#parts + 1] = text:format(count[g]) end
    end
    if #parts == 0 then return TidyDone("Nothing ticked is in your bags.") end
    return TidyDone((run.moves > 0 and "Bags tidied: " or "Your bags are tidy already: ") .. table.concat(parts, ", then ") .. ".")
  elseif run.steps > 80 then
    return TidyDone("Some things wouldn't move. Click Tidy bags again.")
  end
  C_Timer.After(0.25, function()
    local ok, err = pcall(TidyStep)
    if not ok then TidyDone("error: " .. tostring(err)) end
  end)
end

function My.Tidy()
  if sell.state or buy.state or sell.tidy then return end
  if not sell.scanned then return Say("Click Scan bags first.") end
  if CursorHasItem and CursorHasItem() then return Say("Put down what you're holding first.") end
  local groups = {}
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "searching" then return Say("Still checking prices. Try again in a moment.", true) end
    if row.checked and (row.state == "ready" or row.state == "skipped") then
      groups[row.key] = row.price and 1 or row.vendor and 3 or 2
    end
  end
  if settings.sort == "bag" or settings.sort == "old" then settings.sort = "ready" end  -- the list, too (TidyDone)
  sell.tidy = { groups = groups, steps = 0, moves = 0 }
  Say("Tidying your bags...", true)
  TidyStep()
  Refresh()
end

-- A line's price, with your own touch on it (the +10% and -10% buttons).
local function Reprice(row, offers)
  row.alt, row.altWhy, row.guessed, row.note, row.vendor = nil, nil, nil, nil, nil
  row.price, row.reason, row.planned, row.similarLow = Decide(row, offers)
  local mine = not row.corner and tonumber(settings.mine[row.key])
  if row.price and mine then
    row.price = math.max(PostPrice(row.price * mine), My.Postable(VendorFloor(row.itemID)))
    row.reason = ("your call, %d%% %s: "):format(math.floor(math.abs(mine - 1) * 100 + 0.5), mine > 1 and "more" or "less") .. row.reason
    if row.note then row.note.mine = mine end
  end
  if not row.price and not row.corner then row.alt, row.altWhy, row.guessed = Override(row, offers) end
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

-- The answer for a line, from what was up at that time (`at`).
local function Decided(row, offers, at)
  local again = row.again and row.state == "ready"  -- a second look at an old price: what it had stood until now
  row.again, row.old = nil, nil
  if row.state ~= "searching" and not again then return end
  local was, price = again and Chosen() or nil, row.price or row.alt
  if again and not offers and not row.price then row.decidedAt = at return end  -- no answer: an X stays what it was
  row.state, row.decidedAt, row.offers = "ready", at or GetTime(), offers
  row.alt, row.altWhy, row.guessed, row.similarLow, row.note, row.vendor = nil, nil, nil, nil, nil, nil
  if not offers then
    row.price, row.reason, row.planned = nil, "no answer from the auction house (click Scan bags to try again)", nil
  else
    Reprice(row, offers)
    settings.vendor[row.key] = row.vendor and row.checked and true or nil
  end
  if again then  -- it stays where it is in the list. Is another one next now, or this one at another price? The button rests a moment
    local now = Chosen()
    if (ui.tab == "sell" or ui.tab == "corner") and (now ~= was or now == row and (row.price or row.alt) ~= price) then ui.Rest("Look: it changed") end
    return
  end
  if not sell.sorted then  -- the scan's last answer: sort the list once, now every line has its mark
    for _, r in ipairs(sell.rows) do
      if r.state == "searching" then return end
    end
    sell.sorted = true
    if not sell.byHand then  -- (you've clicked a line already: the list stays as it is until you sort it)
      SortSell()
      if ui.turned then ui.follow = false end  -- you're looking at another page: it stays
    end
  end
end

-- Something else looked a thing up that's in your bags, too (the Buy list, a corner): that's what its price goes by from now on.
function sell.Heard(id, m)
  for _, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
      if row.id == id and row.state == "ready" and not row.again and (m.full or CheapestOther(row, m.offers)) then
        row.again = true
        Decided(row, m.offers, m.at)
      end
    end
  end
end

-- When the pages of a search so far (the cheapest first) are enough to price these rows by: once they show another
-- seller of each one's very suffix.
local function EnoughFor(rows)
  return function(offers)
    for _, row in ipairs(rows) do
      if not CheapestOther(row, offers) then return false end
    end
    return true
  end
end

-- One search per auction house key, or what's remembered of it; every row of that key gets the answer. `again`: a new search whatever
-- it remembers. `first`: before what's waiting to be looked up.
local function SearchRows(rows, token, again, first)
  local groups, order = {}, {}
  for _, row in ipairs(rows) do
    local ok, itemKey = pcall(AH.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(row.bag, row.slot))
    if ok and type(itemKey) == "table" then
      local id = search.ID(itemKey)
      if not groups[id] then
        groups[id] = { key = itemKey }
        order[#order + 1] = groups[id]
      end
      row.id = id
      table.insert(groups[id], row)
    else
      row.state, row.reason, row.price, row.alt, row.again, row.decidedAt = "ready", "the auction house doesn't take it", nil, nil, nil, nil
    end
  end
  for _, group in ipairs(order) do
    Search(group.key, token, { commodity = group[1].commodity, enough = EnoughFor(group), again = again, first = first }, function(offers, at)
      for _, r in ipairs(group) do Decided(r, offers, at) end
    end)
  end
end

-- What's in your bags, and its prices. `again`: also what it remembers is looked up anew.
function ScanBags(again)
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  if sell.state then return Say("Wait for the post in progress to finish.") end
  sell.token = NewToken(sell.token)
  sell.scanned, sell.sorted, sell.chosen, sell.tidy, sell.byHand, ui.turned = true, false, nil, nil, nil, nil
  wipe(sell.rows)
  wipe(corner.rows)
  My.Track()  -- since when you've had them
  corner.Check()
  local byKey, c, theirs = {}, corner.Now(), {}
  for key, n in pairs(c and corner.Books(c).left or {}) do theirs[key] = n end  -- the corner's things: on its own tab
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
                    inBag = { [s.bag] = s.count }, level = My.ItemLevel(s.link, s.itemID) }
      if status ~= COMMODITY and status ~= ((Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Item) or 1) then
        row.state, row.reason = "ready", "item details still loading (click Scan bags again)"
      end
      row.checked = My.ForSale(key, s.itemID, suffix, My.Paid(key) ~= nil)
      if (theirs[key] or 0) > 0 and not row.commodity then
        theirs[key], row.corner, row.checked = theirs[key] - 1, c, true
        corner.rows[#corner.rows + 1] = row
      else
        sell.rows[#sell.rows + 1] = row
      end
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
  local searching, some = {}, { {}, {} }
  for i, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
      if row.state == "searching" then
        searching[#searching + 1] = row
        table.insert(some[i], row)
      end
    end
  end
  SearchRows(some[1], sell.token, again)
  SearchRows(some[2], sell.token, true)  -- a corner goes by what's up this minute
  if not sell.sorted then
    sell.sorted = true
    for _, row in ipairs(sell.rows) do
      if row.state == "searching" then sell.sorted = false end
    end
    SortSell()  -- what it remembers has its marks by now
  end
  local asked, from = 0, nil  -- how many it has to look up, and since when it knows the others
  for _, row in ipairs(searching) do
    if row.state == "searching" then asked = asked + 1 elseif row.decidedAt then from = math.min(from or row.decidedAt, row.decidedAt) end
  end
  ui.page, ui.follow = 1, true
  if ui.tab == "buy" then
    -- (you're looking at what to buy: no word about your bags there)
  elseif #sell.rows + #corner.rows == 0 then
    Say("Nothing in your bags can go on the auction house.", true)
  elseif not from then
    Say(("Checking prices for %d things in your bags..."):format(#searching), true)
  elseif asked == 0 then
    Say(("Prices from your last look, %s%s."):format(My.Ago(from), search.Old(from) and ": Itemdex checks them again while you go on" or ""), true)
  else
    Say(("Looking up %d new thing%s. The rest keeps its prices from your last look, %s."):format(asked, asked == 1 and "" or "s", My.Ago(from)), true)
  end
  Refresh()
end

-- Bags changed: update amounts, and mark what's gone (moved items are found again when posting).
function Revalidate()
  if sell.state or sell.tidy or #sell.rows + #corner.rows == 0 then return end
  local slots = BagSlots()
  for _, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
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
end

-- How much of your own doing it takes to sell a line: none when it's ticked, a click when nobody ever said (gear you
-- found: Itemdex leaves that alone), more when you unticked it yourself.
function My.Loose(row)
  return row.checked and 0 or settings.sell[row.key] == nil and 1 or 2
end

-- The next line to post, of those the list shows (all bags, or the one picked): the first one from the line you last
-- posted or skipped on down, so you can start anywhere and press on. With none left below, from the top. By itself only
-- what's ticked and Itemdex posts (check marks). But you decide by where you start: after a line that wasn't ticked, those
-- below it come up too, ticked or not (one you unticked yourself only after another one like that), and after an X the X's
-- below it. The second result says it's one of those: Post anyway.
local function NextRow()
  local rows, from, searching = sell.rows, 1, false
  for i, row in ipairs(rows) do
    if row == sell.last then from = i end
  end
  for k = 0, #rows - 1 do
    local i = (from + k - 1) % #rows + 1
    local row, below = rows[i], i > from
    if (row.checked or below and My.Loose(row) <= (sell.loose or 0)) and Postable(row) then
      if row.price then return row, false end
      if sell.waits and below and row.alt and not row.vendor then return row, true end
    elseif row.checked and row.state == "searching" and InView(row) then
      searching = true
    end
  end
  if searching or not settings.patient then return nil end  -- patient: held-back lines last, once every price is in
  for _, row in ipairs(rows) do
    if row.checked and Postable(row) then return row, true end
  end
  return nil
end

-- The line Post acts on: the one you clicked, ticked or not, while it can still go up; else the
-- next one (NextRow). The second result says Itemdex holds it back: Post anyway. On the Corner tab: the corner's next.
function sell.Chosen()
  local row = sell.chosen
  if row and Postable(row) then return row, not row.price end
  sell.chosen = nil
  return NextRow()
end

function Chosen()
  if ui.tab == "corner" then return corner.Row(), false end
  return sell.Chosen()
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
  sell.byHand = true  -- you're picking lines: they stay where they are until you sort them (Decided)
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
  ui.follow = "on"  -- the page goes on with you: never back to the top by itself (Refresh)
end

-- The auction house turns posts down when they come too fast ("You're doing that too fast", "The
-- Auction House is busy"). So Post waits sell.gap seconds after each post (POST_GAP), and after a
-- refusal twice as long (up to POST_BACKOFF) for the rest of the visit. It only waits: the next
-- post is still your click.
function PostWait()
  return math.max(0, (sell.readyAt or 0) - GetTime())
end

-- Is a line's price too old to post at? Or did you just buy the one it was set by (sell.Gone)?
function sell.Stale(row)
  return row.old or row.decidedAt and GetTime() - row.decidedAt > STALE
end

-- You bought one of these, so what the others ask isn't what it was: priced from what's left, and looked up again before it goes up.
function sell.Gone(key, auctionID)
  for _, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
      if row.key == key and row.state == "ready" and row.offers then
        for i = #row.offers, 1, -1 do
          if auctionID and row.offers[i].auctionID == auctionID then table.remove(row.offers, i) end
        end
        Reprice(row, row.offers)
        row.old = true
      end
    end
  end
end

-- The auction house takes one request at a time, and turns down a post while a search is out. So while
-- you're pressing the button, searches run in the waits between posts and leave it free when your next
-- press is due. Stop pressing for a few seconds and they all go on.
-- The same when your mouse gets to a button that sells or buys (ui.Aim): it takes you a moment to click, and by then it's free.
function My.PressDue()
  local now = GetTime()
  local aims = now - (ui.aimed or -math.huge) < 2
  if not aims and now - (ui.pressed or -math.huge) > 6 then return false end
  local over = ui.tab == "buy" and ui.over and ui.over.offer
  if over and (aims or not buy.Fresh(over)) then return not buy.state and buy.Fresh(over) end
  local row = ui.tab ~= "buy" and Chosen()
  if ui.tab == "sell" or row then
    return not sell.state and PostWait() < 0.7 and row ~= nil and not sell.Stale(row)
  elseif ui.tab == "corner" then
    return not buy.state and corner.Next() ~= nil
  end
  local o, qty = NextOffer()
  return not buy.state and o ~= nil and qty > 0 and buy.Fresh(o)
end

-- The button does something else from here on: it rests a moment, so a quick press can't do what you haven't read. `text`: what it
-- says meanwhile, when it's not that it goes on to selling or buying.
function ui.Rest(text)
  ui.rest, ui.resting = GetTime() + FAST.pause, text
  C_Timer.After(FAST.pause + 0.05, function() Refresh() end)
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
  if not row.corner then sell.last, sell.waits, sell.loose = row, p.anyway or nil, My.Loose(row) end
  visit.posted = visit.posted + p.qty
  if My.auctions then My.auctions = My.auctions + 1 end
  Log("post", p.name, row.key, p.qty, p.price, p.price * p.qty, row.corner and row.corner.at or nil)
  RecordPost(p)
  ClearPost()
  My.TrackSoon()
  Pause()  -- the next post waits a moment: the auction house refuses posts that come too fast
  if row.corner and not corner.Row() then ui.Rest() end  -- from here on the same button buys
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
  for length = row.corner and 3 or settings.duration, 2, -1 do  -- (a corner's price needs a day's buyers)
    local deposit = Deposit(row, qty, length)
    if not deposit or deposit <= GetMoney() then return length, deposit end
  end
  return 1, Deposit(row, qty, 1)
end

function My.DepositText(length, deposit)
  if not deposit or deposit <= 0 then return "" end
  return " · deposit " .. Money(deposit) .. (length < settings.duration and " · your gold doesn't cover a longer one" or "")
end

-- One more look at a line's price before it goes up. It keeps the one it has, and its place in the list, until the answer is in.
function sell.Recheck(row)
  if row.again then return end
  if not Locate(row) then  -- not where it was: the click will tell (PostClick)
    row.decidedAt, row.old = GetTime(), nil
    return
  end
  row.again = true
  SearchRows({ row }, sell.token, true, true)
end

-- Of the next few lines to go up, the first one whose price got old.
function sell.Due()
  local row = Chosen()
  if not row then return nil end
  local rows, from, seen = row.corner and corner.rows or sell.rows, 1, 0
  for i, r in ipairs(rows) do
    if r == row then from = i end
  end
  for k = 0, #rows - 1 do
    local r = rows[(from + k - 1) % #rows + 1]
    if r == row or r.checked and r.price and Postable(r) then
      if sell.Stale(r) and not r.again then return r end
      seen = seen + 1
      if seen >= 3 then return nil end
    end
  end
  return nil
end

-- Of what waits (an X on a ticked line), what was looked up the longest ago, when that's a while: others may have sold theirs since.
function sell.Old()
  local found
  for _, row in ipairs(sell.rows) do
    if row.checked and not row.price and Postable(row) and not row.again and row.decidedAt and search.Old(row.decidedAt)
      and (not found or row.decidedAt < found.decidedAt) then found = row end
  end
  return found
end

-- With nothing else going on, a quiet look, one at a time, at what's known since a while only (from your last visit, say). First what
-- you're about to sell or buy, so there's nothing to wait for when you get there. Then, one every few seconds and not while you're
-- pressing buttons, the rest: what waits, and your list. By name only when you're not searching for something yourself.
function search.Ahead()
  if not (ahOpen and settings.autoscan and Data()) or search.job or #search.queue > 0 or buy.state or sell.state or sell.tidy then return end
  local now, o, hurry = GetTime(), buy.Due()
  if o and hurry then return buy.Check(o) end
  local row = sell.Due()
  if row then return sell.Recheck(row) end
  -- from here on it isn't urgent, so a click of yours goes first: not in your first moments here, and with a breath in between
  if now < (search.calm or 0) or now - (search.idle or 0) < 1 or My.PressDue() then return end
  if o then return buy.Check(o) end
  if now - (ui.pressed or -math.huge) < 6 then return end
  search.calm = now + 3
  row = sell.Old()
  if row then return sell.Recheck(row) end
  local entry = now - (search.foreign or -math.huge) > 180 and buy.Old()
  if entry then buy.Again(entry) end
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
  if buy.state or sell.state or sell.tidy then return end  -- waiting for the auction house: the button is off anyway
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
  if sell.Stale(row) then  -- one look first; nearly always that's been done while you got here (search.Ahead)
    sell.Recheck(row)
    Say("One moment: the price for " .. RowName(row) .. " is from " .. My.Ago(row.decidedAt) .. ", so it's looked up again. Then click Sell.", true)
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
  if not row.corner then sell.last, sell.waits, sell.loose = row, not row.price or nil, My.Loose(row) end
  ui.follow = "on"
  Say("Skipped " .. RowName(row) .. (row.corner and " for this visit." or ". Click its line to bring it back."), true)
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

-- A line's second row starts with a weapon's or armor's item level, as in the game's own tooltips; `rest` comes after it.
function ui.Level(level, rest)
  if not level then return rest end
  return ("|cffffd100Item level %d|r"):format(level) .. (rest and (GREY .. " · |r" .. rest) or "")
end

-- Where a line's three columns end, seen from its right side, and how wide they are. On the Buy tab they leave room for its button.
ui.columns = { sell = { { -204, 96 }, { -104, 96 }, { -4, 96 }, side = -4 }, buy = { { -212, 92 }, { -132, 76 }, { -52, 76 }, side = -52 } }
function ui.Fit(row, how)
  if row.fit == how then return end
  row.fit = how
  local x = ui.columns[how]
  for c = 1, 3 do
    row.cols[c]:SetSize(x[c][2], 12)
    row.cols[c]:SetPoint("BOTTOMRIGHT", x[c][1], 2)
  end
  row.side:SetPoint("TOPRIGHT", x.side, -2)
end

-- The Buy list, all of it: what's up at your prices, in the order Buy takes it, then what's still to be looked up, then what there's
-- nothing cheap enough of, and why. Each with what it costs, what it should sell for, and about what that leaves you.
local function BuyLines(d)
  local out, seen, nextOffer = {}, {}, NextOffer()
  local none = GREY .. "–|r"
  local function Worth(e, n)
    local sells, gain = tonumber(e.sells), tonumber(e.gain)
    return sells and Money(My.Round(sells * n)) or none,
      sells and gain and (GREEN .. "+" .. Money(My.Round(gain * n / math.max(1, tonumber(e.units) or 1))) .. "|r") or none
  end
  for _, o in ipairs(buy.offers) do
    local e, qty, total, why = o.entry, Fit(o)
    local n, cost = qty > 0 and qty or o.qty, qty > 0 and total or o.total
    local sells, makes = Worth(e, n)
    if o.level == nil then o.level = My.ItemLevel(o.link, e.item) end
    out[#out + 1] = { icon = Icon(e.item), name = Count(n) .. OfferName(o), level = o.level, room = 306,
                      detail = ui.Level(o.level, n > 1 and (GREY .. "at|r " .. Money(cost / n)) or nil), cols = { Money(cost), sells, makes },
                      side = why and (GREY .. why .. "|r") or not buy.Fresh(o) and (GREY .. My.Ago(o.at) .. "|r") or nil,
                      link = o.link, itemID = e.item, isNext = o == nextOffer, dim = qty == 0, offer = o }
    seen[e] = true
  end
  for _, n in ipairs(buy.notes) do seen[n.entry] = true end
  for _, e in ipairs(d and Picked(d).shopping or {}) do
    if not seen[e] and (buy.todo[e] or not buy.scanned) and buy.Kind(e) == "want" then
      local n, looking = Wanted(e), buy.todo[e]
      local sells, makes = Worth(e, n)
      out[#out + 1] = { icon = Icon(e.item), name = Count(n) .. buy.Name(e), mark = looking and MARK_WAIT or nil, room = 306,
                        detail = looking and (GREY .. "looking it up|r") or nil, cols = { GREY .. "max " .. Money(My.Round(e.max * n)) .. "|r", sells, makes },
                        itemID = e.item, isNext = e == buy.want, dim = looking, entry = e }
    end
  end
  for _, n in ipairs(buy.notes) do
    out[#out + 1] = { icon = Icon(n.entry.item), name = buy.Name(n.entry), detail = GREY .. n.text .. "|r", itemID = n.entry.item, dim = true,
                      entry = n.entry }
  end
  return out
end

-- Over that list, at its left: how many there are to buy, or how far it is.
function ui.BuyCount(d, lines)
  local n, list = 0, #Lists(d) < 2 and type(d.basket) == "string" and (GREY .. " · list: " .. d.basket .. "|r") or ""
  for _, o in ipairs(buy.offers) do
    if Fit(o) > 0 then n = n + 1 end
  end
  if buy.done < buy.total then return ("Looking up %d of %d..."):format(buy.done + 1, buy.total) .. list end
  return (buy.scanned and "%d to buy" or "%d on your list"):format(buy.scanned and n or #lines) .. list
end

-- A Sell line's average: its own ("~" in front: an estimate, from its usual price or from similar gear's), else the
-- rough guess (marked ?) that only a Post anyway price leans on, else nil.
local function LineAverage(row)
  local avg, about = My.Avg(row.itemID, row.suffix)
  if settings.patient then avg, about = Average(row.itemID, row.suffix), false end
  if avg then return (about and "~" or "") .. Money(avg) end
  local sim = Similar(row)
  if sim and sim.avg then return "~" .. Money(settings.patient and sim.avg or sim.avg * FAST.gear) end
  local guess = Guess(row)
  if guess then return GREY .. "?" .. Money(guess) .. "|r" end
  return nil
end

-- Each line: its name, and at its end how long you've had it; under that its mark, its item level, then three prices:
-- what it goes up at today (grey: only if you post it anyway), the cheapest someone else asks now, and its average.
-- Why lives in the line's tooltip.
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
    if row.level == nil then row.level = My.ItemLevel(row.link, row.itemID) end
    local since = row.state ~= "posted" and row.state ~= "gone" and My.Since(row.key) or nil
    out[#out + 1] = { icon = row.icon, name = Count(units) .. RowName(row), detail = ui.Level(row.level, detail), mark = mark,
                      side = since and My.HadFor(since) or nil, level = row.level, room = cols and 274 or nil,
                      cols = cols, link = row.link, itemID = row.itemID, isNext = row == nextRow, row = row,
                      dim = not row.checked or doneHere or (row.state ~= "ready" and row.state ~= "searching"),
                      check = row.state ~= "posted" and row.state ~= "gone" and not doneHere }
   end
  end
  return out
end

-- The Corner tab's lines, all it has to do with: what goes up next, what to buy, what waits, what's in your mailbox, what's up, and what
-- sold. At the end of each: which of those it is.
function corner.Lines()
  local c, out = corner.Shelf(), {}
  if not c then return out end
  local row, b, spare = corner.Row(), corner.Books(c), {}
  local offer = not row and corner.Next() or nil
  local function Add(id, link, key, side, detail, more)
    local line = more or {}
    line.level = My.ItemLevel(link, id)
    line.icon, line.name, line.link, line.itemID, line.side = Icon(id), link or ItemName(id, c.names[key]), link, id, side
    line.detail, line.piece = ui.Level(line.level, detail), { key = key, row = line.is, offer = line.offers, a = line.a }
    out[#out + 1] = line
  end
  local gold = "|cffffd100%s|r"
  for _, r in ipairs(corner.rows) do
    if r.state == "ready" and r.price then
      Add(r.itemID, r.link, r.key, gold:format("to sell"), "put it up for " .. Money(r.price), { mark = MARK_YES, isNext = r == row, is = r })
    elseif r.state == "searching" then
      Add(r.itemID, r.link, r.key, gold:format("to sell"), GREY .. "checking the auction house...|r", { mark = MARK_WAIT, is = r })
    end
  end
  for _, o in ipairs(corner.offers) do
    Add(o.itemID, o.link, o.key, gold:format("to buy"), ("%s %s· usually sells for|r %s"):format(Money(o.total), GREY, Money(o.usual)),
      { isNext = o == offer, offers = o })
  end
  for _, r in ipairs(corner.rows) do
    if r.state == "ready" and not r.price or r.state == "skipped" then
      Add(r.itemID, r.link, r.key, GREY .. "waits|r", GREY .. (r.state == "skipped" and "skipped for this visit" or tostring(r.brief or r.reason or "?")) .. "|r",
        { mark = MARK_NO, dim = true, is = r })
    end
  end
  for key, n in pairs(b.left) do
    local e = My.HeldList().items[key]
    n = math.min(n, type(e) == "table" and tonumber(e.mail) or 0)
    if n > 0 then spare[#spare + 1] = { key = key, n = n, e = e } end
  end
  table.sort(spare, function(x, y) return x.key < y.key end)
  for _, m in ipairs(spare) do
    for _ = 1, m.n do Add(m.e.id, m.e.link, m.key, "|cffffa040mailbox|r", "take it out of your mailbox, then put it up here") end
  end
  local auctions = corner.Auctions(c)
  table.sort(auctions, function(x, y)
    if x.ends ~= y.ends then return x.ends < y.ends end
    return (tonumber(x.a.each) or 0) < (tonumber(y.a.each) or 0)
  end)
  for _, how in ipairs({ "over", "up", "sold" }) do
    for _, x in ipairs(auctions) do
      if x.how == how then
        local a, left = x.a, math.max(0, x.ends - time())
        Add(a.id, a.link, a.key, how == "sold" and (GREEN .. "sold|r") or how == "up" and "up" or "|cffffa040mailbox|r",
          how == "sold" and ("sold for %s %s· to you|r %s"):format(Money(a.each), GREY, Money(a.got))
            or how == "up" and ("up for %s %s· %s left|r"):format(Money(a.each), GREY, left >= 5400 and (math.floor(left / 3600 + 0.5) .. " h")
              or (math.ceil(left / 60) .. " min")) or "its auction is over: look in your mailbox", { dim = how == "sold", a = a })
      end
    end
  end
  return out
end

-- Over the list: which shelf, until when it buys, and how it stands.
function corner.Summary()
  local c = corner.Shelf()
  if not c then return "" end
  if not c.t then
    return "|cffffffff" .. c.name .. "|r\n" .. GREY .. ("Not started: your first buy here starts it. It never has more than %s in it."):format(Money(c.purse)) .. "|r"
  end
  local b, now = corner.Books(c), corner.In()
  local sold = b.sold > 0 and (" · %d sold for|r %s%s"):format(b.sold, Money(b.back), GREY) or " · none sold yet"
  return ("|cffffffff%s|r · %s"):format(c.name, corner.Buying(c) and "buys until " .. date("%a %H:%M", c.t + c.hours * 3600) or "buys no more, sells what's left")
    .. "\n" .. GREY .. ("%d bought for|r %s%s%s ·|r %s "):format(b.n, Money(b.spent), GREY, sold, Money(now)) .. GREY
    .. (now <= c.purse and ("of its|r %s %sin it now|r"):format(Money(c.purse), GREY) or "in it now, with lost deposits|r")
end

-- Under the item's own tooltip on the Corner tab.
function corner.Tooltip(piece)
  local c = corner.Shelf()
  if not c then return end
  local b, usual, o, row = corner.Books(c), c.usual[piece.key], piece.offer, piece.row
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Your corner: " .. c.name, 0.4, 0.8, 1)
  if usual then GameTooltip:AddLine("Usually sells for: |cffffffff" .. Money(usual) .. "|r", 1, 0.82, 0, true) end
  if o then
    GameTooltip:AddLine("Costs now: |cffffffff" .. Money(o.total) .. "|r", 1, 0.82, 0, true)
    GameTooltip:AddLine("Goes up for: |cffffffff" .. Money(o.usual * c.asks[1]) .. ", and for less when it comes back unsold|r", 1, 0.82, 0, true)
  elseif row then
    GameTooltip:AddLine(row.price and ("Goes up for: |cffffffff%s, %s|r"):format(Money(row.price), row.reason)
      or ("It waits: |cffffffff%s|r"):format(tostring(row.reason or "still checking the auction house")), 1, 0.82, 0, true)
  end
  if not o and b.paid[piece.key] then GameTooltip:AddLine("You paid: |cffffffff" .. Money(b.paid[piece.key]) .. "|r", 1, 0.82, 0, true) end
  if (b.over[piece.key] or 0) > 0 then
    GameTooltip:AddLine(("Came back unsold: |cffffffff%d time%s|r"):format(b.over[piece.key], b.over[piece.key] == 1 and "" or "s"), 1, 0.82, 0, true)
  end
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
  Say(on and ("Ticked all %d. Click the line to start with, then press on: one goes up per press, on down the list."):format(n)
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

-- How long you've had something, how often it came back, and what Itemdex paid for it.
function ui.HeldText(key)
  local since, e = My.Since(key)
  if not since then return nil end
  return My.HadFor(since) .. ((e.back or 0) > 0 and (", came back unsold %d time%s"):format(e.back, e.back == 1 and "" or "s") or "")
    .. (e.paid and (", you paid " .. Money(e.paid)) or "")
end

local function TipLine(label, text)
  GameTooltip:AddLine(label .. "|cffffffff" .. text .. "|r", 1, 0.82, 0, true)
end

-- Under the item's own tooltip on the Sell tab: what Itemdex compared the line with.
local function CompareTooltip(row)
  local d, Line = Data(), TipLine
  if not d or row.state ~= "ready" then return end
  GameTooltip:AddLine(" ")
  -- first of all, what it does with it, and why
  local yes = row.price ~= nil
  GameTooltip:AddLine((yes and "|T" .. MARK_YES .. ":0|t Itemdex sells it" or row.vendor and "|T" .. MARK_NO .. ":0|t For a vendor"
    or "|T" .. MARK_NO .. ":0|t It waits"), 0.4, 0.8, 1)
  if yes then
    Line("So: ", "post at " .. Money(row.price) .. (row.reason and (", " .. row.reason) or ""))
  else
    Line("So: ", "won't post, " .. tostring(row.reason or "?"))
    Line("Post it anyway (click the line, then Post) at: ",
      row.alt and (Money(row.alt) .. ", " .. row.altWhy) or "no price to suggest")
  end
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
  local avg, about = My.Avg(row.itemID, row.suffix)
  if settings.patient then avg, about = Average(row.itemID, row.suffix), false end
  Line("Its average: ", avg and (about and ("about " .. Money(avg) .. " (too few sold last week to know)") or Money(avg)) or "none yet")
  if avg and not settings.patient then Line("Usually listed at: ", Money(My.Worth(row.itemID, row.suffix))) end
  local had = ui.HeldText(row.key)
  if had then Line("You've had it: ", had) end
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
        sim.avg and ("usually %s, over %d item%s"):format(Money(sim.avg), sim.n, sim.n == 1 and "" or "s") or "no price yet")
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
end

-- Under the item's own tooltip on the Buy tab: why it's worth buying, and what a click does. o: what's up; without it, only what's on
-- the list (e).
function ui.BuyTooltip(o, e)
  e = o and o.entry or e
  local qty, sells, gain = o and Fit(o) or 0, tonumber(e.sells), tonumber(e.gain)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(sells and "Why buy it" or "On your list", 0.4, 0.8, 1)
  if o then TipLine((buy.Fresh(o) and "Costs now: " or ("Cost %s: "):format(My.Ago(o.at))), Money(o.total / math.max(1, o.qty)) .. " each") end
  TipLine("Worth buying up to: ", Money(e.max) .. " each")
  if sells then TipLine("Should sell for about: ", Money(sells) .. " each") end
  if o and gain and gain > 0 then
    TipLine("That's about: ", Money(gain * math.max(1, qty) / math.max(1, tonumber(e.units) or 1))
      .. " for you, after the auction house's cut and what doesn't sell")
  end
  -- what it's cheap against: its usual price, the same suffix a level down and a level up, the next one for sale
  local usual, near = tonumber(e.usual), type(e.near) == "table" and e.near or {}
  if usual and usual > 0 then TipLine("Usually listed at: ", Money(usual)) end
  for i = 1, 3, 2 do
    local level, price = tonumber(near[i]), tonumber(near[i + 1])
    if level and price then TipLine(("Same suffix, level %d, sells for: "):format(level), Money(price)) end
  end
  if o and o.next then TipLine("The next one for sale asks: ", Money(o.next)) end
  GameTooltip:AddLine((not o and buy.todo[e] and "Click: this one is looked up first." or qty > 0 and "Buy: buys it. Click the line: it's the next one." or "")
    .. (ahOpen and " Double-click: looks for it in the auction house's own window." or "Open the auction house to buy it."), 0.6, 0.6, 0.6, true)
end

-- The legend above the Sell list, on hover: the marks, the columns, and the selling rules' numbers.
local function LegendTooltip(owner)
  local yes, no = "|T" .. MARK_YES .. ":0|t", "|T" .. MARK_NO .. ":0|t"
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText("The Sell list", 1, 1, 1)
  for _, text in ipairs({
    yes .. " Itemdex posts it at List today when you click Sell.",
    no .. " It waits: selling it now would bring less than it usually does. Hover the line to see why.",
    settings.patient and ("Rules: nobody else lists it: %d%% of the average, or 1c under a similar item listed above it "
      .. "· others list it within %d%% of the average or under: wait · else 1c under the cheapest (by %s). /itemdex help "
      .. "lists the commands."):format(settings.high, settings.band, Money(settings.undercut))
      or ("How it sets List today: %s under the cheapest other seller. Is that less than the average? Then it waits (for what "
      .. "stacks: less than %d%% of it). Nobody else sells one? Then it's scarce: %d%% more than what it's usually listed at. "
      .. "It came back unsold and there's still nobody? Then that usual price."):format(Money(settings.undercut), FAST.stacks * 100 + 0.5,
      FAST.scarce * 100 - 100),
    ("Lowest now: the cheapest anyone else asks for this very item. Average: what the middle one of last week's sales went "
      .. "for (~: an estimate, as too few sold to know; ?: a rough guess from gear with the same suffix up to %d levels lower, "
      .. "which only a grey Post anyway price leans on)."):format(SIMILAR_LEVELS),
    "The lit line is the next one: the card under the list shows it, and each click of Sell puts one up and goes on to the line below.",
    "Click any line, ticked or not, to start there, X or not (at its grey price). Click it again to let go.",
    "At the end of each line: how long you've had it. Click a column's name to sort by it.",
    "Know better? The +10% and -10% buttons change the price of the one that's next, and Itemdex remembers that for the item.",
    not settings.patient and "To a vendor: one pays so much that the auction house would leave you less, after its fees and the wait." or nil,
  }) do
    GameTooltip:AddLine(text, 1, 0.82, 0, true)
  end
  GameTooltip:Show()
end

-- The Unsold tab: everything you have that hasn't sold, what you've had the longest first: where it is, how often it
-- came back unsold, and since when you've had it (My.Track). What's not ticked for sale and never was up isn't in it.
local function Where(e)
  local parts = {}
  local function Place(n, text)
    if (n or 0) > 0 then parts[#parts + 1] = ((e.n or 0) > n and (n .. " ") or "") .. text end
  end
  Place(e.bag, "in your bags")
  if e.up then
    local left = math.max(0, (e.ends or 0) - time())
    Place(e.up, ("up for %s, %s left"):format(Money(e.each or 0), left >= 5400 and (math.floor(left / 3600 + 0.5) .. " h")
      or (math.ceil(left / 60) .. " min")))
  end
  Place(e.over, "its auction is over: look in your mailbox")
  Place(e.mail, "in your mailbox")
  return table.concat(parts, ", ")
end

local function HeldLines()
  local out = {}
  for key, e in pairs(My.HeldList().items) do
    local since, n = My.Since(key), tonumber(e.n) or 0
    if since and n > 0 and e.sale then
      local name, level = type(e.link) == "string" and e.link or ItemName(e.id), My.ItemLevel(e.link, e.id)
      out[#out + 1] = { icon = Icon(e.id), name = Count(n) .. name, level = level, key = key, since = since, room = 104,
                        n = n, held = e, link = e.link, itemID = e.id, cols = { "", "", My.HadFor(since) },
                        side = (e.back or 0) > 0 and (GREY .. ("came back %d time%s"):format(e.back, e.back == 1 and "" or "s") .. "|r") or nil,
                        detail = ui.Level(level, GREY .. Where(e) .. "|r") }
    end
  end
  table.sort(out, function(a, b)
    if a.since ~= b.since then return a.since < b.since end
    return a.key < b.key
  end)
  return out
end

function ui.HeldSummary(lines)
  if #lines == 0 then return "Nothing unsold. What's ticked for sale, or up, shows here with how long you've had it." end
  local old, worth = 0, 0
  for _, line in ipairs(lines) do
    if time() - line.since >= FAST.days * 86400 then old = old + 1 end
    if Data() then worth = worth + select(2, My.Sum({ [line.key] = line.held })) end
  end
  return ("%d thing%s unsold · %d for %d days or more · they'd bring you about %s"):format(#lines, #lines == 1 and "" or "s", old, FAST.days,
    Money(My.Round(worth)))
end

function ui.HeldTooltip(line)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Not sold yet", 0.4, 0.8, 1)
  TipLine("Where: ", Where(line.held))
  TipLine("You've had it: ", ui.HeldText(line.key) or "?")
  local id, suffix = strsplit(":", line.key)
  local avg, about = My.Avg(tonumber(id), tonumber(suffix))
  if avg then TipLine("Its average: ", (about and "about " or "") .. Money(avg)) end
  if (line.held.bag or 0) > 0 then GameTooltip:AddLine("Click to find it in the Sell list.", 0.6, 0.6, 0.6, true) end
end

-- With nothing left to sell or buy: what to do now.
local function AllDone(d)
  local waiting, forVendor, waits = My.Waiting(), 0, 0
  if waiting > 0 then
    return ("%d thing%s wait%s in your mailbox: take them out, then come back to sell them."):format(waiting,
      waiting == 1 and "" or "s", waiting == 1 and "s" or "")
  end
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "ready" and not row.price then
      if row.vendor then forVendor = forVendor + 1 else waits = waits + 1 end
    end
  end
  local also = (waits > 0 and (" %d with an X wait%s for a better price."):format(waits, waits == 1 and "s" or "") or "")
    .. (forVendor > 0 and (" %d thing%s to sell to a vendor."):format(forVendor, forVendor == 1 and "" or "s") or "")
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
  if buy.want then return "Looking up " .. buy.Name(buy.want) .. "...", "Buy", false end
  local o, qty, total, why = NextOffer()
  if o and qty <= 0 then  -- the line you clicked
    return OfferName(o) .. " can't be bought now.\n" .. GREY .. buy.WhyNot(o, why) .. "|r", "Buy", false
  elseif o then
    local after = 0
    for _, x in ipairs(buy.offers) do
      if x ~= o and Fit(x) > 0 then after = after + 1 end
    end
    local sells, each = tonumber(o.entry.sells), qty > 1 and " each" or ""
    local text = qty > 1 and ("Next: buy %d x %s at %s each = %s"):format(qty, OfferName(o), Money(total / qty), Money(total))
      or ("Next: buy %s for %s"):format(OfferName(o), Money(total))
    if o.checking or settings.autoscan and not buy.Fresh(o) then  -- a look is on its way (search.Ahead)
      return text .. "\n" .. GREY .. ("That was %s. Is it still there?"):format(My.Ago(o.at)) .. "|r", "Checking...", false
    end
    return text .. "\n" .. GREY .. (sells and ("Should sell for about " .. Money(sells)) or ("Your max: " .. Money(o.entry.max))) .. each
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
  if sell.tidy then return "Tidying your bags: check marks together, X's together...", "Tidying...", false end
  local row, anyway = Chosen()
  local away = ui.away and (" · on page " .. ui.away) or ""  -- the next one isn't on the page you're looking at
  local again = row and row.again and ("\n" .. GREY .. ("That price is from %s. Is anybody cheaper by now?"):format(My.Ago(row.decidedAt)) .. "|r")
  if row and anyway then  -- Itemdex held it back: yours to post anyway, or skip
    local qty = PostQty(row)
    if not row.alt then
      return ("Itemdex won't post %d x %s and has no price to suggest."):format(qty, RowName(row))
        .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?")
        .. ". Post it from the auction house's own Sell tab, or Skip.|r", "Post anyway", false
    end
    local length, deposit = My.Length(row, qty)
    local text = ("Post anyway? %d x %s at %s each%s (%s)"):format(qty, RowName(row), Money(row.alt),
      row.guessed and ", a rough guess" or "", DurationLabel(length))
    if again then return text .. again, "Checking...", false end
    return text .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?") .. My.DepositText(length, deposit) .. away .. "|r", "Post anyway", true
  end
  if row then
    local qty = PostQty(row)
    local length, deposit = My.Length(row, qty)
    local text = ("Next: post %d x %s at %s each (%s)"):format(qty, RowName(row), Money(row.price), DurationLabel(length))
    if again then return text .. again, "Checking...", false end
    return text .. "\n" .. GREY .. row.reason .. My.DepositText(length, deposit) .. (row.checked and "" or " · not ticked") .. away .. "|r", "Sell", true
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

-- The big button on the Corner tab: it puts up what's ready, then buys what's cheap, one per press.
function corner.Preview(d)
  if sell.state then return SellPreview(d) end
  if buy.state then return BuyPreview(d) end
  local c, row, o = corner.Shelf(), corner.Row(), corner.Next()
  if row then
    local length, deposit = My.Length(row, 1)
    return ("Next: put up %s for %s (%s)"):format(RowName(row), Money(row.price), DurationLabel(length)) .. "\n" .. GREY .. row.reason
      .. My.DepositText(length, deposit) .. "|r", "Sell", true
  elseif o then
    local after = 0
    for _, x in ipairs(corner.offers) do
      if x ~= o and x.total <= corner.Left(c) then after = after + 1 end
    end
    return ("Next: buy %s for %s"):format(o.link or ItemName(o.itemID), Money(o.total)) .. "\n" .. GREY
      .. ("Usually sells for %s, yours goes up for %s"):format(Money(o.usual), Money(o.usual * c.asks[1]))
      .. (after > 0 and (" · " .. after .. " more after this") or "") .. "|r", "Buy", true
  end
  if not d then return "", "Buy", false end
  if not ahOpen then return "Open the auction house to start.", "Buy", false end
  local text
  if corner.Busy() then
    return "Looking for cheap ones...", "Buy", false
  elseif not corner.Buying(c) then
    text = "It buys no more. What comes back unsold goes up here once more, for less."
  elseif #corner.offers > 0 then
    text = ("The cheapest one is %s, and it can spend %s now. When something sells, it buys on."):format(Money(corner.offers[1].total),
      Money(math.min(corner.Left(c), My.Purse())))
  else
    text = "Nothing cheap is up right now. Leave this open: it looks again every minute, and you'll hear it when one comes in."
  end
  return text .. "\n" .. GREY .. AllDone(d) .. "|r", "Buy", false
end

local function Summary(d)
  if not d then return "" end
  if ui.tab == "buy" then
    local picked = Picked(d)
    local bought = visit.bought > 0 and (" · bought %d"):format(visit.bought) or ""
    if picked == NOTHING then
      return ("Nothing to buy: pick a list with the button %s"):format(ui.arranged and "at the bottom right" or "above") .. bought
    end
    local budget, aside = Budget(), corner.Aside()
    if budget > 0 then
      return ("Budget %s%s · spent %s · left %s"):format(Money(budget), picked.daily and " a day" or "", Money(Spent()), Money(Left())) .. bought
    end
    return ("You can spend %s%s · %d of %d %sto sell"):format(Money(My.Spare()), aside > 0 and (" (your corner: %s)"):format(Money(aside)) or "",
      My.Stock(), settings.limit, aside > 0 and "" or "things ") .. bought  -- one line: the names of the columns sit under it
  end
  local waiting, ticked, ready = 0, 0, 0
  for _, r in ipairs(sell.rows) do
    if r.state == "searching" then waiting = waiting + 1 end
    if r.checked and InView(r) and (r.state == "searching" or Postable(r)) then
      ticked = ticked + 1
      if r.price then ready = ready + 1 end
    end
  end
  local line = ("%d to list · %d wait%s · %d listed this visit · %d of %d things to sell"):format(ready, ticked - ready,
    ticked - ready == 1 and "s" or "", visit.posted, My.Stock(), settings.limit)
  if waiting > 0 then line = ("%d ticked · checking prices, %d to go..."):format(ticked, waiting) end
  return line  -- one line: the list's legend and column names sit under it (hover the legend for the rules)
end

-- One button for everything: when nothing's left to do on this tab and there is on another, the
-- window goes there by itself, and the button rests a moment so a quick press can't do something you
-- haven't read. Not while you look at a tab you clicked: until your next press. With a corner on (and only then) its tab comes
-- after selling, and it's where you end up: it goes on looking.
local function Advance()
  if not (ui.auto and ahOpen) or buy.state or sell.state then return end
  local todo = { sell = sell.Chosen() ~= nil, corner = corner.Busy(),
                 buy = NextOffer() ~= nil or buy.done < buy.total and My.Stock() < settings.limit }
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "searching" and InView(row) then todo.sell = true end
  end
  if todo[ui.tab] ~= false then return end  -- something to do here, or a tab to look at (Unsold, Wealth)
  local go = todo.sell and "sell" or todo.corner and "corner" or todo.buy and "buy" or corner.Buying(corner.Shelf()) and "corner"
  if not go or go == ui.tab then return end
  ui.tab, ui.page, ui.follow, ui.turned = go, 1, true, nil
  ui.Rest()
end

-- The tabs, with or without the Corner tab: it's there only while that experiment is on. Then they're a bit narrower, and the List
-- button sits under the list, at the right.
function ui.Arrange(on)
  if ui.arranged == on then return end
  ui.arranged = on
  local at = 12
  for _, name in ipairs({ "sell", "buy", "held", "worth", "corner" }) do
    local b = w.tabs[name]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", at, -46)
    b:SetSize(on and b.narrow or b.wide, 22)
    b:SetShown(on or name ~= "corner")
    at = at + (on and b.narrow or b.wide) + 3
  end
  w.duration:ClearAllPoints()
  w.duration:SetPoint("LEFT", on and w.tabs.corner or w.tabs.worth, "RIGHT", on and 5 or 10, 0)
  w.duration:SetSize(on and 66 or 84, 22)
  w.list:ClearAllPoints()
  if on then w.list:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 22) else w.list:SetPoint("LEFT", w.tabs.worth, "RIGHT", 8, 0) end
  w.list:SetSize(106, on and 20 or 22)
end

Refresh = function()
  if not frame or not frame:IsShown() then return end
  Advance()
  local d, why = Data()
  local busy = (buy.state or sell.state or sell.tidy) and true or false
  local newer = Newer(d)
  local shelf = corner.Shelf()
  if ui.tab == "corner" and not shelf then ui.tab, ui.page, ui.follow = "sell", 1, true end  -- it's over
  ui.Arrange(shelf ~= nil)
  local selling, holding, buying, worth, cornering = ui.tab == "sell", ui.tab == "held", ui.tab == "buy", ui.tab == "worth", ui.tab == "corner"
  w.info:SetText(d and (GREY .. "Prices for|r " .. tostring(d.house or "?") .. GREY .. " · made " .. Age(d) .. "|r"
    .. (newer and (GREEN .. " · newer ones are in|r") or "")) or (RED .. why .. "|r"))
  for name, b in pairs(w.tabs) do
    if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  w.duration:SetShown(selling)
  w.duration:SetText(DurationLabel(settings.duration))
  w.duration:SetEnabled(not sell.state)
  local lists = Lists(d)
  w.list:SetShown(buying and #lists > 1)  -- a file from Itemdex Sync: every list, to pick from
  w.list:SetText(d and #lists > 1 and Picked(d).name or "")
  w.list:SetEnabled(not busy)
  w.scan:SetShown(selling or buying or cornering)
  w.scan:SetText(selling and "Scan bags" or cornering and "Look again" or "Scan list")
  w.scan:SetEnabled(ahOpen and d ~= nil and not busy)

  local lines = selling and SellLines() or holding and HeldLines() or worth and {} or cornering and corner.Lines() or BuyLines(d)
  w.summary:SetText(holding and ui.HeldSummary(lines) or worth and "" or cornering and corner.Summary() or Summary(d))
  local rows = ui.rows
  local pages = math.max(1, math.ceil(#lines / rows))
  local nextPage, lastPage, up
  for i, line in ipairs(lines) do
    if line.isNext then nextPage, up = math.ceil(i / rows), line end
    if line.row and line.row == sell.last then lastPage = math.ceil(i / rows) end
  end
  if ui.follow then  -- after a scan, buy, post or skip: show the page with the next one
    -- but once you've posted or skipped one here, it only turns on, not back: with none left below, the next one is
    -- up at the top again, and the line over the button says so (away). It goes there when you do.
    local back = ui.follow == "on" and selling and nextPage and lastPage == ui.page and nextPage < lastPage
    if nextPage and not back then ui.page = nextPage end
    ui.follow = false
  end
  ui.page = Clamp(ui.page, 1, pages)
  ui.away = nextPage and nextPage ~= ui.page and nextPage or nil
  w.pageText:SetText(ui.page .. " / " .. pages)
  w.prev:SetEnabled(ui.page > 1)
  w.nextPage:SetEnabled(ui.page < pages)
  for _, x in ipairs({ w.pageText, w.prev, w.nextPage, w.card }) do x:SetShown(not worth) end
  w.worth:SetShown(worth)
  if worth then ui.DrawWorth() else ui.DrawCard(holding and lines[1] or up) end
  w.header:SetShown(selling)
  for _, b in ipairs(w.heads) do  -- the column it's sorted by is lit
    b.label:SetText(settings.sort == b.by and ("|cffffffff%s|r |TInterface\\Buttons\\Arrow-Down-Up:10|t"):format(b.text) or b.text)
  end
  w.heldHeader:SetShown(holding)
  w.buyHeader:SetShown(buying and d ~= nil and #lines > 0)
  if buying and d then w.buyHeader.count:SetText(ui.BuyCount(d, lines)) end
  w.keep:SetShown(buying)
  w.keep:SetText("Keep " .. math.floor(settings.keep / 10000) .. "g")
  w.limit:SetShown(buying)
  w.limit:SetText("Limit " .. settings.limit)
  w.sort:SetShown(selling)
  w.sort:SetEnabled(not busy)
  w.tidy:SetShown(selling)
  w.tidy:SetEnabled(ahOpen and not busy and #sell.rows > 0)
  if busy or (w.menu.owner and not w.menu.owner:IsShown()) then w.menu:Hide() end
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
      local o = buying and line.offer or nil
      ui.Fit(row, buying and "buy" or "sell")
      row.buy:SetShown(o ~= nil)
      if o then  -- its own Buy button. Something else in this place than a moment ago? Then a click has to wait for your eyes
        local pay = buy.state == "confirm" and buy.pending.offer == o
        if row.what ~= (o.auctionID or o.entry) then row.what, row.since = o.auctionID or o.entry, GetTime() end
        row.buy:SetText(pay and "Pay" or "Buy")
        row.buy:SetEnabled(ahOpen and (pay or not busy and not line.dim and not o.checking))
      else
        row.what = nil
      end
      row.icon:SetTexture(line.icon or 134400)
      row.icon:SetDesaturated(line.dim and true or false)
      row.name:SetText(line.name)
      row.name:SetAlpha(line.dim and 0.6 or 1)
      row.detail:SetText(line.detail or "")
      row.side:SetText(line.side or "")
      row.detail:SetPoint("BOTTOMLEFT", line.mark and 68 or 52, 2)
      row.detail:SetPoint("BOTTOMRIGHT", -(line.room or 4), 2)
      row.detail:SetShown(line.detail ~= nil)
      row.mark:SetShown(line.mark ~= nil)
      if line.mark then row.mark:SetTexture(line.mark) end
      for c = 1, 3 do
        row.cols[c]:SetText(line.cols and line.cols[c] or "")
        row.cols[c]:SetShown(line.cols ~= nil)
        row.cols[c]:SetAlpha(line.dim and 0.6 or 1)
      end
      row.bg:SetShown(line.isNext and true or false)
      row.edge:SetShown(line.isNext and true or false)
      row.check:SetShown(line.check and true or false)
      row.check:SetChecked(line.row and line.row.checked or false)
      row.check:SetEnabled(not busy)
      row.link, row.itemID, row.data, row.held = line.link, line.itemID, line.row, line.held and line or nil
      row.offer, row.entry, row.piece = line.offer, line.entry, line.piece
      row:Show()
    else
      row:Hide()
    end
  end

  local text, label, enabled
  if holding then
    text, label, enabled = "What hasn't sold yet, the longest first. Click one to find it in the Sell list.\n" .. GREY
      .. "Open your mailbox now and then: there it sees what sold.|r", "Go on selling", not busy
  elseif worth then
    text, label, enabled = "This grows when you earn: what Itemdex bought counts at what you paid until it sells.\n" .. GREY
      .. "Who's getting rich? Join in with Itemdex Sync.|r", "Go on selling", not busy
  elseif buying then
    text, label, enabled = BuyPreview(d)
    if sell.state then enabled = false end
  elseif cornering then
    text, label, enabled = corner.Preview(d)
    if enabled and not (sell.state or buy.state) and corner.Row() and PostWait() > 0 then
      label, enabled = ("Wait %d s"):format(math.ceil(PostWait())), false
    end
  else
    text, label, enabled = SellPreview(d)
    if buy.state then enabled = false end
    if enabled and not sell.state and PostWait() > 0 then  -- a moment between posts (POST_GAP)
      label, enabled = ("Wait %d s"):format(math.ceil(PostWait())), false
    end
  end
  if enabled and (ui.rest or 0) > GetTime() then  -- just here from the other tab
    label, enabled = ui.resting or (buying or cornering and not corner.Row()) and "Now buying..." or "Now selling...", false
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
  if holding or worth or sell.tidy then
    skippable = false
  elseif buying then
    skippable = buy.state == "confirm" or (not buy.state and NextOffer() ~= nil)
  elseif cornering then
    skippable = buy.state == "confirm" or sell.state == "confirm" or not busy and (corner.Row() or corner.Next()) ~= nil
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
  ui.turned = nil
  if tab ~= "sell" then sell.loose = nil end  -- done picking lines by hand: only what's ticked goes on by itself
  if tab ~= "buy" then buy.LetGo() end
  w.menu:Hide()
  if (tab == "held" or tab == "worth") and not (sell.state or buy.state) then
    My.Track()
    My.SaveGold()
  end
  if (tab == "sell" or tab == "corner") and ahOpen and not sell.scanned and not sell.state and Data() then ScanBags() end
  if tab == "buy" and ahOpen and settings.autoscan and not buy.scanned and not buy.state and Data() then  -- (with plenty to sell it hadn't yet)
    ScanList(true)
  end
  if tab == "corner" and not corner.scanned then corner.Scan() end
  Refresh()
end

-- Looks for a thing in the auction house's own window, as if you typed its name there: true if that window could.
function ui.LookFor(entry)
  local ah = AuctionHouseFrame
  local bar, name = ah and ah.SearchBar, C_Item.GetItemNameByID(entry.item) or entry.base or entry.name
  if not (bar and bar.SetSearchText and bar.StartSearch and name) then return false end
  search.hold = GetTime() + 20  -- what it finds stays there for you: Itemdex's own searches by name wait
  return (pcall(function()
    local kinds = ah.GetCategoriesList and ah:GetCategoriesList()
    if kinds and kinds.SetSelectedCategory then kinds:SetSelectedCategory(nil) end  -- in every category
    bar:SetSearchText(name)
    bar:StartSearch()
  end))
end

-- A click on an Unsold line: that one in the Sell list, as the next one up.
function ui.FindHeld(line)
  if sell.state or sell.tidy then return end
  for _, row in ipairs(sell.rows) do
    if row.key == line.key and row.state ~= "posted" and row.state ~= "gone" then
      if not InView(row) then settings.bag = nil end
      ShowTab("sell")
      if sell.chosen ~= row then Choose(row) end
      ui.follow = true
      return Refresh()
    end
  end
  for _, row in ipairs(corner.rows) do
    if row.key == line.key and row.state ~= "posted" and row.state ~= "gone" then return ShowTab("corner") end
  end
  Say(RowName({ link = line.link, itemID = line.itemID }) .. ": " .. Where(line.held) .. "."
    .. ((line.held.bag or 0) > 0 and " Open the auction house to sell it." or ""), true)
end

-- The big button, and Skip: what they do on the tab shown. A key bound to them does the same (ItemdexNext).
function Act()
  if (ui.rest or 0) > GetTime() or sell.tidy then return end
  if ui.tab == "held" or ui.tab == "worth" then  -- to the Sell tab first, and a moment to read what's next there
    ShowTab("sell")
    ui.auto = true
    ui.Rest()
    return Refresh()
  end
  ui.auto, ui.pressed = not (ui.tab == "buy" and buy.chosen), GetTime()  -- (picking lines on Buy: it stays there)
  local buying = ui.tab == "buy"
  if ui.tab == "corner" then  -- what's ready goes up first, then it buys
    if not (sell.state or buy.state or corner.Row()) then return corner.Buy() end
    buying = buy.state ~= nil
  end
  if buying then BuyClick() else PostClick() end
end

function Skip()
  if ui.tab == "held" or ui.tab == "worth" or sell.tidy then return end
  ui.auto = not (ui.tab == "buy" and buy.chosen)
  local buying = ui.tab == "buy"
  if ui.tab == "corner" then
    if not (sell.state or buy.state or corner.Row()) then return corner.Skip() end
    buying = buy.state ~= nil
  end
  if buying then SkipBuy() else SkipSell() end
end

-- The List button's menu (Buy tab): which list Buy buys from. Itemdex Sync makes the ready-made ones
-- anew every hour, and puts them all in the file.
local function PickList(key)
  local d = Data()
  if not d or buy.state then return end
  settings.basket, settings.basketFrom = key, type(d.pick) == "string" and d.pick or "none"
  buy.token = NewToken(buy.token)  -- the last list's searches no longer count
  buy.Clear()
  buy.scanned = false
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

-- The menu a button opens (List, Sort): one entry a line, the one in use lit.
function ui.OpenMenu(owner, above, entries)
  w.menu:ClearAllPoints()
  if above then
    w.menu:SetPoint("BOTTOMRIGHT", owner, "TOPRIGHT", 0, 2)
  else
    w.menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", -12, -2)  -- (it's wider than the button: inside the window)
  end
  for i, e in ipairs(entries) do
    local b = w.menuItems[i]
    if not b then
      b = Button(w.menu, "", 236, 22)
      b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
      b:SetScript("OnClick", Safely(function(self)
        w.menu:Hide()
        self.entry.click()
      end))
      b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.entry.name, 1, 1, 1)
        if self.entry.about then GameTooltip:AddLine(self.entry.about, 1, 0.82, 0, true) end
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      w.menuItems[i] = b
    end
    b.entry = e
    b:SetText(e.text or e.name)
    if e.on then b:LockHighlight() else b:UnlockHighlight() end
    b:Show()
  end
  for i = #entries + 1, #w.menuItems do w.menuItems[i]:Hide() end
  w.menu:SetHeight(12 + #entries * 24)
  w.menu.owner = owner
  w.menu:Show()
end

local function ListMenu()
  local d = Data()
  local picked, entries = d and Picked(d), {}
  for _, l in ipairs(Lists(d)) do
    entries[#entries + 1] = { name = l.name, about = type(l.text) == "string" and l.text or nil, on = l == picked,
                              text = l == NOTHING and "Nothing: only sell" or ("%s: %d to buy"):format(l.name, #l.shopping),
                              click = function() PickList(l.key) end }
  end
  ui.OpenMenu(w.list, ui.arranged, entries)
end

-- Another order for the Sell list: you want to see its top, wherever the next one to go up is.
function ui.SortBy(by)
  settings.sort = by
  if sell.state then return end
  SortSell()
  ui.page, ui.follow = 1, false
end

function ui.SortMenu()
  local yes, no = "|T" .. MARK_YES .. ":12|t", "|T" .. MARK_NO .. ":12|t"
  local entries = {}
  for _, e in ipairs({
    { "ready", yes .. " on top, " .. no .. " below", "Check marks first", "What Itemdex sells now on top, then what waits." },
    { "waits", no .. " on top, " .. yes .. " below", "X's first", "What waits for a better price on top." },
    { "alone", "Nobody else sells it on top", "No Lowest now first", "What nobody else has up (\"none\" under Lowest now) on top: "
      .. "that's scarce, so you can ask more. Then the rest, the highest price first." },
    { "price", "Highest price on top", "Highest List today first", "What brings the most gold each on top." },
    { "average", "Highest average on top", "Highest average first", "What usually sells for the most on top, whatever others ask now." },
    { "old", "Oldest on top", "Oldest first", "What you've had the longest on top: that's what fills your bags." },
    { "level", "Highest item level on top", "Highest item level first", "Weapons and armor by item level, then everything else." },
    { "name", "By name, A to Z", "By name", "In the order of the alphabet: the same things together." },
    { "bag", "As in my bags", "As in your bags", "In the order your bags hold them." },
  }) do
    entries[#entries + 1] = { text = e[2], name = e[3], about = e[4], on = settings.sort == e[1], click = function()
      ui.SortBy(e[1])
      Refresh()
    end }
  end
  ui.OpenMenu(w.sort, true, entries)
end

local function ListTooltip(owner)
  local d = Data()
  if not d then return end
  local picked = Picked(d)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText("Buying from: " .. picked.name, 1, 1, 1)
  if type(picked.text) == "string" then GameTooltip:AddLine(picked.text, 1, 0.82, 0, true) end
  GameTooltip:AddLine("Click to pick another list. Itemdex Sync makes the ready-made ones anew every hour "
    .. "(the website's Addon page picks one too).", 1, 0.82, 0, true)
  GameTooltip:Show()
end

-- Hovering a line, or the card: the item's whole tooltip, and under it what Itemdex makes of it.
function ui.Hover(self)
  ui.over = self  -- (what's known of the one under your mouse is old? Then that's looked up again first: buy.Due)
  if not (self.link or self.itemID) then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
  if self.data and ui.tab == "sell" then pcall(CompareTooltip, self.data) end  -- a slip here mustn't lose the tooltip
  if self.held and ui.tab == "held" then pcall(ui.HeldTooltip, self.held) end
  if (self.offer or self.entry) and ui.tab == "buy" then pcall(ui.BuyTooltip, self.offer, self.entry) end
  if self.piece and ui.tab == "corner" then pcall(corner.Tooltip, self.piece) end
  GameTooltip:Show()
end

function ui.Leave()
  ui.over = nil
  GameTooltip:Hide()
end

-- Your mouse just got to a button that sells or buys: a click may follow (My.PressDue).
function ui.Aim()
  ui.aimed = GetTime()
end

local function MakeRow(r)
  local row = CreateFrame("Button", nil, frame)
  row:SetHeight(ROW_H - 2)
  row:SetPoint("TOPLEFT", 14, ROW_TOP - (r - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", -14, ROW_TOP - (r - 1) * ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(1, 0.82, 0, 0.24)  -- the next one up: lit, with a gold bar in front
  row.edge = row:CreateTexture(nil, "BORDER")
  row.edge:SetPoint("TOPLEFT", -4, 0)
  row.edge:SetPoint("BOTTOMLEFT", -4, 0)
  row.edge:SetWidth(4)
  row.edge:SetColorTexture(1, 0.82, 0, 1)
  local glow = row:CreateTexture(nil, "HIGHLIGHT")  -- under your mouse: a click does something
  glow:SetAllPoints()
  glow:SetColorTexture(1, 1, 1, 0.07)
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(22, 22)
  row.check:SetPoint("LEFT", -2, 0)
  row.check:SetScript("OnClick", Safely(function(self) ToggleSell(row.data, self:GetChecked()) end))
  Tooltip(row.check, "Ticked: Post sells it. Itemdex remembers your choice for this item.")
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(22, 22)
  row.icon:SetPoint("LEFT", 24, 0)
  row.side = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")  -- how long you've had it
  row.side:SetPoint("TOPRIGHT", -4, -2)
  row.side:SetJustifyH("RIGHT")
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("TOPLEFT", 52, -2)
  row.name:SetPoint("TOPRIGHT", row.side, "TOPLEFT", -6, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.detail:SetPoint("BOTTOMLEFT", 52, 2)
  row.detail:SetPoint("BOTTOMRIGHT", -4, 2)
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
  row.buy = Button(row, "Buy", 44, 22)  -- Buy tab: buys this one, whatever's next
  row.buy:SetPoint("RIGHT", -2, 0)
  row.buy:SetScript("OnClick", Safely(function()
    if row.offer and GetTime() - (row.since or 0) >= 0.4 then buy.Now(row.offer) end
  end))
  row.buy:SetScript("OnEnter", function()
    ui.Aim()
    ui.Hover(row)
  end)
  row.buy:SetScript("OnLeave", ui.Leave)
  if row.buy.SetMotionScriptsWhileDisabled then row.buy:SetMotionScriptsWhileDisabled(true) end  -- greyed out it still says why
  row.buy:Hide()
  row:SetScript("OnClick", Safely(function(self)
    if ui.tab == "buy" and (self.offer or self.entry) then
      local link = self.link or select(2, C_Item.GetItemInfo(self.itemID))
      if link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
      return buy.Clicked(self.offer, self.entry)
    end
    if ui.tab == "held" and self.held and not (IsModifiedClick and IsModifiedClick()) then return ui.FindHeld(self.held) end
    if not (ui.tab == "sell" and self.data or ui.tab == "held" and self.held or ui.tab == "corner" and self.piece) then return end
    if IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick and HandleModifiedItemClick(self.link) then
      return  -- shift-click links the item in chat, as anywhere in the game
    end
    if self.data then Choose(self.data) end
  end))
  row:SetScript("OnEnter", ui.Hover)
  row:SetScript("OnLeave", ui.Leave)
  row:Hide()
  return row
end

-- What an item is and does, in a few short lines: what its own tooltip says, without its name and item level (the card
-- has those) and what doesn't matter to a seller (binding, durability, what a vendor pays). In the tooltip's colors.
-- nil: the game doesn't know it yet.
function ui.Facts(link, itemID)
  local id = link or itemID
  if ui.facts[id] then return ui.facts[id] end
  local ok, data
  if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    ok, data = pcall(C_TooltipInfo.GetHyperlink, link or ("item:" .. tostring(itemID)), nil, nil, true)
  end
  ui.instance = ok and type(data) == "table" and data.dataInstanceID or nil
  local parts, types = {}, Enum and Enum.TooltipDataLineType or {}
  local wear = type(DURABILITY_TEMPLATE) == "string" and DURABILITY_TEMPLATE:match("^[^%%]+") or "Durability"
  local leave = {}
  for _, name in ipairs({ "Blank", "SellPrice", "ItemBinding", "ItemName", "ItemLevel", "ItemQuality", "FlavorText", "Separator" }) do
    if types[name] then leave[types[name]] = true end
  end
  for _, line in ipairs(ok and type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
    local text = type(line.leftText) == "string" and strtrim(line.leftText) or ""
    if text == RETRIEVING_ITEM_INFO then return nil end
    if text ~= "" and not leave[line.type] and text:sub(1, #wear) ~= wear then
      if type(line.rightText) == "string" and line.rightText ~= "" then text = text .. ", " .. line.rightText end  -- "Waist, Leather"
      local c = line.leftColor
      if type(c) == "table" and c.r and (c.r < 0.95 or c.g < 0.95 or c.b < 0.95) then
        text = ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, text)
      end
      parts[#parts + 1] = text
    end
  end
  if #parts == 0 then return nil end
  ui.facts[id] = table.concat(parts, GREY .. " · |r")
  return ui.facts[id]
end

-- The card under the list: the next one (on Unsold, the first), the way its own tooltip has it, so you needn't hover over
-- anything to see what it is.
function ui.DrawCard(line)
  local c = w.card
  ui.carded = line
  c.link, c.itemID, c.data, c.offer, c.entry, c.held, c.piece = nil, nil, nil, nil, nil, nil, nil
  c.icon:SetShown(line ~= nil)
  if not line then
    c.name:SetText("")
    c.level:SetText("")
    return c.text:SetText(GREY .. (ui.tab == "sell" and "The next one shows here, so you needn't hover over it. Click a line to see it here."
      or "The next one shows here, so you needn't hover over it.") .. "|r")
  end
  c.link, c.itemID, c.data, c.offer, c.entry = line.link, line.itemID, line.row, line.offer, line.entry
  c.held, c.piece = line.held and line or nil, line.piece
  c.icon:SetTexture(line.icon or 134400)
  c.name:SetText(line.name)
  c.level:SetText(line.level and ui.Level(line.level) or "")
  c.text:SetText(ui.Facts(line.link, line.itemID) or (GREY .. "The game is looking it up..." .. "|r"))
end

function ui.MakeCard()
  local c = CreateFrame("Button", nil, frame)
  w.card, ui.facts = c, {}
  c:SetHeight(CARD)
  c:SetPoint("BOTTOMLEFT", 12, BOTTOM - 26 - CARD)
  c:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 26 - CARD)
  local back = c:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  back:SetColorTexture(1, 0.82, 0, 0.08)  -- lit like its line in the list
  local edge = c:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPLEFT")
  edge:SetPoint("BOTTOMLEFT")
  edge:SetWidth(4)
  edge:SetColorTexture(1, 0.82, 0, 1)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(44, 44)
  c.icon:SetPoint("LEFT", 12, 0)
  c.level = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  c.level:SetPoint("TOPRIGHT", -8, -6)
  c.level:SetJustifyH("RIGHT")
  c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.name:SetPoint("TOPLEFT", 64, -6)
  c.name:SetPoint("TOPRIGHT", c.level, "TOPLEFT", -8, 0)
  c.name:SetJustifyH("LEFT")
  c.name:SetWordWrap(false)
  c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.text:SetPoint("TOPLEFT", 64, -22)
  c.text:SetPoint("BOTTOMRIGHT", -8, 3)
  c.text:SetJustifyH("LEFT")
  c.text:SetJustifyV("TOP")
  c:SetScript("OnEnter", ui.Hover)
  c:SetScript("OnLeave", ui.Leave)
  c:SetScript("OnClick", Safely(function(self)
    if self.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
  end))
end

-- The Buy list's column names, over them, and at the left how many there are to buy.
function ui.MakeBuyHeader()
  local h = CreateFrame("Frame", nil, frame)
  w.buyHeader = h
  h:SetHeight(14)
  h:SetPoint("TOPLEFT", 14, ROW_TOP + 15)
  h:SetPoint("TOPRIGHT", -14, ROW_TOP + 15)
  h.count = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  h.count:SetPoint("LEFT", 2, 0)
  h.count:SetWidth(180)
  h.count:SetJustifyH("LEFT")
  h.count:SetWordWrap(false)
  for c, x in ipairs({
    { "Costs", "What it costs, all of the line. (\"max\": not looked up yet, so the most it's worth paying.)" },
    { "Sells for", "What it should sell for, all of the line." },
    { "You'd make", "About what that leaves you: after the auction house's cut, and counting that not everything sells." },
  }) do
    local b = CreateFrame("Frame", nil, h)
    b:SetSize(ui.columns.buy[c][2], 14)
    b:SetPoint("RIGHT", ui.columns.buy[c][1], 0)
    b:EnableMouse(true)
    local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("RIGHT", 0, 0)
    name:SetJustifyH("RIGHT")
    name:SetText(x[1])
    Tooltip(b, x[2])
  end
  h:Hide()
end

-- The Wealth tab: what you're worth in one number, how it grew, and a chart of both parts over time: your gold, and on top of
-- it about what your things would bring. All your characters together.
function ui.MakeWorth()
  local f = CreateFrame("Frame", nil, frame)
  w.worth = f
  f:SetPoint("TOPLEFT", 14, -72)
  f:SetPoint("BOTTOMRIGHT", -14, BOTTOM - 26 - CARD)
  local function Text(font, point, x, y, justify)
    local t = f:CreateFontString(nil, "OVERLAY", font)
    t:SetPoint(point, x, y)
    t:SetJustifyH(justify or "LEFT")
    return t
  end
  Text("GameFontNormalSmall", "TOPLEFT", 0, -2):SetText("You're worth about")
  f.total = Text("GameFontNormalHuge", "TOPLEFT", 0, -16)
  f.grown = Text("GameFontHighlightSmall", "TOPRIGHT", 0, -2, "RIGHT")
  f.grown:SetSpacing(3)
  f.keys = {}
  for i, x in ipairs({
    { 0.82, 0.56, 0.02, "Gold", "What's on you and in your mailbox: you can spend it now." },
    { 0.20, 0.55, 0.93, "Things", "About what your things would bring, after the auction house's cut: what's in your bags, your mailbox, "
      .. "your bank (as you last saw it) and up for sale. It's worked out from what the same things sold for. What Itemdex bought "
      .. "counts at what you paid until it sells. Things bound to you don't count: they can't be sold." },
  }) do
    local k = CreateFrame("Frame", nil, f)
    k:SetSize(i == 1 and 120 or 290, 16)
    k:SetPoint("TOPLEFT", i == 1 and 0 or 130, -48)
    k:EnableMouse(true)
    k.dot = k:CreateTexture(nil, "ARTWORK")
    k.dot:SetSize(10, 10)
    k.dot:SetPoint("LEFT", 0, 0)
    k.dot:SetColorTexture(x[1], x[2], x[3], 1)
    k.label = k:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    k.label:SetPoint("LEFT", 15, 0)
    k.name, k.color = x[4], x
    Tooltip(k, x[4] .. ": " .. x[5])
    f.keys[i] = k
  end
  f.grid, f.bars, f.dates = {}, {}, {}
  for i, x in ipairs({ "LEFT", "CENTER", "RIGHT" }) do f.dates[i] = Text("GameFontDisableSmall", "BOTTOMLEFT", 0, 0, x) end
  f.chars = Text("GameFontHighlightSmall", "BOTTOMLEFT", 0, 0)
  f.note = Text("GameFontDisable", "CENTER", 50, -20, "CENTER")
  f.note:SetWidth(280)
end

-- A bar of the chart: a frame as high as the chart, so it's easy to point at, with both parts drawn from its foot.
function ui.WorthBar(i)
  local f = w.worth
  local b = f.bars[i]
  if b then return b end
  b = CreateFrame("Frame", nil, f)
  b:EnableMouse(true)
  b.parts = {}
  for p = 1, 2 do
    b.parts[p] = b:CreateTexture(nil, "ARTWORK")
    local c = f.keys[p].color
    b.parts[p]:SetColorTexture(c[1], c[2], c[3], 1)
  end
  b.lit = b:CreateTexture(nil, "BACKGROUND")
  b.lit:SetAllPoints()
  b.lit:SetColorTexture(1, 1, 1, 0.10)
  b.lit:Hide()
  b:SetScript("OnEnter", function(self)
    self.lit:Show()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.now and "Now" or date("%a %d %b, %H:%M", self.t), 1, 1, 1)
    GameTooltip:AddLine("Worth about " .. Money(My.Round(self.gold + self.things)), 1, 0.82, 0)
    GameTooltip:AddLine("Gold: " .. Money(My.Round(self.gold)), 1, 1, 1)
    GameTooltip:AddLine("Things: about " .. Money(My.Round(self.things)) .. " (" .. Money(My.Round(self.all)) .. " if they all sell)", 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self.lit:Hide()
    GameTooltip:Hide()
  end)
  f.bars[i] = b
  return b
end

function ui.DrawWorth()
  local f, now, worths = w.worth, time(), My.Worths()
  -- now, all characters together: this one as it is this moment
  local gold, things, all, seen = My.Count()
  local mine, first, names = false, now, {}
  for _, c in ipairs(worths) do
    if c.who == Who() and seen and things then
      mine, c.last = true, { t = now, gold = gold, things = things, all = all }
      c.points[#c.points + 1] = c.last
    end
    first = math.min(first, c.points[1].t)
  end
  if mine then gold, things, all = 0, 0, 0 end
  things, all = things or 0, all or 0
  for _, c in ipairs(worths) do
    gold, things, all = gold + c.last.gold, things + c.last.things, all + c.last.all
    names[#names + 1] = (c.who:match("^(.-) %- ") or c.who) .. " " .. GREY .. Money(My.Round(c.last.gold + c.last.things)) .. "|r"
  end
  f.total:SetText(Money(My.Round(gold + things)))
  f.keys[1].label:SetText("Gold: " .. Money(My.Round(gold)))
  f.keys[2].label:SetText("Things: about " .. Money(My.Round(things)) .. GREY .. (all > things * 1.01 and (" · " .. Money(My.Round(all))
    .. " if they all sell") or "") .. "|r")
  local grown = {}
  local function Grown(since, text, pace)
    local n = My.Round(My.Grown(worths, since))
    grown[#grown + 1] = (n > 0 and GREEN .. "+" or n < 0 and RED .. "-" or GREY .. "+") .. Money(math.abs(n)) .. "|r " .. text .. (pace or "")
  end
  local days = (now - first) / 86400
  if days >= 1 then Grown(now - 86400, "in 24 hours") end
  if days >= 7 then Grown(now - 7 * 86400, "in 7 days") end
  if now - first >= 600 then
    local a_day = days >= 2 and My.Grown(worths, first) / days or 0
    Grown(first, "since " .. date(days >= 1 and "%d %b" or "%H:%M", first), a_day > 0 and (GREY .. " · " .. Money(My.Round(a_day)) .. " a day|r") or "")
  end
  f.grown:SetText(table.concat(grown, "\n"))

  -- the chart: a bar for every so many hours or days, whichever makes 40 of them at most
  local left, foot = 46, #names > 1 and 32 or 16
  local width = (tonumber(frame:GetWidth()) or WIDTH) - 28 - left
  local height = (tonumber(frame:GetHeight()) or HEIGHT) - 72 - (BOTTOM - 26 - CARD) - 78 - foot
  local step = 3600
  for _, hours in ipairs({ 1, 3, 6, 12, 24, 48, 168, 336, 672, 1344 }) do
    step = hours * 3600
    if (now - first) / step <= 39 then break end
  end
  local n, top = #worths > 0 and math.floor((now - first) / step) + 1 or 0, 1
  for i = 1, n do
    local b, t = ui.WorthBar(i), now - (n - i) * step
    b.t, b.now, b.gold, b.things, b.all = t, i == n, 0, 0, 0
    for _, c in ipairs(worths) do
      local p = My.At(c.points, t)
      if p then b.gold, b.things, b.all = b.gold + p.gold, b.things + p.things, b.all + p.all end
    end
    top = math.max(top, b.gold + b.things)
  end
  local slot = math.min(28, math.floor(width / math.max(n, 1)))
  local gap = slot >= 6 and 2 or 1
  for i = 1, n do
    local b = f.bars[i]
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", left + (i - 1) * slot, foot)
    b:SetSize(slot, height)
    local under = 0
    for p, copper in ipairs({ b.gold, b.things }) do
      local h = copper / top * (height - 4)
      if h > 0 then h = math.max(1, h - (under > 0 and 2 or 0)) end  -- a gap between the two
      b.parts[p]:ClearAllPoints()
      b.parts[p]:SetPoint("BOTTOMLEFT", 0, under > 0 and under + 2 or 0)
      b.parts[p]:SetSize(slot - gap, math.max(1, h))
      b.parts[p]:SetShown(h > 0)
      if h > 0 then under = (under > 0 and under + 2 or 0) + h end
    end
    b:Show()
  end
  for i = n + 1, #f.bars do f.bars[i]:Hide() end
  -- lines at round amounts, four at most
  local each, lines = 100, 0
  while n > 0 and top / each > 4 do
    each = each * (tostring(each):sub(1, 1) == "2" and 2.5 or 2)  -- 1, 2, 5, 10, 20, 50...
  end
  while n > 0 and (lines + 1) * each <= top do
    lines = lines + 1
    local g = f.grid[lines]
    if not g then
      g = { line = f:CreateTexture(nil, "BACKGROUND"), label = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") }
      g.line:SetColorTexture(1, 1, 1, 0.12)
      g.label:SetJustifyH("RIGHT")
      f.grid[lines] = g
    end
    local y = foot + lines * each / top * (height - 4)
    g.line:ClearAllPoints()
    g.line:SetPoint("BOTTOMLEFT", left, y)
    g.line:SetSize(width, 1)
    g.label:ClearAllPoints()
    g.label:SetPoint("RIGHT", f, "BOTTOMLEFT", left - 6, y)
    local at = lines * each / 10000  -- in gold
    g.label:SetText(at >= 10000 and at / 1000 .. "k" or at >= 1 and at .. "g" or at * 100 .. "s")
    g.line:Show()
    g.label:Show()
  end
  for i = lines + 1, #f.grid do
    f.grid[i].line:Hide()
    f.grid[i].label:Hide()
  end
  -- when: under the first bar, one in the middle and the last
  local middle = math.ceil(n / 2)
  for i, bar in ipairs({ 1, middle, n }) do
    local d, b = f.dates[i], f.bars[bar]
    local on = n > 0 and (i == 3 or n * slot >= (i == 1 and 90 or 240))
    d:SetShown(on)
    if on then
      d:ClearAllPoints()
      local x = left + (bar - 1) * slot
      if i == 1 then d:SetPoint("BOTTOMLEFT", x, foot - 14) else
        d:SetPoint(i == 2 and "BOTTOM" or n * slot < 90 and "BOTTOMLEFT" or "BOTTOMRIGHT", f, "BOTTOMLEFT",
          i == 2 and x + slot / 2 or n * slot < 90 and left or x + slot - gap, foot - 14)
      end
      d:SetText(b.now and "now" or date(step < 86400 and "%a %H:%M" or "%d %b", b.t))
    end
  end
  f.chars:SetText(#names > 1 and table.concat(names, " · ", 1, math.min(#names, 5)) .. (#names > 5 and " · ..." or "") or "")
  f.note:SetText(n == 0 and (not Data() and "No prices to go by yet." or "Open your mailbox once: then Itemdex has seen all you have, and your chart starts here.")
    or n < 3 and "Your chart starts here. Every hour you play adds to it." or "")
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
    ui.page, ui.turned = ui.page - (delta > 0 and 1 or -1), true
    Refresh()
  end)
  frame:Hide()
  if UISpecialFrames then tinsert(UISpecialFrames, "ItemdexFrame") end  -- Escape closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Itemdex " .. GREY .. My.version .. "|r")  -- which one the game runs: after an update, the old one until /reload

  w.info = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  w.info:SetPoint("TOPLEFT", 14, -30)
  w.info:SetPoint("TOPRIGHT", -14, -30)
  w.info:SetJustifyH("LEFT")
  w.info:SetWordWrap(false)

  w.tabs = {}
  local at = 12
  for _, x in ipairs({  -- the second width: with the Corner tab there (ui.Arrange)
    { "sell", "Sell", 44, 42, "What's in your bags: what goes up and for how much, and what waits for a better price (X)." },
    { "buy", "Buy", 44, 40, "What's worth buying to sell on, the most profit first. Every line has its own Buy button." },
    { "held", "Unsold", 56, 54, "Everything you have that hasn't sold: in your bags, up for sale or in your mailbox. What you've had "
      .. "the longest comes first." },
    { "worth", "Wealth", 56, 54, "What you're worth, your gold and about what your things would bring, and how it grows." },
    { "corner", "Corner", 54, 54, "The experiment you switched on in Itemdex Sync: buy up every cheap green of one suffix, one armor type and ten "
      .. "levels, and put them up for double. It has 10 gold of its own, and prices and books of its own." },
  }) do
    local b = Button(frame, x[2], x[3])
    b:SetPoint("TOPLEFT", at, -46)
    b:SetScript("OnClick", Safely(function() ShowTab(x[1]) end))
    Tooltip(b, x[5])
    w.tabs[x[1]], at, b.wide, b.narrow = b, at + x[3] + 3, x[3], x[4]
  end
  w.tabs.corner:Hide()
  ui.arranged = false

  w.duration = Button(frame, DurationLabel(DEFAULTS.duration), 84)
  w.duration:SetPoint("LEFT", w.tabs.worth, "RIGHT", 10, 0)
  w.duration:SetScript("OnClick", Safely(function()
    settings.duration = settings.duration % 3 + 1
    Say("New auctions last " .. DurationLabel(settings.duration) .. ".", true)
    Refresh()
  end))
  Tooltip(w.duration, "How long your auctions last. 24 hours is best when you come by once or twice a day: more of them sell, "
    .. "for a bigger deposit (you get that back when they do). Click to change.")

  -- on the Buy tab, in the same place: the list Buy buys from, and its menu
  w.list = Button(frame, "", 106)
  w.list:SetPoint("LEFT", w.tabs.worth, "RIGHT", 8, 0)
  w.list:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ListMenu() end
  end))
  w.list:SetScript("OnEnter", function(self) ListTooltip(self) end)
  w.list:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local arrow = w.list:CreateTexture(nil, "OVERLAY")  -- it opens a menu
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -5, -1)
  arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  w.menu = CreateFrame("Frame", nil, frame)  -- the menu under it, and over the Sort button (OpenMenu)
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

  w.scan = Button(frame, "Scan list", 76)
  w.scan:SetPoint("RIGHT", w.help, "LEFT", -4, 0)
  w.scan:SetScript("OnClick", Safely(function()
    if ui.tab == "buy" then ScanList(nil, true) else ScanBags(true) end
    if ui.tab == "corner" then corner.Scan() end
  end))
  Tooltip(w.scan, "Looks everything up again: your shopping list on Buy, your bags on Sell, both kinds on Corner. You seldom need it: Itemdex "
    .. "remembers what it looked up, also when you close the auction house, and checks what's older than ten minutes again by itself. "
    .. "It never buys or posts.")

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
  w.heads = {}
  for c, x in ipairs({
    { "List today", "price", "What Itemdex asks for it today. Click: the highest on top." },
    { "Lowest now", "alone", "The cheapest anyone else asks for one right now. Click: what nobody else sells (\"none\") on top. That's "
      .. "scarce, so you can ask more." },
    { "Average", "average", "What it sells for on average. Click: the highest on top." },
  }) do
    local b = CreateFrame("Button", nil, w.header)
    b:SetSize(96, 14)
    b:SetPoint("RIGHT", -4 - (3 - c) * 100, 0)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("RIGHT", 0, 0)
    b.label:SetJustifyH("RIGHT")
    b.text, b.by = x[1], x[2]
    b.label:SetText(b.text)
    b:SetScript("OnClick", Safely(function(self)
      if sell.state or sell.tidy then return end
      ui.SortBy(settings.sort == self.by and "ready" or self.by)
      Refresh()
    end))
    Tooltip(b, x[3] .. " Again: back to the check marks on top.")
    w.heads[c] = b
  end
  -- the Unsold list's column names, in the same place
  w.heldHeader = CreateFrame("Frame", nil, frame)
  w.heldHeader:SetHeight(14)
  w.heldHeader:SetPoint("TOPLEFT", 14, ROW_TOP + 15)
  w.heldHeader:SetPoint("TOPRIGHT", -14, ROW_TOP + 15)
  for _, x in ipairs({ { "LEFT", 52, "Where it is" }, { "RIGHT", -4, "You've had it" } }) do
    local name = w.heldHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint(x[1], x[2], 0)
    name:SetText(x[3])
  end
  w.heldHeader:Hide()
  ui.MakeBuyHeader()

  w.rows = {}
  Layout()

  -- under the list: its pages, the bags (Sell tab), and its order
  w.prev = Button(frame, "<", 24, 20)
  w.prev:SetPoint("BOTTOMLEFT", 12, BOTTOM - 22)
  w.prev:SetScript("OnClick", function()
    ui.page, ui.turned = ui.page - 1, true
    Refresh()
  end)
  w.pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  w.pageText:SetPoint("LEFT", w.prev, "RIGHT", 2, 0)
  w.pageText:SetWidth(44)
  w.nextPage = Button(frame, ">", 24, 20)
  w.nextPage:SetPoint("LEFT", w.pageText, "RIGHT", 2, 0)
  w.nextPage:SetScript("OnClick", function()
    ui.page, ui.turned = ui.page + 1, true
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
  w.tidy = Button(frame, "Tidy bags", 88, 20)
  w.tidy:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 22)
  w.tidy:SetScript("OnClick", Safely(function() My.Tidy() end))
  Tooltip(w.tidy, "Puts what's ticked together inside your bags, and in this list: what's ready to sell (check marks) first, then what "
    .. "waits (X), then what's for a vendor. Everything else in your bags stays where it is.")
  w.sort = Button(frame, "Sort", 62, 20)
  w.sort:SetPoint("RIGHT", w.tidy, "LEFT", -4, 0)
  w.sort:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ui.SortMenu() end
  end))
  Tooltip(w.sort, "The order of this list: check marks or X's on top, what nobody else sells, the highest price, the oldest, the "
    .. "highest item level, by name, or as your bags hold it. A click on a column's name sorts by that.")
  ui.MakeCard()
  ui.MakeWorth()

  w.preview = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  w.preview:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 14, BOTTOM - 30 - CARD)
  w.preview:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -64, BOTTOM - 30 - CARD)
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
  w.more:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -12, BOTTOM - 30 - CARD)
  w.less = Touch("-10%", -1, "Asks 10% less for the one that's next (right-click: 50%), and remembers that for this item.")
  w.less:SetPoint("TOP", w.more, "BOTTOM", 0, -4)
  w.preview:SetHeight(56)
  w.preview:SetJustifyH("LEFT")
  w.preview:SetJustifyV("TOP")

  -- named, so a macro can click it too: /click ItemdexActionButton
  w.action = Button(frame, "Buy", 210, 30, "ItemdexActionButton")
  w.action:SetPoint("BOTTOMLEFT", 12, 36)
  w.action:SetScript("OnClick", Safely(Act))
  w.action:SetScript("OnEnter", function()  -- under the window: it mustn't cover the line that says what's next
    ui.Aim()
    GameTooltip:SetOwner(frame, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -2)
    GameTooltip:SetText("Each press does the one thing the line above it says, then goes on to the next. Give it a key: Options, "
      .. "Keybindings, AddOns, Itemdex.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  w.action:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
  if rules < 5 then  -- from an older Itemdex: what's new. 24-hour auctions (8 hours were what 3.0 used), and your own touches
    -- (+10%, -10%) start over: they were on top of prices set another way
    if rules < 4 then settings.duration = DEFAULTS.duration end
    settings.news, settings.mine = rules < 3 and 3 or 5, {}
  end
  settings.rules = 5
  if settings.duration ~= 1 and settings.duration ~= 2 and settings.duration ~= 3 then settings.duration = DEFAULTS.duration end
  if not SORTS[settings.sort] then settings.sort = DEFAULTS.sort end
  if type(settings.bag) ~= "number" or settings.bag < 0 or settings.bag > BAGS then settings.bag = nil end
  if type(settings.basket) ~= "string" then settings.basket, settings.basketFrom = nil, nil end
  local look = tonumber(settings.look) or 0
  if look < 33 and type(settings.size) == "table" and tonumber(settings.size[2]) then  -- 3.3: the card under the list takes room, so a
    settings.size[2] = settings.size[2] + CARD + 4                                     -- window you sized grows by it, once
  end
  if look < 35 then
    if rules == 5 then settings.news = 35 end
    settings.look = 35
  end
  for _, t in ipairs({ "spent", "got", "sell", "log", "auctions", "mine", "vendor", "gold", "mailed", "bank", "who", "journeys",
                       "corners", "suffixIDs" }) do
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
  corner.Reset()
  MakeWindow()
end

handlers.AUCTION_HOUSE_SHOW = function()
  ahOpen = true
  visit = { spent = 0, bought = 0, posted = 0, at = GetTime() }
  sell.gap, sell.readyAt = POST_GAP, 0  -- a new visit starts with the short wait between posts
  wipe(search.queue)
  search.job, search.hold, ui.over, ui.clicked, ui.aimed, search.calm = nil, nil, nil, nil, nil, GetTime() + 4
  search.Tidy()
  corner.Reset()
  MakeAHButton()
  local d, why = Data()
  local shelf = corner.Shelf()
  local _, uncounted = ListCounts(d)
  ui.tab, ui.page, ui.auto, ui.rest, My.auctions = "sell", 1, true, 0, nil  -- sell first: that makes room, and gold
  PlaceWindow()
  frame:Show()
  if settings.news == 35 then  -- once, after 3.5 came
    settings.news = nil
    Print("New: on the Buy tab every line has its own Buy button, and a click on a line makes it the next one. And Itemdex remembers what it "
      .. "looked up: come back from your mailbox, and the prices are still there. (Scan bags and Scan list look everything up again.)")
  elseif settings.news == 5 then  -- once, after 3.2 came
    settings.news = nil
    Print("New: your price rule. 1 copper under the cheapest, and an X when that's under the average. Nobody else sells one? Then it "
      .. "asks more. Start at any line and press on: the next one is the one below, and the page stays. Each line shows the item level "
      .. "and how long you've had it, the Unsold tab lists what you've had the longest, and Tidy bags puts what's ready together.")
  elseif settings.news then  -- once, after 3.0 came
    settings.news = nil
    Print(("Now one button does it all, one thing per press: it sells what's ticked in your bags, then buys what sells fast. "
      .. "It keeps %s of your gold for deposits, and stops buying once you have %d things to sell (both buttons on the Buy "
      .. "tab). Give it a key: Options, Keybindings, AddOns, Itemdex."):format(Money(settings.keep), settings.limit))
  end
  if shelf and settings.cornernews ~= shelf.at then  -- a new one: once, and the first time what it is
    Print((settings.cornernews and "New corner: %s." or "The Corner tab is new, for the experiment you switched on: %s. It buys what's up of those under the "
      .. "usual price, and puts it up for double. Same button, one thing per press, and never more than " .. Money(shelf.purse) .. " in it."):format(shelf.name))
    settings.cornernews = shelf.at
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
      corner.Scan()
      if My.Stock() < settings.limit and not buy.scanned then ScanList(true) end  -- while you sell, it looks for what to buy
    end)
  end
  Refresh()
end

handlers.AUCTION_HOUSE_CLOSED = function()
  if not ahOpen then return end  -- the game can send this twice
  ahOpen = false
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
  buy.Clear()
  buy.scanned = false
  wipe(sell.rows)  -- bag contents change while you're away: another look next time (what it looked up stays: search.keys)
  wipe(sell.bagList)
  sell.scanned, sell.chosen, sell.last, sell.waits, sell.loose, sell.tidy = false, nil, nil, nil, nil, nil
  corner.Reset()
  My.TrackSoon()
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
  elseif totalPrice > My.Spare() then
    why = "the final price, " .. Money(totalPrice) .. ", is more gold than you can spend"
  end
  if why then
    pcall(AH.CancelCommoditiesPurchase)
    DropOffer(p.offer, "it costs more now")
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
  DropOffer(p.offer, "not for sale at that price any more")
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
  DropOffer(p.offer, "somebody was faster")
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
    if err ~= NOT_ENOUGH_MONEY and err ~= IS_BUSY then DropOffer(p.offer, "somebody was faster") end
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
handlers.MAIL_INBOX_UPDATE = function()
  ReadMail()
  My.TrackSoon()
end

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
  Reloaded()
  My.TrackSoon()
end
handlers.PLAYER_LOGOUT = function()  -- also on /reload: the last word before the file is written
  for _, save in ipairs({ SaveBags, My.Track, My.SaveGold, My.Journey, corner.Save }) do pcall(save) end  -- a slip in one mustn't cost the others
end

-- Your bank: only while it's open.
handlers.BANKFRAME_OPENED = function()
  My.banking = true
  My.TrackSoon()
end
handlers.BANKFRAME_CLOSED = function() My.banking = nil end
handlers.PLAYERBANKSLOTSCHANGED = function()
  My.ReadBank()
  My.TrackSoon()
end

handlers.BAG_UPDATE_DELAYED = function()
  SaveBags()
  My.ReadBank()
  My.TrackSoon()
  if not ahOpen then return end
  Revalidate()
  Refresh()
end

handlers.PLAYER_MONEY = function() Refresh() end

-- The game has looked something up it didn't know yet: the card again, if it's that.
handlers.TOOLTIP_DATA_UPDATE = function(id)
  if ui.asked or not (frame and frame:IsVisible() and ui.carded) or (id and ui.instance and id ~= ui.instance) then return end
  ui.asked = true
  C_Timer.After(0.3, function()
    ui.asked = nil
    wipe(ui.facts)
    ui.DrawCard(ui.carded)
  end)
end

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
  Print("  /itemdex scan - look everything up again, your shopping list and your bags (the Scan button)")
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
  Print(("  /itemdex sort %s - order the Sell list: ready (check marks first, then X's), waits (X's first), alone (what nobody else "
    .. "sells first), price or average (the highest first), old (what you've had the longest first), level (the highest item level "
    .. "first), name or bag (as your bags hold them) [ready] (the Sort button, or a click on a column's name)"):format(settings.sort))
  Print("  /itemdex tidy - put what's ready to sell together in your bags, then the X's (the Tidy bags button)")
  Print("  /itemdex unsold - what hasn't sold yet and how long you've had it (the Unsold tab; works anywhere)")
  Print("  /itemdex worth - what you're worth, and how it grows (the Wealth tab; works anywhere)")
  Print("  /itemdex corner - the Corner tab, an experiment you switch on in Itemdex Sync (/itemdex corner stop ends the one that's on)")
  Print("  On the Sell tab: |T" .. MARK_YES .. ":0|t Itemdex posts it at List today; |T" .. MARK_NO
    .. ":0|t it waits (hover the line to see why). Click any line, then press on: the next one is the line below, and the card under "
    .. "the list shows it. An X line goes up at its grey List today price. The box over the list ticks every line; the bag buttons "
    .. "under it show one bag.")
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
      ScanList(nil, true)
      if not sell.state then ScanBags(true) end
    end
  elseif cmd == "keep" then
    Setting("keep", value, "Itemdex keeps %s of your gold for deposits, and buys with the rest.", 10000)
  elseif cmd == "limit" then
    Setting("limit", value, "Itemdex stops buying once you have %s things to sell.")
  elseif cmd == "patient" and (value == "on" or value == "off") then
    settings.patient = value == "on"
    Print(settings.patient and "Patient: holds out for more than the average, and holds back what others sell near it. Bags fill up faster."
      or "Your price rule: 1 copper under the cheapest, an X when that's under the average, and more when nobody else sells one.")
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
    ui.SortBy(value)
    Print("The Sell list " .. ({ bag = "follows your bags.", ready = "shows what's ready to post first.", waits = "shows the X's first.",
      alone = "shows what nobody else sells first.", price = "shows the highest price first.", average = "shows the highest average first.",
      old = "shows what you've had the longest first.", level = "shows the highest item level first.", name = "goes from A to Z." })[value])
  elseif cmd == "tidy" then
    if ahOpen then My.Tidy() else Print("Open the auction house first: Itemdex needs the prices to know what's ready.") end
  elseif cmd == "unsold" then
    if not frame:IsShown() then Toggle() end
    w.tabs.held:GetScript("OnClick")()
  elseif cmd == "worth" or cmd == "wealth" then
    if not frame:IsShown() then Toggle() end
    w.tabs.worth:GetScript("OnClick")()
  elseif cmd == "corner" and value == "stop" then
    if corner.Now() and not (sell.state or buy.state) then
      corner.Check(true)
      if ahOpen then ScanBags() end
    else
      Print("No corner is on. It's an experiment: switch it on or off in Itemdex Sync, under Options.")
    end
  elseif cmd == "corner" then
    if corner.Shelf() then
      if not frame:IsShown() then Toggle() end
      w.tabs.corner:GetScript("OnClick")()
    else
      Print("There's no corner now. It's an experiment: switch it on in Itemdex Sync, under Options, wait for the next prices, then type /reload.")
    end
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
