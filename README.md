<p align="center"><img src="assets/logo.svg" alt="Jdru Postmortem" width="420"></p>

# Jdru Postmortem

After a PvP fight, see what the enemy used on you.

When a fight with an enemy player ends, a small popup offers a breakdown: what they hit you with, what they cast, how long you were controlled, and the combat log. For **WoW: Forever**.

## Install

Get it from [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem).

To install it by hand, download the zip from
[GitHub releases](https://github.com/jdrudev/jdru-postmortem/releases) and copy
the `JdruPostmortem` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Using Postmortem

- **Open it:** click the popup after a fight, or type `/postmortem`. Right-click the popup to dismiss it.
- **Summary:** how it ended, damage each way, time controlled, interrupts and your last moments.
- **Abilities:** every spell that hit you, filtered by core damage, big cooldowns, crowd control and more.
- **Timeline:** what the enemy cast, in order, including spells that didn't hit you.
- **Log:** the game's combat log, filtered to heals, casts, interrupts, buffs or debuffs.
- **More info:** with Jdru ClassCodex installed, clicking a spell opens that class in it.

## Options

Go to **Options > AddOns > Jdru Postmortem** or type `/pm options`.

## Commands

| Command | What it does |
|---|---|
| `/postmortem` | Opens or closes the last fight (`/pm` for short) |
| `/pm test` | Shows a made-up fight |
| `/pm toast on`, `/pm toast off` | Turns the popup on or off |
| `/pm export`, `/pm export csv` | Copies the last fight as JSON or CSV |
| `/pm clear` | Removes all saved fights |
| `/pm diag` | What the game lets the addon see, for bug reports |
| `/pm options` | Opens the options panel |

## Is something wrong?

- **Not every spell has a role.** The game hides which spells enemies cast, so the Timeline can show them but not sort them by role.
- **The Timeline or Log is empty on an old fight.** They can't be saved, so they're gone after a `/reload`.
- **A cast is missing.** Casts only show for your target, your focus and enemies with a nameplate.
- **No equipment.** It only shows when the game lets you inspect them.
- **Something else?** Type `/pm diag` and include the text in your report.

The last 20 fights are saved on your computer, with the enemies' names.

## Links

- [CurseForge](https://www.curseforge.com/wow/addons/jdru-postmortem)
- [GitHub](https://github.com/jdrudev/jdru-postmortem)
- [Report a problem](https://github.com/jdrudev/jdru-postmortem/issues)
