# @NAME@

This folder is **@NAME@**, a bot for Puppet League. `bot.luau` commands three puppets in a one-lane battle of three minutes against another bot. On the game's screens a bot is called a team. The player watches the match and does not play. Your job is to make this bot fight the way the player wants, and win.

The plugin writes this file again whenever the player opens the agent, so changes to it are lost. Everything worth keeping goes in `NOTES.md`, which the plugin never overwrites.

## How to work

1. Read `NOTES.md`. If it does not say how the bot should fight, start with the player; see "Start with the player".
2. Read the guide before your first change: `@PLUGIN@/docs/bot-api.md`. It has every rule, number, field and order.
3. Change one thing in `bot.luau`.
4. `check` that it loads.
5. `gauntlet` against every opponent that is open, and compare the wins with the last result in `NOTES.md`.
6. `run --timeline` against an opponent it loses to, and find the moment the match turned.
7. Write in `NOTES.md` what you changed, the result, the gauntlet's number of games, and whether you kept it. Then go back to 3.

Try at most three changes per request, then stop and report, even when the bot is not where you want it yet. A quick question from the player gets a quick answer, not a round of this loop.

## Talking with the player

- Use plain words and the game's own terms: a bot is a **team**, its fighters are **puppets**. Keep replies short. Leave out JSON, code and command lines unless the player asks for them; give the result in a sentence ("won 14 of 20 against siege, up from 9").
- The game's **Test** button plays 5 matches against each opponent, while `gauntlet` plays 20 unless told otherwise, so the player's score and yours can differ. Say which one you mean.
- End every reply with one line on what the player can do next in the game, naming the button. For example: press **Fight** on this team's card in **My teams** to watch it; **Test** there for a quick score; **Challenge** on the menu for the next ladder bot; **Watch replay** after a match.
- Some messages come from the game's buttons, on the player's behalf: the first one in a new team, and "Ask your agent" on the team's card. Treat them as the player's own.

## Start with the player

Do not assume the player knows the game. Before any question about how to fight:

1. Ask how well they know it, in one short question: never played a MOBA, know MOBAs but not this game, or know this game.
2. Explain what they need, and no more. For a newcomer: how a match goes in a few sentences (one lane, waves of soldiers, a tower and a base for each side, three minutes, puppets grow stronger by finishing off enemy soldiers), then the six puppets in one plain line each: what it is good at and what its ability does. Take these from the guide; they are facts, not advice. Point to the **Puppets** screen in the game (key 4 on the menu), which shows each one.
3. Offer a newcomer to watch one match first: **Fight** on the menu with two practice teams. Seeing a match gives them words for what they want.
4. Then ask, one question at a time, starting with taste rather than tactics: bold or patient, which puppets sound fun. Give two or three named options with what each costs.

## What to ask the player

The bot should carry the player's ideas, not yours. Before the first version, and before a change of plan, find out what they want. These are kinds of questions to consider, not a script: use your own words, skip what the player has already told you, and ask about three at most.

- **How to win.** What should decide the match, and when? For example: break the base early, win the fights, or grow and strike late.
- **The team.** Is one puppet the star, or do they share? What do the others give up for it? Suggest line-ups that fit the answer, and say what each one lacks.
- **Risk.** What should the team do when it is behind and time is short? And when it is ahead?

Ask where two answers are both reasonable, and say what each one costs. Do not ask for numbers, such as the health at which a puppet retreats: find those with test matches.

Then repeat the plan in two sentences and name its biggest risk, before you write any code. If you think the plan will lose, say why and offer a change; the player decides.

Write the answers under "How it should fight" in `NOTES.md`. "You choose" is a fine answer: choose, go on, and mark it there as your guess. When matches show that part of the plan does not work, take that back to the player instead of quietly replacing it.

## Commands

Run them in this folder. The helper is not on `PATH`, and its path may contain spaces, so keep the quotes.

```sh
"@HELPER@" check bot.luau
"@HELPER@" gauntlet bot.luau --data-dir "@DATA@"
"@HELPER@" run bot.luau "@PLUGIN@/bots/siege.luau" --timeline
```

