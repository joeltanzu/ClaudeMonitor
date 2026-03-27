# ClaudeMonitor

A lightweight macOS menu bar app that shows your Claude API usage at a glance — so you always know how close you are to your rate limits.

## Features

- **5-Hour Window** — tracks your short-term token utilization with a live progress bar
- **Weekly Window** — tracks your 7-day rolling usage
- **Color-coded status** — green (under 70%), orange (70–89%), red (90%+)
- **Reset countdowns** — shows relative time until each window resets
- **Auto-refresh** — polls usage every 60 seconds while the popover is open
- **No credentials stored** — reads your Claude Code OAuth token directly from macOS Keychain

## Requirements

- macOS 26.2+
- [Claude Code](https://claude.ai/code) installed and logged in (provides the OAuth token)

## Installation

1. Clone the repo and open `ClaudeMonitor.xcodeproj` in Xcode
2. Build and run (`Cmd+R`)
3. The app appears as a gauge icon in your menu bar

> No API key setup required. ClaudeMonitor reads the OAuth credentials that Claude Code stores in your macOS Keychain automatically.

## How It Works

ClaudeMonitor uses the OAuth token that Claude Code stores under the `Claude Code-credentials` Keychain entry. It calls the Anthropic usage API to fetch your current utilization for the 5-hour and 7-day rate limit windows, then displays them as progress bars in a menu bar popover.

**No credentials are hardcoded or stored by this app.** The token is read on-demand from your Keychain via the macOS `security` CLI.

## Troubleshooting

| Error | Fix |
|---|---|
| "Claude Code credentials not found" | Make sure Claude Code is installed and you've logged in at least once |
| "Token expired" | Run any Claude Code command (`claude`) to refresh the token, then click Refresh |
| API error | Your token may have expired — run a Claude Code command to refresh it |
