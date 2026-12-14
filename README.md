# Agents

A native macOS app for running several Claude Code sessions side by side. Each `claude` session gets a row in a sidebar with its status, and a live terminal you can read and type into, instead of a pile of Terminal windows.

![Agents with two sessions](docs/screenshot.png)

## What it does

- **Sidebar** of every agent: name, project folder, status (Working, Waiting for you, Done, Stopped) and start time. Agents that need input get a badge.
- **Live session** for the selected agent: the real interactive `claude` TUI in an embedded terminal (SF Mono, dark theme, ⌘+ / ⌘- / ⌘0 for text size). The header has Reveal Folder, Stop, Resume and Remove.
- **New agent** (⌘N): pick a folder, type the task, optionally name it. Runs `claude "<task>" --permission-mode auto` in that folder.
- **Request API** so other scripts or sessions can start agents without bringing the app forward (see below).
- **Persistence**: the list survives restarts. Finished agents keep a readable transcript, rebuilt from Claude Code's own session log, until you remove them. Resume reopens a session with `claude --resume`.
- **Notifications** when an agent finishes or is waiting for you, plus a Dock badge with the number waiting.
- Sessions are children of the app. Quitting asks before stopping running agents.

Status comes from Claude Code hooks (`UserPromptSubmit`, `PostToolUse`, `Stop`, `Notification`) that the app passes to each session with `--settings`. Your own settings and hooks are left alone. A session that has printed nothing for 15 seconds while marked Working is shown as Waiting, which covers prompts that fire no hook, such as the folder-trust question.

## Requirements

- macOS 14 or later
- Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- The `claude` CLI on your login shell's `PATH`

## Build

```sh
export DEVELOPMENT_TEAM=YOURTEAMID   # or: echo YOURTEAMID > .team  (git-ignored)
./build.sh             # build only
./build.sh --install   # build and copy to /Applications/Agents.app
```

The app icon is drawn in code: `tools/make-icon.sh` regenerates the icon set.

## Request API

Drop a JSON file into `~/Library/Application Support/Agents/requests/`. The app watches the folder, handles each file, then deletes it (files it can't handle move to `requests/failed/`).

Start an agent:

```json
{
  "name": "Fix login bug",
  "cwd": "/path/to/project",
  "prompt": "Find why login fails on Safari and fix it.",
  "args": ["--model", "opus"]
}
```

`name` and `args` are optional. The prompt is passed to `claude` as a single argument; it never goes through a shell. Every agent also gets `--permission-mode auto` and a fixed `--session-id`.

Other requests:

```json
{ "send": "Fix login bug", "text": "Yes, go ahead." }
{ "stop": "Fix login bug" }
{ "remove": "Fix login bug" }
```

`send` types the text into the session and presses Return. Targets can be an agent's name or id.

You can also start the app with a request: `open -g -a Agents --args --request /path/to/request.json` (only read at launch; once the app is running, use the folder).

### launch-agent.sh

`tools/launch-agent.sh` writes a request safely (with `plutil`, so quotes and `$` in the prompt are harmless) and opens the app in the background:

```sh
tools/launch-agent.sh "<name>" "<project folder>" <prompt-file> [extra claude args...]
```

## License

MIT
