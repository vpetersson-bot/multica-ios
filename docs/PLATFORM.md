# Platform features

How the app plugs into iOS, and what each feature needs from the Multica
server or from whoever ships the app. ✅ works today · ⛔ blocked on a step
outside this repository.

| Feature | Status | Blocked on |
| --- | --- | --- |
| Onboarding, create workspace, invitations, invite links | ✅ | |
| Google sign-in | ✅ | |
| Local notifications for inbox items, with actions | ✅ | |
| Agent offline / back online alerts (notification and Inbox) | ✅ | |
| Remote push notifications (APNs) | ⛔ | Server: device-token API and an APNs sender |
| `multica://` links | ✅ | |
| Universal links (`https://multica.ai/...`) | ⛔ | Server: `apple-app-site-association`; release: team ID |
| Home Screen and Lock Screen widgets | ✅ | |
| App Intents and Shortcuts | ✅ | |
| Localization: English, Simplified Chinese | ✅ | |
| TestFlight uploads from CI | 🟡 | First upload runs from `master` after merge, with the `prod` environment's approval ([RELEASING.md](RELEASING.md)) |

## Onboarding and joining a workspace

The flow follows the web app's onboarding:

1. **About you** (optional): `PATCH /api/me/onboarding` with the questionnaire. Unanswered questions are sent as skipped.
2. **Your workspace**, which offers three ways in:
   - pending invitations from `GET /api/invitations`, answered with `POST /api/invitations/{id}/accept|decline`
   - an invite link, previewed with `GET /api/share-links/{code}` and joined with `POST /api/share-links/join`
   - a new workspace, `POST /api/workspaces`
3. `POST /api/me/onboarding/complete` with `invite_accept` or `runtime_skipped`.

Onboarding shows whenever a signed-in person has no workspace, so servers that predate `onboarded_at` behave too. The web's third step, connecting a runtime, is skipped on iPhone because agents run on a computer. The Team tab explains how to start the daemon.

**Create workspace** checks the URL the way the server does. It uses the same slug pattern and the server's reserved-word list (`WorkspaceSlug+Reserved.swift`, generated from `reserved_slugs.json`), and turns a taken URL (409) into an inline message. On Apple platforms, Chinese names are romanised into the URL, as the web does with pinyin.

The workspace list and the account menu also offer **Create Workspace** and **Join Workspace**. Invitation and invite links open the same join sheet, from the web (`/invite/<id>`, `/join?code=`) or the desktop scheme (`multica://invite/<id>`).

## Google sign-in

The server's Google OAuth client is a *web* client. Google only redirects to the web app, and the app can't bring its own client ID. So the app reuses the desktop app's hand-off:

1. `ASWebAuthenticationSession` opens `<web>/login?platform=desktop`. The person signs in there with Google, or with an email code.
2. The web app exchanges the Google code (`POST /auth/google`) and redirects to `multica://auth/callback?token=<jwt>`.
3. The session captures that URL. The app reads the token and continues as after an email code.

The **Continue with Google** button only appears when `GET /api/config` reports a `google_client_id`. Self-hosted servers need the web origin in the server field (for example `:3000`). The API origin serves no login page.

## Notifications

**Remote push is blocked on the server.** Multica has no endpoint for registering a device token and never sends to APNs; the Expo app in the server repository doesn't push either. Until it does, the app posts **local** notifications from what it fetches itself:

- **While running:** the realtime `inbox:new` event refreshes the inbox. Every unread item newer than the last one announced becomes a notification.
- **While suspended:** background app refresh (`BGAppRefreshTask`, identifier `<bundle id>.refresh`) wakes the app. iOS decides when, typically every 15 minutes to a few hours, depending on use and battery. Each wake checks the inbox and agents, then refreshes the widgets.
- **Not after force-quit**, and not while background refresh is off. Only remote push could cover those.

Notifications carry **Mark as Read** and **Archive** actions, group by issue, and open the issue when tapped. Which inbox items exist at all still follows the workspace's notification preferences on the server. The app asks for *provisional* permission, so notifications arrive quietly in Notification Center until the person chooses to keep them prominent. Signing out removes them.

The app announces each item once, and never notifies history on first sign-in. It keeps a watermark per workspace (`InboxNotificationPlanner`) to do this.

### Agent offline alerts

The server has no inbox item for an agent going offline. The app derives it instead:

- it watches each agent's `status` and `runtime_availability`
- it refetches agents on `agent:*` and `daemon:*` events, on reconnect and in background refresh
- it alerts when an agent flips between available and offline

Each flip posts a notification and adds a row to an **Agent Status** section at the top of Inbox, stored on the device. **Settings › Notifications › Agent status alerts** chooses *My agents* (the default), *All agents* or *Off*. "Unstable" runtimes don't alert; only offline ones do.

### What the server needs for real push

