# FFXII: The Zodiac Age - Battle Spacing

This is a work-in-progress mod for FINAL FANTASY XII THE ZODIAC AGE (PC) that stops your party members and enemies from
awkwardly clumping up in battle. It also makes ranged, melee and magic users stand differently, with the spacing in Final
Fantasy XIII's battles as a guide.

- **Everyone:** party members and enemies who attack the same target spread out around it, mostly while they run in.
- **Ranged weapons:** bows, guns, crossbows and hand-bombs aren't used right next to the target. Whoever has one steps back
  first, to about 4.5 metres with a bow. If the enemy keeps following, they shoot anyway after a short wait.
- **Magic:** whoever casts a spell with an enemy close by steps back while it charges, but stays in range.
- **Melee:** whoever fights up close drops back between two blows and steps in again for the next one, if there's enough time.
  Whoever the target is attacking stays where they are. The steps get a little longer in long fights.
- **Your party leader** steps back too, but only while you aren't moving them. Moving them always comes first.

## Ranged and magic users are slightly nerfed

They keep a minimum distance, so they sometimes spend time stepping back before they attack. Enemies with ranged weapons or
magic follow the same rules, unless you turn that off below.

## Known issues

- This is an early version, tested in a handful of areas. Distances may still change.
- In narrow places there may be no room to step back. They then attack from where they stand.
- Very large enemies don't move.

## Companion mods

These are separate mods that go well with this one. None of them needs the others.

- [Immersive Camera](https://github.com/moonanon/ffxii-immersive-camera): changes the overworld and battle cameras to be more reminiscent of Final
  Fantasy XIII and later games.
- [Battle Queue](https://github.com/moonanon/ffxii-tza-battle-queue): lets you queue up commands for each party member in battle.
- [Battle Music](https://github.com/moonanon/ffxii-tza-battle-music): gives normal fights their own battle music.
- [Hybrid Job Titles](https://github.com/moonanon/ffxii-tza-job-combination-titles): shows one title for a character's two jobs.

## Installation

You need the Steam version of the game (1.0.4.0) and:
- [FF12 External File Loader](https://www.nexusmods.com/finalfantasy12/mods/170)
- [FF12 LUA Loader](https://www.nexusmods.com/finalfantasy12/mods/171) 1.9.8 or later

1. Click **Code** at the top of this page, then **Download ZIP**.
2. Copy the `x64` folder from it into the game folder (the one with `FFXII_TZA.vbf`), so the script lands at
   `x64/scripts/BattleSpacing.lua`.
3. Restart the game. If your game build differs, the mod changes nothing and logs why in `x64/hook.log`.

Uninstall by deleting `x64/scripts/BattleSpacing.lua` and `x64/scripts/battle_spacing`.

## Settings

At the top of `x64/scripts/BattleSpacing.lua`. Restart the game after changing them.

| Setting | Default | What it does |
|---|---|---|
| `MOVE_ENEMIES` | `true` | `false` leaves enemies alone |
| `MOVE_LEADER` | `true` | `false` leaves your party leader alone |
| `MELEE_BACK` | `true` | `false` keeps melee users at the target between blows |
| `RECORD` | `false` | For debugging: `true` writes where everyone stands in a fight to `x64/scripts/config/BattleSpacing.csv` |

## Development

- `tools/deploy.sh "<game folder>"` installs a working copy (`--remove` uninstalls).
- Tests: `lua tests/run.lua` (Lua 5.4). `tests/hook_test.sh` runs the hook against your own `FFXII_TZA.exe`; it needs builds
  of AsmJit and AsmTK.

## AI disclosure

This mod was made with an AI coding assistant, which wrote most of the code, tests and documentation. I decide what the
mod does and how it should feel, and play-test it in the game.

## Credits

- **ffgriever** for the FF12 External File Loader and FF12 LUA Loader.
- **Xeavin** for the LUA Loader documentation.

An unofficial fan project, not affiliated with or endorsed by Square Enix. FINAL FANTASY is a trademark of Square Enix.
You need your own copy of the game; no game files are included.
