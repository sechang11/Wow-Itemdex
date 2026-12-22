ITEMDEX SYNC
============

Keeps Itemdex in your game fresh, by itself. There's nothing to choose, and nothing to download again:

  - Every hour it puts the newest prices, and what's worth buying, in the game's folder.
  - It installs the addon and keeps it up to date. Itself, too.
  - When the game saves your bags, auctions and gold, the website's Your bags page can show them by itself.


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
- The same click saves your bags, auctions and gold. To see them on the website, press "My bags and gold"
  and click Connect there once. Your browser asks whether the website may reach apps on this device: Allow.
- Buying and selling stay one click each, yours, at the auction house.
- The purple bar shows when the next prices come: once an hour, when Blizzard gives them out.


WHAT IT TOUCHES
---------------
It writes in World of Warcraft\_forever_\Interface\AddOns\Itemdex, and reads the file the game saves for the
addon (WTF\Account\...\SavedVariables\Itemdex.lua). It never touches the game while it runs: no clicks, no keys.
It asks the website in site.txt for prices and tells it which auction house you sell at (and which list you
picked there), never your bags or your characters: those go from this PC to your browser.
Your choices are kept in %APPDATA%\Itemdex Sync\settings.json.

It keeps itself up to date: when the website has a newer version, it gets it, checks that it works on this PC, puts
it in place of its own three files in this folder, and goes on as the new one. That only happens over a safe
connection (https). Untick "Keep itself up to date" under Options if you'd rather do it by hand.

To remove it: untick "Start with Windows" if you had it on; right-click the coin, Quit; then delete this
folder. The addon stays until you delete it.


IF SOMETHING'S WRONG
--------------------
- "Where's your game?": click "Show me the folder" and pick your World of Warcraft folder. In the
  Battle.net app: the gear next to Play, Show in Explorer.
- "Trying again soon": the website or your internet is away. It keeps trying by itself.
- The website can't connect: this program must be running on the same PC as your browser. In the
  browser, click the icon left of the address, and allow access to apps on this device.
- The game's Refresh button brought nothing newer: check that the coin is by the clock.
- The Diary tab in its window says what it did, and what went wrong.
