# Lab playbook: can an AI trade the auction house at a profit?

*Written 2026-12-17 from the live site. The AI plans; a human makes every click. Prices are per unit: 1g = 100s = 10,000c. "Net" means after the auction house cut: 5% on Alliance and Horde, 15% on Blackwater.*

## 1. The market in numbers

Measured from the snapshot of **Thursday 2026-12-17, 21:32 UTC** (4:32 pm Eastern). Sales cover **one hour only** (20:32 to 21:32 UTC), the first hour the site tracked PvP.

| House | Auctions | Different items | Est. sold, top 600 items, 1 hour |
|---|---|---|---|
| PvP · Alliance | 220,032 | 25,902 | about 29,700g |
| PvP · Horde | 243,478 | 28,665 | about 32,800g |
| PvP · Blackwater | 29,645 | 4,953 | about 2,850g |

What stands out:

- **Gold is scarce, so prices are low.** Black Lotus is 15g 55s, Arcanite Bar 25g, Runecloth 5s (a vendor pays 4s), Thorium Ore 12.5s. A 500 to 2,000g budget is large here: every Bronze Bar on the Alliance house costs about 230g, every Steel Bar 44g. **Capital isn't our limit. Market depth and clicks are.**
- **Trade goods are the market.** On Alliance, 126 of the 200 best sellers are trade goods (about 12,500g of 15,000g). Consumables come second. Gear is a long tail: 19,534 armor variants listed, and the 400 best-selling moved 1,651 units, of which 1,467 had no random suffix (crafted or named items).
- **Someone ran a reset while we watched.** Alliance Bronze Bar: 8,008 listed with a 2.52s floor at 20:32; 1,071 listed with a 19.98s floor at 21:32. Copper Bar went from 7,536 at 1.75s to 1,166 at 9.78s. Copper Ore, Gold Bar and Steel Bar show the same pattern. That is one buyer spending at least 750g. Horde Bronze Bar is still 3.32s and Blackwater 3.25s.
- **Houses disagree.** Across 224 items traded on both, the typical Horde/Alliance price ratio is 1.03, but single items differ 2 to 5 times (Dark Iron Ore 34s vs 70s, Black Dragonscale 30s vs 86s, Shadow Oil 59s vs 2g). Blackwater is thin and often 30 to 100% dearer for consumables.
- **Vendor prices are a hard floor.** 952 Alliance items are listed "below vendor", but 196 of the best 200 are 1 to 14 copper under it. Sellers peg to it; there is nothing to harvest.
- **Suffixes matter.** Sharpshooter Harquebus: twelve suffixes sit at 4g 90s to 5g 94s with 0 to 2 sales each. *of the Bandit* sold 12 at 4g 88s, and the one left asks 15g.
- **Bids:** none of the 400 gear auctions closest to ending had a bid price. Treat this market as buyout-only.

**Thin or unknown.** One hour of sales is not a ranking: it includes the reset buyer's sweeps, and cancels look like sales. No item has a regular price yet (that takes 12 hourly snapshots, and 14 days to settle). All 430 current deals are "gap" signals on unproven items; only 7 of the top 300 show any estimated profit. We know nothing yet about time of day, weekdays, how long things take to sell, or deposits. Most questions below need **7 to 14 days** of snapshots.

## 2. Strategies

Ranked for a 500 to 2,000g budget by expected value and by how soon the data supports them.

