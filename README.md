# AH Profit

A World of Warcraft: Forever addon that shows item tooltip estimates: what a vendor pays, the selected cached auction house price per item, and what you gain or lose by selling on the auction house instead.

```
Vendor price (each)                               5s 0c
AH price (each)  scan 2m ago, 3 listed        6s 0c
AH profit  after 5% cut                             +70c
```

`Vendor price (each)` is what a vendor pays for one item. The game's own Sell Price line can show the value for the whole hovered stack, so the two can differ; AH Profit leaves that line alone. `AH price (each)` means AH Profit's **selected cached estimate per item**, not the globally newest timestamp, a live quote, or a guaranteed sale price. Its source, age and known listed quantity stay on the same line. The main price and profit stay per item regardless of the hovered stack size or Shift. When no price is known, an eligible item with a vendor value shows `unknown`, without a numeric profit; excluded items remain hidden.

The profit line is green with a `+` when the auction house pays more than the vendor after the cut, and red with a `-` when the vendor pays more. Hold Shift for more: `Your N on the AH, after cut` uses the total owned count returned by the game, not necessarily the hovered stack, and multiplies the rounded per-item net value by N. The measured deposit and your own sold/expired record remain Shift extras.

## Where prices come from

- **Your own scan.** The addon scans the auction house when you open it (at most every 15 minutes), or when you type `/ahp scan`. The scan stands still while you are on a Sell tab or hold an item, so it does not get in the way of posting.
- **Your guild.** When a guild member with the addon finishes a full scan, the prices reach everyone else in the guild who runs it, with no reload. They are kept apart from your own scans and never change or delete them; the tooltip says `guild (Name, 20m ago)`. Your own scan wins while it is at most 2 hours old. If a transfer is cut (a `/reload`, a logout, or messages that never arrive), the addon says so and asks the guild again about 30 seconds later, and the missing scan arrives within about 10 minutes (a member sends the same scan at most once every 10 minutes, then once more for anyone who asked in between); it also asks about once an hour, so you still get a newer scan whose owner was offline when you logged in. Members who have a newer scan offer it, the newest offer is picked, and only that member sends, so one transfer serves everyone who asked (a picked member that sends nothing is skipped and the next one asked); nobody answers when you already have the newest scan. `/ahp` shows the offers heard and when the next check is due. Members still on 0.6.0 are not picked to send until they update.
- **The bundled snapshot.** `Data.lua` holds one snapshot of Blizzard's auction feed for the **EU PvP Alliance** house, taken when the release was built. It is used only for Alliance characters and only until a newer scan exists. On any other realm group it is wrong: scan once and it is replaced.

Source priority is unchanged: your own scan **at most 2 hours old** wins even over a newer guild or feed timestamp. Outside that rule and the optional Auctionator fallback below, a guild scan newer than your own wins, then your older own scan, then the bundled feed; a scan older than the feed loses to it. A complete scan at least as new as the feed prevents an omitted item from falling back to that feed.

All prices, including your own scans, are cached observations. Read the displayed source and age; older known prices keep their actual age, not a new freshness claim.

### TradeSkillMaster prices (optional)

With [TradeSkillMaster](https://tradeskillmaster.com) loaded, its AuctionDB price for your realm and faction (kept fresh by
the TSM desktop app) comes **first** for every item, in the tooltip and in every ranking, profit and crafting figure. Only
your own scan from the last **30 minutes** beats it, since you saw the auction house after TSM's last data. When TSM
has no value for an item, the order above applies unchanged. It is read through TSM's public API
(`TSM_API.GetCustomPriceValue`) only.

- Default: TSM's **minimum buyout** (`DBMinBuyout`, the lowest auction at TSM's last data). When nothing was listed, its
  **market value** (`DBMarket`) fills in. The tooltip says which one: `TSM min buyout` or `TSM market`.
- `/ahp tsm market` asks the market value first instead; `/ahp tsm min` goes back. `/ahp tsm off` and `/ahp tsm on` turn it
  off and on. The setting is saved.
- TSM's API gives no listed count, so none is shown for a TSM price.

### Market value without TSM

Without TSM, the price feed (through the updater) brings AH Profit's own **14-day market value**, worked out on the server
the way TSM's AuctionDB does it: per hourly snapshot, the cheapest 15-30% of what is listed, outliers dropped, averaged;
then a weighted average over 14 days with recent days counting most. It is the **default** price without TSM and takes
TSM's place in the order (only your own scan from the last 30 minutes beats it); the tooltip says `market value`.
`/ahp tsm min` uses the lowest listing instead, `/ahp tsm market` goes back, `/ahp tsm off|on` toggles it. Deals, the
undercut check on your auctions and the price-history graph always use the lowest listing (with TSM: its minimum buyout),
since they compare against what you can buy or sell right now.

