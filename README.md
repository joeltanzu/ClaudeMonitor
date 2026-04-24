# ClaudeMonitor

A macOS menu bar app that shows your Claude API usage at a glance — so you always know how close you are to your rate limits.

![ClaudeMonitor menu bar screenshot](screenshot.png)

## Features

- Live progress bars for the 5-hour and 7-day rolling usage windows
- Color-coded indicators: green (<70%), orange (70–89%), red (90%+)
- Countdown to each window's reset
- Auto-refreshes every 60 seconds while the popover is open
- Zero config — reads your Claude Code OAuth token directly from Keychain

## Requirements

- macOS 26+
- [Claude Code](https://claude.ai/code) installed and signed in

## Installation

1. Clone the repo
2. Open `ClaudeMonitor.xcodeproj` in Xcode
3. Build and run (`⌘R`)

The app lives in your menu bar as a gauge icon.

## How it works

ClaudeMonitor reads the OAuth token that Claude Code stores in your Keychain under `Claude Code-credentials`, then calls the Anthropic usage API to fetch your current utilization for each rate limit window.

No API keys needed. No credentials are stored by this app.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Claude Code credentials not found" | Make sure Claude Code is installed and you've signed in at least once |
| "Token expired" | Run any Claude Code command (e.g. `claude`) to refresh the token, then click Refresh |
