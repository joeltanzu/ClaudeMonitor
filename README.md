# ClaudeMonitor

> A macOS menu bar monitor for Claude Code usage, built so your rate-limit window is always visible without opening another dashboard.

![version](https://img.shields.io/badge/version-1.0-00d4aa?style=flat-square)
![platform](https://img.shields.io/badge/platform-macOS%2026.2+-lightgrey?style=flat-square)
![swift](https://img.shields.io/badge/swift-5+-orange?style=flat-square)
![ui](https://img.shields.io/badge/ui-SwiftUI-0a84ff?style=flat-square)

---

## What it does

ClaudeMonitor is a small SwiftUI menu bar app that shows your Claude API usage at a glance. It reads the Claude Code OAuth credentials already stored in your macOS Keychain, calls the usage API, and displays the current 5-hour and weekly utilization windows.

The intent is calm visibility: no extra API key management, no heavy dashboard, just the numbers you need before you start another session.

## Features

- Menu bar percentage label that reflects current 5-hour usage
- Color-coded status: green under 70%, orange from 70% to 89%, red at 90% and above
- Popover view for both 5-hour and weekly usage windows
- Progress bars with reset countdowns
- Manual refresh button
- Automatic polling with longer intervals when usage is low and shorter intervals near limits
- OAuth refresh handling for recoverable auth failures
- Keychain polling when Claude Code needs an external re-authentication
- Rate-limit backoff for API `429` responses
- No Claude API key required and no credentials stored by this app

## Requirements

- macOS 26.2+
- Xcode
- [Claude Code](https://claude.ai/code) installed and signed in

## Getting started

1. Clone the repository.
2. Open `ClaudeMonitor.xcodeproj` in Xcode.
3. Build and run with `Cmd-R`.
4. Keep Claude Code signed in so the app can read the existing Keychain credential.

Once running, ClaudeMonitor appears in the menu bar as a compact usage percentage. Open the menu bar item to see detailed window usage, reset timing, and refresh controls.

## How it works

ClaudeMonitor reads the OAuth credential that Claude Code stores in Keychain under `Claude Code-credentials`. It then calls the Anthropic usage endpoint and maps the returned utilization windows into the menu bar label and popover progress bars.

If the access token expires, the app attempts a refresh cycle. If the refresh token itself has expired, ClaudeMonitor asks you to run any Claude Code command in Terminal; after Claude Code updates Keychain, ClaudeMonitor detects the new credential and resumes polling.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Claude Code credentials not found` | Install Claude Code and sign in at least once. |
| `Session fully expired` | Run any Claude Code command, such as `claude`, then wait for ClaudeMonitor to detect the refreshed Keychain token. |
| `Auth error` | Use **Re-authenticate** when shown, or refresh after Claude Code updates its credentials. |
| `Rate limited` | Wait for the auto-retry time shown in the popover, or refresh later. |

## Built with

- SwiftUI `MenuBarExtra` for the menu bar surface
- Observation for app state
- macOS Keychain access through Security APIs
- URLSession for usage and OAuth refresh requests

## Security notes

- ClaudeMonitor does not ask for or store a Claude API key.
- The app reads Claude Code's existing Keychain credential locally.
- Refreshed OAuth tokens are written back to Keychain on a best-effort basis so Claude Code and ClaudeMonitor stay aligned.