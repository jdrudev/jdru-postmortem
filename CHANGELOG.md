# Changelog

## 0.2.0 (beta)

- **Attacks that didn't land are in the log:** dodged, parried, blocked, missed, resisted, immune and more, on you or on an enemy. Several in a row become one line, such as "Immune x4".
- **Likely bubbles:** an enemy paladin being immune is marked as a likely bubble, and a mage as a likely Ice Block.
- **Hidden buffs:** in combat the game often hides enemy buffs from addons, so a bubble or other defensive can be missing from the log. The fight now says whose buffs were hidden.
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
