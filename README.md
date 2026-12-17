# Campfire

A between-quests planning companion addon for **WoW Forever**.

Campfire records your bags, bank (when open), gold, equipped gear, quest
log, professions, talents, XP and rested XP into SavedVariables. The game writes that file to disk on logout and `/reload`;
your own planning tools (an AI assistant, a spreadsheet, a script) read it
from there and help you plan quests, gear, professions, and auction-house
buys between sessions.

## What it does not do

- No automation or input simulation
- No combat or rotation advice in-game
- No network access (the addon sandbox has none)
- No client modification, memory reading, or overlays
- No ads, no donation asks in-game

Planning only, in the open. The code is short enough to read in one sitting.

## Install

1. Download `Campfire.zip` and unzip it.
2. Put the `Campfire` folder in
   `World of Warcraft/_forever_/Interface/AddOns/`
   (so the path is `AddOns/Campfire/Campfire.toc`).
3. Restart the game and enable Campfire on the character-select AddOns list.

## Use

- `/campfire` — record now and print a summary.
- `/campfire save` — record and `/reload`, which writes SavedVariables to disk.
- The **Campfire: Check All** button (top of screen) — one press records
  everything, prints a summary, and reloads to write the file to disk.
  Drag it anywhere — its position is saved.
- `/campfire button` — show/hide that button.

Data lands in
`WTF/Account/<account>/SavedVariables/Campfire.lua`
as `CampfireDB["Name-Realm"]` with `bags`, `bank`, `equipped`, `money`
(copper), `quests`, `professions`, `talents`, `xp`, `restedXP`, `level`,
`class`, and timestamps. Known `recipes` are recorded per profession once
you open that profession window.

## License

MIT. Free forever, visible code, per Blizzard's addon policy.
