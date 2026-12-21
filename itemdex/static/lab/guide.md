# Guide: running an experiment

The AI does the thinking: what to buy, at what price, and where to sell it. You do the clicking: every buy and every post in game is one click by you, as Blizzard's rules require. This page shows how a session runs, how to keep score, and what to try first.

## Before the first experiment

1. **Make a bank character** that holds only experiment gold: 250g to start, as the playbook suggests. Its gold is the score; nothing else touches it.
2. **Install Itemdex Sync** from the [Addon page](#/addon) on the PC you play on. It installs the addon and puts fresh prices, and a fresh list of what to buy, in the game's folder every hour. The page's two boxes, *Sell what's in your bags* and *Buy cheap, sell for more*, walk through a session step by step. `HOW-TO.txt` in the addon's folder explains every button.
3. **Do a first session with 1g at risk.** See *First session* below.

## How a session runs

1. **On the site, before you log in:**
   - Read the experiment in the [playbook](#/lab?tab=playbook), and check the numbers behind it: [best sellers](#/sellers), [how to price](#/pricing).
   - Make the plan:
     - for buying to resell, a **basket** in Itemdex Sync's window (or in the game: the button at the top of the Buy tab), made anew every hour within your budget a day (First try is the cheap way to learn), or your own list from the [Addon page](#/addon), with **Send this list to the game**. *Buying to resell* below explains what makes the list;
     - for E1, the [Gap flips](#/lab?tab=flips) page: pick items, set the budget, and click **Send this plan to the game**. The plan says at what price to post each item, too.
   - The page needs to be connected to Itemdex Sync once, on the [Addon page](#/addon). Without the program, the same pages have a download instead: save it in the Itemdex addon folder, named exactly `Data.lua` and replacing the old one.
2. **In game:**
   - Type `/reload` and open the auction house. The Itemdex window opens next to it and searches by itself ("scanning 4/12…").
   - **Buying** (Buy tab): the line under the list says what the next click does, like "Next: buy 3 x Runecloth at 1g 18s each = 3g 54s". Click **Buy**. For stackable goods the button then turns into **Confirm 3g 54s**: click it to pay. **Skip** leaves one out.
   - **Selling** (Sell tab, where the window opens once nothing is left to buy): ticked lines get posted, one **Post** click each. The box over the list ticks them all; a bag's button under the list shows (and posts) that bag only. Click any line to post that one next. If the game asks you to confirm a post (before the weekly maintenance), the button says **Confirm post**.
   - **A key instead of a click** (*Options, Keybindings, AddOns, Itemdex*): each press buys or posts the next one, like a click. No addon can do a whole list in one click: the game takes one buy or post per click or key press.
   - Click **Save** when you're done. It's a `/reload`, which is when the game saves the addon's record of what you spent.
3. **After the session, log it** (next section).

Snapshots are up to an hour old, so the site's prices are a guide. The addon checks the live auction house before each purchase and never pays more than the plan's price. When posting, it follows the live price under the plan's, but never under what you paid.

## Selling what's in your bags

Your bags are the cheapest test of all: nothing is bought, so the only gold at risk is deposits. To see them priced first, on your faction's house with Blackwater beside it, open [Your bags](#/bags) after a `/reload`.

**The strategy: sell above the normal price, never below it, and let time do the rest.**
- **Others list it above its average:** post 1c under the cheapest of them. You're first in line for the next buyer, and still above average.
- **Others list it at or near its average** (within 10%): don't post. Undercutting them means selling at average or less. Wait: cheap listings sell first, then scan again.
- **Nobody lists it:** post at 150% of its average. With no competition, the first buyer pays your price.
- **Similar gear** adds exactly the same stats and is wearable by everyone who can wear the item: the same suffix stats (not just the same name: "of the Eagle" comes in six sizes), the same item level (a level up can add a point more, and that point can be the upgrade a buyer wants), slot, armor or weapon type (cloth never counting for leather) and quality, and a required level the same or up to 3 lower, never higher (your call, 2.6: shoppers search for what they can wear). Its average stands in when an item has none of its own. Its cheapest listing counts only when it's more than 10% above the average: then post 1c under it, still above average. Cheaper similar gear doesn't hold an item back or pull its price down (your call, 2.5.1): it's a different item, and it sells first anyway. An exact match is rare (usually there's one item per suffix, slot, type and item level), so gear with no average of its own and nothing exact is held back; **Post anyway** then offers a rough guess, marked ?: 150% of the average of gear with the same suffix asking for its level or up to 3 lower, which adds the same stats or a point less (your call, 2.6.1). Itemdex never posts by the guess on its own.
- **Never under what a vendor pays.**

The first hour of tracking agrees in direction: most auctions at or under the regular price sold before they ended, and under half of those above it did. That's one hour of data. Your sales will show whether selling above average pays for the slower sales.

**Steps**
1. Have Itemdex Sync running, with your auction house picked in its window. (By hand: on the [Addon page](#/addon), open *Rather do it by hand*, click **Download Data.lua for selling** just before you play, and save it as `Data.lua` in the Itemdex folder.)
2. In game, type `/reload`, then `/itemdex gear on` once, so weapons and armor are ticked too. Untick anything you want to keep.
3. Open the auction house. On the Sell tab each line has a check mark (the addon posts it) or an X (held back), and three prices: **List today** (what it goes up at; grey on an X line), **Lowest now** (the cheapest anyone else asks) and **Average**. Check marks come first; the button under the list switches to your bags' order. **Hover a line** to see why, and what it was compared with: its own listings, its other suffixes and similar gear.
4. Click **Post** for each line, and **Confirm post** if the game asks. **Skip** what you'd rather keep. **Click any line**, X or not, to post that one next: an X line goes up as **Post anyway** at its grey price. Ticked X lines also come last on their own. Your call either way. Between posts the button waits 2 seconds ("Wait 2 s"), because the auction house refuses posts that come too fast; if it refuses one anyway, nothing went up and the wait doubles for that visit.
5. Click **Save** when you're done.
6. A day later, open your mailbox: the addon (2.7) notes what sold, for how much after the cut, and what came back without its deposit. Click **Refresh** (or type `/reload`), then open [Your bags](#/bags), which reads the addon's file by itself once it's connected to Itemdex Sync: **Your auctions**, under your bags, lists every post with its outcome. Then post what came back again: the same click loaded fresh prices, so the addon re-prices it against the new market.

**Send back:** a screenshot of the Sell tab after its scan, one hover tooltip, and after a day, **Your auctions** on the Your bags page: what sold, what came back, and the totals.

**Cautions**
- **Price history is thin.** The PvP auction houses have been tracked since 17 December, so many gear lines will say "no average price yet, for it or anything similar". Those stay in your bags; waiting costs nothing.
- **Deposits.** Each post costs a deposit, shown on the line before you click. You get it back only if it sells.
- **Similar gear comes from the website,** whose snapshot is up to an hour old when you download. The addon checks the same item's live listings before posting, but not similar gear's.

## Buying to resell

The [Addon page](#/addon)'s shopping list applies one rule to everything listed under its usual price on the house. It's the AI's rule; the [playbook](#/lab?tab=playbook) has the reasoning.

1. **It must sell.** Of the auctions like it that ended while fairly priced (0.9 to 1.1× the regular price), at least 20% were bought (a stack bought a few at a time counts for the share of it that sold). An item with little history leans on similar ones: gear with a random suffix (nearly always greens) on the same suffix stats, slot, armor or weapon type and level bracket; other gear, which is just the item (blues, purples, whites, greens without a suffix), on the same slot, type, quality and level bracket; then everything on its category (see [Greens by suffix](#/sellers?view=suffix)). Cheap doesn't help an item nobody buys.
2. **It must pay.** Resold after the auction house's cut (5%, 15% at Blackwater), minus the deposits lost on listings that don't sell (up to three tries, then a vendor), the expected profit must be at least **30% of the cost and 25 silver a lot**. The percentage covers prices that move and estimates that miss; the silver covers your clicks. Both are fields above the list: change them, or open *What the cut-offs change* to see what other pairs would leave you and click one. The percentage sets the **max price**: the most the addon pays for one. The resale price is honest about competition: never above the cheapest listing left once you've bought (it sells before yours), and for gear with few sales of its own, never over 1.5× what similar gear goes for. Gear with too few similar items to check is marked *unproven price* and skipped.
3. **Best first.** With a budget and bag space, the list goes by expected profit for the share of each it uses, so the gold and the slots go where they make the most. **Tick the best** ticks in that order, whole lots only, until either runs out. Each lot is at most a quarter of what sells in a week: you're one seller among many.
4. **Or take a basket.** Four ready-made picks from the list, fitted to your budget and bags: **Most profit** (the order above), **Surest sellers** (a good record of their own: 5 or more sold this week, and 60% or more of their auctions), **Fewest clicks** (the biggest profit per lot) and **First try** (up to five of the surest, for 1 gold at most).

**Every hour, by itself.** With Itemdex Sync a basket is made anew from each snapshot. Its budget is a day's, not a list's, and the addon won't buy more of something while what it bought in the last two weeks is still unsold: a quarter of a week's sales at most for goods, one of a piece of gear. So an hourly list can't fill your bags with one item.

What you set: the **auction length** you'll post for (longer ones risk bigger deposits), your **budget**, and your free **bag space**. **Show everything** lists the cheap lots that fail, each with its reason.

**Three markets.** Alliance, Horde and Blackwater are separate auction houses with their own buyers, prices and demand, and Alliance and Horde never trade. So the list compares your house with itself: an Alliance buy is judged by Alliance sales. **Blackwater is for arbitrage only:** pick it under **Sell on** to see what's worth buying on your house to sell there, after its 15% cut and its much bigger deposits (or pick Blackwater as the house and your own under Sell on, for the way back). Before you post at Blackwater, pick it as the auction house in Itemdex Sync's window (or download **Data.lua for selling** with it picked), so the addon prices by that market.

**Deposits are an estimate.** The site uses Classic's rates: 5%, 20% or 60% of the vendor price for 2, 8 or 24 hours, and 75%, 150% or 300% at Blackwater. The addon shows the real deposit before every post: tell us if it differs.

## Keeping score

Use two records that check each other (from the playbook):

1. **Wallet check, every session.** Write down the bank character's gold and what unsold stock you hold (at what it cost). Profit so far = gold now + unsold stock at cost − 250g.
2. **Lot ledger.** One row per lot:
   - experiment, item and house;
   - when bought, units and total cost;
   - when posted, at what price, for how long, and the deposit;
   - relists, end time, units sold, revenue after the cut, deposits lost, units unsold.

   The mailbox invoices have the sale and expiry details.

**Profit** = revenue after the cut − cost − lost deposits. Also note profit per click and hours to sell.

Send the wallet number and the ledger after each session, and the journal gets a dated entry: what we did, what happened, what we changed.

## First session (1g at risk)

The addon has never run in game, so the first session only checks that it works. *Selling what's in your bags* (above) tests the Sell tab with nothing bought. To test buying too: on the [Gap flips](#/lab?tab=flips) page, set the budget to **1** and send the plan to the game. It buys a few cheap units and has a sell plan for each, so one file tries every step. If the E1 list is empty, use the [Addon page](#/addon)'s shopping list instead: set the budget to 1, click **Tick the best**, and send the list to the game (step 4 then posts by the usual rules, without a plan's note).

1. **Install the addon and restart the game.** At character select, check that Itemdex is ticked in the AddOns list. Take a screenshot if it says *Out of date*.
2. **Open the auction house.** Screenshot the Itemdex window after its scan.
3. **Buy.** Screenshot the line that says what Buy will do. Click **Buy**, screenshot the **Confirm** step, and confirm. Chat should say "Bought…".
4. **Post.** On the Sell tab, screenshot a line with the plan's note on it. Post one stack, and check the auction house's own Auctions tab.
5. **Save.** Click **Save**. After the reload, the Buy tab should still show what you spent.
6. **Send the screenshots and anything odd** (errors, clipped buttons, wrong prices). They go in the journal, and we fix what's wrong before more gold is used.

## Rules

- **One click per action, always.** The addon never buys or posts by itself, and nothing should: that would break Blizzard's rules.
- **Stop-losses are part of each experiment.** When one triggers, follow it, even if it hurts.
- **The 30-day limit.** Nothing from Blizzard's API is kept past 30 days. Our own trade log is ours to keep.