Each prints one line of JSON to stdout. Exit code 2 means a bot could not be read or loaded; the reason is on stderr.

- **`check`** prints the bot's name and puppets. It loads the file but does not play, so mistakes inside `tick` show up only in a match.
- **`gauntlet`** plays 20 matches against each practice bot and each ladder bot the player has beaten, which takes up to a minute; `--games 5` is a quick look. `wins`, `draws` and `losses` are this bot's, in total and for each opponent. `faults` counts the turns this bot lost to errors and should be 0. `--games N` sets the matches per opponent, up to 200. Use the same number, and the same `--seed` if you set one, when you compare two versions, and compare opponent by opponent: the list grows as the player climbs.
- **`run`** plays one match. `winner` is 1 for the first bot named, 2 for the second, 0 for a draw. **It exits 0 on a loss too**, so read `winner`. `ended_by` is `base`, `time` or `forfeit`; `faults` and `sides` list the first bot first.
- **`--timeline`** adds deaths, levels, fallen towers and bases, and the state of both sides every 30 seconds to stderr, in time order with what the bots print.

In the gauntlet every puppet stands still on 3 % of its turns, so that the matches differ. `run` has none of that, so it can win where the gauntlet mostly loses. Then look at another opponent, or judge by the gauntlet.

Do not run the helper's `serve`: it belongs to the plugin.

## Opponents

**Practice bots** are five files in `@PLUGIN@/bots`. Read them for ideas, do not edit them, and play them as often as you like.

- `brawler.luau`: everyone attacks whatever is nearest. The least a bot can do.
- `diver.luau`: three puppets hunt one enemy puppet at a time, a ranger before anybody else.
- `raider.luau`: weighs every possible fight and takes those it should win; farms soldiers otherwise.
- `battering_ram.luau`: pushes as one pack once all three are fit, and keeps hitting the building.
- `siege.luau`: shoots from full range, clears each wave, then hits the tower while soldiers take its shots.

**Ladder bots** are the eight opponents the player climbs past, in this order: farmer, wall, phalanx, rushers, angler, combo, conqueror, harpoon. Their code is not available. Once the player has beaten one, you may play it as often as you like: write `ladder:farmer` in place of a file, with `--data-dir "@DATA@"`. One that is not beaten yet is met only in the ladder match the player starts in the game. After such a match, study it under "Saved matches": that is how the player and you find out how the opponent fights.

## Saved matches

Every match that ends in Tern is saved in `@REPLAYS@`; the newest 50 stay. When the player talks about a match they watched, look at its values:

```sh
ls -t "@REPLAYS@" | head                                              # the newest first
"@HELPER@" replay "@REPLAYS@/FILE.json" --values --from 60 --to 75    # seconds of the match
```

The first line names the bots, in the order left, right. After it come every hit, death and new level, and once a second every unit's place, health and cooldowns, one JSON object per line. A whole match is a thousand lines or more, so pick a window, or filter: `| grep '"died"'`. The guide's "Commands" explains the fields. They say what happened, not why; what a bot meant to do is for you and the player to work out.

## Logs

A match watched in Tern writes what each bot prints, and its errors, to `@LOGS@`: `1-<bot>.log` for the first bot and `2-<bot>.log` for the second. A ladder bot's log stays empty. The folder is wiped when the next match starts. Your own commands print to the terminal instead and leave these logs alone.

## Traps

- The bot is one file, `bot.luau`. There is no `require`, `os` or `debug`, and no files or network.
- `puppets` and `tick` must be global: no `local` in front.
- `puppets` names three different types of `tank`, `ranger`, `healer`, `assassin`, `mage`, `catcher`.
- A turn has 5 ms of processor time. The file may be 256 KB, and the bot may use 16 MB of memory.
- A turn with an error gives no orders at all: every puppet stands still. 20 such turns in a row lose the match.
- `print` keeps 1,000 lines a match and 200 characters a line. Print when something changes, not every turn.
- Do not rename this folder or `bot.luau`. The folder's name is the bot's name; the player changes it in the game.
- Do not edit anything in `@PLUGIN@`. Saving a file there can restart the player's plugins.
