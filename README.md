# Itemdex

An auction house browser and price tracker for **WoW: Forever**. It also works for retail and
Classic. It records hourly price history for every item listed, works out each item's regular
price, and flags listings that sit a set number of deviations below it (deals), or far above it
(spikes, good moments to sell). You get a local website with an in-game-style **Auction House**
browser, deal and spike lists, an itemdex with icons, and price charts. Text, CSV and HTML
reports are available too.

Standard-library Python 3.10+. Nothing to `pip install`.

## Where the prices come from

Blizzard's official Game Data API publishes every live auction about once an hour. WoW: Forever
has no realms. Auction houses belong to rulesets, and each ruleset has an Alliance, a Horde and
a Blackwater (neutral) house. Blizzard hasn't documented the Forever endpoints yet. Developers
mapped them in November 2026, and Itemdex uses them as follows:

| Data | Endpoint (namespace `dynamic-forever-us`) |
|---|---|
| Rulesets | `/data/wow/ruleset/index` |
| A ruleset's auction houses | `/data/wow/ruleset/{id}/auctions/` (the trailing slash is required) |
| A house's gear, recipes, pets... (stack size, bid, buyout) | `/data/wow/ruleset/{id}/auctions/{house}` |
| A house's commodities (mats, consumables; price per unit) | `/data/wow/ruleset/{id}/auctions/{house}/commodities` |
| Item names, levels, slots, vendor prices, icons | `/data/wow/item/{id}` and `/data/wow/media/item/{id}` in `static-forever-us`, falling back to Classic Era's `static-classic1x-us` |

Things to know about the Forever data (as of December 2026):
- **Every ruleset lists the same 15 houses** and returns the same data for each. The API doesn't
  say which house belongs to which ruleset, so Itemdex uses the community mapping below. If
  Blizzard changes it, set exact house ids in `WOW_HOUSES`.

  | Ruleset | Alliance | Horde | Blackwater |
  |---|---|---|---|
  | PvP | 110 | 113 | 116 |
  | Normal | 111 | 114 | 117 |
  | Hardcore | 112 | 115 | 118 |
  | RP | 119 | 120 | 121 |
  | RP-PvP | 123 | 124 | 125 |

- **Forever's own item data is incomplete.** About 40% of the Classic items on the AH 404 there,
  so Itemdex looks them up in the Classic Era item data instead. Brand-new Forever items aren't
  in either yet. They show as `Item #id` under *Not in item data yet* until Blizzard adds them.
