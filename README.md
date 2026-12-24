<div align="center">

# Quota Widget

**See how much Claude, Codex and Gemini you have left, without leaving what you're doing.**

A see-through macOS widget that floats above every window. CPU, GPU, memory and disk included.

[![Tests](https://github.com/holu15795/quota-widget/actions/workflows/test.yml/badge.svg)](https://github.com/holu15795/quota-widget/actions/workflows/test.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/demo.gif" width="720" alt="The widget floats over a code editor, fades when the pointer reaches it, then its Claude ring turns yellow and red as usage climbs">

<sub>Demo with sample numbers.</sub>

</div>

## Why you might like it

- **It's just there.** No menu to open and no window to switch to. It stays on top of every app, on every Space.
- **It stays out of the way.** Clicks pass straight through, and it fades when your pointer reaches it so you can read what's underneath.
- **It never touches your credentials.** No tokens, no cookies, no Keychain. It runs each vendor's own command-line tool, the one you signed in to yourself, and reads what it prints.
- **It costs no quota.** It never sends a prompt to a model.
- **It watches your Mac too.** CPU, GPU, memory and free disk space sit right below. One click in the menu hides them.
- **It warns you in time.** One notification when a limit reaches 90%, another when it's back.
- **It's small.** Native Swift with no third-party dependencies. English and Vietnamese.

![The widget over a document, a dark window and a colourful wallpaper](docs/screenshot.png)

## Install

There is no notarized download, because this project has no paid Apple Developer account. Building it yourself takes one command and avoids the Gatekeeper warning.

You need macOS 14 or later and Apple's Command Line Tools with Swift 6 (`xcode-select --install`). Xcode is not required.

```bash
git clone https://github.com/holu15795/quota-widget.git
cd quota-widget
./scripts/install.sh
```

This builds the app, copies it to `/Applications` and opens it. To update, run `git pull` and `./scripts/install.sh` again.

## Connect your agents

Use any or all of them. Untick the ones you don't use in the menu.

| Agent | What it shows | What you need |
|---|---|---|
| Claude | 5-hour and weekly limits of your Claude plan | Claude Code, or the Claude desktop app with Claude Code in it. Sign in with `claude auth login` |
| ChatGPT | Codex limits, **not** the ChatGPT message count | The ChatGPT desktop app, signed in, or the `codex` CLI |
| Gemini | Gemini limits inside Google Antigravity, **not** gemini.google.com | `brew install --cask antigravity-cli`, then `agy login` |

Command-line tools are looked up in `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`.

## Use

- **Read what's underneath:** move the pointer onto the widget and it fades away.
- **Move it:** hold **⌥ Option** over the widget and drag.
- **Settings:** click the gauge icon in the menu bar.

The number in the middle is the percentage **used** of the shortest limit, normally the 5-hour one; any other limit is named below it. The outer ring is that limit and the inner ring is the weekly one. When the weekly limit is tighter and at 70% or more, the number switches to it and says so.

Yellow starts at 70%, red at 90%. A faded ring means old data; the reason and the time it was read are shown below it. The widget updates every 5 minutes, on wake, and when the network comes back. Gemini waits a minute longer after waking or reconnecting, so its tool does not renew the sign-in at the same moment as the Antigravity app; the two can otherwise sign each other out.

### The Mac's own numbers

The bars update every 2 seconds, and stop while the widget is hidden or the screen is off.

| Bar | What it shows | When it changes colour |
|---|---|---|
| CPU, GPU | How busy they are | Never; running at full speed is normal |
| RAM | Memory used, counted like Activity Monitor | When macOS itself reports that memory is short, not when it looks full |
| Disk | Free space, including what macOS can clear by itself | Yellow at 90% full, red at 95% |

To hide them, untick "This Mac" in the menu. There is no temperature, because macOS has no official way to read it.

### If something is missing

| The widget says | What to do |
|---|---|
| not signed in | Sign in to that tool, see the table above. Claude also shows this when Claude Code uses an API key, which has no plan limits |
| not installed | Install the tool, see the table above |
| can't read | The vendor may have changed its output. Please open an issue |

## Known limits

- Claude Code only reports usage as English text, so a wording change there will break the Claude ring until it is fixed here.
- If Claude's server fails while you are online, Claude Code may print old numbers without saying so.
- Developed and used on Apple silicon with macOS 27. The build and tests also pass on macOS 15, macOS 26 and Intel, but nobody has reported using the widget there yet.
- Tools installed through nvm, volta or bun are not found, and custom proxy or config-folder variables are not passed on.
- It cannot appear above the lock screen or macOS security dialogs.

## Development

```bash
swift test
```
```bash
./scripts/build-app.sh
```

`Sources/QuotaCore` finds the tools, runs them and reads their output, and reads the Mac's own counters. `Sources/QuotaWidget` is the window, menu and notifications.

To change the icon, edit `scripts/make-icon.swift`, then run:

```bash
swift scripts/make-icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
```

## Uninstall

Turn off "Open at login", quit, delete the app from Applications, then remove its settings:

```bash
defaults delete local.quota-widget
```

## Contributing

Bug reports are welcome, especially from Macs and plans unlike mine: Intel, older macOS, Team plans. If a ring says "can't read", please include the tool's version and its output **with any email or account ID removed**.

If the widget saves you a surprise "limit reached", a star helps other people find it.

## Disclaimer

This is an independent project. It is not made, endorsed or supported by Anthropic, OpenAI or Google. Claude, ChatGPT, Codex, Gemini and Antigravity are trademarks of their owners.

## License

[MIT](LICENSE)
