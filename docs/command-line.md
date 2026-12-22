# Command line

The helper program also works without Tern, which is handy for testing a bot many times in a row. Run it as `bin/puppet-helper` from the game's folder; it starts the build for your computer.

```sh
bin/puppet-helper run bots/siege.luau bots/brawler.luau
```

Each command prints one line to stdout, except `replay --values`.

| Command | Prints | Exit code |
| --- | --- | --- |
| `puppet-helper check BOT` | The bot's name and puppets, as JSON, if it loads | 0; 2 when the bot cannot be read or loaded |
| `puppet-helper gauntlet BOT [--games N] [--seed N] [--data-dir DIR]` | The bot's score against the five practice bots and, with the game's data folder, every ladder bot the player has beaten, as JSON: 20 matches each by default, 200 at most, played as in `test` | 0; 2 when a bot cannot be read or loaded |
| `puppet-helper run BOT_A BOT_B [--seed N] [--replay FILE] [--timeline] [--data-dir DIR]` | The result, as JSON; `winner` is 0 for a draw. The seed defaults to 1; `--replay` also saves the match. What bots print, and their errors, go to stderr; `--timeline` adds deaths, levels, fallen towers and bases, and the state of both sides every 30 seconds | 0, whoever wins; 2 when a bot cannot be read or loaded |
| `puppet-helper test BOT_A BOT_B [--games N] [--seed N] [--data-dir DIR]` | The score of many matches, as JSON: 20 by default, 200 at most. Puppets stand still on 3 % of their turns, so no two matches are the same | 0; 2 when a bot cannot be read or loaded |
| `puppet-helper catalog` | Every puppet's numbers, as JSON | 0 |
| `puppet-helper replay FILE` | Whether playing the match back gives the recorded result, as JSON | 0 yes; 1 no; 2 unreadable or made by another version |
| `puppet-helper replay FILE --values [--from SECOND] [--to SECOND]` | What happened in the match: every hit, death and new level, and all units once a second, one JSON object per line | As above |
| `puppet-helper --version` | The version | 0 |

A beaten ladder bot is `ladder:NAME` in place of a file, together with `--data-dir`, the game's data folder:

- macOS: `~/Library/Application Support/Tern/plugin-data/tern-puppet-league`
- Linux: `~/.local/state/tern/plugin-data/tern-puppet-league`
