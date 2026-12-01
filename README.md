<p align="center"><img src="assets/logo.svg" alt="Jdru Postmortem" width="420"></p>

# Jdru Postmortem

After a PvP fight, see what the enemy used on you.

When a fight with an enemy player ends, a small popup offers a breakdown: what they cast and what it did to you. For **WoW: Forever**.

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
- **The fight:** who was in it, what they did in order (casts, buffs, heals, debuffs and hits on you, and your last hits by spell if you died), then a damage meter of you and each enemy. Tick **Your attacks** to add yours to the log, in one timeline. 0.0s is when combat started. With several enemies, click one at the top to show only them. Click a section's title to fold it.
- **Move the popup:** drag it, or type `/pm move` to show it first. The minimap button's right-click menu can pin it or put it back.
- **The minimap button:** drag it around the edge. Its right-click menu can pin it.
- **More info:** with Jdru ClassCodex installed, clicking a spell opens that class in it.

## Options

Go to **Options > AddOns > Jdru Postmortem** or type `/pm options`.

## Commands

| Command | What it does |
|---|---|
| `/postmortem` | Opens or closes your fights (`/pm` for short) |
| `/pm test` | Shows a made-up fight |
| `/pm toast on`, `/pm toast off` | Turns the popup on or off |
| `/pm move` | Shows the popup so you can drag it |
| `/pm export` | Copies the open fight, or the last one, as JSON |
| `/pm clear` | Removes all saved fights |
| `/pm diag` | What the game lets the addon see, for bug reports |
| `/pm options` | Opens the options panel |

## Is something wrong?

- **No fights appear.** Turn on the game's own damage meter: the addon reads it.
- **Old fights say "Hidden spell".** The game hides enemy spells, so they can be shown but not saved. After a `/reload` only the time and the caster are left.
- **An instant spell is missing.** The game only tells addons about enemy casts with a cast time. Some instant ones show as a debuff, a buff or a hit.
- **A cast is missing.** Casts only show for your target, your focus and enemies with a nameplate.
- **Something else?** Type `/pm diag` and include the text in your report.

The last 20 fights are saved on your computer, with the enemies' names.

## Links

- [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem)
- [GitHub](https://github.com/jdrudev/jdru-postmortem)
- [Report a problem](https://github.com/jdrudev/jdru-postmortem/issues)
