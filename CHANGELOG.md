# Changelog

## 0.9.0

**Writs Ledger now works in any game language.**

- **Any game language.** Writs, requested items and quests are recognised by their item and quest IDs, not by their English names. On a German, French, Russian, Chinese or other client, the table, shopping list and tooltips show the game's own item and zone names, and Auctionator searches and Buy next search for those names. Before this, bags, tooltips, searches and purchases only worked on English clients.
- **Translations.** The writ table, its tooltips, the shopping list and Buy next follow your game language, in every language the game offers: **German**, plus first versions of **Spanish** (Spain and Latin America), **French**, **Russian**, **Korean**, **Brazilian Portuguese**, and **Simplified** and **Traditional Chinese** that still need checking by native speakers; corrections are welcome. Texts not translated yet show in English; settings, writ tooltips in bags and chat messages are still English.
- **Search ignores capitals in every language**, not just A-Z: "сере" finds "Серебряная", "äxte" finds "Äxte". Sorting by name, profession and turn-in uses the same rule.
- **/wledger lang** shows the game language, how many item names were read from the game and how much of the text is translated. **/wledger locale deDE** (or esES, esMX, frFR, koKR, ptBR, ruRU, zhCN, zhTW, enUS) shows the addon's text in another language after /reload; `/wledger locale auto` goes back.
- **Completed writs stay off the shopping list.** A writ this character has completed no longer counts as on the list (its box in the table is greyed out, and "tick all" skips it), even when it was completed before the addon saw the turn-in. The saved selection is kept.
- **Buy next checks the list once more right before Buy and Confirm**, so an offer found before a turn-in or a change to the list buys nothing ("list changed"). A listing must also have the right item ID, not just the right name.
- **Non-English clients:** searches wait until the item names in your language have loaded ("try again in a moment") instead of searching the English name. Bag and bank counts and Auction House purchases read while names are still loading are counted once they arrive.
- **Longer languages fit the top row:** the "last scan" text no longer runs over the tier boxes (it is cut off with "..." and shows in full on hover), and the Full Scan button grows to fit its label.
- Thanks to **Arkosh744** for pull request #1, tested on a Russian client: the shopping list, Buy next and name-loading changes above come from it.
- **Translators:** the `Locales` folder has `enUS.lua` with every text and one file per language. Fix a line in your language's file and send it in.

## 0.8.0

- **Writs are one turn-in per character now**, not daily. A done writ stays done: the Done column, the row tooltip and the writ tooltip no longer clear at the daily reset. Done is read from the game's quest completion flag for each writ's quest ID (built in, or learned from your quest log), so writs turned in before installing the addon count too.
- **Hide completed** (was "Hide done today") is now on by default, and switched on once for everyone on update, since done writs can't be done again. Untick it to see them.
- **New reputation values** from the December 8 hotfix: Journeyman 175, Expert 225, Artisan 300 (were 75, 125, 200). The tier legend, tooltips and the shopping list totals use them.
- The bottom line shows **"12 of 150 done"** for this character instead of the daily reset timer.

## 0.7.0

