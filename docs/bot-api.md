# Writing a bot

A bot is one [Luau](https://luau.org) file that commands three puppets. It wins by destroying the enemy base. The game's screens call a bot with its three puppets a team.

```lua
puppets = { "tank", "ranger", "healer" }

function tick(game)
	for _, puppet in game.puppets do
		if puppet:safe_from_tower() then
			puppet:attack(puppet:nearest(game.enemies))
		else
			puppet:retreat()
		end
	end
end
```

- `puppets` names three different types of `tank`, `ranger`, `healer`, `assassin`, `mage`, `catcher`. Neither side sees the other's pick beforehand.
- `tick(game)` is called ten times a second, once per turn. It returns nothing: give orders by calling methods on your puppets.
- A puppet without an order stands still. It never attacks by itself.
- `puppets` and `tick` must be global: no `local` in front.

The five practice bots in [`bots`](../bots) are longer examples; [`brawler.luau`](../bots/brawler.luau) is the shortest.

## Where a bot lives

Each of your bots is a folder in `~/Library/Application Support/Tern/plugin-data/tern-puppet-league/bots` on a Mac, or in `~/.local/state/tern/plugin-data/tern-puppet-league/bots` on Linux:

| File | What it is |
| --- | --- |
| `bot.luau` | The bot. Only this file is loaded |
| `AGENTS.md`, `CLAUDE.md` | A short guide for an AI agent, with the paths on your computer filled in. The game writes both again whenever you open the agent |
| `NOTES.md` | How the bot should fight and what was tried. The game never overwrites it |

**The folder's name is the bot's name**; spaces are fine. Any other file is named after itself: `raider.luau` is the bot `raider`. The example bots are such files, and a single file in `bots` works too.

## The match

One lane, 4000 wide and 900 high. **You are always on the left and attack to the right**, whichever side you play; `x` grows toward the enemy, and `y` runs from 0 to 900. A puppet is 100 wide.

Each side has a tower at x = 900 and a base at x = 150 (the enemy's are at 3100 and 3850), both in the middle of the lane at y = 450. A base cannot be hurt while its own tower stands. Puppets begin, and come back, just in front of their base at x = 350; soldiers appear beside it.

- **Soldiers** come in waves of five per side (three melee, two ranged), the first after 3 seconds, then one every 20 seconds. They walk down the lane and fight what they meet: soldiers first, then the tower or base, then puppets, all within 400. They ignore a puppet hitting them as long as there is something else to fight. You do not command them. Each wave has 15 % more health and damage than the first wave for every wave before it.
- **Experience** goes only to the puppet that lands the killing blow. Puppets that all hit on the turn the victim dies share it equally, even if one of them dies on that turn too. Kills by soldiers and towers give nobody anything. A melee soldier gives 40, a ranged soldier 30, a puppet 100, plus 50 for every level it was above its killer (each of two killers gets half of what it alone would have got). When a tower falls, all three puppets of the other side get 150 each, whoever destroyed it. Bases give nothing.
- **Levels** come at 100, 260, 480 and 760 experience in total; 5 is the last. The rise in health is healed at once.
- **Towers** shoot one target until it dies or leaves their range. When they choose, they take the nearest soldier, and a puppet only if there is no soldier. One exception: a puppet that hits an enemy puppet while both are in range of that enemy's tower becomes the tower's target from the next turn on, and stays it even when soldiers arrive. Damaging abilities count as hits.
- **A dead puppet** is back at its base after 15 seconds if it died in the first minute, 25 in the second and 35 in the third, with full health and its level. With its edge within 300 of its own base's, a living puppet gets back 8 % of its full health every second; in front of the base that is up to about x = 600. Once the enemy tower has fallen, the place where it stood (x = 3100, y = 450) heals your puppets the same way, at 6 % a second. Only the healer's `mend` and a new level also give health. Soldiers, towers and bases never recover.
- **The end.** Destroying the base wins; if both fall on the same turn, it is a draw. If both bases stand after 3 minutes, the side with more kills wins (every death of an enemy puppet is one, whatever caused it); if those are equal, the base with more health points, then the healthier tower; if all are equal, it is a draw. Nothing is random, so the same two bots play the same match, unless they call `math.random`, which depends on the match's seed.

## `game`

A fresh table every turn, a snapshot of the match before your orders.

| Field | What it holds |
| --- | --- |
| `puppets` | Your living puppets, in the order you named them |
| `enemy_puppets` | The enemy's living puppets |
| `soldiers`, `enemy_soldiers` | Living soldiers |
| `tower`, `enemy_tower` | A unit, or `nil` once destroyed |
| `base`, `enemy_base` | A unit |
| `enemies` | Everything you can attack now: enemy puppets, soldiers, the tower, and the base once the tower is gone |
| `fallen` | Dead puppets of both sides, with `hp` 0, where they died; `returns_in` counts down the turns until each is back; at 0 it comes back this turn, and is in `puppets` or `enemy_puppets` on the next |
| `tick` | Turns played, from 0 |
| `turns_left` | Turns until time runs out |
| `width`, `height` | 4000 and 900 |

Lists can be empty: when all your puppets are dead, so is `game.puppets`. `game.puppets[1]` is your first *living* puppet, so tell puppets apart by `kind`.

`game` has no kill count. To keep one, count a death whenever a puppet appears in `fallen` that was not there last turn, or its `returns_in` has gone up.

## Units

Puppets, soldiers, towers and bases are all units. Times are in turns; 10 turns are a second.

| Field | What it holds |
| --- | --- |
| `id` | A number that stays the same all match |
| `kind` | `"tank"`, `"ranger"`, `"healer"`, `"assassin"`, `"mage"`, `"catcher"`, `"melee_soldier"`, `"ranged_soldier"`, `"tower"` or `"base"` |
| `friendly` | `true` on your side |
| `x`, `y`, `radius` | Center and size |
| `hp`, `max_hp` | Health now and when full |
| `damage`, `range`, `speed` | Per attack; between edges; per turn |
| `attack_in` | Turns until it can attack again; 0 means now |
| `attack_every` | Turns from one attack to the next; 0 for a base, which never attacks |
| `stunned_for` | Turns it still can neither walk, attack nor use its ability. A second stun does not add up; the longer one counts |
| `target` | For a tower, the unit it is shooting at, else `nil` |
| `worth` | Soldiers only: experience for the killing blow |
| `level`, `xp`, `xp_to_level` | Puppets only. `xp_to_level` is what is missing for the next level, 0 at level 5 |
| `ability` | Puppets only, enemies included: `{ name, range, power, ready_in, every, radius, stun }`. `ready_in` is the turns until it can be used, 0 means now; `every` is the turns from one use to the next; `radius` is how far a blast reaches around its target, else 0; `stun` is the turns its target misses |

Units are new tables every turn. To remember something about one from turn to turn, keep its `id`:

```lua
local resting = {} -- puppet id -> true
```

The file is loaded anew for every match.

## Questions

Every unit, yours or not, answers these; "enemy" then means the other side from that unit. `can_use_ability` is always `false` for anything but a puppet. A **list** is any list of units: `game.enemies`, `game.puppets`, or one you made.

| Method | Answer |
| --- | --- |
| `a:distance(b)` | Distance between their edges, which is what every range is measured in; negative when they overlap |
| `a:in_range(b)` | Can `a`'s attack reach `b` from here? `a:in_range(b, 50)` adds 50 to the range |
| `a:targets()` | Everything `a` could attack from here, nearest first. `a:targets(list)` looks only at that list |
| `a:threats()` | Everything that could attack `a` from where it stands, nearest first. `a:threats(list)` looks only at that list |
| `a:nearest(list)` | The nearest unit other than `a`, or `nil` for none |
| `a:weakest(list)` | The unit with the least `hp`, or `nil` for none. This can be `a` itself |
| `a:hits_to_kill(b)` | How many attacks of `a` kill `b` at its present health |
| `a:last_hits()` | Enemy soldiers in range that one attack kills: most experience first |
| `a:under_tower()` | Does the enemy tower reach `a`? `a:under_tower(100)` also says yes within 100 of its range |
| `a:safe_from_tower()` | `true` when out of the tower's reach, or when it is busy: it is shooting somebody else, or it has no target and one of `a`'s soldiers is in its range. |
| `puppet:can_attack(t)` | Would `puppet:attack(t)` hit this turn? Checks target, range, `attack_in` and stuns |
| `puppet:can_use_ability(t)` | Would `puppet:use_ability(t)` hit `t` this turn? For a hook this is `false` when somebody is in the way |
| `puppet:ability_hits(t)` | A list of everyone the ability would hit if used on `t` from here: for a blast, `t` first and then the others nearest to it; for a hook, the one it catches, which may not be `t`. It does not ask whether the ability is ready or in range. Empty for a wrong target |

Both work for enemies too. `enemy:can_use_ability(puppet)` tells you that an enemy could hook, slam or blast your puppet this very turn.

`safe_from_tower` is about where the puppet stands now, so a puppet that asks nothing else steps in and out at the edge of the tower's range. To stop short of it, ask `under_tower(40)` as well.

## Orders

For your own puppets only. A puppet does one thing per turn, and the last order you give it counts.

| Method | What the puppet does |
| --- | --- |
| `puppet:move_to(unit)`, `puppet:move_to(x, y)` | Walks there. Fractions are rounded, and places outside the map become the nearest one inside |
| `puppet:attack(target)` | Attacks. Out of range, it walks closer; in range but not ready, it waits |
| `puppet:use_ability(target)` | Uses its ability. Out of range, it walks closer; not ready, it stands still |
| `puppet:retreat()` | Walks to your base |
| `puppet:move_away(from)` | Walks straight away from a unit, whichever way that leads, up to 300, stopping at the map's edge |
| `puppet:stop()` | Stands still |

- Attacking or using the ability takes the whole turn, so a puppet cannot also walk. A ranger that wants to hit and run attacks when `attack_in == 0` and walks on the other turns.
- Every hit lands at once, on the turn it is made. The ability does not delay the next attack, nor the attack the ability.
- `nil` as the target is allowed and changes nothing, so `puppet:attack(puppet:nearest(list))` is safe with an empty list. An earlier order from the same turn stays.
- A puppet ordered to do something the rules forbid stands still. That includes attacking your own side, attacking a base whose tower stands, and using an ability on a wrong target or before it is ready. Ask `can_use_ability` first, or the puppet wastes the wait.

## Numbers

`+n` is the gain per level.

| | Health | Damage | Range | Turns between attacks | Speed | Radius |
| --- | --- | --- | --- | --- | --- | --- |
| Tank | 1350 +60 | 78 +10 | 90 | 12 | 38 | 50 |
| Ranger | 480 +70 | 50 +16 | 425 | 10 | 28 | 50 |
| Healer | 550 +55 | 35 +5 | 375 | 12 | 31 | 50 |
| Assassin | 785 +60 | 95 +14 | 90 | 9 | 42 | 50 |
| Mage | 500 +55 | 40 +6 | 400 | 12 | 29 | 50 |
| Catcher | 850 +60 | 45 +7 | 200 | 12 | 33 | 50 |
| Melee soldier | 240 | 12 | 20 | 10 | 24 | 25 |
| Ranged soldier | 160 | 18 | 350 | 12 | 24 | 25 |
| Tower | 800 | 70 | 600 | 10 | – | 75 |
| Base | 800 | – | – | – | – | 100 |

| Puppet | Ability | On whom | Range | Turns between uses | Power |
| --- | --- | --- | --- | --- | --- |
| Tank | `slam` damages and stuns for 10 turns | Enemy puppet or soldier | 60 | 120 | 40 +10 |
| Ranger | `power_shot` damages | Enemy puppet or soldier | 800 | 100 | 120 +40 |
| Healer | `mend` gives health, up to full | Puppet of your side, itself included | 500 | 80 | 110 +25 |
| Assassin | `leap` damages and lands next to the target | Enemy puppet or soldier | 400 | 120 | 100 +30 |
| Mage | `blast` damages the target and every enemy puppet and soldier within 100 of it, edge to edge | Enemy puppet or soldier | 450 | 80 | 80 +25 |
| Catcher | `hook` damages, pulls the caught one next to the catcher and stuns it for 5 turns | Enemy puppet or soldier | 350 | 150 | 40 +10 |

Abilities do nothing to towers and bases.

- **A blast** gives experience for every killing blow, not only on its target. If it hits a puppet near that puppet's tower, the tower turns on the mage, even if the target was a soldier.
- **A hook** flies along the thin straight line between the catcher's center and the target's, and catches the first enemy puppet or soldier whose circle that line crosses. Soldiers and tanks can cover the puppets behind them; towers and the catcher's own side are never in the way. It lands at once, whatever the caught unit does that turn. Two catchers that hook each other both take the damage and the stun, and neither moves.

## What happens in a turn

1. Both bots see the same moment and give their orders.
2. Dead puppets whose time is up and new soldiers appear. Bots see them from the next turn on. Soldiers and towers decide what to do.
3. All attacks and abilities land at once. Two units can kill each other. Healing counts before damage, but never lifts health above full.
4. Experience and levels are given out.
5. Everyone who has somewhere to go walks. Units that touch push each other apart and slip past, so nobody can block the lane and puppets find their own way around a tower.

## Limits

| | |
| --- | --- |
| Time per turn | 5 ms of processor time |
| Time to load the file | 50 ms of processor time |
| Memory | 16 MB |
| File size | 256 KB |

A bot has the normal Luau libraries (`math`, `table`, `string`, `buffer`, …) but no files, network, clock (`os`) or `require`. `debug`, `loadstring`, `collectgarbage`, `getfenv`, `setfenv` and `newproxy` are missing too.

A normal turn takes well under 1 ms. Only your bot's own computing counts, so a busy computer does not cost it turns. Playing both sides is not needed: a match with the sides swapped gives the mirrored result, unless a bot uses `math.random`.

## Commands

The game's helper program, `puppet-helper`, plays matches on the command line. It is in the plugin's `bin` folder and not on your `PATH`, so write its full path, in quotes if it contains spaces. The `AGENTS.md` in your bot's folder has the commands with every path filled in. Here `puppet-helper` stands for that path, and `bots/` for the plugin's folder of practice bots:

```sh
puppet-helper check bot.luau                                # does it load?
puppet-helper gauntlet bot.luau                             # 20 matches against each practice bot
puppet-helper run bot.luau bots/siege.luau --timeline       # one match, and what happened in it
puppet-helper test bot.luau bots/siege.luau                 # 20 matches against one bot
```

Each prints one line of JSON to stdout. They exit 0 when they did their work, **even if your bot lost**, and 2 when the command could not be carried out. `replay` exits 1 when a saved match does not play back the same.

| Command | What it prints |
| --- | --- |
| `check BOT` | `name` and `puppets`. It does not play, so it finds no mistakes inside `tick` |
| `gauntlet BOT [--games N] [--seed N] [--data-dir DIR]` | `played`, `wins`, `draws`, `losses` and `faults` of your bot, in total and for each of the `opponents`. `--games` is per opponent |
| `run A B [--seed N] [--replay FILE] [--timeline] [--data-dir DIR]` | `winner` is 1 for A, 2 for B, 0 for a draw; `ended_by` is `base`, `time` or `forfeit`; `ticks` is the match's length in turns; `faults` counts each side's failed turns; `sides` lists every puppet's level, last hits, kills and deaths. `--replay` also saves the match |
| `replay FILE` | Whether a saved match still plays the same: `ok` |
| `replay FILE --values [--from SECOND] [--to SECOND]` | What happened in a saved match, as many lines of JSON; see below |
| `test A B [--games N] [--seed N] [--data-dir DIR]` | `played`, `draws`, and `wins` and `faults` of A and B; `by_base` counts the matches that ended with a destroyed base |

- `gauntlet` and `test` play 20 matches unless `--games` says otherwise, 200 at most. In them every puppet stands still on 3 % of its turns, so that no two matches are the same. The same seed gives the same matches again.
- A ladder bot you have beaten is `ladder:NAME`, for example `ladder:farmer`, in place of a file. That needs `--data-dir` with the game's data folder; with it, `gauntlet` also plays every ladder bot you have beaten. The others are refused: you meet them on the ladder. What a ladder bot prints, and its errors, are never shown.
- The seed is 1 unless you give one. In `run` it matters only to bots that call `math.random`.
- `--timeline` writes deaths, new levels and fallen towers and bases to stderr, in time order with what the bots print, and every 30 seconds the health of both sides' towers and bases and their living puppets:

  ```
  timeline | 0:48.7 2 farmer: ranger reached level 3
  timeline | 1:02.3 1 Iron Wall: tank died
  timeline | 1:30.0 1 Iron Wall: tower 310, base 800, alive: ranger, healer; 2 farmer: tower 800, base 800, alive: tank, ranger, healer
  timeline | 1:40.0 1 Iron Wall: tower fell
  ```
- `replay --values` prints the bots and the result first, then one line for each hit, death and new level, and once a second a line with every unit. `--from 60 --to 75` keeps only those seconds of the match:

  ```json
  {"time":"1:00.0","turn":600,"by":"2 melee_soldier 36","on":"1 melee_soldier 32","with":"attack","amount":15}
  {"time":"1:00.0","turn":600,"died":"1 melee_soldier 32","x":3302,"y":345,"hit_by":["2 melee_soldier 36"]}
  {"time":"1:00.0","turn":600,"units":[{"unit":"1 catcher","x":3889,"y":280,"hp":0,"max_hp":910,"attack_in":0,"level":2,"xp":150,"ability_ready_in":0,"returns_in":92}]}
  ```

  - `1` in front of a unit is the left side, `2` the right. A soldier's name ends in its number.
  - `with` is `attack` or the ability's name. `amount` is the full damage, or the healing for `mend`, even if the target had less health to lose.
  - `x` and `y` are the map as the left bot sees it. The right bot sees it turned: `4000 - x` and `900 - y`.
  - Fields named as in "Units" mean the same; `ability_ready_in` is `ability.ready_in`. `stunned_for` and `returns_in` are left out when they are 0.

## Finding mistakes

A bot that does not load cannot play. The reason is one of these; when a match was to be played, `side 1: ` or `side 2: ` stands in front. File errors name the path instead.

| Message | What is wrong |
| --- | --- |
| `syntax error: Iron Wall:3: …` | Line 3 is not valid Luau |
| `Iron Wall:7: …` | Line 7 raised an error while the file was loading, outside `tick`. `attempt to call a nil value` or `attempt to index nil` is often a missing library such as `require` or `os` |
| `bot has no tick function` | `tick` is missing, misspelled or `local` |
| `puppets must name three different types of: …` | `puppets` is missing, `local`, or not three different puppet names |
| `cpu budget exceeded` | Loading took more than 50 ms |
| `memory error: not enough memory` | Loading needed more than 16 MB |
| `<path>: larger than 256 KB` | The file is too big |
| `<path>: No such file or directory`, `<path>: stream did not contain valid UTF-8` | The file cannot be read |

A turn that raises an error or runs out of time is lost: none of its orders count, and your puppets stand still. After **20 failed turns in a row** you forfeit the match. Wrong arguments name your line:

```
Iron Wall:7: attack: expected a unit, got string
```

`print(...)` writes to your bot's log, up to 1,000 lines a match and 200 characters a line. After that the log says `log full`; errors are still written.

- **On the command line** `run` writes prints and errors to stderr as `<side> <bot> | <minute:second.tenth> <text>`. The other commands do not show them.
- `cpu budget exceeded` means the turn ran out of time. `no memory left for the game state` means the bot filled its 16 MB.
- **In Tern** they go to a file per side: `1-<bot>.log` and `2-<bot>.log`. Every new match deletes the logs of the last one; watching a replay does not. Follow yours with

  ```sh
  tail -F ~/Library/Application\ Support/Tern/plugin-data/tern-puppet-league/logs/"1-Iron Wall.log"
  # on Linux:
  tail -F ~/.local/state/tern/plugin-data/tern-puppet-league/logs/"1-Iron Wall.log"
  ```
