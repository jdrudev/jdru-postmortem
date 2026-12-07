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

- **Damage:** you at the top, then every enemy with the damage each way. Press **+** for spells.
- **The log:** casts, buffs, heals, debuffs, crowd control and hits on you, in order, plus attacks that didn't land (dodged, parried, immune...) with how many in a row. If you died, your last hits by spell, with the overkill. Orange marks what happened while you were controlled, roots included.
- **Your attacks:** tick the box to see your casts and hits alongside, in one timeline. Each row is on the side of whoever acted: theirs on the left, yours on the right, so their attack you dodged is on the left and your attack they dodged is on the right. Hover over a hit or a dodge for more.
- **One enemy at a time:** with several enemies, click one to see only their log, the hits nobody is known for, and your attacks while you had them targeted.
- **Pets:** their last hits are credited to their owner, when only one enemy fits.

### Your fights

Your last 20 fights, with who was in them and how they ended.

### Share a fight

Press **Export** in a fight to copy it as text, and send that to a friend. They press **Import** in their fight list (or type `/pm import`), paste it, and the fight opens in its own window. An imported fight isn't saved and doesn't count towards their stats or rivals. Spells the game hid can't be shared.

<p align="center"><img src="assets/fights.png" alt="The fight list" width="485"></p>

### Rivals

An enemy player you've fought twice or more gets an icon after their name. It gets meaner the more you fight. Hover over them for your record: a win is your killing blow, a loss is theirs or their pet's.

| Fights | Title |
|---|---|
| 2 | Rival |
| 3 | Grudge |
| 5 | Nemesis |
| 10 | Archenemy |

### Stats

Your record, your nemesis, the scariest class, what hit you hardest, how long you spent controlled and more, over all your fights. You also get a title. You may not like it: hover over it for the others.

Keep killing players 10 or more levels below you and you become a **Certified Chicken**: it beats every other title, and Postmortem's icon turns into a chicken until you earn your way out. Each of those kills clucks, which you can turn off in the options. Levels count as they were in that fight.

<p align="center"><img src="assets/stats.png" alt="The stats page" width="444"></p>

### Friends

Friends who have Postmortem too, in-game or on Battle.net, show with their titles under the **Friends** bookmark on the right of the fight list. When you log in, Postmortem says hello to your friends online and theirs answer.

When a player kills one of them outside an instance, you get a popup: who killed them, their level and class, and where. Click it for a pin on the map where they died. If you've fought the killer yourself, hover over it for your record. Your own popups come first, and none shows in combat: up to three wait their turn, and one older than two minutes is dropped.

You can stop sharing your title, or your deaths, in the options. Only friends are listened to, and nothing is sent in combat.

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
- **Move the popup:** open Edit Mode and drag the pink box marked "Postmortem: Popup". The **Jdru addons** box under the Edit Mode window hides it there if it's in the way. **Reset popup position** on the options page puts it back.
- **The minimap button:** drag it around the edge. Pin it, or hide it, on the options page or from its right-click menu.
- **More info:** with Jdru ClassCodex installed, clicking a spell opens that class in it.

## Options

Go to **Options > AddOns > Jdru Postmortem**, click the cog at the top of any Postmortem window, or type `/pm options`.

## Commands

| Command | What it does |
|---|---|
| `/postmortem` | Opens or closes your fights (`/pm` for short) |
| `/pm test` | Shows a made-up fight |
| `/pm test chicken` | Made-up fights that earn the Certified Chicken title. Your saved fights aren't touched |
| `/pm test friend` | Shows a made-up friend dying where you stand |
| `/pm toast on`, `/pm toast off` | Turns the popup on or off |
| `/pm export` | Copies the open fight, or the last one, as JSON |
| `/pm import` | Shows a fight someone shared with you. It isn't saved |
| `/pm clear` | Removes all saved fights, rivals and stats |
| `/pm meter` | Turns the game's damage meter on, which Postmortem needs |
| `/pm diag` | What the game lets the addon see, for bug reports |
| `/pm options` | Opens the options panel |

## Is something wrong?

- **"Fight not recorded" or no fights appear.** Postmortem reads the game's damage meter. Click **Turn on** in your fights, or type `/pm meter`. If the game won't allow it, turn it on in the game's options.
- **Old fights say "Hidden spell".** The game hides enemy spells, so they can be shown but not saved. After a `/reload` only the time and the caster are left.
- **An instant spell is missing.** The game only tells addons about enemy casts with a cast time. Some instant ones show as a debuff, a buff or a hit.
- **A cast is missing.** Casts only show for your target, your focus and enemies with a nameplate.
- **A bubble or other defensive is missing.** In combat the game hides enemy buffs from addons. The fight says when that happened. Immune hits on a paladin or mage are marked as a likely bubble or Ice Block.
- **Something not working?** Tick **Report all errors** at the bottom of the options page, and have BugSack on (or type `/console scriptErrors 1`). Every error the addon catches then shows, ready to copy into a report.
- **Something else?** Type `/pm diag` and include the text in your report. It starts with your version, which the window titles show too.

The last 20 fights are saved on your computer, with the enemies' names. Your stats and your record against each enemy player are kept until you clear them. Friends' titles aren't saved. When a player kills you, your friends with Postmortem are sent their name, level and class, and where you died, unless you turn that off.

## Links

- [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem)
- [GitHub](https://github.com/jdrudev/jdru-postmortem)
- [Report a problem](https://github.com/jdrudev/jdru-postmortem/issues)
