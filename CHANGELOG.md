# Changelog

## 0.2.0

- One scan is now enough. When Auctionator finishes a full scan, PawnBroker reads the price of each random-suffix version from it, for every level. Scan suffixes is still there to refresh prices between full scans.
- Gear in your bags counts as yours. A plan doesn't buy it again, only buys what beats it, and tells you when something in your bags is better than what you wear.
- Plans can buy both rings, both trinkets, or a one-hander and an off hand together. That includes a pair that only beats your two-hander when you use both.
- If you show two or more scales in Pawn, a dropdown in the window picks which one to plan with. Each character keeps its own choice.
- A unique item you already have isn't bought again.
- If more than a tenth of the items don't load, the window says the plan is incomplete instead of "Plan ready." and leaves your Auctionator shopping list alone.
- Searching the AH during Auctionator's full scan cuts that scan short. PawnBroker now keeps the suffix prices it had instead of dropping most of them, and its window asks you to scan again.
- Plans follow Pawn's "Don't show upgrades for 1H items" and "2H items" boxes.
- A plan that buys nothing empties the Auctionator shopping list. It used to leave the last plan's items there.

## 0.1.2

- Plans and suffix scans now wait for the game to load the items they need, and ask again for any it drops. Before, a plan could start with most of the AH missing and planning again didn't help. If the game sends nothing for 3 seconds, the plan carries on without the rest and says how many items didn't load.
- A full scan on another character's AH, or one you cut short by closing the AH, no longer leaves a plan with only a few items to choose from.
- A budget with a space in it, like `1g 50s`, now counts in full. It used to plan with just the 50s. An amount missing its unit, like `1g50`, now shows the budget help instead of planning with 1g.
- An item, or a set of items, that costs almost exactly your budget is no longer left out of the plan.
- If you change the budget while a plan is running, the new plan runs next instead of being ignored. The same goes for the plan after a suffix scan.
- Changing your Pawn scale's weights now always changes the next plan's scores.
- Items without stats, such as trinkets with only a use effect, no longer count as "didn't load".
- The window remembers its budget, Levels above and Net cost after a reload, so `/pb scan` and the Plan button use them.
- If you close the window while a plan is running, it stays closed.
- Stopping a suffix scan early says it was still preparing, not "stopped at -1/0".
- Planning uses less memory, most of all for the first plan after you log in.

## 0.1.1

- If Pawn reports an addon it can't work with, `/pb` tells you to check `/pawn` instead of planning with wrong scores. Pawn added this check in 2.14.5.
- Suffix prices are now saved per realm and faction, because each faction has its own AH. Run Scan suffixes again on each character. Prices saved by 0.1.0 aren't used any more and are cleared after 7 days.

## 0.1.0

First public version.

- `/pb` plans the upgrades with the most Pawn gain that fit your budget, from your latest Auctionator scan.
- Each upgrade shows its net cost: the AH price minus what a vendor pays for it.
- Upgrades that sell to a vendor for nearly what they cost get their own list. `/pb near 10s` changes the limit from the default 5s, and `/pb near off` hides the list.
- `/pb net`, or the Net cost box, plans by net cost instead of AH price.
- `/pb scan` prices each version of random-suffix items with the AH open.
