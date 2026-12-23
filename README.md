# Claude Live

A little Live Activity in your Mac's menu bar for Claude Code. A spinner (or the time) while Claude works, a number when more than one chat is working, a check mark when it's done, a question mark when it needs you.

![The dropdown with model, tokens, time and chats, a question you can answer, and the small pills](docs/preview.png)

This is unofficial. It isn't made, endorsed or supported by Anthropic. Claude's name and logo belong to Anthropic. The logo file isn't part of this project: it's copied from your own Claude app while building.

## What you need

- macOS 27.3 or newer
- The full Xcode from the App Store (open it once so it can finish setting up)
- Claude Code
- Optional: the Claude desktop app. Without it, a simple symbol stands in for the logo

## Install

```sh
git clone https://github.com/aerialascent/claude-live
cd claude-live
./install.sh
```

This builds the app, puts it in `~/Applications` and starts it. The first time, its settings window opens. The pill shows up on your next Claude Code prompt.

You build it yourself because there's no paid Apple Developer account behind this, so there is no ready-made download. It's signed only for your own Mac.

## Update

In the `claude-live` folder:

```sh
git pull && ./install.sh
```

## Remove

```sh
./install.sh --remove
```

This takes out the app, its hooks, its settings and the files it keeps about your chats. Your other hooks and the backup of your Claude settings stay.

## What it does

Click the pill for the dropdown. It can show:

- The model and effort
- How many tokens Claude wrote this turn (a `~` means part of it is still a guess)
- How long this turn has taken
- Running subagents
- Your open chats, and which one needs you

When Claude asks you a multiple choice question, you can answer it right there. Claude shows the question too, and whichever you answer first counts. Permission prompts and plans are still answered in Claude.

Clicking the pill or the dropdown (not an answer or Settings) brings up the app your chat runs in: your terminal, editor or the Claude desktop app. It brings the app forward, not a certain window or tab.

## Settings

Click **Settings** in the dropdown, or open Claude Live from `~/Applications`.

| Tab | What you can change |
| --- | --- |
| Pill | Orange or black & white, spinner or time, pulsing logo, how long the check mark stays (10 seconds to 5 minutes, or until your next message) |
| Dropdown | Which lines show: model, effort, tokens, time, subagents, threads |
| Alerts | Answering from the pill (on at first), a sound when Claude needs you, a sound when it's done (both off at first) |

## How it works

Claude Code hooks → small files on your Mac → the app → the Live Activity.

The installer adds 12 hooks to `~/.claude/settings.json` and keeps a backup of the file next to it (`settings.json.claude-live-backup`). Each time Claude does something, a hook writes down the chat's state. The app watches those files and updates the pill. It starts by itself when it's needed.

## Privacy

Everything stays on your Mac. The app sends nothing anywhere and has no tracking. (Claude Code itself talks to Anthropic as it always does.)

- The app reads the chat logs Claude Code already saves, for the token count, model and chat names
- It keeps its own small files in `~/Library/Application Support/Claude Live`. While Claude waits for you, that includes the question and your answers, or the start of the command it wants to run
- While a command waits for your OK, the app checks whether Claude Code has started running it

It's all in `App/`, `Shared/` and `Widget/` if you want to check.

## If it doesn't show up

- Make sure Live Activities are turned on: System Settings → Menu Bar → Live Activities (the settings window tells you when they're off)
- Restart chats that were already open when you installed
- Your menu bar may only have room for one Live Activity. The newest one gets the spot, so music, a call or another app can push the pill out. It takes the spot back on your next prompt or when Claude asks something
- Read the app's log:

```sh
/usr/bin/log show --last 10m --predicate 'subsystem == "dev.ascent.claudelive"'
```

## License

Source available. It's free for anyone, at work too. You can change it and share it, as long as you credit ascent, keep it under the same license and share your source. Selling it isn't allowed. The exact terms are in [LICENSE](LICENSE).

## Credit

Made by [ascent](https://github.com/aerialascent).
