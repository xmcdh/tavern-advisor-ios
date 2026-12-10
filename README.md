# TavernAdvisor

An iOS companion client for Hearthstone Battlegrounds that streams the game
screen to a private advisor server and plays back short spoken
recommendations. Advisory only: it never sends input to the game.

## How it works

```text
Hearthstone (foreground)
  └─ System broadcast → BroadcastExtension (RPBroadcastSampleHandler)
       2 fps frame grab → downscale to width 1600 → JPEG → WebSocket upload
       ← advice {seq, text, audio_url?} → spoken playback in the extension
AdvisorHost (host app)
  Instructions page + RPSystemBroadcastPickerView to start the broadcast
  Background-audio keepalive + second WebSocket as a voice fallback
Advisor server (not in this repo)
  Board recognition → recommendation → advice text / optional TTS audio
```

## Components

| Path | Role |
| --- | --- |
| `AdvisorHost/` | Host app: instructions UI, broadcast picker, voice fallback |
| `BroadcastExtension/` | ReplayKit broadcast upload extension: frame capture, downscale, JPEG, WebSocket |
| `Shared/` | Build-time configuration and advice audio playback |
| `project.yml` | XcodeGen project definition (host app + embedded extension) |
| `.github/workflows/ios-unsigned.yml` | CI: builds an unsigned IPA on a macOS runner |

Design notes:

- The extension is self-contained (no App Groups), because free-certificate
  re-signing makes shared containers unreliable. Server configuration is
  therefore injected at build time; see Configuration below.
- The extension runs under a tight memory budget (~50 MB), so it keeps no
  sample buffers, captures at 2 fps, downscales before JPEG encoding, and
  keeps a single upload in flight (frames are dropped, never queued).
- The extension bundle ID is resolved at runtime from `PlugIns/*.appex`,
  since re-signing tools may rewrite bundle identifiers.

## Configuration

`Shared/Config.swift` contains placeholders only:

```swift
static let serverURL = URL(string: "wss://REPLACE_ME.example/ws")!
static let pairingToken = "REPLACE_ME"
```

Real endpoints and tokens must never be committed. CI can inject them from
repository secrets (`ADVISOR_SERVER_URL`, `ADVISOR_PAIRING_TOKEN`) — but note
that build artifacts of a public repository are downloadable by anyone, so
only inject real values in a private fork or a local build.

## Building

### CI (no Mac required)

Pushing to `main` (or running the workflow manually) builds an unsigned IPA
on a GitHub Actions macOS runner and uploads it as the
`TavernAdvisor-unsigned` artifact. The workflow verifies that
`PlugIns/BroadcastExtension.appex` is present in the package.

Install the unsigned IPA by re-signing it with
[SideStore](https://sidestore.io/) under a free Apple ID. The app occupies
2 App IDs (host + extension) and needs a refresh every 7 days.

### Local (Mac with Xcode)

```sh
brew install xcodegen
xcodegen generate
open TavernAdvisor.xcodeproj
```

The project is generated from `project.yml`; the `.xcodeproj` is not
committed. Deployment target is iOS 16. Signing is disabled in the project
settings (`CODE_SIGNING_ALLOWED=NO`) because distribution is via re-signing.

## Requirements

- iOS 16 or later
- A reachable advisor server speaking the frame/advice WebSocket protocol
  (server implementation is not part of this repository)

## Acknowledgements

The advisor server this client talks to builds on open-source research
projects, used under the MIT License:

- [AutoTavern](https://github.com/MCG-NJU/AutoTavern) (TavernGym simulator
  and TavernBench) — © 2026 The AutoTavern Authors
- asd-HS (policy network) — MIT License

This repository contains only the iOS client, written from scratch; it
includes no code or data from the projects above.

Hearthstone and Hearthstone Battlegrounds are trademarks of Blizzard
Entertainment, Inc. This is an independent, non-commercial research
project, not affiliated with, endorsed, sponsored or approved by Blizzard
Entertainment. No game assets are distributed in this repository.