- **Wider search**: the search box also finds the profession, tier, turn-in zone and NPC. Several words must all match: "tailoring tanaris" shows the Tailoring writs handed in in Tanaris. A small x in the box clears it.
- **Minimap button**: click opens the writ table, right-click the settings, drag moves it around the minimap. Turn it off in the settings or with `/wledger minimap`.
- **Keybinding**: Key Bindings > AddOns > Writs Ledger opens or closes the table.
- **Tooltip settings**: "Writ tooltips" (the extra lines on Craftsman's Writs) and "Writ item note in tooltips" can each be turned off, in the cog menu or Options > AddOns > Writs Ledger.
- **The built-in data always wins.** Turn-in points, counts and tiers from your own game now only fill gaps in the data; they no longer replace it. This fixes Desolace writs showing Mulgore: the addon had taken a quest marker seen from a neighbouring map as the turn-in. Markers off the edge of a map are now ignored too.
- **140 of 150 turn-ins built in**, up from 130. The data was checked against Craftman's Helper 2.7.0 and AllTheThings: 128 of the 130 points agreed with both. Wicked Leather Bracers moved to the point both list.
- **/wledger report** lists where your game showed something different from the data, and what it learned that the data lacks, to send to the author. A turn-in that differs says so in the row's tooltip.

## 0.6.1

- Fixed: Buy next could show a writ or piece of gear as "x4" (with "usually" 4 times too high, so the Expensive warning never showed), and a purchase could count as several. The game's quantity for these auctions is not how many are in them; each one is now counted as one item.

## 0.6.0

- Shopping list: **totals at the top**, values right-aligned. **Left to buy** 12g 40s / 30g 10s: what the missing lines still cost, then the whole list, at Auctionator's prices (bags, bank and mail count as had; a grey * after the label means some lines have no price). **Ready to turn in** 325/900 rep: reputation of the writs you have the writ and all items for, then of every writ on the list (base values, before Diplomat). Hover them for details.
- Item icons in front of the requested item in the table, and in front of each line of the shopping list.
- Each row has a thin bar in its tier's colour at the left edge. Turn it off in the Settings menu (cog) or Options.
- The column you sort by is highlighted: its header is white on a gold band with an arrow (up: ascending), and a faint band runs down the column.
- The table opens where you last left it (saved account-wide). `/wledger resetpos` puts it back in the centre.
- Fixed: the writ and writ-item tooltips counted only your bags; they now include your bank ("you have 5 (2 in bank)"), like the table and the shopping list.
- Fixed: random-enchant versions of a requested item ("Wild Leather Helmet of Agility") also got the green "Writ item" note. Only the exact item gets it now.
- Fixed: on a client without a reagent bag, items in the first bank bag could count twice (bags and bank) while the bank was open.

## 0.5.2

- **Fixed: an item whose plain version was not on the Auction House still showed a price** (no red), when only random-enchant versions were listed, e.g. "Wild Leather Helmet of Agility" for Wild Leather Helmet. Auctionator keeps one price per item, mixing those versions together. Writs Ledger now notes which requested items come in "of ..." versions and, for those, keeps the plain one's own lowest price from the Auction House's results (any search, including Auctionator's full scan). If the plain one was not in the last scan, its price is red and the line is tinted, like any missing item. The row tooltip says when an item also comes in such versions. All other items still use Auctionator's prices.
- The table's filters and sort order are now kept between sessions (account-wide): the tier boxes, Profession, Zones, "Only what I have", "Only both on AH", "Hide done today" and the column you sorted by. The search text still starts empty.

## 0.5.1

- **Fixed: Buy next said "Not on AH" for items the game spells with other capitals** than the addon, such as Pearl-handled Dagger (the addon had "Pearl-Handled"). Names now match regardless of capitals everywhere a name comes from the game: Buy next, your bags and bank (the Have column and the shopping list), purchases ticking off, the quest log and writ tooltips. Only capitals are ignored: "Wild Leather Helmet of Agility" is still never taken for "Wild Leather Helmet".
- A writ saved earlier under the game's spelling is merged into the addon's own entry, so it no longer shows twice.

## 0.5.0

- **Fixed: Buy next could buy a random-suffix version of an item.** "Wild Leather Helmet" on the list bought "Wild Leather Helmet of Agility", because both share an item ID. Buy next now only takes the exact item: the full name must match and the listing must have no suffix, checked on the search, on every listing, and once more on the auction itself right before paying. If anything does not match exactly (or cannot be read), nothing is bought and chat says why.
- **Done** moved out of the Have area to its own column right after the writ's name, and a writ this character has turned in today now dims its whole row (not just the name), so it reads as "skip for today" at a glance.
- New filter **Hide done today**, next to the search box: hides the writs this character has already turned in today.
- Choose your columns: click the new **cog** in the title bar (next to A- / A+), right-click any column header, or go to Options > AddOns > Writs Ledger. You can hide the Profession column, the Have columns and the full price breakdown; with full prices off, one **Price** column shows the writ and its items together (click it to search for both). The window narrows to fit (down to 800 px), and any spare room goes to the writ names and turn-ins. Without the Profession column the Profession button goes too (and its filter is cleared). Saved for your whole account.
- Shopping list: a small **Skip** button next to Buy next leaves the current item for now and moves on (what right-click did, but visible). Nothing is bought and a price already asked for is dropped; "Retry N skipped" brings them back at the end.
- Buy next: right after a new price appears, the button is now greyed for a moment (0.6 s, was an invisible 1 s) and then lights up. Before, early clicks were silently ignored and it felt like the button needed several clicks.
- **Open map on turn-in click** moved from the filter bar into that same menu and Options.
- The controls above the table are tidied into three rows: tiers with the scan on the right; Profession, Zones and Search with the shopping list on the right; and the three filter boxes (Only what I have, Only both on AH, Hide done today) together on one line. The hint at the bottom has its own line.

## 0.4.1

- The table is tidier: the prices are now the buy buttons, in a **Buy:** area at the right of the table behind a separator line. Each price sits in a small flat box with rounded corners (lighter at the Auction House, dim elsewhere); it turns gold, with a gold edge, when you hover it at the Auction House; click it to search for the writ, the item, or both under **Writ + item**. The separate Buy / Buy / Both buttons are gone, which leaves more room for names and turn-ins.
- The Count column is gone: how many items a writ asks for now follows the item name ("Mithril Bar x5"). The Have column is now a **Have:** area of three small columns next to the buy area: **Writ** (a check when it is in your bags), **Items** (`2/5`, green when you have enough) and **Done** (a check when done today). Empty means no. Each one sorts what you have to the top. Hover the column headers for what they show.
- Your bank counts: every time you open your bank, Writs Ledger saves which writs and requested items are in it (per character), and the table reads that list everywhere else. A blue **B** under Writ means the writ is in the bank; under Items it means some of them are. The row tooltip says how many are in bags and in bank. The shopping list counts banked items as had ("2 bank"), so Search all and Buy next do not buy them again, and "Only what I have" includes the bank.
- Every other row has a light grey band, so a row is easier to follow across the table.
- Known turn-ins have a small map icon in front, so it's clear they are clickable (map and waypoint).
- Shopping list: the tooltips of Buy next, Search all, To Auctionator and Clear open below the button, so they no longer cover the list. Buy next's tooltip is shorter.

## 0.4.0

- Turn-in points for 19 more writs (130 of 150 now), from AllTheThings: Greater Fire Protection Potion, Limited Invulnerability Potion, Major Rejuvenation Potion, Golden Scale Gauntlets, Wicked Mithril Blade, Orcish War Leggings, Radiant Belt, Fire Goggles, Mechanical Dragonling, Green Lens, Sniper Scope, Truesilver Transformer, Turtle Scale Breastplate, Runic Leather Bracers, Wicked Leather Bracers, Cindercloth Robe, Felcloth Boots, Soul Pouch and Wizardweave Turban. As before, accepting a writ confirms its point from your quest log.
- Lines where the writ or the requested item was not on the Auction House in the last scan are tinted red, with the missing price in red; the row tooltip says which one is missing. A new "Only both on AH" box hides those lines. The bottom line now counts writs with both on the AH.
- Shopping list: a **To Auctionator** button saves the whole list (bought or not), with the quantities the writs need, as Auctionator's shopping list "Writs Ledger" (replaced each time). At the Auction House Auctionator searches it right away; not available while Auctionator scans.
- Shopping list: a **Buy next** button you click over and over. Each click does one step and the label says which: Find (search the next missing item), Buy (cheapest listing; for gear and writs this buys it), Confirm (stackable items: pays the exact price the server quoted). It warns in red when a price is over 1.5x the usual one, skips items that are not on the AH, and right-click skips an item. A box above it shows the item, its price and the usual price; a new price shows with the button greyed for a moment before Buy or Confirm takes a click, so a double-click never buys. Purchases tick off on the list as before.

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
