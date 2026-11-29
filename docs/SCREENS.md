# Screen inventory and native design

Every screen in the Multica web app, and how the iOS app presents it. The web UI is the functional reference. The iOS design follows the Human Interface Guidelines and uses system components only: `NavigationSplitView`/`NavigationStack`, `TabView` (sidebar-adaptable on iPad), `List`, `Form`, `Menu`, `.searchable`, `.swipeActions`, `.contextMenu`, sheets with detents, `ShareLink`, `PhotosPicker`, `Charts`.

## Information architecture

The web app has a rail with four areas (**Work**, **Team**, **Chat**, **Auto**), plus global **Search**, **New issue** and **Settings**. On iOS the areas become tabs. Inbox is promoted to its own tab because it is the primary entry point on a phone.

| Tab | Contents (web equivalent) |
| --- | --- |
| Inbox | Inbox, snoozed, archived |
| Work | All issues, My work, Working, Subscribed, saved views, projects |
| Chat | Chat sessions with agents |
| Team | Agents, squads, members, skills, runtimes, analytics/usage; Docs (knowledge base) while the server enables it |
| Auto | Autopilots |

Settings opens from the account avatar in the navigation bar. On iPad the tab bar becomes a sidebar (`.sidebarAdaptable`), and list/detail screens use `NavigationSplitView`.

Search is a `.searchable` field on Work and a global search sheet. New issue is a toolbar button on every tab.

## Screens

Status: ✅ built · 🟡 partial · ⬜ to do

### Auth and onboarding

| Web screen | iOS design | Status |
| --- | --- | --- |
| Login (email → code) | Two-step `Form` with code autofill; disclosure for a self-hosted server | ✅ |
| Google sign-in | `ASWebAuthenticationSession` on the web's desktop hand-off page; shown when the server offers Google | ✅ |
| Onboarding / welcome | Optional "about you" questions, then invitations, invite link or a new workspace | ✅ |
| Create workspace | `Form` sheet: name, URL (follows the name, server rules and reserved words), issue prefix | ✅ |
| Invitations / join via link | Pending invitations with Accept/Decline in onboarding and the workspace list; join sheet for pasted or opened invite links | ✅ |

### Work

| Web screen | iOS design | Status |
| --- | --- | --- |
| Inbox (list, filters, mark read, archive) | Plain `List`, unread dot, leading swipe = read, trailing swipe = archive (tap to confirm), filter `Menu` | ✅ |
| Inbox snooze / snoozed / archived | Swipe action → snooze `Menu` (later today, tomorrow, next week, custom date); segmented filter | ⬜ |
| All issues: board and list layouts | List grouped by status; board as horizontally paged status columns (one per page on iPhone, three on iPad); layout picker in the view menu | ✅ |
| Issue filters, sort, display options | Filter sheet (`Form` with pickers and toggles), sort `Menu`, active filters as tokens in `.searchable` | ✅ |
| My work / Working / Subscribed | Built-in views in the Work sidebar | ✅ |
| Saved views (list, create, edit) | Views section in Work; create/edit `Form` sheet | ✅ |
| Issue detail | Scrolling detail: title, property chips (`Menu` pickers), Markdown description, sub-issues, relations, activity | ✅ |
| Issue edit title / description | Inline edit mode with a Markdown toolbar above the keyboard | ✅ |
| Sub-issues and stages | Section with progress ring; add via sheet; reorder with `EditButton` | ✅ |
| Blockers / relations | Relations section; add via issue search sheet | ✅ |
| Labels | Multi-select picker sheet with search and colour swatches | ✅ |
| Custom properties | Rows in an "Properties" disclosure group, typed editors | ✅ |
| Comments: post, reply, threads | Composer pinned above the keyboard, reply threading | ✅ |
| Comments: edit, delete, resolve, reactions | `.contextMenu` on comment; emoji reaction bar | ✅ |
| Mentions (@member, @agent) | Inline suggestion list above the keyboard while typing `@` | ✅ |
| Attachments | `PhotosPicker`, camera, document picker; Quick Look preview | ✅ |
| Images (attachments, `![]()` in Markdown) | Inline thumbnail loaded with the session's credentials; tap opens Quick Look full screen (zoom, Share, Markup, swipe between the images on screen) | ✅ |
| Execution log / agent runs and transcripts | "Runs" section (active runs with Stop, latest finished, all runs list); transcript screen with tool calls as collapsible rows, live updates | ✅ |
| Wakeups | Row in issue detail; create sheet | ⬜ |
| Deliverables preview | Quick Look | ⬜ |
| New issue | `Form` sheet with pickers; agent-assignment hint | ✅ |
| Projects list | List with icon, status, lead and progress bar; scope menu (all, active, closed, archived) with counts, sort menu, swipe to archive or restore | ✅ |
| Project detail: overview, issues, activity | Segmented control (Overview / Issues / Activity); overview with properties, `Charts` weekly trend, forecast and breakdown by assignee/label (rows open the filtered issues); paged activity | ✅ |
| Project create / edit, resources | `Form` sheet: title, icon, description, status, priority, lead, dates, access and members; resources section with swipe to remove and an add sheet (GitHub repo with branch, or a local folder on a chosen machine) | ✅ |
| Project archive / restore, subscribe, delete | Toolbar menu; archive asks first when issues are open or autopilots would pause; completing a project offers to archive it | ✅ |
| Project workflow | Workflow picker | ⬜ |
| Pins | Pinned section at the top of Work | ✅ |
| Search | Global search sheet across issues and projects, recent searches | ✅ |

