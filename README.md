# WorkRelay

[Türkçe](README.tr.md)

## Downloads

- **[macOS 0.9.2 beta · Apple Silicon](https://github.com/yakofps/WorkRelay/raw/5d2c314391e891fd9dce7277cdcb5e050b8c7e28/WorkRelay-0.9.2-macOS-arm64-beta.zip)** · [SHA-256](https://github.com/yakofps/WorkRelay/raw/5d2c314391e891fd9dce7277cdcb5e050b8c7e28/WorkRelay-0.9.2-macOS-arm64-beta.zip.sha256)
- **[Windows 0.9.4 preview · x64](https://github.com/yakofps/WorkRelay/raw/f9b95b00fe8c65a997de2a5f27754839a5a104d3/WorkRelay-0.9.4-Windows-x64-Preview.zip)** · [Windows source and notes](Windows/README.md)

The Windows preview prevents idle sleep during a session; it does not override lid sleep or pause apps. The unsigned EXE releases its awake request after 10 minutes on battery or at 25% charge, whichever comes first.

## WorkRelay walkthrough

[![WorkRelay MacBook opening preview](docs/workrelay-macbook-preview.webp)](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-EN-1080p.mp4)

**[▶ Watch in English](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-EN-1080p.mp4)** · [▶ Watch in Turkish](https://cdn.jsdelivr.net/gh/yakofps/WorkRelay@fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-TR-1080p.mp4)

[Download MP4: English](https://github.com/yakofps/WorkRelay/raw/fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-EN-1080p.mp4) · [Turkish](https://github.com/yakofps/WorkRelay/raw/fa9d10e487900132e7e3e75fa891f445bc87b8d5/WorkRelay-MacBook-Anlatim-TR-1080p.mp4)

The MacBook walkthrough shows tool selection, focus sessions, pausing and waking apps, and agent app controls in the macOS beta.

## macOS

WorkRelay is an experimental menu bar app. Keep your selected AI tools active and pause eligible background apps while your Mac is awake. An agent can ask WorkRelay to resume a paused app temporarily.

## Get started

Requires macOS 15 or later and Xcode Command Line Tools.

1. Run `bash build.sh` to build and test the app.
2. Run `open WorkRelay.app` and select your AI tools. For a web tool, add its browser: WorkRelay cannot distinguish tabs.
3. Choose a session duration, then start the session from the menu bar. Use Settings to change language, theme or local notifications.

For compatible agents, copy the local MCP command from the app. The bridge only runs locally and does not sign in or open a network port.

## Packaged beta

Build an Apple Silicon ZIP and checksum with `bash package-macos.sh dist`. The package includes the MIT license and is ad-hoc signed, not notarized.

## Limits

- WorkRelay does not prevent macOS sleep. If the Mac sleeps, the agent stops. Keep the Mac on a ventilated desk, not in a bag.
- On battery, the session ends below 25%. The 24-hour setting is a timer, not a battery-life guarantee.
- This is a beta build. Local signing is not distribution signing or notarization.

## Agent app controls

In Settings, choose **Open and quit apps → Approve an app…**, or turn on **Allow all eligible apps** to skip individual approvals during an active session. Both are opt-in. Protected apps are excluded, and WorkRelay verifies an installed app’s signature before launch.

- Use the local MCP connection and start a WorkRelay session before issuing commands.
- A running app is left alone. The agent can request Quit only for the exact instance it opened through the same connection during this session. WorkRelay never force-quits or dismisses save dialogs.
- Revoking a permission blocks further requests unless the app still qualifies under the bulk setting. Ending a session does not quit apps. The agent cannot supply file paths, URLs, shell commands or launch arguments.

## Updates

WorkRelay checks GitHub at startup and every six hours while running. **Check for updates** runs a check now. Compatible updates appear in the app, with an optional macOS notification and a GitHub download link. In 0.9.2, installation is manual.

## License

[MIT](LICENSE).
