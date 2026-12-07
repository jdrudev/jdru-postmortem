<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.png">
    <img src="assets/logo.png" alt="Jdru Postmortem" width="420">
  </picture>
</p>

# Jdru Postmortem

After a PvP fight, see what the enemy used on you.

When a fight with an enemy player ends, a small popup offers a breakdown: what they cast and what it did to you. For **WoW: Forever**.

<p align="center"><img src="assets/fight.png" alt="A fight: you, three enemies and the log of what they did" width="644"></p>

## Features

### The popup

Appears after a fight with an enemy player: who it was, how long it lasted and how long you were controlled. Fights with only mobs are ignored.

<p align="center"><img src="assets/popup.png" alt="The popup: you died to Brrtram Postmort" width="295"></p>

### The fight

- **Damage:** you at the top, then every enemy with the damage each way. Press **+** for spells. An enemy who cast, buffed or healed near you but did no damage either way (a healer keeping your attacker up, say) shows as "Seen, no damage". Outside battlegrounds and arenas only.
- **The log:** casts, buffs, heals, debuffs, crowd control and hits on you, in order, plus attacks that didn't land (dodged, parried, immune...) with how many in a row. If you died, your last hits by spell, with who landed each in their class colour, crits, what was absorbed, blocked or resisted, damage over time, hits from mobs, and the overkill. Orange marks what happened while you were controlled, roots included.
- **Your attacks:** tick the box to see your casts and hits alongside, in one timeline. Each row is on the side of whoever acted: theirs on the left, yours on the right, so their attack you dodged is on the left and your attack they dodged is on the right. Hover over a hit or a dodge for more.
- **One enemy at a time:** with several enemies, click one to see only their log, the hits nobody is known for, and your attacks while you had them targeted.
- **Pets:** their last hits are credited to their owner, when only one enemy fits.

### Your fights

Your last 20 fights, with who was in them and how they ended. A duel shows as **Won duel** or **Lost duel**.

### Share a fight

Press **Export** in a fight to copy it as text, and send that to a friend. They press **Import** in their fight list (or type `/pm import`), paste it, and the fight opens in its own window. An imported fight isn't saved and doesn't count towards their stats or rivals. Spells the game hid can't be shared.

<p align="center"><img src="assets/fights.png" alt="The fight list" width="485"></p>

### Rivals

An enemy player you've fought twice or more gets an icon after their name. It gets meaner the more you fight. Hover over them for your record: a win is your killing blow or a duel you won, a loss is theirs or their pet's, or a duel you lost.

| Fights | Title |
|---|---|
| 2 | Rival |
| 3 | Grudge |
| 5 | Nemesis |
| 10 | Archenemy |

### Titles

Your title sits on a banner on top of the fight list. It's your rank, and it goes up and down with how your fights go. Kills of players far below your level don't count. Hover over the banner for the whole ladder, and click it for your stats.

| Ladder, best first |
|---|
| Local Legend |
| Public Menace |
| Slightly Dangerous |
| Perfectly Balanced |
| Good Sport |
| Professional Victim |
| Just Passing Through |

Sometimes you also earn a **secret title**, for how you've been fighting lately. It shows under your rank, and hovering over the banner says what earned it. What the others are, and how to get them, is for you to find out. A new title is announced in your chat, and the banner flashes.

Keep killing players 10 or more levels below you and you become a **Certified Chicken**: it replaces your rank and any secret title, and Postmortem's icon turns into a chicken until you earn your way out. Each of those kills clucks, which you can turn off in the options. Levels count as they were in that fight.

### Stats

Your record, your duels, your nemesis, the scariest class, what hit you hardest, how long you spent controlled and more, over all your fights. Duels don't count as kills or deaths, so they don't change your title.

<p align="center"><img src="assets/stats.png" alt="The stats page" width="444"></p>

### Friends

Friends who have Postmortem too, in-game or on Battle.net, show with their titles and secret titles under the **Friends** bookmark on the right of the fight list. When you log in, Postmortem says hello to your friends online and theirs answer. When one of them earns a new title, it says so in your chat. Only you see that line: nothing is posted to party, guild or whispers.