With [Auctionator](https://www.curseforge.com/wow/addons/auctionator) installed, a price it saw today is used when
neither you nor the guild has scanned the item, or the newest such scan is more than 24 hours old (before the bundled
feed). Auctionator is not asked for an item missing from a complete scan of yours or the guild's made since
Auctionator's day began. It is read through Auctionator's public API only; its listed count is not known, so none is shown.
Auctionator fixes its day when it loads, so after midnight its new scans are not used until you `/reload`. Its source label is `Auctionator, today`, not a minute-precise timestamp.

### Optional: hide Auctionator's separate price rows

AH Profit cannot hide another addon's output. Relabelling its own lines does **not** remove Auctionator's separate `Auction` or `Vendor` rows, move AH Profit into those rows, or change Auctionator's configuration.

Keep Auctionator enabled: its scanning, history and AH Profit's optional price fallback depend on it. Its `Auction` and `Vendor` tooltip rows are two separate checkboxes under **Auctionator options → Tooltips** (wording depends on your locale); you may turn off either or both yourself. Hiding its Vendor row removes the second vendor value, since AH Profit already shows one; on some clients Auctionator's vendor row also replaces the game's Sell Price line, so that line may reappear. Check this in game. Check the active profile first: each checkbox is a persistent preference for the character when per-character settings are active, otherwise it is account-wide. The Auction checkbox also gates Auctionator's pet and reagent auction tooltip features, not just one item. Other Auctionator settings (disenchant, mean, age, Shift-stack, scanning, shopping, data) are not involved. Mean and age have separate controls, so this is not a promise to remove every auction-related line.

To undo it, re-enable the same checkbox in the same profile; Auctionator's row returns. AH Profit never sets or restores that preference, including when disabled or unloaded. Hiding Auctionator's tooltip rows does not disable AH Profit's optional public-API price fallback; `/ahp auctionator on|off` controls that fallback separately. The combined display still needs an in-game check of tooltip callback order and other addons.

## Other features

| Command | What it does |
|---|---|
| `/ahp` | Status |
| `/ahp farm` | Gold farming window: gathering, mobs, fishing and crafting ranked for your level and professions, with map pins |
| `/ahp bags` | What to auction and what to vendor from your bags and bank |
| `/ahp deals` | Auctions below vendor price, and items well under their usual price (from your own scans once they cover 5 days, else the bundled history) |
| `/ahp recipes` | Profit per craft for the recipes you know |
| `/ahp auctions` | Your own auctions: what you get if they sell, who is undercut |
| `/ahp session` | Measured coin and items for a farming session |
| `/ahp scan`, `/ahp scan stop` | Start or end a scan |
| `/ahp auto on` / `off` | Scan by itself when the auction house opens |
| `/ahp sync on` / `off` | Guild sharing |
| `/ahp auctionator on` / `off` | Use Auctionator's prices when yours are missing or old (on by default when Auctionator is installed) |
| `/ahp share` | Send your scanned prices to the guild now |
| `/ahp on` / `off` | Tooltip lines |
| `/ahp cut 5`, `/ahp cut 15` | The auction house cut in percent |
| `/ahp keep <item>`, `/ahp unkeep <item>` | Never (or again) suggest this item when the bags are full |
| `/ahp bagfull <0-20>`, `/ahp bagfull off` | Warn when this many general bag slots are left (default 0) |
| `/ahp progress on` / `off` / `reset` | The scan progress window (on by default; off = chat lines only); `reset` puts it back in the centre. Any auction house search not sent by the scan stops it; a Favorites answer is rejected unless it covers half the house |

**Bags full:** when your bags are full (the game's "Inventory is full", or no free slot left), a small window says
what to do: first a free fix (merge two partial stacks), otherwise the least valuable slot to destroy, in a bag the
item can go into (herb, mining and other special bags only count for their own items). A slot's value is its count
times the vendor price, or the auction price after the cut when that is higher and the item is not bound; grey items
come first, unknown values last. Quest items, quest starters, the hearthstone, keys, tools, your class reagents,
food and potions (unless grey), non-grey items with a readable Use effect (recipes excepted), equipment-set items, bound items without
a vendor price and your keep list are never suggested. Cozy Sleeping Bag is always protected, even if the client's
item-spell lookup is missing or fails; for other Use items, an unavailable or failed lookup leaves the existing
protections unchanged. With the loot window open it compares the drop with that slot ("Drop is worth 45s, your cheapest slot is
2s"). **Show** opens your bags and marks the slot, **Keep** adds the item to the keep list. It only advises.

The addon never buys, sells, lists or moves anything, and never destroys an item.

It also keeps, in its saved variables, records for tools outside the game (the Relax Coach Farming page reads them):

- **Gold ledger:** per character and day, the money in and out by source (vendor, repair, auction house, mail, trade,
  trainer, flight, quest, loot, other), taken from the change of your money and the window that was open. 180 days, up
  to 50 characters. Days are UTC days, like the price history.
- **Sessions:** each farming session you stop with `/ahp session stop` (or the Stop button): character, zone where it
  started, time, coin by source, the items gained and used, nodes gathered. The last 100.
- **Item names:** the name and vendor price of the items in your bank, your auctions and your sessions, once the game
  has loaded them. Up to 5,000 items.

## Install

1. Download `AHProfit-x.y.z.zip` from the latest release.
2. Copy the `AHProfit` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Restart the game, or type `/reload`.

## Limits

- Guild-shared prices are taken as sent: the addon cannot tell a real scan from made-up numbers. Scans timed more than 5 minutes ahead of your clock or more than 12 hours old are refused, received prices older than 12 hours are dropped at the next received scan or reload, and only your own scans are ever passed on.
- The farm window's drop data and the price history are a snapshot from the release, for Alliance. Its auction prices are the snapshot's too, except for items where the addon's own price for the item (your scan, a guild member's or the bundled feed, as the tooltip shows it) is newer: those use it. Your own scans also keep a daily history (21 days, up to 10,000 items per auction house) that the deals use first; it is stored compactly (one short string per item), about 1 MB for a house of 6,000 items scanned in full every day.
- Tested against a mock game client only (see below).

## Tests

Lua 5.1, from the repository root:

```sh
for t in harness ui_test sync_test extra_test ledger_test bagfull_test bagkeep_test progress_test writs_test; do lua5.1 test/$t.lua; done
```

## License

MIT
