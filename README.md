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

Every page is in the nav bar, in groups: looking things up, what sells, the game, and the Lab. (On a phone
the bar is behind the *Menu* button.) Pages with an auction house to pick open on the one you picked last
in that browser. Every chart starts with its answer in a sentence and has its numbers as a table under
it; the fine print is folded away (*Finer filters*, *How do we find deals?*). The site says **usual price**
for what the code and this file call the regular price.

- **Home:** what the site can do for you, as questions, each with a taste of the answer (today's best
  deals, what sells the most, how often auctions sell by price), and the words the site uses.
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
  - **Under vendor price**: buy, then sell to a vendor for profit

  Columns sort on click, and you can share the filtered view by URL. Click an auction to open the
  item's price history. Prices show as gold, silver and copper coins, every coin down to copper as
  the in-game auction house does. In the one-row-per-item view, each item also shows its regular
  price with how much history it stands on ("from 8 days of prices"), and its **sales**: units sold per day
  and their usual price over the last 7 days ([estimated](#estimated-sales)). Every price is a
  buyout: auctions you can only bid on are listed, but never move a price. Click a row to see
  every auction for that item: stack size, bid, buyout each, buyout total and time left.
- **Deals / Price spikes:** listings far below or above their regular price, on your house or across all tracked
  houses, with the same history and sales columns. Each deal has a tick for each of
  [three ways](#how-deals-are-found) that says it's cheap (its usual price, the same suffix a level down and a level
  up, the others for sale). The more ticks, the surer: those come first.
- **Best sellers:** what sells on one house, estimated over the last week, in six views, each a chart of
  bars (25 of up to 100; hover one for its numbers):
  - **Most gold** and **Most sold:** single items by gold or units a day, of everything or one category.
  - **Greens by suffix:** gear with a random suffix (nearly always greens). A *Gypsy Tunic of the Eagle*
    and one *of the Bear* are two items to the other views, so none of them comes near the top, though
    together they sell for more than any single item. Here every suffix is a bar, with the stats it adds, by
    gold a day, units a day, price each or how often it sells, for all gear or one kind (cloth, leather,
    one-hand weapons...). A click on a suffix lists the items that carry it best. Folded under them, a map of
    every suffix on every kind of gear (`GET /api/lab/demand`).
  - **By category:** which categories bring in the gold. A click opens a category's own best sellers.
  - **Surest to sell** and **Hardly ever sells:** of an item's auctions at a normal price (within 10% of the
    usual one) over two weeks, how many sold, for items with 10 or more. Ranked by what the record makes
    likely: 40 sold of 40 says at least 96%, 10 of 10 at least 86% (`GET /api/lab/sellers`).

  All but the last two are `GET /api/lab/top` (`group`, `by`, `class`, `kind`, `suffix`).
- **When to sell:** when people buy, by hour of day in your time, and whether it matters when you post
  (`GET /api/lab/hours`). The odds count what ended on whole days only: what sells ends sooner than what
  doesn't, so counted up to now, the hours before you look always seem the best ones to list in. It also
  says whether prices change over the day, by category: consumables do, by about 10%.
- **How to price:** the share of auctions that sell at each price against the usual one
  (`GET /api/lab/sellthrough`).
- **All items:** search every known item.
- **Addon:** [Itemdex Sync](#itemdex-sync), the program that keeps the [in-game addon](#in-game-addon) up
  to date, and the shopping list: deals worth buying, capped to a budget, for the addon to buy.
- **Your bags:** what you're worth over time, what's in your bags, priced, and how fast each thing sells; see
  [In-game addon](#in-game-addon).
- **Your auctions:** what you have up for sale and whether somebody undercut you, by the newest hourly prices, and what
  became of the rest; see [Your auctions](#your-auctions).
- **Getting rich:** what each player who joined in is worth, and how fast that grows; see
  [Who's getting rich](#whos-getting-rich).
- **Lab:** our trading experiment.
  - **Playbook:** strategies an AI drew up from the live data.
  - **Gap flips:** the playbook's first experiment (E1), ready to run.
    - It finds commodities with a few cheap units under their wall: the price at which a fifth of
      all units are listed.
    - It buys at most at wall × 0.95 ÷ 1.12, and only when those units are under 15% of supply.
    - It posts 1c under the cheapest listing left, never above the wall.
    - Pick items and a budget, then download the plan as `Data.lua`: the addon's shopping list, with a
      post target for each item.
  - **Corner:** the playbook's E6, the player's idea: buy every cheap green of one suffix, then put them all up for double.
    Whether it's on, how your corners went, and which suffixes look best right now; see
    [Cornering a suffix](#cornering-a-suffix).
  - **Journal** and **Guide:** what we did and how to run an experiment.

  The documents are Markdown files in `itemdex/static/lab/`.
- **Item pages:** price chart (lowest and market price, regular-price band, flagged deals), the
  long-term average price, estimated sales, the cheapest listings, and deal history. *Is it cheap?* sets the cheapest
  one beside its usual price, the same suffix a level down and a level up, and the others for sale, as bars.
- **Check now:** the top bar shows how old the snapshot is and when Blizzard's next one is due
  ("Prices from 6:32 PM · next ~7:32 PM"). *Check now* asks Blizzard right away instead of waiting for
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
| `deals` | Prints current deals. Options: `--sigma 3 --discount 25 --min-value 1g --search lotus --sort sure --agree 2 --source alliance` |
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
botting, against the game's terms and Blizzard's API terms). One click can't buy a whole list or
post a whole bag either; what the addon does is line them up, so each click, or each press of a
key bound to it (`Bindings.xml`: *Options, Keybindings, AddOns, Itemdex*), does the next one.

**Since 3.0 one button runs the whole routine** (the playbook's *daily routine: fast money* has the
reasons and numbers). It lists what's ticked at a price that sells, then buys down the automatic list
with all your gold but a reserve (`/itemdex keep 3`), until there are enough things to sell
(`/itemdex limit 40`: your auctions, as the auction house counts them, ticked lines in your bags, and
what's in your mailbox). When one side has nothing left it goes on to the other by itself, and the
button rests 1.5 seconds first, so a quick press can't do what you haven't read. A tab you click stays
until your next press. A stack takes one press as well: only *starting* its purchase needs a click in
this client (`StartCommoditiesPurchase` is marked `HasRestrictions` in Blizzard's API docs,
`ConfirmCommoditiesPurchase` isn't), so the addon confirms when the final price is no more than the
button said, and asks for a press of its own when it's more. Should the game block that step after all, the
addon notices (`ADDON_ACTION_BLOCKED`) and asks for the second press from then on. It also keeps what you're
worth over time: see [What you're worth](#what-youre-worth).

Since 2.9 the window can be dragged bigger (more lines a page; the mouse wheel turns them), the Sell
tab has a box that ticks every line and a button per bag to show and post one bag only (a stack at a
time, so what goes up is that bag's), and the Buy tab picks which list to buy from when the file
carries several (Itemdex Sync's).

Addons can't reach the internet. The website makes a `Data.lua` file with its prices and your shopping
list instead, and the game reads it on `/reload`.

### Itemdex Sync

Itemdex Sync (`itemdex/sync`, version 1.4, for Windows 10 and 11) does the file work, so nothing needs
downloading, unzipping or uploading by hand. It's a PowerShell script with a window drawn like one of the
game's (WPF: a quest card that says what to do now, a check for everything that's in place, a bar to the next
prices, what you're worth, and a tooltip on every part) and an icon by the clock, with nothing to install: the Addon page
has it (`/downloads/ItemdexSync.zip`, with the site's address in `site.txt`), `Itemdex Sync.cmd` starts it, and
`README.txt` in it is its manual.

- **Every hour**, once the site has Blizzard's next snapshot (it asks `GET /api/addon/info`, every minute
  from when one is due), it puts a new `Data.lua` in `_forever_\Interface\AddOns\Itemdex`: that
  snapshot's prices, and the automatic list (`GET /api/addon/sync?v=2&source=&basket=auto`; without
  `basket`, prices only). Its window has nothing to choose; on the Addon page (*In the game, every hour*) a
  ready-made basket can take the automatic list's place (`basket=best`..., with `&budget=&slots=&back=&gain=`), or
  your own list, with fresh prices around it (`POST /api/addon/data` with its `list` id, and `baskets` for the
  rest). The automatic list and your own always go in the file (`baskets`, with `pick` the one picked), and the
  ready-made ones too once you pick one, so the game can switch between them. Version 1.0, left as it came, gets
  the automatic list as well. Files are replaced whole or not at all.
- **It keeps the addon up to date,** from `/downloads/Itemdex.zip`, **and since 1.2 itself,** from
  `/downloads/ItemdexSync.zip`, when `GET /api/addon/info` names a newer version (`sync`). That's the only download it
  ever runs, so it's careful: only its own three files, only over https (or from this PC, for testing), only when the
  script has no mistakes and is the version the site named, and only once the new one has built its window on that
  PC without showing it (`-Check`). Then it replaces its files and starts the new one, which waits for the old one to
  stop (`-Next`). *Keep itself up to date*, under Options, turns it off. Started while an older version runs, it takes that
  one's place, so an update by hand is one double-click, too.
- **In game** the Itemdex window says *newer ones are in* once the next snapshot's file should be there,
  and its **Save** button becomes **Refresh** (addon 2.8): a `/reload`, which loads the file and makes the
  game save the addon's own. Games read addon files only then, so this click can't be automated, and
  nothing here touches the running game.
- **Hourly lists** (`Data.lua` says `sync`, `daily`, `basket` and `due`) keep a budget a day, by your
  clock, whatever the number of files, and what was bought from a snapshot counts however often it's
  fetched. Each entry says the most worth `hold`ing at once (a quarter of a week's sales; one of a piece
  of gear): the addon doesn't buy more while what it bought in the last 14 days is unsold. Your own list
  has an id (`list`), so what was bought from it counts until you send another. For the Buy tab's tooltip an entry also
  says what the lot should make (`gain`) and what one should sell for (`sells`), and since 3.3 what it's cheap against:
  its usual price (`usual`), and for a green `near = {level, price, level, price}`, the same suffix a level down and a level up.
- **Your browser** can reach it, on that PC only, at `http://127.0.0.1:47815`: `GET /status`,
  `GET /saved` (the addon's saved file, for Your bags), `POST /settings`, `POST /list`, `POST /refresh` and, since 1.3,
  `POST /journey` (`{"on": true, "name"}` or `{"on": false}`: join or leave [Who's getting rich](#whos-getting-rich)), and since 1.4
  `POST /corner` (`{"on": true}` or `false`: [cornering a suffix](#cornering-a-suffix)). It answers only pages of the site in `site.txt` (by their `Origin`, and the `Host`
  must be this PC). The pages ask only after you click **Connect**, since browsers ask you whether a
  website may reach apps on your device (Chrome's *Local Network Access*), and from then on by themselves.
- It finds the game by the running process, the registry, Battle.net's records and the usual folders, or
  you pick it; your auction house by your characters' faction (before the game has saved them, its window asks: Alliance
  or Horde). It knows whether the game has loaded the newest prices: the game saves the addon's file on the `/reload`
  that loads them. Your choices are kept in `%APPDATA%\Itemdex Sync\settings.json`. For testing: `-Once` does one round
  without a window, and `-Site`, `-Game`, `-SettingsFile` and `-Port` point it elsewhere.

- **It sends one thing, and only if you join in:** your journey, since 1.3. See [Who's getting rich](#whos-getting-rich).

### By hand

1. Download the addon from the Addon page (`/downloads/Itemdex.zip`) and extract it into
   `World of Warcraft\_forever_\Interface\AddOns`, so you get `AddOns\Itemdex\Itemdex.toc` (not
   `Itemdex\Itemdex`). Restart the game. If the AddOns list says *Out of date*, tick *Load out of
   date AddOns*. `HOW-TO.txt` in the zip explains every button.
2. Pick the auction house and click **Download Data.lua for selling** (under *Rather do it by hand*): the
   prices the addon sells by, with no shopping list. To buy too, use the page's shopping list (see
   *Buying to resell* below): set your budget, free bag slots and auction length, pick a **basket** (or tick your own;
   nothing starts ticked), then **Download Data.lua with this list**. Hovering a column name explains it.
   Save the file in the Itemdex folder named exactly `Data.lua` (replacing the old one), and type
   `/reload` in game.
3. At the auction house the Itemdex window opens and searches by itself. Each purchase or post is
   one click; stackable goods take a second one only when the final price is higher than the button said.

### At the auction house

**Buying** (*Buy* tab): since 3.5 every line has a **Buy** button of its own (`buy.Now`), and says what it costs, what it
should sell for and what that leaves. The big button buys the lit line, and the line under the list says what its next click
does, e.g. "Next: buy 3 x Runecloth at 1g 18s each = 3g 54s". A click on a line lights it (`buy.Clicked`), and the light goes on
down from there; one that's still to be looked up goes first then; one you skipped comes back. A double-click looks for the thing in
the auction house's own window (`ui.LookFor`: its search box and its search, as if you typed the name). A line's button works past
the limit of things to sell, too: that limit is for the big one. **Skip** leaves a line out. For stackable goods the game
first quotes the final price: at what the button said or less it's bought, above it the button turns
into **Confirm 3g 60s**. The addon cancels the quote if it's over your max, more than 5% above what
the scan showed (the game's own rule), over a budget or over the gold you can spend. A purchase counts
only when the game confirms it. The automatic list (`buying.quick`, `GET /api/quick`) goes by expected
profit ÷ (its share of your gold + its share of the room left under your limit), worked out in the game.

**What it remembers** (3.5): every search's answer, by auction house key (`search.Remember`, `search.Recall`), until you
`/reload`, and for an hour at most. So coming back from the mailbox costs no searches, and what you bought has its price at once,
from the search that found it. Up to ten minutes old it's used as it is; older, it shows at once and is checked again quietly
(`search.Ahead`): first the line under your mouse and what's next, then, one every three seconds, what waits with an X and the rest
of the list, never while you press buttons or search for something yourself. An auction is bought only when it was seen this visit, and
nothing is posted at a price over ten minutes old. **Scan** looks everything up anew. Searches step aside when your mouse gets to a
button that sells or buys (`My.PressDue`), as the auction house takes one request at a time.

**The live search** (since 3.9, `buy.live`; experiment E7 of the playbook): the automatic list is as old as the last snapshot, and 5 in 6 of
what's cheap are gone within five minutes. So on the Buy tab, once the list is looked up, the addon goes through all weapons and armor itself:
`SendBrowseQuery` without a name, by class and required level, the cheapest first, and `RequestMoreBrowseResults` for the next page. What
each thing is worth comes in `Data.lua` (`buying.live`, written by `addon.py`): `live = {back, gain, tries, parts, items}`, with
`items[item ID][suffix's bonus ID, or 0] = {what it brings back after all fees, usual price, sell chance, the least the next one may cost}`
for every weapon and armor with a price to trust, up or sold out, and `parts`, the levels to go through, the most to gain first, each with the
most any of its things is worth. A line of results at or under what the thing is worth gets a look at its auctions (`live.Look`), and from the
cheapest and the next one up the addon works out what buying it leaves (`live.Worth`): that's `buying.quick`'s rule, held against it line by
line in the tests. Finds stand on the list as *found live* until they're gone, for an hour at most. A round is over after 120 pages or 200
closer looks, and the next one goes on from there. It steps aside for every click and for the player's own search (3 minutes), it needs
prices under 48 hours old, and it only searches: a buy stays one click.

**The watch and its alarm** (since 4.0, the same `buy.live`): after the first look the rounds go on, two seconds apart, for as long as the
Buy tab is open. What comes in (`live.New`) goes on top of the list, is what the big button buys next, and sounds the alarm: one of the
game's own sounds (`live.sounds`, picked with the Alarm button or `/itemdex alarm`), up to three times, four seconds apart, until the player
goes for a button (`live.Call`). It rings for what leaves 25 silver with nothing to sell, up to 2 gold at the limit (`live.Least`), once
for each auction. What was on the list and isn't among a round's results any more gets one closer look, and goes (`live.Missing`). What's on
the list but no weapon or armor gets a look every three minutes, in turns with what waits with an X. Searches are counted (`search.Count`):
60 a minute at most on watch, 80 in the first look, against the 100 that the game is said to allow, and answers that take over 2.5
seconds slow it down until they're quick again (`live.Pace`). While it watches, the game's *Sound in Background* is on, and set back
after (`live.Listen`). `/itemdex live` says how it's going, `/itemdex live off` ends it. Each first look and each watch leaves a note in
`ItemdexSettings.looks` (the last 200): rounds, pages, finds, how often it rang, how many of those were bought or went first, and how fast
the auction house answered. What came from it has `live` in the `log` and in the auctions, and `rung` in the `log` when it rang.

**Every price at once** (since 3.6, `sell.Look`): when the auction house opens, one question asks for the cheapest of up to 50 things
in your bags (`C_AuctionHouse.SearchForItemKeys`, the way the game looks up your favorites; more than 100 at a time gets you
disconnected), where a search for each took a minute in which nothing could be posted. What isn't in the answer nobody sells. The answer
counts only when it's whole, has nothing in it that wasn't asked for, and has a common trade good in it that always sells
(`search.Common`); when it fails twice, the visit goes on with single searches. And it has to prove itself: until a few looks one by one
said the same (`search.Sure`, counted in `ItemdexSettings.sums`), each line gets such a look before it goes up. So does an X, always, and
what one of your own auctions is among.

**Selling** (*Sell* tab, where the window opens): everything in your bags that can be auctioned,
priced item by item. What Itemdex bought, trade goods, consumables and anything in the sell plan start
ticked; your own gear doesn't, unless you type `/itemdex gear on`. Each stackable item is one
line, and all of it goes up in one post. Since 2.5 each line has a check mark (it posts) or an X
(held back; hovering says why) and three prices: **List today** (what it goes up at; grey on an X
line, the price if you post it anyway), **Lowest now** (the cheapest someone else asks) and
**Average** (`~` in front: an estimate; a grey `?`: the rough guess below), and since 3.2 its item level (since 3.3 in gold under its
name) and how long you've had it. **Sell** posts the next ticked line, after checking it's still the same item in your bags. **Clicking a
line**, ticked or not, makes it the next one, and since 3.2 the button goes on down the list from there (`NextRow`):
the next ticked line below, wrapping to the top at the end; after an X you posted yourself, the X's below come up too.
Since 3.3 the same goes for lines without a tick (`My.Loose`): after one you posted yourself, the unticked ones below are
next, but not those you unticked. Before, nothing was next then, and the highlight went out.
The page follows only onwards, never back to the first one. **The card under the list** (3.3) shows the next line's item: its
picture, item level, and what its tooltip says (`C_TooltipInfo.GetHyperlink`), so there's no need to hover. **Sort** orders the list
(check marks first, X's first, what nobody else sells, the highest price or average, what you've had the longest, item level,
suffix, name, or by bag; a click on a column's name does it, too), and **Tidy** puts the things themselves together in the bags the
same way, by swapping them among their own places (`PickupContainerItem`, which needs no click). Since 3.6 it can also sort the bags by
suffix, then by type (`My.SortBags`, `My.SortKey`; also the gold button in the backpack, anywhere): part stacks go together first, and bags
that take only some things, or that the game's own sort should ignore, stay as they are.
**From the mailbox to the list** (3.6): what your bags held when you left the auction house is kept (`held[...].seen`), and what's more
than that the next time is marked *new* and on top of the list, until you pick an order yourself (`My.New`). Pointing at a line lights
it up in the open bags (`ui.Light`), and a click on a thing in the bags goes to its line (`ui.BagClicked`, a hook on
`ContainerFrameItemButton_OnClick`).
A post can follow a quarter of a second after the last one's answer (2 seconds until 3.5: what was refused then was mostly a post while
a search was on its way). When the auction house turns one down ("You're doing that too fast" in the error text or system
chat, or its *IsBusy* error), nothing was posted and it waits 2 seconds, then twice as long each time, up to 30; five that go well halve
it again. It never posts by itself when the wait is over.
Auctions last 24 hours by default since 3.1 (2, 8 or 24; shorter by itself while the deposit is more than
your gold). Hovering a line shows what it was compared with.
Lines the rules hold back go up only when you click them, or press on down the X's after one you clicked (with
`patient on`, ticked ones also come up after the rest), as **Post anyway**, priced 1 copper under
the cheapest other seller of the item, or at its average when nobody sells one; **Skip** keeps the
item (click a skipped line to bring it back). Gear with a random suffix that has no average and
nothing that adds exactly the same stats gets a **rough guess** instead (since 2.6.1, marked `?`):
150% of the average of gear with the same suffix stats, slot, type and quality asking for its
required level or up to 3 lower, at any item level. That gear adds the same stats or a point less,
so its average is a floor to ask above; the addon never posts by it on its own. With nothing to
price it by, it can only be skipped. The list is sorted once every price is in, check marks first
(`/itemdex sort ready|waits|alone|price|average|old|level|suffix|name|bag`, the Sort button, or a click on a column's name).

| On the auction house now | The addon (since 3.2: `FastPrice`; the scarce ones since 3.6, the vendor's share of the price since 3.8) |
|---|---|
| The cheapest one costs the average or more (from 95% of it on when it's known from sales) | posts 1 copper under it |
| The cheapest one costs less than the average | holds it back: an X, until a better day |
| Nobody else sells one, or the cheapest wants more than this | posts at 2 times what it's worth for a green with a suffix up to level 40, at 1.5 times for the rest: it's scarce |
| Nobody else does, but yours came back unsold | posts at what it's worth |
| It stacks | the same, but holds it back only under 90% of the average |
| It would be less than you paid (after the cut) | holds it back for 3 days at most, or until three auctions came back unsold |
| A vendor pays 60% or more of the price it would go up for | doesn't post: marks it *to a vendor*, and names it in chat when you open one |
| It would wait, or nobody else sells one, and a vendor pays 60% or more of what it's worth (70% when enough sold last week, 50% when others sell one and under one sells a day; for what stacks always 80%) | the same: *to a vendor* |
| No price yet | doesn't post (gear with a random suffix uses similar gear's price) |

**What a thing is worth** (`My.Judge` since 3.6, `addon.value` on the website): what a green sold for last week when enough sold, else
its usual price held against the same suffix up to ten levels down and up, of which the lower counts three quarters. Never listed and
never sold? Then what those levels around it say. For everything else it's the usual price.

**Your own price** (since 3.6): type it in the box in the row under the list (`2g 50s`, `2.5`), or use **1c under** (the cheapest other
seller), **Average** (both since 3.7), **+10%** and **-10%** (right-click: 50%). For what nobody else sells it's remembered as a share of
Itemdex's own price in `ItemdexSettings.mine`, and **Same for all** makes that the share for everything nobody else sells
(`ItemdexSettings.scarce`); where others set the price it holds for the visit. A price of your own turns an X into a check mark.
The rule is the player's own. The line for an X and the leeway for what stacks come from a replay on five days of real hourly prices of
629 greens (the playbook's strategy 7), each rule knowing only the prices from before a listing: with two visits a day it gets 1% to 6%
less gold per item than 3.1's, which put its own price over a cheap one and let that go first; in return no gear goes for less than it
usually brings. What it asks when nobody else sells one, and when a vendor is the better deal, come from a second replay, on 88,410
greens nobody else had up: 27% more gold than 3.5's numbers, which gave half of them an X. Since 3.8 the cheapest one is held against
the average first (the player's rule again), and only then a vendor against the price it would go up for. Until then he was held
against its worth, which gave half of the greens with a price at the average or over it an X. In a third replay, hour by hour over
three days for 66,000 greens others had up, what goes up now and didn't left 14% more than the vendor, and the leeway of 5% as much
as waiting for a better day or more, in less than half the time. How it does in the game is experiment E5: see *Our experiment* below.

`/itemdex patient on` goes by the rules before 3.0, which held out for more than the average. The sell
plan's row counts either way:

| On the auction house now | The addon, patient |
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

The **usual price** (since 3.1, the site's too) is the regular price: the median of the item's hourly market
price (the average of the cheapest 15% listed) over the last 14 days. Without one, it's the average price.
The **average price**, the line between a check mark and an X, is what the item usually sold for (the
median sale) on that auction house over the last 7 days, when at least 5 sold ([estimated](#estimated-sales)).
Bargains sell first, so it sits under the usual price: at 73% of it for the middle green with a suffix (three in ten sell
enough to say), at 91% for one without, 90% for consumables and 95% for trade goods. Of what sells too little to say, the
addon estimates it: 75% of the usual price for gear with a random suffix, 90% for the rest (`My.Avg`; `ASK` in `addon.py`
and `app.js` has the same numbers). `patient on` and the buy list go by the regular price then, or by the long-term
average when there's neither. Each random suffix has its own. The addon never posts below what a vendor pays, or, for
3 days, below what it paid for the item (both after the auction house's cut), and your own auctions don't count as others.

**What hasn't sold** (since 3.2): `ItemdexSettings.held["Name - Realm"].items[key] = {id, link, lots = {{t, n}}, n, bag, mail,
up, over, ends, each, back, paid, sale}` keeps what's in the bags, up for sale or in the mailbox, and since when (`My.Track`).
What came in last is the newest lot; when some are gone, the oldest are. What's gone without a sale in the mail drops off
after 3 days. The **Unsold** tab lists what's for sale, the oldest first, each line on the Sell tab says how long, and Your
bags on the website shows it too.

**Your bank** (since 3.7) is a waiting room for what doesn't go up now: the X's, and the check marks the player leaves. The window opens at
the bank by itself, on the **Bank** tab, with three buttons, and one click moves many things (`My.bank.Go`, `PickupContainerItem` from place to
place, ten every quarter of a second, as moving things needs no click of its own):
- **Put in:** what's in the bags, but for what's bound, on the Don't touch list, for quests, junk, for a vendor, or the corner's.
- **Take out what sells now:** the lines the selling rule gives a check mark (`sell.Reprice`, the same as on the Sell tab), at the newer of two prices:
  what others asked when Itemdex last looked at the auction house, or `low` in `Data.lua`. At the auction house it asks for all of them in one
  question, once a visit and every ten minutes. What had a check mark and was passed over counts again once it brings 1.2 times that price, or
  after two days (`FAST.better`, `FAST.rest`).
- **Take all out:** everything on the list, what sells now first, until the bags are full.

`ItemdexSettings.bank["Name - Realm"] = {t, slots, free, items = {[key] = {id, link, n, paid, vendor, stack, ah}}}` is the character's own bank as
last seen (not the one all characters share). What's in it doesn't count toward `limit`. The Unsold tab, what you're worth and
Your bags on the website count it, too; the website works out for itself what sells by now, with every new hour of prices.

**Don't touch** (since 3.7): what Itemdex neither sells nor puts in the bank. Four kinds are on it from the start (`My.KEPT`: food, drink and
bandages; wizard and mana oils; reagents; tools, fishing poles and ammo), unless it was bought to be sold, and each can be taken off. A
right-click on a line of the Sell, Unsold or Bank tab puts that thing on it, and so does dropping it from the bags on the button. Kept in
`ItemdexSettings.leave` and `.kinds`. `/itemdex donttouch` shows the list.

**Sold a day** (since 3.6): a column of its own on the Sell, Buy, Auctions and Unsold tabs. It's the number
sold in the last 7 days over 7 (`pace` in `Data.lua`), so a grey 0 says none did. `/itemdex sort sells` puts the fastest on top.

#### Your auctions

Since 3.6 the **Auctions** tab (`/itemdex auctions`) lists what you have up, and how each stands among the others: undercut (red, and by how
much), the same price as another (orange), the cheapest (green), the only one (gold), sold, or over. The tab's label counts the undercut ones.

- What's up comes from the game's own list (`QueryOwnedAuctions`), asked for when you open the auction house and the tab. The others' prices come
  with the one question that prices your bags (`SearchForItemKeys`), or from a search for each when that doesn't work. Since that
  answer can leave out your own auctions, what stands to change gets an exact search first. It looks again every two minutes with the tab
  open, every ten minutes otherwise.
- **Cancel** takes one down (`CancelAuction`): it asks once more, names the deposit you'd lose, and one click cancels one.
- **Should you?** Mostly not. Of 34,300 Alliance greens undercut in their first 14 hours (17 to 23 December 2026), 4 in 10 of those that sell once a
  day or more still sold before their day was over, and 1 in 4 of the rest. The Lab's playbook has the numbers.
- `ItemdexSettings.up["Name - Realm"] = {t, house, list = {{id, item, link, key, qty, each, sold, ends, seen, low, front, others, at,
  rough, stack}}}` keeps it for the website: `id` is the auction's number, `low`, `front` and `others` are the cheapest other price, how many ask
  less and how many there are, as seen `at`. The lines in `auctions` have the same number (`auction`), and `down` when you took one down.

The website's page (`/#/auctions`) reads that from the saved file, as Your bags does, and sets it against every hour's prices, so it knows who
undercut you while you weren't playing. It asks `POST /api/bags` with `"listings": true`, which adds to each item every auction of it on each house:
`up`, `[[number, how many, each], ...]`, the cheapest first (300 at most; `more` says there were more). The page finds yours among them in
the browser, by number, or by price and count for what an older addon posted; the website isn't told which are yours. What the addon saw in the
game counts when it's newer than the prices, and what's no longer there has sold, most likely. With no newer prices it looks no further; when they
come it draws itself again.

#### What you're worth

Since 3.3 the addon keeps each character's net worth over time, and its **Wealth** tab (`/itemdex worth`) draws it: all
characters together, how it grew in 24 hours, in 7 days and since the start, and a bar per hour, or per so many hours or days,
with the gold below and the things on top.

- **Gold** (liquid) is the purse plus the money in the mailbox. **Things** (illiquid, an estimate) is what's in the bags, in the
  mailbox, in the character's own bank as last seen, and up for sale.
- A thing counts at what the same ones sold for (`My.Avg`) less the auction house's cut, or at the vendor's price when that's
  more. Without sales of its own, an estimate counts for at most 10 times the vendor's price (50 times for what stacks). What
  Itemdex bought counts at what was paid until it sells (or at what it would bring, if that's less), so buying doesn't look like
  earning. What's bound doesn't count.
- It's worked out once things are quiet (nothing being bought or posted), at each visit and at logout, and kept by the hour at most. Things
  only count once the whole mailbox was seen: before that a full mailbox would look like a windfall later.
- `ItemdexSettings.gold["Name - Realm"]` has the points: `{t, c, m, v, w}`, for when, gold, how much of it was in the mailbox, what the
  things count for, and what they'd bring if they all sold. `who[...]` has the character's `{id, class, level, faction}`; the `id` is the
  game's own (`UnitGUID`), so two characters with one name are two. At logout `journeys[id]` gets it all as one string,
  `"1;Name;Realm;CLASS;level;Faction;t,gold,things,all;..."` (the last 400 points), which Itemdex Sync and Your bags read.

Commands: `/itemdex` opens the window; `scan` searches again; `keep 3` and `limit 40` as above;
`patient on|off`, `high 150`, `band 10`, `undercut 1` and `duration 24` change the selling rules; `autoscan on|off`; `gear on|off` ticks weapons and
armor to sell; `sort alone` and the like order the Sell list; `auctions`, `worth`, `unsold`, `bank` and `donttouch` open those tabs and lists; `reset` forgets what you bought from the
current list; `help` lists them all, with the Sell tab's marks. The
game saves the addon's record of what you bought only on `/reload` or logout: the **Save** button
(**Refresh** when Itemdex Sync has newer prices) does a `/reload`.

`Data.lua` (version 2) carries each item's price (`prices`: what the middle one sold for this week when at least 5
did, else the usual price), its usual price where the first is a sales average (`worth`; since 3.2 `sales = true` says it's
there for exactly those), and how many sell a day (`pace`; since 3.6 of everything that sold in the last 7 days, which `pace_all = true`
says: what's missing sold none; before, from 1 a day): the last two since addon 3.1. It also carries the
house's `cut` and an optional sell plan, `targets`: per
item, the most to post at (`price`), optionally the least (`floor`) and a `note`. The site makes one
from the Lab's experiment plans, through `POST /api/addon/data` with
`targets: [{variant_id, price, floor, note}]` next to the shopping list's
`items: [{variant_id, max, units}]` (`units` at least 1). It also carries `similar`,
`{"class:subclass:INVTYPE_slot:quality:suffix": {required level: {n, avg, low, key, name}}}`, where
`suffix` is the lowest suffix bonus ID with those stats and shares; `same_stats`, the bonus IDs that
share a lower one's stats (`{13202 = 12691}`); and `listed`, when the snapshot behind `low` was
taken. Since 3.7 there's a `low` of its own, too: the cheapest listing of everything that's up (some
27,000), for what waits in the bank. Addons before 2.1 skip these; 2.1 grouped by suffix name, so it
finds nothing in a newer file.

`Data.lua` holds Blizzard API data, so the addon refuses one older than 29 days. The prices are
for the auction house you picked on the website: use them at that house.

**Your bags** (`/#/bags`): since 2.4 the addon keeps each
character's bags in its saved file (`ItemdexSettings.bags["Name - Realm"] = {t, faction, items =
{{bag, slot, id, n, link, bound}}}`, the faction since 2.5), updated as the bags change and written
by the game on `/reload` or logout. The page gets that file
(`WTF\Account\<account>\SavedVariables\Itemdex.lua`) from Itemdex Sync by itself every time the game
writes it, or you pick it. It reads it in the browser with a small Lua table reader,
keeps what it read in the browser's local storage until **Forget it in this browser**, and sends only item IDs
and the bonus IDs of their links to `POST /api/bags` (`{"items": [{"id", "bonus"}]}`), which answers
with each item's usual price, average sale, cheapest listing, units listed and sales per day on every house (0 when none sold
in the last 7 days). The
page shows what's in the character's bank first (since 3.7), what sells by now on top, and then
lists the items by bag on the character's own faction's house (Alliance and Horde are separate
markets that never trade, so the other faction's house isn't offered; with a 2.4 file, any house),
with their worth, how much more each would net at Blackwater after its 15% cut (an arbitrage check),
and what the addon's rules would do with them at their default numbers.

**What became of your auctions** (since 2.7), on [Your auctions](#your-auctions): the addon records each post in the
same file (`ItemdexSettings.auctions["Name - Realm"].list = {{t, id, link, name, qty, each, hours,
deposit, house, anyway}}`, and since 3.1 what the price was based on: `{rules, how, mine, usual, avg, up, low, pace,
back, stack, paid, had}`) and, when the mailbox shows the inbox (`MAIL_INBOX_UPDATE`), reads the
auction house's mail: a "seller" invoice from `GetInboxInvoiceInfo` ("Auction successful") gives
the sale price, the cut and the count (`sold`, `soldAt`, `got`), and the subjects "Auction expired:
%s" and "Auction canceled: %s" (the game's own strings) mark `expired` and `canceled`. A mail goes
to the earliest open auction of its item, one listed at exactly the sale's price first, or becomes
a line of its own (`outside`) for an auction posted some other way. Each mail counts once: it's
known by its kind, item, amount and count and the 5-minute window it expires in (identical ones by
their order), kept in `.mail` until it expires. The buyer's name is never kept, and lines older
than 30 days are dropped. The page shows each auction's outcome, what came to you after the cut, and
totals: how many sold and came back, the gold, and deposits lost.

**Our experiment** (since 3.1, the playbook's E5), on top of the same page: of the auctions posted by 3.2's
rule (`rules` 5 and up, on all your characters), how many sold and at what share of the usual price, for each
kind of price (`how`), against what the replay led us to expect (`TRIAL` in `app.js`, fixed on 22 December 2026,
before the first one; 3.6's scarce prices, `rules` 6, are kinds of their own with a forecast from 23 December, `NEWER`, and so
is `beats` since 3.8, `rules` 8: what goes up though a vendor pays nearly its average, with a forecast from 25 December).
An auction counts once its time is up and its mail is read, because what sells is known
sooner than what doesn't. Prices you set yourself (`mine`, `anyway`) and auctions
under 24 hours are counted apart. The sentence on top calls
a difference real only beyond two standard errors, from 30 auctions on. **Copy results** copies it all as text,
with a line for each auction and no character names. It's worked out in the browser; nothing is sent.
Under it, since 3.9, stands the live search (E7): how many of the things there were to buy it found itself when you came, how often the alarm
rang on watch and what became of those, and whether the gear it found sells as well as the gear from the list (`liveResults`). `LIVE` in
`app.js`, put right on 26 December 2026 before the first results, has what we expect by the age of the list, which each look notes down
(`age`, in minutes): how much of a list is still there after so long. **Copy results** has that, too.

### Buying to resell

The Addon page's shopping list is `buying.plan` (`GET /api/buy?source=&sell=&hours=&budget=&slots=&back=&gain=`,
budget in gold, slots in bag slots, 0 for no limit; `back` and `gain` are the cut-offs below). Each house is its own market: Alliance and
Horde buyers never meet, so a plan compares a house with itself. `sell` makes it an arbitrage:
buy on `source`, resell on Blackwater (or from Blackwater, on a faction's house), with the selling
house's price, sales, sell chance, cut and deposits; Alliance to Horde is refused. It looks at every
item listed under its resale price after the cut (the usual sale price over the week, the median, when at
least 5 sold, else a regular price backed by a market or by sales) and gives each a verdict. With under 5 sales a green
never counts on more than the (geometric) middle of [the levels around it](#how-deals-are-found), and one without a price
of its own to trust goes by those levels, carefully (`resale_basis` `"levels"`). The verdicts:
- **doesn't sell:** a fairly priced listing (0.9–1.1× the regular price) of it is bought less than
  20% of the time. That's its own share of the fairly priced auctions that ended over two weeks,
  pulled toward its group's: gear with a random suffix (nearly always greens) groups by suffix
  stats, slot, armor or weapon type and 10-level bracket; other gear, which is just the item, by
  slot, type, quality and bracket (blue leather chests at 40–49); anything else stands alone. The
  group is pulled toward the category, and the category toward the house.
- **unproven price:** gear with fewer than 5 sales in the week whose price can't be checked: fewer
  than 3 similar items (its group, as above) have a price, and it doesn't have both levels around it. One "sale" at an asking price, or a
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
is: `capped` is `"rival"` (the listing at `rival` sells first), `"levels"`, `"similar"` or `"vendor"` (one pays nearly
as much). `ways` says which of the three ways it's cheap.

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

### Cornering a suffix

Experiment E6 of the playbook, since addon 3.4 and Itemdex Sync 1.4, off until it's switched on there (*Options*, *Corner a
suffix*) or on the Lab's Corner page. It shares nothing with the buy list, the selling rule or E5.

- **A shelf** (`corner.py`) is one suffix, one armor type and ten levels, every slot: what one kind of buyer looks through.
  Its *usual price* for each green is what the middle one of its unmistakable sales went for over the last 96 snapshots, by required level
  (a sale is unmistakable when the green was the only one up, was seen going up, and was gone at an age at which no auction
  runs out). With it comes its pace, how many an hour go at that price, and how many buyers are left at a multiple of it (`LEFT`).
- **Which one:** `corner.rank` looks at every shelf with 5 or more listings under their usual price that 10g can buy up, and plays
  two corners on paper (`corner.play`): one begun two days ago on what was really up, and one begun now. The best by both together
  go first, and no two players get the same one within 104 hours (`corner.choose`). It takes 10 seconds or more, so it's done once a
  snapshot, in the background, when somebody asks.
- **How it's given:** `GET /api/addon/sync?...&corner=auto` picks one, and `&corner=<key>&corner_at=<when it was given>` brings the
  same one with fresh listings (`POST /api/addon/data` takes both in its body). It comes as `corner` in `Data.lua` (`key`, `name`,
  `at`, `purse`, `hours`, `asks` and the items with their usual prices as of `at`: the corner's own sales mustn't push
  them up), and the answer's header says how many cheap ones are up and how many of those are new, for the program's pop-ups.
- **In the game** it's a tab of its own. It buys what's under its usual price for 48 hours from the first buy, with never more
  than the purse in it, asks 2, 1.5 and then 1 times the usual price for 24 hours each, searches again every minute while the
  tab is open, and is over when all is sold or after 5 days. `settings.corners` in the saved file keeps each one, its auctions in the
  ledger carry `corner` (so E5 skips them), and `settings.cornerline` tells Itemdex Sync how it stands.
- **The Lab's Corner page** (`GET /api/lab/corner?source=`, and with `&key=&at=` one shelf and what's on it) works out the books in
  the browser from the saved file, as Your bags does; nothing of it is sent. The forecast (`CORNER` in `app.js`) was fixed on 23
  December 2026, before the first one.

### Who's getting rich

`/#/rich` shows the players who joined in: what each is worth (gold and things), how much they made, and who grew the
fastest for what they started with, with a chart of all of them and each one's journey, a character at a time. It's opt-in. You join
in Itemdex Sync's window (*Join in*, once it has seen what you're worth; later under *Options*) or on the page, through the program,
under a name you pick.

- **What's sent:** `POST /api/journey` with `{key, name, characters: [{id, name, class, level, faction, points: [[t, gold, things, if
  sold]]}]}`, right after joining and each time the game has saved. Not the realm, not the bags. All points go each time, and
  they replace the ones kept from the first of them on, so a send that got lost needs no care. When the site can't be reached or
  refuses, it tries again after 30 seconds, then ever more slowly, at most 10 minutes apart.
- **Who's who:** the program makes a random secret on the PC (`shareKey` in its settings). The player's public id is a hash of
  it, so only that PC can add to a journey or delete it, and nobody signs up for anything. A character's id is a hash of the player's and of
  the game's own id for it, which the program scrambles before sending. Characters are shown with the start of theirs (`#a1b2c3`).
- **Leaving** (`POST /api/journey/leave` with the `key`) deletes everything of that player. So does silence: 90 days without a
  send. Points are kept by the hour for two weeks, then one a day, for two years.
- **What's shown** (`GET /api/journeys`, `GET /api/journey?id=`) is what they sent, taken on trust: it's between friends. Growth counts
  each character against its own first point, so a character that joins later doesn't look like income. If somebody sends nonsense
  or a rude name, put their id (it's in the page's address, `#/rich?who=`) in the `JOURNEY_HIDE` environment variable (several with commas).
- **Limits:** 200 players with 50 characters each, 500 points of a character in one send, 40 sends in 10 minutes and 10 new players a day
  from one address, and no new players once there are 500,000 points in all. The list is worked out once for everybody who looks, again
  when somebody sent something.
- It's kept in a file of its own, `itemdex.journeys.db` next to `itemdex.db` (`journeys.py`). This is the players' own data, from their own
  game, so the 30-day limit on Blizzard's API data isn't about it. What their things are worth is one sum a character and hour,
  worked out in the game from the prices it had then; no item, price or auction is in it.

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
- A **levels** deal is for a green that no regular price can flag, because it's unproven or the item is too new to have
  one. Its *levels* are the same suffix stats on the same slot, armor or weapon type and quality, at the nearest
  required level under its own and the nearest over it (10 levels away at most). Each is worth what the middle one of the
  week's sales went for (3 or more), else 95% of its proven regular price. With both known, the green counts as worth
  the least of 75% of the cheaper level, 60% of its own unproven price, and what its few sales fetched; when
  that's **1g** or more, a listing **25%** under it is a deal.
- A **gap** deal is for items too new to have a regular price (that takes 12 hourly snapshots), without two such levels:
  the cheapest listing is at least **50%** below where the rest of the current listings sit. New
  installs and newly listed items get results from the very first snapshot. When most units are
  listed at the cheapest price, that price is the market and there's no gap: 67,000 arrows at 1c
  and one stack at 28g isn't a 99.99% deal.
- **Three ways to see that it's cheap** (`levels.py`; `ways` and `agree` in the API, the ticks on the site): 25% or
  more under its regular price; 30% or more under the cheaper of the levels around it; and 30% or more under what the
  others for sale ask (with two auctions the other one's price, with more where the rest of them start, as in a gap
  deal). The last two are how players shop. They were tried first on every new cheapest listing of 2,602 Alliance greens,
  17 to 22 December 2026: 29,431 of them, against the middle sale of the week. *Real* is 30% or more left after the cut.
  - Alone they find mostly fakes: 27%, 49% and 24% were real. Without the first, the other two are worth nothing: 2% and 1%.
  - On top of the first they tell which deals are real: 31% when only that one said cheap, 52% with one of the others,
    91% with both. Hence *Surest first* (`sort=sure`), and `agree=2` to leave out the rest.
  - Of the levels deals 78% were real, and 14% lost money.
- **Spikes** are the mirror image: lowest price ≥ 3σ and 25% *above* a proven regular price.
- **Est. profit** = (resale price − AH cut − deal price) for the cheapest units under the deal
  cutoff, but no more of them than sold over the last week: units nobody buys aren't profit, and
  an item not seen selling earns nothing. The resale price is the usual (median) sale price when at least
  5 sold over the last 7 days; with fewer sales, the regular price or what they sold for,
  whichever is lower; with none, the regular price; and for a green with fewer sales never more than the middle of the
  levels around it. The addon's shopping list stops at the same number of units.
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
  counts 0.75, gear 1 or 0. (Until 2026-12-21 only a stack bought whole counted, and Thistle Tea
  showed 5% of its auctions sold while 5,600 sold a day: some consumables and ammo look slow until
  those days age out of the 14);
- its price against the item's regular price, in levels from under 0.8× to 2× and over;
- the hours it took, if bought;
- per item and day in `outcomes`, and per category, day and the UTC hour it was listed in
  `listing_hours`.

The Lab's sold share, time to sell, timing and price & speed come from these. They're kept 14 days,
and auctions that were already up when tracking began don't count toward time to sell.

## Storage

One SQLite file: `data/itemdex.db` (and the journeys of [who joined in](#whos-getting-rich) in `data/itemdex.journeys.db`). It keeps hourly stats for 21 days, then one row per day, and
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
   with them, and the collector starts. (`JOURNEY_HIDE`, optional, takes players off
   [Who's getting rich](#whos-getting-rich) by their id.)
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
itemdex/levels.py    three ways to see that it's cheap: its usual price, the same suffix a level down and up, the others
itemdex/sales.py     estimated sales: what changed between two snapshots, and how auctions ended
itemdex/lab.py       the Lab's market statistics: best sellers, hours, sell-through by price
itemdex/buying.py    buying to resell: sell chance (pooled with similar gear), fees, the margin,
                     the buying order; what the addon's live search goes by; the numbers of the map
                     under Greens by suffix
itemdex/corner.py    cornering a suffix (E6): which shelf, what its greens usually sell for, a corner played on paper
itemdex/static/lab/  the Lab's documents: playbook, journal, guide (Markdown)
itemdex/retention.py the 30-day limit from Blizzard's API terms
itemdex/longterm.py  long-term average price: one number per item and house, recalculated daily
itemdex/suffixes.py  random suffix names for WoW: Forever bonus IDs (suffixes.json)
itemdex/addon.py     the in-game addon's Data.lua (prices, shopping list, sell plan) and its zip download
itemdex/addon/Itemdex/ the in-game addon (Lua): buying and selling at the auction house
itemdex/sync/        Itemdex Sync, the Windows program (PowerShell) that keeps the addon's files fresh
itemdex/journeys.py  who's getting rich: the players who joined in, their characters, what they were worth
itemdex/items.py     itemdex: item details, icons, tooltips, namespace fallback, full-game crawl
itemdex/web.py       local web server + JSON API (auction house browser, deals, history)
itemdex/static/      the website (plain HTML/CSS/JS, SVG charts)
itemdex/demo.py      demo data generator (demo_items.json: Classic item data for the demo)
Dockerfile           one container running `serve --collect` (what Railway builds)
.railwayignore       keeps .env and data/ out of `railway up` uploads
```
