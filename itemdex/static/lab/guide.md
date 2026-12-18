# Guide: running an experiment

The AI does the thinking: what to buy, at what price, and where to sell it. You do the clicking: every buy and every post in game is one click by you, as Blizzard's rules require. This page shows how a session runs, how to keep score, and what to try first.

## Before the first experiment

1. **Make a bank character** that holds only experiment gold: 250g to start, as the playbook suggests. Its gold is the score; nothing else touches it.
2. **Install the addon:** follow the three steps on the [Addon page](#/addon). `HOW-TO.txt` in the zip explains every button.
3. **Do a first session with 1g at risk.** See *First session* below.

## How a session runs

1. **On the site, before you log in:**
   - Read the experiment in the [playbook](#/lab?tab=playbook), and check the numbers behind it: [best sellers](#/lab?tab=top), [price & speed](#/lab?tab=price).
   - Make the plan:
     - for E1, the [E1 Gap flips](#/lab?tab=flips) tab: pick items, set the budget, and download the plan;
     - for other buys, the [Addon page](#/addon): pick the house, tick what to buy, set the budget, and download.

     Either way you get `Data.lua`.
   - Save `Data.lua` in the Itemdex addon folder, named exactly `Data.lua` and replacing the old one.
2. **In game:**
   - Type `/reload` and open the auction house. The Itemdex window opens next to it and searches by itself ("scanning 4/12…").
   - **Buying** (Buy tab): the line under the list says what the next click does, like "Next: buy 3 x Runecloth at 1g 18s each = 3g 54s". Click **Buy**. For stackable goods the button then turns into **Confirm 3g 54s**: click it to pay. **Skip** leaves one out.
   - **Selling** (Sell tab, where the window opens once nothing is left to buy): ticked lines get posted, one **Post** click each. If the game asks you to confirm a post (before the weekly maintenance), the button says **Confirm post**.
   - Click **Save** when you're done. It's a `/reload`, which is when the game saves the addon's record of what you spent.
3. **After the session, log it** (next section).

Snapshots are up to an hour old, so the site's prices are a guide. The addon checks the live auction house before each purchase and never pays more than the plan's price. When posting, it follows the live price under the plan's, but never under what you paid.

## Selling what's in your bags

Your bags are the cheapest test of all: nothing is bought, so the only gold at risk is deposits. To see them priced first, on all three houses, open [Your bags](#/bags) after a `/reload`.

**The strategy: sell above the normal price, never below it, and let time do the rest.**
- **Others list it above its average:** post 1c under the cheapest of them. You're first in line for the next buyer, and still above average.
- **Others list it at or near its average** (within 10%): don't post. Undercutting them means selling at average or less. Wait: cheap listings sell first, then scan again.
- **Nobody lists it:** post at 150% of its average. With no competition, the first buyer pays your price.
- **Gear with a random suffix and no price history of its own:** compare it with similar gear, meaning the same suffix stats (not just the same name: "of the Eagle" comes in six sizes), slot, armor or weapon type (cloth never counts for leather) and quality, within 3 required levels. Their average stands in for its own, and their cheapest listing is a competitor like any other.
- **Never under what a vendor pays.**

The first hour of tracking agrees in direction: most auctions at or under the regular price sold before they ended, and under half of those above it did. That's one hour of data. Your sales will show whether selling above average pays for the slower sales.

**Steps**
1. On the [Addon page](#/addon), pick your auction house and click **Download Data.lua for selling** (step 2 at the top). Save it as `Data.lua` in the Itemdex folder, just before you play: similar gear's listings count for 12 hours.
2. In game, type `/reload`, then `/itemdex gear on` once, so weapons and armor are ticked too. Untick anything you want to keep.
3. Open the auction house. The Sell tab shows each item's price, or why it won't post. **Hover a line** to see what it was compared with: its own listings, its other suffixes and similar gear.
4. Click **Post** for each line, and **Confirm post** if the game asks. **Skip** what you'd rather keep. Ticked lines the addon held back come last as **Post anyway**, with a suggested price: post them or Skip them, your call.
5. Click **Save** when you're done.
6. A day later, unsold auctions come back by mail, without their deposits. Get a fresh `Data.lua` and run it again: the addon re-prices them against the new market.

**Send back:** a screenshot of the Sell tab after its scan, one hover tooltip, and after a day, what sold (the mailbox invoices) and what came back.

**Cautions**
- **Price history is thin.** The PvP auction houses have been tracked since 17 December, so many gear lines will say "no average price yet, for it or anything similar". Those stay in your bags; waiting costs nothing.
- **Deposits.** Each post costs a deposit, shown on the line before you click. You get it back only if it sells.
- **Similar gear comes from the website,** whose snapshot is up to an hour old when you download. The addon checks the same item's live listings before posting, but not similar gear's.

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

The addon has never run in game, so the first session only checks that it works. *Selling what's in your bags* (above) tests the Sell tab with nothing bought. To test buying too: on the [E1 Gap flips](#/lab?tab=flips) tab, set the budget to **1** and download the plan. It buys a few cheap units and has a sell plan for each, so one file tries every step. If the E1 list is empty, use the [Addon page](#/addon)'s shopping list instead: **Tick all**, set the budget to 1, and download with the list (step 4 then posts by the usual rules, without a plan's note).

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
