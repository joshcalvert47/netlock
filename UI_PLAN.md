# UI reorganisation plan

Goal: fewer places for the same thing, one clear home for each setting, same
layout on iOS and Android.

## 1. What is the same thing today

| Duplicate | Where it lives now | Merge into |
| --- | --- | --- |
| Adult content switch | Blockers card, Safari sheet (iOS), setup wizard, parent controls | Blockers > Filters, one switch |
| Skin filter (iOS) | Blockers card, Safari sheet, parent controls | Blockers > Filters, one switch |
| Locked apps | Blockers > Blocking, Blockers > Access, setup wizard | Blockers > Blocking (picker and switch), status row under Access |
| App schedule + Quiet hours | Blockers > Schedules, setup wizard, locked summary | Blockers > Schedules, two groups in one card |
| App limits + Daily device limit | Blockers > Time limits, setup wizard | Blockers > Time limits, one card |
| Pause restrictions (iOS) | Blockers > Time limits, DNS tab pause | One "Pause protection" action on the Protection page |
| Safe search (Android) | Blockers > Filters, parent controls | Blockers > Filters, one switch |
| Filter VPN status | Protection layers, VPN tab header, DNS tab rows | VPN tab is the only place with tunnel rows; dashboard shows one status row |
| Activity totals | Protection > Activity and Last 7 days (Android) | One "Last 7 days" card, today's totals at its top |
| Timer and VPN state warnings | Protection page, VPN tab, ProtectionDown overlay | Keep one banner per screen, same wording |

## 2. Target sections

Child app, 4 tabs stay:

- **Protection**: score card, warnings, Layers list, Last 7 days card.
- **VPN**: filter switch, tunnel rows, other VPN, pause, tamper log, remove.
- **Blockers**: Filters, Blocking, Time limits, Schedules, Access.
- **Settings**: Parent PIN, recovery, family link, system settings, app mode,
  setup.

Parent app, 3 tabs stay:

- **Children**: family summary, child list.
- **Alerts**: filters, search, event list, review screens.
- **Settings**: parent PIN, notification settings, invite another parent,
  reset, app mode.

## 3. Merges to do next

1. Move the iOS pause control out of Time limits. Put one "Pause protection"
   action at the top of the Protection page. It pauses limits, schedules and
   quiet hours together, as the text already says.
2. Remove the separate "Access" card in Blockers on Android. Show one warning
   row inside Blockers when Device Admin or the App lock service is off.
3. Move the Safari extension checks (iOS) to one card at the top of Blockers.
   Remove the second copy in the Safari sheet.
4. Use the same layer names on both apps: Filter VPN, Adult content,
   Locked apps, Blocked sites and words. Android "Chrome filtered" goes under
   Adult content as a status line.
5. Merge "App limits" and "Daily device limit" under one heading with two
   rows: "Apps and websites" and "Whole phone".
6. Move "Top apps today" and "Top blocked sites today" off the dashboard into
   a report screen opened from the Last 7 days card.

## 4. Dashboard layout (done now)

Both apps, top to bottom:

1. Top bar: title "Protection", subtitle "x of 5 layers active".
2. Score card: state badge and mascot, score ring, short summary, progress bar.
   One "Finish setup" button only when setup is not done.
3. One warning card when access is off, another VPN is on, or protection is
   paused.
4. **Layers**: one card with five plain rows. Each row has an icon, a name, a
   coloured status and a chevron. Off rows show orange, on rows show accent.
   Row order is the same on both apps.
5. **Last 7 days**: today's totals, one bar per day, then "Blocked today" and
   "Blocked this week".