When a player kills one of them outside an instance, you get a popup: who killed them, their level and class, and where. Click it for a pin on the map where they died. If you've fought the killer yourself, hover over it for your record. Your own popups come first, and none shows in combat: up to three wait their turn, and one older than two minutes is dropped.

Friends count towards a couple of secret titles too.

You can stop sharing your titles or your deaths, or hide friends' new titles from your chat, in the options. Only friends are listened to, and nothing is sent in combat.

## Install

Get it from [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem).

To install it by hand, download the zip from
[GitHub releases](https://github.com/jdrudev/jdru-postmortem/releases) and copy
the `JdruPostmortem` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Using Postmortem

- **After a fight:** click the popup to open the fight, or right-click to dismiss it.
- **Past fights:** click the minimap button or type `/postmortem`, then click a fight.
- **In a fight:** press **+** for spells, and click an enemy to show only them. 0.0s in the log is when combat started.
- **Fights, stats and friends:** the bookmarks on the right of the fight list switch between them.
- **Your title:** hover over the banner on top of the fight list for the ladder, and click it for your stats.
- **Move the popup:** open Edit Mode and drag the pink box marked "Postmortem: Popup". The **Jdru addons** box under the Edit Mode window hides it there if it's in the way. **Reset popup position** on the options page puts it back.
- **The minimap button:** drag it around the edge. Pin it, or hide it, on the options page or from its right-click menu.
- **More info:** with Jdru ClassCodex installed, clicking a spell opens that class in it.

## Options

Go to **Options > AddOns > Jdru Postmortem**, click the cog at the top of any Postmortem window, or type `/pm options`.

## Commands

| Command | What it does |
|---|---|
| `/postmortem` | Opens or closes your fights (`/pm` for short) |
| `/pm test` | Shows a made-up fight, with a few more in your fight list. Your saved fights aren't touched |
| `/pm test chicken` | Made-up fights that earn the Certified Chicken title. Your saved fights aren't touched |
| `/pm test friend` | Shows a made-up friend dying where you stand |
| `/pm toast on`, `/pm toast off` | Turns the popup on or off |
| `/pm export` | Copies the open fight, or the last one, as JSON |
| `/pm import` | Shows a fight someone shared with you. It isn't saved |
| `/pm clear` | Removes all saved fights, rivals and stats |
| `/pm meter` | Turns the game's damage meter on, which Postmortem needs |
| `/pm nameplates` | Turns enemy nameplates on, so more enemy casts are seen |
| `/pm diag` | What the game lets the addon see, for bug reports |
| `/pm options` | Opens the options panel |

## Is something wrong?

- **"Fight not recorded" or no fights appear.** Postmortem reads the game's damage meter. Click **Turn on** in your fights, or type `/pm meter`. If the game won't allow it, turn it on in the game's options.
- **Old fights say "Hidden spell".** The game hides enemy spells, so they can be shown but not saved. After a `/reload` only the time and the caster are left.
- **An instant spell is missing.** The game only tells addons about enemy casts with a cast time. Some instant ones show as a debuff, a buff or a hit.
- **A cast is missing.** Casts only show for your target, your focus and enemies with a nameplate. With enemy nameplates off, your fights, each fight and the options page say so, with a button to turn them on (or type `/pm nameplates`).
- **A bubble or other defensive is missing.** In combat the game hides enemy buffs from addons. The fight says when that happened. Immune hits on a paladin or mage are marked as a likely bubble or Ice Block.
- **Something not working?** Tick **Report all errors** at the bottom of the options page, and have BugSack on (or type `/console scriptErrors 1`). Every error the addon catches then shows, ready to copy into a report.
- **Something else?** Type `/pm diag` and include the text in your report. It starts with your version, which the window titles show too.

The last 20 fights are saved on your computer, with the enemies' names. Your stats and your record against each enemy player are kept until you clear them. Friends' titles aren't saved. Whether a fight had a friend with Postmortem in your group, or avenged one, is saved with the fight. When a player kills you, your friends with Postmortem are sent their name, level and class, and where you died, unless you turn that off.

## Links

- [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem)
- [GitHub](https://github.com/jdrudev/jdru-postmortem)
- [Report a problem](https://github.com/jdrudev/jdru-postmortem/issues)
