# WorkRelay

[Türkçe](README.tr.md)

## Windows x64 preview

**[Download WorkRelay 0.9.4 for Windows](https://github.com/yakofps/WorkRelay/raw/f9b95b00fe8c65a997de2a5f27754839a5a104d3/WorkRelay-0.9.4-Windows-x64-Preview.zip)** · [Windows source and notes](Windows/README.md)

The Windows preview prevents idle sleep during a session. It does not override lid sleep or pause other apps. The EXE is unsigned.

On battery, the idle-sleep request ends after 10 minutes or at 25% charge, whichever comes first.

## macOS


WorkRelay is an experimental menu bar app. Keep your selected AI tools active and pause eligible background apps while your Mac is awake. An agent can ask WorkRelay to resume a paused app temporarily.

## Get started

Requires macOS 15 or later and Xcode Command Line Tools.

1. Run `bash build.sh` to build and test the app.
2. Run `open WorkRelay.app` and select your AI tools. For a web tool, add its browser: WorkRelay cannot distinguish tabs.
3. Choose a session duration, then start the session from the menu bar. Use Settings to change language, theme or local notifications.

For compatible agents, copy the local MCP command from the app. The bridge only runs locally and does not sign in or open a network port.

## Packaged beta

**[Download WorkRelay 0.9.0 beta for Apple Silicon](https://github.com/yakofps/WorkRelay/raw/1809c80f5ea166df524a76997427a41cfdf99baa/WorkRelay-0.9.0-macOS-arm64-beta.zip)**

Build an Apple Silicon ZIP and checksum with `bash package-macos.sh dist`. The package includes the MIT license and is ad-hoc signed, not notarized.

## Limits

- WorkRelay does not prevent macOS sleep. If the Mac sleeps, the agent stops. Keep the Mac on a ventilated desk, not in a bag.
- On battery, the session ends below 25%. The 24-hour setting is a timer, not a battery-life guarantee.
- This is a beta build. Local signing is not distribution signing or notarization.

## License

[MIT](LICENSE).
