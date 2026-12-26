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
-- What it asks (FastPrice): 1c under the cheapest other seller of the very same thing. When that one asks less than it
-- sells for on average, Itemdex holds it back (an X) until it's worth selling. Nobody else sells one? Then it's
-- scarce, and goes up for double what it's worth (My.Judge), or half more over level 40 and for what has no suffix; for what
-- it's worth once it came back unsold. Never under what a vendor pays. What a vendor pays nearly as much for as it would go up
-- for goes to a vendor (it says so, there too). The row under the card is for your own price (My.Own): a box to type it, and buttons for 1c under the
-- lowest, its average, 10% less and 10% more. Every auction is noted down with what its price was based on (RecordPost): the
-- website's Your bags page works out from that whether this works.
-- The Don't touch list is what you carry for yourself (My.Leaves): food, oils and reagents from the start, and whatever you right-click
-- or drop on it. Itemdex doesn't sell that, and doesn't move it.
-- The Bank tab opens at your bank (My.bank): one click puts everything else away, so your bags have room for your mail, one takes out what
-- sells now, one takes it all out. What's in there is remembered, and its prices are looked at along with those of your bags.
-- You can start at any line and press on: the next one is the line under it (NextRow), and the card under the list shows it.
-- The Buy tab: every line has a Buy button of its own (buy.Now), a click on a line makes it the next one (buy.Clicked), and a double
-- click looks for it in the auction house's own window (ui.LookFor). What was looked up is remembered until a /reload, for an hour at
-- most (search.Remember): it shows at once when you come back, and what's over ten minutes old is checked again quietly (search.Ahead).
-- The website's list is up to an hour old, and most of what's cheap is gone within five minutes. So while that tab is open, Itemdex also looks
-- through all weapons and armor by itself (`live`): what's cheap by the website's rule goes on the list as well, marked "found live". And it goes
-- on like that, round after round: what comes in from then on goes on top, and an alarm rings (one of the game's own sounds, live.Alarm).
-- The Auctions tab lists what you have up, and whether somebody asks less for it (`auctions`): those on top, in red. Its Cancel button takes one
-- down, with a second click, as each of those is a click of yours, too.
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
local WIDTH, HEIGHT = 520, 692    -- at first: 12 lines a page, next to the auction house on a 1365 x 768 screen
local MIN_HEIGHT = 542            -- the smallest it gets (7 lines); drag its corner for more lines a page
local MAX_WIDTH, MAX_HEIGHT = 900, 1600
local ROW_H, ROW_TOP = 30, -104
local CARD = 62                   -- the next thing's card, as high as this
local BOTTOM = 166 + CARD         -- under the list: the page and bag buttons, that card, its price, what's next, Buy/Post, the message
local DEFAULTS = { high = 150, band = 10, undercut = 1, duration = 3, autoscan = true, gear = false, sort = "ready",
                   patient = false, keep = 30000, limit = 40, live = true,  -- keep: copper; limit: things to sell at once; duration 3: 24 h
                   alarm = "horn" }  -- which sound (live.sounds), or "off"
local LIMITS = { high = { 101, 500 }, band = { 0, 100 }, undercut = { 1, 10000 }, keep = { 0, 10 ^ 9 }, limit = { 1, 500 } }
local FAST = { scarce = 1.5,         -- nobody else sells one: ask this much of what it's worth. Never more, whoever is up
               rare = 2, young = 40, -- a green with a suffix up to this level: that much of it
               lean = 0.75, reach = 10,  -- what a green is worth (My.Judge): of two prices the cheaper one weighs this much, and
                                     -- the same suffix counts this many levels down and up
               gear = 0.75, plain = 0.9,  -- too few sold last week for an average: about this much of what it's worth
                                     -- (gear with a suffix, everything else)
               stacks = 0.9,         -- the cheapest of what stacks is a hair under its average most of the time: an X
                                     -- only when it's under this much of it
               near = 0.95,          -- the same for gear that sold often enough last week to know its average
               tries = 3, days = 3,  -- less than you paid is an X too, until it came back this often, or you've had it
                                     -- for this many days
               grace = 3 * 86400,    -- what left your bags unexplained is forgotten after so many seconds (My.Track)
               better = 1.2, rest = 2 * 86400,  -- a check mark you left unsold waits in your bank until it brings this much
                                     -- more, or for so many seconds (My.bank)
               vendor = 0.6, slow = 0.5, sure = 0.7, stack = 0.8,  -- a vendor who pays this much of what it's worth is the better
                                     -- deal: for gear, for gear that sells less than once a day while others have one up, for a
                                     -- green that sold often enough last week to know what for, for what stacks. But while the
                                     -- cheapest is at its average or over it, only from `vendor` of the price gear goes up for on
               most = 10, goods = 50,  -- with too few sold to know a price, a thing counts for so many times what a vendor
                                     -- pays at most, in what you're worth: gear, everything else (My.Value)
               pause = 1.5,          -- seconds the button rests when it goes from selling to buying, or back
               keys = 50, asks = 4,  -- so many things' cheapest in one question (search.Sums): over 100 the game hangs up on you.
                                     -- And the seconds it has to answer that
               keeps = { 0, 1, 3, 5, 10, 20, 50, 100 },           -- the Keep button's choices, in gold
               limits = { 10, 20, 30, 40, 60, 80, 100, 150 } }    -- the Limit button's
local My = { version = "4.0.0", judged = {} }  -- what you have: gold to spend, things to sell already (helpers). (The version: as in the .toc)
local WAIT = 10                   -- seconds to wait for the auction house to answer
local STALE = 600                 -- a sell price older than this is checked again before posting
local MORE_PAGES = 3              -- extra pages of results to ask for when an item is busy
local QUOTE_JUMP = 1.05           -- like the game's own buy dialog: refuse a final price 5% over the preview
local SELL_CLASSES = { [0] = true, [7] = true }  -- consumables and trade goods are ticked to sell by default
local LOG_MAX = 1000
local COST_DAYS = 30               -- what Itemdex paid for an item in this many days: never post under it
local LEDGER_DAYS = 30             -- your auctions (posted, sold, back) are kept this long, for the website
local MAIL_DAYS = 30               -- the auction house's mail stays this long: when it came, from its days left
local POST_GAP = 0.25              -- seconds Post waits after each post. (Until 3.5 it was 2: what was refused back then was
                                   -- mostly a post while a search was on its way, and searches step aside now: My.PressDue)
local POST_BACKOFF = 30            -- after a refusal it waits longer (Refused), up to this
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
local SORTS = { ready = true, waits = true, alone = true, price = true, average = true, sells = true, old = true, level = true,
                name = true, suffix = true, bag = true }  -- the Sell list's orders (the Sort button, a click on a column's name, /itemdex sort)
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
local NOT_FOUND = (Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.ItemNotFound) or 4

local settings                    -- ItemdexSettings: the game saves it on /reload and logout
local ahOpen = false
local ui = { tab = "buy", page = 1, message = "", rows = 8, glows = {} }
local visit = { spent = 0, bought = 0, posted = 0 }       -- this visit to the auction house
local buy = { offers = {}, notes = {}, todo = {}, looked = {}, skipped = {}, total = 0, done = 0, unsold = {} } -- state, pending, recent, token
-- (and what your clicks picked: chosen, the line; on, where it goes on after it; want, one still being looked up)
local sell = { rows = {}, scanned = false, gap = POST_GAP, readyAt = 0, bagList = {}, own = {} } -- state, pending, token, chosen
local corner = { rows = {}, offers = {}, books = {}, seen = {}, skipped = {}, -- cornering a suffix (helpers). looking, lookedAt, token
                 every = 60, life = 5 * 86400, pages = 12, steps = 150 }      -- a look a minute; five days; what one look may take
local auctions = { list = {}, asked = {}, tries = {} }    -- what you have up, and how it stands among the others'. readAt, going, sure, chosen, token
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
My.Cut = Cut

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

-- How many of a thing go in one stack.
function My.StackOf(itemID)
  return tonumber((select(8, C_Item.GetItemInfo(itemID)))) or 1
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

