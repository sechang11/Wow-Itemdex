ITEMDEX SYNC
============

Keeps Itemdex in your game fresh, by itself. There's nothing to choose, and nothing to download again:

  - Every hour it puts the newest prices, and what's worth buying, in the game's folder.
  - It installs the addon and keeps it up to date. Itself, too.
  - It shows what you're worth. When the game saves your bags and auctions, the website's Your bags page can
    show them by itself.
  - Want to see who of your friends is getting rich? Join in, with two clicks.
  - Want to corner a suffix? That's an experiment: one tick under Options, and it picks one for you.


START IT (once)
---------------
1. Put this folder somewhere it can stay, like Documents. (Took it out of the zip? Right-click the
   zip, Extract All.)
2. Double-click "Itemdex Sync". If Windows asks whether to run it, click Run (or More info, then Run
   anyway): it isn't signed. What it does is all in ItemdexSync.ps1, which you can read in Notepad.
3. Its window says what to do, if there's anything: a golden ! is something for you, a green check
   means it's all good. It finds the game by itself, and your auction house by the side your characters
   are on. Before the game has saved them, it asks once: Alliance or Horde?
4. Under Options, tick "Start with Windows" if you like. Closing the window leaves it running, as a gold
   coin by the clock: double-click the coin to open it, right-click it to quit.

An older Itemdex Sync still running? Just start this one: it takes the old one's place, and your
choices stay. You can delete the old folder.

The very first time it installs the addon, restart the game: /reload doesn't find a new addon.


WHEN YOU PLAY
-------------
- "New prices are in!" In the game, click Refresh in the Itemdex window (or type /reload): the game reads
  the files only then. That's the one click it can't do for you: programs and addons can't press it.
- The same click saves your bags, your auctions and what you're worth. To see them on the website, press
  "My bags" and click Connect there once. Your browser asks whether the website may reach apps on this device: Allow.
- Buying and selling stay one click each, yours, at the auction house.
- The purple bar shows when the next prices come: once an hour, when Blizzard gives them out.
- "You're worth": your gold, and about what your things would bring at the auction house. It shows once you've
  opened your mailbox in the game with the addon 3.3 and the game has saved.


CORNER A SUFFIX (an experiment, off until you tick it)
------------------------------------------------------
Buy every cheap green of one suffix, then put them all up for double. With 10 gold of its own, and apart from your buy
list and your prices.
- Tick "Corner a suffix" under Options. It picks the suffix that looks best on your auction house, puts it in the game and
  pops up when it's ready. Then click Refresh in the game, and open the Corner tab of the Itemdex window.
- Every hour it looks for you, and pops up when cheaper ones came in. Not at night, though (from midnight to 8), unless
  you're playing.
- When one is over, it picks the next. Don't begin with one within half a day, and it picks a fresh one.
- Untick it any time: then it buys nothing new, and what you have left still gets sold on the Corner tab.
- How it goes, and what we expect of it: on the website, Lab, Corner.


WHO'S GETTING RICH?
-------------------
A page on the website where you and your friends see how everyone is doing. You're only on it if you join in:
- This window asks once. Click "Join in", pick the name others see, and click "Show my journey". Said no? It's
  under Options, too. Before you say yes, nothing is sent.
- Everyone who opens the website then sees that name, your characters (name, class, level and side), how much gold
  they have and what their things are worth, over time. Nobody sees your realm, your account, or what's in your bags.
- From then on it sends the newest each time the game saves.
- Nobody gets mixed up: each character has a number of its own there, so two with the same name are two. And only
  this PC can add to your journey, with a secret this program made (it's in the settings file below: keep that to
  yourself). On another PC you're another player, unless you copy that file there.
- To leave, untick it under Options. That deletes your journey from the website. When this program hasn't sent
  anything for 90 days, the website deletes it, too.


WHAT IT TOUCHES
---------------
It writes in World of Warcraft\_forever_\Interface\AddOns\Itemdex, and reads the file the game saves for the
addon (WTF\Account\...\SavedVariables\Itemdex.lua). It never touches the game while it runs: no clicks, no keys.
It asks the website in site.txt for prices and tells it which auction house you sell at (and which list you
picked there, and which suffix you corner). Your bags and your auctions go from this PC to your browser, never to the
website. Your characters' names and what they're worth go to the website only if you join in on Who's getting rich?
Your choices are kept in %APPDATA%\Itemdex Sync\settings.json.

It keeps itself up to date: when the website has a newer version, it gets it, checks that it works on this PC, puts
it in place of its own three files in this folder, and goes on as the new one. That only happens over a safe
connection (https). Untick "Keep itself up to date" under Options if you'd rather do it by hand.

To remove it: under Options, untick "Show my journey on the website" and "Start with Windows" if you had them on;
right-click the coin, Quit; then delete this folder. The addon stays until you delete it.


IF SOMETHING'S WRONG
--------------------
- "Where's your game?": click "Show me the folder" and pick your World of Warcraft folder. In the
  Battle.net app: the gear next to Play, Show in Explorer.
- "Trying again soon": the website or your internet is away. It keeps trying by itself.
- The website can't connect: this program must be running on the same PC as your browser. In the
  browser, click the icon left of the address, and allow access to apps on this device.
- The game's Refresh button brought nothing newer: check that the coin is by the clock.
- The Diary tab in its window says what it did, and what went wrong.
