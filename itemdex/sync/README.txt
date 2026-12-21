ITEMDEX SYNC
============

Keeps the Itemdex addon up to date by itself, so there's nothing to download and nothing to upload:

  - After every hourly auction house snapshot it puts fresh prices, and a fresh list of what's worth
    buying, in the addon's folder. It installs and updates the addon too.
  - When the game saves your bags and auctions, the website's Your bags page can show them by itself.


START IT (once)
---------------
1. Put this folder somewhere it can stay, like Documents. (Took it out of the zip? Right-click the
   zip, Extract All.)
2. Double-click "Itemdex Sync". If Windows asks whether to run it, click Run (or More info, then Run
   anyway): it isn't signed. What it does is all in ItemdexSync.ps1, which you can read in Notepad.
3. In its window, check the game folder and your auction house. Pick what to buy (a basket made anew
   every hour, or nothing), the most to spend a day, and your free bag slots. Every basket goes to
   the game too, so you can switch there: the button at the top of the addon's Buy tab.
4. Tick "Start with Windows" if you like. Closing the window leaves it running, as a gold coin by the
   clock: right-click the coin to quit.

The very first time it installs the addon, restart the game: /reload doesn't find a new addon.


WHEN YOU PLAY
-------------
- In game, the Itemdex window says "newer ones are in" when there are newer prices. Click its Refresh
  button, or type /reload: the game reads the files only then. That's the one click it can't do for
  you: programs and addons can't press it.
- The same click saves your bags and auctions. To see them on the website, open Your bags there and
  click Connect once. Your browser asks whether the website may reach apps on this device: Allow.
- Buying and selling stay one click each, yours, at the auction house.


WHAT IT TOUCHES
---------------
It writes only in World of Warcraft\_forever_\Interface\AddOns\Itemdex, and reads only the file the
game saves for the addon (WTF\Account\...\SavedVariables\Itemdex.lua). It never touches the game while
it runs. It asks the website in site.txt for prices and tells it which auction house, list, budget and
bag space you picked, never your bags or your characters: those go from this PC to your browser.
Your choices are kept in %APPDATA%\Itemdex Sync\settings.json.

To remove it: right-click the coin, Quit; untick "Start with Windows" first if you had it on; then
delete this folder. The addon stays until you delete it.


IF SOMETHING'S WRONG
--------------------
- "Where's the game?": click Change... and pick your World of Warcraft folder. In the Battle.net app:
  the gear next to Play, Show in Explorer.
- "Trying again soon": the website or your internet is away. It keeps trying by itself.
- The website can't connect: this program must be running on the same PC as your browser. In the
  browser, click the icon left of the address, and allow access to apps on this device.
- The Refresh button brought nothing newer: check that the coin is by the clock.
