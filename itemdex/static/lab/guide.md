# Guide: running an experiment

The AI does the thinking: what to buy, at what price, and where to sell it. You do the clicking: every buy and every post in game is one click by you, as Blizzard's rules require. This page shows how a session runs, how to keep score, and what to try first.

## Before the first experiment

1. **Make a bank character** that holds only experiment gold: 250g to start, as the playbook suggests. Its gold is the score; nothing else touches it.
2. **Install Itemdex Sync** from the [Addon page](#/addon) on the PC you play on. It installs the addon and puts fresh prices, and a fresh list of what to buy, in the game's folder every hour. The page has the three steps of a session. `HOW-TO.txt` in the addon's folder explains every button.
3. **Do a first session with 1g at risk.** See *First session* below.

## How a session runs

1. **On the site, before you log in:**
   - Read the experiment in the [playbook](#/lab?tab=playbook), and check the numbers behind it: [best sellers](#/sellers), [how to price](#/pricing).
   - Make the plan:
     - for buying to resell, nothing: Itemdex Sync puts the automatic list in the game every hour (*Buying to resell* below). To pick yourself, make a list on the [Addon page](#/addon) and click **Send this list to the game**;
     - for E1, the [Gap flips](#/lab?tab=flips) page: pick items, set the budget, and click **Send this plan to the game**. The plan says at what price to post each item, too.
   - The page needs to be connected to Itemdex Sync once, on the [Addon page](#/addon). Without the program, the same pages have a download instead: save it in the Itemdex addon folder, named exactly `Data.lua` and replacing the old one.
2. **In game:** open the auction house and press the big button, or [your key for it](#/addon), one press per thing.
   - **It sells first.** What's ticked goes up, 1 copper under the cheapest; what would go for less than its average waits (an X). The box over the list ticks every line, a bag's button under it shows that bag only, and clicking a line starts there.
   - **Then it buys** down the list. The line over the button says what the next press does, like "Next: buy Gypsy Tunic of the Eagle for 1g 5s". Rather this one than that? Every line on the Buy tab has its own **Buy** button. A stack takes one press too, unless its final price is higher than the button said: then the button asks again, with the new price. **Skip** leaves one out.
   - **It keeps watch, with an alarm** (since 4.0). Leave the Buy tab open: about once a minute it goes through all weapons and armor at the auction house. When something cheap comes in, a battle horn sounds, and your next press buys it. The **Alarm** button has other sounds, or none.
   - **It keeps 3g back** for deposits, and stops buying once you have 40 things to sell. Both are buttons on the Buy tab.
   - No addon can do a whole list in one press: the game takes one buy or post per click or key press.
   - Click **Save** when you're done. It's a `/reload`, which is when the game saves what the addon noted.
3. **After the session, log it** (next section). For the experiment that runs now, E5 in the [playbook](#/lab?tab=playbook&at=E5), there's nothing to log: the addon notes every auction, and [Your bags](#/bags) shows how it goes.

Snapshots are up to an hour old, so the site's prices are a guide. The addon checks the live auction house before each purchase and never pays more than the plan's price. When posting, it follows the live price under the plan's, but never under what you paid.

## Selling what's in your bags

Your bags are the cheapest test of all: nothing is bought, so the only gold at risk is deposits. To see them priced first, on your faction's house with Blackwater beside it, open [Your bags](#/bags) after a `/reload`.

**The strategy: 1 copper under the cheapest, but never for less than it's worth.** That's your rule, and the addon's since 3.2 (22 December):
- **Someone else sells one?** First look at the cheapest of them. Does it cost the average or more? Then yours goes up, 1c under it. (A hair less is fine, too: up to 5%, when enough sold last week to know the average.)
- **It costs less than the average?** Then yours waits: an X. The average is what the middle one of last week's sales went for. Too few sold to say? Then it's 75% of what a green with a suffix is usually listed at, and 90% for anything else, with a ~ in front.
- **Nobody else sells one:** it's scarce. A green with a suffix goes up for double what it's worth, or half more when it's for over level 40, and everything else for half more. That's the most it ever asks. (Since 3.6: you kept raising those by hand, and you were right.)
- **Nobody else does, but yours came back unsold:** what it's worth.
- **It stacks** (cloth, ore, potions): the same, but it only waits under 90% of the average. Their cheapest sits a hair under the average most of the time, and still sells.
- **Less than you paid:** it waits 3 days at most, or until yours came back three times. Then gold now beats a full bag.
- **You know better?** Type your price in the box beside the big button (2g 50s, or 2.5), or press **+10%** and **-10%** (right-click: 50%). Nobody else sells one? Then Itemdex remembers your price for that item, and **Same for all** asks as much more for all of those. Don't leave a thing in your bags because its price looks low: raise it, and list it.
- `/itemdex patient on` brings the old way back, if you'd rather wait for more.
- **Similar gear** adds exactly the same stats and is wearable by everyone who can wear the item: the same suffix stats (not just the same name: "of the Eagle" comes in six sizes), the same item level (a level up can add a point more, and that point can be the upgrade a buyer wants), slot, armor or weapon type (cloth never counting for leather) and quality, and a required level the same or up to 3 lower, never higher (your call, 2.6: shoppers search for what they can wear). Its price stands in when an item has none of its own. The rest of this point is how `patient on` uses similar gear. Its cheapest listing counts only when it's more than 10% above the average: then post 1c under it, still above average. Cheaper similar gear doesn't hold an item back or pull its price down (your call, 2.5.1): it's a different item, and it sells first anyway. An exact match is rare (usually there's one item per suffix, slot, type and item level), so gear with no average of its own and nothing exact is held back; **Post anyway** then offers a rough guess, marked ?: 150% of the average of gear with the same suffix asking for its level or up to 3 lower, which adds the same stats or a point less (your call, 2.6.1). Itemdex never posts by the guess on its own.
- **To a vendor:** only when they pay 60% or more of the price it would go up for (since 3.8: before, it was of what it's worth, and you found X's that were wrong). When it would wait, or nobody else sells one, it's still 60% of what it's worth: 50% when others sell one and under one sells a day, 70% when enough sold last week to be sure. For what stacks it's always 80% of that. After fees, waiting and tries that fail, the auction house leaves you less. The line says *to a vendor*, and when you open one, the addon names them in chat.
- **Auctions last 24 hours,** so coming by about twice a day is enough.

**Steps**
1. Have Itemdex Sync running. It knows your auction house by your characters' side. (By hand: on the [Addon page](#/addon), open *Rather do it by hand*, click **Download Data.lua for selling** just before you play, and save it as `Data.lua` in the Itemdex folder.)
2. In game, once or twice a day, click **Refresh** in the Itemdex window (or type `/reload`). Your own gear starts unticked: tick what you want to sell, or type `/itemdex gear on` once.
3. Open the auction house. On the Sell tab each line has a check mark (it goes up) or an X (it waits), and three prices: **List today** (what it goes up at), **Lowest now** (the cheapest anyone else asks) and **Average** (what it sells for). Next to those, **Sold a day**: 0.5 is one every two days, a grey 0 none all week. Under its name: the item level. At its end: how long you've had it. The card under the list shows what's next, so you needn't hover over it. **Hover a line** to see why it has its price.
4. Press the button once per line. **Click any line**, X or not, to start there: after each post the light goes on to the next line below, and the page stays with you. **Skip** what you'd rather keep. No need to wait between posts: press on.
   - **Back from the mailbox?** What you took out is on top of the list, marked *new*. Point at any line, and it lights up in your bags; click a thing in your bags, and the list goes to its line.
   - **Sort it** with a click on a column's name: *Lowest now* puts what nobody else sells on top, *List today* the highest price. The **Sort** button has more: the X's, what you've had the longest, the highest item level, by suffix.
   - **Tidy** does it in your bags too: what's ready to sell together, then the X's, then what's for a vendor. Or everything by suffix, then type.
   - **Another price?** The row under the list: *1c under* the lowest, the *Average*, 10% less or more, or type your own.
   - **Never sell this one?** Right-click its line, and Itemdex leaves it alone. Your food, oils, runes and tools are on that list (*Don't touch*) already.
   - The **Auctions** tab shows what you have up. Red: somebody asks less than you. Leave those up: 4 in 10 still sell, and taking one down loses its deposit ([the numbers](#/lab?tab=playbook&at=Undercut)).
   - The **Unsold** tab lists everything that hasn't sold, wherever it is, the oldest first.
   - **No room for your mail?** Open your bank. The Itemdex window opens there, too: one click puts away what's left, the X's included. The green number on the **Bank** tab says how many of them sell by now, and one click at the bank takes those out.
   - The **Wealth** tab shows what you're worth, and how fast that grows.
5. Click **Save** when you're done.
6. Next time, open your mailbox first: the addon notes what sold, for how much after the cut, and what came back without its deposit. Click **Refresh** (or type `/reload`), then open [Your bags](#/bags), which reads the addon's file by itself once it's connected to Itemdex Sync: **What are you worth?** on top says whether you're getting rich, **Our experiment** how our prices do, and **What hasn't sold yet?** shows what's been sitting and for how long. [Your auctions](#/auctions) says who undercut you, with every new hour of prices, and lists every post with its outcome. Then post what came back again: the same click loaded fresh prices.

**Send back:** click **Copy results** on [Your bags](#/bags) and paste them in our chat, around 26 and 29 December.

**Cautions**
- **Price history is thin.** The PvP auction houses have been tracked since 17 December, so many gear lines will say "no average price yet, for it or anything similar". Those stay in your bags; waiting costs nothing.
- **Deposits.** Each post costs a deposit, shown on the line before you click. You get it back only if it sells.
- **Similar gear comes from the website,** whose snapshot is up to an hour old when you download. The addon checks the same item's live listings before posting, but not similar gear's.

## Buying to resell

**The game gets a list by itself: Fast money.** Every hour, up to 40 things that sell at least 4 times in 10 and pay at least 30% after all fees, a little of each: one of a piece of gear, and of cloth or ore no more than sells in half a day, or fits in 4 bag slots. The addon buys the most profit for your gold first, with all of it but the 3g it keeps, until you have 40 things to sell. The [Addon page](#/addon) shows what's on it now.

**And it looks for itself.** That list is up to an hour old, and most of what's cheap is gone within five minutes. So while its Buy tab is open, the addon goes through all weapons and armor at the auction house, round after round, by the same rule. What it finds goes on the list, and what comes in sounds the alarm. With that you needn't click **Refresh** every hour: once or twice a day is fine, as what things are worth changes slowly. Is it any good? That's [experiment E7](#/lab?tab=playbook&at=E7). `/itemdex live` in the game says how it's going.

**To pick yourself,** the same page has a shopping list, folded under *Rather pick what to buy yourself?* It applies one rule to everything listed under its usual price on the house. It's the AI's rule; the [playbook](#/lab?tab=playbook) has the reasoning.

1. **It must sell.** Of the auctions like it that ended while fairly priced (0.9 to 1.1× the regular price), at least 20% were bought (a stack bought a few at a time counts for the share of it that sold). An item with little history leans on similar ones: gear with a random suffix (nearly always greens) on the same suffix stats, slot, armor or weapon type and level bracket; other gear, which is just the item (blues, purples, whites, greens without a suffix), on the same slot, type, quality and level bracket; then everything on its category (see [Greens by suffix](#/sellers?view=suffix)). Cheap doesn't help an item nobody buys.
2. **It must pay.** Resold after the auction house's cut (5%, 15% at Blackwater), minus the deposits lost on listings that don't sell (up to three tries, then a vendor), the expected profit must be at least **30% of the cost and 25 silver a lot**. The percentage covers prices that move and estimates that miss; the silver covers your clicks. Both are fields above the list: change them, or open *What the cut-offs change* to see what other pairs would leave you and click one. The percentage sets the **max price**: the most the addon pays for one. The resale price is honest about competition: never above the cheapest listing left once you've bought (it sells before yours), and for gear with few sales of its own, never over 1.5× what similar gear goes for. A green with few sales never counts on more than the middle of what the same suffix goes for a level down and a level up, either. Gear with nothing to check it against is marked *unproven price* and skipped.
3. **Best first.** With a budget and bag space, the list goes by expected profit for the share of each it uses, so the gold and the slots go where they make the most. **Tick the best** ticks in that order, whole lots only, until either runs out. Each lot is at most a quarter of what sells in a week: you're one seller among many.
4. **Or take a basket.** Four ready-made picks from the list, fitted to your budget and bags: **Most profit** (the order above), **Surest sellers** (a good record of their own: 5 or more sold this week, and 60% or more of their auctions), **Fewest clicks** (the biggest profit per lot) and **First try** (up to five of the surest, for 1 gold at most).

**Is a green really cheap? Count the ticks.** [Deals](#/deals), the lists on the Addon page and every item's own page hold it against three things: its usual price, the same suffix a level down and a level up, and the others for sale. A tick means it's far under. With one tick 3 in 10 were real bargains in our test, with two half of them, and with all three 9 in 10. The first tick has to be there: cheaper than the others for sale, but not under its own usual price, was a real one 1 time in 100.

**Every hour, by itself.** Click **In the game, every hour** under a basket on the [Addon page](#/addon), and it takes the automatic list's place (Options in Itemdex Sync's window has the way back). It's made anew from each snapshot. Its budget is a day's, not a list's, and the addon won't buy more of something while what it bought in the last two weeks is still unsold: a quarter of a week's sales at most for goods, one of a piece of gear. So an hourly list can't fill your bags with one item.

What you set: the **auction length** you'll post for (longer ones risk bigger deposits), your **budget**, and your free **bag space**. **Show everything** lists the cheap lots that fail, each with its reason.

**Three markets.** Alliance, Horde and Blackwater are separate auction houses with their own buyers, prices and demand, and Alliance and Horde never trade. So the list compares your house with itself: an Alliance buy is judged by Alliance sales. **Blackwater is for arbitrage only:** pick it under **Sell on** to see what's worth buying on your house to sell there, after its 15% cut and its much bigger deposits (or pick Blackwater as the house and your own under Sell on, for the way back). Before you post at Blackwater, pick it under Options in Itemdex Sync's window (or download **Data.lua for selling** with it picked), so the addon prices by that market.

**Deposits are an estimate.** The site uses Classic's rates: 5%, 20% or 60% of the vendor price for 2, 8 or 24 hours, and 75%, 150% or 300% at Blackwater. The addon shows the real deposit before every post: tell us if it differs.

## Cornering a suffix

Your own idea, as an [experiment](#/lab?tab=playbook&at=E6) with 10g of its own: buy every cheap green of one suffix, and put them all up for double. Your buy list, your prices and the other experiment don't notice it.

1. **Switch it on:** in Itemdex Sync under **Options**, tick **Corner a suffix**. Or do it on the [Corner](#/lab?tab=corner) page. A minute later it says which suffix it picked for you.
2. **In the game,** click **Refresh** in the Itemdex window, then open the auction house and the **Corner** tab.
3. **Buy:** press the button, one press per green. Your first buy starts it, and from then on it buys for 48 hours. Leave the tab open if you like: it looks again every minute, and you hear it when a cheap one comes in.
4. **Sell:** empty your mailbox and press on. Everything goes up for double. What comes back unsold goes up for less.
5. **Look in twice a day or more, for two days.** More often makes more, as its 10g buys again sooner. While you're away, Itemdex Sync looks every hour, and pops up when cheaper ones came in.
6. **It's over** when all is sold, or after 5 days. The addon says so in chat, with what it made. The [Corner](#/lab?tab=corner) page has the rest: click **Copy results** there and paste them in our chat. The next one comes by itself.

Had enough? Untick it, and it buys nothing new. `/itemdex corner stop` in the game ends the one that's on: what's left goes to your Sell tab.

## Keeping score

**The addon keeps score by itself now** (since 3.3). Its **Wealth** tab, and [Your bags](#/bags), show what you're worth over time: your gold, and about what your things would bring. What Itemdex bought counts at what you paid until it sells, so the line goes up when you earn, not when you buy. Want to compare? [Who's getting rich?](#/rich) shows everyone who joined in.

By hand, for an experiment with a bank character of its own, use two records that check each other (from the playbook):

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

The first session only checks that everything works. *Selling what's in your bags* (above) tests the Sell tab with nothing bought. To test buying too: on the [Gap flips](#/lab?tab=flips) page, set the budget to **1** and send the plan to the game. It buys a few cheap units and has a sell plan for each, so one file tries every step. If the E1 list is empty, use the [Addon page](#/addon)'s shopping list instead: set the budget to 1, click **Tick the best**, and send the list to the game (step 4 then posts by the usual rules, without a plan's note).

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
