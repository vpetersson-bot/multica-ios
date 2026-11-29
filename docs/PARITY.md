# Feature parity with the Multica web app

✅ done · 🟡 partial · ⬜ not started

## Foundation

| Area | Status | Notes |
| --- | --- | --- |
| Email + one-time-code sign-in | ✅ | Code autofill |
| Self-hosted servers: web or API origin, server check, remembered address, local HTTP, relative upload URLs | ✅ | Integration-tested in CI against the official Docker stack |
| Session restore, Keychain storage, server-driven renewal | ✅ | |
| Global 401 → sign-out | ✅ | |
| Workspace list, picker, switcher | ✅ | |
| Tabs: Inbox · Work · Chat · Team · Auto, Settings from the account menu, iPad sidebar | ✅ | |
| Realtime WebSocket (auth frame, heartbeat, jittered reconnect, refetch on reconnect) | ✅ | |
| Pause socket in background, resume in foreground | ✅ | |
| Google sign-in | ✅ | Through the web's desktop hand-off page |
| Onboarding, create workspace, invitations, invite links | ✅ | |
| Notifications for inbox items and agent offline alerts | ✅ | Local, from realtime and background refresh |
| Remote push notifications (APNs) | ⬜ | Blocked: the server has no push-token API ([PLATFORM.md](PLATFORM.md)) |
| Localization (string catalog, zh-Hans) | ✅ | Checked in CI |
| Deep links (`multica://`, web URLs) to issues, projects, inbox, invites | ✅ | |
| Universal links | ⬜ | Blocked: no `apple-app-site-association` on the server |
| Widgets, App Intents and Shortcuts | ✅ | |
| TestFlight from CI | 🟡 | Workflow uses the `prod` secrets; first upload runs from `master` after merge ([RELEASING.md](RELEASING.md)) |

## Inbox

| Feature | Status |
| --- | --- |
| List, unread dot, server unread badge | ✅ |
| Mark read (optimistic, with rollback), swipe to archive (tap to confirm) | ✅ |
| Mark all read, archive all read, unread-only filter | ✅ |
| Snooze, archived view and facets | ⬜ |

## Issues

| Feature | Status |
| --- | --- |
| Work views: all issues, my work, working, subscribed, grouped by status; iPad list/detail split | ✅ |
| Issue detail: title, Markdown description, blockers | ✅ |
| Change status, priority, assignee (members, agents, squads), project, due date | ✅ |
| Timeline: activity, threaded comments, reactions, attachments | ✅ |
| Post comments and replies | ✅ |
| Create issue | ✅ |
| Edit title and description | ✅ |
| Labels (add/remove), sub-issues, stages, blockers editing | ✅ |
| Comment edit/delete/resolve, add reactions, mention picker | ✅ |
| Attachments upload (camera, photos, files) | ✅ |
| Images in comments, chat and Markdown open in a full-screen viewer | ✅ |
| Delete issue, subscribe/unsubscribe, issue reactions | ✅ |
| Agent run transcripts and live task progress, cancel a run | ✅ |
| All-issues view, saved views, filters, sort, board layout, per-column paging (server-evaluated, as on the web) | ✅ |
| Saved-view advanced and custom-property conditions (kept on save, not yet applied) | ⬜ |
| Search (issues, projects), recent searches | ✅ |
| Pins (issues, projects, views), reorder | ✅ |
| Custom properties | ✅ |

## Chat

| Feature | Status |
| --- | --- |
| Session list with unread state, start chat with an agent | ✅ |
| Conversation, send with pending/retry states, live replies | ✅ |
| Cancel a running reply, queue vs steer, queued follow-ups, quick actions, attachments | ✅ |
| Pin, rename, archive sessions; archived list | ✅ |
| New chat from an agent profile | ✅ |

## Projects

| Feature | Status |
| --- | --- |
| List with progress, project issues | ✅ |
| Scopes (all, active, closed, archived), sort, search | ✅ |
| Create and edit: title, icon, description, status, priority, lead, dates | ✅ |
| Access: workspace or private, project members | ✅ |
| Overview: progress, weekly trend chart, forecast, breakdown by assignee and label | ✅ |
| Activity feed with paging | ✅ |
| Resources: add or remove a GitHub repository or a local folder | ✅ |
| Archive, restore, subscribe, delete | ✅ |
| Project workflow, pins, joining a private project from settings | ⬜ |

## Workspace administration

| Feature | Status |
| --- | --- |
| Team tab: agents, squads, members, skills, runtimes, usage | ✅ |
| Autopilots: list, create, edit, delete, pause/resume, run now, triggers (schedule, webhook), run history | ✅ |
| Autopilot subscribers, access list, webhook event filters and deliveries | ⬜ |
| Settings: profile and avatar, preferences, appearance, notifications, keyboard shortcuts, API tokens | ✅ |
| Settings: workspace general, leave and delete, members, roles, invitations, invite links, billing summary | ✅ |
| Settings: workflows and hand-offs, statuses, labels, custom properties, quick actions | ✅ |
| Settings: GitHub and forges, repositories, channels, MCP servers, plugins | ✅ |
| Connecting channels and installing plugins (web hand-off) | 🟡 |
| Agents: create (manual and AI-assisted), edit, instructions, skills, env, custom args, runtime binding, archive/restore | ✅ |
| Runtimes, skills, squads | ✅ |
| Runtime profiles and sharing | ⬜ |
| Docs (knowledge base): folders, search, view, edit, move, delete, history, restore | ✅ |
| Docs live co-editing and comment threads | ⬜ |
