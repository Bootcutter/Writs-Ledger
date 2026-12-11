# Writs Ledger

**Every Craftsman's Writ can be turned in only once per character. Writs Ledger shows you which of the 150 you still have left, so you never buy or chase a writ you've already done.**

Made for **World of Warcraft: Forever**. Requires **[Auctionator](https://www.curseforge.com/wow/addons/auctionator)**.

Website with every feature in detail and an FAQ: **[bootcutter.github.io/Writs-Ledger](https://bootcutter.github.io/Writs-Ledger/)**

## Track the writs you have left

Open the table and it lists only the writs this character still has to do. The ones you've turned in are gone, and the bottom line shows how far you've come: **"37 of 150 done"**.

- **Works from the first login.** Writs Ledger asks the game which writs your character has completed, so writs you turned in before installing the addon are already counted. There's nothing to tick off by hand.
- **Updates as you play.** Turn in a writ and it drops off the table and your shopping list right away.
- **Every alt has its own list.** Log in on another character and you see that character's writs left and its own count.
- **Never buy a writ twice.** Hover a writ on the Auction House or in your bags: if this character has done it, the tooltip says **Done on this character**.
- **See everything when you want to.** Untick **Hide completed** to show done writs as well, dimmed, with a check in the **Done** column.

Then plan the rest: find the writs you can turn in along your route, and buy what they need in a few clicks.

## Plan your route by zone

Heading to Tanaris, or questing in the Hinterlands anyway? Pick those zones and Writs Ledger shows only the writs you turn in there.

- **Zone filter.** The **Zones** button lists every turn-in zone, grouped by continent, with how many writs each has. Tick the zones on your route; a continent's box ticks all its zones at once.
- **Turn-in points for 140 of the 150 writs** are built in, with zone and coordinates, checked against two other writ databases. The rest are learned the first time you accept them. Where the built-in data has a point, it is always the one shown.
- **One click to the map.** Click a turn-in to open the world map with a waypoint on the spot. Click anywhere else on the row to set the waypoint without opening the map.
- **The tooltip names the NPC.** In the Turn-in column, white means your own quest log confirmed the spot; pale means it comes from the built-in data and you have not had that writ yet.

## A shopping list that buys for you, one click at a time

Tick the writs you want to do, and the shopping list collects each writ and the items it asks for.

- **It sits beside the Auction House window** and ticks off each line as you buy. Forever sends purchases by mail; they count at once and show as "in the mail" until they reach your bags. Turned-in writs leave the list by themselves.
- **Buy next.** One button you click again and again. Its label always says what the next click does:
  - **Find: Mithril Bar (3)** searches for the next missing item.
  - **Buy – 1g 20s** buys the cheapest listing that isn't yours.
  - **Confirm – 1g 22s**, for stackable items, pays the exact price the server quoted.

  A box above the button names the item and shows its price next to Auctionator's usual price, in red when it's over 1.5× that. A new price shows with the button greyed for a moment (0.6 s) before it takes a click, so a double-click never buys by accident. Don't want this one? The small **Skip** button next to it (or a right-click) moves on to the next item.
- **Totals at the top:** **Left to buy** shows what the missing lines still cost / what the whole list costs; **Ready to turn in** shows the reputation of the writs you have everything for / of the whole list.
- **Search all** runs one exact search in Auctionator's Shopping tab for everything still missing.
- **To Auctionator** saves the whole list, with the quantities the writs need, as an Auctionator shopping list called "Writs Ledger". It's there in Auctionator on every character, ready to reuse.

Every purchase is your own click; the game doesn't allow buying without one.

## Every writ and its price in one table

- **All 150 writs.** Each row shows the tier, the profession, the item the writ asks for and how many (**x5**), what you already have (the writ, **2/5** of the items, done; your bank counts too), the turn-in, and the price of the writ, of the items and of both together.
- **Tiers and reputation.** Names are coloured by tier (and a thin bar in that colour marks each row), and the tier sets the reputation a turn-in gives: Journeyman (green) 175, Expert (blue) 225, Artisan (purple) 300, before the Legacy perk Diplomat. The tier boxes above the table double as the legend.
- **Prices from Auctionator's saved data,** so the table works anywhere, even away from the Auction House. Prices older than today are grey and show their age in days. If the writ or its item wasn't on the Auction House in the last scan, the price is red and the line is tinted red. Tick **Only both on AH** to hide those lines.
- **Click a price to buy it.** At the Auction House the prices are buttons: the writ's price, the item's price or the **Writ + item** price opens Auctionator's Shopping tab with an exact search for that part.
- **Auctionator Full Scan button.** Starts Auctionator's full scan from the table and shows its progress ("Auctionator scanning... 42%"). Buying is paused while it runs, so a search can't cut the scan short.
- **More filters and sorting.** Filter by tier, profession, "Only what I have" and "Hide completed", and search by item, profession, tier, turn-in zone or NPC ("tailoring tanaris": every word must match). Click a column header to sort; the sorted column is highlighted, with an arrow for the direction.
- **Choose your columns.** Click the cog in the title bar, right-click any column header, or go to Options > AddOns > Writs Ledger, to hide the Profession column, the Have columns, or the full price breakdown. With full prices off there is one **Price** column, writ and items together: all you need if you buy through the shopping list. The window narrows to fit, and without the Profession column the Profession button goes too.
- **What you have.** The **Have:** columns show whether you carry the writ and how many of its items you have (bank included). The **Done** column, right after the name, checks the writs this character has turned in.
- **Writ tooltips.** Hover a Craftsman's Writ anywhere (bags, Auction House, chat links) to see its tier and reputation, the requested item and how many you have, the turn-in and the price. Items a writ of yours asks for are marked **Writ item**, so you don't sell them by accident. Both can be turned off in the settings.

## In your language

Writs Ledger works with the game in any language. Item and zone names come from the game itself, so they always match what you see in your bags and on the Auction House, and searches use them too.

The addon's own text comes in every language the game offers: **German**, **Spanish** (Spain and Latin America), **French**, **Russian**, **Korean**, **Brazilian Portuguese**, and **Simplified** and **Traditional Chinese**. German is checked; the others are first versions, and corrections are welcome. It follows your game language by itself. `/wledger locale` shows it in another one.

**Help translate:** the addon's `Locales` folder has `enUS.lua` with every text and one file per language. Fix a line in your language's file, or copy `enUS.lua` as a new one and replace each `true` with the translation, and send it in on the project page.

## Getting started

1. Install **Auctionator** and **Writs Ledger**.
2. Go to an Auction House and click **Auctionator Full Scan** in the table, or run a scan from Auctionator. Prices appear once the scan has finished.
3. Type `/wledger`, click the minimap button, or click the **Writs Ledger** button on top of the Auction House window. You can also set a key in Key Bindings > AddOns > Writs Ledger.

## Commands and clicks

| Action | Result |
|---|---|
| `/wledger` | Opens or closes the table. `/writsledger` and the old `/awrits` work too. |
| `/wledger minimap` | Shows or hides the minimap button. |
| Minimap button | Click opens the table, right-click opens the settings, drag moves it around the minimap. |
| `/wledger learn` | Reads your bags and quest log again. |
| `/wledger report` | Lists where your game showed something different from the built-in data, and turn-ins it learned that the data lacks. Please send these lines in. |
| `/wledger lang` | Shows your game language, how many item names were read from the game, and how much of the addon's text is translated. |
| `/wledger locale deDE` | Shows the addon's text in another language (`deDE`, `esES`, `esMX`, `frFR`, `koKR`, `ptBR`, `ruRU`, `zhCN`, `zhTW`, `enUS`) after `/reload`. `/wledger locale auto` follows the game language again. |
| `/wledger lastbuy` | Shows the last Auction House purchase line and how it was read (for bug reports). |
| `/wledger resetpos` | Moves the table back to the centre of the screen. It otherwise opens where you left it. |
| `/wledger size 120` | Sets the text and window size, from 80 to 150%. Also in **Options > AddOns > Writs Ledger** and with the **A- / A+** buttons in the window's title bar. |
| **Zones** button | Picks the turn-in zones to show. |
| Click a turn-in | Opens the world map with a waypoint on the spot. This closes the Auction House if it is open; untick **Open map on turn-in click** (right-click a column header) to only set the waypoint. |
| Click elsewhere on a row | Sets the waypoint only. |
| Tick the box at the start of a row | Adds the writ to your shopping list. **Shopping list (N)** at the top right shows or hides the list. |
| Tick the box in the header row | Adds every writ shown (after your filters) to the list, or takes them all off. |
| Shopping list: click / right-click a line | Searches for that item / takes the writ off the list. |
| Click a price (at the AH) | Searches Auctionator's Shopping tab for the writ, the item or both. |
| Click a column header | Sorts by that column; click again to reverse it. Writs without a price always come last. |
| Cog in the title bar, or right-click a column header | Chooses the columns (Profession, Have, full prices), the tier colour bar, whether a turn-in click opens the map, the tooltip lines and the minimap button. |
| Shift-click a row | Links the writ in chat. |

## Good to know

- **Writs Ledger disappeared after an update?** Restart the game completely; `/reload` isn't enough. This can happen if you had an early version and updated with the game running.
- **Auctionator 349 or newer keeps separate prices for each faction on Forever.** After you update Auctionator, run a full scan before you trust the prices.
- The full scan has a **15-minute server cooldown**. Auctionator tells you in chat when the next scan is possible.
- "Last scan" is kept separately for each Auctionator price database, so Horde and Alliance each show their own.
- Writs that aren't in the built-in data are added when you see them in your bags or in Auction House results.
- **Bank:** addons can only read the bank while it is open, so Writs Ledger saves its contents every time you open it and shows that until your next visit. A blue **B** marks writs and items in the bank.
- Settings and learned data are saved account-wide. The shopping list, the bank contents and done writs are kept per character.
- Writs Ledger reads prices through Auctionator's public API (plus its scan events, for the progress display). The shopping list notices a purchase from the Auction House's "You won an auction" message.
- If another addon already has a button at the top right of the Auction House window, the Writs Ledger button sits to its left.

## Bugs and feedback

Please report problems in the comments on this project's page. Include the Lua error text if there is one (BugSack makes it easy to copy) and your Auctionator version.

## License and credits

Thanks to **emsw0rth**, author of [Craftman's Helper](https://github.com/emsw0rth/craftmanshelper). The built-in writ list and turn-in points (in Data.lua) are adapted from Craftman's Helper 1.10.3 and checked against 2.7.0, Copyright (C) 2026 Emsworth, licensed under the GNU GPL v3.0. They have been reformatted for this addon. Craftman's Helper builds on:

- [QuestieDB](https://github.com/Questie/Questie) (GPL-3.0): turn-in NPCs and coordinates.
- [Wowhead's Craftsman's Writs guide](https://www.wowhead.com/forever/guide/professions/craftsmans-writs-overview-recipes-rewards) and its quest and NPC pages: the list of writs and some Expert and Artisan turn-in NPCs.

For this reason, Writs Ledger is licensed under the **GNU GPL v3.0**; see LICENSE.md. If you share or change the addon, keep the license and these credits.

Turn-in points for 19 more writs come from [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings), Copyright (c) 2026 AllTheThings WoW Addon, MIT License (full notice in LICENSE.md).

Thanks to **[Arkosh744](https://github.com/Arkosh744)** for [pull request #1](https://github.com/Bootcutter/Writs-Ledger/pull/1), tested on a Russian client. Its fixes for non-English clients, the shopping list and Buy next are part of version 0.9.0.

Writs Ledger is not made by or affiliated with the Auctionator authors.