### Chat

| Web screen | iOS design | Status |
| --- | --- | --- |
| Session list | List with agent avatar, last message, unread dot, pinned first | ✅ |
| Conversation | Message bubbles, Markdown, pending/retry, typing indicator, live replies | ✅ |
| Cancel run, queue vs steer, quick actions | Stop button replaces Send while the agent is working; hold Send to add to the current run or start after it; queued follow-ups; quick actions as suggestion chips; live run transcript | ✅ |
| Attachments in chat | `PhotosPicker` / document picker in the composer | ✅ |
| Pin, rename, archive sessions | Swipe actions, `.contextMenu` and the conversation menu; archived list | ✅ |

### Team

| Web screen | iOS design | Status |
| --- | --- | --- |
| Agents list (all / mine) | Mine / All / Archived scopes with counts, search, availability dot, owner, 30-day runs and a 7-day sparkline; swipe to archive or restore | ✅ |
| Agent detail: overview, activity, instructions, skills, env, custom args | Detail screen with sections: overview, 30-day activity `Charts` and recent runs (Stop all), instructions and custom args in a dedicated editor screen, skills with on/off switches and a picker, env behind an audited reveal, runtime binding, profile and access form, archive and restore; Message starts a chat | ✅ |
| New agent (AI-assisted and manual) | Sheet from Team or Agents: manual `Form` (name, description, runtime, access, instructions, skills), or a conversation with the builder agent whose draft is reviewed and edited before creating | ✅ |
| Squads list / detail | List with leader and size; detail with leader, hand-off mode, roster with live status and roles (add, remove, set role, make leader), instructions; create, edit and delete | ✅ |
| Member detail | Profile card with role, email, join date, owned agents and assigned issues | ✅ |
| Skills list / detail | Searchable list; detail with rendered `SKILL.md` and files; create, edit, import from URL, delete | ✅ |
| Runtimes list / detail | List with status, provider and owner; detail with properties, usage `Charts` (daily cost, by agent, by hour) over 7/30/90 days, its agents, local skills with import, delete when offline | ✅ |
| Usage / analytics | `Charts` dashboard: cost, tokens, runs, success rate, time and cache share; daily cost, cost by agent, by model, time by agent, failures | ✅ |
| Apps (integrations) | List of apps with connect state; detail opens web auth where needed | ⬜ |

### Auto

| Web screen | iOS design | Status |
| --- | --- | --- |
| Autopilots list | List with schedule summary and enabled toggle; Run Now via swipe or context menu; New Autopilot sheet | ✅ |
| Autopilot detail: triggers, runs | Sections for status, prompt, triggers and run history; Run Now, Edit and Delete in the toolbar for people who may change it; pause reasons shown | ✅ |
| Trigger editor | `Form` sheet: repeat (daily, certain days, monthly, every few hours or minutes, custom cron), time, weekdays, time zone, and the server's next run times; webhook URL copy, share and replace | ✅ (webhook event filters view-only) |
| Autopilot create / edit | `Form` sheet: title, prompt, agent or squad, create an issue or run only, project | ✅ (subscribers and access list on the web) |

### Docs