1. `POST /api/devices` with `{platform: "ios", token, bundle_id, environment: "sandbox"|"production"}` and `DELETE /api/devices/{token}`, scoped to the user.
2. A sender that subscribes to the inbox-created event, as the Slack and WeCom integrations already do. It should respect notification preferences and send through APNs with a token-based `.p8` key.
3. Ideally, an inbox item for runtime offline and online, so all clients agree.

The client side is small once that exists:

- add the `aps-environment` entitlement
- call `registerForRemoteNotifications()` and send the token
- keep `NotificationPayload` as the content format

## Links

The app opens `multica://` links (the scheme the desktop app also registers) and parses the web's URLs:

| Link | Opens |
| --- | --- |
| `/<workspace>/issues/<ACME-12 or id>`, `multica://issue/<id>?workspace=<slug>` | the issue, in the Inbox tab |
| `/<workspace>/projects/<id>`, `multica://project/<id>` | the project |
| `/<workspace>/inbox`, `multica://inbox` | Inbox |
| `/<workspace>/my-issues`, `multica://my-issues` | Work › My Work |
| `/invite/<id>`, `/join?code=…`, `multica://invite/<id>`, `multica://join?code=…` | the join sheet |
| `multica://new-issue?title=…` | a new issue |
| `multica://open/issue?url=<web URL>` | the desktop app's form, same as the web URL |

A link for another workspace switches to it first. A link opened while signed out waits until sign-in finishes.

**Universal links are blocked on the server.** For `https://multica.ai/...` links to open the app instead of Safari:

1. **Server:** serve this at `https://multica.ai/.well-known/apple-app-site-association` as `application/json`, with `TEAMID.BUNDLEID` replaced by the shipped app's IDs:

   ```json
   {
     "applinks": {
       "details": [
         {
           "appIDs": ["TEAMID.BUNDLEID"],
           "components": [
             { "/": "/*/issues/*" },
             { "/": "/*/projects/*" },
             { "/": "/*/inbox" },
             { "/": "/*/my-issues" },
             { "/": "/invite/*" },
             { "/": "/join", "?": { "code": "?*" } }
           ]
         }
       ]
     }
   }
   ```

2. **App:** add the entitlement to the `Multica` target in `App/project.yml`, then rebuild. The handler (`onContinueUserActivity`) is already in place:

   ```yaml
   com.apple.developer.associated-domains:
     - applinks:multica.ai
   ```

Self-hosted domains can't be listed ahead of time, because associated domains are fixed when the app is signed. Their links work through `multica://`, or by pasting them into the join sheet.

## Widgets

The `MulticaWidgets` extension offers:

- **Inbox:** small, plus Lock Screen circular, inline and rectangular. It shows the unread count.
- **My Issues:** small, medium and large, plus Lock Screen circular and rectangular. It lists open issues assigned to you, most urgent first, and each row opens its issue.

Widgets never hold the session token or call the server. The app writes a `WidgetSnapshot` to the shared app group (`group.<bundle id>`) whenever it refreshes:

- when a session starts
- on issue or inbox events, at most every 30 seconds
- on reconnect
- in background refresh

It then reloads the timelines. Signing out clears the snapshot, so the widgets ask you to sign in.

Unsigned builds, such as CI and simulator builds without a team, have no app group container. There the app falls back to its own defaults, and the widget shows the signed-out state.

## App Intents and Shortcuts

| Intent | What it does |
| --- | --- |
| Open Inbox | opens Inbox |
| Open My Issues | opens Work › My Work |
| Open Issue | opens an issue by identifier, e.g. `ACME-12` |
| New Issue | opens the new-issue form, optionally with a title |
| Get Unread Inbox Count | returns the unread count, from the last refresh |
| Get My Open Issues | returns the number of open issues assigned to you |

All of them are App Shortcuts, so they appear in Spotlight and the Shortcuts app, and Siri understands their phrases without setup.

## Localization

User-facing text lives in String Catalogs:

- `App/Resources/Localizable.xcstrings` covers the app, its intents, and `MulticaKit`, which looks strings up in the main bundle.
- `App/Widgets/Localizable.xcstrings` covers the widgets.
- `App/Resources/InfoPlist.xcstrings` covers permission prompts.
- `App/Resources/AppShortcuts.xcstrings` covers Siri and Shortcuts phrases.

The languages are English and Simplified Chinese. Terminology follows the web app's zh-Hans locale (任务, 智能体, 工作区, 收件箱…).

Xcode only fills catalogs while building in the IDE, and `xcodebuild -exportLocalizations` misses most SwiftUI initialisers. `scripts/localization.py` finds the literals instead:

```bash
python3 scripts/localization.py update   # add new strings, drop unused ones
python3 scripts/localization.py missing  # list strings without a translation
python3 scripts/localization.py check    # what CI runs: fails on missing or untranslated strings
```

Interpolations become SwiftUI's format specifiers (`%lld` for integers, `%@` otherwise). Where the name alone doesn't say which, `scripts/localization-types.json` records the type Xcode chose.
