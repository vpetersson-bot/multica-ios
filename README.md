# Multica for iOS

A native SwiftUI client for [Multica](https://github.com/multica-ai/multica), the task board where people and AI coding agents work as teammates.

> **Unofficial.** This is an independent, community-built client. It is not affiliated with or endorsed by the Multica team. It talks to the public Multica API and works with Multica Cloud and self-hosted servers.

## Status

Early development. The foundation layer (`MulticaKit`) and the first app screens are done. [`docs/PARITY.md`](docs/PARITY.md) tracks progress toward feature parity with the web app.

## Layout

```text
Package.swift          MulticaKit: models, API client, auth, realtime, observable stores
Sources/MulticaKit/    UI-free, so it builds and tests on Linux too
Tests/MulticaKitTests/ Swift Testing suite with recorded payload fixtures
App/                   SwiftUI iOS/iPadOS app (XcodeGen spec in App/project.yml)
App/Tests, App/UITests App unit tests and XCUITest smoke tests
```

`MulticaKit` holds everything that isn't a view: `Codable` models, an `actor`-based `APIClient`, the WebSocket `RealtimeClient` with heartbeat and jittered reconnect, Keychain session storage, and `@Observable` stores that the views bind to. Keeping it UI-free keeps the logic testable without a simulator.

## Requirements

- Xcode 16 or newer (Swift 6, strict concurrency)
- iOS / iPadOS 18 or newer
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Getting started

```bash
xcodegen generate --spec App/project.yml
open App/Multica.xcodeproj
```

Choose your signing team in the Multica target, then run. To use a self-hosted server, expand **Self-hosted server** on the sign-in screen and enter your API origin, e.g. `https://multica.example.com`.

Run the package tests from the repository root. They run on macOS and on Linux:

```bash
swift test
```

Lint with the formatter that ships with the Swift toolchain:

```bash
swift format lint --strict --recursive Package.swift Sources Tests App
```

## Continuous integration

GitHub Actions runs on every push and pull request:

| Job | What it checks |
| --- | --- |
| Lint | `swift format` in strict mode, `actionlint` |
| MulticaKit · Linux | Build with warnings as errors, run the test suite |
| MulticaKit · macOS | Run the test suite with code coverage |
| iOS app | Generate the project, build, run unit and UI tests on a simulator |

## Design principles

- **Native first.** Use system navigation, sheets, swipe actions, menus, Dynamic Type, dark mode and iPad sidebars instead of reimplementing web widgets.
- **Server semantics win.** Statuses, priorities and inbox types are open string types, so a server that adds a value never breaks decoding. Badge counts come from the server's unread summary. Realtime updates are authoritative.
- **Live by default.** Every on-screen list subscribes to realtime events and refreshes after a reconnect.
- **Apple frameworks only.** SwiftUI and the system components, with no third-party UI or runtime dependencies.

## Contributing

Issues and pull requests are welcome. Please run `swift test` before opening a PR. CI also builds the app on macOS.

## License

[Apache License 2.0](LICENSE). "Multica" is a trademark of its owners and is used here only to describe compatibility.
