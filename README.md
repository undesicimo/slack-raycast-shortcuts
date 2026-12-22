# Slack shortcuts for Raycast

Hover over a message in Slack for Mac and press a hotkey. The commands use the message permalink, even when the pointer is over a link inside the message.

| Raycast command | Suggested hotkey | Result |
| --- | --- | --- |
| Copy Slack Message Link | ⌥ L | Copies the permalink to the clipboard |
| Slack Thread to Codex | ⌥ K | Opens a new Codex draft with just the link |
| Slack Thread to Claude Code | ⌥ J | Opens a Claude Code session with just the link |

Nothing is submitted automatically. The two draft commands require the corresponding desktop app. For the assistant to read the thread, it also needs access to Slack. Copy works independently.

## Setup

Use macOS, [Raycast](https://www.raycast.com/), Slack desktop and Apple's Command Line Tools. If you don't have Git or Swift, run `xcode-select --install` and finish the installation first.

```bash
git clone https://github.com/undesicimo/slack-raycast-shortcuts.git "$HOME/slack-raycast-shortcuts" &&
cd "$HOME/slack-raycast-shortcuts" &&
./setup.sh
```

Setup compiles the Swift helper locally, runs the tests for all three commands and prints the absolute path to register. Keep the checkout in place.

| Setting | Value |
| --- | --- |
| Raycast Settings → Script Commands → Add Script Directory | `~/slack-raycast-shortcuts/commands` |
| macOS Privacy & Security → Accessibility or Device Control and Data Access | Enable Raycast |
| Raycast command → ⌘ K → Configure Command → Record Hotkey | Assign a free shortcut to each command you want |

The [Raycast Script Commands manual](https://manual.raycast.com/script-commands) covers registration and hotkeys. Avoid shortcuts you already use for typing or switching apps.

## Try it

With Slack in front, hover over a message containing a URL. Use Copy Slack Message Link and paste into a note. Expect a Slack link containing `/archives/`, even if the message contains a GitHub link. Then try either draft command. Check the draft before submitting it.

## How it works

The helper uses macOS Accessibility to inspect the Slack message under the pointer. It looks for the timestamp link and falls back to Slack's Copy link action. The fallback can replace your clipboard even when opening an assistant. Slack UI changes, language settings and some app messages can affect detection. Keep the pointer still until the command finishes.

No Slack token is required. The helper opens the selected desktop app through its URL scheme. Local diagnostics in `.build/` contain timings, counts and UI roles. They exclude message text, links and clipboard contents.

## Update or troubleshoot

```bash
cd "$HOME/slack-raycast-shortcuts" && git pull --ff-only && ./setup.sh
```

If the commands are missing, verify that Raycast indexes the `commands` subfolder. If lookup fails, check Raycast's permission and try a regular Slack desktop message. To inspect recent results, run `.build/SlackLink copy --stats` from the checkout. Substitute `codex` or `claude` for the other commands.

To uninstall, remove the script directory from Raycast and delete the checkout.