| Web screen | iOS design | Status |
| --- | --- | --- |
| Docs list and folders | Team → Docs. One `List` per folder (subfolders, then docs), pushed like Files; server search across titles and content; new doc or folder, rename, move picker, delete for those allowed | ✅ |
| Doc view / edit | Rendered Markdown; Edit switches to a Markdown editor with a formatting bar above the keyboard; saves on the loaded revision and offers Keep Mine / Use Theirs on a conflict | ✅ (no live co-editing or doc comments yet) |
| Doc history | Sheet listing versions with authors; open one to read it; Restore with confirmation | ✅ |

### Settings

The web app has a settings sidebar. On iOS this is a grouped `Form` with the same sections.

| Web tab | iOS design | Status |
| --- | --- | --- |
| Profile (avatar, name, about you) | `Form`; `PhotosPicker` for the avatar (cropped to a 512 px square), name, description agents read with a 2000-character counter | ✅ |
| Account | Email and sign-out on the profile page | ✅ |
| Preferences | Language and time zone saved to the account (searchable zone list with UTC offsets); app language links to iOS Settings | ✅ |
| Appearance | Light / dark / system picker, stored on the device; text size and contrast follow iOS accessibility settings | ✅ |
| Notifications | Per-event toggles in the web's sections, nested rows, auto-archive presets and custom keys; this device's notification permission | ✅ |
| Keyboard shortcuts | iPad hardware keyboard: ⌘1–⌘5 switch tabs via `.keyboardShortcut`; the page lists them | ✅ |
| Voice input | Points to keyboard dictation and its iOS settings (the web tab is desktop-only local models) | ✅ |
| API tokens | List with prefix, last use and expiry; create with 30/90/365 days or never; token shown once with copy and the CLI login command; revoke with confirmation | ✅ |
| Workspace (general) | Logo, name, description, agent context, slug with copy; issue prefix sheet; leave (blocked for the sole owner) and delete (type the name) with confirmation | ✅ |
| Members and invitations | Members with a role `Menu` (owner/admin rules as on the web), swipe to remove; pending invitations with revoke; invite sheet (member, admin, guest with projects); invite links with role and expiry, share sheet and copy | ✅ |
| Billing | Plan, status, seats and renewal; Stripe portal for admins; manage on the web (`Link`) | ✅ |
| Workflows (issue statuses) | Workflow list, create, rename, delete; each step's hand-off (handler, instructions, next/back status). Statuses by category with drag to reorder, editor (name, description, colour, icon, category on create), archive and archived list. Adding or removing a workflow's columns links to the web | ✅ |
| Labels | Issue and skill scopes, search, colour swatches; editor sheet with the web palette and a custom colour; delete with confirmation | ✅ |
| Properties | List with type and usage, 20-property cap; editor with type (fixed after create) and coloured options; archive and restore | ✅ |
| Quick actions | List with target, visibility and use count; editor with prompt checks, run-with picker and visibility; archive, restore, delete | ✅ |
| Code (GitHub, VCS) | GitHub accounts, connect in the browser, disconnect, pause; PR switches; merge-status picker; repositories add/edit/remove with duplicate check; Forgejo/Gitea/GitLab connect form with the one-time webhook secret, rotate, disconnect | ✅ |
| Messaging channels (Slack, Telegram, …) | Connected agents per channel with an open-chat link; disconnect; connecting (bot tokens, QR scans) opens the web page | ✅ |
| MCP servers | List with transport and usage; add or replace config (command with args and env, or HTTP with headers); rename; delete | ✅ |
| Plugins | Installed plugins with scopes; enable/disable, uninstall; install and configure on the web | ✅ |

## Platform features the web doesn't have

Details and server dependencies are in [PLATFORM.md](PLATFORM.md).

- ✅ Local notifications for inbox items and agents going offline, with Mark as Read and Archive actions. Remote push is blocked on the server.
- ✅ `multica://` links and web URLs (issues, projects, inbox, invites). Universal links are blocked on the server's `apple-app-site-association`.
- ✅ Home Screen and Lock Screen widgets (inbox count, my open issues)
- ✅ App Intents / Shortcuts: open inbox, my issues or an issue, new issue, unread and open-issue counts
- ✅ English and Simplified Chinese
- 🟡 TestFlight uploads: workflow ready; the first upload runs from `master` after merge ([RELEASING.md](RELEASING.md))
- Handoff between iPhone, iPad and the web
- Haptics on state changes, Dynamic Type and VoiceOver throughout
