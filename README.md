# hq

**One click, and your whole coding place is open.** Claude Code on the left; Git, your files and a shell on the right; the editor
beside it. For Mac.

![hq opens a project, an agent works in it, and a second one starts on its own copy](docs/hq.gif)

*A drawn demonstration with an invented project, not a screen recording.*

## How it helps

| If you … | hq |
| --- | --- |
| **open the same five windows every morning** | opens them together, in the right folder, from one click or one word |
| **do not live in the terminal** | is an app with a list of your projects. Click one. You never have to type a command to start |
| **run several agents at once** | gives each one a row in the sidebar, which says what it is doing and marks the ones that wait for you |
| **have had two agents undo each other's work** | starts the second one on its own copy of the project, and asks at the end: merge, keep or delete |
| **forget where you were** | shows each project with the title of its last chat. **Carry on** picks that chat up again |
| **watch your memory and battery** | builds on two light native apps, and nothing of hq itself stays running. [The numbers](#the-numbers) are below |

It is glue, and small: about 1,000 lines you can read. The work is done by programs that are good at it:
[cmux](https://github.com/manaflow-ai/cmux) (terminal for agents), [Claude Code](https://code.claude.com),
[Zed](https://zed.dev) (editor), [lazygit](https://github.com/jesseduffield/lazygit) and [yazi](https://github.com/sxyazi/yazi) (files).

## Set it up

Needs macOS 14 or newer, Claude Code, and Apple's command line tools (`xcode-select --install`).

```sh
brew install --cask cmux zed
brew install jq lazygit yazi
git clone https://github.com/AbhimanyuBhagwati/hq.git ~/hq
~/hq/install.sh
```

Only cmux, jq and Claude Code are a must. Without Zed, lazygit or yazi, that part is left out. The installer says what is missing, builds
the app into the Applications folder of your home folder, and adds one line to `~/.zshrc` (a copy of the old file is kept).
**To undo all of it:** `~/hq/install.sh --remove`.

## Use it

<img src="docs/app.jpg" width="440" alt="The hq window: a list of projects, each with its last chat and when it was">

| In the app | |
| --- | --- |
| Click a project, or `Return` | it opens. If it is open already, you only go there |
| **Carry on**, or `Cmd+Return` | the same, and Claude carries on with the last chat of that folder |
| Type | finds a project by its name or its last chat |
| Drop a folder on the icon | opens that folder |

| In a terminal | |
| --- | --- |
| `hq` | opens this folder. `hq ~/code/shop` opens another one |
| `hq -c` | Claude carries on with the last chat |
| `hq -t` | without the editor |
| `hq agent fix-login make the login page faster` | one more agent, on its own copy of the project (a Git branch called `fix-login`) |

When that agent is done, close it and press `m` to merge its work, `k` to keep the copy for later, or `d` to delete it.

## The numbers

![Memory: iTerm 713 MB, cmux 345 to 400 MB, VS Code 800 to 822 MB, Zed about 130 MB. Processor to show one working agent: iTerm 17.7 % of a core, cmux 3.5 %](docs/numbers.jpg)

Measured on 23 and 25 December 2026 on one Mac (M3 Max, 36 GB). **Read them as orders of magnitude, not as a benchmark:** the conditions
were not equal, as the last column says, and most were measured once.

| Memory | | Measured with |
| --- | --- | --- |
| cmux 0.65.2, window showing | 345–400 MB | one terminal on a 1080p monitor |
| cmux, window covered | 160–190 MB | the same |
| cmux, the most ever seen | 522–546 MB | after an hour with about 35 terminals |
| iTerm 3.7.10 | 713 MB | the sessions of a normal working day |
| Terminal with a tmux bar | about 306 MB | 2 tabs |
| Zed 1.7.2 and 1.33.0 | 96–133 MB | an empty window or one small folder |
| VS Code 1.147.0 | 800–822 MB | one small folder, no extensions |
| one Claude Code agent | 80–91 MB | in cmux, plus about 14 MB for cmux's own hook |
| the hq app | 30 MB | only while its window is open, then it ends |

| Processor, to show one working agent | of one core |
| --- | --- |
| iTerm | 17.7 % |
| Terminal | 4.8 % |
| cmux | 3.5 % (1.6 % when hidden) |

| Time | |
| --- | --- |
| from the click to everything open, cmux closed before | 6.5 s, tried once |

**What they mean.** cmux and Zed together take less memory than VS Code alone. cmux takes about half of iTerm and a fifth of its processor
time. It is **not** lighter than Apple's own Terminal: what you get for the difference is the sidebar.

**Two savings that help without hq, too**

- **Look at your MCP servers.** A server that is registered for every chat runs once in every agent. One of them took 139 MB of each agent's
  228 MB and was used in 5 of 125 chats. Registered only where it is needed, an agent went down to 90 MB.
- **Calm the animation.** With `"prefersReducedMotion": true` in `~/.claude/settings.json`, Claude Code redraws about 2 times a second
  instead of 8 to 9. Showing a working agent went from 17.7 % to 12.4 % of a core in iTerm and from 4.8 % to 1.9 % in Terminal. In cmux it
  made no difference.

## How it works

- `hq.zsh` is the command. cmux only takes orders from programs that run inside it, and hq leaves that lock as it is: from any other
  terminal it hands cmux a small script, which runs there once and removes itself.
- `agent.zsh` makes the copy for `hq agent` (a Git worktree in `.worktrees/`) and asks what to do with it at the end.
- `bin/hq-cmux` talks to cmux. `bin/hq-projects` finds your projects. `app/` is the window.

**What it reads.** To list your projects, hq looks at folder names in your home folder, the first lines of each README, and the folder and
title of your Claude Code chats. It keeps none of it, and hq has no network code. The programs it opens have settings of their own; cmux, for
one, sends anonymous usage data unless you switch off `app.sendAnonymousTelemetry`.

## Tested, and not

`tests/run` makes 168 checks in about ten seconds, with stand-ins for cmux, Zed and Claude, in a scratch home folder. They also run on
GitHub's Macs with every change.

- **With the real programs,** on 23 and 25 December 2026: `hq` with cmux open and with cmux closed, `hq -c`, a second `hq` that made no second
  row, `hq agent` as far as its row opening, and the app with one simulated click. That was the setup this repository was made from. The list of
  projects, the installer and the end of `hq agent` were changed since then, and are covered by the checks only.
- **Not tried:** Intel Macs, shells other than zsh, versions of cmux other than 0.65.2, agents other than Claude Code.

## License

MIT. hq is not connected with cmux, Zed or Anthropic.
