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

The addon has never run in game, so the first session only checks that it works. On the [E1 Gap flips](#/lab?tab=flips) tab, set the budget to **1** and download the plan. It buys a few cheap units and has a sell plan for each, so one file tries every step. If the E1 list is empty, use the [Addon page](#/addon) with a budget of 1 instead (step 4 then posts by the usual rules, without a plan's note).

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