| # | Strategy | Data ready | Capital | Clicks per cycle | Expected net margin |
|---|---|---|---|---|---|
| 1 | Gap flip on commodities | now | 10–150g | 3–5 per item | 10–20% per cycle |
| 2 | Ride someone else's reset | now, when one appears | 20–60g | 6–10 | −15% to +300% |
| 3 | Cooldown and processing crafts | now, if you have the profession | 7–50g | 4–8 | +17g per transmute; 25–30% on smelts |
| 4 | Blackwater export | now, thin | 30–80g | 15–25 | 20–100%, slow |
| 5 | Suffix sorting | 1–2 weeks | 50–300g | 2 per unit | unknown, likely 50%+ on the few that sell |
| 6 | Our own reset | 1–2 weeks | 50–400g | 10–40 | high variance |
| 7 | Price by sell-through | when first-seen data lands, plus 1 week | none extra | none extra | lifts every other strategy |
| 8 | Time-of-day posting | 2 weeks | none extra | none extra | a few percent |
| 9 | Deal sniping (the site's deals) | 3–14 days | 20–200g | 2 per unit | 25%+ on proven items |
| 10 | Disenchant floor | 1 week, needs an enchanter | 20–100g | 2–3 per unit | unknown |
| 11 | Raid-night and patch speculation | 3+ weeks | 100–500g | 5–10 | unknown |
| 12 | Vendor arbitrage | now | – | – | about zero: skip |
| 13 | Bid sniping | not supported | – | – | skip |

Commodities (stackable mats and consumables) cost 2 clicks to buy any quantity and 1 click to post a stack. Gear costs 1 click per piece each way. That makes commodities far better per click.

### 1. Gap flip on commodities
- **How:** buy the few cheap units under the "wall" where most supply sits, and relist just under the wall. Impatient sellers pay us for waiting.
- **Signals (now):** price ladder per item; estimated sales.
- **Example:** Alliance Dark Iron Ore, 1,039 listed. 35 units at 34s, then nothing until 41.89s. Buy 35 for 11g 90s, post at 41.88s, net 39.79s: **+5.8s each, 2g 03s, 17%**, in 3 clicks.
- **Risks:** the wall drops; other flippers undercut by 1c; the sale average (37.7s here) may be below our price.
- **Stop-loss:** unsold after 48 hours, repost 1c under the cheapest, down to break-even (cost ÷ 0.95). After 72 hours sell at market.
- **Success:** net profit per click and per day; share sold within 24 hours.

### 2. Ride someone else's reset
- **How:** when another player buys out an item and relists it several times higher, we sell into their price with stock bought where it is still cheap. They carry the risk; we take the margin.
- **Signals (now):** floor jumps 2.5 times or more between snapshots while half the units vanish; the price on the other houses.
- **Example:** Blackwater has 600 Bronze Bars from 3.25s to 5s (25g 07s in total) and 359 Copper Bars at 2.75s to 3s (about 10g). On Alliance post at 19.97s and 9.77s. Bronze nets 18.97s: selling just 132 of the 600 pays for all of it; selling all would make about 89g.
- **Risks:** nobody buys at the reset price (the 7,916 "sales" were the resetter); copper is farmable by anyone, so the price collapses within a day or two; the trip to a Blackwater auctioneer.
- **Stop-loss:** when the Alliance floor falls under twice our cost, post everything 1c under it. Worst case we sell near 3s, losing about 15%.
- **Success:** units sold above twice the old price; hours the reset survived.

### 3. Cooldown and processing crafts
- **How:** turn cheap mats into goods whose price includes scarce labor or a cooldown.
- **Signals (now):** mat and product prices. Recipes below are Classic's: **check them in Forever first.**
- **Examples (Alliance):**
  - Arcanite transmute: Arcane Crystal 6g 75s + Thorium Bar 14s → Arcanite Bar 25g 19s, net 23g 93s: **+17g per cooldown**.
  - Mooncloth: about 43g against two Felcloth (42s each on Horde).
  - Steel Bar: Iron Bar 3.84s + Coal 5.54s → 12.88s, net 12.24s: **+2.9s, 30%**.
  - Bolt of Woolen Cloth: 3 Wool at 1.33s → 5.24s: **+1.0s, 25%**.
- **Not worth it:** Mageweave and Runecloth bolts, Thorium Bars, Enchanted Thorium Bars and Elixir of the Mongoose leave 4 to 9%. Flask of the Titans sells about 4g 70s *below* its mats.
- **Risks:** the cooldown caps volume; smelting margins vanish when the reset unwinds.
- **Stop-loss:** stop a craft when net product price is under 1.1 times mat cost.
- **Success:** profit per cooldown and per crafting minute.

### 4. Blackwater export
- **How:** players away from cities pay more at the neutral house. Buy on Alliance, sell on Blackwater at its price, and clear the 15% cut.
- **Signals (now, thin):** both ladders; Blackwater sales.
- **Examples (Alliance floor → Blackwater post → net → profit):**
  - Hi-Explosive Bomb: 9.53s → 23.99s → 20.39s: **+10.9s, 114%** (24 sold in the hour).
  - Major Healing Potion: 33.63s → 59.96s → 50.97s: **+17.3s, 52%** (22 sold).
  - Heavy Thorium Bar: 28.88s → 47.93s → 40.74s: **+11.9s, 41%** (20 sold).
  - Greater Arcane Elixir: 1g 86s → 2g 80s → 2g 38s: **+51s, 28%** (5 sold).
- **Risks:** low volume; a single seller (546 Dense Weightstones in one auction) can undercut all day; Classic charged far higher deposits at neutral houses.
- **Stop-loss:** after two expiries, carry it back and sell at the Alliance floor.
- **Success:** units sold per day per item; profit net of lost deposits.

### 5. Suffix sorting
- **How:** sellers price every suffix of an item alike, a little over vendor. Buyers want a few (Bandit, Eagle, Owl, Sorcerer...). Buy the wanted ones at the common price; relist at what that suffix sells for.
- **Signals:** sales per suffix, slot and level bracket. Too thin now: suffix gear sold about 180 units in the hour across all Alliance armor. Needs 1 to 2 weeks.
- **Example:** Harquebus *of the Bandit* sold 12 at 4g 88s while eleven other suffixes sold 0 to 2 at the same price; the last one asks 15g. Early leaders by units: Bandit, Whale, Eagle, Owl, Stamina, Sorcerer. Value sits at required level 50 to 59 (60% of armor value).
- **Risks:** gear sells slowly and each failed listing loses its deposit; on items priced near vendor that is a real share of the price.
- **Stop-loss:** two expiries, then vendor it. Loss is capped at price − vendor price. A Vital Orb bought at 55s vendors for 46s.
- **Success:** sell-through within 48 hours; profit after deposits.

### 6. Our own reset
**A small one can run since 23 December:** your idea, one suffix within a level bracket, with 10g. That's experiment E6 below, and it has its own page: [Corner](#/lab?tab=corner). The rest of this strategy is about whole markets, like bars and ore.
- **How:** buy every unit under a target price and relist at the target.
- **Why it can work here:** our budget is large against these markets. Today's reset cost its owner about 240g for Bronze Bar.
- **Pick targets with:** supply that can't be farmed fast (cooldowns, rare drops); steady demand, with daily sales at or above what's listed; a float under 100g; not sold by vendors (Rune Thread is, so its ceiling is the vendor's price); and no cheap stock on Blackwater.
- **Signals:** 7+ days of sales to know real demand, and how the Bronze reset ends.
- **Risks:** farmers and other houses refill the market below us; riders undercut by 1c (strategy 2, used against us); deposits; our own buying counts as "sales" on the site and inflates demand.
- **Stop-loss:** if new listings under our price exceed 30% of what we hold within 24 hours, stop buying and sell down 1c under them.
- **Success:** units sold at the target against units bought; total profit after cuts.

### 7. Price by sell-through
- **How:** for each item, pick the price with the best (chance of selling × net price). 1c under the cheapest isn't always best.
- **The rule since addon 3.2 is the player's own:** 1 copper under the cheapest. Would that be less than the thing sells for on average? Then it waits (an X). Nobody else sells one? Then it's scarce, and goes up for half more than usual (double since 3.6, see below); if it comes back, for its usual price. We replayed it before building it in, on the hourly prices of 629 greens with a suffix on Alliance (115 snapshots, 17 to 22 December), two visits a day, 24-hour auctions:

  | Rule | X at first | Sold, of each listing | Gold per item (3.1 = 100) |
  |---|---|---|---|
  | 3.1: its own price, over a bargain if need be | none | 66% | 100 |
  | **The player's, with an X under the average sale** | 25% | 60% | 94 to 97 |
  | The same, with the average guessed at 75% of the asking price | 21% | 60% | 97 to 99 |
  | The same, with an X under what it's usually *listed* at | 58% | 49% | 82 to 88 |

  - **The lower number counts a wait of 8 hours as 12% lost, the higher one as 5%.** So the price of the rule is mostly time. In return no gear goes for less than it usually brings.
  - **Where the line for an X sits decides it.** What things sell for is well under what they're listed at: 73% of it for the middle green with a suffix, 90% for rares and consumables, 95% for trade goods, because the cheap ones sell first. Against the *listed* price more than half of everything would wait, and after two and a half days four in ten things would still be yours. So the average is what the middle one of the week's sales went for, and an estimate (75% of the listed price for greens with a suffix, 90% for the rest) where fewer than five sold.
  - **An X doesn't last.** Half of them can go up again within a day. After two and a half days 86% of everything is sold (94% with 3.1's rule). Giving up on an X after a day or two brings about 1% more at best, so it waits.
  - **Nobody else sells one: half more.** 45% of those sell within a day all the same. How much more hardly matters for your gold: everything we tried, from the usual price to double, came out within 3% of each other, and half more is the middle. After it came back, the usual price earns a little more than trying that again.
  - **Things that stack get 10% leeway.** Their cheapest sits a hair under the average most of the time: with no leeway 57% would be an X, with it 19%.
  - **Since 3.6 (24 December), after you raised those by hand: what nobody else sells asks more, and hardly gets an X.** We replayed 88,410 greens nobody else had up, 17 to 23 December. Version 3.5 gave 7 in 10 of them an X: half of them all because a vendor pays 30% of the usual price or more, and 1 in 5 because it knew no price. Put up, those would have brought about twice what a vendor pays. So now a vendor has to pay 60% of what it's worth, or 70% when enough sold last week to be sure. And in this larger replay asking more did pay for cheap gear: double for a green up to level 40, half more over that. Together 27% more gold than before, two in three of those greens go up instead of three in ten, and each one sells less often: about 1 in 3 a day.
  - **Since 3.8 (25 December), your rule again: first look at the cheapest one.** Does it cost the average or more? Then it's time to sell. Until then a vendor came first: did they pay 50 to 70% of the average, it was an X, whatever the others asked. That was half of the greens whose cheapest one cost the average or more. We replayed 66,000 looks at greens others had up, 17 to 23 December, hour by hour over three days. Where a vendor pays 30 to 40% of the price it goes up for, the auction house left 1.8 times as much as they do. At 40 to 50% it was 1.4 times, at 50 to 60% 1.1 times, and at 60 to 70% only 0.9 times. So the line is 60% **of the price it goes up for**. What was an X and goes up now left 14% more than the vendor, and 60 in 100 of these greens have a check mark now, instead of 40.
  - **How far over the average does it have to be? Not at all.** Asking for 5% or 10% on top made less, as more things sat waiting. Even a hair under is fine: from 95% of the average on, 1 copper under the cheapest brought as much as waiting for a better day, or more, in 24 hours instead of 55. Lower than that, waiting paid. (With an estimate for an average there's no leeway: it's careful as it is.)
  - **What it's worth** is new, too: a green with few sales is held against the same suffix a few levels down and up, the way you look at them, and the lower price weighs more.
  - **The buy list knows the rule:** it leaves out what would be an X the moment you own it.
- **The study behind 3.1 (2026-12-22),** which the rule took over from. We replayed pricing rules on the same prices. A listing could only sell in an hour when nobody was cheaper, at the rate buyers really paid that price: sales at a price level, divided by the hours the cheapest was at that level. You came by twice a day, 8 and 16 hours apart, and only then had the gold, or the thing back to list again. Each rule knew only the prices from before the listing, as in the game. The cut, the deposits (by each item's real vendor price) and 12% off for every 8 hours of waiting are counted.

  | Rule | Gold per item (3.1 = 100) | Sold, of each listing |
  |---|---|---|
  | **3.1:** 5% under the usual price, half more when scarce, 1c under cheaper ones but not under bargains, the same again after a return, 24 hours, and to a vendor what a vendor pays well for | 100 | 66% |
  | The same, but 1c under bargains too | 99 | 73% |
  | The same, but never half more | 99 | 70% |
  | The same, but for 8 hours | 98 | 43% |
  | 3.1 as we first planned it: the usual price, 15% less after each return, 8 hours, a vendor only when they pay nearly as much | 88 | 38% |
  | 3.0: the middle sale price or 1c under the cheapest, 8 hours | 80 | 49% |
  | 150% of the middle sale price for everything, 24 hours, the same things to a vendor | 77 | 40% |

  - **Came back unsold: bad luck, or undercut?** Mostly undercut. Of new cheapest listings at the usual price, 41% were gone within 8 hours, 51% had someone go under them, and 8% sat there with nobody cheaper. So 86% of those that didn't sell had been undercut. The rest was luck: what sat there as the cheapest sold at 95% of a fresh one's rate afterwards. A return says next to nothing about the price.
  - **So 15% less after each return brought nothing.** Never going down did as well or a little better. Starting 5% under the usual price brought 1% more, because fewer go under you. From the third return on, the addon asks a quarter less each time. That neither cost nor brought anything on paper, and it frees the bag slot.
  - **24 hours beat 8,** though the deposit is three times as big: by 2% with visits 8 and 16 hours apart, 3% with three visits a day, 7% at 6 and 18 hours, 12% once a day. Each thing goes up 1.4 times instead of 2.2, so it's less work, too. Only a visit every 8 hours sharp favoured 8 hours, by about 3%. Things that stack did about the same twice a day, and 5 to 8% better once a day.
  - **Some things are better sold to a vendor.** After the cut, the wait and the tries that fail, gear leaves you 45 to 55% of its usual price, gear that sells less than once a day 20 to 30%, and things that stack 70 to 85%. So what a vendor pays 60%, 30% or 80% of the usual price for goes there: about a quarter of the greens. That brought 8 to 11% more than selling to a vendor only when they pay nearly as much.
  - **The usual price is the one to start from, not the middle sale.** Bargains sell first, so the middle sale sits low: over a quarter under the usual price for 37% of the greens. While the cheapest was listed at the usual price, buyers came at 1.1 to 1.3 times the item's normal pace, just as often for those greens as for the rest.
  - **Don't follow bargains down.** Going 1c under everyone got 1 to 3% less than letting those who ask under 80% of the usual price sell first.
  - **Scarce means buyers a day for each one listed, yours included.** From 2 on, starting at 1.5 times the usual price got 8% more (15% if a wait costs little). With 8-hour auctions it was 7% at 2 to 3 buyers, 12% at 3 to 6, 18% over that. At 1 to 2 it got 3% more for a fifth more listings, and nothing if many of the dear sales weren't real. Under 1, nothing, even with none listed. Few of a thing nobody looks for isn't scarce. About 9% of the kinds of greens pass, and 20% of what sells.
  - **Rings and necks** are worth more (usual price in the middle: necks 3.1g, rings 1.9g, belts 1.0g; under level 30: 4.4g, 1.5g and 0.35g). Their usual price says so already: 10 or 20% on top of the rule got under 1% more for them, and 1 to 2% for belts. Fewer are listed, but fewer buyers come too: 5% of the rings and 4% of the necks have 2 buyers a day for each one listed, against 11% of the belts. So buy them cheap, and ask their usual price.
  - **Things that stack:** 10% over the usual price at most, always 1c under the cheapest, was the best of what we tried.
- **A trap in our first run:** it used the usual price as known at the end of the five days, which no seller has. That said a third more than 3.0. With only past prices it's a fifth (between 18 and 25%).
- **How sure:** 3.1 got 23 to 40% more than 3.0 in every version we tried: one, two or three visits a day, and waits costing 5% or 12% (at two visits a day the 95% range is 20 to 28%). Asking half more for scarce things still gained 2 to 6% when only 40% of the dear sales were real (a dear auction its owner took down can look sold). But it's five days of one house, in which gear got dearer, and sales are estimates.
- **Success:** experiment E5 below. It's the test in the game.

### 8. Time-of-day posting
- **How:** post just before buyers arrive, so ours is cheapest during the rush, not during the night's undercutting.
- **Studied on 2026-12-22 (113 hours watched): it hardly matters, except for potions, elixirs, flasks and food.**
  - **Buyers** spend twice as much an hour around 8 pm Eastern as around 6 am. But 43% of all auctions go up between 5 pm and 1 am too, when 41% of the gold is spent, so each one's odds stay about the same.
  - **The odds** by the hour of listing ran from 41% to 48%, with early morning on top. Part of that came from when we looked: at 9 am, of the morning's auctions mostly the sold ones have ended. Taking that out leaves about 3 points either way. The site counts whole days now, which avoids it.
  - **The fee** isn't worth planning around. Of 40 pieces of gear listed for 8 hours, about 2.6g in deposits is lost at the worst hour and 2.4g at the best. Listing for 24 hours instead of 8 costs three times as much.
  - **Prices** move over the day only for consumables: about 10% higher around 9 pm than around 4 pm Eastern, on Alliance and on Horde. Trade goods move by about 3%, gear by 1%.
- **So:** list whenever you're there, and keep potions, elixirs, flasks and food for the evening. Waiting 8 hours for the best hour skips a whole round, which sells about 14 of 40, to win about 1 more.
- **Still open:** weekdays against weekends, and whether this holds after the holidays. That takes two more weeks.

### 9. Deal sniping
- **How:** the site's deals: listings 3σ and 25% under a proven regular price, and since 23 December greens that only the levels around them can price.
- **Which ones: count the ticks (added 2026-12-23).** The player shops with two checks of their own: the same suffix a level down and a level up, and the others for sale, always under our average too. We tried them on every new cheapest listing of 2,602 Alliance greens, 17 to 22 December: 29,431 that we could hold against 3 or more sales. *Real* means 30% or more left after the cut.

  | Greens at a deal price, cheap against | Real | Lose money | Made per gold spent |
  |---|---|---|---|
  | their usual price only | 31% | 44% | +9% |
  | that and one of the two | 52% | 32% | +43% |
  | all three | 91% | 6% | +120% |
  | the levels, for greens we couldn't price before | 78% | 14% | +78% |

  - **Alone the two are weak.** 30% or more under the levels around it was real 49% of the time, under the next one for sale 24%. And when its own usual price didn't agree, 2% and 1%. So the player's condition makes them work.
  - **Two for sale is enough** for the second check. It counted for as much as with three.
  - **How careful:** a green nobody could price counts as worth three quarters of the cheaper level at most, and never more than 60% of what it's listed at. What looks cheapest is what we're most wrong about.
- **What it can't tell:** it's five days on paper, against what the middle one sold for, as if each listing had been ours to buy in the hour it showed up.
- **Stop-loss:** as in strategy 1.

### 10. Disenchant floor
- **How:** buy greens under the value of their dust and essence. Greater Eternal Essence is 3g 32s, Illusion Dust 18.7s, Large Brilliant Shard 2g.
- **Needs:** an enchanter, and Forever's real disenchant yields, counted over 50 items.

### 11. Raid-night and patch speculation
- **How:** stock consumables before weekly demand peaks or announced changes.
- **Needs:** 3+ weeks of hourly prices to see the weekly cycle. Watch new Forever items (Heavy Thorium Bar, Elixir of the Owl, Waylaid Crates) for swings.
- **Flasks, first look (2026-12-21):** they do cost more at raid time, 2 to 7% over the day's median from 8 pm to midnight Eastern, but the 5% cut eats most of that. Buying the cheapest 15% in the afternoon and selling at the cheapest that evening would have made, on average over nine flasks on Alliance: −16% on Thursday, +15% on Friday, −5% on Saturday, +7% on Sunday. Horde swung the same way. In all, about nothing. Experiment E4 tests it on paper. **Potions and elixirs swing more (2026-12-22):** their cheapest listing cost 17% and 18% more from 8 to 11 pm than that afternoon, against 11% for flasks. Buying the cheapest 15% of the 40 best-selling consumables from 1 to 6 pm and selling at the cheapest that evening made, after the cut, +11% on Friday, −4% on Saturday, +13% on Sunday and +2% on Monday (Horde: +12%, −5%, +18%, +2%). About 5 to 7% a day: E4 watches them too.

### 12–13. Skip for now
- **Vendor arbitrage:** the 200 best Alliance cases total 49 silver. Use the vendor price only as a safety net.
- **Bid sniping:** no bids in the data, and snapshots are up to an hour old.

### The daily routine: fast money (added 2026-12-22)
What the addon does with one button, since the bags of its only player filled up. Gold only grows while it moves, so the routine is built for speed, not for the highest price.

1. **List everything that has a check mark** (strategy 7 has the rule), and let the X's wait. A thing in the bag never sells. The share of armor auctions on Alliance that sold, by asking price against the usual price (1.36 million ended auctions, 17 to 22 December):

   | Asked | Sold | Gold per listing, usual price = 1 |
   |---|---|---|
   | 0.9 to 1× | 41% | 0.39 |
   | 1 to 1.1× | 31% | 0.32 |
   | 1.1 to 1.25× | 20% | 0.23 |
   | 1.25 to 1.5× | 15% | 0.20 |
   | 1.5 to 2× | 8% | 0.14 |

   Asking more brings in less per listing, before counting the deposit lost each time. Trade goods show the same shape (64% to 16%); for consumables the price matters less. But dear auctions often sit behind cheaper ones. With nobody cheaper, and at least 2 buyers a day for each one listed, 1.5× does better.
2. **24-hour auctions** (8 hours before 3.1). They cost three times the deposit, 8.6% of the resale price of the gear on the buy list against 2.9%, but they stay up while you're away: 6 in 10 sell instead of 4 in 10. Coming by twice a day is enough. At Blackwater, where deposits are five times as big, pick 8.
3. **Buy small and quick.** Sell chance 40% or more, one of a piece of gear, and at most half a day's sales or 4 bag slots of anything that stacks. That keeps 42 of the 49 lots on the list, and most of the profit. Since 3.9 (25 December) the addon looks through the auction house itself, too, by the same rule, and since 4.0 it stays on watch and rings when something comes in: that's E7 below.
4. **Stop at 40 things to sell.** With more than that, clicks go into relisting. In a simple simulation a higher limit made more gold, so raise it if you have the patience.
5. **Keep 3g** for deposits: about 10 pieces of gear for 24 hours. It sells before it buys, so most deposits are paid from all your gold. If that still isn't enough, the addon lists for 8 or 2 hours instead.
6. **To a vendor** goes what they pay 60% or more of the price it would go up for (since 3.8). When it would wait, or nobody else sells one, it's 60% of its worth (70% when enough sold last week to be sure, 50% when others sell one and under one sells a day), and for what stacks always 80% of that. Before 3.6 it was 30% for gear that sells less than once a day, and that was far too low when nobody else has one up. The addon marks it, and names it in chat when you open a vendor. Nothing goes there just because it came back.

**How sure is this?** The shares are measured; the rest is a model run on one morning's list. It says which way each rule pushes, not how much gold you'll make. The real test is E5 below, on [Your bags](#/bags).

### Undercut? Leave it up (added 2026-12-24)
Somebody asks 1 copper less than you. Do you take yours down and list it again? **No.** We followed every green put up at the Alliance auction house from 17 to 23 December, hour by hour, until it was gone.

- **It happens to most.** Of 76,370 greens that were the only one of their kind when they went up, 19% were undercut within 4 hours, 31% within 8, 43% within 12 and 62% within a day. Of 51,835 put up just under somebody else, 81% within a day: the ones you go under come back at you.
- **It costs you about a third of your chance, not all of it.** By when it happened, how many still sold before their day was over:

  | Undercut | Still sold | Nobody had undercut it by then |
  |---|---|---|
  | in the first 2 hours | 38% | 58% |
  | after 3 to 5 hours | 44% | 53% |
  | after 6 to 9 hours | 31% | 48% |
  | after 10 to 14 hours | 23% | 33% |

- **By how much hardly matters:** 30 to 45% still sold, whether it was by a copper or by half.
- **What sells slowly suffers more.** Of what sells once a day or more, 4 in 10 undercut ones still sold. Of what sells less often, 1 in 4 (and 1 in 2 of those nobody undercut).
- **Why not list it again, 1 copper lower?** The deposit is gone: 60% of what a vendor pays, for 24 hours. The new one has a full day again, but gets undercut like the first. Where a vendor pays 10% of its price, that leaves you about 3 to 4% less than waiting; where they pay 45%, 17 to 20% less. Where they pay next to nothing (3 to 5%) it's about even. It came out ahead, by 1 to 4%, only when we counted a day's wait as a tenth or a fifth of the price lost: too little for the clicks and the trip to the mailbox.
- **What stacks** we haven't counted. There the cheaper ones simply sell first, so what matters is how long that takes: the addon and [Your auctions](#/auctions) say so.
- **Where you see it:** the *Auctions* tab in the game, and [Your auctions](#/auctions) here, which looks again with every new hour of prices. Red is undercut.
- **How sure is this?** An auction that disappears before its time counts as sold, though some of them were taken down. The deposits are real, the rest is one week of one house.

### When not to post
- **Undercut wars:** Black Lotus has 206 auctions on 65 price levels within 3% of each other. Don't post when the units listed under our price exceed a day of sales.
- **Never post below** cost ÷ (1 − cut), except under a stop-loss.

### When to buy: the rule (added 2026-12-18)
The Addon page's shopping list applies this to every item listed under its usual price after the cut. It replaces "3σ and 25% under", which said nothing about fees or demand.

1. **It sells.** Of the auctions like it that ended while fairly priced (0.9–1.1× the regular price) over two weeks, at least **20%** were bought; a stack counts for the share of its units bought (since 2026-12-21: before, only stacks bought whole counted). Thin items lean on similar ones: gear with a random suffix (nearly always greens) on the same suffix stats, slot, armor or weapon type and 10-level bracket; other gear, which is just the item, on the same slot, type, quality and bracket (blue leather chests at 40–49); then everything on its category. Each level is pulled toward the one above it, so five auctions can't make or break an item. At 20% per listing, three tries sell half the time; under it, most of what you buy ends at a vendor after eating deposits.
2. **It pays.** Expected net per unit = resale × (1 − cut) × P(sold within 3 listings) − deposit × (expected unsold listings) + vendor × P(never sold). Buy only where that beats the price by **30%**, and only lots worth **25 silver** or more (the page lets you change both; until 2026-12-19 they were 15% and 10s). From the live Alliance list that day: lots returning 15% to 30% tied up half the gold for under a quarter of the profit, and a resale price 10% lower than expected eats most of a 15% margin; lots under 25s were 44% of the clicks for 15% of the profit. The resale price is the usual (median) sale price (5+ sales a week) or a backed regular price, but never above the cheapest listing left once the lot is bought, and for gear with under 5 sales never over **1.5×** the median of similar gear (3+ priced, or both levels around a green, else the price is *unproven*). Since 2026-12-23 such a green also never counts on more than the middle of what the same suffix goes for a level down and a level up. By their own price 40% of those on the list were real bargains and 42% lost money; with that cap it's 66% and 17%. Buying out a whole market of 3+ auctions resells at most at its dearest ask: that's strategy 6, a reset, and needs a human call.
3. **Best first.** Lots go by expected profit ÷ (their share of the budget + their share of the bag space). With only gold short, that's the best return on cost; with only bags short, the most profit per slot. A lot is at most **a quarter** of a week's sales, gear one at a time, and it's bought whole or not at all.

**Three markets, never mixed.** Alliance, Horde and Blackwater each have their own buyers, so every number above is one house's: an Alliance buy is judged by Alliance sales, even when Horde wants the item more. Alliance and Horde can't trade. Blackwater, which both reach, is only for arbitrage (strategy 4, E3): the shopping list's **Sell on** runs the same rule with Blackwater's price, demand, 15% cut and deposits.

**A percentage or an amount? Both, because the costs come in both kinds.** The cut is a share of the sale price. The deposit is a share of the *vendor* price, per listing, whatever you paid, so it weighs most on cheap gear that might not sell. Each lot also costs a buy click and a post click. The 15% is the cushion for prices that move and estimates that miss: a regular price is a median of the cheapest listings, and sales are inferred from snapshots. The 10 silver keeps tiny lots from eating clicks.

**Deposits are big here.** Classic's rates are 5%, 20% and 60% of the vendor price for 2, 8 and 24 hours at a faction house, and 75%, 150% and 300% at Blackwater; the addon shows Forever's real one before every post. On gear selling near vendor price, a failed 24-hour listing costs over half the vendor price. Fairly priced auctions that sold did so in 2–3 hours on average (one day of data), so **8-hour auctions for gear** may keep most of the sales for a third of the risk. Test it: post half a batch at 8 hours and half at 24.

**What the first day says about suffixes.** On Alliance every suffix sells about the same share of its fairly priced auctions, 34% to 43%, from *of the Bandit* to *of Spirit*. The market already prices the unpopular ones lower, so demand shows in price and volume more than in whether a fair listing sells: *of the Bandit* sold about 2,050 a day, *of Concentration* about 50. That's why the rule prices each item by its own sales and leans on suffix-and-slot groups only for the sell chance. A suffix that "doesn't sell" fails test 1 for the slots where it doesn't; the [Greens by suffix](#/sellers?view=suffix) tab shows where.

## 3. The experiment program

Run E1 to E3 on **one bank character that holds only experiment gold.** Start it with exactly 250g. E4 is on paper. E5, E6 and E7 run on the character you play: the addon keeps E6's gold and things apart by itself.

### E1. Gap flip (150g, 7 days)
- **Hypothesis:** cheap units under a wall can be relisted just under the wall and sell within 24 hours, for 10% or more net.
- **Items:** Alliance trade goods and consumables with 300+ units and 20+ auctions listed, not sold by vendors. Up to 15 items a session, 25g an item.
- **Wall W:** the lowest price at which the units listed at or under it reach 20% of all units listed.
- **Buy:** every unit priced at or under **W × 0.95 ÷ 1.12**, if those units are under 15% of all units.
- **Sell:** post at **(cheapest remaining price − 1c)**, never above W − 1c, for 24 hours. Post half of each lot in the morning and half in the evening (this feeds strategy 8).
- **Stop-loss:** the 48 and 72 hour rule from strategy 1. End the experiment at −30g.

### E2. Ride the reset (40g, 5 days)
- **Hypothesis:** a reset price holds long enough to sell cheap stock from another house at twice its cost or more.
- **Items:** Bronze Bar and Copper Bar now; later any item the reset monitor flags.
- **Buy:** on Blackwater, units at or under **(Alliance floor × 0.95) ÷ 2**. Today: Bronze up to 5s, Copper up to 3s.
- **Sell:** on Alliance at floor − 1c, 100 units at a time, 12 hours.
- **Stop-loss:** floor under twice our cost: post all of it 1c under. Floor under cost ÷ 0.95: hold up to 7 days, then sell.
- **Also record, with no gold at risk:** the hourly floor and units listed for Bronze Bar, Copper Bar, Copper Ore, Gold Bar and Steel Bar until each is back within 1.5 times its old price.

### E3. Blackwater export (60g, 7 days)
- **Hypothesis:** Blackwater buyers pay a premium that clears the 15% cut.
- **Items:** Hi-Explosive Bomb, Major Healing Potion, Heavy Thorium Bar, Greater Arcane Elixir, Major Mana Potion, Moonberry Juice.
- **Buy:** at the Alliance floor, if **Blackwater's cheapest × 0.85 ≥ 1.25 × cost**. At most 40 units, or a quarter of Blackwater's sales that day, whichever is less.
- **Sell:** Blackwater's cheapest − 1c, 24 hours. Carry it on the same trip as E2.
- **Stop-loss:** two expiries, then sell at the Alliance floor. End at −15g.

### E4. Raid-night flasks (on paper, to 28 December)
- **Hypothesis:** on raid nights flasks cost enough more from 8 to 11 pm Eastern than in the afternoon to pay for the 5% cut and the odd one that doesn't sell.
- **Items:** Supreme Power, Distilled Wisdom, the Titans (17 to 18g each, 330 to 510 sold a day on Alliance), Natural Aggression, Precision, Accuracy and Swiftness (34 to 48g, 60 to 170 a day). Not Chromatic Resistance or Petrification: both lost a third to a half of their price in four days.
- **Paper trade, every day:** buy at the average of the cheapest 15% between noon and 6 pm, sell at the cheapest between 8 and 11 pm the same day, after the cut. The site's hourly history has every number, so no gold is at risk.
- **Same day only:** holding one overnight is another bet. From Thursday to Monday the three classic ones fell 8 to 12%, and the four new Natural ones rose 7 to 19%.
- **Go live if** the evenings to the 28th average +10% or more, Tuesday and Wednesday included: the first two after a weekly reset we'll see. Then one of each to start (about 210g for the seven).
- **Also watch:** Alliance to Blackwater. A Supreme Power bought at 17g 44s nets 20g 20s there after the 15% cut (+16%), and about 40 sell there a day. It takes the trip, and a 24-hour deposit of about 1g 50s is lost when one doesn't sell.

### E5. Fast money with addon 3.2 (live, 22 to 29 December)
- **Question:** does the player's price rule sell in the game the way it does on paper, and does your gold grow?
- **Your part, about twice a day, at any time:** empty the mailbox, press the button until it says *All done*, and sell what it marks *to a vendor* to one. Let the X's wait. No room for your mail? At your bank one click puts them away (since 24 December, addon 3.7), and Itemdex tells you when they sell. You don't agree with a price? Type your own and list it, rather than keep it in your bags. Prices you set yourself, and X's you post anyway, are counted apart, so we'll see who prices better, you or Itemdex. Auctions of 8 or 2 hours are counted apart, too.
- **It keeps its own notes.** The addon writes down every auction: its price, the usual price and the average, how many others were up and at what, how fast it sells, how often it came back, since when you had it, what it cost you, and what became of it. And, since 3.3, what you're worth, by the hour: your gold, and about what your things would bring. [Your bags](#/bags) sets it against what we expect, and **Copy results** copies it for our chat.
- **The buying changed a little on 23 December:** the list knows two more ways to see that a green is cheap (strategy 9). How it sells didn't change, and that's what this experiment measures.
- **It started over with 3.2.** What went up with 3.1's prices counts as *before*. What we expect was written down on 22 December, before the first auction with the new rule:

  | Price | Sold, of the auctions that ended | What sold went at (usual price = 100%) |
  |---|---|---|
  | 1 copper under the cheapest | 65% | 96% |
  | Half more: the others want even more | 61% | 150% |
  | Half more: nobody else sells one | 45% | 150% |
  | Usual price: nobody else, but it came back | 63% | 100% |
  | Things that stack | 83% | 100% |
  | All gear together | 60% | 110% |

  What sells is gone after 7 hours on average. Of the gear, 1 in 4 is an X at first; 52% is sold after a day, 76% after two. What Itemdex bought makes at least 30% on what it cost.
- **On 24 December version 3.6 changed what it asks for what nobody else sells,** because you kept raising those by hand. They count as kinds of their own from then on. What we expect, written down before the first one went up:

  | Price since 3.6 | Sold, of the auctions that ended | What sold went at (what it's worth = 100%) |
  |---|---|---|
  | Double: nobody else sells one, up to level 40 | 35% | 200% |
  | Half more: nobody else sells one, over level 40 | 32% | 150% |
  | Double or half more: the others want even more | 24% | 175% |
  | What it's worth: nobody else, but it came back | 60% | 100% |

  So expect more of those to come back, and more gold from the ones that don't. The price under others stays 1 copper under the cheapest, with the forecast above.
- **On 25 December version 3.8 let go of a kind of X:** a vendor pays nearly the average, but the cheapest one costs more than that (strategy 7). Those count as a kind of their own, too. What we expect, written down before the first one went up: **47%** sell within their day, at **107%** of the usual price. And a few more go up under others because of the 5% leeway: those count with the rest, where we expect the same as before.
- **How we'll judge it,** on the 29th:
  - **As we thought:** the share sold is as close to the forecast as luck allows, about 10 points either way with 100 auctions and 7 with 200. The paper test holds, and the prices stay.
  - **More sold than that:** we could ask more. Next week a higher line for an X.
  - **Less sold than that:** we look at which kind of price missed, and lower that one.
  - **Your gold** has the last word. If it doesn't grow while the auctions sell as expected, the buying is wrong, not the selling.
- **Stop early** if 22 or fewer of the first 50 have sold: luck alone rarely does that. Then we look at once, not on the 29th.
- **What it can't tell:** small steps. Asking 5% more or less changes the gold per item by about 1%, and no week of one player's auctions can show that. So everything follows one rule, instead of half of it trying another.
- **Look in** around the 26th, then on the 29th.

### E6. Corner a suffix (10g, from 23 December, off until you switch it on)
- **Question:** your idea. Buy every cheap green of one suffix, put them all up for more. Does it make gold?
- **It's apart from everything else.** It has a switch of its own (Itemdex Sync, *Options*, **Corner a suffix**, or the [Corner](#/lab?tab=corner) page), a tab of its own in the game, 10g of its own and books of its own. The buy list, the prices on your Sell tab and E5 don't see its things, and it doesn't see theirs.
- **What you corner:** one suffix, one armor type, ten levels, every slot. Say, *of the Owl*, cloth, levels 20 to 29: what one kind of player looks through. Itemdex picks it: at least 5 are up under their usual price, 10g can buy them all, and one begun two days ago would have made gold. Two players get different ones.
- **Usual price** here is what greens like it really sold for in the last four days: the same suffix, armor type and slot, the nearer in level the more it counts. It's fixed on the day you get the suffix, so your own sales can't push it up.
- **Buy** everything under its usual price, the furthest under first, for 48 hours from your first buy. It never buys with more than 10g. When something sells, it buys on.
- **Sell** for 24 hours at double. What comes back goes up for half more than usual, and after that for the usual price. Somebody asks less than that? Then yours goes 1 copper under theirs, but never under the usual price.
- **Over** when it buys no more and all is sold, or after 5 days. What's left goes to your Sell tab. The next one comes by itself while the switch is on.
- **Your part, twice a day or more, for two days:** empty the mailbox, open the Corner tab, press the button until it has nothing left to do. Leave the tab open if you like: it looks every minute, and you hear it when a cheap one comes in. While you're away, Itemdex Sync looks every hour and tells you.
- **Camping pays here,** as you thought: the same 10g buys again sooner. Of the ten best on paper, one made 5g with one look a day, 9g with two, 12g with four and 20g with one every hour of the day. It takes that many more clicks, so per click it's about the same.
- **What we expect,** written down before the first one:

  | It asks | Sold, of the auctions that ended |
  |---|---|
  | Double the usual price | 38% |
  | Half more: it came back once | 41% |
  | The usual price, from then on | 48% |

  Over four days, looking in twice a day, it pays some 22 to 25g for greens, with never more than 10g at a time, and makes about half more than that: 10g or a little more. That's some 70 clicks, about 20 silver each. Fast money makes about twice as much per click.
- **Where that's from:** replays on real prices, 47,563 Alliance greens from 17 to 23 December. Any shelf at random *lost* 16% of its gold. The ten Itemdex likes best made 45%, the three best 62%, and even of those about 1 in 8 lost gold. The page shows three quarters of what a replay promises, because that's how much came true. One slot instead of all of them did worse, and so did asking the usual price right away.
- **How we'll judge it,** after three corners, or on 2 January:
  - **A quarter more than it paid, or better:** it works, and it stays.
  - **Less than it paid:** it doesn't, and it goes.
  - **In between:** it makes a little. Then it's for fun, as Fast money makes more for the same clicks.
- **It can't lose more than its 10g,** listing fees aside, however many you begin: what one corner lost makes the next one's purse smaller, and what one made doesn't make it bigger.
- **What could go wrong:** somebody else goes 1 copper under your double; sellers see the high prices and bring more; and it's only five days of prices. One corner is mostly luck, so don't judge by the first.
- **Send back:** **Copy results** on the [Corner](#/lab?tab=corner) page, when one is over.

### E7. The live search and its alarm (from 25 December)
- **Question:** the website's list is up to an hour old. Does the addon find more to buy when it looks through the auction house itself, and does that sell as well?
- **Why:** bargains go fast. On the evening of 25 December 117 things worth buying were up at the two PvP houses, in three hours of prices. By how long each had been up, about 3 new ones come up every minute at each house, and 5 in 6 of them are gone five minutes later. A list loses things from the minute it's made, and what came up since isn't on it.
- **How it works:** while the Buy tab is open, and once the list is looked up, it goes through all weapons and armor that are up, a page at a time, the cheapest first and the levels with the most to gain before the others. What may be worth it gets a closer look at its auctions, and what is goes on the list, marked *found live*. Since 4.0 (26 December) it then stays **on watch**: round after round, about one a minute. What comes in goes on top of the list, the alarm sounds, and your next press buys it. The rest of the list (cloth, recipes, pets) gets a look every three minutes, and rings, too.
- **What it rings for:** with nothing to sell, what leaves you 25 silver or more. The more you have to sell already, the pickier it gets, up to 2 gold at your limit of 40.
- **Does it overload the auction house? No.** The game lets each player ask it only so much a minute, and who asks more waits longer for answers. Players put that at about 100 searches a minute. The watch takes 60 at most, and fewer as soon as the answers get slow. Your clicks and your own searches go first.
- **The same rule as the list's:** it sells at least 4 times in 10, leaves at least 30% and 25 silver after all fees, and it isn't one that would be an X. Only for what has a price we trust and buyers enough, about 1 in 7 of the weapons and armor that are up. Cloth, ore, potions and the like come with the list: bargains among those are rare.
- **Your part:** when you're done selling, leave the Buy tab open for as long as you like. It sounds? Press.
- **What we expect,** put right on 26 December, before the first results were in:
  - **The list has only a part of what's up,** and the live search finds the rest. How much the list has depends on its age:

    | The list is from | Still there of it |
    |---|---|
    | 5 minutes ago | 69% |
    | 10 minutes ago | 61% |
    | 20 minutes ago | 45% |
    | 30 minutes ago | 29% |
    | an hour ago | 10% |
    | 2 hours ago | 2% |
  - They **sell as often** as the gear from the list, and leave as much.
  - **An hour on watch in the evening:** the alarm rings about 20 times when you have nothing to sell, and about 5 times at your limit of 40. From 8 pm to 2 am Eastern nearly twice as much comes up as from 6 am to 2 pm.
  - **It pays to be quick:** 2 in 3 are still there after 20 seconds, 1 in 3 after a minute.
- **What was wrong before:** we wrote that 58% of a list is still there after an hour, and that about 20 new bargains come up in one. That was counted from hourly prices, which never show what comes and goes in between. Real lists lost far more: of the 64 things worth buying at 22:16 and 23:16 UTC on 25 December, 8 were still up an hour later.
- **Where that's from:** the 117 bargains above, with how long each had been up. (That's three hours of one evening, so take it as roughly right.) Nonstop rounds find more than twice as many as the look every 5 minutes that 3.9 took. And we let it loose on a copy of the whole auction house, with 23,925 kinds of weapons and armor, in our stand-in for the game. It found all 106 bargains that the website's rule finds in there, and nothing else, with 56 pages and 154 closer looks in about three minutes. (In that copy everything sells 1 time in 2, so there's more to look at than in the real one. That took 49 pages and 39 closer looks to go through on 25 December, and all 26 things on the website's list were among them.)
- **How we'll judge it,** once 30 of its finds have had their day, or on 4 January:
  - **At least half of the extra we expected, and it sells as well:** it stays as it is.
  - **They sell worse, by more than luck explains:** then what comes up cheap is cheap for a reason we don't see, and it has to get pickier.
  - **Less than half of that extra:** then it isn't worth the searching, and it only looks when you ask it to.
  - **It rings, but you get fewer than 1 in 4:** then others are quicker, and it should ring only for the best.
- **What could go wrong:** nobody has tried this in the real game yet. It may answer slower than we think, or show only part of what's up. Then the list works as before, and `/itemdex live` says how far it got, and how fast the auction house answers. And others can look live, too: the very best may be gone within seconds.
- **It can't lose more than the list does:** same rule, same 3g kept back. At 40 things to sell the button buys only what leaves you 2 gold or more.
- **Send back:** **Copy results** on [Your bags](#/bags). E7 is in there, under E5.

### What to log
One row per lot: experiment, item, house, buy time, units, total cost, post time, post price, duration, deposit, relists, end time, units sold, revenue after the cut, deposits lost, units unsold.
- **Profit** = revenue after cut − cost − lost deposits.
- Also: return on cost, profit per click, hours to sell.

### A logging method that can't drift
Since 3.3 (22 December) the addon does the first of these by itself, for all of a player's gold: its *Wealth* tab counts gold plus things, and what it bought counts at cost until it sells. By hand:
1. **Wallet check.** Each session, write down the bank character's gold. Profit so far = gold now + unsold stock at cost − 250g. Nothing can hide from this number.
2. **Lot ledger.** Until the addon logs by itself, copy each sale and expiry from the mailbox invoices into a sheet with the columns above. The two totals should agree.

## 4. What the tools must do

### The addon
Since 3.0 (22 December) most of this list is done: one button and one key run the whole routine, the addon knows what each thing cost, checks live prices, sells from every bag, logs by itself and says how old its data is. Since 3.2 its *Unsold* tab says where everything unsold is and since when, since 3.3 its *Wealth* tab what it all comes to, and since 3.6 its *Auctions* tab who went under you (number 6; one click takes one down, but see [why you mostly shouldn't](#/lab?tab=playbook&at=Undercut)). Since 3.9 it doesn't only check the live ladder (number 3) but looks for bargains of its own (E7). The list, as it was first written:

1. **Post targets from the plan.** Each `Data.lua` entry carries `exp` ("E1"), `price` (post target), `floor` (never post below) and `note`. The addon posts at min(`price`, cheapest other − 1c), and not under `floor`.
2. **Know our cost.** Remember what each unit cost. Default `floor` = cost ÷ (1 − cut).
3. **Check the live ladder.** Hourly data is stale. Before buying, recompute the wall from the live search; skip with "wall moved" if the post target no longer clears cost by 12%.
4. **One "Next" button, bound to a key.** It runs the plan in order: buy, confirm, next item. One press per action, as Blizzard requires. Show the total first: "E1: 9 items, 87g, expected +11g, about 30 presses."
5. **Sell from all bags at once,** only items in the plan, grouped by experiment.
6. **My auctions tab.** Mark those undercut or past a stop-loss; *Cancel next* is one click each.
7. **Log by itself** to saved variables: every buy and post (time, item, units, price, deposit, experiment), and every mailbox invoice (sold, expired, cut) when the mailbox opens.
8. **Show the data's age** in large type, and warn past 2 hours.

Per experiment:
- **E1:** load list → *Next* until done (2 presses per commodity) → *Post plan* (1 press per stack).
- **E2 and E3:** two plans, "buy here" and "post there". The addon shows the one matching the house you're standing in.

### The site (Lab section)
- **Gap-flip finder** (E1): per house and item: wall, units and cost under the buy line, post price, net margin, estimated daily sales, clicks. Exports the plan with post targets.
- **Reset monitor** (E2, strategy 6): flags a floor jump of 2.5 times or more with half the units gone; charts how long each reset lasts; lists the other houses' prices and the ride margin.
- **House spread table** (E3): Alliance, Horde and Blackwater floors side by side, net of the destination's cut, with the destination's sales and depth.
- **Sell-through curves** (strategies 7 and 8): share sold by price bucket, category and listing hour.
- **Suffix league** (strategy 5): units sold and median price by suffix, slot and level bracket, against the base item's cheapest suffix.
- **Ledger:** upload the addon's log, kept in the browser: profit per experiment, per item and per click, next to the wallet check.
- **Fix the sale average.** One buyer sweeping a market drags it down (Bronze Bar shows 3s against a 20s floor) and the addon then prices from it. Leave out hours where over half the units vanish, or use a median.
- Everything built on Blizzard's data stays inside the 30-day limit. Our own trade log is ours.

## 5. Open questions

| Question | What answers it |
|---|---|
| What are deposits in Forever, and are they returned on a sale? | Post one item on each house; the addon logs the deposit |
| Is the vendor price in the item data right for Forever? | Vendor one Eidolon Talisman (listed 2g 71s, data says 2g 88s) |
| Which professions and level does the operator have? Is an alt parked at a Blackwater auctioneer practical? | The operator |
| Are Classic recipes and transmute cooldowns unchanged? | Check in game before strategy 3 |
| How much of "estimated sold" is real? | First-seen and sold-or-not data; 1 week |
| How long does a reset hold, and does demand survive it? | E2's record of the Bronze and Copper reset; 3 to 7 days |
| Which suffixes sell, by slot and level? | 1 to 2 weeks of gear sales |
| Do hour and weekday change sell-through? | 2 weeks of first-seen data |
| Which items do vendors sell (price ceilings)? | A hand-made list, starting with Rune Thread, Coal and vials |
