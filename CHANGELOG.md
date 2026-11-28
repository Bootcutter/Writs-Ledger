# Changelog

## 0.4.0

- Turn-in points for 19 more writs (130 of 150 now), from AllTheThings: Greater Fire Protection Potion, Limited Invulnerability Potion, Major Rejuvenation Potion, Golden Scale Gauntlets, Wicked Mithril Blade, Orcish War Leggings, Radiant Belt, Fire Goggles, Mechanical Dragonling, Green Lens, Sniper Scope, Truesilver Transformer, Turtle Scale Breastplate, Runic Leather Bracers, Wicked Leather Bracers, Cindercloth Robe, Felcloth Boots, Soul Pouch and Wizardweave Turban. As before, accepting a writ confirms its point from your quest log.
- Lines where the writ or the requested item was not on the Auction House in the last scan are tinted red, with the missing price in red; the row tooltip says which one is missing. A new "Only both on AH" box hides those lines. The bottom line now counts writs with both on the AH.
- Shopping list: a **To Auctionator** button saves the whole list (bought or not), with the quantities the writs need, as Auctionator's shopping list "Writs Ledger" (replaced each time). At the Auction House Auctionator searches it right away; not available while Auctionator scans.
- Shopping list: a **Buy next** button you click over and over. Each click does one step and the label says which: Find (search the next missing item), Buy (cheapest listing; for gear and writs this buys it), Confirm (stackable items: pays the exact price the server quoted). It warns in red when a price is over 1.5x the usual one, skips items that are not on the AH, and right-click skips an item. A box above it shows the item, its price and the usual price; a new price must be on screen for a second before Buy or Confirm takes a click, so a double-click never buys. Purchases tick off on the list as before.

## 0.3.2

- Fixed: writs (and other single items) bought on the Auction House did not tick off on the shopping list; only stackable items like bars and cloth did. Single-item buys are now counted when the Auction House confirms them.
- The "You won an auction" line is now also read from the chat window itself: on Forever it can appear there without the system-message event addons listen to.
- `/wledger lastbuy` shows the last "You won an auction" line and how Writs Ledger read it, for bug reports.

## 0.3.1

- Writ item tooltips: an item a writ asks for gets a green "Writ item" note in its tooltip (in any bag addon, the Auction House and chat links) while that writ is in your bags, accepted or on your shopping list: which writ wants it, how many it needs and how many you have. Helps you not sell or use it by accident.
- A box in the table's header row puts every writ shown (after your filters) on the shopping list, or takes them all off again.
- The window title reads "Writs Ledger" (it said "Craftsman's Writs").
- Shopping list: a writ line's tooltip says when that writ is already accepted (in your quest log).
- Fixed: two quick purchases of the same item could be counted three times on the shopping list.
- Requested items first seen in your bags are now also recognised in Auction House results.

## 0.3.0

- Shopping list: tick the box at the start of a row to add a writ. At the Auction House the list sits beside the AH window with a line for each writ and its requested item. **Search all** searches for everything still missing at once, and each line ticks itself off as you buy, even though Forever sends purchases by mail ("3 mail" until they reach your bags). Click a line to search for just that item; right-click to remove the writ. Turned-in writs leave the list by themselves. The list is kept per character.
- Writ tooltips: hovering a Craftsman's Writ anywhere (bags, Auction House, chat links) shows its tier and reputation, the requested item and how many you have, the turn-in, the item's cost and whether this character has done it today.
- Daily reset timer: the bottom line shows "Daily reset in 5 h 12 min", and so do the tooltips of writs done today.
- When most prices are a day or more old, the top of the window says so in yellow ("Prices are 2 days old: scan again.").

## 0.2.5

- While Auctionator scans, the Buy and Full Scan buttons are greyed out and the window shows "Auctionator scanning... N%". A search during the scan cut it short ("Finished processing 0 items").
- "Last scan" now counts only finished Auctionator scans (not every Auction House search) and is kept per Auctionator price database, so each faction has its own.
- The Writs Ledger button on the Auction House moves left of another addon's button instead of covering it.
- Fixed: the turn-in NPCs "Plucky" Johnson and "Sea Wolf" MacKinley showed stray backslashes in the tooltip.
- Fixed a possible error on clients with the old-style Auction House window.

## 0.2.4

- The zone filter now lists Kalimdor on the left and Eastern Kingdoms on the right, as on the world map.
- The tier colours are explained: the tier boxes read "Writ tier (rep per turn-in): Journeyman (75), Expert (125), Artisan (200)", hovering one explains it, and each writ's tooltip shows its reputation.
- Fixed: characters whose names share a prefix (for example Lil-Bolty and Lil-Stormy) shared one "turned in today" list. Each character now has its own.

## 0.2.3

- Packaging: the addon's TOC file is now named WritsLedger.toc so CurseForge accepts the upload. No gameplay changes.

## 0.2.2

- Writs you turned in today get a green check in the Have column, and their name is dimmed. Turn-ins are also remembered per character until the daily reset, so the check shows even when the game's completion flag does not.
- Removed the Apprentice and Unknown filter boxes; no writ has those tiers, so they did nothing.
- The Auction House button now matches Auctionator's buttons: same style and height, a writ icon and a "Writs Ledger" label, attached to the top of the Auction House window.
- Even near-black window background (no more grey texture and inner frame).
- Text size setting (80-150%): Options > AddOns > Writs Ledger, the A- / A+ buttons in the title bar, or /wledger size 120. It scales the whole table so text never gets cut off.

## 0.2.1

- Fixed: a writ's turn-in could be learned as a point on the way there (for example Dun Morogh for Searing Gorge writs, or The Barrens for Feralas). Turn-ins are now read from the quest's own map marker, and wrongly learned ones are cleared and learned again the next time you have the writ.

## 0.2.0

First public release.

- Table of all 150 Craftsman's Writs with tier, profession, requested item and count, what you carry, and turn-in point.
- Auctionator prices for the writ, the item and both together; Buy / Buy / Both open Auctionator's Shopping tab with an exact search.
- Full Scan button and "last scan" time.
- Turn-in points for 111 writs, confirmed from your quest log as you accept writs; click to open the map with a waypoint.
- Filters by tier, profession, turn-in zone, "Only what I have" and name; sortable columns.
- Open with `/wledger` or the Writs button on the Auction House.