- **Blackwater houses take a 15% cut**, faction houses 5%. Profit estimates use the right one.
- **Random suffixes are bonus IDs.** Gear like Abjurer's Cloak *of the Tiger* comes with bonus ID
  12727, and the API doesn't say what it's called. The names come from the game client's own
  tables, as published by [wago.tools](https://wago.tools) (ItemBonus type 5 → ItemNameDescription),
  kept in `itemdex/suffixes.json`. Each suffix is priced separately. If Blizzard adds suffixes,
  `python dex.py suffixes` rebuilds the file from the newest WoW: Forever client.

Why the API beats the other ideas: screen recording + AI parsing only sees what you scroll past
and misreads numbers. An addon can scan the AH, but it only writes data when you `/reload` or
log out, and only for your own faction's house.

## Setup (PowerShell)

1. **Get API keys.** Sign in at https://community.developer.battle.net/access/clients and click
   *Create Client*:
   - **Client Name:** anything without Blizzard's trademarks in it (no "WoW", "Warcraft",
     "Blizzard" or "Battle.net"), for example `Itemdex Price Tracker`. Names are unique across
     all developers, so add something if it's taken.
   - **Redirect URLs:** leave empty. They're only for apps where players log in with Battle.net.
   - **Service URL:** the site's address, if you'll [host it](#hosting-it-for-friends). Until it
     has one, tick *I do not have a service URL for this client*, and edit the client to add the
     address when the site goes live.
   - **Intended Use:** what it does and where it runs: a free, non-commercial price tracker, where
     it runs, what it reads, who can see it, and how long data is kept.

   Save, then copy the **Client ID** and **Client Secret**. Read [Blizzard API terms](#blizzard-api-terms)
   below before you start collecting.
2. **Open `.env`** (in this folder) and paste both values. `WOW_FLAVOR=forever` is already set.
   Set `WOW_RULESET` to the ruleset you play (`normal`, `pvp`, `rp`, `rp-pvp`, `hardcore`, or
   several separated by commas), and `WOW_REGION` (`us` or `eu`). Each ruleset has its own Alliance,
   Horde and Blackwater houses, so an auction posted on a PvP realm only shows up when `pvp` is
   tracked. Changing it later takes the old houses off the website at the next check; their price
   history stays until the 30-day limit removes it.
3. Check the keys work and see which houses will be tracked:
   ```powershell
   python dex.py check
   ```
4. Optional: list the rulesets and houses the API reports right now:
   ```powershell
   python dex.py houses
   ```
5. Load item names, levels and categories in bulk (a few hundred requests):
   ```powershell
   python dex.py items --all
   ```
6. Collect the first snapshot. Each run also fetches details and icons for newly seen items, for
   up to 2 minutes, deals first. `watch` keeps filling in the rest.
   ```powershell
   python dex.py collect
   ```
7. Open the site:
   ```powershell
   python dex.py serve --open
   ```
8. Leave a collector running so history builds up. It checks every 10 minutes, and a minute after
   Blizzard's next hourly snapshot is due, and ingests each new one:
   ```powershell
   python dex.py watch
   ```

To try the site with made-up prices before you have keys (real Classic items, three Normal
houses):

```powershell
python dex.py serve --demo --open
```

## The website

- **Auction House:** browse one house like the in-game browser. Every auction gets its own row:
  stack size on the icon, level, time left, and bid and buyout per unit, cheapest first within
  each item. Or switch to one row per item. Blizzard's data doesn't include sellers. Filters:
  - category tree laid out like WoW: Forever's own auction house (taken from the game's UI code):
    Weapons, Armor, Containers, Consumables, Trade Goods, Projectile, Recipes, Quest Items,
    Miscellaneous, in that order, with the game's names and its subcategory order (Weapons ›
    One-Handed Axes...). Quivers and ammo pouches are Containers, as in game. Armor goes one level
    deeper, by slot: Armor › Plate › Hands, Armor › Miscellaneous › Ring. Cloaks and shields are
    under Miscellaneous like in game, although Blizzard's item data calls cloaks cloth armor.
    Reagents and Keys, which the game has no category for, come last.
  - name or item ID, searched within the category you're in (*Exact match* for the full name)
  - rarity
  - required level range and item level range
  - buyout per unit range
  - equipment slot
  - **Deals only**: far below the regular price
  - **Below vendor price**: buy, then sell to a vendor for profit

  Columns sort on click, and you can share the filtered view by URL. Click an auction to open the
  item's price history. Prices show as gold, silver and copper coins, every coin down to copper as
  the in-game auction house does. In the one-row-per-item view, each item also shows its regular
  price with how much history it stands on ("8 d of data"), and its **sales**: units sold per day
  and their usual price over the last 7 days ([estimated](#estimated-sales)). Every price is a
  buyout: auctions you can only bid on are listed, but never move a price. Click a row to see
  every auction for that item: stack size, bid, buyout each, buyout total and time left.
- **Deals / Price spikes:** listings far below or above their regular price, across all tracked
  houses, with the same history and sales columns.
- **Itemdex:** search every known item.
- **Addon** (unlisted): pick deals for a shopping list, cap it to a budget, and download it for the
  [in-game addon](#in-game-addon). It isn't in the menu: open `/#/addon`.
- **Lab** (unlisted, `/#/lab`): our trading experiment.
  - **Playbook:** strategies an AI drew up from the live data.
  - **E1 Gap flips:** the playbook's first experiment, ready to run.
    - It finds commodities with a few cheap units under their wall: the price at which a fifth of
      all units are listed.
    - It buys at most at wall × 0.95 ÷ 1.12, and only when those units are under 15% of supply.
    - It posts 1c under the cheapest listing left, never above the wall.
    - Pick items and a budget, then download the plan as `Data.lua`: the addon's shopping list, with a
      post target for each item.
  - **Best & worst sellers:** for one house, or one of its categories, a chart of how many items
    sell how well (the share of their fairly priced auctions that sold over two weeks, of items with
    10 or more) or how much (units a day), and the 20 best and 20 worst as bars. Ranked by how sure
    the share is: 40 of 40 sold ranks over 10 of 10. The worst by amount are the listed items whose
    stock would take longest to clear (`GET /api/lab/sellers`). Below, every best seller by item,
    base item, random suffix or category, by units or gold a day, with its sold share and time to sell.
  - **Demand:** weapons and armor on one house as a heatmap: kinds of gear (cloth, leather, mail,
    plate, cloaks, rings, off-hands, one-hand, two-hand, ranged) by random suffix (only greens have
    one), then gear without a suffix by quality. Colored by sell chance (the share of fairly priced
    auctions bought over two weeks; 10 ended or more) or by units sold a day, with a readout per
    cell on hover or focus and a table view (`GET /api/lab/demand`).
  - **Timing:** when things sell, by hour of day, and whether the hour an auction is listed changes
    its odds.
  - **Price & speed:** the share of auctions that sold at each price level against the regular price,
    and how fast.
  - **Journal** and **Guide:** what we did and how to run an experiment.

  The documents are Markdown files in `itemdex/static/lab/`.
- **Item pages:** price chart (lowest and market price, regular-price band, flagged deals), the
  long-term average price, estimated sales, the cheapest listings, and deal history.
- **Check now:** the top bar shows how old the snapshot is and when Blizzard's next one is due
  ("snapshot 8m ago · next ~7:32 PM"). *Check now* asks Blizzard right away instead of waiting for
  the collector, and redraws the page if there's a newer snapshot; otherwise it says when the next
  is due. Blizzard publishes once an hour (on WoW: Forever, at the same minute every hour), so it
  can't fetch anything sooner than that. It asks at most once a minute, however many people click,
  and a page left open offers to show a new snapshot when the collector brings one in. The button
  only appears when the site collects (not in the demo).
- **Tooltips:** hover an item anywhere for its in-game tooltip: armor, stats, equip effects,
  requirements, sell price. A random suffix adds the stats it gives ("Random bonus: Agility,
  Strength"); its amounts depend on the item and aren't in Blizzard's data. Items whose details
  haven't been fetched yet show what's known: slot, item level and required level.

## Commands

| Command | What it does |
|---|---|
| `check` | Verifies the keys and shows which houses will be tracked |
| `houses` | Forever: lists rulesets and auction houses from the API |
| `realms [name]` | Retail/Classic: lists connected realms and their ids |
| `collect` | Fetches the latest snapshots once, fills in new items, prints top deals |
| `watch [--every 10]` | Repeats `collect` forever |
| `items [--all]` | Fills in item details and icons. `--all` loads **every item** via the search API |
| `deals` | Prints current deals. Options: `--sigma 3 --discount 25 --min-value 1g --search lotus --sort profit --source alliance` |
| `deals --spikes` | Items priced far *above* normal (sell signals) |
| `deals --html` | Also writes an HTML report with item icons (to `data/reports/`) |
| `deals --csv out.csv` / `--json` | Machine-readable output |
| `serve [--port 8787] [--open]` | Runs the website on http://localhost:8787 |
| `serve --collect` | Runs the website and the collector in one process, for hosting (see [Hosting it for friends](#hosting-it-for-friends)) |
| `suffixes` | WoW: Forever: refreshes the random suffix names and their stat shares (`itemdex/suffixes.json`) from the newest game client tables |
| `demo` | Rebuilds the demo database (`data/demo.db`) |

Add `--demo` to any command to point it at the demo database, or `--db path` for another file.

## In-game addon

The Itemdex addon (`itemdex/addon/Itemdex`) buys your shopping list and prices your bags at the
auction house. Blizzard only lets an addon buy or post as the direct result of a click or key
press, so it's one click per auction: it can't run on its own, and nothing should (that's
botting, against the game's terms and Blizzard's API terms).

Addons can't reach the internet. The website's **Addon** page makes a `Data.lua` file instead.
The page is unlisted: it's not in the menu, but anyone with the address (`/#/addon`) can open it,
and the download (`/downloads/Itemdex.zip`) isn't password-protected.
1. Download the addon there (`/downloads/Itemdex.zip`) and extract it into
   `World of Warcraft\_forever_\Interface\AddOns`, so you get `AddOns\Itemdex\Itemdex.toc` (not
   `Itemdex\Itemdex`). Restart the game. If the AddOns list says *Out of date*, tick *Load out of
   date AddOns*. `HOW-TO.txt` in the zip explains every button.
2. Pick the auction house and click **Download Data.lua for selling**: the prices the addon sells
   by, with no shopping list. To buy too, use the shopping list below it (see *Buying to resell*
   below): set your budget, free bag slots and auction length, pick a **basket** (or tick your own;
   nothing starts ticked), then **Download Data.lua with this list**. Hovering a column name explains it.
   Save the file in the Itemdex folder named exactly `Data.lua` (replacing the old one), and type
   `/reload` in game.
3. At the auction house the Itemdex window opens and searches by itself. Each purchase or post is
   one click; stackable goods take a second click to confirm the final price.

**Buying** (*Buy* tab): the line under the list says what the next click does, e.g. "Next: buy 3 x
Runecloth at 1g 18s each = 3g 54s". Click **Buy**, or **Skip** it. Gear is bought on that click.
For stackable goods the game first quotes the final price and the button turns into **Confirm
3g 54s**. The addon cancels the quote if it's over your max, more than 5% above what the scan
showed (the game's own rule), over the budget or over your gold. A purchase counts only when the
game confirms it.

**Selling** (*Sell* tab, where the window opens when nothing is left to buy): everything in your
bags that can be auctioned, priced item by item. Trade goods, consumables and anything in the sell
plan start ticked; gear doesn't, unless you type `/itemdex gear on`. Each stackable item is one
line, and all of it goes up in one post. Since 2.5 each line has a check mark (it posts) or an X
(held back; hovering says why) and three prices: **List today** (what it goes up at; grey on an X
line, the price if you post it anyway), **Lowest now** (the cheapest someone else asks) and
**Average** (`~` in front: similar gear's; a grey `?`: the rough guess below). **Post** posts the next ticked line, after checking it's
still the same item in your bags; **clicking a line**, ticked or not, makes it the next one.
After each post the button waits 2 seconds ("Wait 2 s"): the auction house turns posts down when
they come too fast. When it does anyway ("You're doing that too fast" in the error text or system
chat, or its *IsBusy* error), nothing was posted and the wait doubles, up to 30 seconds, for the
rest of the visit. It never posts by itself when the wait is over.
Auctions last 24 hours by default (2, 8 or 24). Hovering a line shows what it was compared with.
Ticked lines the rules hold back come up after the rest as **Post anyway**, priced 1 copper under
the cheapest other seller of the item, or at its average when nobody sells one; **Skip** keeps the
item (click a skipped line to bring it back). Gear with a random suffix that has no average and
nothing that adds exactly the same stats gets a **rough guess** instead (since 2.6.1, marked `?`):
150% of the average of gear with the same suffix stats, slot, type and quality asking for its
required level or up to 3 lower, at any item level. That gear adds the same stats or a point less,
so its average is a floor to ask above; the addon never posts by it on its own. With nothing to
price it by, it can only be skipped. The list is sorted once every price is in, check marks first, or by bag
(`/itemdex sort bag`, or the button under the list).

| On the auction house now | The addon |
|---|---|
| The file has a sell plan for it (an experiment's plan) | posts at the plan's price, or 1 copper under the cheapest when that's lower, never under the plan's floor |
| Nobody else lists this item | posts at 150% of average |
| Others list it at average or cheaper (up to 10% above average counts as average) | doesn't post |
| They're all more than 10% above average | posts 1 copper under the cheapest |
| Either way, a similar item is listed more than 10% above average but under that price | posts 1 copper under it instead (**Lowest now** shows it, marked `~`) |
| No average price yet | gear with a random suffix uses similar gear's average; anything else doesn't post |

Similar gear at average or cheaper doesn't hold an item back or pull its price down (since 2.5.1).

**Similar gear** adds exactly the same stats, and everyone who can wear the item can wear it: the
same suffix stats, the same item level, slot, armor or weapon type (cloth and leather never mix)
and quality, and a required level the same or up to 3 lower, never higher (since 2.6). "Same suffix
stats" is stricter than the same name. In the game's tables a suffix name comes in several sizes:
"of the Eagle" is six bonus IDs, each adding Intellect and Stamina at its own share of the item's
stat budget (44.44% to 66.66%), which the game scales by item level, quality and slot. So two items
add exactly the same stats only when their suffixes add the same stats at the same shares on the
same item level, whatever the item's own name: one an item level up can add a point more, and that
point can be the upgrade a buyer shops for. A higher required level is left out because not every
buyer who can wear the item can wear that one, and many only search for what they can wear.
The website groups them in `Data.lua` by item level and required level, with each one's average
and its two cheapest listings of different items (the addon skips one of its own item: its scan
sees those, fresh). The cheapest
counts as a competitor for 12 hours after the snapshot it came from, since gear auctions last at
most a day.

The **average price** is what the item usually sold for (the median sale) on that auction house over
the last 7 days, when at least 5 sold ([estimated](#estimated-sales)): what buyers pay counts for
more than what sellers ask. Otherwise it's the regular price, the median of its hourly market price (the average
of the cheapest 15% listed) over the last 14 days, or the long-term average when there's no regular
price yet. Each random suffix has its own. The addon never posts below what a vendor pays, or below
what it paid for the item in the last 30 days (both after the auction house's cut), and your own
auctions don't count as others.

Commands: `/itemdex` opens the window; `scan` searches again; `high 150`, `band 10`, `undercut 1`
and `duration 24` change the selling rules; `autoscan on|off`; `gear on|off` ticks weapons and
armor to sell; `sort ready|bag` orders the Sell list; `reset` forgets what you bought from the
current list; `help` lists them all, with the Sell tab's marks. The
game saves the addon's record of what you bought only on `/reload` or logout: the **Save** button
does a `/reload`.

`Data.lua` (version 2) also carries the house's `cut` and an optional sell plan, `targets`: per
item, the most to post at (`price`), optionally the least (`floor`) and a `note`. The site makes one
from the Lab's experiment plans, through `POST /api/addon/data` with
`targets: [{variant_id, price, floor, note}]` next to the shopping list's
`items: [{variant_id, max, units}]` (`units` at least 1). It also carries `similar`,
`{"class:subclass:INVTYPE_slot:quality:suffix": {required level: {n, avg, low, key, name}}}`, where
`suffix` is the lowest suffix bonus ID with those stats and shares; `same_stats`, the bonus IDs that
share a lower one's stats (`{13202 = 12691}`); and `listed`, when the snapshot behind `low` was
taken. Addons before 2.1 skip these; 2.1 grouped by suffix name, so it finds nothing in a newer file.

`Data.lua` holds Blizzard API data, so the addon refuses one older than 29 days. The prices are
for the auction house you picked on the website: use them at that house.

**Your bags** (`/#/bags`, unlisted, linked from the Addon page): since 2.4 the addon keeps each
character's bags in its saved file (`ItemdexSettings.bags["Name - Realm"] = {t, faction, items =
{{bag, slot, id, n, link, bound}}}`, the faction since 2.5), updated as the bags change and written
by the game on `/reload` or logout. The page reads that file
(`WTF\Account\<account>\SavedVariables\Itemdex.lua`) in the browser with a small Lua table reader,
keeps what it read in the browser's local storage until **Forget my bags**, and sends only item IDs
and the bonus IDs of their links to `POST /api/bags` (`{"items": [{"id", "bonus"}]}`), which answers
with each item's usual price, cheapest listing, units listed and sales per day on every house. The
page lists the items by bag on the character's own faction's house (Alliance and Horde are separate
markets that never trade, so the other faction's house isn't offered; with a 2.4 file, any house),
with their worth, how much more each would net at Blackwater after its 15% cut (an arbitrage
check), and what the addon's rules would do with them at their default numbers.

**Your auctions** (since 2.7), on the same page under the bags: the addon records each post in the
same file (`ItemdexSettings.auctions["Name - Realm"].list = {{t, id, link, name, qty, each, hours,
deposit, house, anyway}}`) and, when the mailbox shows the inbox (`MAIL_INBOX_UPDATE`), reads the
auction house's mail: a "seller" invoice from `GetInboxInvoiceInfo` ("Auction successful") gives
the sale price, the cut and the count (`sold`, `soldAt`, `got`), and the subjects "Auction expired:
%s" and "Auction canceled: %s" (the game's own strings) mark `expired` and `canceled`. A mail goes
to the earliest open auction of its item, one listed at exactly the sale's price first, or becomes
a line of its own (`outside`) for an auction posted some other way. Each mail counts once: it's
known by its kind, item, amount and count and the 5-minute window it expires in (identical ones by
their order), kept in `.mail` until it expires. The buyer's name is never kept, and lines older
than 30 days are dropped. The page sends those items' IDs with the bags' in the same `/api/bags`
call, for their usual price, and shows each auction's outcome, what came to you after the cut, and
totals: the share that sold of those that ended, the gold, and deposits lost.

### Buying to resell

The Addon page's shopping list is `buying.plan` (`GET /api/buy?source=&sell=&hours=&budget=&slots=&back=&gain=`,
budget in gold, slots in bag slots, 0 for no limit; `back` and `gain` are the cut-offs below). Each house is its own market: Alliance and
Horde buyers never meet, so a plan compares a house with itself. `sell` makes it an arbitrage:
buy on `source`, resell on Blackwater (or from Blackwater, on a faction's house), with the selling
house's price, sales, sell chance, cut and deposits; Alliance to Horde is refused. It looks at every
item listed under its resale price after the cut (the usual sale price over the week, the median, when at
least 5 sold, else a regular price backed by a market or by sales) and gives each a verdict:
- **doesn't sell:** a fairly priced listing (0.9–1.1× the regular price) of it is bought less than
  20% of the time. That's its own share of the fairly priced auctions that ended over two weeks,
  pulled toward its group's: gear with a random suffix (only greens have one) groups by suffix
  stats, slot, armor or weapon type and 10-level bracket; other gear, which is just the item, by
  slot, type, quality and bracket (blue leather chests at 40–49); anything else stands alone. The
  group is pulled toward the category, and the category toward the house.
- **unproven price:** gear with fewer than 5 sales in the week whose price can't be checked: fewer
  than 3 similar items (its group, as above) have a price. One "sale" at an asking price, or a
  cancel that looked like one, proves little. With 3 or more, its price is capped at 1.5× their
  median.
- **margin too thin:** the expected net per unit, resold after the cut if one of three listings
  sells, minus the deposits of the listings that don't, plus a vendor's price if none does, beats
  no listing by the first cut-off (30% unless you change it). That's what sets each lot's **max price**. The resale price is never above
  the cheapest listing left once the lot is bought (that one sells first: you'd post 1c under
  it), so buying part of a cheap pile and leaving the rest earns nothing. Past the ladder's 25
  stored price levels more may be listed, from the last level up. And a stackable good whose
  whole market of 3 or more auctions the lot would buy out resells at most at its dearest ask:
  buying a market to name its price is a reset, not this rule.
- **too small:** the lot's expected profit is under the second cut-off (25 silver unless you change it).
- **buy:** none of these. Units: what's listed at or under the max, no more than a quarter of a
  week's sales (one seller among many); gear one at a time.

Deposits use Classic's rates (`buying.DEPOSIT`: 5/20/60% of the vendor price for 2/8/24 hours,
75/150/300% at Blackwater); the addon shows the real deposit before each post. The lots that pass
come in buying order, by expected profit for their share of the budget plus their share of the
bag space, with `take`, the units of the lots that fit both in that order, whole lots only
(**Tick the best** ticks those). Each row says why its resale price is lower than usual, if it
is: `capped` is `"rival"` (the listing at `rival` sells first) or `"similar"`.

**The cut-offs** are the page's two filters: `back` (the least a unit must return, in %, 30 by
default) and `gain` (the least a lot must make, in silver, 25 by default). They're in `buying.py`
as `MIN_RETURN` and `MIN_GAIN`, chosen from the live Alliance list on 2026-12-19: lots returning
15% to 30% took about half its gold for under a quarter of its profit, and a 10% miss on the
resale price eats most of a 15% margin; lots making under 25s were 44% of the clicks for 15% of
the profit. `compare=1` adds `cutoffs`: for each pair of `buying.CUTOFFS` (15 to 100% back, 10s
to 1g a lot), what would pass and what would fit the budget and the bags. The page shows it as a
table under **What the cut-offs change**, and a click uses a pair.

**Baskets** are ready-made picks from that list, fitted to the budget and bag space (10g and 20
slots until you type yours): **Most profit** (the buying order above), **Surest sellers** (5+ sales
in the week, and 60% or more of its own fairly priced auctions sold, of 5 or more), **Fewest
clicks** (the biggest profit per lot) and **First try** (up to five of the surest for at most 1g,
to learn the addon). The page works them out in the browser from the same rows.

## How deals are found

For every snapshot and every item, the collector stores the **lowest price**, the **market
price** (average of the cheapest 15% of units listed), the median and the quantity. Prices are
per unit: commodities report a unit price, and item auctions are buyout ÷ stack size.

- **Regular price** = the median of the item's hourly market price over the last 14 days.
- **Proven**: a regular price only counts for deals and spikes when there's a market behind it,
  meaning three or more listings at a time (the median over those 14 days), or sales this week
  that averaged at least 75% of it. Otherwise it may be one seller's asking price that nobody
  pays: a 6g 87s listing that sat unsold all day would make every 1s listing look like a
  −130σ deal. Those items show "unproven".
- **Spread** = how much that item's price normally moves: the larger of 1.4826 × the median
  absolute deviation of ln(price) and the interquartile range ÷ 1.349, with a 5% floor. A log
  scale treats a 10g → 12g move the same as 100g → 120g. Both measures ignore one-off troll
  listings; the quartiles also catch a price that swings between two levels, which the median
  deviation reads as zero once more than half the hours sat at one of them.
- **Deviation (σ)** = (ln(lowest price) − ln(regular price)) ÷ spread.
- A **deal** is a listing at least **3σ** *and* **25%** below a proven regular price, on an item
  normally worth at least **1g**.
- A **gap** deal is for items too new to have a regular price (that takes 12 hourly snapshots):
  the cheapest listing is at least **50%** below where the rest of the current listings sit. New
  installs and newly listed items get results from the very first snapshot. When most units are
  listed at the cheapest price, that price is the market and there's no gap: 67,000 arrows at 1c
  and one stack at 28g isn't a 99.99% deal.
- **Spikes** are the mirror image: lowest price ≥ 3σ and 25% *above* a proven regular price.
- **Est. profit** = (resale price − AH cut − deal price) for the cheapest units under the deal
  cutoff, but no more of them than sold over the last week: units nobody buys aren't profit, and
  an item not seen selling earns nothing. The resale price is the usual (median) sale price when at least
  5 sold over the last 7 days; with fewer sales, the regular price or what they sold for,
  whichever is lower; with none, the regular price. The addon's shopping list stops at the same
  number of units.
- **Long-term average** (item pages only; deals don't use it) = an average of each day's median
  market price since tracking began, in which recent days count more: a day counts half as much
  after 60 days (`DEX_LONGTERM_HALF_LIFE_DAYS`). It averages ln(price), so a few days of silly
  listings can't drag it far. It's the camelcamelcamel-style "average price", kept as one number
  per item and house (see [Blizzard API terms](#blizzard-api-terms)).

All thresholds can be changed per query (CLI flags, or the website's filters), and the defaults
can be set in `.env`. Items with different bonus IDs (random enchants, sockets) are priced
separately.

### Estimated sales

Blizzard's API lists what's for sale, never what sold. Itemdex compares each snapshot with the
one before: an auction that's gone, or a commodity listing holding fewer units, counts as bought
at its price. Two things look the same and are left out:

- **Expired:** Blizzard gives time left only in bands (under 30 minutes, 30 minutes to 2 hours,
  2 to 12 hours, over 12 hours). An auction whose band starts below the time between the
  snapshots may just have run out. With hourly snapshots that's anything under 2 hours left,
  which is where every unsold auction is last seen, so auctions bought in their last 2 hours
  aren't counted either.
- **Cancelled:** buyers take the cheapest first, so an auction that went while a cheaper one of
  the same item stayed was cancelled, not bought. And gear (anything that doesn't stack) that went
  while priced at least 3 spreads *and* 1.5× over its regular price was most likely cancelled
  too, often a mistyped price taken down to list again: it counts as ended, not sold. Cheap gear
  that goes counts as sold, unless a cheaper identical one stayed. Commodities skip the price
  test: their cheapest listing going at a new, higher price is how a reset sells.

From those come **sold per day** (units sold over the last 7 days ÷ the time actually watched: each
snapshot records the hour its sales were estimated over, so a collector that was down, or the time
before sales tracking began, doesn't drag it down) and the **usual sale price**: the median, what
the middle unit sold for (each hour keeps its own median, in `sales.price`). It was the average
until 2026-12-19, when the buying rule turned up a dagger that sells for 5 to 11 silver with an
average sale of 6 gold: one 30g listing had disappeared before the dagger had a regular price to
call it cancelled by, and counted as a sale. Among items with 5 or more sales, the average was over
twice the regular price for 0.4% of gear and 1.6% of goods, and a buy list looks for exactly those.
They're estimates: a cancel at the bottom of the list still counts as a sale, and an
auction listed and bought between two snapshots is never seen. Snapshots more than 2 days apart
are skipped. Sales need two snapshots an hour or more apart, so a fresh install shows "–" for its
first hour.

**Buy-outs aren't demand.** When a buyer takes over half of what's listed (20 units or more) in an
hour and the cheapest price at least doubles, that's someone resetting the market. Those sales are
stored but left out of sold per day and the usual sale price. A fast market that sells most of its
stock at a steady price keeps them.

**How auctions end.** Each auction's first-seen snapshot is kept, so when it ends the site knows how
long it was up, and how many units have been bought from it (`auctions.bought`: stacks often go a
few at a time). Every ended auction is added to two tables, `outcomes` and `listing_hours`:
- how much of it was bought: the share of its units, so a stack of 20 that sold 15 and ran out
  counts 0.75, gear 1 or 0. (Until 2026-12-20 only a stack bought whole counted, and Thistle Tea
  showed 5% of its auctions sold while 5,600 sold a day: some consumables and ammo look slow until
  those days age out of the 14);
- its price against the item's regular price, in levels from under 0.8× to 2× and over;
- the hours it took, if bought;
- per item and day in `outcomes`, and per category, day and the UTC hour it was listed in
  `listing_hours`.

The Lab's sold share, time to sell, timing and price & speed come from these. They're kept 14 days,
and auctions that were already up when tracking began don't count toward time to sell.

## Storage

One SQLite file: `data/itemdex.db`. It keeps hourly stats for 21 days, then one row per day, and
deletes everything before it is 30 days old (see below), so price charts go back about a month.
Beyond that there is only the long-term average: one number per item and house. It also keeps every auction of the latest snapshot per house, which the Auction House page
browses and the next snapshot is compared with to estimate sales. Estimated sales are kept per
item, house and snapshot, and deleted at 29 days like the rest; auction outcomes are totals per item,
price level and day, kept 14 days. Tracking one ruleset's three houses is 6 requests an hour. Developers report the busiest
houses at roughly 9 MB of JSON each, so expect a few tens of MB per hourly snapshot.

## Blizzard API terms

Using the API means agreeing to the Blizzard Developer API Terms of Use, shown when you create a
client. The section numbers below refer to them.

What Itemdex does for you:

| Term | How Itemdex handles it |
|---|---|
| 2(r) Keep API data no longer than 30 days | Deletes price history, estimated sales, the deal log and listings at 29 days. Re-fetches item and pet details (tooltips included) after 25 days and clears any it couldn't. Recalculates long-term averages daily and deletes any not recalculated for 29 days. Runs after every collect, before `deals`, and hourly while the site is running. |
| 2(o) Post a privacy policy | The site has one at `/privacy`, linked in the footer. |
| 2(m) Name Blizzard as the source, don't imply endorsement, no Blizzard trademarks in your app's name | The website and HTML reports carry a source and not-affiliated note. The app is called Itemdex. |
| 2(q) At most 36,000 requests an hour | The client caps itself at 34,000 an hour and 50 a second. Normal use is a few dozen an hour, plus lookups for newly listed items and their tooltips (at most 2 minutes' worth of each per hour). *Check now* adds at most 3 a minute (one per house). |
| 2(l) Keep your API key confidential | Keys live only in `.env`, which `.gitignore` keeps out of git. |

What's on you:

- **Keep the Client Secret to yourself.** Don't paste it in chats, screenshots, commits or forum
  posts. If it leaks, reset it on the developer site and tell Blizzard (2l).
- **Keep it free.** No charging, paid features, donation walls or video ads (2b). No selling or
  licensing the data, and no marketing with it (2h, 2i).
- **Keep exports to yourself.** Files from `deals --html/--csv/--json` hold Blizzard data:
  don't post them publicly (2e), and delete them within 30 days (2r).
- **Keep it read-only.** Itemdex shows prices, and you buy by hand in the game. Anything that acts
  in the game client for you breaks 2(d), and the game's own terms.
- **If you put it online for other people,** see [Hosting it for friends](#hosting-it-for-friends).

**The long-term average is a judgment call.** The terms count aggregate and derived data as Data
(2h), and Blizzard hasn't said whether an average carried forward from older days counts as
keeping old data. Itemdex keeps it as small as it can be: one number per item and house, no dated
prices, no listings, nothing about players, recalculated every day the item is listed and deleted
once it hasn't been for 29 days. If Blizzard says no, set `DEX_LONGTERM_HALF_LIFE_DAYS=0`; the
next run deletes them all.

The demo database is exempt from the 30-day cleanup: its prices are made up and its item details
come from Wowhead, not the API.

## Hosting it for friends

The terms allow it: you may pass the data on to players for their personal use through an app you
registered, and websites count as apps (section 2). Before it goes live:

- **Name and address:** no Blizzard trademarks in the site's name or URL (2m), so no "wow",
  "warcraft", "blizzard" or "battle.net" in the domain.
- **Update the client** on the developer site: put the site's address in *Service URL* and make
  *Intended Use* describe the public site (2a).
- **Privacy page:** `/privacy` is already there. If your host keeps logs or you want a contact
  line, add it to `itemdex/static/privacy.html`.
- **Keep it free:** no ads, donation prompts or paid features (2b, 2h).
- **Keep the secret on the server:** in Railway's variables, or in `.env` on your own server,
  readable only by you. Visitors' browsers never see it.

Visitors don't call Blizzard's API: the site reads the database, so more visitors don't mean more
API requests. The one exception is *Check now*, which asks the server to check for a new snapshot
at once: one request per house, at most once a minute however many people click, and nothing is
downloaded when nothing changed. The site sets no cookies and keeps no record of visits.

`python dex.py serve --collect` runs the collector and the website in one process, sharing one
database file. That's how a host runs it.

### On Railway

Railway builds the included `Dockerfile`, which runs `serve --collect`. Use the Hobby plan ($5 a
month, which covers what Itemdex uses); the 30-day trial is enough to try it. The Free plan's
0.5 GB volume is too small for a month of history, and it puts idle services to sleep, which
would pause the collector.

1. **Deploy the code**, one of two ways:
   - **From GitHub**, and Railway redeploys on every push: put this folder in a GitHub
     repository (`.gitignore` keeps `.env` and `data/` out of it). In Railway, create a new
     project with *Deploy from GitHub repo* and pick the repository.
   - **From your PC** with the Railway CLI. It needs Node.js (or use `scoop install railway`):
     ```powershell
     npm i -g @railway/cli
     ```
     Sign in, which opens your browser:
     ```powershell
     railway login
     ```
     Then, in the itemdex folder, deploy it and choose to create a new project when asked.
     `.railwayignore` keeps `.env` and `data/` on your PC:
     ```powershell
     railway up
     ```

   The first deploy has no keys yet, and that's expected: the site starts empty, and the logs say
   the collector is waiting for them.
2. **Add a volume.** In the Railway dashboard, open the project, right-click the canvas (or press
   Ctrl+K) and create a volume. Attach it to the itemdex service with the mount path `/data`.
   Itemdex finds it by itself. Do this before step 3, or the first snapshots land outside it.
3. **Add your settings** in the service's **Variables** tab: `BLIZZARD_CLIENT_ID`,
   `BLIZZARD_CLIENT_SECRET`, `WOW_REGION` and `WOW_RULESET`, with the same values as in `.env`.
   Typing the secret into the dashboard keeps it out of your shell history. Railway redeploys
   with them, and the collector starts.
4. **Give it an address.** In the service's settings, under Networking, click *Generate Domain*.
   To choose the name, rename it with the CLI, putting the address Railway generated first:
   ```powershell
   railway domain update itemdex-production-1234.up.railway.app --domain my-price-tracker
   ```
   Keep "wow", "warcraft" and "blizzard" out of the name (2m).
5. Put the `https://` address in your Battle.net client's **Service URL**.
6. Check on it in the service's deploy logs (or with `railway logs`). Lines starting with
   `collector:` show each round, and the fields Blizzard's auction data has, the first time and
   whenever they change (also at `/api/status`, under `auction_fields`). Blizzard dropped seller
   names from this data in 2019; a field that looks like player data gets a warning line.

To ship changes later, push them to GitHub, or run `railway up` again in the itemdex folder. A
service with a volume is down for a few seconds during each deploy.

### On your own server

Run `python dex.py serve --collect` on a machine that stays on: a small VPS, or your PC. Leave it
on 127.0.0.1 and put an HTTPS reverse proxy in front of it, because Python's built-in web server
isn't meant to face the internet on its own. With [Caddy](https://caddyserver.com) the whole
config is:

```
itemdex.example.com {
    reverse_proxy 127.0.0.1:8787
}
```

From a PC at home, a tunnel such as Cloudflare Tunnel does the same job without opening ports.

## Limits and caveats

- **Snapshots are hourly**, so a cheap listing may be gone by the time you log in. An auction you
  just posted shows up with Blizzard's next snapshot, not before: *Check now* can't fetch one
  Blizzard hasn't published.
- **Sales are estimates.** Blizzard's data doesn't say what sold; see
  [Estimated sales](#estimated-sales) for how they're inferred and where that goes wrong.
- If an endpoint answers differently from what's expected, `collect` reports it per house and
  keeps going. `tests/test_api_mock.py` runs the full collector against a local fake of Blizzard's
  API that reproduces the quirks developers report.
- The Forever endpoints are undocumented and have already changed once (the trailing slash).
- Retail and Classic flavors still work: set `WOW_FLAVOR` and `WOW_REALMS`.

## Tests

```powershell
python -m unittest discover -s tests
```

## Layout

```
dex.py               launcher (python dex.py <command>)
itemdex/forever.py   WoW: Forever rulesets and auction houses
itemdex/api.py       Battle.net client: OAuth, rate limiting, retries, If-Modified-Since
itemdex/collect.py   fetch snapshots, group auctions into variants, store stats and auctions;
                     when the next snapshot is due; the site's Check now
itemdex/stats.py     price math: market price, robust baseline, deviations
itemdex/categories.py the in-game auction house's categories: order, names, what goes where
itemdex/analyze.py   regular prices, deal/spike queries, daily rollups
itemdex/sales.py     estimated sales: what changed between two snapshots, and how auctions ended
itemdex/lab.py       the Lab's market statistics: best sellers, hours, sell-through by price
itemdex/buying.py    buying to resell: sell chance (pooled with similar gear), fees, the margin,
                     the buying order; the Demand heatmap's numbers
itemdex/static/lab/  the Lab's documents: playbook, journal, guide (Markdown)
itemdex/retention.py the 30-day limit from Blizzard's API terms
itemdex/longterm.py  long-term average price: one number per item and house, recalculated daily
itemdex/suffixes.py  random suffix names for WoW: Forever bonus IDs (suffixes.json)
itemdex/addon.py     the in-game addon's Data.lua (prices, shopping list, sell plan) and its zip download
itemdex/addon/Itemdex/ the in-game addon (Lua): buying and selling at the auction house
itemdex/items.py     itemdex: item details, icons, tooltips, namespace fallback, full-game crawl
itemdex/web.py       local web server + JSON API (auction house browser, deals, history)
itemdex/static/      the website (plain HTML/CSS/JS, SVG charts)
itemdex/demo.py      demo data generator (demo_items.json: Classic item data for the demo)
Dockerfile           one container running `serve --collect` (what Railway builds)
.railwayignore       keeps .env and data/ out of `railway up` uploads
```
