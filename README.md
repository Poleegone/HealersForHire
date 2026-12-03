# Healers for Hire

Hire healers for dungeons on WoW: Forever, for gold. Healers list their prices, buyers book them, split the bill and keep wishlists that everyone on the run can see. Type `/h4h` or click the minimap button.

## For buyers
- **Browse** lists healers. For each one it shows class, spec, prices, whether they're Available, Busy (with an estimated "next free" time) or Away, and their ratings. Filter by dungeon, price, online, available or favorites, and sort by recommended, price, rating or newest.
- Pick a healer to see their prices, their loot rule, their queue and the **wishlists on their current runs**, so you can see which items are already wanted.
- **Book** them:
  - Choose a dungeon. Per-hour and per-boss prices ask how many hours or bosses; "make an offer" prices ask for your offer.
  - Choose **who pays**: *I'll cover it*, *Split evenly* or *Custom shares*. Players you add get a chip-in card. If they decline or don't have the addon, their share falls back to you.
  - Add items to **your wishlist**. Click the box, then shift-click item links (bags, chat, NeedRoll, the Adventure Guide), drag items in, or paste links. There's no limit.
- **Payment is upfront.** Trade your share to the healer and click *I've sent it*. Only the healer can mark a payment confirmed.
- The organizer invites the healer to the group.
- Favorites are sorted first, and you get a toast when one advertises. Block anyone from Browse. Contracts keeps a history of your runs.

## For healers (Priest, Druid, Paladin, Shaman)
- **My Post**: set your status, spec, a tagline and, for each dungeon you offer, a price (per run, per hour, per boss, or make an offer) and an estimated run time (used for queue times). You can require Master Loot on your runs.
- **Advertise**: each click sends **one** message to the next destination in turn: the community's #listings channel, then Services, then LookingForGroup. Each destination waits at least 90 seconds between adverts, and any two adverts are at least 30 seconds apart. `/h4h ad` does the same as the button.
- **Requests** arrive as toasts. Accept or decline (with a reason). While you're busy, accepted bookings join a **queue** with estimated start times. Start sets you Busy; Complete sets you Available again and moves the next group in the queue to Accepted.
- **Payments**: when a trade with a contract member completes, a toast offers "Received 25g from Bob -> apply to #c7f3?". One click records it and, if that setting is on, sends one receipt line to party chat. You can also confirm a payment by hand. A contract becomes Ready once it's paid in full and you're grouped with the organizer.
- **Complete** posts a receipt to the community's #ledger channel (one message), which lets members rate the run.

## Wishlists and the loot pact
- The healer wishlists and rolls like the buyers. Everyone on a run sees everyone's wishlist.
- **The pact**: Need only on items on your own wishlist. Items wished by more than one player are Need-rolled between the wishers.
- During a run:
  - **Group loot**: a strip under each roll frame says who should Need ("Contested: You, Ana -> wishers Need").
  - **Master loot**: a panel beside the loot window says who each wishlisted item belongs to. Contested items get a *Call roll* button that sends one party line.
  - The addon never clicks Need, Greed or Pass, and never hands out items.
- **Broken pacts**: a member who Needs on and wins an item they didn't wishlist but another member did, or who receives it under master loot, is recorded on the contract.
  - If the game allows trading looted items for 2 hours, they're prompted to hand it back, and doing so clears the record.
  - After the run, the healer or organizer can post the record to the **Pact Record** with a click.
  - An optional setting blocks such players automatically.

## The community
Listings, receipts, ratings and the Pact Record live in the **"Healers for Hire"** WoW community (Guild & Communities), in two channels: **#listings** and **#ledger**.
- Join with an invite link from a member. The addon never joins or creates communities for you.
- **Community owner**: create the community and two channels named `listings` and `ledger`. If you use other names, set them in Settings.
- The server records who wrote each community message, so every client checks these rules:
  - a **receipt** counts only when its author is the healer it names;
  - a **rating** counts only when both rater and rated are named in that receipt, one per rater per run (the latest wins);
  - a **pact record** counts only when posted by that run's healer or organizer, about another player named in the receipt. It holds no free text. The player it's about can **reply**, a hand-back the healer confirms **clears** it, and it stops counting after **90 days**.
- Counts are shown as "unverified": nothing stops alts from vouching for each other.

## Rate limits and Terms of Use
- **Gold only.** Selling services for real money breaks Blizzard's Terms of Use. Taglines, notes, replies and ratings mentioning money, payment apps or crypto are refused.
- **Every message other players can read is sent by one click (or a typed command), one message per click.** That covers adverts, community posts, receipts, ratings, pact records and party lines. Adverts have enforced cooldowns that can be raised but never lowered. Nothing is posted on a timer, and nobody is whispered visibly without a click.
- No gameplay automation: the addon never invites, rolls, trades, accepts trades or moves gold. Invite, Accept and Confirm are buttons, and the trade window is only read.
- **Hidden addon messages** use whispers, party and guild only. Forever's servers refuse addon messages on custom chat channels, and the addon doesn't try to get around that.
  - All of them go through one queue: a burst of 4, then one every 1.25 seconds (the game allows 10, refilled at one per second). The queue waits during lockdowns and backs off when throttled.
  - Detail requests are limited to one per healer per minute and six a minute overall.
  - Incoming messages are limited to 16 per sender per 10 seconds and checked field by field.
- No protected functions, no combat log, and secret values are never compared or stored.
- Data stays in `WTF\Account\<account>\SavedVariables\Healers.lua` (and the per-character file).

## Commands
| Command | Does |
|---|---|
| `/h4h` or `/healers` | Open or close the window |
| `/h4h post`, `contracts`, `record`, `settings` | Open a page |
| `/h4h ad` | Advertise to the next destination (one message) |
| `/h4h welcome` | Show the introduction again |

## Files
| File | What it is |
|---|---|
| `Core.lua` | Namespace, saved data, helpers, gold, RMT guard, events, slash commands |
| `Data/Dungeons.lua` | The dungeons, level ranges, boss counts and chat aliases |
| `Comm.lua` | Hidden addon messages: queue, chunking, inbound limits |
| `Community.lua` | The community: channels, history, presence, posting |
| `Ads.lua` | Building, cycling and reading adverts |
| `Market.lua` | Listings, details (Q/P), filtering and sorting |
| `Wishlist.lua`, `LootBanner.lua` | Wishlists, contested items, roll strip, master loot panel |
| `Contracts.lua` | Bookings: states, split shares, queue and the messages between members |
| `Ledger.lua` | Payments: trade detection, apply/confirm, party receipts |
| `Ratings.lua` | #ledger: receipts, ratings, pact records, validation and aggregation |
| `Violations.lua` | Loot pact detection, hand-backs, auto-block |
| `UI/` | Theme, widgets, window, pages, Book dialog, toasts, minimap button, welcome screen |
| `Media/Icon.tga` | The addon icon (addon list, window, minimap button, toasts) |
| `tools/test_addon.py` | Offline tests: four simulated clients under Lua 5.1 (`pip install lupa`, then `py tools/test_addon.py`) |
| `tools/make_media.py` | Makes the icon and the CurseForge page images (`pip install pillow`) |

`tools/` isn't included in the release zip.

## Releasing
Pushing a version tag packages the addon with the [BigWigs packager](https://github.com/BigWigsMods/packager) and uploads it to CurseForge and GitHub Releases:
```
git tag v1.0.1
git push origin v1.0.1
```
A tag containing `beta` or `alpha` (for example `v1.0.1-beta1`) is released as that type. The packager writes the tag into the `.toc` version. Without a tag, the version shows as `dev`.
