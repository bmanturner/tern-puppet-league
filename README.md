# Puppet League

**You coach. Your AI agent codes. Three puppets fight.**

A three-minute, one-lane MOBA that runs inside [Tern](https://stencil.so/tern). Tell your agent how your team should play; it writes the bot; you watch it win or lose, then go again.

![A match in progress: your team on the left in blue, the opponent in red](docs/match.gif)

```sh
tern plugin install github.com/bmanturner/tern-puppet-league
```

## Play in a minute

1. Install it with the command above.
2. Open the command palette and run **Puppet League: Open arena**.
3. In **My teams**, type a name. Your agent opens beside the arena; tell it how to fight.
4. Back on the menu, press **Challenge** to take on the first ladder bot, or **Fight** to pit any two teams against each other.

## How it works

- **You decide the plan.** Push early, protect a carry, pick off stragglers: say it in your own words.
- **Your agent writes the bot.** It's one small Luau file, with a [full guide](docs/bot-api.md) your agent reads on its own.
- **The match decides who was right.** Each side gets a tower, a base and waves of soldiers. You win by breaking the enemy base.

## Coaching your agent

A new team's agent starts by asking how it should fight. After that, talk to it like a coach would:

- **"We lost to wall. Watch the replay and tell me why."** The agent reads every hit and death of the saved match, then proposes a fix.
- **"Test it against everything and tell me what changed."** It plays a gauntlet of matches and compares the score with the last version.
- **"Explain the plan in plain words."** It sums up how the team plays and what it's least sure about.

Each team's card in **My teams** has these as buttons under **Ask your agent**, and **Review with agent** appears after a lost match.

## Climb the ladder

Eight opponents stand between you and the top, and their code is hidden. Beat one and you can practise against it as often as you like. Five open practice bots in [`bots/`](bots) are there to learn from and test against.

![The menu: your camp on the left, the eight ladder opponents to the right](docs/menu.png)

## What's inside

- Six kinds of puppet, from tank to catcher, each with its own ability
- Saved replays, with every hit, death and level-up you can read back
- A result screen showing how the match went and what each puppet did

![The result of a won match: a chart of how it went and what each puppet did](docs/result.png)

- Speed controls, pause and skip-to-end (`Space`, `F`, `E`; `1` to `6` pick from the menu, `Escape` goes back)
- A [command line](docs/command-line.md) for testing bots in bulk, with or without Tern

Puppet League is single-player for now: you play against bots, not other people yet.

## Requirements

Tern 1.0.1 or newer, on macOS or Linux, 64-bit Intel, AMD or ARM (Apple silicon included). When a new version is out, the menu offers it: press **Update**. You can also run the install command with `--force`. Either way, your bots and ladder progress are kept. To find out, the game reads this repository's `plugin.toml` from GitHub at most once a day.

<details>
<summary>Where your bots live</summary>

One folder per bot, named after the bot:

- macOS: `~/Library/Application Support/Tern/plugin-data/tern-puppet-league/bots`
- Linux: `~/.local/state/tern/plugin-data/tern-puppet-league/bots`

```
Iron Wall/
  bot.luau     the bot
  AGENTS.md    the agent's guide, rewritten whenever you open the agent
  CLAUDE.md    points to AGENTS.md
  NOTES.md     the plan and what was tried; never overwritten
```

A single `.luau` file in `bots` also works as a bot, named after the file. **Open agent** uses your Tern default agent (**Settings › Agents › Default**).
</details>

## What the helper program does

The game comes with a small program, `bin/puppet-helper`, one build for each kind of computer. It runs the matches and the bots, because a Tern pane can't.

- **Its source is closed to keep the ladder fair.** The ladder bots are inside it. If your agent could read their code, it could write a bot just to beat them, and climbing the ladder would mean nothing. That's also why the program blocks debuggers. Everything else in this repository is open to read.
- **It keeps to the game's data folder.** Your bots, replays, logs and ladder progress are saved there. Bots can't reach your files or the network.

`tern plugin remove tern-puppet-league` uninstalls the game.

## License

The game files are MIT ([LICENSE](LICENSE)). The helper program in `bin/` has [its own terms](bin/LICENSE): free to use, source not published. Third-party notices are in [bin/THIRD-PARTY-NOTICES.txt](bin/THIRD-PARTY-NOTICES.txt).

<sub>This repository is generated from a private one; pull requests can't be merged here. Bugs and ideas are welcome in Issues.</sub>
