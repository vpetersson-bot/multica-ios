# Multica for iOS, iPadOS and macOS

A native [Multica](https://github.com/multica-ai/multica) client for iOS, iPadOS and macOS, built from one SwiftUI codebase. Multica is the task board where people and AI coding agents work as teammates.

> **Unofficial.** This is an independent, community-built client. It is not affiliated with or endorsed by the Multica team. It talks to the public Multica API and works with Multica Cloud and self-hosted servers.

## Screenshots

### iPhone

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-light-inbox.png" width="200" alt="Inbox with notifications from agents and teammates on iPhone, light mode"><br><sub>Inbox</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-issue.png" width="200" alt="Issue detail with sub-issues, attachments and its agent runs on iPhone, light mode"><br><sub>Issue and runs</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-work.png" width="200" alt="Work tab showing all issues grouped by status on iPhone, light mode"><br><sub>Work</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-project.png" width="200" alt="Project overview with its status, priority and lead on iPhone, light mode"><br><sub>Project</sub></td>
  </tr>
</table>

<details>
<summary>More iPhone screens and dark mode</summary>

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-light-chat.png" width="200" alt="Chat conversation with an agent that is working on iPhone, light mode"><br><sub>Chat</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-team.png" width="200" alt="Team tab with agents, docs, squads and members on iPhone, light mode"><br><sub>Team</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-autopilot.png" width="200" alt="Autopilot detail with its assignee, schedule and prompt on iPhone, light mode"><br><sub>Autopilots</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-light-settings.png" width="200" alt="Settings with account, personal and workspace sections on iPhone, light mode"><br><sub>Settings</sub></td>
  </tr>
</table>

#### Dark mode

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-dark-inbox.png" width="200" alt="Inbox with notifications from agents and teammates on iPhone, dark mode"><br><sub>Inbox</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-issue.png" width="200" alt="Issue detail with sub-issues, attachments and its agent runs on iPhone, dark mode"><br><sub>Issue and runs</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-work.png" width="200" alt="Work tab showing all issues grouped by status on iPhone, dark mode"><br><sub>Work</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-project.png" width="200" alt="Project overview with its status, priority and lead on iPhone, dark mode"><br><sub>Project</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-dark-chat.png" width="200" alt="Chat conversation with an agent that is working on iPhone, dark mode"><br><sub>Chat</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-team.png" width="200" alt="Team tab with agents, docs, squads and members on iPhone, dark mode"><br><sub>Team</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-autopilot.png" width="200" alt="Autopilot detail with its assignee, schedule and prompt on iPhone, dark mode"><br><sub>Autopilots</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-dark-settings.png" width="200" alt="Settings with account, personal and workspace sections on iPhone, dark mode"><br><sub>Settings</sub></td>
  </tr>
</table>

</details>

### iPad

On iPad, lists and their detail sit side by side in split views.

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/ipad-inbox.png" width="400" alt="Inbox with notifications from agents and teammates on iPad"><br><sub>Inbox</sub></td>
    <td align="center"><img src="docs/screenshots/ipad-issue.png" width="400" alt="Issue detail with sub-issues, attachments and its agent runs on iPad"><br><sub>Issue and runs</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/ipad-work.png" width="400" alt="Work tab showing all issues grouped by status on iPad"><br><sub>Work</sub></td>
    <td align="center"><img src="docs/screenshots/ipad-project.png" width="400" alt="Project overview with its status, priority and lead on iPad"><br><sub>Project</sub></td>
  </tr>
</table>

<details>
<summary>More iPad screens</summary>

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/ipad-chat.png" width="400" alt="Chat conversation with an agent that is working on iPad"><br><sub>Chat</sub></td>
    <td align="center"><img src="docs/screenshots/ipad-team.png" width="400" alt="Team tab with agents, docs, squads and members on iPad"><br><sub>Team</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/ipad-autopilot.png" width="400" alt="Autopilot detail with its assignee, schedule and prompt on iPad"><br><sub>Autopilots</sub></td>
    <td align="center"><img src="docs/screenshots/ipad-settings.png" width="400" alt="Settings with account, personal and workspace sections on iPad"><br><sub>Settings</sub></td>
  </tr>
</table>

</details>

### Mac

A sidebar keeps your inbox, saved views, projects and workspace sections within reach.

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/mac-inbox.png" width="480" alt="Native Mac window with the workspace sidebar and inbox"><br><sub>Sidebar and inbox</sub></td>
    <td align="center"><img src="docs/screenshots/mac-work.png" width="480" alt="All Issues board grouped by status beside the Mac sidebar"><br><sub>Work</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/mac-issue.png" width="480" alt="Mac issue detail with its active agent run, properties and sub-issues"><br><sub>Issue and runs</sub></td>
    <td align="center"><img src="docs/screenshots/mac-project.png" width="480" alt="Project overview with status, properties and progress beside the Mac sidebar"><br><sub>Project</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/mac-sign-in.png" width="480" alt="Mac sign-in window with the email field, self-hosted server option and Google sign-in centred"><br><sub>Sign in</sub></td>
    <td></td>
  </tr>
</table>

All screenshots use the built-in demo data. New captures come from master’s UI tours; the original iPhone images are preserved. CI uploads `screenshots-iphone`, `screenshots-ipad` and `screenshots-macos`; [capture sources and sizes](docs/screenshots/README.md) are recorded alongside the optimized PNGs. `scripts/update-screenshots.sh` refreshes the iPhone and iPad sets.

## Status

Early development. The foundation layer (`MulticaKit`) and the first app screens are done. [`docs/PARITY.md`](docs/PARITY.md) tracks progress toward feature parity with the web app.

## Layout

```text
Package.swift          MulticaKit: models, API client, auth, realtime, observable stores
Sources/MulticaKit/    UI-free, so it builds and tests on Linux too
Tests/MulticaKitTests/ Swift Testing suite with recorded payload fixtures
App/                   SwiftUI app for iOS, iPadOS and macOS (XcodeGen spec in App/project.yml)
App/Tests, App/UITests App unit tests and XCUITest smoke tests
```

`MulticaKit` holds everything that isn't a view: `Codable` models, an `actor`-based `APIClient`, the WebSocket `RealtimeClient` with heartbeat and jittered reconnect, Keychain session storage, and `@Observable` stores that the views bind to. Keeping it UI-free keeps the logic testable without a simulator.

## Requirements

- Xcode 16 or newer (Swift 6, strict concurrency)
- iPhone: iOS 18+; iPad: iPadOS 18+; Mac: macOS 15+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Getting started

```bash
# Optional: set DEVELOPMENT_TEAM in this git-ignored file for signed builds.
cp -n App/Local.xcconfig.example App/Local.xcconfig
scripts/setup.sh
open App/Multica.xcodeproj
```

Run `scripts/setup.sh` once per clone. It sets `core.hooksPath` to the committed `.githooks` directory and generates the project. After merges, checkouts and rebases, the hooks regenerate it automatically so new Swift files are included. If XcodeGen is missing, they print an installation hint. You can also regenerate manually with `xcodegen generate --spec App/project.yml`. Setup replaces this clone's existing hooks path, if configured.

For signed local builds, copy `App/Local.xcconfig.example` to `App/Local.xcconfig` and set `DEVELOPMENT_TEAM` to your Apple Developer team ID. This git-ignored file applies to the app, widget and test targets in Debug and Release, and survives `xcodegen generate`. Then build and run.

`App/Config.xcconfig` optionally includes the local file, so it is safe to leave it absent for simulator or unsigned builds. CI keeps building unsigned with `CODE_SIGNING_ALLOWED=NO` and does not need a team.

Choose **Multica** and an iPhone/iPad simulator or device for iOS and iPadOS. Choose **MulticaMac** and **My Mac** for macOS.

## Mac app

The Mac app shares its SwiftUI screens with iPhone and iPad and adds a sidebar window for inbox, views, projects, chat, team and autopilots. Open an issue in a separate window from its context menu, or open another main window with ⇧⌘N.

Menu commands include New Issue (⌘N), Search (⌘K), Refresh (⌘R) and section navigation (⌘1–⌘5). **Multica → Settings…** (⌘,) opens a separate Settings window with the same account and workspace pages. Platform differences live in `App/Sources/Platform`.

Tagged Mac releases publish a Developer ID signed, notarised and stapled `Multica-<version>-macOS.zip` to [GitHub Releases](https://github.com/vpetersson/swift-multica/releases) when release signing is configured. See the release instructions below for the required credentials.

CI's **macOS app** job builds it with Swift warnings as errors, runs the unit tests and a UI tour on macOS (the tour's screenshots are uploaded as `screenshots-macos`), and uploads an unsigned universal build as the `Multica-macOS-unsigned` artifact. To open the unsigned build, right-click it and choose **Open**.

### Releasing the Mac app

`.github/workflows/release-macos.yml` signs the app with a cloud-managed Developer ID certificate, notarises and staples it, and publishes `Multica-<version>-macOS.zip`. Push a `v1.2.3` tag, or run it by hand from `master` in the Actions tab. Its job uses the `prod` environment, so every run waits for approval, and only that environment holds the secrets:

| Secret | Value |
| --- | --- |
| `APPLE_TEAM_ID` | The 10-character team ID |
| `ASC_KEY_ID`, `ASC_ISSUER_ID` | An App Store Connect API key with the Admin role, which cloud-managed Developer ID signing needs |
| `ASC_KEY_P8` | The key's `AuthKey_<id>.p8`, base64-encoded (`base64 -i AuthKey_XXXX.p8`) |

The bundle ID is `com.vpetersson.multica`. To change it, set the `MULTICA_BUNDLE_ID` repository variable. Tag runs attach the zip to the GitHub release. For tags to deploy, the `prod` environment must allow `v*` tags as well as protected branches. Without the secrets, for example in a fork, the workflow prints a notice and succeeds without signing anything.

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

## Platform features

Notifications, links, widgets, Shortcuts, localization and what each needs from the server are covered in [`docs/PLATFORM.md`](docs/PLATFORM.md). [`docs/RELEASING.md`](docs/RELEASING.md) covers TestFlight.

## Continuous integration

GitHub Actions runs on every push and pull request:

| Job | What it checks |
| --- | --- |
| Lint | `swift format` in strict mode |
| Localization | Every UI string is in a String Catalog and translated (`scripts/localization.py check`) |
| Official actions only | Fails if a workflow uses any action not published by GitHub (`actions/*`) |
| MulticaKit · Linux | Build with warnings as errors, run the test suite |
| MulticaKit · macOS | Run the test suite with code coverage |
| macOS app | Build the native Mac app with warnings as errors, run app tests and the Mac UI tour, and upload screenshots and an unsigned universal build |
| Self-hosted Multica server | Starts the official self-hosted Docker stack, signs in, and runs the integration suite against its API and web origins |
| iOS build | Compiles the app with Swift warnings as errors and runs the unit tests (about 5 minutes). This is the check to require on `master` |
| iOS UI tests · iPhone / iPad | The UI suite (signed-in tour and landscape) with screenshots as artifacts. Pull requests run it on an iPhone Pro and a 13-inch iPad Pro; `master` and manual runs cover every supported screen class. One iPhone and one iPad class also take the README screenshots |

## Design principles

- **Native first.** Use system navigation, sheets, swipe actions, menus, Dynamic Type, dark mode and iPad sidebars instead of reimplementing web widgets.
- **Server semantics win.** Statuses, priorities and inbox types are open string types, so a server that adds a value never breaks decoding. Badge counts come from the server's unread summary. Realtime updates are authoritative.
- **Live by default.** Every on-screen list subscribes to realtime events and refreshes after a reconnect.
- **Apple frameworks only.** SwiftUI and the system components, with no third-party UI or runtime dependencies.

## Contributing

Issues and pull requests are welcome. Please run `swift test` before opening a PR. CI also builds the app on macOS.

## License

[Apache License 2.0](LICENSE). "Multica" is a trademark of its owners and is used here only to describe compatibility.
