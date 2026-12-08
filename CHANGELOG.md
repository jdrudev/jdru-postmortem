# Changelog

## 0.4.0 (beta)

- **Richer death log:** each of your last hits names who landed it in their class colour, and marks crits, crushing and glancing blows, what was absorbed, blocked or resisted, damage over time, and hits from mobs. Falling damage has its own icon. Your killer is matched more reliably.
- **Duels:** a duel shows as **Won duel** or **Lost duel** in your fights, the popup and your record against that player, with a Duels row on the stats page. Duels don't count as kills or deaths, so they don't change your title.
- **Seen, no damage:** an enemy who cast, buffed or healed near you without doing any damage either way, like a healer keeping your attacker up, is listed in the fight.
- **Enemy nameplates:** with them off, most enemy casts are missed. Your fights, the fight window and the options page now say so, with a **Turn on** button, or type `/pm nameplates`.
- **`/pm test`** fills your fight list with a few made-up fights: a duel won, a duel lost, a kill with a healer standing by, and a fight nobody died in.

## 0.3.0 (beta)

- **Bookmarks:** Fights, Stats and the new Friends page are bookmarks on the right of the fight list, like the spellbook's.
- **Friends:** friends who have Postmortem show on the Friends page with their titles. When a player kills one of them outside an instance, a popup says who, their level and class, and where; click it for a map pin. Both can be turned off in the options. `/pm test friend` shows one.
- **Share a fight:** **Export** in a fight copies it as text. A friend pastes it into **Import** in their fight list, or `/pm import`, and it opens in its own window. Imported fights aren't saved.
- **The popup moves in Edit Mode** in a pink box named "Postmortem: Popup", like the game's own frames, and a **Jdru addons** box under the Edit Mode window can hide it there. It no longer drags about at other times. `/pm move` and pinning the popup are gone; **Reset popup position** is on the options page.
- **The popup's new look:** the game's tooltip frame, with a glow and an edge in the enemy's class colour.
- **The minimap button** can be pinned from the options page as well as from its menu, and its menu is drawn like the tooltip.
- **A cog in every window** opens the options page.
- **Options in combat:** the options page can't open in combat, and now says so instead of doing nothing.
- **Report all errors:** a box at the bottom of the options page, for bug reports. Ticked, every error Postmortem catches shows in BugSack or the error display.

## 0.2.1 (beta)

- **Out of the way in combat:** the fight window and the copy box close when combat starts and come back when it ends, as the popup already did. The "Fight not recorded" popup and `/pm move` come back too.
- **Lighter in battlegrounds:** enemy buffs are read from what the game says changed, instead of every buff on every nameplate each time one changes.
- **Placing the popup** with `/pm move` keeps it pinned if it was.
- Postmortem is listed under Jdru in the addon list.

## 0.2.0 (beta)

- **Attacks that didn't land are in the log:** dodged, parried, blocked, missed, resisted, immune and more, on you or on an enemy, spells included. Hits partly blocked, absorbed or resisted say so. Several in a row become one line, such as "Immune x4".
- **Your hits:** with **Your attacks** ticked, your hits on them show on your side too, auto attacks included.
- **Likely bubbles:** an enemy paladin being immune is marked as a likely bubble, and a mage as a likely Ice Block. A rogue's Nature hit on you is marked as a likely poison, and a paladin's Holy hit as a likely seal.
- **Clearer log:** each row is on the side of whoever acted, and says who did what to whom ("Hit you", "You dodged", "Lassim parried"). Hover over a hit or a dodge for more.
- **Hidden buffs:** in combat the game often hides enemy buffs from addons, so a bubble or other defensive can be missing from the log. The fight now says whose buffs were hidden.
- **Certified Chicken:** kill enough players 10 or more levels below you and you get this title, above all others. Postmortem's icon turns into a chicken while you hold it, and each of those kills clucks (you can turn that off in the options). Only fights from this version on count, as it now saves your level with each fight. `/pm test chicken` shows it without anyone getting hurt.
- **Version in the title:** every Postmortem window shows its version, and so does `/pm diag`.

## 0.1.1 (beta)

- Nothing you'll notice: a small code tidy and release housekeeping.

## 0.1.0 (beta)

The first release. It's a beta, so tell me what breaks.

- **A popup after each fight with an enemy player:** who it was, how long it lasted and how long you were crowd controlled. Click it for the fight.
- **The fight:** you and every enemy, with the damage each way. Press **+** for the spells behind it.
- **The log:** their casts, buffs, heals, debuffs, crowd control and hits on you, in order. If you died, your last hits by spell, with the overkill. Tick **Your attacks** to add yours.
- **One enemy at a time:** click an enemy to see only them, and your attacks while you had them targeted.
- **Rivals:** players you keep meeting get an icon after their name, from Rival to Archenemy. Hover over them for your record.
- **Stats:** your record, your nemesis, what hit you hardest and more, over all your fights. You also get a title.
- **Your fights:** the last 20, from the minimap button or `/postmortem`. Export one as JSON with `/pm export`.
- **Damage meter check:** Postmortem needs the game's damage meter, and tells you if it's off. `/pm meter` turns it on.