-- A thing's suffix as you read it ("of the Tiger"), or nil. By its name when the data doesn't have that one.
function My.SuffixText(itemID, link)
  local suffix = SuffixOf(link)
  if suffix then return ItemdexData.suffixes[suffix] end
  local name, base = LinkName(link), C_Item.GetItemNameByID(itemID)
  if name and base and base ~= "" and #name > #base and name:sub(1, #base) == base then return strtrim(name:sub(#base + 1)) end
  return nil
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
  if not entry.live then units = units - (settings.got[GotKey(entry)] or 0) end  -- (those come and go: it's whether you have one)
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
    if not a.outside and not a.expired and not a.canceled and not a.down and (tonumber(a.sold) or 0) < (tonumber(a.qty) or 1)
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

-- Which line of the record is about which of your auctions (auctions.list): m.a. By the number the auction house gave it, else by what it is, for
-- how much and how many: the number is noted then. What you put up in the game's own window is in no line.
function My.Match(list)
  local by, left, now = {}, {}, time()
  for _, a in ipairs(Ledger().list) do
    if a.auction then
      by[a.auction] = a
    elseif not a.outside and not a.expired and not a.canceled and not a.down and now < (tonumber(a.t) or 0) + (tonumber(a.hours) or 24) * 3600 + 60 then
      left[#left + 1] = a
    end
  end
  for _, m in ipairs(list) do
    m.a = by[m.id]
    for i, a in ipairs(m.a and {} or left) do
      if a.id == m.itemID and a.each == m.each and (a.qty or 1) == m.qty and (not m.link or My.KeyOf(a) == m.book) then
        m.a, a.auction = a, m.id
        table.remove(left, i)
        break
      end
    end
    local a = m.a
    if a and not m.link and type(a.link) == "string" then
      m.link, m.suffix, m.book = a.link, SuffixOf(a.link), Key(m.itemID, SuffixOf(a.link))
    end
    if a and not m.ends and not m.sold and tonumber(a.t) then m.ends = GetTime() + a.t + (tonumber(a.hours) or 24) * 3600 - now end
  end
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

-- The Don't touch list: what Itemdex leaves alone. It doesn't sell it, and doesn't move it to your bank or out of it. On it is what you put
-- there yourself (settings.leave: its key, and its link), and these kinds of things, as you carry those for yourself. A kind can be
-- taken off the list (settings.kinds), and so can one thing of it (then it's ticked for sale: settings.sell). What Itemdex bought to
-- sell on isn't yours to eat, so a kind doesn't mean that.
My.KEPT = {
  { key = "food", name = "Food, drink and bandages", item = 8950, has = function(_, class, sub) return class == 0 and (sub == 5 or sub == 7) end },
  { key = "oils", name = "Wizard and mana oils", item = 20744, has = function(id) return id >= 20744 and id <= 20750 or id == 23123 end },
  { key = "reagents", name = "Reagents: runes, powders, candles...", item = 17031, has = function(_, class, sub) return class == 5 or class == 15 and sub == 1 end },
  { key = "tools", name = "Tools, fishing poles and ammo", item = 2901, has = function(id, class, sub)
    return class == 6 or class == 2 and (sub == 14 or sub == 20) or id == 4471 end },
}
function My.Kind(itemID)
  local class, sub = select(6, C_Item.GetItemInfoInstant(itemID))
  for _, k in ipairs(My.KEPT) do
    if k.has(itemID, class, sub) then return k end
  end
  return nil
end

-- Is it on that list? "you": you put it there. Else the kind (of My.KEPT) that has it, or nil.
function My.Leaves(key, itemID)
  if settings.leave[key] then return "you" end
  local kind = My.Kind(itemID)
  if kind and settings.kinds[kind.key] ~= false and settings.sell[key] ~= true and not My.Paid(key) then return kind end
  return nil
end

-- The website's word on an item (Data.lua): its usual price, and how many sell a day (My.Pace). The average is what
-- the middle one sold for: bargains go first, so it sits lower.
function My.Worth(itemID, suffix)
  local d = Data()
  return tonumber(type(d.worth) == "table" and d.worth[Key(itemID, suffix)]) or Average(itemID, suffix)
end

-- Of two prices for about the same thing the cheaper one says more: it gets three quarters of the weight.
function My.Lean(a, b)
  if not (a and b) then return a or b end
  return math.min(a, b) ^ FAST.lean * math.max(a, b) ^ (1 - FAST.lean)
end

-- What a thing is worth, by all that's known: `own`, its usual price (or that of gear with the same stats: `like`), and for a green
-- with a suffix `sold`, what the middle one of last week's sales went for, when there were enough. Those say it best: at that
-- price 5 to 8 in 10 sold within a day, whatever else its price or the levels around it said (3,098 greens that went up with
-- three sales or more before). Without them it's `own` and what the same suffix goes for on the nearest level under it (`down`)
-- and over it (`up`), each a level and a price: { level =, price = }. Alone, its own price is a poor guide: most greens are
-- up one at a time, for whatever somebody hoped for. Tried on 88,422 greens that went up on the live Alliance house while nobody
-- else had one (17 to 23 December 2026): where its own price and the levels around it differ, what sold was near the cheaper
-- of the two. Weighed like that (My.Lean), the share sold falls evenly with the price asked, at any distance between them.
function My.Judge(row)
  local key = Key(row.itemID, row.suffix)
  if My.judged[key] then return My.judged[key] end
  local j = { own = My.Worth(row.itemID, row.suffix) }
  j.value = j.own
  if row.commodity or not row.suffix then return j end
  local avg, about = My.Avg(row.itemID, row.suffix)
  if avg and not about and Data().sales then  -- (files from before 3.2 don't say which prices are from sales)
    j.sold, j.value = avg, avg
    return j
  end
  if not j.own then
    local s = Similar(row)
    j.own = s and s.avg
    j.like = j.own ~= nil
  end
  local group, level = SimilarGroup(row)
  for _, levels in pairs(group or {}) do
    for l, c in pairs(type(levels) == "table" and levels or {}) do
      local price, far = type(c) == "table" and tonumber(c.avg), math.abs(l - level)
      if price and price > 0 and far > 0 and far <= FAST.reach then
        local side = l < level and "down" or "up"
        local x = j[side]
        if not x or far < math.abs(x.level - level) or l == x.level and price < x.price then j[side] = { level = l, price = price } end
      end
    end
  end
  j.value = My.Lean(j.own, My.Lean(j.down and j.down.price, j.up and j.up.price))
  if group then My.judged[key] = j end  -- (without one the game may not know the item yet)
  return j
end

-- Nobody else sells one: so many times what it's worth is what Itemdex asks.
function My.Times(row)
  local level = not row.commodity and row.suffix and select(5, C_Item.GetItemInfo(row.itemID))
  return level and level <= FAST.young and FAST.rare or FAST.scarce
end

-- How many sell a day on this auction house, by the website's count of the last 7 days. 0: none did. The second result: it can't
-- tell, as files from before 3.6 only say it from one a day on.
function My.Pace(itemID, suffix)
  local d = Data() or {}
  local n = tonumber(type(d.pace) == "table" and d.pace[Key(itemID, suffix)]) or 0
  return n, n <= 0 and not d.pace_all
end

-- 12345 as "12,345".
function My.Thousands(n)
  local s = ("%d"):format(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (s:gsub("^,", ""))
end

-- The same for a column: "35", "2.1", a grey "0". "<1": it can't tell. nil: there's no such count at all.
function My.PaceText(itemID, suffix)
  local n, blind = My.Pace(itemID, suffix)
  if blind then return type((Data() or {}).pace) == "table" and GREY .. "<1|r" or nil end
  if n <= 0 then return GREY .. "0|r" end
  return n >= 9.95 and My.Thousands(math.floor(n + 0.5)) or ("%.1f"):format(math.max(0.1, n))
end

-- And in words, for a tooltip: how long until the next one sells says more than 0.4 does.
function My.PaceWords(itemID, suffix)
  local n, blind = My.Pace(itemID, suffix)
  if blind then return type((Data() or {}).pace) == "table" and "less than one" or nil end
  if n <= 0 then return "none in the last 7 days" end
  if n >= 9.95 then return "about " .. My.Thousands(math.floor(n + 0.5)) end
  if n >= 0.95 then return ("about %.1f"):format(n) end
  local days = math.floor(1 / n + 0.5)
  return ("%.1f, so %s"):format(math.max(0.1, n), days <= 1 and "nearly one a day" or days == 7 and "one a week" or ("one every %d days"):format(days))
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

-- The same for a line of the Sell list, where an estimate goes by what the thing is worth (My.Judge), the levels around it and all.
function My.Middle(row)
  local avg, about = My.Avg(row.itemID, row.suffix)
  if row.suffix and not row.commodity and (about or not avg) then
    local value = My.Judge(row).value
    if value then return math.max(1, math.floor(value * FAST.gear)), true end
  end
  return avg, about
end

-- How long you've had what hasn't sold yet (settings.held, one list per character): for each thing, when its units
-- came, the oldest first. A unit counts while it's in your bags, up for sale, in your mailbox or in your bank. What sells is the
-- oldest one. What leaves any other way (a vendor, another character) is forgotten after FAST.grace,
-- unless it's back by then: so nothing that's read a moment too early or too late loses its date.
-- Each also notes what the auction house said of it last: low (the cheapest anyone else asked, 0: nobody had one up) and lowAt, ah (its key
-- there), and was (what it could have gone up at when you left it unsold) and wasAt: that's what your bank's list goes by (My.bank).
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

-- What your bags hold now, but for what's bound to you: so many of each thing.
function My.InBags()
  local have = {}
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID and c.hyperlink and not c.isBound then
        local key = Key(c.itemID, SuffixOf(c.hyperlink))
        have[key] = (have[key] or 0) + (c.stackCount or 1)
      end
    end
  end
  return have
end

-- When you leave the auction house, what's in your bags is noted down: what's more than that the next time is new, out of the mailbox, say
-- (My.New). You left before the Sell list had its prices? Then what was new still is.
function My.Leave()
  if type(ItemdexData) ~= "table" or type(ItemdexData.suffixes) ~= "table" then return end  -- (they tell one green from another)
  local l, now = My.HeldList(), My.InBags()
  if type(l.seen) == "table" and not sell.looked then
    for key, n in pairs(now) do now[key] = math.min(n, tonumber(l.seen[key]) or 0) end
  end
  l.seen = now
end

function My.New()
  local seen, left = My.HeldList().seen, {}
  if type(seen) ~= "table" then return end  -- the first visit
  for _, row in ipairs(sell.rows) do
    local had = left[row.key] or tonumber(seen[row.key]) or 0
    row.new = row.count > had or nil
    left[row.key] = math.max(0, had - row.count)
  end
end

-- "3 days", redder the longer it's been.
function My.HadFor(since)
  local hours = math.max(0, time() - since) / 3600
  local days = math.floor(hours / 24)
  local text = hours < 1 and "under 1 h" or days < 1 and (math.floor(hours) .. " h") or days == 1 and "1 day" or (days .. " days")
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
  local bank = settings.bank[Who()]  -- as you last saw it
  local before = l.first or type(bank) == "table" and not l.banked  -- what was there all along
  if type(bank) == "table" and type(bank.items) == "table" then
    l.banked = true
    for key, b in pairs(bank.items) do Add("bank", key, b.id, b.link, tonumber(b.n) or 1) end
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
      local left, ends = (tonumber(a.qty) or 1) - sold, a.down or t + (tonumber(a.hours) or 24) * 3600  -- (down: you canceled it)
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
      lots[#lots + 1] = { t = (l.first or before and h.bank) and My.Evidence(key) or now, n = h.n - known }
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
    e.id, e.link, e.n, e.bag, e.mail, e.up, e.over, e.ends, e.each, e.bank = h.id, h.link, h.n, h.bag, h.mail, h.up, h.over, h.ends, h.each, h.bank
    e.back, e.paid = back[key], paid[key]
    local vendor = My.VendorPays(h.id)
    if vendor > 0 then e.vendor = vendor end  -- kept: the game may not know the item right after you log in
    e.leave = My.Leaves(key, h.id) ~= nil or nil
    e.sale = (h.up or h.over or not e.leave and (h.mail or My.ForSale(key, h.id, SuffixOf(h.link), paid[key] ~= nil))) and true or nil  -- on the Unsold list, and the website's
  end
  for key, e in pairs(l.items) do
    if not have[key] then
      if type(e) ~= "table" or now - (tonumber(e.short) or now) > FAST.grace then
        l.items[key] = nil
      else
        e.short, e.n, e.bag, e.mail, e.up, e.over, e.ends, e.each, e.bank = e.short or now, 0, nil, nil, nil, nil, nil, nil, nil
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
    if sell.state or buy.state or My.bank.move then return My.TrackSoon() end
    My.ReadBank()
    My.Track()
    My.bank.Changed()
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
  if type(bank) == "table" and type(bank.items) == "table" and not held.banked then  -- (else it's among those already: My.Track)
    local t, a = My.Sum(bank.items)
    things, all = things + t, all + a
  end
  return gold, things, all, seen
end

-- Your bank's bags: the numbers of the game's own bank slots that are yours. (Not the bank all your characters share.)
function My.BankBags()
  local ok, tabs = pcall(function() return C_Bank.FetchPurchasedBankTabIDs(Enum.BankType and Enum.BankType.Character or 0) end)
  return ok and type(tabs) == "table" and tabs or {}
end

-- What the auction house calls a thing: { its ID, item level, its own number for the suffix }. nil: the game doesn't say.
function My.AHKey(loc)
  local ok, k = pcall(AH.GetItemKeyFromItem, loc)
  return ok and type(k) == "table" and k.itemID and { k.itemID, k.itemLevel or 0, k.itemSuffix or 0 } or nil
end

-- What others ask for a thing goes with it, wherever you put it (My.HeldList). low: nil, nobody has one up. at: GetTime.
function My.Saw(key, low, at, k)
  local e = My.HeldList().items[key]
  if type(e) ~= "table" then return end
  e.low, e.lowAt = low or 0, math.floor(time() - (GetTime() - at))
  if k then e.ah = { k.itemID, k.itemLevel or 0, k.itemSuffix or 0 } end
end

-- Your bank, while it's open: nobody can look into it from afar, so it counts as you last saw it. The first time, for the
-- time before as well: you had it all along. (Not the bank all your characters share: it isn't this one's.)
function My.ReadBank()
  if not My.banking or type(settings) ~= "table" then return end
  if type(ItemdexData) ~= "table" or type(ItemdexData.suffixes) ~= "table" then return end
  local items, slots, free, paid, old = {}, 0, 0, My.PaidFor(), settings.bank[Who()]
  for _, bag in ipairs(My.BankBags()) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      slots = slots + 1
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if not c then free = free + 1 end
      if c and c.itemID and c.hyperlink and not c.isBound then
        local key, vendor = Key(c.itemID, SuffixOf(c.hyperlink)), My.VendorPays(c.itemID)
        local e = items[key]
        if not e then
          local was = type(old) == "table" and type(old.items) == "table" and old.items[key]
          e = { id = c.itemID, link = c.hyperlink, n = 0, paid = paid[key], vendor = vendor > 0 and vendor or nil, ah = type(was) == "table" and was.ah or nil,
                stack = My.StackOf(c.itemID) > 1 or nil }
          items[key] = e
          if not e.ah then e.ah = My.AHKey(ItemLocation:CreateFromBagAndSlot(bag, slot)) end
        end
        e.n = e.n + (c.stackCount or 1)
      end
    end
  end
  if slots == 0 then return end  -- not here yet
  local first = type(old) ~= "table"
  settings.bank[Who()] = { t = time(), items = items, slots = slots, free = free }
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
      local ends = a.down or (tonumber(a.t) or 0) + (tonumber(a.hours) or 24) * 3600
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
-- price, what it's worth and its average, how many others were up and the cheapest of them, how many sell a day, how often it had
-- come back (row.note), what Itemdex paid for it, since when you had it, and the corner it's from, with which try it is. And the number
-- the auction house gave it. Returns that line.
function My.FoundLive(key)  -- (the last one of these that Itemdex bought: did it find that itself, not the website?)
  for i = #settings.log, 1, -1 do
    local e = settings.log[i]
    if e.kind == "buy" and e.key == key then return e.live end
  end
  return nil
end

function RecordPost(p)
  local d, row = Data(), p.row
  local n, list, paid, from = row.note or {}, Ledger().list, My.Paid(row.key), row.corner or corner.Of(row.key)
  local a = { t = time(), id = row.itemID, link = row.link, name = LinkName(row.link) or ItemName(row.itemID),
              qty = p.qty, each = p.price, hours = DurationHours(p.duration), deposit = p.deposit, auction = p.auction,
              house = d and d.house or nil, anyway = p.anyway or nil, rules = settings.rules,
              how = p.anyway and "anyway" or row.planned and "plan" or n.how or "patient", mine = n.mine,
              usual = n.usual or My.Worth(row.itemID, row.suffix), worth = n.worth, up = n.up, low = n.low, pace = n.pace,
              back = n.back, stack = row.commodity or nil, paid = paid and math.floor(paid + 0.5) or nil,
              key = row.key, avg = n.avg or My.Avg(row.itemID, row.suffix) or nil, had = My.Since(row.key),
              corner = from and from.at or nil, try = n.try, live = My.FoundLive(row.key) }
  list[#list + 1] = a
  wipe(corner.books)
  return a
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
-- canceled), one listed at exactly the price a sale brought, else the one posted first. "Canceled": one that Itemdex saw you
-- take down before the others; and those are the last ones it thinks of for any other mail. Or a new
-- line, for one posted some other way (the auction house's own Sell tab): that's yours too.
local function MailAuction(kind, name, count, total, when)
  local list, first, other = Ledger().list, nil, nil
  for _, a in ipairs(list) do
    if a.name == name and not a.expired and not a.canceled and (tonumber(a.sold) or 0) < (tonumber(a.qty) or 1) then
      if total and count and count > 0 and tonumber(a.each) and a.each * count == total then return a end
      if (a.down ~= nil) == (kind == "canceled") then first = first or a else other = other or a end
    end
  end
  if first or other then return first or other end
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
        local a = MailAuction(kind, name, count, total, came)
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

search = { queue = {}, job = nil, sending = false, retry = false, keys = {}, names = {}, keep = 3600, browses = 0, sent = {} }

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
    auctions.Heard(id, result, GetTime())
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
  return nil, info == nil or type(base) ~= "string"
end

-- The cheapest of each of these keys (FAST.keys at most) in one question, the way the game asks about your favorites: done(lines, at), a line
-- being { itemKey, minPrice, totalQuantity, containsOwnerItem }; done(nil) when that got nowhere, or not all of it came. What nobody sells isn't
-- in it. So that "nobody sells any of these" isn't the same as "that didn't work", something that's always up goes along (search.Common).
function search.Sums(keys, token, done)
  local job = { kind = "browse", token = token, results = {}, most = 10, wait = FAST.asks, quiet = true }
  job.done = function(lines, at) done(job.full and lines or nil, at) end
  job.send = function()
    job.results = {}
    AH.SearchForItemKeys(keys, BROWSE_SORTS)
  end
  job.read = function() return job.results end
  job.found = function() return false end
  search.Enqueue(job)
end

function search.Common()
  if search.common == nil then
    local d, most, item = Data(), 0, nil
    for key, sold in pairs(d and type(d.pace) == "table" and d.pace or {}) do
      local id = tonumber(key)
      if id and (tonumber(sold) or 0) > most and SELL_CLASSES[select(6, C_Item.GetItemInfoInstant(id)) or -1] then most, item = sold, id end
    end
    search.common = item and AH.MakeItemKey and AH.MakeItemKey(item) or false
  end
  return search.common or nil
end

-- Is what that one question says of a line as good as a look of its own? Only once it has proved itself: looked up right after,
-- so many of the same kind (nobody sells one or somebody does, with a suffix or without) had to say the same (settings.sums).
function search.Kind(row)
  return (row.rough.low and "low" or "none") .. (row.suffix and "Suffix" or "")
end

function search.Sure(row)
  local kind, s = search.Kind(row), settings.sums
  local right, wrong = tonumber(s[kind]) or 0, tonumber(s["not" .. kind]) or 0
  return right >= (row.rough.low and 5 or 3) and wrong * 10 <= right
end

-- One that's asked for already, but behind others: does it wait (search.Waits), and it goes next (search.Bump).
function search.Waits(id)
  for i = 2, #search.queue do
    local job = search.queue[i]
    if job.kind == "search" and search.ID(job.key) == id then return i end
  end
  return nil
end

function search.Bump(id)
  local i = search.Waits(id)
  if i then table.insert(search.queue, 1, table.remove(search.queue, i)) end
end

-- One more went out. When each did, for the last minute: the game allows a hundred a minute (live.Full).
function search.Count()
  local sent, now = search.sent, GetTime()
  sent[#sent + 1] = now
  while now - sent[1] >= 60 do table.remove(sent, 1) end
end

function Finish(job, result)
  if search.job ~= job then return end
  search.job, search.idle = nil, GetTime()
  search.took = (search.idle - (job.sentAt or search.idle)) / ((job.pages or 0) + 1)  -- seconds until it was answered, for a page of it
  ui.aheadAt = 1  -- nothing else to look up? Then on with search.Ahead at once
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
  C_Timer.After(job.wait or WAIT, function()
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

-- Is the auction house done with the last thing it was asked? Until it is, it turns down a post, and lets a search or a purchase wait.
function search.Ready()
  return not AH.IsThrottledMessageSystemReady or (AH.IsThrottledMessageSystemReady() and true or false)
end

-- Can a post go out now? Once it's done with the last thing, or when it has said it's busy for so long that the answer must have got lost.
function search.Free()
  if search.Ready() then
    search.busy = nil
    return true
  end
  search.busy = search.busy or GetTime()
  return GetTime() - search.busy > WAIT
end

-- Which one goes next: what the tab you're looking at waits for, in its order; then the rest.
local function Pick()
  -- you're looking at something in the auction house's own window (ui.LookFor): a search by name would take its list away
  local held, rest = GetTime() < (search.hold or 0), nil
  local here = ({ buy = buy.token, sell = sell.token, corner = corner.token, mine = auctions.token, bank = My.bank.token })[ui.tab]
  for i, job in ipairs(search.queue) do
    if not (held and job.kind == "browse") then
      if job.kind == "mine" or job.token == here then return i end
      rest = rest or i
    end
  end
  return rest
end

Next = function()
  if search.job or not ahOpen then return end
  for i = #search.queue, 1, -1 do
    if not search.queue[i].token.live then table.remove(search.queue, i) end
  end
  if not search.queue[1] then return end
  local at = Pick()
  local job = at and search.queue[at]
  -- a purchase or a post on its way gets its answer first, and so does an auction you take down
  local due = not job or buy.state == "quote" or buy.state == "buying" or sell.state == "posting" or auctions.going or My.PressDue()
  if due or not search.Ready() then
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
  job.got, job.pages, job.clobbered, job.awaitingMore, job.sentAt = false, 0, false, false, GetTime()
  search.Count()
  search.sending = true
  local ok, err = pcall(job.send)
  search.sending = false
  if not ok then
    if not job.quiet then Say("A search failed (" .. tostring(err) .. "). Skipping it.", true) end
    Finish(job, nil)
    return
  end
  Arm(job)
  if buy.careful then Refresh() end  -- Buy waits for this one
end

local function Enqueue(job)
  table.insert(search.queue, job.first and 1 or #search.queue + 1, job)
  Next()
end
search.Enqueue = Enqueue

-- What you have up, asked of the auction house (auctions.Arrived has the answer): like a search, it changes nothing.
function My.AskAuctions()
  if not AH.QueryOwnedAuctions or search.job and search.job.kind == "mine" then return end
  for _, job in ipairs(search.queue) do
    if job.kind == "mine" then return end
  end
  auctions.askedAt = GetTime()
  Enqueue({ kind = "mine", token = NewToken(nil), send = function() AH.QueryOwnedAuctions({}) end,
            read = function() return nil end, done = function() end })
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
  search.Count()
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
  if job.clobbered then  -- a page of the live look isn't asked for again: your own search stays where it is
    if job.live then return Finish(job, nil) end
    return Retry(job)
  end
  job.got = true
  job.whole = not added
  if added then
    for _, r in ipairs(added) do job.results[#job.results + 1] = r end
  else
    job.results = AH.GetBrowseResults() or {}
  end
  job.full = AH.HasFullBrowseResults()
  if job.found() or job.full or job.pages >= (job.most or MORE_PAGES) then return Finish(job, job.results) end
  job.pages = job.pages + 1
  search.Count()
  search.sending = true
  local ok = pcall(AH.RequestMoreBrowseResults)
  search.sending = false
  if not ok then Finish(job, job.results) end
end

-- A browse started elsewhere (the game's own window, another addon) replaces ours: send ours again.
local function ForeignBrowse()
  search.browses = search.browses + 1  -- the list of results is another one from here on: "more" of it would be more of that (buy.live)
  if search.sending then return end
  local job = search.job
  search.Count()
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
  if why then
    search.Gone(o)
    if o.id then buy.live.seen[o.id] = nil end  -- another one just like it is news again
    buy.live.Gone(buy.live.ID(o))
  end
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

-- Did it come in only just now, with the alarm (live.New)? Then it's on top for a moment: what's cheap goes fast.
function buy.New(o)
  return GetTime() - (o.entry.news or -math.huge) < buy.live.fresh
end

-- The next purchase: the line you clicked, else what just came in, else the first one in the list that can be bought now, from the line
-- below the last one you clicked and bought on down. A line you clicked is yours to buy with plenty to sell already, too, and so is what
-- just came in: units, cost and, when it can't be (0 units), why.
function NextOffer()
  if buy.want then return nil end  -- the one you clicked is still being looked up
  local n, from, new = #buy.offers, 1, nil
  for i, o in ipairs(buy.offers) do
    if o == buy.chosen then return o, Fit(o) end
    if o == buy.on then from = i end
    if not new and buy.New(o) and Fit(o) > 0 then new = o end
  end
  buy.chosen = nil
  if new then return new, Fit(new) end
  local full = My.Stock() >= settings.limit  -- plenty to sell already
  for k = 0, n - 1 do
    local o = buy.offers[(from + k - 1) % n + 1]
    local qty, total = Fit(o)
    if qty > 0 and not (full and not buy.live.Rang(o)) then return o, qty, total end
  end
  return nil
end

-- Has Itemdex seen it on this visit? Then a click on Buy buys it, however long ago that was: should somebody have been faster, the
-- auction house says so, and no gold goes. What it only remembers from an earlier visit gets one look first (search.Ahead).
function buy.Here(o)
  return (o.at or 0) >= (visit.at or 0)
end

-- Was it up a moment ago? Looked up this visit, and not long since. If not, it's looked up once more, quietly.
function buy.Fresh(o)
  return buy.Here(o) and GetTime() - (o.at or 0) <= STALE
end

-- Can a purchase go out now? Always: like the auction house's own window, Itemdex doesn't ask whether it's busy, the game sends it as
-- soon as it can. Unless it dropped one that way on this visit: from then on Buy waits until it's done with the last thing.
function buy.Ready()
  return not buy.careful or search.Ready()
end

-- Half a second after each click the next one counts: so a double click buys one thing, and pays no price you haven't read.
function buy.Rest()
  buy.rest = GetTime() + 0.5
  C_Timer.After(0.51, function() Refresh() end)
end

function buy.Resting()
  return GetTime() < (buy.rest or 0)
end

-- What's left for you of a line: what it sells for, less the auction house's share and what it costs.
function buy.Makes(entry, units, cost)
  local sells = tonumber(entry.sells)
  return sells and sells > 0 and sells * units * (1 - My.Cut(Data())) - cost or nil
end

function buy.MakesText(makes)
  return (makes >= 0 and GREEN .. "+" or RED .. "-") .. Money(My.Round(math.abs(makes))) .. "|r"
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
      o.score, o.new = gain / (o.total / gold + 1 / room), buy.New(o)
    end
    table.sort(buy.offers, function(a, b)
      if a.new ~= b.new then return a.new end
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

-- What was just looked up takes its place in the list. Not under your mouse, though: then it waits at the end until your mouse is gone
-- (QuoteTick). Once you've picked a line, the others stay where they are: only what came in with the alarm goes on top.
function buy.Order()
  buy.mixed = ui.over ~= nil or nil
  if buy.mixed then return end
  if not buy.byHand then return SortOffers() end
  local top, rest = {}, {}
  for _, o in ipairs(buy.offers) do
    local list = buy.New(o) and top or rest
    list[#list + 1] = o
  end
  for i, o in ipairs(top) do buy.offers[i] = o end
  for i, o in ipairs(rest) do buy.offers[#top + i] = o end
end

-- What to buy for one list entry from one search (of an auction house key, `at` that time): commodities as one purchase of the
-- cheapest units at or under the max price, other items auction by auction.
local function Plan(entry, offers, st, key, at)
  local out = {}
  if not offers then return out end
  if entry.live then buy.live.Price(entry, offers) end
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
  if st.skipped then return "skipped: click to bring it back" end
  if entry.live then return nil end  -- (what it found itself just goes)
  if st.missing then return st.missing end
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
  if buy.live.Cheapest(entry) then return end
  buy.live.Forget(entry)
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
-- (`again`: anew), and what of those to buy: done(st, offers) once all of it is in. st.at: since when it's known. What the live look
-- found has its key.
local function LookUp(entry, token, names, again, done)
  local st, out = { pending = 1, planned = 0, units = 0 }, {}
  local function Part(answer, at)
    if not answer then st.missing = "no answer from the auction house (click Scan list to try again)" end
    st.at = math.min(st.at or at, at)
    st.pending = st.pending - 1
    if st.pending == 0 then done(st, out) end
  end
  local function Keys(results, since)
    local seen = {}
    for _, r in ipairs(results or {}) do
      local k = r.itemKey
      if type(k) == "table" and k.itemID == entry.item then
        local id = search.ID(k)
        if not seen[id] and not OtherSuffix(entry, k) then
          seen[id] = true
          st.pending = st.pending + 1
          Search(k, token, { enough = BuyEnough(entry), again = again, first = true }, function(offers, at)  -- (this thing, then the next)
            for _, o in ipairs(Plan(entry, offers, st, k, at)) do out[#out + 1] = o end
            Part(offers, at)
          end)
        end
      end
    end
    Part(results, next(seen) and math.huge or since)  -- (its auctions tell how old it is; with none, the list of keys does)
  end
  if entry.where then return Keys({ { itemKey = entry.where } }, GetTime()) end
  Browse(C_Item.GetItemNameByID(entry.item) or ((entry.base or "") ~= "" and entry.base) or entry.name, entry.item, token, Keys, names)
end

local function ScanEntry(entry, token, again)
  LookUp(entry, token, again, again, function(st, offers)
    for _, o in ipairs(offers) do buy.offers[#buy.offers + 1] = o end
    buy.Order()
    buy.todo[entry], buy.looked[entry] = nil, st.at
    buy.Note(entry, st.planned == 0 and NoneText(entry, st) or nil)
    if st.planned == 0 then buy.live.Forget(entry) end
    buy.from = math.min(buy.from or st.at, st.at)  -- how old what it remembers is, at the most
    buy.done = buy.done + 1
    if buy.want == entry then Found(entry) end
    if buy.done >= buy.total then ScanFinished() end
  end)
end

-- What a second look at an entry found (`id`: under that key of it only), in the place of what was known. The line you clicked stays
-- the next one while it's still there. Is something else next now, or for another price? The big button rests a moment.
function buy.Put(entry, id, look)
  local st, place, chosen, on, had, low = { planned = 0, units = 0 }, nil, nil, nil, {}, buy.live.Cheapest(entry)
  local was, _, cost = NextOffer()
  for i = #buy.offers, 1, -1 do
    local x = buy.offers[i]
    if x.entry == entry and (not id or x.id == id) then
      place, chosen, on, had[buy.live.ID(x)] = i, x == buy.chosen and x or chosen, on or x == buy.on, true
      table.remove(buy.offers, i)
    elseif x.entry == entry then
      st.units = st.units + x.qty
    end
  end
  local new, still, cheaper
  new, st = look(st)
  local is = {}
  for i, x in ipairs(new) do
    is[buy.live.ID(x)] = true
    table.insert(buy.offers, place and place + i - 1 or #buy.offers + 1, x)
    if chosen and (x.commodity or x.auctionID == chosen.auctionID) then still = x end
    if chosen and not cheaper and not had[buy.live.ID(x)] and x.total <= chosen.total then cheaper = x end
  end
  for one in pairs(had) do
    if not is[one] then buy.live.Gone(one) end
  end
  if cheaper and not still then  -- one came up for less (or as much) since: then that's the one
    still = cheaper
    if cheaper.total < chosen.total then Say("There's a cheaper " .. OfferName(cheaper) .. " now, for " .. Money(cheaper.total) .. ".", true) end
  end
  if chosen then
    buy.chosen, buy.on = still, not still and buy.offers[place] or nil
    if not still then
      Say(entry.rival and chosen.auctionID == entry.first and (OfferName(chosen) .. " isn't worth it any more: somebody else asks " .. Money(entry.rival) .. " by now.") or OfferName(chosen)
        .. " is gone: somebody was faster." .. (new[1] and (" There's another one, for " .. Money(new[1].total) .. ".") or ""), true)
      ui.follow = true
    end
  elseif on then
    buy.on = buy.offers[place]
  end
  if not place and new[1] then buy.Order() end  -- there was none: it takes its place in the list
  buy.Note(entry, st.units == 0 and NoneText(entry, st) or nil)
  if st.units == 0 then buy.live.Forget(entry) end
  local first = new[1]
  local rang = first and not had[buy.live.ID(first)] and not (low and low <= first.price) and buy.live.New(first)
  local now, _, costs = NextOffer()
  if ui.tab == "buy" and (was or now) and (not (was and now) or costs ~= cost or (now.auctionID or now.entry) ~= (was.auctionID or was.entry)) then
    if rang then ui.Rest("Just in!", 0.8) else ui.Rest("Look: it changed") end  -- (somebody else may be after that one, too)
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

-- Of what your list still wants, what was looked up the longest ago, when that's a while: a cheap one may have come up since. On watch that's sooner.
function buy.Old()
  if ui.tab ~= "buy" and My.Stock() >= settings.limit then return nil end
  local entry, at
  local x = ui.tab == "buy" and buy.live.Watching() and buy.live.On()  -- (weapons and armor it sees each round anyway)
  for e, t in pairs(buy.looked) do
    if (search.Old(t) or x and GetTime() - t > buy.live.turn) and (not at or t < at) and not buy.todo[e] and not (x and x.items[e.item]) and Wanted(e) > 0 then
      entry, at = e, t
    end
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

-- What's to be looked at again before it's bought (search.Ahead). On the Buy tab what you see but can't buy yet comes first: the line
-- under your mouse, then the lines shown, from the top. After that the next one, and the two after it, when that's a while ago. The
-- second result: it can't wait. (Still selling? Then nothing here is that urgent.)
function buy.Due()
  local here, n = ui.tab == "buy", #buy.offers
  local function Waits(o)
    return o and not o.checking and not buy.Here(o) and Fit(o) > 0
  end
  if here then
    local over = ui.over and ui.over.offer
    if Waits(over) then return over, true end
    for r = 1, ui.rows do
      local row = w.rows and w.rows[r]
      if row and row:IsShown() and Waits(row.offer) then return row.offer, true end
    end
  end
  if n == 0 or not here and My.Stock() >= settings.limit then return nil end
  local o, from, seen = NextOffer(), 1, 0
  for i, x in ipairs(buy.offers) do
    if x == o then from = i end
  end
  for k = 0, n - 1 do
    local x = buy.offers[(from + k - 1) % n + 1]
    if Fit(x) > 0 and not x.checking then
      if not buy.Fresh(x) then return x, here and not buy.Here(x) end
      seen = seen + 1
      if seen >= 3 then break end
    end
  end
  for _, x in ipairs(here and buy.offers or {}) do  -- the other pages
    if Waits(x) then return x, false end
  end
  return nil
end

-- The live look. The website's list is as old as its last snapshot, an hour at most, and most of what's cheap is gone within five minutes. So on
-- the Buy tab Itemdex looks for itself, too: through all weapons and armor that are up, one page of results at a time. What each is worth
-- paying for comes with the prices (Data.lua's live), by the same rule as that list. The levels with the most to gain go first, and of those the
-- cheapest things first, until they cost more than any of them is worth: about 55 pages, a minute or so. What may be worth it gets a look at its
-- auctions right away, and what is goes on the list like the rest.
-- And so it goes on, round after round, as long as the tab is open: that's the watch. What comes in from then on is news: it goes on top of the
-- list, it's what the big button buys next, and the alarm rings (live.New). Measured on 25 December 2026: about three good ones come up every
-- minute, and 5 in 6 are gone five minutes later. Nonstop rounds see more than twice as many as a look every five minutes.
-- It doesn't get in anybody's way. Every player gets so many searches a minute from the auction house (a hundred, it's said); the watch takes 60 at
-- most, so there's always room for yours, and asks less often as soon as the answers come slowly (live.Pace).
-- (It only looks. What's bought, you click.)
local live = { found = {}, seen = {}, from = 1, rounds = 0,  -- found: key -> its line's entry; seen: what was looked at, and wasn't worth it
               told = {}, where = {},     -- what it rang for (live.ID); the levels that things on the list were seen in
               every = 2, rest = 120,     -- seconds from the end of one round to the next one, and after one that got no answer
               recent = 300,              -- was the last round less than that ago (seconds)? Then the watch goes on, without another first look
               turn = 180, breath = 7,    -- what else is on your list gets a look every so many seconds, one thing each so many (search.Ahead)
               pause = 0.6, pages = 120,  -- seconds from an answer to the next page; pages in one round, at most
               rush = 80, rate = 60,      -- searches a minute, at most: in the first look, and on watch
               slow = 2.5, brake = 0,     -- an answer that takes longer (seconds) is slow; what that adds to the pause now
               looks = 200, keep = 1800,  -- so many things' auctions in one round, at most; seconds until it looks at the same ones again
               best = 20000, fresh = 120, -- with plenty to sell the alarm rings for what leaves you that much (copper); so long (s) it stays on top
               old = 48 * 3600 }          -- it needs prices no older than that
buy.live = live

-- What it goes by, if it looks at all: only for the automatic list, as it goes by that one's rule.
function live.On()
  local d = Data()
  local x = settings.live and d and d.live
  if type(x) ~= "table" or type(x.items) ~= "table" or type(x.parts) ~= "table" or type(d.suffixes) ~= "table" then return nil end
  return Picked(d).auto and time() - (tonumber(d.listed) or d.generated) < live.old and x or nil
end

function live.Spend()
  return math.min(My.Spare(), Left())
end

-- Does it go on by itself, round after round, whenever you're on the Buy tab?
function live.Watches()
  return ahOpen and settings.autoscan and live.On() ~= nil and live.Spend() > 0
end

-- Is it on watch right now, past the first look? What comes in is news then.
function live.Watching()
  return ui.tab == "buy" and live.rounds > 0 and live.Watches()
end

-- What one must leave you for the alarm to ring (copper). With nothing to sell that's what the website's list asks for, too. The more you have to
-- sell already, the pickier it gets, up to 2 gold at your limit: there's only so much you can sell at once.
function live.Least(x)
  local full = math.min(1, My.Stock() / math.max(1, settings.limit))
  return math.floor((x.gain + math.max(0, live.best - x.gain) * full) / 100 + 0.5) * 100
end

-- What an offer leaves you, by the rule that found it.
function live.Gain(o)
  return (tonumber(o.entry.gain) or 0) * o.qty / math.max(1, tonumber(o.entry.units) or 1)
end

-- What the alarm knows an offer by: its auction, or the thing itself when it's one that stacks.
function live.ID(o)
  return o.auctionID or o.entry.key
end

-- What one is worth paying for while the next cheapest one is up for `rival` (nil: nobody else has one), what it sells for then, and what that
-- leaves of it (buying.live has the rule). nil: it isn't worth having at any price. t: what the website says of it; least: what it must leave you.
function live.Worth(t, rival, least)
  local x, net, usual, chance = Data().live, t[1], t[2], t[3]
  if rival and rival < t[4] then return nil end
  local sells = rival and math.min(usual, rival - 1) or usual
  net = net - (1 - My.Cut(Data())) * (1 - (1 - chance) ^ x.tries) * (usual - sells)
  local most = math.floor(math.min(net / (1 + x.back), net - (least or x.gain)))
  return most > 0 and most or nil, sells, net
end

-- The same for one of its lines, by what's up now: its most to pay, 0 when it isn't worth it. Gives the cheapest one back when it is.
function live.Price(entry, offers)
  local d, first, rival = Data(), nil, nil
  local t = d and type(d.live) == "table" and d.live.items[entry.item]
  t = t and t[entry.suffix or 0]
  entry.max, entry.first, entry.rival = 0, nil, nil
  for _, o in ipairs(t and offers or {}) do
    if o.others > 0 and o.suffix == entry.suffix then
      if first then rival = o.price break end
      first = o
    end
  end
  if not first then return nil end
  local most, sells, net = live.Worth(t, rival, entry.least)
  entry.usual, entry.sells, entry.chance, entry.first, entry.rival = t[2], sells or t[2], t[3], first.auctionID, rival
  if not most or first.price > most then return nil end
  entry.max, entry.gain = most, math.floor(net - first.price)
  return first
end

-- The cheapest one of an entry that's on the list to buy (nil: none is).
function live.Cheapest(entry)
  local low
  for _, o in ipairs(buy.offers) do
    if o.entry == entry and (not low or o.price < low) then low = o.price end
  end
  return low
end

function live.Forget(entry)
  if entry.live and live.found[entry.key] == entry and not live.Cheapest(entry) then live.found[entry.key] = nil end
end

-- Would it be news, at that price? Not when it's on the list for that already, when you have one unsold, or when Itemdex is to leave it alone.
function live.News(key, entry, item, suffix, price)
  if settings.leave[key] or corner.Has(key) then return false end
  if entry then
    local low = live.Cheapest(entry)
    return Wanted(entry) > 0 and not (low and low <= price)
  end
  local base = C_Item.GetItemNameByID(item)
  return Unsold({ item = item, suffix = suffix, name = base and (suffix and base .. " " .. Data().suffixes[suffix] or base) or false }) < 1
end

-- What a line of results said when its auctions were looked at: while it says the same, there's nothing new.
function live.What(r)
  return tostring(r.minPrice) .. ":" .. tostring(r.totalQuantity)
end

-- Is a line of results worth a look at its auctions? The second result: its suffix isn't known, so only they can tell.
function live.Judge(look, r)
  local k, price = r.itemKey, tonumber(r.minPrice) or 0
  local t, seen = look.items[tonumber(k.itemID)], live.seen[search.ID(k)]
  if not t or price <= 0 or price > look.spend then return false end
  if seen and seen.what == live.What(r) and seen.least <= look.least and GetTime() - seen.at < live.keep then return false end
  local name = not t[0] and search.Suffix(k) or nil
  if name and not look.names[name] then name = nil end  -- (the game speaks another language than the website)
  for suffix, one in pairs(t) do
    if suffix == 0 or not name or Data().suffixes[suffix] == name then
      suffix = suffix ~= 0 and suffix or nil
      local key = Key(k.itemID, suffix)
      local entry = look.list[key] or live.found[key]
      local most = entry and not entry.live and entry.max or live.Worth(one, nil, look.least) or 0
      if price <= most and live.News(key, entry, k.itemID, suffix, price) then return true, not (t[0] or name) end
    end
  end
  return false
end

-- The next one to look at. The game has a number for each suffix: one whose number isn't known yet is looked at for all of that number, and
-- the others wait for what its auctions say.
function live.Pick(look)
  local i = 1
  while look.lines[i] do
    local r = look.lines[i]
    local yes, unsure = live.Judge(look, r)
    local number = unsure and tonumber(r.itemKey.itemSuffix) or 0
    if yes and AH.GetItemKeyInfo and not AH.GetItemKeyInfo(r.itemKey) and (r.tries or 0) < 4 then  -- the game is looking it up: a moment
      r.tries, i = (r.tries or 0) + 1, i + 1
    else
      table.remove(look.lines, i)
      if yes and (look.asked[number] or 0) < 3 then
        if number ~= 0 then look.asked[number] = (look.asked[number] or 0) + 1 end
        return r
      end
    end
  end
  return nil
end

-- What the auctions of one say: is the cheapest worth buying? Then it takes its place in the list.
function live.Take(look, k, suffix, offers, at)
  local key, id = Key(k.itemID, suffix), search.ID(k)
  local entry = look.list[key] or live.found[key]
  if settings.leave[key] or corner.Has(key) then return end
  local had = entry and live.Cheapest(entry)
  if not entry then
    live.count = (live.count or 0) + 1
    entry = { live = true, key = key, item = k.itemID, suffix = suffix, units = 1, hold = 1, index = 1000 + live.count, where = k }
  end
  if entry.live then
    entry.least = math.min(entry.least or look.least, look.least)
    local first = live.Price(entry, offers)
    if not (first or had) then return end
    if first and not entry.name then
      local j = suffix and My.Judge({ itemID = k.itemID, suffix = suffix }) or {}
      entry.name, entry.base = tostring(first.link):match("%[(.-)%]") or ItemName(k.itemID), C_Item.GetItemNameByID(k.itemID)
      entry.near = { j.down and j.down.level, j.down and j.down.price, j.up and j.up.level, j.up and j.up.price }
    end
  end
  if Wanted(entry) <= 0 then return end
  if entry.live then live.found[key], entry.at = entry, at end
  for i = #buy.notes, 1, -1 do  -- one of these went before: its line goes, now that there's another
    local n = buy.notes[i].entry
    if n.live and n ~= entry and n.key == key then table.remove(buy.notes, i) end
  end
  buy.looked[entry] = at
  buy.Put(entry, id, function(st) return Plan(entry, offers, st, k, at), st end)
  local low = live.Cheapest(entry)
  if low and not (had and had <= low) then look.found = look.found + 1 end
end

-- Something cheap came in while you had the tab open: it goes on top of the list, it's what the big button buys next, and the alarm rings. Once for
-- each auction (for the same cloth or ore: once in ten minutes), and only when it leaves you enough (live.Least). True: it was one.
function live.New(o)
  local x, now, id = live.Watching() and live.On(), GetTime(), live.ID(o)
  if not x or live.told[id] or not o.auctionID and now - (o.entry.news or -math.huge) < 600 or live.Gain(o) < live.Least(x) or Fit(o) <= 0 then return false end
  live.told[id], o.entry.news, live.sum.rang = true, now, live.sum.rang + 1
  if buy.chosen and now - (ui.clickedAt or -math.huge) > 15 then buy.LetGo() end  -- (a line you clicked a while ago and left there)
  buy.Order()
  if not ui.over then ui.follow = true end  -- to the page it's on, unless your mouse is on the list
  local makes = buy.Makes(o.entry, o.qty, o.total)
  Say(("New: %s for %s%s."):format(OfferName(o), Money(o.total), makes and makes > 0 and (", about %s for you"):format(Money(My.Round(makes))) or ""))
  live.Alarm()
  return true
end

-- With plenty to sell already nothing more is bought, except what the alarm rang for, as long as it leaves you as much as it takes to ring then.
function live.Rang(o)
  local x = live.On()
  return x ~= nil and live.told[live.ID(o)] == true and live.Gain(o) >= live.Least(x)
end

-- One it rang for went before you got to it; or you `got` it. True: it did ring for that. (What stacks may come up again.)
function live.Gone(id, got)
  if live.told[id] ~= true then return false end
  local how = got and "got" or "gone"
  live.told[id], live.sum[how] = type(id) == "number" and how or nil, live.sum[how] + 1
  return true
end

function live.Look(look, r)
  local k, most = r.itemKey, 0
  local t = look.items[tonumber(k.itemID)]
  for _, one in pairs(t) do most = math.max(most, one[2]) end
  look.looks = look.looks + 1
  Search(k, live.token, { commodity = false, again = true, enough = function(offers)
    return #offers > 0 and offers[#offers].price >= most  -- (what costs more than it usually sells for doesn't matter)
  end }, function(offers, at)
    live.Pace(offers and search.took)
    if not offers then return live.Failed(look) end
    look.fails, live.seen[search.ID(k)] = 0, { what = live.What(r), at = at, least = look.least }
    local done = {}
    for _, o in ipairs(offers) do  -- (without a number for suffixes, one line stands for all of them)
      local suffix = o.suffix or 0
      if t[suffix] and not done[suffix] then
        done[suffix] = true
        live.Take(look, k, o.suffix, offers, at)
      end
    end
  end)
end

-- A page of results: which of them may be worth it, and what of your list is still up.
function live.Read(look, results)
  local part, listed = look.parts[look.at], {}
  for _, o in ipairs(buy.offers) do listed[o.id or 0] = true end
  for _, r in ipairs(results) do
    local price = tonumber(r.minPrice) or 0
    look.read = look.read + 1
    if price > 0 and type(r.itemKey) == "table" then
      if price < look.last then look.mixed = true end  -- (not the cheapest first after all)
      look.last = price
      local id, worth = search.ID(r.itemKey), live.Judge(look, r)
      if worth then look.lines[#look.lines + 1] = r end
      if part and (worth or listed[id]) then live.where[id], look.saw[id] = part.low, math.min(look.saw[id] or price, price) end
    end
  end
end

-- Through with some levels: what's on your list and was among them the last time, but isn't any more, went. One look at its auctions makes sure, and
-- the list is right again. `full`: these were all of them, whatever they cost.
function live.Missing(look, full)
  local low, gone = look.parts[look.at].low, {}
  for _, o in ipairs(buy.offers) do
    if o.id and live.where[o.id] == low and (o.at or 0) < look.partAt and (full or o.price <= look.last) and (look.saw[o.id] or math.huge) > o.price then
      gone[#gone + 1] = o
    end
  end
  for _, o in ipairs(gone) do
    live.seen[o.id] = nil  -- (another one for the same price is news again)
    buy.Check(o)
  end
end

-- On to the next levels.
function live.Next(look)
  look.past, look.things = look.past + look.parts[look.at].up, look.things + look.read
  look.at, look.mine, look.starts, look.read = look.at + 1, nil, 0, 0
end

-- The next page of the levels it's at. Did somebody else's search take the place of its results meanwhile? Then those levels start over.
function live.Page(look)
  local part, more = look.parts[look.at], false
  local job = { kind = "browse", token = live.token, results = {}, most = 0, quiet = true, live = true }
  job.send = function()
    job.results, more = {}, look.mine == search.browses
    if more then return AH.RequestMoreBrowseResults() end
    look.read, look.last, look.mixed, look.starts, look.spend = 0, 0, false, look.starts + 1, live.Spend()
    look.saw, look.partAt = {}, GetTime()
    AH.SendBrowseQuery({ searchString = "", sorts = BROWSE_SORTS, minLevel = part.low > 0 and part.low or nil, maxLevel = part.high,
                         filters = QUALITIES, itemClassFilters = { { classID = 2 }, { classID = 4 } } })
    look.mine = search.browses
  end
  job.read = function() return job.results end
  job.found = function() return false end
  job.done = function(results)
    look.pages = look.pages + 1
    if not results then
      look.mine = nil
      if not job.clobbered then
        live.Pace(nil)
        live.Failed(look)
      end
      return
    end
    look.fails = 0
    live.Pace(search.took)
    if more and (job.whole or #results == 0 and not job.full) then  -- all there is so far, not just what's new
      local all = AH.GetBrowseResults() or {}
      results = {}
      for i = look.read + 1, #all do results[#results + 1] = all[i] end
    end
    live.Read(look, results)
    if job.full or #results == 0 or look.last > math.min(part.most, look.spend) and not look.mixed then
      live.Missing(look, job.full or #results == 0)
      live.Next(look)
    end
  end
  search.Enqueue(job)
end

-- No answer, twice in a row: that's it for now. The website's list goes on working.
function live.Failed(look)
  look.fails = look.fails + 1
  if look.fails >= 2 then live.Done(look, "no answer") end
end

-- How long the auction house took to answer (seconds; nil: it didn't). A slow one means that it has had enough questions from you for now: then
-- Itemdex asks less often, and picks up speed again as the answers do.
function live.Pace(took)
  local sum = live.sum
  if took and took <= live.slow then
    live.brake = live.brake > 0.2 and live.brake * 0.8 or 0
  else
    live.brake, sum.slow = math.min(8, math.max(1, live.brake * 2)), sum.slow + 1
  end
  if took then
    live.answers, live.waited = live.answers + 1, live.waited + took
    sum.wait = math.floor(live.waited / live.answers * 100 + 0.5) / 100
  end
end

-- Has this minute had its share of searches? Yours in the auction house's own window count, too.
function live.Full(now)
  local sent = search.sent
  while sent[1] and now - sent[1] >= 60 do table.remove(sent, 1) end
  return #sent >= (live.rounds == 0 and live.rush or live.rate)
end

-- How a first look went is noted down, and how a watch did, all its rounds as one (settings.looks): the experiment goes by that (E7), and it says
-- what to fix should it not work.
function live.Note(n)
  if live.noted == n then return end
  live.noted = n
  settings.looks[#settings.looks + 1] = n
  while #settings.looks > 200 do table.remove(settings.looks, 1) end
end

-- It starts over: with a first look (rounds: 0), or straight on watch (1).
function live.Begin(rounds)
  live.rounds, live.done, live.failed = rounds, rounds > 0, nil
  live.sum = { t = time(), again = true, secs = 0, rounds = 0, pages = 0, things = 0, looks = 0, found = 0, rang = 0, got = 0, gone = 0, slow = 0 }
  live.secs, live.answers, live.waited = 0, 0, 0
end
live.Begin(0)

-- A round is over.
function live.Done(look, why)
  local n, now, sum = #look.parts, GetTime(), live.sum
  -- too many pages: the next one goes on from there (or behind it, should it have been at those levels all the time)
  live.from = look.at <= n and (live.from + math.max(look.looks < live.looks and 2 or 1, look.at) - 2) % n + 1 or 1
  live.look, live.endedAt, live.done, live.asked, live.failed = nil, now, true, nil, why
  live.last = { t = time(), secs = math.floor(now - look.began + 0.5), pages = look.pages, things = look.things + look.read, looks = look.looks,
                found = look.found, site = look.site, age = look.age, spend = look.spend, why = why }
  if live.rounds == 0 then
    live.last.slow, live.last.wait = sum.slow, sum.wait
    live.Note(live.last)
    live.Begin(0)
  else
    for _, k in ipairs({ "pages", "looks", "found" }) do sum[k] = sum[k] + look[k] end
    sum.rounds, sum.things, sum.secs = sum.rounds + 1, math.max(sum.things, live.last.things), math.floor(live.secs + 0.5)
    sum.least, sum.site, sum.age, sum.spend, sum.why = look.least, look.site, look.age, look.spend, why
    live.Note(sum)
  end
  live.rounds, live.done, live.failed = live.rounds + 1, true, why
  if live.rounds == 1 and live.last.things > 0 and not why then
    local deaf = live.Watches() and live.Sound() and live.Deaf()
    Say(("Looked through %s weapons and armor: %s.%s"):format(My.Thousands(live.last.things),
      look.found > 0 and ("%d more to buy"):format(look.found) or "nothing more that's cheap right now",
      deaf and (" It goes on looking, but you won't hear its alarm: " .. deaf .. ".") or ""), look.found == 0 and not deaf)
  end
end

function live.Start(x)
  local d = Data()
  local look = { items = x.items, parts = {}, list = {}, names = {}, lines = {}, asked = {}, saw = {}, began = GetTime(), partAt = GetTime(),
                 spend = live.Spend(), first = live.rounds == 0, least = live.rounds > 0 and live.Least(x) or x.gain, site = 0,
                 at = 1, pages = 0, things = 0, read = 0, last = 0, starts = 0, looks = 0, found = 0, fails = 0, past = 0, up = 0,
                 age = math.floor((time() - (tonumber(d.listed) or d.generated)) / 60 + 0.5) }  -- minutes since the website's list was made
  for i = 1, #x.parts do
    local p = x.parts[(live.from + i - 2) % #x.parts + 1]
    look.parts[i], look.up = p, look.up + p.up
  end
  for _, e in ipairs(Picked(d).shopping) do
    if type(e) == "table" and e.item then look.list[Key(e.item, e.suffix)] = e end
  end
  for _, name in pairs(d.suffixes) do look.names[name] = true end
  for _, o in ipairs(buy.offers) do
    if not o.entry.live and Fit(o) > 0 then look.site = look.site + 1 end
  end
  live.look = look
  return look
end

-- How far it is, from 0 to 1: by how many were up at the last snapshot in the levels it's through.
function live.Progress()
  local look = live.look
  local part = look.parts[look.at]
  return math.min(0.99, (look.past + (part and math.min(look.read, part.up) or 0)) / math.max(1, look.up))
end

-- You searched for something in the auction house's own window: what it found stays there for three minutes, or until you go on buying here.
function live.Held()
  local at = search.foreign or -math.huge
  return at > (visit.at or 0) + 3 and GetTime() - at < 180 and (ui.pressed or -math.huge) < at
end

-- Is the first look of this visit still to come, or on its way?
function live.Due()
  return not live.done and buy.scanned and live.Watches()
end

-- One step, when nothing else is going on: a look at what may be worth it, else the next page.
function live.Tick()
  local now, look = GetTime(), live.look
  live.Call(now)
  if live.Watching() and not live.Held() then  -- the time you're on watch
    live.secs = live.secs + math.min(1, now - (live.tickAt or now))
    if not live.listening then
      live.listening = true
      live.Listen(true)
    end
  end
  live.tickAt = now
  if ui.tab ~= "buy" or not ahOpen or buy.state or sell.state or sell.tidy or search.job or search.queue[1] or now - (visit.at or 0) < 4 then return end
  local x = live.On()
  if not x then
    live.look = nil
    return
  end
  if not buy.scanned then  -- (with plenty to sell it hadn't yet)
    if settings.autoscan then ScanList(true) end
    return
  end
  if buy.done < buy.total or live.Held() then return end
  if live.rounds > 0 and now - (look and look.touched or live.endedAt or -math.huge) > live.recent then  -- you were on another tab for a while:
    live.look, look = nil, nil                                                                             -- what came in since is no news
    live.Begin(0)
  end
  if not look then
    if not (settings.autoscan or live.asked) or live.Spend() <= 0 or now - (live.endedAt or -math.huge) < (live.failed and live.rest or live.every) then return end
    look = live.Start(x)
  end
  if live.Full(now) or now - (search.idle or 0) < (look.lines[1] and 0.3 or live.pause) + live.brake or My.PressDue() then return end
  -- now and then, between two levels, the quiet looks get a turn: what's next, what waits for a better price, the rest of your list
  if live.rounds > 0 and not look.mine and not look.lines[1] and now - (live.breathed or -math.huge) >= live.breath then
    live.breathed = now
    search.Ahead(true)
    if search.job or search.queue[1] then return end
  end
  look.touched = now
  if look.looks >= live.looks and look.lines[1] then  -- plenty for once: the next look goes on from here (it needn't look at the same ones again)
    live.Done(look)
    return Refresh()
  end
  local r = live.Pick(look)
  if r then return live.Look(look, r) end
  if look.at <= #look.parts and look.starts >= 3 and look.mine ~= search.browses then live.Next(look) end  -- (always somebody else's: leave it)
  if look.at <= #look.parts and look.pages < live.pages then return live.Page(look) end
  if not look.lines[1] then
    live.Done(look)
    Refresh()
  end
end

-- The Scan button: everything anew.
function live.Again()
  wipe(live.seen)
  live.look, live.endedAt, live.asked, live.from = nil, nil, true, 1
  live.Begin(0)
end

-- You're at the auction house, or leave it. What it found stays in mind for an hour like all that was looked up, and a look you broke off goes on.
function live.Visit(here)
  local now = GetTime()
  live.token, live.calls, live.tickAt, live.listening = NewToken(live.token), nil, nil, nil
  if live.look then live.look.mine = nil end
  if not here then
    live.sum.secs = math.floor(live.secs + 0.5)
    return live.Listen(false)
  end
  for id, s in pairs(live.seen) do
    if now - s.at > live.keep then live.seen[id] = nil end
  end
  live.asked, live.brake = nil, 0
  live.Begin(live.endedAt ~= nil and now - live.endedAt < live.recent and 1 or 0)
  local look = live.look
  if look and (now - (look.touched or look.began) > 600 or look.first ~= (live.rounds == 0)) then live.look = nil end
end

-- What it found before and is still wanted, for the list (ScanList), in the order it was found.
function live.Entries()
  local out = {}
  for key, e in pairs(live.found) do
    if live.On() and GetTime() - e.at <= search.keep and buy.Kind(e) == "want" then out[#out + 1] = e else live.found[key] = nil end
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

-- The alarm: one of the game's own sounds, each by its name there (SOUNDKIT) or, where the game has none for it, by its number. The Alarm button plays
-- them, so you pick by ear.
live.sounds = {
  { key = "horn", name = "Battle horn", kit = "PVP_THROUGH_QUEUE", id = 8459, about = "The call to battle: what you hear when your battleground is ready." },
  { key = "raid", name = "Raid warning", kit = "RAID_WARNING", id = 8959, about = "What comes with a raid leader's warning." },
  { key = "level", name = "Level up", short = "level up", id = 888, about = "Ding! The fanfare for a new level." },
  { key = "loot", name = "Legendary loot", kit = "UI_LEGENDARY_LOOT_TOAST", id = 63971, about = "What plays for something legendary." },
  { key = "quest", name = "Quest done", kit = "IG_QUEST_LIST_COMPLETE", id = 878, about = "What you hear when you hand in a quest." },
  { key = "murloc", name = "Murloc", id = 416, about = "Mrgl! A murloc saw you." },
}

-- The one you picked. nil: the alarm is off.
function live.Sound()
  for _, s in ipairs(live.sounds) do
    if s.key == settings.alarm then return s end
  end
  return nil
end

-- Plays it. "Master": as loud as the game's Master Volume, whatever the one for effects is at. Doesn't the game have that sound? Then another one.
function live.Play()
  local mine, list = live.Sound(), {}
  if not (mine and PlaySound) then return false end
  list[1] = mine
  for _, s in ipairs(live.sounds) do
    if s ~= mine then list[#list + 1] = s end
  end
  for _, s in ipairs(list) do
    local ok, plays = pcall(PlaySound, s.kit and SOUNDKIT and SOUNDKIT[s.kit] or s.id, "Master")
    if ok and plays then return true end
  end
  return false
end

-- It rings up to three times, four seconds apart, until you go for a button here, or what came in is gone. And the game's button on the
-- taskbar lights up, for when you're in another window.
function live.Alarm()
  local now, c = GetTime(), live.calls
  if c and now < c.at then  -- it has only just rung
    c.left, c.from = 3, now
    return
  end
  live.calls = { left = 3, from = now, at = now }
  live.Call(now)
end

function live.Call(now)
  local c, news = live.calls, false
  if not c or now < c.at then return end
  for _, o in ipairs(buy.offers) do news = news or buy.New(o) end
  if c.left <= 0 or not news or math.max(ui.pressed or -math.huge, ui.aimed or -math.huge) > c.from then
    live.calls = nil
    return
  end
  c.left, c.at = c.left - 1, now + 4
  live.Play()
  if FlashClientIcon then pcall(FlashClientIcon) end
end

-- One of the game's own sound settings; with a value, sets it.
function live.Setting(name, value)
  local from, ok, is = C_CVar or { GetCVar = GetCVar, SetCVar = SetCVar }, false, nil
  if value then ok, is = pcall(from.SetCVar, name, value) else ok, is = pcall(from.GetCVar, name) end  -- (pcall: should the game not have it)
  return ok and is or nil
end

-- With another window in front the game is silent, unless its "Sound in Background" is on. So that's on while it watches, and off again after
-- when you have it off. `last`: you log out. Then the next login makes sure once more.
function live.Listen(on, last)
  if on and live.Sound() then
    if not settings.quiet and live.Setting("Sound_EnableSoundWhenGameIsInBG") == "0" then
      settings.quiet = true
      live.Setting("Sound_EnableSoundWhenGameIsInBG", "1")
    end
  elseif settings.quiet then
    live.Setting("Sound_EnableSoundWhenGameIsInBG", "0")
    if not last then settings.quiet = nil end
  end
end

-- Why you wouldn't hear it, in words. nil: you would.
function live.Deaf()
  if live.Setting("Sound_EnableAllSound") == "0" then return "the game's sound is off (Esc, Options, Audio)" end
  local loud = tonumber(live.Setting("Sound_MasterVolume")) or 1
  return loud < 0.1 and ("the game's Master Volume is at %d%% (Esc, Options, Audio)"):format(loud * 100 + 0.5) or nil
end

-- The list starts over: nothing looked up, no line clicked.
function buy.Clear()
  for _, t in ipairs({ buy.offers, buy.notes, buy.todo, buy.looked, buy.skipped, buy.unsold }) do wipe(t) end
  buy.total, buy.done, buy.chosen, buy.on, buy.want, buy.byHand, buy.from, buy.mixed = 0, 0, nil, nil, nil, nil, nil, nil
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
  if settings.leave[Key(entry.item, entry.suffix)] then return "leave" end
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
      elseif Wanted(entry) > 0 and not settings.leave[Key(entry.item or 0, entry.suffix)] then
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
  if again then live.Again() end
  local picked = Picked(d)
  if picked == NOTHING then
    buy.scanned = false
    Say("You picked nothing to buy. Pick a list with the button under the list (the Sell tab still works).", auto)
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
    elseif kind == "leave" then
      buy.Note(entry, "on your Don't touch list")
    elseif kind == "want" then
      entries[#entries + 1], buy.todo[entry] = entry, true
    elseif kind == "stocked" then  -- the list wants it, but you have enough
      stocked = stocked + 1
      buy.Note(entry, ("you have %d unsold: sell first"):format(Unsold(entry)))
    end
  end
  for _, entry in ipairs(live.Entries()) do
    entries[#entries + 1], buy.todo[entry] = entry, true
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
  elseif buy.state or sell.state or auctions.going then
    return
  end
  buy.LetGo()
  buy.chosen, buy.byHand, ui.auto, ui.pressed, ui.clicked, ui.clickedAt = o, true, false, GetTime(), nil, GetTime()
  BuyClick()
end

-- Something came in: a sound, and the game's button on the taskbar, for when you're in another window.
function buy.Ring()
  if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.AUCTION_WINDOW_OPEN, "Master") end
  if FlashClientIcon then pcall(FlashClientIcon) end
end

-- The purchase in progress is over (bought, refused or given up): remember it for a while, in
-- case the auction house's answer comes late.
function ClearPurchase(p)
  if p then
    p.ended = GetTime()
    buy.recent = p
  end
  buy.pending, buy.state, buy.answered = nil, nil, GetTime()
  ui.follow = true
end

-- The game dropped what it was to send. It does that when two things wait at once, so it was the purchase: nothing is bought. (A moment
-- first, in case it did go out.) From now on, this visit, Buy waits until the auction house is done with the last thing.
function buy.Dropped(p)
  local stage = p.stage
  C_Timer.After(1, function()
    if buy.pending ~= p or p.stage ~= stage or GetMoney() < p.money then return end
    if buy.state == "quote" then pcall(AH.CancelCommoditiesPurchase) end
    buy.careful = true
    ClearPurchase(p)
    Say("The auction house was busy, so " .. p.name .. " wasn't bought. Click Buy again.")
    Refresh()
  end)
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
  settings.log[#settings.log].live = p.entry.live
  if live.Gone(p.auctionID or p.key, true) then settings.log[#settings.log].rung = true end  -- the alarm rang for it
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
  buy.Rest()
  p.stage = (p.stage or 0) + 1
  local stage, waits = p.stage, not search.Ready() and search.job ~= nil  -- (behind a search: the game sends it right after that)
  C_Timer.After(waits and WAIT / 2 or WAIT, function()
    if buy.pending ~= p or p.stage ~= stage then return end
    buy.careful = buy.careful or waits  -- it didn't: from now on Buy waits for that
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
  if buy.Resting() then return end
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
  if not buy.Here(o) then  -- one look first: its button is off until then (only a key gets here)
    buy.Check(o)
    Say("One moment: is " .. OfferName(o) .. " still there? Buy turns on when it is.", true)
    return Refresh()
  end
  if not buy.Ready() then return Say("One moment: the auction house is still busy with the last thing.", true) end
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
    buy.Ring()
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
  if buy.Resting() then return end
  if not buy.Ready() then return Say("One moment: the auction house is still busy with the last thing.", true) end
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
    live.Tick()
    if (buy.mixed or auctions.mixed) and not ui.over then  -- your mouse left the list: what came in meanwhile takes its place
      if buy.mixed then buy.Order() end
      Refresh()
    end
  end
  -- your mouse is on the button (it goes off and on: ui.Waits), or one of yours is about to come down
  local off = (ui.ready and ui.tab ~= "buy" or ui.tab == "mine" and auctions.Sure()) and not search.Free() or false
  if off ~= (ui.off or false) then
    ui.off = off
    Refresh()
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

-- Is a thing for sale? Not what's on the Don't touch list. As you ticked it last; else what the sell plan prices, what Itemdex bought
-- (that's to sell), and consumables and trade goods.
function My.ForSale(key, itemID, suffix, bought)
  if My.Leaves(key, itemID) then return false end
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

-- Where a line's things are in your bags now: { { bag = , slot = }, ... }. Gear has a slot of its own; what stacks, and a line of the Unsold
-- tab, every slot it's in.
function My.SlotsOf(row)
  local out = {}
  if row.state == "posted" or row.state == "gone" then return out end
  if row.slot and not row.commodity then
    if Locate(row) then out[1] = { bag = row.bag, slot = row.slot } end
    return out
  end
  local only = row.commodity and ShownBag() or nil
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, (only == nil or only == bag) and C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      if c and c.itemID and not c.isBound and Key(c.itemID, SuffixOf(c.hyperlink)) == row.key then
        out[#out + 1] = { bag = bag, slot = slot }
      end
    end
  end
  return out
end

-- The line of what's in a bag slot, on the Sell tab or the Corner tab; nil when it's on neither.
function My.RowAt(bag, slot)
  local c = C_Container.GetContainerItemInfo(bag, slot)
  if not (c and c.itemID) or c.isBound then return nil end
  local s, twin = { itemID = c.itemID, link = c.hyperlink }, nil
  for _, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
      if row.state ~= "posted" and row.state ~= "gone" and Same(row, s) then
        if row.commodity or row.bag == bag and row.slot == slot then return row end
        twin = twin or row  -- you moved it since, or it's one of two
      end
    end
  end
  return twin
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

-- The price rule, the player's own (22 December 2026): 1c under the cheapest other seller, and an X when that one asks less
-- than it sells for on average. Nobody else sells one? It's scarce, so more than it's worth. Replayed on five days of real
-- hourly prices of 629 greens on the live Alliance house, knowing only what was known before each listing and counting
-- fees, real deposits, the wait and two visits a day:
--  * the average is what the middle one sold for in a week. A quarter of them start as an X that way, half of those
--    have a price above it again within a day, and 86% are sold within 62 hours. That earned 1% to 6% less than 3.1,
--    which asked its own price over somebody cheaper. Measured against the usual asking price instead, 58% would
--    be an X, for 4% to 18% less gold;
--  * the cheapest of what stacks sits a hair under its average most of the time (58%), and still sells: an X only when
--    it's under FAST.stacks of it.
-- The rest is from 23 December 2026, when the player raised what nobody else sells by hand, and posted X's that did sell. They were
-- right: until 3.5 half of all greens nobody else had up were an X, "a vendor pays 30% of its usual price", yet the auction house left
-- 1.8 to 2.4 times what the vendor paid. Of 88,410 of those, day by day with what was known by then:
--  * double what it's worth (My.Judge) up to level 40, half more above, and what it's worth once it came back unsold, left 27% to 28%
--    more gold than 3.5's rule. Anything near those came out within a few percent. That's also the most to ask when the cheapest
--    wants something silly. (Only greens with a suffix were tried: for the rest it's half more, as it was);
--  * a vendor who pays FAST.vendor of what it's worth gets it. In three days the auction house left 1.1 to 1.4 times the vendor's
--    price where he pays 50% to 60%, and 0.9 to 1.1 times where he pays 60% to 70%, after its fees, lost deposits and the wait. With
--    enough sales to know what it's worth that's FAST.sure, and with somebody else up and less than one sold a day FAST.slow.
--    And never for less than a vendor pays.
-- And from 25 December 2026, the player's again: first of all, does the cheapest one cost the average or more? Then it's time to
-- sell. Until 3.7 half of the greens like that were an X, as a vendor pays nearly the average, though they'd have gone up for more
-- than the average. Of 66,000 looks at real greens others had up, 17 to 23 December, three days on:
--  * what a vendor pays counts against the price it goes up for. Where that's 40% to 50% of it, the auction house left 1.4 times as
--    much as he pays, at 50% to 60% 1.1 times, at 60% to 70% 0.9 times. So he gets it from FAST.vendor of it on. What was an X and goes
--    up now left 14% more than he pays. (Not for what stacks: a day over its average, and 4 in 10 sell);
--  * it takes no margin over the average: with 5% or 10% on top it made less. A hair under it is fine, too: from FAST.near on, 1c under
--    the cheapest brought as much as waiting for a better day, or more, in 24 hours instead of 55. Below that waiting paid. It also
--    did where the average is an estimate, which is careful as it is.
-- Less than Itemdex paid is an X too, but not forever: from FAST.tries returns or FAST.days days on, the gold in it is
-- worth more than the wait.
local function FastPrice(row, offers)
  local j = My.Judge(row)
  local worth = j.value
  if not worth then return nil, "no price to go by yet, for it or anything like it" end
  local avg, about = My.Middle(row)
  avg, about = avg or worth, about or not avg or not Data().sales  -- (files from before 3.2 don't say which ones are from sales)
  local low, up, back = CheapestOther(row, offers), 0, My.CameBack(row.key)
  local good = low and low >= avg * (row.commodity and FAST.stacks or about and 1 or FAST.near)  -- the first thing to know: is it time to sell?
  for _, o in ipairs(offers) do
    if o.others > 0 and (o.commodity or o.suffix == row.suffix) then up = up + o.others end
  end
  local how, price, reason
  local times = My.Times(row)
  local most = math.max(1, PostPrice(math.max(worth * times, avg)))
  local what = j.sold and "what it sells for" or (j.down or j.up) and "what it's worth" or "its usual price" .. (j.like and " (similar gear's)" or "")
  local more = (times == 2 and "double " or times == 1.5 and "half more than " or times .. " times ") .. what
  if low then
    how, price, reason = "under", PostPrice(low - settings.undercut), Money(settings.undercut) .. " under the cheapest, " .. Money(low)
    if price > most then
      how, price, reason = "most", most, more .. ": the cheapest wants even more, " .. Money(low)
    end
  elseif back > 0 then
    how, price, reason = "again", math.max(1, PostPrice(math.max(worth, avg))), "nobody else sells one. It came back unsold, so " .. what
  else
    how, price, reason = times == FAST.rare and "rare" or "alone", most, "nobody else sells one: " .. more
  end
  local pace, pays = My.Pace(row.itemID, row.suffix), My.VendorPays(row.itemID)
  local slow = low and pace < 1 and type(Data().pace) == "table"  -- (files from before 3.1 don't say)
  if pays >= worth * (row.commodity and FAST.stack or slow and FAST.slow or j.sold and FAST.sure or FAST.vendor) then
    if not good or row.commodity or pays >= price * FAST.vendor then
      row.vendor = pays
      return nil, ("sell it to a vendor, who pays %s: %safter fees and waiting, the auction house leaves you less"):format(Money(pays),
        good and "it would go up for " .. Money(price) .. ", and " or "")
    end
    how, reason = "beats", reason .. ". Better than a vendor's " .. Money(pays)
  end
  row.note = { how = how, usual = math.floor((j.own or worth) + 0.5), worth = math.floor(worth + 0.5), avg = math.floor(avg + 0.5), up = up,
               low = low, back = back, pace = pace > 0 and pace or nil }
  if low and not good then
    return nil, "the cheapest asks " .. Money(low) .. ", and it sells for more than that on average: wait for a better day"
  end
  if low and price < avg then
    reason = reason .. (row.commodity and ". A bit under its average, as usual for what stacks" or ". That's about its average")
  end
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
-- under the cheapest other seller of this very item; nobody else sells one, then what it would ask for a scarce thing (patient: its
-- average, or similar gear's when it has none); else for random-suffix gear a rough guess (Guess) at `high`% of it, as when nobody
-- lists an item. Returns the price, why, and true when it's a rough guess; nil when there's nothing to go on.
local function Override(row, offers)
  local compete = CheapestOther(row, offers)
  if compete and PostPrice(compete - settings.undercut) >= 1 then
    return PostPrice(compete - settings.undercut), "just under the cheapest, " .. Money(compete)
  end
  local worth, times = not settings.patient and My.Judge(row).value, My.Times(row)
  if worth and PostPrice(worth * times) >= 1 then
    return PostPrice(worth * times), ("nobody else sells one: %s what it's worth, %s"):format(times == 2 and "double" or "half more than", Money(worth))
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
  elseif by == "suffix" then
    return 0, My.SortKey(row.itemID, row.link, row.count)
  elseif by == "name" then
    return 0, (type(row.link) == "string" and row.link:match("%[(.-)%]") or ItemName(row.itemID)):lower()
  elseif by == "average" then
    return 0, -(My.Middle(row) or 0)
  elseif by == "sells" then
    return 0, -My.Pace(row.itemID, row.suffix)
  elseif v == 4 then  -- no price yet
    return 8, 0
  end
  local asks = -(row.price or row.alt or 0)
  if by == "alone" then return My.Alone(row) and v or 4, asks end  -- nobody else's: what goes up now, what waits, for a vendor
  return v == 3 and 1 or 0, asks
end

-- Where a thing goes by suffix, then by type: greens by suffix from A to Z, each by type (cloth, leather, mail, plate, cloaks, shields,
-- then rings, necks and trinkets, then weapons; those by where you wear them), the higher item level first. Then everything else, by type.
-- What's bound to you comes after what you could sell, and junk last. A text, so two of them compare.
My.KINDS = { [4] = 1, [2] = 2, [0] = 3, [7] = 4, [5] = 5, [3] = 6, [9] = 7, [6] = 8, [1] = 9, [12] = 10 }  -- item classes: armor, weapons, ...
My.PLACES = {}
for i, name in ipairs({ "HEAD", "SHOULDER", "CHEST", "ROBE", "WRIST", "HAND", "WAIST", "LEGS", "FEET", "CLOAK", "NECK", "FINGER", "TRINKET" }) do
  My.PLACES["INVTYPE_" .. name] = name == "ROBE" and 3 or i  -- (a robe is a chest piece)
end
function My.SortKey(itemID, link, count, bound, quality)
  local place, _, class, sub = select(4, C_Item.GetItemInfoInstant(itemID))
  local suffix = not bound and quality ~= 0 and GEAR_CLASSES[class or -1] and My.SuffixText(itemID, link) or nil
  sub = tonumber(sub) or 0
  if class == 4 then sub = place == "INVTYPE_CLOAK" and 5 or sub == 0 and 20 or sub end
  local name = (type(link) == "string" and link:match("%[(.-)%]") or ItemName(itemID)):lower()
  return ("%d\t%s\t%02d\t%02d\t%02d\t%04d\t%s\t%04d"):format(quality == 0 and 3 or bound and 2 or suffix and 0 or 1, (suffix or ""):lower(),
    My.KINDS[class or -1] or 11, sub, My.PLACES[place or ""] or 14, 9999 - (My.ItemLevel(link, itemID) or 0), name, 9999 - (count or 1))
end

-- The Sell list's order (the Sort button, a click on a column's name, /itemdex sort). It's sorted when a scan starts and
-- once every price is in, so lines don't move under your mouse while you work down the list. What's new in your bags since your last
-- visit goes on top (you came here to sell it), until you pick an order yourself: then it's just that (sell.strict).
function SortSell()
  local order, group, place = {}, {}, {}
  for i, row in ipairs(sell.rows) do
    order[row] = i
    group[row], place[row] = Place(row, settings.sort)
    if row.new and row.checked and not sell.strict and Verdict(row) < 5 then group[row] = group[row] - 100 end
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

-- Tidy (a button): what's ticked trades places inside your bags, so that what's ready to go up sits together, then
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
  Say(text, frame:IsShown())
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
    return TidyDone("Some things wouldn't move. Click Tidy again.")
  end
  C_Timer.After(0.25, function()
    local ok, err = pcall(TidyStep)
    if not ok then TidyDone("error: " .. tostring(err)) end
  end)
end

-- Sorts your bags by suffix, then by type (My.SortKey): the same kind of moves, over all of it. Part stacks of one thing go together first.
-- It works anywhere. A bag that takes only some things stays as it is, and so does one you told the game's own sort to leave alone.
local function SortStep()
  local run = sell.tidy
  if not run then return end
  if CursorHasItem and CursorHasItem() then return TidyDone("Stopped sorting: you're holding something.") end
  local places, things, part, together, moves = {}, {}, {}, true, 0
  local function Swap(from, to)  -- what's in the one goes to the other, and the other way round
    if moves >= 10 or from.locked or to.locked or from.moved or to.moved then return end
    from.moved, to.moved, moves = true, true, moves + 1
    C_Container.PickupContainerItem(from.bag, from.slot)
    C_Container.PickupContainerItem(to.bag, to.slot)
    if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
  end
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local ok, _, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
    local known, left = pcall(function()
      if bag == 0 then return C_Container.GetBackpackAutosortDisabled() end
      return C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
    end)
    for slot = 1, ok and (family or 0) == 0 and not (known and left) and C_Container.GetContainerNumSlots(bag) or 0 do
      local c = C_Container.GetContainerItemInfo(bag, slot)
      local p = { bag = bag, slot = slot, locked = c and c.isLocked }
      if c and c.itemID then
        local n = c.stackCount or 1
        local id = tostring(c.hyperlink) .. n .. tostring(c.isBound)
        run.keys[id] = run.keys[id] or My.SortKey(c.itemID, c.hyperlink, n, c.isBound, c.quality)
        p.key = run.keys[id]
        things[#things + 1] = p.key
        local most, same = tonumber((select(8, C_Item.GetItemInfo(c.itemID)))) or 1, tostring(c.hyperlink) .. tostring(c.isBound)
        if n < most and run.steps < 20 then
          if part[same] then
            together = false
            Swap(p, part[same])
          else
            part[same] = p
          end
        end
      end
      places[#places + 1] = p
    end
  end
  table.sort(things)
  local wrong = not together  -- (first the part stacks)
  for i, p in ipairs(places) do p.want = things[i] end
  for i, p in ipairs(together and places or {}) do
    if p.key ~= p.want then
      wrong = true
      local from
      for j = i + 1, p.want and not p.moved and #places or 0 do
        local q = places[j]
        if q.key == p.want and q.want ~= q.key and not q.moved and not q.locked then
          from = from or q
          if q.want == p.key then from = q break end  -- both in their place at once
        end
      end
      if from then Swap(from, p) end
    end
  end
  run.steps, run.moves = run.steps + 1, run.moves + moves
  if not wrong then
    return TidyDone(run.moves > 0 and "Bags sorted: greens by suffix, then everything by type." or "Your bags are sorted by suffix already.")
  elseif run.steps > 120 then
    return TidyDone("Some things wouldn't move. Sort them again.")
  end
  C_Timer.After(0.25, function()
    local ok, err = pcall(SortStep)
    if not ok then TidyDone("error: " .. tostring(err)) end
  end)
end

function My.SortBags()
  if sell.state or buy.state or sell.tidy then return end
  if CursorHasItem and CursorHasItem() then return Say("Put down what you're holding first.") end
  sell.tidy = { free = true, keys = {}, steps = 0, moves = 0 }
  Say("Sorting your bags...", true)
  if SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 then PlaySound(SOUNDKIT.UI_BAG_SORTING_01) end
  SortStep()
  Refresh()
end

function My.Tidy()
  if sell.state or buy.state or sell.tidy then return end
  if not ahOpen then return Say("Open the auction house first: Itemdex needs the prices to know what's ready.") end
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

-- A line's price: Itemdex's (row.base; row.yes: it would post it), or yours. Yours is what you set this visit (My.Own), as long as
-- others sell it or nobody does, as when you set it: a price for the only one there is shouldn't end up over somebody cheaper. And when
-- nobody else sells one: as far from Itemdex's as you went for it before, or for all of those (My.ForAll).
local function Reprice(row, offers)
  row.alt, row.altWhy, row.guessed, row.note, row.vendor = nil, nil, nil, nil, nil
  row.price, row.reason, row.planned, row.similarLow = Decide(row, offers)
  if row.corner then return end
  if not row.price then row.alt, row.altWhy, row.guessed = Override(row, offers) end
  row.yes, row.base = row.price ~= nil, row.price or row.alt
  local alone, own = CheapestOther(row, offers) == nil, sell.own[row.key]
  if own and own.alone ~= alone then sell.own[row.key], own = nil, nil end
  local price, times = own and own.price, alone and row.yes and My.Scarce(row.key) or nil
  if not price and times and times ~= 1 then price = row.base * times end
  price = price and math.max(1, PostPrice(price), My.Postable(VendorFloor(row.itemID)))
  if not price or price == row.price then return end
  local more = math.floor(((own and own.times or times or row.base and price / row.base or 1) - 1) * 100 + 0.5)
  row.reason = "your call" .. (more ~= 0 and (", %d%% %s"):format(math.abs(more), more > 0 and "more" or "less") or "") .. ": "
    .. (row.yes and row.reason or row.vendor and "Itemdex would sell it to a vendor" or "Itemdex would wait")
  row.note = row.note or { how = "own" }
  row.note.mine = 1 + more / 100
  row.price, row.alt, row.altWhy, row.guessed, row.vendor = price, nil, nil, nil, nil
end

sell.Reprice = Reprice

-- A check mark you skipped, or went past to put up one further down (`to`), isn't worth that price to you: noted with the thing (My.HeldList).
-- In your bank it waits until it brings a fifth more, or for two days (My.bank.Rows). Going up after all clears it (Posted).
function sell.Passed(to)
  local items, last = My.HeldList().items, nil
  for i, row in ipairs(sell.rows) do
    if row == to then last = i end
  end
  for i = to.state == "skipped" and last or 1, last or 0 do
    local row = sell.rows[i]
    local e = row.price and InView(row) and (row.state == "skipped" or row ~= to and row.state == "ready") and items[row.key]
    if type(e) == "table" then e.was, e.wasAt = row.price, time() end
  end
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
local function Decided(row, offers, at, rough)
  local again = row.again and row.state == "ready"  -- a second look at an old price: what it had stood until now
  row.again = nil
  if row.state ~= "searching" and not again then return end
  local was, price = again and Chosen() or nil, row.price or row.alt
  if again and not offers then  -- asked three times, no answer: it goes by what it has
    row.old, row.tried = nil, true
    if not row.price then row.decidedAt = at end
    return
  end
  local r = row.rough
  if r and not rough and offers and GetTime() - r.at < 60 then  -- the one question said this a moment ago. Was it right?
    local kind = search.Kind(row)
    if CheapestOther(row, offers) ~= r.low then kind = "not" .. kind end
    settings.sums[kind] = (tonumber(settings.sums[kind]) or 0) + 1
  end
  row.old, row.tried, row.rough = nil, nil, rough
  row.state, row.decidedAt, row.offers = "ready", at or GetTime(), offers
  row.alt, row.altWhy, row.guessed, row.similarLow, row.note, row.vendor = nil, nil, nil, nil, nil, nil
  if not offers then  -- (asked three times: SearchRows)
    row.price, row.reason, row.planned, row.base, row.yes = nil, "the auction house didn't answer. Itemdex asks again in a minute", nil, nil, nil
    row.decidedAt = GetTime() - STALE + 60
  else
    My.Saw(row.key, CheapestOther(row, offers), row.decidedAt, row.ahKey)
    Reprice(row, offers)
    settings.vendor[row.key] = row.vendor and row.checked and true or nil
  end
  if again then  -- it stays where it is in the list. Is another one next now, or this one at another price? The button rests a moment
    local now = Chosen()
    if (ui.tab == "sell" or ui.tab == "corner") and (now ~= was or now == row and (row.price or row.alt) ~= price) then ui.Rest("Look: it changed") end
    return
  end
  if sell.sorted ~= true and not rough then  -- the scan's last answer: sort the list once, now every line has its mark
    for _, r in ipairs(sell.rows) do
      if r.state == "searching" then return end
    end
    sell.Sorted()
  end
end

-- Every line has its mark now: the list gets its order, once. Not when you've clicked a line already: then it stays as it is until you
-- sort it. And when it had one before those last few came in ("some"), only as long as you haven't started on it.
function sell.Sorted()
  if sell.byHand or sell.sorted == "some" and (sell.last or ui.over) then
    sell.sorted = true
    return
  end
  sell.sorted = true
  SortSell()
  if ui.turned then ui.follow = false end  -- you're looking at another page: it stays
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

-- Rows by their auction house key: { { key = , id = , row, row, ... }, ... }. What it doesn't take is told so right away.
local function Groups(rows)
  local groups, order, d = {}, {}, Data()
  for _, row in ipairs(rows) do
    local ok, itemKey = pcall(AH.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(row.bag, row.slot))
    if ok and type(itemKey) == "table" then
      local id = search.ID(itemKey)
      if not groups[id] then
        groups[id] = { key = itemKey, id = id }
        order[#order + 1] = groups[id]
      end
      row.id, row.ahKey = id, itemKey
      table.insert(groups[id], row)
      -- the game has a number of its own for every suffix: here's which one is which
      if row.suffix and (tonumber(itemKey.itemSuffix) or 0) ~= 0 and d then settings.suffixIDs[itemKey.itemSuffix] = d.suffixes[row.suffix] end
    else
      row.state, row.reason, row.price, row.alt, row.again, row.decidedAt = "ready", "the auction house doesn't take it", nil, nil, nil, nil
      row.rough, row.old = nil, nil
    end
  end
  return order
end

-- One search for a group's key, or what's remembered of it; every row of it gets the answer. `again`: a new search whatever it
-- remembers. `first`: before what's waiting to be looked up.
local function Ask(group, token, again, first)
  Search(group.key, token, { commodity = group[1].commodity, enough = EnoughFor(group), again = again, first = first }, function(offers, at)
    group.tries = (group.tries or 0) + 1
    if not offers and group.tries < 3 then return Ask(group, token, again, first) end  -- no answer: once more, after the rest
    for _, r in ipairs(group) do Decided(r, offers, at) end
  end)
end

local function SearchRows(rows, token, again, first)
  for _, group in ipairs(Groups(rows)) do Ask(group, token, again, first) end
end

-- The answer to that one question, about these groups ({ id = , key = }): its lines by id, and the items it had other suffixes of. nil: it didn't
-- work, as what's always up isn't in it, or something nobody asked for is (then it's the answer to somebody else's question).
function search.Answer(part, lines)
  local by, asked, other, common = {}, {}, {}, search.Common()
  local items, works = { [common and common.itemID or 0] = true }, false
  for _, group in ipairs(part) do asked[group.id], items[group.key.itemID] = true, true end
  for _, l in ipairs(lines or {}) do
    local k = type(l.itemKey) == "table" and l.itemKey or {}
    if not items[k.itemID or -1] then return nil end
    local id = search.ID(k)
    by[id] = l
    works = works or (tonumber(l.totalQuantity) or 0) > 0 and (not common or k.itemID == common.itemID)
    if not asked[id] then other[k.itemID] = true end
  end
  return works and by or nil, other
end

-- What that means for the lines of your bags. Nobody sells one: that's settled. Somebody does: the cheapest is the price to beat. Yours are
-- among them, or it can't tell which suffix? Then it's looked up by itself, as all of them are when it didn't work.
local function Summed(part, lines, at, token)
  local by, other = search.Answer(part, lines)
  local works = by ~= nil
  search.failed = works and 0 or (search.failed or 0) + 1
  for _, group in ipairs(part) do
    local l, first, new = works and by[group.id], group[1], false
    local n, low = l and tonumber(l.totalQuantity) or 0, l and tonumber(l.minPrice) or 0
    for _, row in ipairs(group) do new = new or row.state == "searching" end
    if not works or n == 0 and other[group.key.itemID]
      or n > 0 and (l.containsOwnerItem or low <= 0 or first.suffix and (tonumber(group.key.itemSuffix) or 0) == 0) then
      if new then Ask(group, token) end
    else
      low = n > 0 and low or nil
      local offers = low and { { commodity = first.commodity, itemID = first.itemID, suffix = first.suffix, price = low, qty = n, others = n } } or {}
      for _, row in ipairs(group) do
        if row.state == "ready" and row.offers and CheapestOther(row, row.offers) == low then
          row.decidedAt, row.old = at, nil  -- what it remembered still holds
        elseif row.state == "searching" or row.state == "ready" and not row.again then
          row.again = row.state == "ready" or nil
          Decided(row, offers, at, { at = at, low = low, n = n })
        end
      end
    end
  end
end

-- What everything in your bags goes for, when the auction house opens: what it remembers first, then the one question for the rest and
-- to see whether that still holds. A second or two, where a search for each took a minute.
function sell.Look(rows, token, again)
  local groups = Groups(rows)
  for _, group in ipairs(groups) do
    local m = not again and search.Recall(group.key, EnoughFor(group))
    for _, r in ipairs(m and group or {}) do Decided(r, m.offers, m.at) end
  end
  if not AH.SearchForItemKeys or not settings.autoscan or (search.failed or 0) >= 2 or #groups < 2 then
    for _, group in ipairs(groups) do
      if group[1].state == "searching" then Ask(group, token, again) end
    end
    return
  end
  local common, left = search.Common(), math.ceil(#groups / FAST.keys)
  for from = 1, #groups, FAST.keys do
    local part, keys, has = {}, {}, not common
    for i = from, math.min(#groups, from + FAST.keys - 1) do
      part[#part + 1], keys[#keys + 1] = groups[i], groups[i].key
      has = has or groups[i].key.itemID == common.itemID
    end
    if not has then keys[#keys + 1] = common end
    search.Sums(keys, token, function(lines, at)
      Summed(part, lines, at, token)
      left = left - 1
      if left > 0 then return end
      sell.sorted = "some"
      local waits = 0
      for _, row in ipairs(sell.rows) do
        if row.state == "searching" then waits = waits + 1 end
      end
      if (search.failed or 0) == 0 and not (sell.byHand or sell.last) then
        SortSell()
        if ui.turned then ui.follow = false end
      end
      if waits == 0 then sell.sorted = true elseif search.failed > 0 then sell.sorted = false end
      if ui.tab == "sell" and not sell.state and search.failed == 0 then
        local new = 0
        for _, row in ipairs(sell.strict and {} or sell.rows) do
          if row.new and row.checked and Verdict(row) < 5 then new = new + 1 end
        end
        Say((waits == 0 and "All prices are in. " or ("Prices are in, but for %d: those are being looked up. "):format(waits))
          .. (new > 0 and ("What's new in your bags (%d) is on top."):format(new) or "One thing goes up per press."), true)
      end
    end)
  end
end

-- What's in your bags, and its prices. `again`: also what it remembers is looked up anew.
function ScanBags(again)
  local d, why = Data()
  if not d then return Say(why) end
  if not ahOpen then return Say("Open the auction house first.") end
  if sell.state then return Say("Wait for the post in progress to finish.") end
  if sell.tidy and sell.tidy.free then  -- your bags are being sorted: in a moment
    if not sell.later then
      sell.later = true
      C_Timer.After(0.5, function()
        sell.later = nil
        if ahOpen then ScanBags(again) end
      end)
    end
    return
  end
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
    if My.Leaves(key, s.itemID) then
      -- yours: no line
    elseif status == COMMODITY and byKey[key] then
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
  My.New()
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
  sell.Look(some[1], sell.token, again)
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

-- You want this for yourself: on the Don't touch list it goes (My.Leaves), and off the others. What comes next stays the same.
function My.HandsOff(key, itemID, link)
  if sell.state or sell.tidy or My.bank.move then return end
  local name = RowName({ itemID = itemID, link = link })
  settings.leave[key], settings.sell[key], settings.vendor[key] = type(link) == "string" and link or ItemName(itemID), nil, nil
  for i = #sell.rows, 1, -1 do
    local row = sell.rows[i]
    if row.key == key and row.state ~= "posted" and row.state ~= "gone" then
      if row == sell.last or row == sell.chosen then sell.last = sell.rows[i - 1] end
      if row == sell.chosen then sell.chosen = nil end
      table.remove(sell.rows, i)
    end
  end
  My.bank.Changed()
  My.TrackSoon()
  Say(name .. " is on your Don't touch list now: Itemdex leaves it alone. Click Don't touch to see the list, or to take it off again.", true)
  Refresh()
end

-- Off the list again: for sale, as before. One of a kind that's on it: only this one is for sale then.
function My.HandsOn(key, itemID, link)
  settings.leave[key] = nil
  if My.Leaves(key, itemID) then settings.sell[key] = true end
  sell.scanned = false  -- its line is back when you go to the Sell tab
  My.bank.Changed()
  My.TrackSoon()
  Say(RowName({ itemID = itemID, link = link }) .. " is off the list: Itemdex sells it, when it's worth it.", true)
  Refresh()
end

-- A whole kind of things (My.KEPT) on the list, or off it.
function My.KeepKind(kind, on)
  settings.kinds[kind.key] = on and true or false
  sell.scanned = false
  My.bank.Changed()
  My.TrackSoon()
  Say(on and ("Itemdex leaves these alone now: %s."):format(kind.name) or ("For sale from now on, when it's worth it: %s."):format(kind.name), true)
  Refresh()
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

-- You may know a thing better than a week of data does: your own price for the one that's next (`row`: for that one), an X or not.
-- `times`: how much of Itemdex's own that is, when you didn't type it. No price: Itemdex's own again. It holds for this visit. When nobody else
-- sells one, Itemdex also remembers how far from its own you went, for the next one of these: what it's worth is yours to say then. While
-- others sell it, they set the price, each time anew.
-- how: which button set it ("under", "average").
function My.Own(price, times, row, how)
  row = row or Chosen()
  if not (row and row.offers and row.state == "ready") or row.corner or sell.state then return end
  local key, other, least = row.key, CheapestOther(row, row.offers), My.Postable(VendorFloor(row.itemID))
  local alone, low = other == nil, price and PostPrice(price) < least
  price = price and math.max(1, PostPrice(price), least)
  if price and row.yes and price == row.base then price = nil end
  sell.own[key] = price and { price = price, alone = alone, times = times } or nil
  if alone and row.yes then
    local x = price and (times or math.floor(price / row.base * 100 + 0.5) / 100) or 1
    settings.mine[key] = (x ~= 1 or settings.scarce) and x or nil
  end
  for _, r in ipairs(sell.rows) do
    if r.key == key and r.state == "ready" and r.offers then
      Reprice(r, r.offers)
      settings.vendor[key] = r.vendor and r.checked and true or nil
    end
  end
  sell.chosen, ui.follow = row, true  -- it stays the next one
  local now = row.price or row.alt or 0
  Say(not price and not how and ("%s is back at Itemdex's own price, %s."):format(RowName(row), Money(now))
    or ("%s goes up at %s now%s.%s"):format(RowName(row), Money(now), not low and (how == "under" and (": %s under the lowest"):format(Money(settings.undercut))
      or how == "average" and ": that's its average") or "", low and " A vendor pays as much, so it can't be less."
      or other and other < now and (" Somebody asks less, though: %s."):format(Money(other)) or alone and row.yes and price and " Itemdex remembers that for this item."
      or ""), true)
  Refresh()
end

-- 1c under the cheapest anyone else asks for one, and that price itself. nil: nobody else sells one.
function My.Under(row)
  local low = row.offers and CheapestOther(row, row.offers)
  return low and math.max(1, PostPrice(low - settings.undercut)) or nil, low
end

-- What it sells for on average, as the Average column has it, and how sure that is: "" (its own), "~" (an estimate, from its usual price or from
-- similar gear's) or "?" (the rough guess that only a Post anyway price leans on). nil: no telling.
function My.LineAverage(row)
  local avg, about = My.Middle(row)
  if settings.patient then avg, about = Average(row.itemID, row.suffix), false end
  if avg then return avg, about and "~" or "" end
  local sim = Similar(row)
  if sim and sim.avg then return sim.avg, "~" end
  local guess = Guess(row)
  if guess then return guess, "?" end
  return nil
end

-- The two buttons beside the price: 1c under the lowest, or its average, for the one that's next.
function My.Set(how)
  local row = Chosen()
  if not (row and row.offers) or row.corner or sell.state then return end
  local price
  if how == "under" then price = My.Under(row) else price = My.LineAverage(row) end
  if price then My.Own(price, nil, row, how) end
end

-- So many percent more (or less) of Itemdex's own price.
function My.Nudge(percent)
  local row = Chosen()
  if not row or not row.base or sell.state then return end
  local own = sell.own[row.key]
  local now = own and own.times or not own and row.yes and row.price and CheapestOther(row, row.offers) == nil and My.Scarce(row.key)
    or (row.price or row.alt) / row.base
  now = math.min(math.max(math.floor(now * 100 + 0.5) + percent, 20), 1000) / 100
  My.Own(now ~= 1 and row.base * now or nil, now, row)
end

-- How much of Itemdex's own price to ask for one when nobody else sells it: what you made of it last time, else what you want for all.
function My.Scarce(key)
  return tonumber(settings.mine[key]) or tonumber(settings.scarce)
end

-- What you made of this one's price, for everything nobody else sells ("Same for all", a button that's there once you did). Again: off.
function My.ForAll()
  local row = Chosen()
  if not (row and row.offers and row.yes) or sell.state or CheapestOther(row, row.offers) then return end
  local x = tonumber(settings.mine[row.key])
  if settings.scarce and (not x or x == settings.scarce) then
    settings.mine[row.key], settings.scarce = settings.scarce, nil  -- (this one keeps it)
  elseif x and x ~= 1 then
    settings.scarce, settings.mine[row.key] = x, nil
  else
    return
  end
  for _, r in ipairs(sell.rows) do
    if r.state == "ready" and r.offers then Reprice(r, r.offers) end
  end
  sell.chosen, ui.follow = row, true
  local more = settings.scarce and math.floor((settings.scarce - 1) * 100 + 0.5)
  Say(more and ("Whatever nobody else sells goes up for %d%% %s from now on."):format(math.abs(more), more > 0 and "more" or "less")
    or "Itemdex's own prices again for what nobody else sells, but for the ones you set yourself.", true)
  Refresh()
end

-- A price as you'd type it: "2g 50s", "80s 5c", or only a number for gold ("2.5"). nil when it isn't one.
function My.ReadMoney(text)
  local rest = strtrim(tostring(text or "")):lower():gsub(",", ".")
  local sum = (tonumber(rest) or 0) * 10000
  if sum == 0 then
    for _, x in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
      local n, more = rest:match("^%s*([%d%.]+)%s*" .. x[1] .. "%a*(.*)$")
      if n then sum, rest = sum + (tonumber(n) or 0) * x[2], more end
    end
    if strtrim(rest) ~= "" then return nil end
  end
  return sum >= 1 and sum < 10 ^ 11 and math.floor(sum + 0.5) or nil
end

-- The same the other way round, without what's zero: "2g 50s".
function My.Plain(copper)
  local parts = {}
  for _, x in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
    local n = math.floor(copper / x[2])
    if n > 0 then parts[#parts + 1] = n .. x[1] end
    copper = copper - n * x[2]
  end
  return table.concat(parts, " ")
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
-- Auction House is busy"). So Post waits sell.gap seconds after each post: next to nothing (POST_GAP), until one is refused, then
-- longer (Refused), and shorter again once a few went well. It only waits: the next post is still your click.
function PostWait()
  return math.max(0, (sell.readyAt or 0) - GetTime())
end

-- Does a line's price need another look before it goes up? It's too old, or you just bought the one it was set by (sell.Gone), or
-- only the one question told it, and that hasn't proved itself yet. (When that look got no answer it goes up as it is.)
function sell.Stale(row)
  if row.tried then return false end
  return row.old or row.rough and not search.Sure(row) or row.decidedAt and GetTime() - row.decidedAt > STALE or false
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

-- The auction house takes one request at a time, and turns down a post while a search is out. So searches step aside as long as your mouse
-- is on the button that sells (for ten seconds, should it stay there without a click), and for a few seconds after a press of its key: what's next can
-- go up at any moment. Right after a post there's time for one, though, and what's next may need one itself.
-- The same when your mouse gets to a button that buys (ui.Aim): it takes you a moment to click, and by then it's free.
function My.PressDue()
  local now = GetTime()
  if ui.tab == "buy" then  -- a purchase goes out whatever else is on its way, only a little later: a second is plenty
    local o = ui.over and ui.over.offer or NextOffer()
    return o ~= nil and buy.Here(o) and now - math.max(ui.aimed or -math.huge, buy.answered or -math.huge) < 1
  end
  if ui.tab == "mine" and not ui.ready then  -- (your mouse on a Cancel button, or you clicked it once)
    return auctions.Sure() or ui.over ~= nil and ui.over.mine ~= nil and now - (ui.aimed or -math.huge) < 3
  end
  local aimed, pressed = now - (ui.aimed or -math.huge), now - (ui.pressed or -math.huge)
  if math.min(aimed, pressed) > (ui.ready and 10 or 4) then return false end
  local row = Chosen()
  if ui.tab == "sell" or row then
    local wait = PostWait()
    return not sell.state and wait < 0.7 and (wait == 0 or wait < sell.gap * 0.6) and row ~= nil and not sell.Stale(row)
  end
  return ui.tab == "corner" and not buy.state and corner.Next() ~= nil
end

-- The button does something else from here on: it rests a moment, so a quick press can't do what you haven't read. `text`: what it
-- says meanwhile, when it's not that it goes on to selling or buying.
function ui.Rest(text, secs)
  secs = secs or FAST.pause
  ui.rest, ui.resting = GetTime() + secs, text
  C_Timer.After(secs + 0.05, function() Refresh() end)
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
-- The wait goes to two seconds, then doubles. Five that go well halve it again, but not to where it was just refused.
function Refused(p)
  ClearPost()
  sell.least = math.min(2, math.max(sell.least or 0, sell.gap * 2))
  sell.gap, sell.good = math.min(POST_BACKOFF, math.max(2, sell.gap * 2)), 0
  Pause()
  Say(("The auction house says that was too fast, so %s wasn't posted. The button turns back on in %d s."):format(p.name, math.ceil(sell.gap)))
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
  if not row.corner then sell.Passed(row) end
  local e = My.HeldList().items[row.key]
  if type(e) == "table" then e.was, e.wasAt = nil, nil end
  Log("post", p.name, row.key, p.qty, p.price, p.price * p.qty, row.corner and row.corner.at or nil)
  auctions.Add(p, RecordPost(p))
  ClearPost()
  My.TrackSoon()
  sell.good = (sell.good or 0) + 1
  if sell.good >= 5 and sell.gap > POST_GAP then sell.gap, sell.good = math.max(sell.least or POST_GAP, sell.gap / 2), 0 end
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
  return " · deposit " .. Money(deposit) .. (length < settings.duration
    and (" · for %s, your gold doesn't cover longer"):format(DurationLabel(length)) or "")
end

-- One more look at a line's price before it goes up. It keeps the one it has, and its place in the list, until the answer is in.
function sell.Recheck(row)
  if row.again then return search.Bump(row.id) end  -- it's asked for already: then it goes next
  if not Locate(row) then  -- not where it was: the click will tell (PostClick)
    row.decidedAt, row.old, row.rough = GetTime(), nil, nil
    return
  end
  row.again = true
  SearchRows({ row }, sell.token, true, true)
end

-- What only the one question told gets a look of its own as long as that hasn't proved to be right (search.Sure), from the top of the
-- list down. So does an X, always: before you're told to wait, it should be sure.
function sell.Rough()
  for _, row in ipairs(sell.rows) do
    if row.rough and row.checked and not (row.again or row.tried) and Postable(row)
      and (not search.Sure(row) or row.rough.low and not row.price) then return row end
  end
  return nil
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
      if sell.Stale(r) and (not r.again or search.Waits(r.id)) then return r end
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
-- pressing buttons, the rest: what waits, and your list. By name only when you're not searching for something yourself. (`turn`: on watch it's
-- never idle for long, so it says when there's time for one: live.Tick.)
function search.Ahead(turn)
  if not (ahOpen and settings.autoscan and Data()) or buy.state or sell.state or sell.tidy then return end
  if #search.queue > 0 and ui.tab == "sell" then  -- what you're about to sell doesn't wait for the rest
    local row = sell.Due()
    if row then return sell.Recheck(row) end
  end
  if search.job or auctions.Again() then return end
  local now, o, hurry = GetTime(), buy.Due()
  if #search.queue > 0 then  -- (what you're pointing at doesn't wait for the rest)
    if o and hurry and ui.over and ui.over.offer == o then buy.Check(o) end
    return
  end
  if o and hurry then return buy.Check(o) end
  local row = sell.Due() or not My.PressDue() and sell.Rough() or nil
  if row then return sell.Recheck(row) end
  -- from here on it isn't urgent, so a click of yours goes first: not in your first moments here, and with a breath in between
  if now < (search.calm or 0) or not turn and now - (search.idle or 0) < 1 or My.PressDue() then return end
  if My.bank.Ask() then return end
  if o then return buy.Check(o) end
  if now - (ui.pressed or -math.huge) < 6 then return end
  search.calm = now + 3
  row = sell.Old()
  local entry = now - (search.foreign or -math.huge) > 180 and buy.Old()
  if row and entry and turn then  -- on watch: by turns
    search.other = not search.other
    if search.other then row = nil end
  end
  if row then return sell.Recheck(row) end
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
  if PostWait() > 0 then  -- the button is off; a key binding or a quick double click still lands here
    if PostWait() > 1 then Say(("Wait %d s: the auction house refuses posts that come too fast."):format(math.ceil(PostWait())), true) end
    return Refresh()
  end
  local row, anyway = Chosen()
  if not row then
    Say("Nothing ticked is ready to post. Tick items in the list or click a line, or click Scan bags.")
    return Refresh()
  end
  if anyway and not row.alt then
    Say("Itemdex has no price for " .. RowName(row) .. ". Type one in the price box, or Skip it.")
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
    Say(row.rough and "One moment: Itemdex looks up what others ask for " .. RowName(row) .. ". Then click Sell."
      or "One moment: the price for " .. RowName(row) .. " is from " .. My.Ago(row.decidedAt) .. ", so it's looked up again. Then click Sell.", true)
    return Refresh()
  end
  local qty = row.commodity and n or 1
  local length, deposit = My.Length(row, qty)
  if deposit and deposit > GetMoney() then
    return Say("You need " .. Money(deposit) .. " for the deposit on " .. RowName(row) .. ".")
  end
  if not search.Free() then  -- (only a key gets here: the button is off then)
    return Say("The auction house is busy for a moment. Press again.", true)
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
  if not row.corner then
    sell.last, sell.waits, sell.loose = row, not row.price or nil, My.Loose(row)
    sell.Passed(row)
  end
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

-- your auctions --------------------------------------------------------------------------------
do  -- auctions

-- What you have up (the Auctions tab), as the auction house itself has it, and how it stands among the others'. One question tells the
-- cheapest of fifty things at once (search.Sums): is that under yours, then somebody asks less. How many do, and by how much, takes a look
-- at each: that's done while you have the tab open. auctions.list has one of these per auction: id (the auction house's number for it), key and
-- kid (its key there, and that as a text), itemID, link, suffix, book (how Itemdex keys it), qty, each, bid, sold, ends and seen (GetTime), a (its
-- line in the record), stack; and of the others': low (the cheapest), front (how many ask less than you), others (how many there are), at
-- (when that was looked up; nil: not yet), rough (only that one question said so, so low or front may be missing), n (how many it said there
-- are, yours too) and due (that's another number now: worth a look).

-- How one stands: "under" (somebody asks less), "tied" (somebody asks the same), "first" (yours is the cheapest), "only" (nobody else has one
-- up), "sold" (its gold is on the way), "over" (its time is up). nil: not known yet.
function auctions.How(m)
  if m.sold then return "sold" end
  if m.ends and GetTime() > m.ends + 60 then return "over" end
  if not (m.at and m.each) then return nil end
  if (m.front or 0) > 0 then return "under" end
  if (m.others or 0) <= 0 then return "only" end
  return m.low and m.low <= m.each and "tied" or "first"
end

function auctions.Under()
  local n = 0
  for _, m in ipairs(auctions.list) do
    if auctions.How(m) == "under" then n = n + 1 end
  end
  return n
end

-- What a search found of a key, whoever asked for it (search.Remember): what that says of yours.
function auctions.Heard(kid, offers, at, rough)
  for _, m in ipairs(auctions.list) do
    if m.kid == kid and m.each and not m.sold and at >= (m.at or -math.huge) then
      local low, front, others = nil, 0, 0
      for _, o in ipairs(offers) do  -- the cheapest first. Yours don't count
        m.stack = o.commodity and true or m.stack
        if o.others > 0 and (o.commodity or not m.suffix or o.suffix == m.suffix) then
          low, others = low or o.price, others + o.others
          if o.price < m.each then front = front + o.others end
        end
      end
      m.low, m.front, m.others, m.at, m.rough, m.due = low, front, others, at, rough or nil, nil
    end
  end
end

-- Yours by their key: { key, kid, low and high (what yours ask), n (how many units), at (the last look), m, m, ... }. Only the keys of which one is `due`.
local function Groups(due)
  local by, all, out = {}, {}, {}
  for _, m in ipairs(auctions.list) do
    local how = auctions.How(m)
    if m.key and m.each and how ~= "sold" and how ~= "over" then
      local g = by[m.kid]
      if not g then
        g = { key = m.key, kid = m.kid, low = m.each, high = m.each, n = 0, at = -math.huge }
        by[m.kid], all[#all + 1] = g, g
      end
      g[#g + 1], g.n, g.low, g.high = m, g.n + m.qty, math.min(g.low, m.each), math.max(g.high, m.each)
      g.at, g.due = math.max(g.at, m.at or -math.huge), g.due or due(m)
    end
  end
  for _, g in ipairs(all) do
    if g.due then out[#out + 1] = g end
  end
  return out
end

-- The answer to that one question. A cheaper one than your cheapest: somebody asks less than you. No more up than you have: nobody else has
-- one. What it can't tell stays as it was, and what's news gets a look of its own (auctions.Look). nil, or the answer to somebody else's
-- question (something in it that wasn't asked for): it didn't work.
local function Summed(part, lines, at)
  local by, asked, works = {}, {}, false
  for _, g in ipairs(part) do asked[g.key.itemID] = true end
  for _, l in ipairs(lines or {}) do
    local k = type(l.itemKey) == "table" and l.itemKey or {}
    if not asked[k.itemID or -1] then works = false break end
    by[search.ID(k)], works = l, true
  end
  auctions.failed = works and 0 or (auctions.failed or 0) + 1
  for _, g in ipairs(works and part or {}) do
    local l = by[g.kid] or {}
    local low, n = tonumber(l.minPrice) or 0, tonumber(l.totalQuantity) or 0
    for _, m in ipairs(low > 0 and g or {}) do
      if low < g.low then
        if m.low ~= low or m.rough or (m.front or 0) == 0 then m.low, m.front, m.others, m.rough = low, 1, math.max(1, n - g.n), true end
        m.at = at
      elseif low == g.low and n <= g.n and l.containsOwnerItem ~= false then
        m.low, m.front, m.others, m.rough, m.at = nil, 0, 0, nil, at
      elseif low == g.low and m.each == low then
        local others = math.max(1, n - g.n)
        if not m.at or m.others ~= others or m.rough or m.front ~= 0 then m.low, m.front, m.others, m.rough = nil, 0, others, true end
        m.at = at
      elseif low > g.high then  -- (it left yours out)
        if m.low ~= low or m.rough or m.front ~= 0 then m.low, m.front, m.others, m.rough = low, 0, math.max(1, n), true end
        m.at = at
      end
      m.due, m.n = m.due or m.n ~= nil and m.n ~= n or nil, n
    end
    for _, m in ipairs(low > 0 and {} or g) do m.due = m.due or (m.others or 0) > 0 or nil end  -- not in the answer, though others had some up
  end
  auctions.asking = auctions.asking and auctions.asking > 1 and auctions.asking - 1 or nil
  if not auctions.asking then auctions.Look() end
end

-- Can that one question be asked, as far as it knows?
local function OneWorks()
  return AH.SearchForItemKeys ~= nil and (auctions.failed or 0) < 2 and (search.failed or 0) < 2
end

-- Does somebody ask less for what's up? Asked when you open the tab, every two minutes while you're on it (auctions.Again), and elsewhere of what
-- it doesn't know yet, or since a while.
function auctions.Check()
  if not ahOpen or auctions.asking or not (settings.autoscan or ui.tab == "mine") then return end
  local old = ui.tab == "mine" and 20 or STALE
  local groups = Groups(function(m) return not m.at or GetTime() - m.at > old end)
  if #groups == 0 or not OneWorks() then return auctions.Look() end
  auctions.asking = math.ceil(#groups / FAST.keys)
  for from = 1, #groups, FAST.keys do
    local part, keys = {}, {}
    for i = from, math.min(#groups, from + FAST.keys - 1) do part[#part + 1], keys[#keys + 1] = groups[i], groups[i].key end
    search.Sums(keys, auctions.token, function(lines, at) Summed(part, lines, at) end)
  end
end

-- With the tab open: a look at each it isn't sure of, those with somebody cheaper first. Then it knows how many are in front of yours, and by how
-- much. (Without that one question: at each, every two minutes.)
function auctions.Look()
  if ui.tab ~= "mine" or not ahOpen then return end
  local old, place = OneWorks() and STALE or 110, {}
  local groups = Groups(function(m) return not m.at or m.rough or m.due or GetTime() - m.at > old end)
  for i, g in ipairs(groups) do
    local how = auctions.How(g[1])
    place[g] = i + (how == "under" and 0 or how and 2000 or 1000)
  end
  table.sort(groups, function(a, b) return place[a] < place[b] end)
  for _, g in ipairs(groups) do
    if not auctions.asked[g.kid] and (auctions.tries[g.kid] or 0) < 3 then
      local function Enough(offers)  -- the pages so far go past your dearest one, and show somebody else's
        local last, other = offers[#offers], false
        for _, o in ipairs(offers) do other = other or o.others > 0 end
        return other and last.price > g.high
      end
      local known = search.Recall(g.key, Enough)
      local news = false  -- something changed since: only a new look tells
      for _, m in ipairs(g) do news = news or m.due end
      if known and known.at > g.at and not search.Old(known.at) and not news then
        auctions.Heard(g.kid, known.offers, known.at)
      else
        auctions.asked[g.kid] = true
        Search(g.key, auctions.token, { enough = Enough, again = true }, function(offers)  -- (what it found: search.Remember told auctions.Heard)
          auctions.asked[g.kid] = nil
          auctions.tries[g.kid] = offers and 0 or (auctions.tries[g.kid] or 0) + 1
          if not offers then auctions.Look() end
        end)
      end
    end
  end
end

-- The auction house's list of what's yours: what's up, and what sold and waits for its mail. Says how many are up.
function auctions.Read()
  local list, old, now, up = {}, {}, GetTime(), 0
  for _, m in ipairs(auctions.list) do old[m.id] = m end
  for i = 1, AH.GetNumOwnedAuctions() or 0 do
    local a = AH.GetOwnedAuctionInfo(i)
    local k, sold = type(a) == "table" and a.itemKey, a and a.status == 1
    if a and not sold then up = up + 1 end
    if type(k) == "table" and k.itemID and a.auctionID then
      local m = not sold and old[a.auctionID] or {}  -- (what's known of it stays)
      local each, left = tonumber(a.buyoutAmount) or 0, tonumber(a.timeLeftSeconds)  -- (of a stack: the price of one)
      m.id, m.key, m.kid, m.itemID, m.sold = a.auctionID, k, search.ID(k), k.itemID, sold or nil
      m.link = type(a.itemLink) == "string" and a.itemLink or m.link
      m.qty, m.each, m.bid = tonumber(a.quantity) or 1, each > 0 and each or nil, (tonumber(a.bidAmount) or 0) > 0 and a.bidAmount or nil
      m.ends, m.band, m.seen = left and not sold and now + left or nil, a.timeLeft, now
      m.suffix = SuffixOf(m.link)
      m.book = Key(m.itemID, m.suffix)
      list[#list + 1] = m
    end
  end
  My.Match(list)
  auctions.list, auctions.readAt, auctions.stale, auctions.savedAt = list, now, nil, nil
  return up
end

-- The list is in (OWNED_AUCTIONS_UPDATED: the game's own window asks for it, too).
function auctions.Arrived()
  local n = auctions.Read()
  My.auctions = n
  if search.job and search.job.kind == "mine" then Finish(search.job, n) end
  auctions.Check()
end

-- You're looking at the tab: the list as it is now, unless it was read a moment ago. `again`: you clicked Look again.
function auctions.Open(again)
  if not ahOpen then return auctions.Load() end
  if again then
    wipe(auctions.tries)
    auctions.failed = nil
    for _, m in ipairs(auctions.list) do m.at = m.at and math.min(m.at, GetTime() - STALE - 1) end
  end
  if again or auctions.stale or GetTime() - (auctions.readAt or -math.huge) > 60 then My.AskAuctions() else auctions.Check() end
end

-- With the tab open it looks again every two minutes by itself (search.Ahead).
function auctions.Again()
  if ui.tab ~= "mine" or GetTime() - math.max(auctions.readAt or 0, auctions.askedAt or 0) < 120 then return false end
  My.AskAuctions()
  return true
end

-- One went up: it's on the list right away, as what the others ask is known. a: its line in the record.
function auctions.Add(p, a)
  local row, now = p.row, GetTime()
  auctions.stale = true  -- asked for anew when you look
  if not (p.auction and row.ahKey) then return end
  auctions.list[#auctions.list + 1] = { id = p.auction, key = row.ahKey, kid = row.id, itemID = row.itemID, link = row.link, suffix = row.suffix, book = row.key,
                                        qty = p.qty, each = p.price, seen = now, ends = now + (DurationHours(p.duration) or 24) * 3600, a = a,
                                        stack = row.commodity or nil }
  if row.offers and row.decidedAt then auctions.Heard(row.id, row.offers, row.decidedAt, row.rough and true) end
end

function auctions.Name(m)
  return Count(m.qty) .. (m.link or ItemName(m.itemID, m.a and m.a.name))
end

-- Off the list: it was taken down, here or in the game's own window. It comes back by mail, without its deposit.
function auctions.Canceled(id)
  local mine = auctions.going and auctions.going.m.id == id
  if mine then auctions.going = nil end
  for i, m in ipairs(auctions.list) do
    if m.id == id then
      local lost = m.a and tonumber(m.a.deposit) or 0
      table.remove(auctions.list, i)
      if My.auctions then My.auctions = math.max(0, My.auctions - 1) end
      if m.a then m.a.down = time() end  -- (the mail that says so is its own: MailAuction)
      My.SetWaiting(My.Waiting() + 1)
      My.TrackSoon()
      Say(("Canceled: %s. It's in your mailbox%s."):format(auctions.Name(m), lost > 0 and (", and its deposit of %s is gone"):format(Money(lost)) or ""), not mine)
      break
    end
  end
  Refresh()
end

-- You clicked Cancel once: for a few seconds the button says Sure?
function auctions.Sure(m)
  return auctions.sure ~= nil and (m == nil or auctions.sure == m.id) and GetTime() - auctions.sureAt < 6
end

-- A line's Cancel button: the first click asks, the second does it. Half a second lies between the two, so a double click cancels nothing.
function auctions.Cancel(m)
  local now, how = GetTime(), auctions.How(m)
  if not ahOpen or buy.state or sell.state or sell.tidy or auctions.going or how == "sold" or how == "over" then return end
  if not auctions.Sure(m) then
    local lost, ok, more = m.a and tonumber(m.a.deposit) or 0, pcall(AH.GetCancelCost, m.id)  -- (that's with a bid on it)
    more = ok and tonumber(more) or 0
    auctions.sure, auctions.sureAt = m.id, now
    for _, s in ipairs({ 0.51, 6.05 }) do C_Timer.After(s, function() Refresh() end) end
    Say(("Take down %s? It comes back by mail, without its deposit%s%s. Click Sure? to do it."):format(auctions.Name(m),
      lost > 0 and " of " .. Money(lost) or "", more > 0 and (", and it costs you %s more"):format(Money(more)) or ""), true)
    return Refresh()
  end
  if now - auctions.sureAt < 0.5 then return end
  if not search.Free() then return Say("One moment: the auction house is busy. Click again.", true) end
  auctions.sure = nil
  if AH.CanCancelAuction and not AH.CanCancelAuction(m.id) then
    auctions.Open(true)
    Say(auctions.Name(m) .. " can't be taken down: it just sold, or its time is up.", true)
    return Refresh()
  end
  local going = { m = m }
  auctions.going = going
  local ok, err = pcall(AH.CancelAuction, m.id)
  if not ok then
    auctions.going = nil
    Say("Taking down " .. auctions.Name(m) .. " failed: " .. tostring(err))
  else
    C_Timer.After(WAIT, function()
      if auctions.going ~= going then return end
      auctions.going = nil
      Say("No answer from the auction house about " .. auctions.Name(m) .. ". Looking at how things stand now.", true)
      auctions.Open(true)
      Refresh()
    end)
  end
  Refresh()
end

-- The auction house wouldn't (AUCTION_HOUSE_SHOW_ERROR).
function auctions.Refused(err)
  local m = auctions.going.m
  auctions.going = nil
  Say("The auction house didn't take down " .. auctions.Name(m) .. ": " .. ErrorText(err), true)
  auctions.Open(true)
end

-- A click on a line: the card shows it. Twice: the game's own window looks for that thing.
function auctions.Clicked(m)
  local now = GetTime()
  local twice = ui.clicked == m.id and now - ui.clickedAt < 0.5
  ui.clicked, ui.clickedAt, auctions.chosen = not twice and m.id or nil, now, m.id
  if twice and ahOpen then
    local name = ItemName(m.itemID, m.a and m.a.name)
    Say(ui.LookFor({ item = m.itemID, name = name }) and "The auction house's own window looks for " .. name .. " now."
      or "Look for " .. name .. " in the auction house's own window.", true)
  end
  Refresh()
end

-- You came or left: what was asked no longer counts. What's known of yours stays.
function auctions.Reset()
  auctions.token = NewToken(auctions.token)
  auctions.asking, auctions.askedAt, auctions.sure, auctions.going, auctions.failed, auctions.chosen = nil, nil, nil, nil, nil, nil
  auctions.asked, auctions.tries = {}, {}
end

-- For the website's Your auctions page, and for this tab after a /reload: what was up when it was last read, and how each stood. (Times: as time() has them.)
function auctions.Save()
  if not auctions.readAt then return end
  local d, list, shift = Data(), {}, time() - GetTime()
  local function At(t) return t and math.floor(t + shift + 0.5) or nil end
  for _, m in ipairs(auctions.list) do
    list[#list + 1] = { id = m.id, item = m.itemID, link = m.link, key = m.book, qty = m.qty, each = m.each, sold = m.sold, ends = At(m.ends), seen = At(m.seen),
                        low = m.low, front = m.front, others = m.others, at = At(m.at), rough = m.rough, stack = m.stack }
  end
  settings.up[Who()] = { t = At(auctions.readAt), house = d and d.house or nil, list = list }
end

function auctions.Load()
  local saved = settings.up[Who()]
  if auctions.readAt or #auctions.list > 0 or type(saved) ~= "table" or type(saved.list) ~= "table" then return end
  local shift = GetTime() - time()
  local function At(t) return tonumber(t) and t + shift or nil end
  for _, x in ipairs(saved.list) do
    if type(x) == "table" and x.id and x.item and not x.sold and (tonumber(x.ends) or 0) > time() then
      auctions.list[#auctions.list + 1] = { id = x.id, kid = "", itemID = x.item, link = x.link, suffix = SuffixOf(x.link), book = x.key, qty = tonumber(x.qty) or 1,
                                            each = tonumber(x.each), ends = At(x.ends), seen = At(x.seen), low = tonumber(x.low), front = tonumber(x.front),
                                            others = tonumber(x.others), at = At(x.at), rough = x.rough, stack = x.stack }
    end
  end
  My.Match(auctions.list)
  auctions.savedAt = tonumber(saved.t)
end
end  -- auctions

-- your bank ------------------------------------------------------------------------------------
do  -- bank

-- What's in your bank, as you last saw it (settings.bank: My.ReadBank), what of that sells now, and moves between it and your bags: many
-- things a click, as the game's own sort button does. bank.rows has one of these per kind of thing: what a line of the Sell list has
-- (sell.Reprice fills it in), saved (its line in settings.bank), held (what's noted of it: My.HeldList), lowAt (when others asked that, as
-- time() has it), sells (it can go up as soon as you take it out) and waits (you left it unsold at that price not long ago). bank.count: how
-- many things that is, a stack being one; bank.sells: how many of those sell now.
-- bank.move: a move that's going on. bank.token, askedAt, failed: what's asked of the auction house.
local bank = { rows = {}, sells = 0, count = 0 }
My.bank = bank

-- Something changed: the list is worked out anew when somebody looks.
function bank.Changed() bank.at = nil end

-- The cheapest anyone else asks for one (0: nobody has one up), and since when that's known: what Itemdex saw at the auction house, or what the
-- website did (Data.lua), whichever is newer. nil: neither knows.
local function Low(key, e)
  local d, seen = Data(), type(e) == "table" and tonumber(e.lowAt) or nil
  local listed = d and type(d.low) == "table" and tonumber(d.listed) or nil
  if seen and seen >= (listed or 0) then return tonumber(e.low) or 0, seen end
  if listed then return tonumber(d.low[key]) or 0, listed end
  return nil
end

-- One line for each kind of thing in it, what sells now on top, the dearest first.
function bank.Rows()
  if bank.at and GetTime() - bank.at < 60 then return bank.rows end
  local saved, items, d = settings.bank[Who()], My.HeldList().items, Data()
  bank.at, bank.sells, bank.count = GetTime(), 0, 0
  wipe(bank.rows)
  for key, b in pairs(type(saved) == "table" and type(saved.items) == "table" and saved.items or {}) do
    local id, suffix = strsplit(":", key)
    id, suffix = tonumber(id), tonumber(suffix)
    if id and type(b) == "table" and not My.Leaves(key, id) then
      local e = type(items[key]) == "table" and items[key] or nil
      local row = { key = key, itemID = id, suffix = suffix, link = b.link, count = tonumber(b.n) or 1, commodity = b.stack and true or false,
                    state = "ready", saved = b, held = e }
      local low, at
      if d then low, at = Low(key, e) end
      if low then
        row.lowAt = at
        row.offers = low > 0 and { { commodity = row.commodity, itemID = id, suffix = suffix, price = low, qty = 1, others = 1 } } or {}
        sell.Reprice(row, row.offers)
        local was, wasAt = e and tonumber(e.was), e and tonumber(e.wasAt) or 0
        if was and time() - wasAt < FAST.rest and row.price and row.price < was * FAST.better then row.waits = was end
        row.sells = row.price ~= nil and not row.waits and settings.sell[key] ~= false
      end
      local things = row.commodity and 1 or row.count
      bank.count, bank.sells = bank.count + things, bank.sells + (row.sells and things or 0)
      bank.rows[#bank.rows + 1] = row
    end
  end
  table.sort(bank.rows, function(a, b)
    if (a.sells or false) ~= (b.sells or false) then return a.sells or false end
    local x, y = a.price or a.alt or 0, b.price or b.alt or 0
    if x ~= y then return x > y end
    return a.key < b.key
  end)
  return bank.rows
end

-- At the auction house: what the things in your bank go for now, all in one question (search.Sums), once a visit and when that's ten minutes
-- old. true: it asked. What the answer doesn't tell for sure (one of those up is yours, say) stays as it was known.
function bank.Ask()
  if not ahOpen or not AH.SearchForItemKeys or (search.failed or 0) >= 2 or (bank.failed or 0) >= 2 then return false end
  if bank.askedAt and not search.Old(bank.askedAt) then return false end
  bank.askedAt = GetTime()
  local all, common = {}, search.Common()
  for _, row in ipairs(bank.Rows()) do
    local ah, k = row.held and row.held.ah or row.saved.ah, nil
    if type(ah) == "table" then
      k = { itemID = ah[1], itemLevel = ah[2], itemSuffix = ah[3], battlePetSpeciesID = 0 }
    elseif row.commodity and AH.MakeItemKey then
      k = AH.MakeItemKey(row.itemID)
    end
    if k and not (row.suffix and ((tonumber(k.itemSuffix) or 0) == 0 or (tonumber(k.itemLevel) or 0) == 0)) and row.held and time() - (tonumber(row.held.lowAt) or 0) > STALE then
      all[#all + 1] = { key = k, id = search.ID(k), row = row }
    end
  end
  for from = 1, #all, FAST.keys do
    local part, keys, has = {}, {}, not common
    for i = from, math.min(#all, from + FAST.keys - 1) do
      part[#part + 1], keys[#keys + 1] = all[i], all[i].key
      has = has or all[i].key.itemID == common.itemID
    end
    if not has then keys[#keys + 1] = common end
    search.Sums(keys, bank.token, function(lines, at)
      local by, other = search.Answer(part, lines)
      bank.failed = by and 0 or (bank.failed or 0) + 1
      for _, x in ipairs(by and part or {}) do
        local l = by[x.id]
        local n, low = l and tonumber(l.totalQuantity) or 0, l and tonumber(l.minPrice) or 0
        if n == 0 and not other[x.key.itemID] or n > 0 and low > 0 and not l.containsOwnerItem then My.Saw(x.row.key, n > 0 and low or nil, at) end
      end
      bank.Changed()
    end)
  end
  return #all > 0
end

-- You came to the auction house, or left it.
function bank.Reset()
  bank.token = NewToken(bank.token)
  bank.askedAt, bank.failed = nil, nil
  bank.Changed()
end

-- The numbers of your bags. `all`: with the one that only takes reagents.
local function Bags(all)
  local out = {}
  for bag = 0, all and NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do out[#out + 1] = bag end
  return out
end

-- Free places in your bags (`own`), or in your bank. A bag that only takes some things doesn't count.
function bank.Room(own)
  local n = 0
  for _, bag in ipairs(own and Bags() or My.BankBags()) do
    local ok, free, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
    if ok and (tonumber(family) or 0) == 0 then n = n + (tonumber(free) or 0) end
  end
  return n
end

-- Is it made by magic, and gone again when you log out: a mana gem, a healthstone? Its tooltip says so.
local magic = {}
local function Conjured(id, link)
  if magic[id] == nil then
    local ok, data = pcall(function() return C_TooltipInfo.GetHyperlink(link) end)
    if not (ok and type(data) == "table" and type(data.lines) == "table") then return false end
    local found = false
    for _, line in ipairs(data.lines) do
      if line.leftText == RETRIEVING_ITEM_INFO then return false end  -- not known yet
      found = found or type(ITEM_CONJURED) == "string" and line.leftText == ITEM_CONJURED
    end
    magic[id] = found
  end
  return magic[id]
end

-- Why a thing stays in your bags when the rest goes to your bank: "bound" (to you), "yours" (your Don't touch list), "vendor" (junk, or a vendor
-- pays more for it than the auction house), "quest", "corner" (its own tab sells it) or "magic". nil: it goes.
local function Stays(c, key, theirs)
  if c.isBound then return "bound" end
  if My.Leaves(key, c.itemID) then return "yours" end
  if c.quality == 0 or settings.vendor[key] then return "vendor" end
  local class = select(6, C_Item.GetItemInfoInstant(c.itemID))
  if class == 12 or class == 13 then return "quest" end  -- (and keys)
  if (theirs[key] or 0) > 0 then
    theirs[key] = theirs[key] - 1  -- (so many of them: another one is yours)
    return "corner"
  end
  if class == 0 and Conjured(c.itemID, c.hyperlink) then return "magic" end
  return nil
end

-- What a click moves: the slots, in the order they go. how: "in" (from your bags to your bank), or out of it: "sells" (what sells now), "all", or
-- "one" (only `key`). The second result: how many stay, and why (Stays).
function bank.Plan(how, key)
  local out, stays, place, theirs, c = {}, {}, {}, {}, corner.Now()
  for i, row in ipairs(how ~= "in" and bank.Rows() or {}) do
    if how == "all" or how == "sells" and row.sells or how == "one" and row.key == key then place[row.key] = i end
  end
  for k, n in pairs(c and corner.Books(c).left or {}) do theirs[k] = n end
  for _, bag in ipairs(how == "in" and Bags(true) or My.BankBags()) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local x = C_Container.GetContainerItemInfo(bag, slot)
      if x and x.itemID and x.hyperlink then
        local k, why = Key(x.itemID, SuffixOf(x.hyperlink)), nil
        if how == "in" then why = Stays(x, k, theirs) elseif x.isBound or not place[k] then why = "bank" end
        if why then
          stays[why] = (stays[why] or 0) + 1
        else
          out[#out + 1] = { bag = bag, slot = slot, id = x.itemID, link = x.hyperlink, n = x.stackCount or 1, locked = x.isLocked, place = place[k] or 0 }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.place ~= b.place then return a.place < b.place end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end)
  return out, stays
end

-- Done, or it can't go on. why: "full", "held" (there's something on your cursor), "stuck", or nil: everything is where it should be.
local function Finish(why)
  local run = bank.move
  bank.move = nil
  My.ReadBank()
  bank.Changed()
  local left = #bank.Plan(run.how, run.key)
  local moved, text = math.max(0, run.total - left), nil
  local things = ("%d thing%s "):format(moved, moved == 1 and "" or "s")
  if run.how == "in" then
    local room, waits = bank.Room(true), My.Waiting() > 0
    text = moved > 0 and (things .. "put away. Your bags have %d free place%s now%s"):format(room, room == 1 and "" or "s", waits and ": get your mail." or ".")
      or "Nothing went into your bank."
    if why == "full" then text = text .. (" Your bank is full: %d didn't fit."):format(left) end
  else
    text = moved > 0 and things .. "taken out." .. (run.how ~= "all" and " Put " .. (moved == 1 and "it" or "them") .. " up at the auction house." or "")
      or "Nothing came out of your bank."
    if why == "full" then text = text .. (" Your bags are full: %d %s still in your bank."):format(left, left == 1 and "is" or "are") end
  end
  if why == "held" then text = text .. " Stopped: you're holding something." end
  if why == "stuck" then text = text .. " The rest wouldn't move: click again." end
  Say(text, frame:IsShown())
  My.TrackSoon()
  if Refresh then Refresh() end
end

-- A few at a time, as the game locks a thing while it moves: onto a part stack of the same if there's one, else to a free place. What's on its
-- way counts: a free place it was sent to isn't used again, and a part stack waits for the one before it.
local function Step()
  local run, now = bank.move, GetTime()
  if not run then return end
  if CursorHasItem and CursorHasItem() then return Finish("held") end
  local from = bank.Plan(run.how, run.key)
  if #from == 0 then return Finish() end
  if #from ~= run.left then run.left, run.since = #from, now end
  if now - run.since > 5 then return Finish("stuck") end
  local empty, part, on, moved, waits = {}, {}, {}, 0, false
  for _, bag in ipairs(run.how == "in" and My.BankBags() or Bags()) do
    local ok, _, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
    for slot = 1, ok and (tonumber(family) or 0) == 0 and C_Container.GetContainerNumSlots(bag) or 0 do
      local c, at = C_Container.GetContainerItemInfo(bag, slot), bag * 1000 + slot
      if not c then
        if now - (run.used[at] or -math.huge) > 3 then empty[#empty + 1] = { bag = bag, slot = slot, at = at } else waits = true end
      elseif c.itemID and c.hyperlink and not c.isBound and (c.stackCount or 1) < My.StackOf(c.itemID) then
        if c.isLocked then on[c.hyperlink] = true else part[c.hyperlink] = part[c.hyperlink] or { bag = bag, slot = slot, at = at } end
      end
    end
  end
  for _, f in ipairs(from) do
    local some = f.n < My.StackOf(f.id)
    if f.locked or some and (on[f.link] or not part[f.link] and now - (run.sent[f.link] or -math.huge) < 1) then
      waits = true
    elseif moved < 10 then
      local to = some and part[f.link] or nil
      if to then part[f.link] = nil else to = table.remove(empty, 1) end
      if to then
        moved, run.used[to.at] = moved + 1, now
        if some then on[f.link], run.sent[f.link] = true, now end
        C_Container.PickupContainerItem(f.bag, f.slot)
        C_Container.PickupContainerItem(to.bag, to.slot)
        if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
      end
    end
  end
  if moved == 0 and not waits then return Finish("full") end
  C_Timer.After(0.25, function()
    if bank.move ~= run then return end
    local ok, err = pcall(Step)
    if not ok then
      bank.move = nil
      Say("error: " .. tostring(err))
    end
  end)
end

-- One click: starts that move (bank.Plan says which are possible).
function bank.Go(how, key)
  if bank.move or sell.tidy or sell.state or buy.state then return end
  if not My.banking then return Say("Open your bank first.", true) end
  if CursorHasItem and CursorHasItem() then return Say("Put down what you're holding first.", true) end
  local total = #bank.Plan(how, key)
  if total == 0 then return Say(how == "in" and "Nothing in your bags to put away." or "There's nothing to take out.", true) end
  bank.move = { how = how, key = key, total = total, since = GetTime(), used = {}, sent = {} }
  Say(how == "in" and "Putting things away..." or "Taking things out...", true)
  Step()
  Refresh()
end

-- The bank closed in the middle of it.
function bank.Stop()
  if not bank.move then return end
  bank.move = nil
  Say("Stopped, as your bank closed. Some things may still be where they were.")
end
end  -- bank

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

-- Where a line's four columns end, seen from its right side, and how wide they are, on each tab that has some. On Buy and Auctions they
-- leave room for the line's own button. room: how much of the line they take, the button and all.
local bank = My.bank
ui.LOOK = { held = true, worth = true, mine = true, bank = true, leave = true }  -- tabs to look at: the big button goes back to selling
ui.columns = { sell = { { -256, 92 }, { -160, 92 }, { -64, 92 }, { -4, 56 }, side = -4, room = 352 },
               buy = { { -272, 92 }, { -192, 76 }, { -112, 76 }, { -52, 56 }, side = -52, room = 368, button = 44 },
               mine = { { -212, 88 }, { -120, 88 }, { -60, 56 }, { -60, 1 }, side = -60, room = 304, button = 54 },
               bank = { { -212, 88 }, { -120, 88 }, { -60, 56 }, { -60, 1 }, side = -60, room = 304, button = 54 },
               leave = { { -76, 1 }, { -76, 1 }, { -76, 1 }, { -76, 1 }, side = -76, room = 76, button = 66 },
               held = { { -152, 1 }, { -152, 1 }, { -92, 56 }, { -4, 84 }, side = -4, room = 152 } }
ui.GOLD = { 1, 0.82, 0 }  -- the next one's color
function ui.Fit(row, how)
  if row.fit == how then return end
  row.fit = how
  local x = ui.columns[how]
  for c = 1, 4 do
    row.cols[c]:SetSize(x[c][2], 12)
    row.cols[c]:SetPoint("BOTTOMRIGHT", x[c][1], 2)
  end
  row.side:SetPoint("TOPRIGHT", x.side, -2)
  if x.button then row.buy:SetWidth(x.button) end
end

-- The Buy list, all of it: what's up at your prices, in the order Buy takes it, then what's still to be looked up, then what there's
-- nothing cheap enough of, and why. Each with what it costs, what it should sell for, about what that leaves you, and how many sell a day.
local function BuyLines(d)
  local out, seen, nextOffer = {}, {}, NextOffer()
  local none = GREY .. "–|r"
  local function Worth(e, n, cost)
    local sells, makes = tonumber(e.sells), buy.Makes(e, n, cost)
    return sells and Money(My.Round(sells * n)) or none, makes and buy.MakesText(makes) or none, My.PaceText(e.item, e.suffix) or none
  end
  for _, o in ipairs(buy.offers) do
    local e, qty, total, why = o.entry, Fit(o)
    local n, cost = qty > 0 and qty or o.qty, qty > 0 and total or o.total
    local sells, makes, pace = Worth(e, n, cost)
    if o.level == nil then o.level = My.ItemLevel(o.link, e.item) end
    out[#out + 1] = { icon = Icon(e.item), name = Count(n) .. OfferName(o), level = o.level,
                      detail = ui.Level(o.level, n > 1 and (GREY .. "at|r " .. Money(cost / n)) or nil), cols = { Money(cost), sells, makes, pace },
                      side = why and (GREY .. why .. "|r") or not buy.Here(o) and (GREY .. My.Ago(o.at) .. "|r")
                        or buy.New(o) and (GREEN .. "just in!|r") or e.live and (GREEN .. "found live|r") or nil,
                      link = o.link, itemID = e.item, isNext = o == nextOffer, dim = qty == 0, offer = o }
    seen[e] = true
  end
  for _, n in ipairs(buy.notes) do seen[n.entry] = true end
  for _, e in ipairs(d and Picked(d).shopping or {}) do
    if not seen[e] and (buy.todo[e] or not buy.scanned) and buy.Kind(e) == "want" then
      local n, looking = Wanted(e), buy.todo[e]
      local sells, makes, pace = Worth(e, n, e.max * n)
      out[#out + 1] = { icon = Icon(e.item), name = Count(n) .. buy.Name(e), mark = looking and MARK_WAIT or nil,
                        detail = looking and (GREY .. "looking it up|r") or nil,
                        cols = { GREY .. "max " .. Money(My.Round(e.max * n)) .. "|r", sells, makes, pace },
                        itemID = e.item, isNext = e == buy.want, dim = looking, entry = e }
    end
  end
  for _, n in ipairs(buy.notes) do
    out[#out + 1] = { icon = Icon(n.entry.item), name = buy.Name(n.entry), detail = GREY .. n.text .. "|r", itemID = n.entry.item, dim = true,
                      entry = n.entry }
  end
  return out
end

-- When the alarm rings, in words.
function ui.AlarmText()
  local x = buy.live.On()
  if not buy.live.Sound() then return "Your alarm is off: what comes in just goes on top of the list." end
  return x and ("The alarm rings when something comes in that leaves you %s or more."):format(Money(buy.live.Least(x)))
    or "The alarm rings when something cheap comes in."
end

-- What the live look does, in words: line by line, for the tooltip over the list and for /itemdex live.
function ui.LiveLines()
  local live, d, out = buy.live, Data(), {}
  local x, last, sum = live.On(), live.last, live.sum
  out[1] = "Itemdex looks for bargains itself, too: with this tab open it goes through all weapons and armor at the auction house, again and again, "
    .. "about once a minute. What's worth buying by the rule of the website's list, but isn't on it, goes on the list as \"found live\"."
  if live.look and live.rounds == 0 then
    out[2] = ("Its first look is at %d%%. Then it's on watch: %s"):format(live.Progress() * 100, ui.AlarmText())
  elseif not x then
    out[2] = not settings.live and "It's switched off: /itemdex live on." or not d and "It needs prices first."
      or type(d.live) ~= "table" and "Your prices are from before it could do that: click Refresh for new ones."
      or not Picked(d).auto and "It only does that for the list called Fast money." or "Your prices are too old for it: click Refresh for new ones."
  elseif not settings.autoscan then
    out[2] = "You have /itemdex autoscan off, so it looks once for each click on Scan list, and doesn't stay on watch."
  elseif live.Spend() <= 0 then
    out[2] = "There's no gold you can spend right now, so it isn't looking."
  elseif live.rounds > 0 then
    out[2] = (live.Held() and "It's on watch, but waits a moment: you searched for something in the auction house's own window. " or "It's on watch: round "
      .. live.rounds .. ". ") .. ui.AlarmText()
  end
  if last then
    out[#out + 1] = ("The last round, at %s: %s things on %d pages in %d seconds, %d looked at closely, %d found%s."):format(date("%H:%M", last.t),
      My.Thousands(last.things), last.pages, last.secs, last.looks, last.found, last.why and " (then the auction house gave no answer)" or "")
  end
  if sum.rounds > 0 then
    out[#out + 1] = ("On watch for %d min: it rang %s, you bought %d of those, and %d went before."):format(math.ceil(live.secs / 60),
      sum.rang == 1 and "once" or sum.rang .. " times", sum.got, sum.gone)
  end
  if sum.wait then
    out[#out + 1] = ("The auction house answers in %.1f seconds%s."):format(sum.wait, sum.slow > 0
      and (". It was slow %s, so Itemdex asked less often"):format(sum.slow == 1 and "once" or sum.slow .. " times") or "")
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
  local live, how = buy.live, ""
  if live.look and live.rounds == 0 then
    how = (GREY .. " · looking for more: %d%%|r"):format(live.Progress() * 100)
  elseif live.Watching() then
    how = GREY .. (live.Held() and " · waits: your own search" or (" · on watch, round %d"):format(live.rounds)) .. "|r"
  end
  return (buy.scanned and "%d to buy" or "%d on your list"):format(buy.scanned and n or #lines) .. how .. list
end

-- The same as a text, for the column (nil: no telling).
local function LineAverage(row)
  local avg, mark = My.LineAverage(row)
  if not avg then return nil end
  return mark == "?" and GREY .. "?" .. Money(avg) .. "|r" or mark .. Money(avg)
end

-- Each line: its name, and at its end how long you've had it; under that its mark, its item level, then three prices:
-- what it goes up at today (grey: only if you post it anyway), the cheapest someone else asks now, and its average; and last
-- how many of it sell a day. Why lives in the line's tooltip.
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
      cols = { list, lowest, LineAverage(row) or none, My.PaceText(row.itemID, row.suffix) or none }
      mark = row.price and MARK_YES or MARK_NO
    end
    if row.level == nil then row.level = My.ItemLevel(row.link, row.itemID) end
    local since = row.state ~= "posted" and row.state ~= "gone" and My.Since(row.key) or nil
    local age = since and My.HadFor(since) or nil
    if age and row.new then age = GREEN .. "new|r" .. (time() - since >= 3600 and " " .. age or "") end  -- in your bags: you may have had it longer
    out[#out + 1] = { icon = row.icon, name = Count(units) .. RowName(row), detail = ui.Level(row.level, detail), mark = mark,
                      side = age, level = row.level, cols = cols, link = row.link, itemID = row.itemID, isNext = row == nextRow, row = row,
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
        if #same < 3 then same[#same + 1] = Money(o.price) .. (row.rough and o.qty > 1 and (", the cheapest of %d"):format(o.qty) or "") end
      else
        local name = (o.suffix and type(d.suffixes) == "table" and d.suffixes[o.suffix]) or "no suffix"
        if not bySuffix[name] or o.price < bySuffix[name] then bySuffix[name] = o.price end
      end
    end
  end
  Line("Listed by others now: ", #same > 0 and table.concat(same, ", ") or "none")
  local avg, about = My.Middle(row)
  if settings.patient then avg, about = Average(row.itemID, row.suffix), false end
  Line("Its average: ", avg and (about and ("about " .. Money(avg) .. " (too few sold last week to know)") or Money(avg)) or "none yet")
  local pace = My.PaceWords(row.itemID, row.suffix)
  if pace then Line("Sold a day: ", pace) end
  -- what it's worth, and what that comes from: so you needn't look any of it up
  local j = settings.patient and {} or My.Judge(row)
  if j.down or j.up then
    Line("Worth about: ", Money(My.Round(j.value)) .. ", going by:")
    if j.own then Line(j.like and "  what gear with the same stats is listed at: " or "  what it's usually listed at: ", Money(j.own)) end
    for _, x in ipairs({ j.down or false, j.up or false }) do
      if x then Line(("  the same suffix, level %d: "):format(x.level), Money(x.price)) end
    end
  elseif j.own then
    Line("Usually listed at: ", Money(j.own))
  end
  local pays = My.VendorPays(row.itemID)
  if pays > 0 then Line("A vendor pays: ", Money(pays)) end
  local had = ui.HeldText(row.key)
  if row.new then GameTooltip:AddLine("New in your bags since you were here last.", 0.4, 1, 0.4) end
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
  local qty, sells = o and Fit(o) or 0, tonumber(e.sells)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(sells and "Why buy it" or "On your list", 0.4, 0.8, 1)
  if o then TipLine((buy.Here(o) and "Costs now: " or ("Cost %s: "):format(My.Ago(o.at))), Money(o.total / math.max(1, o.qty)) .. " each") end
  if e.live then TipLine("Found live: ", "by Itemdex itself, " .. My.Ago(o and o.at or e.at) .. ". It wasn't on the website's list") end
  TipLine("Worth buying up to: ", Money(e.max) .. " each")
  if sells then TipLine("Should sell for about: ", Money(sells) .. " each") end
  local each = buy.Makes(e, 1, o and o.total / math.max(1, o.qty) or e.max)
  if each then
    TipLine(o and "You'd make: " or "You'd make, at that price: ", ("%s each, once it's sold: that's after the auction house's %d%%"):format(
      buy.MakesText(each), My.Cut(Data()) * 100 + 0.5))
  end
  local chance = tonumber(e.chance)
  if chance then TipLine("How often it sells: ", ("%d in 10 within a day"):format(math.max(1, math.floor(chance * 10 + 0.5)))) end
  local pace = My.PaceWords(e.item, e.suffix)
  if pace then TipLine("Sold a day: ", pace) end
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
      or ("How it sets List today: %s under the cheapest other seller. Does that one ask less than the average? Then it waits. (A hair "
      .. "less is fine: %d%%, or %d%% for what stacks.) Nobody else sells one? Then it's scarce: double what it's worth, or half more over level %d and "
      .. "for things without a suffix. It came back unsold and there's still nobody? Then what it's worth.\nWhat a green is worth: what it "
      .. "sold for last week. Too few sold? Then what it's usually listed at and what the same suffix goes for a level down and a level up, "
      .. "the cheaper one counting for more."):format(Money(settings.undercut), (1 - FAST.near) * 100 + 0.5, (1 - FAST.stacks) * 100 + 0.5, FAST.young),
    ("Lowest now: the cheapest anyone else asks for this very item. Average: what the middle one of last week's sales went "
      .. "for (~: an estimate, as too few sold to know; ?: a rough guess from gear with the same suffix up to %d levels lower, "
      .. "which only a grey Post anyway price leans on)."):format(SIMILAR_LEVELS),
    "Sold a day: how many of these sell a day here, by the last 7 days. 0.5: one every two days. 0: none did, so it may take a while.",
    "The lit line is the next one: the card under the list shows it, and each click of Sell puts one up and goes on to the line below.",
    "Click any line, ticked or not, to start there, X or not (at its grey price). Click it again to let go.",
    "At the end of each line: how long you've had it. Click a column's name to sort by it.",
    "Know better? Type your own price for the one that's next in the box, or use +10% and -10%. When nobody else sells it, Itemdex remembers "
      .. "that for the item.",
    not settings.patient and ("To a vendor: one pays %d%% or more of the price it would go up for, so the auction house would leave you less, after its "
      .. "fees and the wait."):format(FAST.vendor * 100 + 0.5) or nil,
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
  Place(e.bank, "in your bank")
  return table.concat(parts, ", ")
end

local function HeldLines()
  local out = {}
  for key, e in pairs(My.HeldList().items) do
    local since, n = My.Since(key), tonumber(e.n) or 0
    if since and n > 0 and e.sale then
      local name, level = type(e.link) == "string" and e.link or ItemName(e.id), My.ItemLevel(e.link, e.id)
      local id, suffix = strsplit(":", key)
      out[#out + 1] = { icon = Icon(e.id), name = Count(n) .. name, level = level, key = key, since = since,
                        n = n, held = e, link = e.link, itemID = e.id,
                        cols = { "", "", My.PaceText(tonumber(id), tonumber(suffix)) or GREY .. "–|r", My.HadFor(since) },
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
  local pace = My.PaceWords(tonumber(id), tonumber(suffix))
  if pace then TipLine("Sold a day: ", pace) end
  if (line.held.bag or 0) > 0 then GameTooltip:AddLine("Click to find it in the Sell list.", 0.6, 0.6, 0.6, true) end
end

-- The Bank tab: what's in your bank, what sells now on top. Its lines say what the Sell list's do, but for the lowest, and have a button to take
-- that one out.
function bank.Lines()
  local out, none = {}, GREY .. "–|r"
  for _, row in ipairs(bank.Rows()) do
    if row.level == nil then row.level = My.ItemLevel(row.link, row.itemID) end
    local since = My.Since(row.key)
    local list = row.price and (row.sells and Money(row.price) or GREY .. Money(row.price) .. "|r") or row.vendor and "|cffffd100to a vendor|r"
      or row.alt and GREY .. (row.guessed and "?" or "") .. Money(row.alt) .. "|r" or none
    out[#out + 1] = { icon = Icon(row.itemID), name = Count(row.count) .. RowName(row), link = row.link, itemID = row.itemID, level = row.level,
                      detail = ui.Level(row.level, nil), mark = row.sells and MARK_YES or row.offers and MARK_NO or MARK_WAIT, banked = row,
                      side = since and My.HadFor(since) or nil, cols = { list, LineAverage(row) or none, My.PaceText(row.itemID, row.suffix) or none, "" },
                      isNext = row.key == bank.chosen }
  end
  return out
end

-- Over them: how many, how many sell now, and what they'd bring. And when that was, when you're not at your bank.
function bank.Summary(lines)
  local saved = settings.bank[Who()]
  if type(saved) ~= "table" then return "Open your bank once: then what's in it shows here, and Itemdex watches its prices." end
  local worth, seen = 0, GREY .. (" · seen %s|r"):format(time() - (tonumber(saved.t) or 0) < 60 and "just now" or Since(saved.t))
  if My.banking then seen = saved.slots and (" · %d of %d places free"):format(saved.free or 0, saved.slots) or "" end
  if #lines == 0 then return "Nothing for sale in your bank" .. seen end
  for _, line in ipairs(Data() and lines or {}) do worth = worth + select(2, My.Sum({ [line.banked.key] = line.banked.saved })) end
  return ("%d thing%s for sale in your bank · %s%d sell%s now|r · they'd bring about %s"):format(bank.count, bank.count == 1 and "" or "s", bank.sells > 0 and GREEN or GREY, bank.sells,
    bank.sells == 1 and "s" or "", Money(My.Round(worth))) .. seen
end

-- Why some things stay with you, in words: "3 on your Don't touch list, 2 for a vendor".
bank.WHY = { { "yours", "on your Don't touch list" }, { "vendor", "for a vendor" }, { "corner", "for your corner" }, { "quest", "for quests, or keys" }, { "magic", "conjured" },
             { "bound", "bound to you" } }
function bank.Stay(stays)
  local parts = {}
  for _, x in ipairs(bank.WHY) do
    if (stays[x[1]] or 0) > 0 then parts[#parts + 1] = stays[x[1]] .. " " .. x[2] end
  end
  return table.concat(parts, ", ")
end

function bank.Preview(plan, stays)
  if bank.move then
    local left = #bank.Plan(bank.move.how, bank.move.key)
    return (bank.move.how == "in" and "Putting things in your bank: %d to go..." or "Taking things out of your bank: %d to go..."):format(left)
  end
  local n, some, known = bank.sells, #bank.Rows() > 0, false
  for _, row in ipairs(bank.rows) do known = known or row.offers ~= nil end
  local text = n > 0 and ("%d thing%s in your bank sell%s now%s"):format(n, n == 1 and "" or "s", n == 1 and "s" or "",
      My.banking and ": take " .. (n == 1 and "it" or "them") .. " out, and put " .. (n == 1 and "it" or "them") .. " up." or ".")
    or known and "Nothing in your bank sells for enough right now. Itemdex watches its prices for you."
    or some and "What it goes for now, Itemdex sees at the auction house." or "Nothing for sale is in your bank."
  if My.banking then
    local stay = bank.Stay(stays)
    return text .. "\n" .. GREY .. (plan == 0 and "Nothing in your bags to put away." or "Bags full? Put it all away, then get your mail.")
      .. (stay ~= "" and " Stays with you: " .. stay .. "." or "") .. "|r"
  end
  return text .. "\n" .. GREY .. "At your bank it opens by itself: one click puts everything away, one takes out what sells.|r"
end

-- Under the item's own tooltip: would it sell, for what, and why not.
function bank.Tooltip(row)
  local yes, no, low = "|T" .. MARK_YES .. ":0|t ", "|T" .. MARK_NO .. ":0|t ", row.offers and CheapestOther(row, row.offers)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(row.sells and yes .. "Sells now: take it out" or row.vendor and no .. "For a vendor" or row.offers and no .. "It waits in your bank"
    or "In your bank", 0.4, 0.8, 1)
  if row.waits then
    TipLine("Why: ", ("you left it unsold at %s. It's back among what sells when it brings a fifth more, or after two days"):format(Money(row.waits)))
  elseif row.price and settings.sell[row.key] == false then
    TipLine("Why: ", "you unticked it on the Sell tab")
  elseif row.price then
    TipLine("It would go up at: ", Money(row.price) .. (row.reason and ", " .. row.reason or ""))
  else
    TipLine("Why: ", row.offers and tostring(row.reason or "?") or "no prices to go by yet")
  end
  if row.offers then TipLine("Listed by others: ", (low and Money(low) or "none") .. ", " .. Since(row.lowAt)) end
  if (tonumber(row.held and row.held.up) or 0) > 0 then GameTooltip:AddLine("You have one up yourself: that may be the lowest.", 1, 0.82, 0, true) end
  local avg, mark = My.LineAverage(row)
  if avg then TipLine("Its average: ", (mark == "" and "" or "about ") .. Money(avg)) end
  local pace, had = My.PaceWords(row.itemID, row.suffix), ui.HeldText(row.key)
  if pace then TipLine("Sold a day: ", pace) end
  if had then TipLine("You've had it: ", had) end
  if My.banking then GameTooltip:AddLine("Take: into your bags.", 0.6, 0.6, 0.6, true) end
end

-- A click on a line: the card shows it.
function bank.Clicked(row)
  bank.chosen = bank.chosen ~= row.key and row.key or nil
  Refresh()
end

-- The Don't touch list: first the kinds of things on it, each with what you have of it, then what you put on it yourself.
function ui.LeaveLines()
  local out, have, yours = {}, {}, {}
  local function Add(key, id, link, detail)
    out[#out + 1] = { icon = Icon(id), name = type(link) == "string" and link or ItemName(id), link = type(link) == "string" and link:find("|H", 1, true) and link or nil,
                      itemID = id, detail = GREY .. detail .. "|r", leave = { key = key, itemID = id, link = link } }
  end
  local function ByName(list)
    table.sort(list, function(a, b)
      local x, y = tostring(a.link):match("%[(.-)%]") or tostring(a.link), tostring(b.link):match("%[(.-)%]") or tostring(b.link)
      if x ~= y then return x < y end
      return a.key < b.key
    end)
    return list
  end
  for key, e in pairs(My.HeldList().items) do
    local kind = (tonumber(e.n) or 0) > 0 and My.Leaves(key, e.id)
    if type(kind) == "table" then
      have[kind] = have[kind] or {}
      table.insert(have[kind], { key = key, id = e.id, link = e.link, n = e.n, where = Where(e) })
    end
  end
  for _, kind in ipairs(My.KEPT) do
    local on, n = settings.kinds[kind.key] ~= false, #(have[kind] or {})
    out[#out + 1] = { icon = Icon(kind.item), name = kind.name, check = true, on = on, kind = kind, dim = not on,
                      detail = GREY .. (not on and "for sale, when it's worth it" or n == 0 and "you have none right now" or "left alone, like these:") .. "|r" }
    for _, x in ipairs(ByName(have[kind] or {})) do Add(x.key, x.id, x.link, Count(x.n) .. x.where) end
  end
  for key, link in pairs(settings.leave) do
    local id = tonumber((strsplit(":", key)))
    if id then yours[#yours + 1] = { key = key, id = id, link = link } end
  end
  for _, x in ipairs(ByName(yours)) do
    local e = My.HeldList().items[x.key]
    Add(x.key, x.id, x.link, "you put it here" .. (type(e) == "table" and (tonumber(e.n) or 0) > 0 and ": " .. Count(e.n) .. Where(e) or ""))
  end
  return out
end

-- What you're holding goes on that list, and back to where it was in your bags.
function ui.Holding()
  return GetCursorInfo ~= nil and (GetCursorInfo()) == "item"
end

function ui.Drop()
  if not ui.Holding() then return false end
  local _, id, link = GetCursorInfo()
  ClearCursor()
  ui.holding = nil
  if tonumber(id) then My.HandsOff(Key(tonumber(id), SuffixOf(link)), tonumber(id), link) end
  return true
end

-- The Auctions tab. In front of each line a bar in the color of how it stands, and at its end the same in words: red, somebody asks less;
-- green, yours is the cheapest; gold, nobody else has one up.
auctions.COLORS = { under = { 1, 0.25, 0.25 }, tied = { 1, 0.6, 0.2 }, first = { 0.33, 0.77, 0.34 }, only = { 1, 0.82, 0 }, sold = { 0.33, 0.77, 0.34 } }
auctions.ORDER = { under = 1, tied = 3, first = 4, only = 5, sold = 6, over = 7 }  -- (2: not known yet)
auctions.BANDS = { [0] = "under 30 min left", "under 2 h left", "under 12 h left", "over 12 h left" }

function auctions.Word(m, how)
  if how == "under" then
    return RED .. "undercut by " .. Money(m.each - (m.low or m.each)) .. (m.front > 1 and not m.rough and (" (%s cheaper)"):format(My.Thousands(m.front)) or "") .. "|r"
  end
  return ({ tied = "|cffffa040same price as another|r", first = GREEN .. "the cheapest|r", only = "|cffffd100the only one|r",
            sold = GREEN .. "sold: gold on the way|r", over = GREY .. "over: look in your mailbox|r" })[how or ""]
    or GREY .. (not m.each and "no buyout price" or not ahOpen and "not looked up" or (auctions.tries[m.kid] or 0) >= 3 and "no answer" or "looking...") .. "|r"
end

function auctions.Left(m)
  if not m.ends then return auctions.BANDS[m.band or -1] end
  local left = math.max(0, m.ends - GetTime())
  return left >= 5400 and ("%d h left"):format(math.floor(left / 3600 + 0.5)) or ("%d min left"):format(math.ceil(left / 60))
end

-- One line each: those somebody asks less for on top, then what isn't known yet, yours that are the cheapest, the only ones, and what sold; the
-- dearest first in each. While your mouse is on the list they stay where they are (auctions.mixed: they'd move).
function auctions.Lines()
  local out, still, none = {}, ui.over ~= nil, GREY .. "–|r"
  auctions.mixed = nil
  for _, m in ipairs(auctions.list) do
    local a, how = m.a, auctions.How(m)
    if not (a and (a.expired or a.canceled or (tonumber(a.sold) or 0) >= (tonumber(a.qty) or 1))) then  -- (the mail said what became of it)
      local place, gone = (auctions.ORDER[how or ""] or 2) * 10 ^ 12 - (m.each or 0) * m.qty, how == "sold" or how == "over"
      if still and m.place ~= place then
        auctions.mixed, m.place = true, m.place or 10 ^ 14
      else
        m.place = place
      end
      if m.level == nil then m.level = My.ItemLevel(m.link, m.itemID) end
      out[#out + 1] = { icon = Icon(m.itemID), name = auctions.Name(m), link = m.link, itemID = m.itemID, level = m.level, mine = m, how = how,
                        color = auctions.COLORS[how or ""] or { 0.5, 0.5, 0.5 }, isNext = m.id == auctions.chosen, dim = gone, side = auctions.Word(m, how),
                        detail = ui.Level(m.level, not gone and GREY .. (auctions.Left(m) or "") .. "|r" or nil),
                        cols = { m.each and Money(m.each) or none, gone and none or how == "only" and GREY .. "none|r" or m.low and Money(m.low) or none,
                                 My.PaceText(m.itemID, m.suffix) or none, "" } }
    end
  end
  table.sort(out, function(x, y)
    if x.mine.place ~= y.mine.place then return x.mine.place < y.mine.place end
    return x.mine.id < y.mine.id
  end)
  return out
end

-- Over them: how many, for how much, how many undercut. And when that was, when it's not now.
function auctions.Summary(lines)
  local up, gold, under, sold = 0, 0, 0, 0
  for _, line in ipairs(lines) do
    if line.how == "sold" then sold = sold + 1 elseif line.how ~= "over" then up, gold = up + 1, gold + (line.mine.each or 0) * line.mine.qty end
    if line.how == "under" then under = under + 1 end
  end
  if #lines == 0 then
    if not ahOpen then return "Open the auction house: then what you have up shows here." end
    if not auctions.readAt then return "Asking the auction house what you have up..." end
    return (My.auctions or 0) > 0 and ("You have %d up, but the auction house doesn't say what they are."):format(My.auctions) or "You have nothing up for sale."
  end
  local seen = auctions.savedAt and Since(auctions.savedAt) or not ahOpen and auctions.readAt and My.Ago(auctions.readAt)
  return ("%d up for %s"):format(up, Money(My.Round(gold))) .. (under > 0 and (" · %s%d undercut|r"):format(RED, under) or "")
    .. (sold > 0 and (" · %s%d sold|r, gold on the way"):format(GREEN, sold) or "") .. (seen and (" %s· as of %s|r"):format(GREY, seen) or "")
end

-- What to do about it. Measured on the live Alliance house, 17 to 23 December 2026: of 34,000 greens that were undercut within 14 hours, 4 in 10 of what
-- sells once a day or more still sold before their day was over, and 1 in 4 of the rest. Taking one down and listing it again came out behind nearly
-- always: the deposit is gone, and the next one undercuts that, too.
function auctions.Chance(m)
  return My.Pace(m.itemID, m.suffix) >= 0.95 and "4 in 10" or "1 in 4"
end

function auctions.Preview()
  local under, looking, up, text = auctions.Under(), 0, 0, nil
  for _, m in ipairs(auctions.list) do
    local how = auctions.How(m)
    if how ~= "sold" and how ~= "over" then up = up + 1 end
    if m.each and not how and (auctions.tries[m.kid] or 0) < 3 then looking = looking + 1 end
  end
  if up == 0 then
    text = "What you put up for sale shows here, and whether somebody asks less than you."
  elseif not ahOpen then
    text = "That's how they stood when Itemdex last looked. Open the auction house to look again."
  elseif looking > 0 then
    text = ("Does somebody ask less than you? %d to go..."):format(looking)
  elseif under > 0 then
    text = ("%d of your %d %s undercut. Leave %s up: up to 4 in 10 like that still sell before their day is over."):format(under, up,
      under == 1 and "is" or "are", under == 1 and "it" or "them")
  else
    text = "Nobody asks less than you. Nothing to do here."
  end
  return text .. "\n" .. GREY .. "Taking one down loses its deposit. That nearly always costs more than listing it again brings.|r"
end

-- Under the item's own tooltip: how it stands, and what to do.
function auctions.Tooltip(m)
  local a, how, each, pace = m.a, auctions.How(m), m.qty > 1 and " each" or "", My.PaceWords(m.itemID, m.suffix)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Your auction: " .. auctions.Word(m, how), 0.4, 0.8, 1)
  if m.each then TipLine(how == "sold" and "Sold for: " or "Your price: ", Money(m.each) .. each) end
  if how == "sold" then
    TipLine("Its gold: ", "comes by mail about an hour after the sale, less the auction house's share")
  elseif how ~= "over" and m.at then
    if m.low then TipLine("The cheapest other: ", Money(m.low) .. each) end
    TipLine("Others for sale: ", (m.others or 0) <= 0 and "none" or My.Thousands(m.others) .. (m.rough and "" or m.front > 0 and (", %s cheaper than yours"):format(
      My.Thousands(m.front)) or ", none cheaper than yours"))
  end
  local avg, about
  if Data() then avg, about = My.Avg(m.itemID, m.suffix) end
  if avg then TipLine("Its average: ", (about and "about " or "") .. Money(avg)) end
  if pace then TipLine("Sold a day: ", pace) end
  if a and tonumber(a.t) then TipLine("Put up: ", Since(a.t)) end
  if m.bid then TipLine("Somebody bid: ", Money(m.bid)) end
  local lost = a and tonumber(a.deposit) or 0
  if lost > 0 and how ~= "sold" and how ~= "over" then TipLine("Its deposit: ", Money(lost) .. ", back when it sells, gone if you take it down") end
  if how == "under" and (m.stack or a and a.stack) then  -- stacks sell the cheapest first, one after the other
    local days = not m.rough and My.Pace(m.itemID, m.suffix) > 0 and m.front / My.Pace(m.itemID, m.suffix) or nil
    if days then
      GameTooltip:AddLine(("The cheaper ones sell first: that takes about %s."):format(days < 1 / 24 and "an hour" or days < 2 and ("%d hours"):format(math.ceil(days * 24))
        or ("%d days"):format(math.floor(days + 0.5))), 1, 0.82, 0, true)
    end
  elseif how == "under" then
    GameTooltip:AddLine(("Leave it up: about %s undercut ones that sell this often still sell before their day is over."):format(auctions.Chance(m)), 1, 0.82, 0, true)
  end
  if ahOpen and how ~= "sold" and how ~= "over" then
    GameTooltip:AddLine("Cancel takes it down: it asks once more first. Double-click: looks for it in the auction house's own window.", 0.6, 0.6, 0.6, true)
  end
end

-- With nothing left to sell or buy: what to do now.
local function AllDone(d)
  local waiting, forVendor, waits, room = My.Waiting(), 0, 0, bank.Room(true)
  if waiting > 0 then
    return ("%d thing%s wait%s in your mailbox"):format(waiting, waiting == 1 and "" or "s", waiting == 1 and "s" or "")
      .. (room < waiting and (", and your bags have room for %d. Go to your bank first: one click there puts away what you don't sell now."):format(room)
        or (": take %s out, then come back to sell %s."):format(waiting == 1 and "it" or "them", waiting == 1 and "it" or "them"))
  end
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "ready" and not row.price then
      if row.vendor then forVendor = forVendor + 1 else waits = waits + 1 end
    end
  end
  bank.Rows()
  local also = (bank.sells > 0 and (" %d thing%s in your bank would sell now: fetch %s."):format(bank.sells, bank.sells == 1 and "" or "s", bank.sells == 1 and "it" or "them") or "")
    .. (waits > 0 and (" %d with an X wait%s for a better price."):format(waits, waits == 1 and "s" or "") or "")
    .. (forVendor > 0 and (" %d thing%s to sell to a vendor."):format(forVendor, forVendor == 1 and "" or "s") or "")
  local due = d and d.sync and (tonumber(d.due) or 0) + SYNC_LAG or 0
  local looks = buy.live.Watches()  -- it finds what's new itself: newer prices needn't come every hour then
  if Newer(d) and not (looks and time() - (tonumber(d.listed) or 0) < 6 * 3600) then
    return "New prices are in: click Refresh, then open the auction house again."
  end
  if looks and ui.tab == "buy" then
    return "All done. Leave this open: it's on watch. " .. ui.AlarmText() .. also
  elseif looks then
    return "All done for now." .. also
  end
  if due > time() then return "All done for now. New prices come at " .. date("%H:%M", due) .. "." .. also end
  return "All done for now." .. also
end

-- On watch with nothing to buy, and something's ready to sell by now: the big button goes there. By itself the window doesn't: you'd miss the alarm.
function ui.Onward()
  return buy.live.Watching() and not (buy.state or sell.state or buy.want) and buy.done >= buy.total and NextOffer() == nil and sell.Chosen() ~= nil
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
    if not buy.Here(o) and (o.checking or settings.autoscan) then  -- a look is on its way (search.Ahead)
      return text .. "\n" .. GREY .. ("That was %s. Is it still there?"):format(My.Ago(o.at)) .. "|r", "Checking...", false
    end
    local makes = buy.Makes(o.entry, qty, total)
    return text .. "\n" .. GREY .. (sells and ("Should sell for about " .. Money(sells)) or ("Your max: " .. Money(o.entry.max))) .. each
      .. (makes and (", so |r" .. buy.MakesText(makes) .. GREY .. " for you") or "")
      .. (after > 0 and (" · " .. after .. " more after this") or "") .. "|r", "Buy", true
  end
  if not d then return "", "Buy", false end
  if not ahOpen then return "Open the auction house to start.", "Buy", false end
  if buy.done < buy.total then return "Scanning your list...", "Buy", false end
  if not buy.scanned and My.Stock() < settings.limit then return "Click Scan list to look for your shopping list.", "Buy", false end
  if ui.Onward() then
    return "Nothing to buy right now, but something's ready to sell.\n" .. GREY .. "Or leave this open: it's on watch. " .. ui.AlarmText() .. "|r", "Go on selling", true
  end
  if buy.live.rounds == 0 and (buy.live.look or buy.live.Due()) then  -- (what it finds takes the button from here)
    return (#buy.offers == 0 and My.Stock() < settings.limit and "Nothing cheap on the website's list right now." or NothingToBuy()) .. "\n" .. GREY
      .. ("Itemdex looks through all weapons and armor for more: %d%%."):format(buy.live.look and buy.live.Progress() * 100 or 0) .. "|r", "Looking...", false
  end
  return NothingToBuy() .. "\n" .. GREY .. AllDone(d) .. "|r", buy.live.Watching() and "Watching..." or "Buy", false
end

local function SellPreview(d)
  local p = sell.pending
  if sell.state == "confirm" then
    return ("Confirm: post %d x %s at %s each (%s)?\n"):format(p.qty, p.name, Money(p.price), DurationLabel(p.duration))
      .. GREY .. WarningText() .. "|r", "Confirm", true
  elseif sell.state == "posting" then
    return ("Posting %d x %s at %s each..."):format(p.qty, p.name, Money(p.price)), "Posting...", false
  end
  if sell.tidy and sell.tidy.free then return "Sorting your bags: greens by suffix, then everything by type...", "Sorting...", false end
  if sell.tidy then return "Tidying your bags: check marks together, X's together...", "Tidying...", false end
  local row, anyway = Chosen()
  local away = ui.away and (" · on page " .. ui.away) or ""  -- the next one isn't on the page you're looking at
  local again = row and (row.again or settings.autoscan) and sell.Stale(row) and ("\n" .. GREY .. (row.rough and "Looking up exactly what others ask for it..."
    or ("That price is from %s. Is anybody cheaper by now?"):format(My.Ago(row.decidedAt))) .. "|r")
  if row and anyway then  -- Itemdex held it back: yours to post anyway, or skip
    local qty = PostQty(row)
    if not row.alt then
      return ("Itemdex has no price for %s%s. Type one, or Skip."):format(Count(qty), RowName(row))
        .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?") .. ".|r", "Post anyway", false
    end
    local length, deposit = My.Length(row, qty)
    local text = ("Post anyway? %s%s for %s%s%s"):format(Count(qty), RowName(row), Money(row.alt), qty > 1 and " each" or "",
      row.guessed and ", a rough guess" or "")
    if again then return text .. again, "Checking...", false end
    return text .. "\n" .. GREY .. "Held back: " .. tostring(row.reason or "?") .. My.DepositText(length, deposit) .. away .. "|r", "Post anyway", true
  end
  if row then
    local qty = PostQty(row)
    local length, deposit = My.Length(row, qty)
    local text = ("Next: %s%s for %s%s"):format(Count(qty), RowName(row), Money(row.price), qty > 1 and " each" or "")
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
      return "Nothing to buy: pick a list with the button under the list" .. bought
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
-- after selling, and it's where you end up: it goes on looking. Without one that's the Buy tab: it's on watch there.
local function Advance()
  if not (ui.auto and ahOpen) or buy.state or sell.state then return end
  local todo = { sell = sell.Chosen() ~= nil, corner = corner.Busy(),
                 buy = NextOffer() ~= nil or My.Stock() < settings.limit and (buy.done < buy.total or buy.live.Due())
                   or buy.live.Watches() and not corner.Buying(corner.Shelf()) }
  for _, row in ipairs(sell.rows) do
    if row.checked and row.state == "searching" and InView(row) then todo.sell = true end
  end
  if todo[ui.tab] ~= false then return end  -- something to do here, or a tab to look at (Auctions, Unsold, Wealth)
  local go = todo.sell and "sell" or todo.corner and "corner" or todo.buy and "buy" or corner.Buying(corner.Shelf()) and "corner"
  if not go or go == ui.tab then return end
  ui.tab, ui.page, ui.follow, ui.turned = go, 1, true, nil
  ui.Rest()
end

-- The tabs, with or without the Corner tab: it's there only while that experiment is on. Then they're a bit narrower.
function ui.Arrange(on)
  if ui.arranged == on then return end
  ui.arranged = on
  local at = 12
  for _, name in ipairs({ "sell", "buy", "mine", "held", "bank", "worth", "corner" }) do
    local b = w.tabs[name]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", at, -46)
    b:SetSize(on and b.narrow or b.wide, 22)
    b:SetShown(on or name ~= "corner")
    at = at + (on and b.narrow or b.wide) + 3
  end
end

-- The button that posts: its label, and whether a click would do it. In the moment after a post it's off, and, with your mouse on it, while a
-- search is on its way: a click then would get nowhere. It turns on again by itself, in less than a second. (Your mouse isn't on it? Then
-- it needn't flicker: when you get there, searches step aside.)
function ui.Waits(label)
  local wait = PostWait()
  if wait > 1 then return ("Wait %d s"):format(math.ceil(wait)), false end
  if wait > 0 or ui.ready and not search.Free() then return "...", false end
  return label, true
end

Refresh = function()
  if not frame or not frame:IsShown() then return end
  Advance()
  local d, why = Data()
  local busy = (buy.state or sell.state or sell.tidy or auctions.going or bank.move) and true or false
  local newer = Newer(d)
  local shelf = corner.Shelf()
  if ui.tab == "corner" and not shelf then ui.tab, ui.page, ui.follow = "sell", 1, true end  -- it's over
  ui.Arrange(shelf ~= nil)
  local selling, holding, buying, worth, cornering = ui.tab == "sell", ui.tab == "held", ui.tab == "buy", ui.tab == "worth", ui.tab == "corner"
  local mine, under = ui.tab == "mine", auctions.Under()
  local banking, leaving, sells = ui.tab == "bank", ui.tab == "leave", #bank.Rows() > 0 and bank.sells or 0
  w.tabs.mine:SetText(under > 0 and ("Auctions %s%d|r"):format(RED, under) or "Auctions")
  w.tabs.bank:SetText(sells > 0 and ("Bank %s%d|r"):format(GREEN, sells) or "Bank")
  w.info:SetText(d and (GREY .. "Prices for|r " .. tostring(d.house or "?") .. GREY .. " · made " .. Age(d) .. "|r"
    .. (newer and (GREEN .. " · newer ones are in|r") or "")) or (RED .. why .. "|r"))
  for name, b in pairs(w.tabs) do
    if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  w.leave:SetShown(selling or banking or holding or leaving)
  w.leave:SetText(ui.holding and "Drop it here" or "Don't touch")
  w.leave:SetEnabled(not busy)
  if leaving or ui.holding then w.leave:LockHighlight() else w.leave:UnlockHighlight() end
  w.duration:SetShown(selling)
  w.duration:SetText(DurationLabel(settings.duration))
  w.duration:SetEnabled(not sell.state)
  local lists = Lists(d)
  w.list:SetShown(buying and #lists > 1)  -- a file from Itemdex Sync: every list, to pick from
  w.list:SetText(d and #lists > 1 and Picked(d).name or "")
  w.list:SetEnabled(not busy)
  w.scan:SetShown(selling or buying or cornering or mine)
  w.scan:SetText(selling and "Scan bags" or buying and "Scan list" or "Look again")
  w.scan:SetEnabled(ahOpen and (d ~= nil or mine) and not busy)

  local lines = selling and SellLines() or mine and auctions.Lines() or holding and HeldLines() or banking and bank.Lines() or leaving and ui.LeaveLines()
    or worth and {} or cornering and corner.Lines() or BuyLines(d)
  w.summary:SetText(holding and ui.HeldSummary(lines) or worth and "" or cornering and corner.Summary() or mine and auctions.Summary(lines)
    or banking and bank.Summary(lines) or leaving and "Don't touch: Itemdex doesn't sell these, and doesn't put them in your bank." or Summary(d))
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
  if worth then ui.DrawWorth() else ui.DrawCard(up or (holding or mine or banking) and lines[1] or nil) end
  w.header:SetShown(selling)
  if selling and sell.sorted == true then sell.looked = true end  -- you've seen the list with its prices (My.Leave)
  for _, b in ipairs(w.heads) do  -- the column it's sorted by is lit
    b.label:SetText(settings.sort == b.by and ("|cffffffff%s|r |TInterface\\Buttons\\Arrow-Down-Up:10|t"):format(b.text) or b.text)
  end
  w.heldHeader:SetShown(holding)
  w.mineHeader:SetShown(mine and #lines > 0)
  w.bankHeader:SetShown(banking and #lines > 0)
  w.buyHeader:SetShown(buying and d ~= nil and #lines > 0)
  if buying and d then w.buyHeader.count:SetText(ui.BuyCount(d, lines)) end
  w.keep:SetShown(buying)
  w.keep:SetText("Keep " .. math.floor(settings.keep / 10000) .. "g")
  w.limit:SetShown(buying)
  w.limit:SetText("Limit " .. settings.limit)
  local sound = buy.live.Sound()
  w.alarm:SetShown(buying)
  w.alarm:SetText("Alarm: " .. (sound and (sound.short or sound.key) or "off"))
  w.sort:SetShown(selling)
  w.sort:SetEnabled(not busy)
  w.tidy:SetShown(selling)
  w.tidy:SetEnabled(not busy)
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
      local o, m, fit = buying and line.offer or nil, mine and line.mine or nil,
        buying and "buy" or mine and "mine" or holding and "held" or banking and "bank" or leaving and "leave" or "sell"
      ui.Fit(row, fit)
      row.buy:SetShown(o ~= nil or m ~= nil and not line.dim or line.leave ~= nil or line.banked ~= nil and My.banking ~= nil)
      if line.leave or line.banked then  -- off the Don't touch list; out of your bank
        row.what = nil
        row.buy:SetText(line.leave and "Remove" or "Take")
        row.buy:SetEnabled(not busy)
      elseif m then  -- one of your auctions: takes it down, the second click does
        local sure = auctions.Sure(m)
        local wait = sure and (GetTime() - auctions.sureAt < 0.5 or not search.Free())
        row.what = nil
        row.buy:SetText(wait and "..." or sure and "Sure?" or "Cancel")
        row.buy:SetEnabled(ahOpen and not busy and not wait)
      elseif o then  -- its own Buy button: does it say Buy, then a click buys. "...": it turns on by itself in a moment, when Itemdex has
        -- seen that it's still up, or the last purchase is through, or your eyes have had a blink for what just came to this place
        local pay = buy.state == "confirm" and buy.pending.offer == o
        if row.what ~= (o.auctionID or o.entry) then row.what, row.since = o.auctionID or o.entry, GetTime() end
        local new = GetTime() - row.since < 0.2
        local soon = new or buy.Resting() or not pay and (busy or not buy.Ready() or not buy.Here(o) and (o.checking or settings.autoscan))
        row.buy:SetText(line.dim and not pay and "Buy" or soon and "..." or pay and "Pay" or "Buy")
        row.buy:SetEnabled(ahOpen and not soon and (pay or not line.dim))
        if new and not ui.blink then
          ui.blink = true
          C_Timer.After(0.21, function()
            ui.blink = nil
            Refresh()
          end)
        end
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
      row.detail:SetPoint("BOTTOMRIGHT", line.cols and -ui.columns[fit].room or ui.columns[fit].side, 2)
      row.detail:SetShown(line.detail ~= nil)
      row.mark:SetShown(line.mark ~= nil)
      if line.mark then row.mark:SetTexture(line.mark) end
      for c = 1, 4 do
        row.cols[c]:SetText(line.cols and line.cols[c] or "")
        row.cols[c]:SetShown(line.cols ~= nil)
        row.cols[c]:SetAlpha(line.dim and 0.6 or 1)
      end
      local x = line.color or ui.GOLD  -- (an auction of yours: in the color of how it stands)
      row.bg:SetColorTexture(x[1], x[2], x[3], line.isNext and 0.24 or 0.09)
      row.edge:SetColorTexture(x[1], x[2], x[3], 1)
      row.bg:SetShown(line.isNext or line.color ~= nil and not line.dim)
      row.edge:SetShown(line.isNext or line.color ~= nil)
      row.check:SetShown(line.check and true or false)
      row.check:SetChecked(line.row and line.row.checked or line.on or false)
      row.check:SetEnabled(not busy)
      row.link, row.itemID, row.data, row.held = line.link, line.itemID, line.row, line.held and line or nil
      row.offer, row.entry, row.piece, row.mine = line.offer, line.entry, line.piece, m
      row.banked, row.leave, row.kind = line.banked, line.leave, line.kind
      row:Show()
    else
      row:Hide()
    end
  end

  local text, label, enabled
  local mover = banking and My.banking ~= nil  -- at your bank: its three buttons, in place of the big one
  local plan, stays = {}, {}
  if mover then plan, stays = bank.Plan("in") end
  if mine then
    text, label, enabled = auctions.Preview(), "Go on selling", not busy
  elseif banking then
    text, label, enabled = bank.Preview(#plan, stays), "Go on selling", not busy
  elseif leaving then
    text, label, enabled = "Or right-click its line on the Sell, Unsold or Bank tab.\n" .. GREY .. "For sale again: Remove, or take away the tick of a whole kind.|r",
      My.banking and "Back to your bank" or "Go on selling", not busy
  elseif holding then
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
    if enabled and not (sell.state or buy.state) and corner.Row() then label, enabled = ui.Waits(label) end
  else
    text, label, enabled = SellPreview(d)
    if buy.state then enabled = false end
    if enabled and not sell.state then label, enabled = ui.Waits(label) end
  end
  if enabled and (buying or cornering and not corner.Row()) and (buy.Resting() or buy.state ~= "confirm" and not buy.Ready()) then
    label, enabled = buy.state == "confirm" and label or "...", false  -- a double click buys one thing
  end
  if enabled and (ui.rest or 0) > GetTime() then  -- just here from the other tab
    label, enabled = ui.resting or (buying or cornering and not corner.Row()) and "Now buying..." or "Now selling...", false
  end
  if auctions.going and not mine then label, enabled = "...", false end  -- one of yours is coming down
  ui.DrawOwn(selling, selling and not sell.state and Chosen() or nil)
  w.preview:SetText(text)
  w.action:SetText(label)
  w.action:SetEnabled(enabled and (ahOpen and d ~= nil or leaving and My.banking ~= nil))
  w.action:SetShown(not mover)
  w.skip:SetShown(not mover)
  for _, b in ipairs(w.moves) do
    local n = not mover and 0 or b.how == "in" and #plan or #bank.Plan(b.how)
    b:SetShown(mover)
    b:SetText(b.label:format(n))
    b:SetEnabled(mover and not busy and n > 0)
  end
  local skippable
  if ui.LOOK[ui.tab] or sell.tidy then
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
  if selling and ui.over and ui.over.data and ui.over.data ~= ui.overWhat then
    ui.Hover(ui.over)  -- another line came to where your mouse is
  elseif ui.over or ui.ready then
    pcall(ui.Lights)
  end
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
  if (tab == "held" or tab == "worth" or tab == "leave" or tab == "bank") and not (sell.state or buy.state or bank.move) then
    My.ReadBank()
    My.Track()
    My.SaveGold()
    bank.Changed()
  end
  if tab == "mine" then auctions.Open() end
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

-- The page of the Sell list a line is on, and how many there are. nil: it's in another bag than the one shown.
function ui.PageOf(row)
  local at, n = nil, 0
  for _, r in ipairs(sell.rows) do
    if InView(r) then n = n + 1 end
    if r == row and InView(r) then at = n end
  end
  return at and math.ceil(at / ui.rows), math.max(1, math.ceil(n / ui.rows))
end

-- To a line of the Sell list, whatever page it's on: it's the next one up from here.
function ui.Find(row)
  if row.corner then return ShowTab("corner") end
  if not InView(row) then settings.bag = nil end
  if ui.tab ~= "sell" then ShowTab("sell") end
  if sell.chosen ~= row then Choose(row) end
  ui.page, ui.follow = ui.PageOf(row) or 1, false
  Refresh()
end

-- A click on an Unsold line: that one in the Sell list, as the next one up.
function ui.FindHeld(line)
  if sell.state or sell.tidy then return end
  for _, list in ipairs({ sell.rows, corner.rows }) do
    for _, row in ipairs(list) do
      if row.key == line.key and row.state ~= "posted" and row.state ~= "gone" then return ui.Find(row) end
    end
  end
  Say(RowName({ link = line.link, itemID = line.itemID }) .. ": " .. Where(line.held) .. "."
    .. ((line.held.bag or 0) > 0 and " Open the auction house to sell it." or ""), true)
end

-- The big button, and Skip: what they do on the tab shown. A key bound to them does the same (ItemdexNext).
function Act()
  if w.own:HasFocus() then  -- you typed a price and pressed the button: that's the price
    w.own:ClearFocus()
    if w.own.unread then return end
  end
  if (ui.rest or 0) > GetTime() or sell.tidy or auctions.going or bank.move then return end
  if ui.tab == "leave" and My.banking then return ShowTab("bank") end
  if ui.LOOK[ui.tab] then  -- to the Sell tab first, and a moment to read what's next there
    ShowTab("sell")
    ui.auto = true
    ui.Rest()
    return Refresh()
  end
  if ui.Onward() then
    ShowTab("sell")
    ui.auto, ui.pressed = true, GetTime()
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
  if ui.LOOK[ui.tab] or sell.tidy then return end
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
  ui.OpenMenu(w.list, true, entries)
end

-- The Alarm button's menu: a click on a sound plays it, and that's the one from then on. The menu stays, so you can try them all.
function ui.AlarmMenu()
  local live, entries = buy.live, {}
  live.calls = nil  -- (you've heard it)
  for _, s in ipairs(live.sounds) do
    entries[#entries + 1] = { text = s.name, name = s.name, about = s.about .. " Click to hear it: it's your alarm from then on.", on = s == live.Sound(), click = function()
      ui.SetAlarm(s.key)
      ui.AlarmMenu()
    end }
  end
  entries[#entries + 1] = { text = "No sound", name = "No sound", on = live.Sound() == nil, click = function() ui.SetAlarm("off") end,
    about = "What comes in still goes on top of the list, and the game's button on the taskbar lights up." }
  ui.OpenMenu(w.alarm, true, entries)
end

function ui.SetAlarm(key)
  settings.alarm, buy.live.listening, buy.live.calls = key, nil, nil
  if key == "off" then buy.live.Listen(false) end
  buy.live.Play()
  local deaf = key ~= "off" and buy.live.Deaf()
  if deaf then Say("You won't hear it: " .. deaf .. ".") end
  Refresh()
end

function ui.AlarmTooltip(owner)
  local live = buy.live
  local sound, deaf = live.Sound(), live.Deaf()
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText("The alarm: " .. (sound and sound.name or "off"), 1, 1, 1)
  GameTooltip:AddLine("Leave this tab open and Itemdex stays on watch: about once a minute it goes through all weapons and armor at the auction house, "
    .. "and every few minutes it looks for the rest of your list. When something cheap comes in, it's on top of the list and the alarm rings. Be quick: most of them are "
    .. "gone within five minutes.", 1, 0.82, 0, true)
  if live.On() then
    GameTooltip:AddLine(("Now it rings for what leaves you %s or more. The more you have to sell already, the pickier it gets, up to %s at your limit."):format(
      Money(live.Least(live.On())), Money(live.best)), 1, 0.82, 0, true)
  end
  GameTooltip:AddLine(deaf and ("You wouldn't hear it now: " .. deaf .. ".") or "It's one of the game's own sounds, as loud as the game's Master Volume. While it's on watch you "
    .. "hear the game with another window in front, too.", deaf and 1 or 0.6, deaf and 0.4 or 0.6, deaf and 0.4 or 0.6, true)
  GameTooltip:AddLine("Click: hear the others, and pick one.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

-- Another order for the Sell list: you want to see its top, wherever the next one to go up is.
function ui.SortBy(by)
  settings.sort, sell.strict = by, true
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
    { "sells", "Sells fastest on top", "What sells fastest first", "By how many of them sell a day, the most on top." },
    { "old", "Oldest on top", "Oldest first", "What you've had the longest on top: that's what fills your bags." },
    { "level", "Highest item level on top", "Highest item level first", "Weapons and armor by item level, then everything else." },
    { "suffix", "By suffix, then type", "By suffix, then by type", "Greens by suffix from A to Z, each by type: the order Tidy can put your bags in, too." },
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

function ui.TidyMenu()
  ui.OpenMenu(w.tidy, true, {
    { text = "Check marks together", name = "Check marks together", about = "What's ready to sell (check marks) first, then what waits (X), then what's for a vendor. "
      .. "Everything else in your bags stays where it is.", click = function() My.Tidy() end },
    { text = "By suffix, then type", name = "By suffix, then by type", about = "Everything in your bags: greens by suffix from A to Z, each by type, then the rest by "
      .. "type. What's bound to you and junk go to the end. (The gold sort button at the bottom of your backpack does the same, anywhere.)",
      click = function() My.SortBags() end },
  })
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

-- A gold frame for a slot of your bags, that comes and goes so your eye finds it.
function ui.Glow()
  local g = CreateFrame("Frame", nil, UIParent)
  g:Hide()
  local fill = g:CreateTexture(nil, "ARTWORK")
  fill:SetAllPoints()
  fill:SetColorTexture(1, 0.82, 0, 0.35)
  fill:SetBlendMode("ADD")
  for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local side = g:CreateTexture(nil, "OVERLAY")
    side:SetPoint(e[1])
    side:SetPoint(e[2])
    if e[3] then side:SetHeight(3) else side:SetWidth(3) end
    side:SetColorTexture(1, 0.82, 0, 1)
  end
  local pulse = g:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local fade = pulse:CreateAnimation("Alpha")
  fade:SetFromAlpha(1)
  fade:SetToAlpha(0.35)
  fade:SetDuration(0.4)
  g:SetScript("OnShow", function() pulse:Play() end)
  return g
end

-- Lights up these slots of your bags, and no others: how many of them are to be seen. (The glow is a frame of Itemdex's own laid in the
-- game's slot: it goes with the bag when you close that.)
function ui.Light(slots)
  local n = 0
  for _, s in ipairs(slots) do
    local ok, button = pcall(ContainerFrameUtil_GetItemButtonAndContainer, s.bag, s.slot)
    if ok and button and button:IsVisible() then
      n = n + 1
      local g = ui.glows[n] or ui.Glow()
      ui.glows[n] = g
      g:SetParent(button)
      g:SetFrameLevel((button:GetFrameLevel() or 0) + 5)
      g:ClearAllPoints()
      g:SetAllPoints(button)
      g:Show()
    end
  end
  for i = n + 1, #ui.glows do ui.glows[i]:Hide() end
  return n
end

-- What's lit in your bags: the things of the line under your mouse. Or, with your mouse on the button that sells: what goes up next.
function ui.Lights()
  local o, thing = ui.over, nil
  if o then
    thing = ui.tab == "sell" and o.data or ui.tab == "held" and o.held or ui.tab == "corner" and o.piece and o.piece.row or ui.tab == "bank" and o.banked
      or ui.tab == "leave" and o.leave or nil
  elseif ui.puts and ui.tab == "bank" and My.banking and not bank.move then  -- what one click puts away
    local slots = bank.Plan("in")
    return ui.Light(slots), slots
  elseif ui.ready and (ui.tab == "sell" or ui.tab == "corner") then
    thing = Chosen()
  end
  local slots = thing and My.SlotsOf(thing) or {}
  return ui.Light(slots), slots
end

-- A click on a thing in your bags, at the auction house: the list goes to its line. The game has picked it up by then, so that's put back.
-- Dragging a thing still moves it, and so does a click on what's on no list. On the Don't touch list you keep it in your hand: to drop it there.
function ui.BagClicked(button)
  if not (ahOpen and frame:IsShown() and sell.scanned) or sell.state or sell.tidy or ui.tab == "leave" then return end
  if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then return end  -- a drag
  if not (CursorHasItem and CursorHasItem()) then return end                -- you put something down there
  local ah = AuctionHouseFrame
  if ah and ah.IsListingAuctions and ah:IsListingAuctions() then return end  -- the game's own window to sell is up: it's for that
  local row = My.RowAt(button:GetBagID(), button:GetID())
  if not row then return end
  ClearCursor()
  ui.Find(row)
end

-- Under a thing's own tooltip in your bags, at the auction house: what Itemdex does with it, and where its line is.
function ui.BagTip(tip, bag, slot)
  if not frame:IsShown() then return end
  local c = (ahOpen or My.banking) and C_Container.GetContainerItemInfo(bag, slot) or nil
  if c and c.itemID and c.hyperlink and not c.isBound and My.Leaves(Key(c.itemID, SuffixOf(c.hyperlink)), c.itemID) then
    tip:AddLine("Itemdex leaves it alone: it's on your Don't touch list.", 0.4, 0.8, 1, true)
    return tip:Show()
  end
  local row = ahOpen and sell.scanned and My.RowAt(bag, slot)
  if not row then return end
  local yes, text = row.price ~= nil, nil
  if row.state == "searching" then
    text = "Itemdex is checking its price"
  elseif row.state == "skipped" then
    text = "Itemdex: skipped"
  elseif yes then
    text = ("|T%s:0|t Itemdex: %s for %s"):format(MARK_YES, row.checked and "goes up" or "not ticked, it would go up", Money(row.price))
  else
    text = ("|T%s:0|t Itemdex: %s"):format(MARK_NO, row.vendor and "for a vendor" or "waits, " .. tostring(row.reason or "?"))
  end
  tip:AddLine(text, 0.4, 0.8, 1, true)
  local page, pages = ui.PageOf(row)
  tip:AddLine(row.corner and "Click: to the Corner tab." or page and ("Click: to its line, page %d of %d."):format(page, pages) or "Click: to its line.",
    0.6, 0.6, 0.6, true)
  tip:Show()
end

-- A small gold sort button at the bottom left of the backpack's window, or of the one big bag's, beside your gold: sorts by suffix.
function ui.BagButton(bag)
  local money = bag and bag.MoneyFrame
  if not money then return end
  local b = CreateFrame("Button", nil, money)
  b:SetSize(22, 20)
  b:SetPoint("LEFT", 2, 0)
  b:SetFrameLevel((money:GetFrameLevel() or 0) + 5)
  b:SetNormalAtlas("bags-button-autosort-up")  -- the game's own sort button's look, in gold
  b:SetPushedAtlas("bags-button-autosort-down")
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  local look = b:GetNormalTexture()
  if look then look:SetVertexColor(1, 0.75, 0.2) end
  b:SetScript("OnClick", Safely(function() My.SortBags() end))
  Tooltip(b, "Itemdex: sorts your bags by suffix, then by type. A bag the game's own sort leaves alone stays as it is.")
end

-- Once, when the addon loads: all of that, in the game's own bag windows.
function ui.HookBags()
  pcall(ui.BagButton, ContainerFrame1)
  pcall(ui.BagButton, ContainerFrameCombinedBags)
  if type(ContainerFrameItemButton_OnClick) == "function" then
    hooksecurefunc("ContainerFrameItemButton_OnClick", function(self, button)
      if button == "LeftButton" then pcall(ui.BagClicked, self) end
    end)
  end
  if GameTooltip.SetBagItem then
    hooksecurefunc(GameTooltip, "SetBagItem", function(tip, bag, slot) pcall(ui.BagTip, tip, bag, slot) end)
  end
end

-- Hovering a line, or the card: the item's whole tooltip, and under it what Itemdex makes of it.
function ui.Hover(self)
  ui.over, ui.overWhat = self, self.data  -- (what's known of the one under your mouse is old? Then that's looked up again first: buy.Due)
  if not (self.link or self.itemID) then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
  if self.data and ui.tab == "sell" then pcall(CompareTooltip, self.data) end  -- a slip here mustn't lose the tooltip
  if self.held and ui.tab == "held" then pcall(ui.HeldTooltip, self.held) end
  if (self.offer or self.entry) and ui.tab == "buy" then pcall(ui.BuyTooltip, self.offer, self.entry) end
  if self.piece and ui.tab == "corner" then pcall(corner.Tooltip, self.piece) end
  if self.mine and ui.tab == "mine" then pcall(auctions.Tooltip, self.mine) end
  if self.banked and ui.tab == "bank" then pcall(bank.Tooltip, self.banked) end
  if self.leave and ui.tab == "leave" then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Itemdex leaves it alone", 0.4, 0.8, 1)
    GameTooltip:AddLine("Remove, or a right-click: for sale again, when it's worth it.", 1, 0.82, 0, true)
  end
  if ui.OfLine(self) then GameTooltip:AddLine("Right-click: Itemdex leaves it alone from now on.", 0.6, 0.6, 0.6, true) end
  local ok, lit, slots = pcall(ui.Lights)
  if ok and lit == 0 and #slots > 0 then  -- that bag is closed
    GameTooltip:AddLine(("It's in your %s. With your bags open it lights up there."):format(BagName(slots[1].bag)), 0.6, 0.6, 0.6, true)
  end
  GameTooltip:Show()
end

function ui.Leave()
  ui.over = nil
  pcall(ui.Lights)
  GameTooltip:Hide()
end

-- Your mouse just got to a button that sells or buys: a click may follow (My.PressDue).
function ui.Aim()
  ui.aimed = GetTime()
end

-- Something let go of over the window, or a click with it in your hand: on the Don't touch list it goes, when that's what you're looking at.
function ui.Dropped()
  if ui.tab == "leave" then ui.Drop() end
end

-- A right-click on a line: Itemdex leaves that alone from now on. On the Don't touch list itself: no longer.
function ui.RightClicked(line)
  local x = ui.tab == "leave" and line.leave
  if x then return My.HandsOn(x.key, x.itemID, x.link) end
  x = ui.OfLine(line)
  if x then My.HandsOff(x.key, x.itemID, x.link) end
end

-- The thing a right-click on a line would put there, if any.
function ui.OfLine(line)
  local x = ui.tab == "sell" and line.data or ui.tab == "bank" and line.banked or ui.tab == "held" and line.held or nil
  return x and x.state ~= "posted" and x.state ~= "gone" and x or nil
end

local function MakeRow(r)
  local row = CreateFrame("Button", nil, frame)
  row:SetHeight(ROW_H - 2)
  row:SetPoint("TOPLEFT", 14, ROW_TOP - (r - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", -14, ROW_TOP - (r - 1) * ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")  -- the next one up: lit, with a bar in front (gold, or the color of how your auction stands)
  row.bg:SetAllPoints()
  row.edge = row:CreateTexture(nil, "BORDER")
  row.edge:SetPoint("TOPLEFT", -4, 0)
  row.edge:SetPoint("BOTTOMLEFT", -4, 0)
  row.edge:SetWidth(4)
  local glow = row:CreateTexture(nil, "HIGHLIGHT")  -- under your mouse: a click does something
  glow:SetAllPoints()
  glow:SetColorTexture(1, 1, 1, 0.07)
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(22, 22)
  row.check:SetPoint("LEFT", -2, 0)
  row.check:SetScript("OnClick", Safely(function(self)
    if row.kind then My.KeepKind(row.kind, self:GetChecked()) else ToggleSell(row.data, self:GetChecked()) end
  end))
  row.check:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.kind and "Ticked: Itemdex leaves all of these alone. Take the tick away, and they're for sale like everything else."
      or "Ticked: Post sells it. Itemdex remembers your choice for this item.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  row.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
  for c = 1, 4 do  -- List today, Lowest now, Average, Sold a day: right-aligned under the header's names (where: ui.Fit)
    local col = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    col:SetJustifyH("RIGHT")
    col:SetWordWrap(false)
    row.cols[c] = col
  end
  -- Buy tab: buys this one, whatever's next. Auctions tab: takes this one down. Bank tab: takes it out. Don't touch: off the list
  row.buy = Button(row, "Buy", 44, 22)
  row.buy:SetPoint("RIGHT", -2, 0)
  row.buy:SetScript("OnClick", Safely(function()
    if row.offer then buy.Now(row.offer) elseif row.mine then auctions.Cancel(row.mine) elseif row.banked then bank.Go("one", row.banked.key)
      elseif row.leave then My.HandsOn(row.leave.key, row.leave.itemID, row.leave.link) end
  end))
  row.buy:SetScript("OnEnter", function()
    ui.Aim()
    ui.Hover(row)
  end)
  row.buy:SetScript("OnLeave", ui.Leave)
  if row.buy.SetMotionScriptsWhileDisabled then row.buy:SetMotionScriptsWhileDisabled(true) end  -- greyed out it still says why
  row.buy:Hide()
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnReceiveDrag", Safely(ui.Dropped))
  row:SetScript("OnClick", Safely(function(self, button)
    if button == "RightButton" then return ui.RightClicked(self) end
    if ui.tab == "leave" then return ui.Dropped() end
    if ui.tab == "buy" and (self.offer or self.entry) then
      local link = self.link or select(2, C_Item.GetItemInfo(self.itemID))
      if link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
      return buy.Clicked(self.offer, self.entry)
    end
    if ui.tab == "mine" and self.mine and not (IsModifiedClick and IsModifiedClick()) then return auctions.Clicked(self.mine) end
    if ui.tab == "held" and self.held and not (IsModifiedClick and IsModifiedClick()) then return ui.FindHeld(self.held) end
    if ui.tab == "bank" and self.banked and not (IsModifiedClick and IsModifiedClick()) then return bank.Clicked(self.banked) end
    if not (ui.tab == "sell" and self.data or ui.tab == "held" and self.held or ui.tab == "corner" and self.piece or self.mine or self.banked) then return end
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
  c.link, c.itemID, c.data, c.offer, c.entry, c.held, c.piece, c.mine, c.banked = nil, nil, nil, nil, nil, nil, nil, nil, nil
  c.icon:SetShown(line ~= nil or ui.tab == "leave")
  if ui.tab == "leave" then  -- the place to drop a thing on
    c.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    c.name:SetText(ui.holding and GREEN .. "Drop it here|r" or "Drag a thing from your bags to here")
    c.level:SetText("")
    return c.text:SetText("Then Itemdex leaves it alone. It's for what you carry for yourself.")
  end
  if not line then
    c.name:SetText("")
    c.level:SetText("")
    return c.text:SetText(GREY .. (ui.tab == "sell" and "The next one shows here, so you needn't hover over it. Click a line to see it here."
      or "The next one shows here, so you needn't hover over it.") .. "|r")
  end
  c.link, c.itemID, c.data, c.offer, c.entry = line.link, line.itemID, line.row, line.offer, line.entry
  c.held, c.piece, c.mine, c.banked = line.held and line or nil, line.piece, line.mine, line.banked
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
  c:SetScript("OnReceiveDrag", Safely(ui.Dropped))
  c:SetScript("OnClick", Safely(function(self)
    if ui.tab == "leave" then return ui.Dropped() end
    if self.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
  end))
end

-- Under the card, on the Sell tab: the price of the one that's next. A box to type your own over it, and buttons: 1c under the lowest, its average,
-- 10% less, 10% more, and the same for all that nobody else sells.
function ui.MakeOwn()
  local e = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  w.own = e
  e:SetSize(92, 20)
  e:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 18, BOTTOM - 29 - CARD)
  e:SetAutoFocus(false)
  e:SetMaxLetters(20)
  e:SetJustifyH("RIGHT")
  e:SetTextInsets(0, 6, 0, 0)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self)
    self.escape = true
    self:ClearFocus()
  end)
  e:SetScript("OnEditFocusGained", Safely(function(self)
    self.row, self.was, self.escape = Chosen(), self:GetText(), nil
    if not (self.row and self.row.offers) then return self:ClearFocus() end
    sell.chosen = self.row  -- it stays the next one while you type
    self:HighlightText()
  end))
  -- Enter, a click somewhere else or the Sell button: what you typed counts. Escape: it doesn't.
  e:SetScript("OnEditFocusLost", Safely(function(self)
    local row, text, escape = self.row, strtrim(self:GetText() or ""), self.escape
    self.row, self.escape, self.unread = nil, nil, nil
    self:HighlightText(0, 0)
    if not row or escape or text == strtrim(self.was or "") or not self:IsVisible() then return Refresh() end
    local price = My.ReadMoney(text)
    if not price and text ~= "" then
      self.unread = true
      Say("That's no price Itemdex can read. Type it like 2g 50s, or 2.5 for the same.", true)
      return Refresh()
    end
    My.Own(price, nil, row)
  end))
  Tooltip(e, "What the one that's next goes up for. Know better? Click here and type your own price: 2g 50s, or 2.5 for the same. Empty: Itemdex's "
    .. "own again. The website's Your bags page shows how your own prices do.")
  local function Set(how, width, tip)  -- one press sets that price. The tooltip says which, or why it can't
    local b = Button(frame, "", width, 20)
    b:SetScript("OnClick", Safely(function() My.Set(how) end))
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(tip(), 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    return b
  end
  w.under = Set("under", 66, function()
    local row = Chosen()
    local price, low = nil, nil
    if row then price, low = My.Under(row) end
    return price and ("%s: %s under the lowest, %s."):format(Money(price), Money(settings.undercut), Money(low))
      or row and row.offers and "Nobody else sells one, so there's no lowest to go under." or "The lowest anyone else asks, less a copper."
  end)
  w.under:SetPoint("LEFT", e, "RIGHT", 5, 0)
  w.average = Set("average", 62, function()
    local row = Chosen()
    local price, mark = nil, nil
    if row then price, mark = My.LineAverage(row) end
    return price and ("%s%s: what it sells for on average%s."):format(mark, Money(price), mark == "" and "" or ", an estimate, as too few sold last week")
      or "What it sells for on average. That's not known for this one."
  end)
  w.average:SetPoint("LEFT", w.under, "RIGHT", 3, 0)
  local function Touch(label, sign, tip)
    local b = Button(frame, label, 46, 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", Safely(function(_, button) My.Nudge(sign * (button == "RightButton" and 50 or 10)) end))
    Tooltip(b, tip .. " for the one that's next (right-click: 50%). When nobody else sells it, Itemdex remembers that for the item.")
    return b
  end
  w.less = Touch("-10%", -1, "Asks 10% less")
  w.less:SetPoint("LEFT", w.average, "RIGHT", 3, 0)
  w.more = Touch("+10%", 1, "Think it's worth more? Asks 10% more")
  w.more:SetPoint("LEFT", w.less, "RIGHT", 3, 0)
  w.same = Button(frame, "Same for all", 92, 20)
  w.same:SetPoint("LEFT", w.more, "RIGHT", 8, 0)
  w.same:SetScript("OnClick", Safely(function() My.ForAll() end))
  w.same:SetScript("OnEnter", function(self)
    local more = math.floor(((tonumber(settings.scarce) or self.times or 1) - 1) * 100 + 0.5)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(settings.scarce and self.on and ("Whatever nobody else sells goes up for %d%% %s, as you wanted. Click: Itemdex's own prices again."):format(
      math.abs(more), more > 0 and "more" or "less") or ("Asks %d%% %s for everything nobody else sells, from now on. (Not for what you gave a price of its "
      .. "own.)"):format(math.abs(more), more > 0 and "more" or "less"), 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  w.same:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- row: the next one to go up, on the Sell tab.
function ui.DrawOwn(selling, row)
  local e, can = w.own, row ~= nil and row.offers ~= nil and not row.corner
  for _, x in ipairs({ e, w.under, w.average, w.more, w.less }) do x:SetShown(selling) end
  w.under:SetText(My.Plain(settings.undercut) .. " under")
  w.average:SetText("Average")
  for b, price in pairs({ [w.under] = can and My.Under(row) or 0, [w.average] = can and My.LineAverage(row) or 0 }) do
    b:SetEnabled(price > 0)
    -- lit: that's what it goes up for now
    if price > 0 and (row.price or row.alt) == math.max(1, PostPrice(price)) then b:LockHighlight() else b:UnlockHighlight() end
  end
  if not e:HasFocus() then e:SetText(can and (row.price or row.alt) and My.Plain(row.price or row.alt) or "") end
  e:SetEnabled(can)
  w.more:SetEnabled(can and row.base ~= nil)
  w.less:SetEnabled(can and row.base ~= nil)
  local x = can and row.yes and not CheapestOther(row, row.offers) and tonumber(settings.mine[row.key]) or nil
  w.same.on = can and row.yes and settings.scarce ~= nil and (x == nil or x == settings.scarce) and not CheapestOther(row, row.offers) or false
  w.same.times = x
  w.same:SetShown(selling and (w.same.on or x ~= nil and x ~= 1))
  w.same:SetText(w.same.on and "Not for all" or "Same for all")
  if w.preview.below ~= selling then  -- under that row, or in its place
    w.preview.below = selling
    local top = BOTTOM - CARD - (selling and 53 or 30)
    w.preview:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 14, top)
    w.preview:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -14, top)
    w.preview:SetHeight(selling and 44 or 60)
  end
end

-- The column names of a list whose lines have a button (Buy, Auctions), over them, with what each one means; and at the left some words (h.count).
function ui.MakeHeader(how, names)
  local h = CreateFrame("Frame", nil, frame)
  h:SetHeight(14)
  h:SetPoint("TOPLEFT", 14, ROW_TOP + 15)
  h:SetPoint("TOPRIGHT", -14, ROW_TOP + 15)
  h.count = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  h.count:SetPoint("LEFT", 2, 0)
  h.count:SetJustifyH("LEFT")
  h.count:SetWordWrap(false)
  for c, x in ipairs(names) do
    local b = CreateFrame("Frame", nil, h)
    b:SetSize(ui.columns[how][c][2], 14)
    b:SetPoint("RIGHT", ui.columns[how][c][1], 0)
    b:EnableMouse(true)
    local name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("RIGHT", 0, 0)
    name:SetJustifyH("RIGHT")
    name:SetText(x[1])
    if c == 1 then h.count:SetPoint("RIGHT", name, "LEFT", -6, 0) end
    Tooltip(b, x[2])
  end
  h:Hide()
  return h
end

function ui.MakeHeaders()
  local pace = "How many of these sell a day here, by the last 7 days. 0.5: one every two days."
  w.buyHeader = ui.MakeHeader("buy", {
    { "Costs", "What it costs, all of the line. (\"max\": not looked up yet, so the most it's worth paying.)" },
    { "Sells for", "What it should sell for, all of the line." },
    { "You'd make", "What's left for you once it's sold: what it sells for, less the auction house's share and what it costs." },
    { "Sold a day", pace },
  })
  local words = CreateFrame("Frame", nil, w.buyHeader)
  words:SetAllPoints(w.buyHeader.count)
  words:EnableMouse(true)
  words:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Your list, and what Itemdex finds itself", 1, 1, 1)
    for _, text in ipairs(ui.LiveLines()) do GameTooltip:AddLine(text, 1, 0.82, 0, true) end
    GameTooltip:Show()
  end)
  words:SetScript("OnLeave", function() GameTooltip:Hide() end)
  w.buyHeader.words = words
  local h = ui.MakeHeader("mine", {
    { "Your price", "What you ask for it. For a stack: for one of it." },
    { "Cheapest other", "The least anyone else asks for one right now. \"none\": nobody else has one up." },
    { "Sold a day", pace },
  })
  w.mineHeader = h
  h.count:SetText(RED .. "undercut|r  " .. GREEN .. "cheapest|r  |cffffd100only one|r")
  w.bankHeader = ui.MakeHeader("bank", {
    { "List today", "What it would go up at now. Grey: it waits, as it usually sells for more than that." },
    { "Average", "What it sells for on average." },
    { "Sold a day", pace },
  })
  w.bankHeader.count:SetText("|T" .. MARK_YES .. ":12|t sells now  |T" .. MARK_NO .. ":12|t waits")
  local legend = CreateFrame("Frame", nil, h)
  legend:SetAllPoints(h.count)
  legend:EnableMouse(true)
  Tooltip(legend, "Red: somebody asks less than you. Orange: somebody asks the same. Green: yours is the cheapest. Gold: nobody else has one up. Grey: not "
    .. "looked up yet, or its time is up. Undercut ones are on top. Leave them up: up to 4 in 10 still sell before their day is over, and taking one down "
    .. "loses its deposit. With this tab open it looks again every two minutes.")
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
    settings[My.banking and "bankpos" or "pos"] = { point, relPoint, x, y }  -- remembered for next time, at your bank apart
  end)
  frame:SetScript("OnReceiveDrag", Safely(ui.Dropped))
  frame:SetScript("OnMouseUp", Safely(ui.Dropped))
  if frame.CloseButton and frame.CloseButton.HookScript then  -- closed at your bank: it stays closed there, till you open it again
    frame.CloseButton:HookScript("OnClick", function() if My.banking then settings.bankshut = true end end)
  end
  frame:SetScript("OnShow", function() Refresh() end)
  frame:SetScript("OnHide", function()
    if w.menu then w.menu:Hide() end
    ui.over, ui.ready, ui.puts = nil, nil, nil
    pcall(ui.Lights)
  end)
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
  for _, x in ipairs({  -- the second width: with the Corner tab there (ui.Arrange, in the same order)
    { "sell", "Sell", 42, 40, "What's in your bags: what goes up and for how much, and what waits for a better price (X)." },
    { "buy", "Buy", 40, 38, "What's worth buying to sell on, the most profit first. Every line has its own Buy button." },
    { "mine", "Auctions", 84, 82, "What you have up for sale, and whether somebody asks less for it: the red number says for how many. Better than the auction "
      .. "house's own Auctions tab, which doesn't tell you." },
    { "held", "Unsold", 52, 48, "Everything you have that hasn't sold: in your bags, up for sale, in your mailbox or in your bank. What you've had "
      .. "the longest comes first." },
    { "bank", "Bank", 58, 54, "What's in your bank, as you last saw it, and what of it sells now: the green number says how many. At your bank it opens by "
      .. "itself: one click puts away what you don't sell now, one takes out what sells." },
    { "worth", "Wealth", 54, 50, "What you're worth, your gold and about what your things would bring, and how it grows." },
    { "corner", "Corner", 50, 50, "The experiment you switched on in Itemdex Sync: buy up every cheap green of one suffix, one armor type and ten "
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
  w.duration:SetPoint("BOTTOMLEFT", 314, 40)  -- beside Skip
  w.duration:SetScript("OnClick", Safely(function()
    settings.duration = settings.duration % 3 + 1
    Say("New auctions last " .. DurationLabel(settings.duration) .. ".", true)
    Refresh()
  end))
  Tooltip(w.duration, "How long your auctions last. 24 hours is best when you come by once or twice a day: more of them sell, "
    .. "for a bigger deposit (you get that back when they do). Click to change.")

  -- on the Buy tab, under the list: the list Buy buys from, and its menu
  w.list = Button(frame, "", 116, 20)
  w.list:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 22)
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
    if ui.tab == "mine" then
      auctions.Open(true)
      return Refresh()
    end
    if ui.tab == "buy" then ScanList(nil, true) else ScanBags(true) end
    if ui.tab == "corner" then corner.Scan() end
  end))
  Tooltip(w.scan, "Looks everything up again: your shopping list on Buy, your bags on Sell, your auctions on Auctions. You seldom need it: Itemdex "
    .. "remembers what it looked up, also when you close the auction house, and checks what's older than ten minutes again by itself. "
    .. "It never buys or posts.")

  w.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  w.summary:SetPoint("TOPLEFT", 14, -74)
  w.summary:SetPoint("TOPRIGHT", -14, -74)
  w.summary:SetJustifyH("LEFT")

  -- the Sell list's box that ticks every line, its legend and column names, over its columns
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
    { "Sold a day", "sells", "How many of these sell a day here, by the last 7 days. 0.5: one every two days. Click: what sells fastest on top." },
  }) do
    local b = CreateFrame("Button", nil, w.header)
    b:SetSize(ui.columns.sell[c][2], 14)
    b:SetPoint("RIGHT", ui.columns.sell[c][1], 0)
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
  for _, x in ipairs({ { "LEFT", 52, "Where it is" }, { "RIGHT", ui.columns.held[3][1], "Sold a day" }, { "RIGHT", -4, "You've had it" } }) do
    local name = w.heldHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint(x[1], x[2], 0)
    name:SetText(x[3])
  end
  w.heldHeader:Hide()
  ui.MakeHeaders()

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
    .. "auctions up, what's ticked in your bags and what's in your mailbox. (Only what the alarm rings for then is still worth it: it "
    .. "leaves you " .. Money(buy.live.best) .. " or more.) Click for more, right-click for less, or type /itemdex limit 25.")
  w.limit:SetPoint("LEFT", w.keep, "RIGHT", 6, 0)
  w.alarm = Button(frame, "", 92, 20)
  w.alarm:SetPoint("LEFT", w.limit, "RIGHT", 6, 0)
  w.alarm:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ui.AlarmMenu() end
  end))
  w.alarm:SetScript("OnEnter", function(self) ui.AlarmTooltip(self) end)
  w.alarm:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- what Itemdex leaves alone: its list, and a place to drop things on
  w.leave = Button(frame, "Don't touch", 92, 20)
  w.leave:SetPoint("BOTTOMRIGHT", -12, BOTTOM - 22)
  w.leave:SetScript("OnReceiveDrag", Safely(ui.Drop))
  w.leave:SetScript("OnClick", Safely(function()
    if ui.Drop() then return end
    if ui.tab == "leave" then return ShowTab(ui.before or "sell") end
    ui.before = ui.tab
    ShowTab("leave")
  end))
  Tooltip(w.leave, "What Itemdex leaves alone: it doesn't sell it, and doesn't put it in your bank. Food, oils, reagents and tools are on it already. Add a thing: "
    .. "right-click its line, or drag it from your bags onto this button. Click to see the list.")
  w.tidy = Button(frame, "Tidy", 50, 20)
  w.tidy:SetPoint("RIGHT", w.leave, "LEFT", -4, 0)
  w.tidy:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ui.TidyMenu() end
  end))
  Tooltip(w.tidy, "Tidies your bags: the check marks together, or everything by suffix, then by type. It sells nothing.")
  w.sort = Button(frame, "Sort", 50, 20)
  w.sort:SetPoint("RIGHT", w.tidy, "LEFT", -4, 0)
  w.sort:SetScript("OnClick", Safely(function()
    if w.menu:IsShown() then w.menu:Hide() else ui.SortMenu() end
  end))
  Tooltip(w.sort, "The order of this list: check marks or X's on top, what nobody else sells, the highest price, the oldest, the "
    .. "highest item level, by suffix, by name, or as your bags hold it. A click on a column's name sorts by that. When you come back "
    .. "from the mailbox, what's new in your bags is above all that.")
  ui.MakeCard()
  ui.MakeWorth()

  w.preview = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ui.MakeOwn()
  w.preview:SetJustifyH("LEFT")
  w.preview:SetJustifyV("TOP")

  -- named, so a macro can click it too: /click ItemdexActionButton
  w.action = Button(frame, "Buy", 210, 30, "ItemdexActionButton")
  w.action:SetPoint("BOTTOMLEFT", 12, 36)
  w.action:SetScript("OnClick", Safely(Act))
  w.action:SetScript("OnEnter", function()  -- under the window: it mustn't cover the line that says what's next
    ui.Aim()
    ui.ready = true
    if not search.Free() then Refresh() end
    pcall(ui.Lights)
    GameTooltip:SetOwner(frame, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -2)
    GameTooltip:SetText("Each press does the one thing the line above it says, then goes on to the next. Give it a key: Options, "
      .. "Keybindings, AddOns, Itemdex.", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  w.action:SetScript("OnLeave", function()
    ui.ready = nil
    pcall(ui.Lights)
    GameTooltip:Hide()
  end)
  w.skip = Button(frame, "Skip", 80, 30)
  w.skip:SetPoint("LEFT", w.action, "RIGHT", 6, 0)
  w.skip:SetScript("OnClick", Safely(Skip))
  Tooltip(w.skip, "Leaves out the one shown above (for this visit) and moves on to the next.")
  -- at your bank, in place of those two: what one click moves. The label's %d: how many
  w.moves = {}
  for i, x in ipairs({
    { "in", "Put %d in the bank", 152, "Puts what's in your bags into your bank, so there's room for your mail: the X's, and what you didn't put up." },
    { "sells", "Take out %d that sell", 146, "Takes out what sells now (the check marks). Then put it up at the auction house: it's on top of the Sell list there." },
    { "all", "Take all %d out", 108, "Takes everything in this list out, what sells now first, till your bags are full." },
  }) do
    local b = Button(frame, "", x[3], 30)
    b.how, b.label = x[1], x[2]
    if i == 1 then b:SetPoint("BOTTOMLEFT", 12, 36) else b:SetPoint("LEFT", w.moves[i - 1], "RIGHT", 4, 0) end
    b:SetScript("OnClick", Safely(function(self) bank.Go(self.how) end))
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(x[4], 1, 1, 1, 1, true)
      if not bank.move then
        local going, stays = bank.Plan(self.how)
        local room = bank.Room(self.how ~= "in")
        if self.how == "in" and bank.Stay(stays) ~= "" then GameTooltip:AddLine("Stays with you: " .. bank.Stay(stays) .. ".", 1, 0.82, 0, true) end
        if #going > room then
          GameTooltip:AddLine((self.how == "in" and "Your bank has %d free place%s: what fits goes in." or "Your bags have %d free place%s: what fits comes out."):format(
            room, room == 1 and "" or "s"), 1, 0.6, 0.2, true)
        end
        ui.puts = self.how == "in" or nil
        pcall(ui.Lights)
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
      ui.puts = nil
      pcall(ui.Lights)
      GameTooltip:Hide()
    end)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    b:Hide()
    w.moves[i] = b
  end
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
    settings[My.banking and "bankpos" or "pos"] = { point, relPoint, x, y }
  end)
  Tooltip(grip, "Drag for a bigger window: more lines a page. The mouse wheel turns the pages.")
  frame:SetScript("OnSizeChanged", function()
    Layout()
    Refresh()
  end)
end

-- Next to the auction house (at your bank: next to that) when it fits on screen, unless you've moved the window before.
function PlaceWindow()
  frame:ClearAllPoints()
  local pos = settings[My.banking and "bankpos" or "pos"]
  if type(pos) == "table" and type(pos[1]) == "string" then
    frame:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
    return
  end
  local by = AuctionHouseFrame
  if My.banking then by = BankFrame end
  local right = by and by:IsShown() and by:GetRight()
  if right and UIParent:GetRight() and right + 8 + (tonumber(frame:GetWidth()) or WIDTH) <= UIParent:GetRight() then
    frame:SetPoint("TOPLEFT", by, "TOPRIGHT", 8, 0)
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -100)
  end
end

function Toggle()
  if frame:IsShown() then
    if My.banking then settings.bankshut = true end
    frame:Hide()
  else
    if My.banking then settings.bankshut, ui.tab, ui.page = nil, "bank", 1 end
    if ahOpen or My.banking then PlaceWindow() end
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

-- You opened your bank: the window opens beside it by itself, on its own tab, and closes with it. (You closed it there last time? Then it stays
-- closed, and the button under the bank opens it.)
function ui.AtBank()
  if not ui.bankButton and BankFrame then
    ui.bankButton = Button(BankFrame, "Itemdex", 90)
    ui.bankButton:SetPoint("TOPRIGHT", BankFrame, "BOTTOMRIGHT", -4, -2)
    ui.bankButton:SetScript("OnClick", Safely(Toggle))
    Tooltip(ui.bankButton, "Opens or closes the Itemdex window: what in your bank sells now, and one click to put things away or take them out.")
  end
  bank.Changed()
  if settings.bankshut then return end
  ui.tab, ui.page, ui.turned, bank.chosen = "bank", 1, nil, nil
  Say("", true)
  PlaceWindow()
  frame:Show()
  Refresh()
end

function ui.LeftBank()
  bank.Stop()
  if not ahOpen then frame:Hide() end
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
  if rules < 6 then  -- from an older Itemdex: what's new. 24-hour auctions (8 hours were what 3.0 used), and your own touches
    -- (+10%, -10%) start over: they were on top of prices set another way
    if rules < 4 then settings.duration = DEFAULTS.duration end
    settings.news, settings.mine = rules < 3 and 3 or rules < 5 and 5 or 36, {}
  end
  if rules > 5 and rules < 8 and not settings.news then settings.news = 31 + rules end  -- (from 3.6: first what 3.7 brought)
  if rules < 7 then  -- food, oils and reagents are on the Don't touch list now: a tick from before doesn't put them up for sale
    for key, ticked in pairs(type(settings.sell) == "table" and settings.sell or {}) do
      local id = tonumber((strsplit(":", tostring(key))))
      if ticked and id and C_Item.GetItemInfoInstant(id) and My.Kind(id) then settings.sell[key] = nil end
    end
  end
  settings.rules = 8
  if settings.duration ~= 1 and settings.duration ~= 2 and settings.duration ~= 3 then settings.duration = DEFAULTS.duration end
  if settings.alarm ~= "off" and not buy.live.Sound() then settings.alarm = DEFAULTS.alarm end
  if not SORTS[settings.sort] then settings.sort = DEFAULTS.sort end
  if type(settings.bag) ~= "number" or settings.bag < 0 or settings.bag > BAGS then settings.bag = nil end
  if type(settings.basket) ~= "string" then settings.basket, settings.basketFrom = nil, nil end
  local look = tonumber(settings.look) or 0
  if look < 33 and type(settings.size) == "table" and tonumber(settings.size[2]) then  -- 3.3: the card under the list takes room, so a
    settings.size[2] = settings.size[2] + CARD + 4                                     -- window you sized grows by it, once
  end
  if look < 37 and type(settings.size) == "table" and tonumber(settings.size[2]) then  -- 3.7: and the row for its price
    settings.size[2] = settings.size[2] + 6
  end
  if look < 40 and rules > 7 and not settings.news then settings.news = 40 end  -- 4.0: once, what's new
  settings.look = 40
  for _, t in ipairs({ "spent", "got", "sell", "log", "auctions", "mine", "vendor", "gold", "mailed", "bank", "who", "journeys",
                       "corners", "suffixIDs", "sums", "up", "leave", "kinds", "looks" }) do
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
  ui.HookBags()
end

handlers.AUCTION_HOUSE_SHOW = function()
  if My.banking then handlers.BANKFRAME_CLOSED() end  -- (the game should have said so)
  ahOpen = true
  visit = { spent = 0, bought = 0, posted = 0, at = GetTime() }
  buy.careful, buy.answered = nil, nil
  sell.gap, sell.readyAt, sell.good = sell.least or POST_GAP, 0, 0  -- a new visit starts with the short wait between posts
  sell.looked, sell.strict, sell.sorted = nil, nil, nil
  search.busy = nil
  wipe(search.queue)
  search.job, search.hold, ui.over, ui.clicked, ui.aimed, search.calm = nil, nil, nil, nil, nil, GetTime() + 4
  search.Tidy()
  buy.live.Visit(true)
  corner.Reset()
  My.bank.Reset()
  auctions.Load()
  auctions.Reset()
  MakeAHButton()
  local d, why = Data()
  local shelf = corner.Shelf()
  local _, uncounted = ListCounts(d)
  ui.tab, ui.page, ui.auto, ui.rest, My.auctions = "sell", 1, true, 0, nil  -- sell first: that makes room, and gold
  PlaceWindow()
  frame:Show()
  if settings.news == 39 or settings.news == 40 then  -- once, after 4.0 came
    settings.news = nil
    Print("New: Itemdex watches the auction house for you. Leave the Buy tab open: it goes through all weapons and armor there, again and again, about once a minute. "
      .. "When something cheap comes in, it's on top of your list and an alarm rings, one of the game's own sounds. Be quick then: most of them are gone within five "
      .. "minutes. The Alarm button under the list plays the other sounds, a murloc for one, or switches it off.")
  elseif settings.news == 38 then  -- once, after 3.8 came (and 4.0's the next time)
    settings.news = 40
    Print(("New: your rule for the X's. First Itemdex looks at the cheapest one for sale. Does it cost the average or more? Then yours goes up, 1 copper "
      .. "under it. It's only for a vendor when they pay %d%% of that price, or more."):format(FAST.vendor * 100 + 0.5))
  elseif settings.news == 37 then  -- once, after 3.7 came (and 3.8's the next time)
    settings.news = 38
    Print("New: two more buttons for the price of the one that's next: 1c under the lowest, and its average. Right-click a line and Itemdex leaves that thing "
      .. "alone from now on: food, oils and reagents are on that Don't touch list already. And Itemdex opens at your bank, too: one click puts away what you "
      .. "don't sell now, so there's room for your mail, and it tells you what in there sells.")
  elseif settings.news == 36 then  -- once, after 3.6 came (and 3.7's the next time)
    settings.news = 37
    Print("New: far fewer X's. What nobody else sells goes up for double what it's worth (half more over level 40), and you can type your own "
      .. "price in the box under the list. No more waiting between posts. Hover a line and it lights up in your bags; click a thing in your bags and "
      .. "the list goes to it. What's new in your bags is on top, and Tidy can sort your bags by suffix. The Auctions tab shows what you have "
      .. "up, with those somebody asks less for on top, in red. And every list says how many of a thing sell a day.")
  elseif settings.news == 5 then  -- once, after 3.2 came
    settings.news = nil
    Print("New: your price rule. 1 copper under the cheapest, and an X when that's under the average. Nobody else sells one? Then it "
      .. "asks more. Start at any line and press on: the next one is the one below, and the page stays. Each line shows the item level "
      .. "and how long you've had it, the Unsold tab lists what you've had the longest, and Tidy puts what's ready together.")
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
      if not sell.scanned then ScanBags() end
      My.AskAuctions()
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
  My.Leave()
  My.bank.Reset()
  ClearPost()
  wipe(search.queue)
  search.job = nil
  buy.token, sell.token = NewToken(buy.token), NewToken(sell.token)
  buy.live.Visit(false)
  buy.Clear()
  buy.scanned = false
  wipe(sell.rows)  -- bag contents change while you're away: another look next time (what it looked up stays: search.keys)
  wipe(sell.bagList)
  sell.scanned, sell.chosen, sell.last, sell.waits, sell.loose = false, nil, nil, nil, nil
  if not (sell.tidy and sell.tidy.free) then sell.tidy = nil end
  wipe(sell.own)
  corner.Reset()
  auctions.Reset()
  My.TrackSoon()
  frame:Hide()
  if visit.bought > 0 or visit.posted > 0 then
    Print(("This visit: bought %d for %s, posted %d. Type /reload to save Itemdex's record of it now "
      .. "(the game saves addon data only on /reload or logout)."):format(visit.bought, Money(visit.spent), visit.posted))
  end
end

handlers.MERCHANT_SHOW = function() My.AtVendor() end

handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function()
  search.busy = nil
  Next()
  if search.Ready() then Refresh() end  -- a button may have waited for that
end

handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function()
  local job, p = search.job, buy.pending
  -- (Itemdex sends a search only when nothing else is on its way: with a purchase waiting behind it, that's what was dropped)
  if p and (buy.state == "quote" or buy.state == "buying" and not p.quote) then return buy.Dropped(p) end
  if job and not job.got then
    buy.live.Pace(nil)  -- it has enough of them for now
    Retry(job)
  end
end

handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() BrowseArrived(nil) end
handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added)
  local look = buy.live.look
  added = type(added) == "table" and added or {}
  if look and look.mine == search.browses and not (search.job and search.job.kind == "browse") then  -- (you scrolled the game's own list down)
    return buy.live.Read(look, added)
  end
  BrowseArrived(added)
end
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
      buy.Rest()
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
    buy.Rest()
    Say("Stacks take a second click here: click Confirm to pay.")
    Refresh()
  end
end
handlers.ADDON_ACTION_BLOCKED, handlers.ADDON_ACTION_FORBIDDEN = Blocked, Blocked

handlers.OWNED_AUCTIONS_UPDATED = function()
  auctions.Arrived()
  Refresh()
end

handlers.AUCTION_CANCELED = function(id) auctions.Canceled(id) end

-- The game says it when one of yours sells, wherever you are.
handlers.AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION = function(what, _, id)
  if what ~= ((Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold) or 4) or not id then return end
  for _, m in ipairs(auctions.list) do
    if m.id == id then m.sold = true end
  end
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
    if err == NOT_FOUND then
      Say("Somebody was faster: " .. p.name .. " is gone. Nothing was bought.")
    else
      Say("The auction house refused " .. p.name .. ": " .. ErrorText(err) .. " Nothing was bought.")
    end
  elseif sell.state == "posting" then
    local p = sell.pending
    if err == IS_BUSY then return Refused(p) end  -- "The Auction House is busy": too fast
    ClearPost()
    Say("The auction house refused " .. p.name .. ": " .. ErrorText(err) .. " Nothing was posted.")
  elseif auctions.going then
    auctions.Refused(err)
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
handlers.AUCTION_HOUSE_AUCTION_CREATED = function(id)
  local p = sell.pending
  if p and sell.state == "posting" then
    p.auction = tonumber(id)  -- its number there
    Posted(p)
  else
    auctions.stale = true  -- put up in the game's own window
  end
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
  buy.live.Listen(false)  -- (the game's sound setting, should it have closed while Itemdex was on watch)
  SaveBags()
  Reloaded()
  My.TrackSoon()
end
handlers.PLAYER_LOGOUT = function()  -- also on /reload: the last word before the file is written
  for _, save in ipairs({ SaveBags, My.Track, My.SaveGold, My.Journey, corner.Save, auctions.Save }) do pcall(save) end  -- a slip in one mustn't cost the others
  pcall(buy.live.Listen, false, true)
end

-- Your bank: only while it's open.
handlers.BANKFRAME_OPENED = function()
  My.banking = true
  My.ReadBank()
  My.TrackSoon()
  ui.AtBank()
end
handlers.BANKFRAME_CLOSED = function()
  if not My.banking then return end  -- the game can send this twice
  My.banking = nil
  ui.LeftBank()
  My.TrackSoon()
end
handlers.PLAYERBANKSLOTS_CHANGED = function()
  My.ReadBank()
  My.bank.Changed()
  My.TrackSoon()
  Refresh()
end

-- Something on your cursor, or no longer: the Don't touch button says you can drop it there.
handlers.CURSOR_CHANGED = function()
  if not (frame and frame:IsShown()) or My.bank.move or sell.tidy or ui.Holding() == (ui.holding or false) then return end
  ui.holding = ui.Holding() or nil
  Refresh()
end

handlers.BAG_UPDATE_DELAYED = function()
  SaveBags()
  My.ReadBank()
  My.bank.Changed()
  My.TrackSoon()
  if My.banking then return Refresh() end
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
  Print(("  /itemdex live %s - stay on watch for bargains while the Buy tab is open [on]"):format(settings.live and "on" or "off"))
  Print(("  /itemdex alarm %s - what rings when one comes in: horn, raid, level, loot, quest, murloc or off [horn] (the Alarm button; on its own it plays yours)"):format(
    settings.alarm))
  Print(("  /itemdex gear %s - tick weapons and armor to sell, like trade goods [off]"):format(settings.gear and "on" or "off"))
  Print(("  /itemdex sort %s - order the Sell list: ready (check marks first, then X's), waits (X's first), alone (what nobody else "
    .. "sells first), price or average (the highest first), sells (what sells fastest first), old (what you've had the longest first), "
    .. "level (the highest item level first), suffix (then by type), name or bag (as your bags hold them) [ready] (the Sort button, or a "
    .. "click on a column's name)"):format(settings.sort))
  Print("  /itemdex tidy - put what's ready to sell together in your bags, then the X's (the Tidy button)")
  Print("  /itemdex tidy suffix - sort your bags by suffix, then by type (the Tidy button, or the gold one in your backpack; works anywhere)")
  Print("  /itemdex donttouch - what Itemdex leaves alone: food, oils, reagents and what you put there (the Don't touch button; works anywhere)")
  Print("  /itemdex bank - what's in your bank, and what of it sells now (the Bank tab; works anywhere)")
  Print("  /itemdex auctions - what you have up, and whether somebody asks less for it (the Auctions tab; works anywhere)")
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
  elseif cmd == "live" then
    if value == "on" or value == "off" then
      settings.live = value == "on"
      buy.live.look, buy.live.endedAt = nil, nil
      buy.live.Begin(0)
      Print("On watch for bargains while the Buy tab is open: " .. value .. ".")
    else
      for _, text in ipairs(ui.LiveLines()) do Print(text) end
    end
  elseif cmd == "alarm" then
    local known = value == "off"
    for _, s in ipairs(buy.live.sounds) do known = known or s.key == value end
    if value == "on" then value, known = settings.alarm ~= "off" and settings.alarm or DEFAULTS.alarm, true end
    if known then ui.SetAlarm(value) else buy.live.Play() end
    local s = buy.live.Sound()
    Print(s and ("The alarm: %s. Others: /itemdex alarm horn, raid, level, loot, quest or murloc. /itemdex alarm off: no sound."):format(s.name)
      or "The alarm is off. /itemdex alarm on: it rings again.")
  elseif cmd == "sort" and SORTS[value] then
    ui.SortBy(value)
    Print("The Sell list " .. ({ bag = "follows your bags.", ready = "shows what's ready to post first.", waits = "shows the X's first.",
      alone = "shows what nobody else sells first.", price = "shows the highest price first.", average = "shows the highest average first.",
      sells = "shows what sells fastest first.", old = "shows what you've had the longest first.", level = "shows the highest item level first.", name = "goes from A to Z.",
      suffix = "goes by suffix, then by type." })[value])
  elseif cmd == "tidy" and value == "suffix" then
    My.SortBags()
  elseif cmd == "tidy" then
    My.Tidy()
  elseif cmd == "auctions" then
    if not frame:IsShown() then Toggle() end
    w.tabs.mine:GetScript("OnClick")()
  elseif cmd == "bank" then
    if not frame:IsShown() then Toggle() end
    w.tabs.bank:GetScript("OnClick")()
  elseif cmd == "donttouch" or cmd == "don'ttouch" or cmd == "leave" then
    if not frame:IsShown() then Toggle() end
    if ui.tab ~= "leave" then w.leave:GetScript("OnClick")() end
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
