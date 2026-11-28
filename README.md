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

Choose your signing team in the Multica target, then run.

## Self-hosted servers

The app works with [self-hosted Multica](https://github.com/multica-ai/multica/blob/main/SELF_HOSTING.md) as well as Multica Cloud. On the sign-in screen, expand **Self-hosted server** and enter either address of your deployment:

- the web origin, e.g. `https://multica.example.com` or `http://192.168.1.20:3000` (the web server proxies the API, auth and WebSocket routes), or
- the API origin, e.g. `http://192.168.1.20:8080`.

The app checks the address against `GET /api/config` before sending a code and remembers it for next time. Settings shows which server you are on, whether it is self-hosted, and its version.

- **Sign-in codes without email:** if your server has no email provider configured, the code is printed in the backend logs (`[DEV] Verification code for …`).
- **Plain HTTP** is allowed on the local network (local hostnames, `.local` and private addresses). Anywhere else iOS requires HTTPS, so put a TLS-terminating reverse proxy in front of the server.
- **Uploads** stored on the server itself (relative `/uploads/…` URLs) are resolved against the server address.

CI starts the official self-hosted Docker stack and runs the integration suite against both its API and web origins. To run it locally against your own server:

```bash
MULTICA_INTEGRATION_URL=http://localhost:8080 \
MULTICA_INTEGRATION_TOKEN=$(scripts/selfhosted-token.sh http://localhost:8080 you@example.com multica-backend-1) \
swift test --filter "IntegrationTests|SelfHostedAddressTests"
```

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
| Lint | `swift format` in strict mode |
| Official actions only | Fails if a workflow uses any action not published by GitHub (`actions/*`) |
| MulticaKit · Linux | Build with warnings as errors, run the test suite |
| MulticaKit · macOS | Run the test suite with code coverage |
| Self-hosted Multica server | Starts the official self-hosted Docker stack, signs in, and runs the integration suite against its API and web origins |
| iOS app · iPhone / iPad | Build once, run unit tests, then the UI suite (signed-in tour and landscape) on every supported iPhone and iPad screen class, with screenshots as artifacts |

## Design principles

- **Native first.** Use system navigation, sheets, swipe actions, menus, Dynamic Type, dark mode and iPad sidebars instead of reimplementing web widgets.
- **Server semantics win.** Statuses, priorities and inbox types are open string types, so a server that adds a value never breaks decoding. Badge counts come from the server's unread summary. Realtime updates are authoritative.
- **Live by default.** Every on-screen list subscribes to realtime events and refreshes after a reconnect.
- **Apple frameworks only.** SwiftUI and the system components, with no third-party UI or runtime dependencies.

## Contributing

Issues and pull requests are welcome. Please run `swift test` before opening a PR. CI also builds the app on macOS.

## License

[Apache License 2.0](LICENSE). "Multica" is a trademark of its owners and is used here only to describe compatibility.
