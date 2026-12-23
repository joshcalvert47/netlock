# Netlock parent API (Cloudflare Worker)

Small API for linking one parent phone to up to 10 child phones (unlimited after
an admin login) and syncing
settings and status. It stores link data, settings and a small status record.
It never stores browsing history.

## Setup with the Cloudflare dashboard (no tools)

1. Sign in at <https://dash.cloudflare.com>.
2. Open **Storage & Databases → KV** and click **Create a namespace**. Name it
   `NETLOCK` and save.
3. Open **Workers & Pages → Create → Create Worker**. Give it a name, for
   example `netlock-parent-api`, and deploy the starter code.
4. Click **Edit code**. Delete all starter code. Paste the full contents of
   `worker/src/index.js`. Click **Deploy**.
5. Open the Worker → **Settings → Bindings → Add → KV namespace**. Set the
   variable name to `NETLOCK` and pick the `NETLOCK` namespace. Save and
   deploy again.
6. Open the Worker → **Settings → Runtime** and set the compatibility date to
   `2026-12-01` (or a later date).
Both apps use the fixed address `https://netlock.jcalv.workers.dev`. You do
not need to paste it anywhere. You do not need `wrangler.toml` for this
method.

## Setup with Wrangler

1. Install Wrangler and log in:

   ```sh
   npm install -g wrangler
   wrangler login
   ```

2. Create the KV store:

   ```sh
   cd worker
   wrangler kv namespace create NETLOCK
   ```

3. Copy the printed `id` into `wrangler.toml`:

   ```toml
   [[kv_namespaces]]
   binding = "NETLOCK"
   id = "paste-the-id-here"
   ```

4. Deploy:

   ```sh
   wrangler deploy
   ```

   Wrangler prints the public address. Both apps default to
   `https://netlock.jcalv.workers.dev`. Set `FamilyServerURL` in the iOS
   Info.plist or the Android `family_server_url` string to use your own
   deployment.

5. Check the API without a phone (uses an in-memory KV store):

   ```sh
   node test.mjs
   ```

## Pairing a child

1. On the child iPhone, open Netlock → Settings → Family link → Link to a
   Parent and tap **Get Link Code**.
2. The child phone shows an 8-character code and a 10-minute countdown.
3. On the parent iPhone, open Netlock Parent and tap **+**. Type the code and
   tap **Add Child**.
4. The first code creates the family and returns a parent token. Every later
   code adds another child to the same family. The parent app keeps the token
   on the phone.
5. The child phone shows **Linked to <parent name>** and applies the settings
   the parent phone sends.

## Push (APNs and FCM)

Push is optional. Without the secrets below the Worker still accepts tokens and
does nothing else; the apps then use polling. Set them with
`wrangler secret put NAME` (or in the Cloudflare dashboard under
Settings, Variables and Secrets):

| Secret | Used for |
|---|---|
| `APNS_KEY_P8` | The `.p8` key from the Apple developer account (whole text, newlines may be literal `\n`) |
| `APNS_KEY_ID` | Key ID of the APNs key |
| `APNS_KEY_P8_SANDBOX` | Optional. A second `.p8` key for debug builds when the main key is sandbox-restricted or production-only |
| `APNS_KEY_ID_SANDBOX` | Key ID of the sandbox key |
| `APNS_TEAM_ID` | Apple team ID |
| `APNS_TOPIC_PARENT` | Old separate parent app bundle id. Not used by the unified app |
| `APNS_TOPIC_CHILD` | Unified app bundle id (default `com.joshc.Netlock`) |
| `APNS_ENV` | `sandbox` for debug builds, unset or `production` for release. `development` and `dev` also mean sandbox. |
| `FCM_SERVICE_ACCOUNT` | The whole Firebase service account JSON as one string (project with the Android apps) |
| `CORS_ORIGIN` | Optional. Only set it if a web page must call the API |

APNs needs `@main`/AppDelegate remote notification registration (already in
both iOS apps) and the `aps-environment` entitlement (already set to
`development`; change it to `production` for App Store builds or let Xcode
switch it). The Apple developer portal App IDs need Push Notifications enabled.

The Worker signs an APNs ES256 token and a Google OAuth token itself and caches
them in memory. Tokens that APNs (410/400) or FCM (404) report as dead are
removed from KV.

Push arrives for:
- a new child event (`pin`, `setting`, `tamper`, `request`, `unlink`) -> all
  parent phones of the family,
- a new site request -> all parent phones,
- a parent settings change, request answer, or unlink -> the child phone.

## Endpoints

Parent routes need `Authorization: Bearer <token>`. Child routes need
`Authorization: Bearer <secret>` and `X-Child-Id: <childId>`. The Worker reads
the child secret only from headers; `?childId=&secret=` in the URL is refused
with 401. Request bodies over 64 KB get 413.

- `GET /health` - no auth. Returns `{ ok: true }`.
- `POST /pair/start` - child starts linking. Body `{ name, platform, model, settings? }`.
  Returns `{ childId, secret, code, expiresIn }`. Limited to 10 per IP per hour.
  Unclaimed records expire after 24 hours.
- `POST /pair/claim` - parent sends `{ code, parentName }` (optional bearer to add
  to an existing family). Returns `{ token, expiresAt, familyId, childId, child, children }`.
  5 guesses per code, 20 wrong codes per IP per hour, 409 if another claim holds the code.
- `GET /children` - parent lists every linked child, also returns `expiresAt`,
  `renewSoon`, admin state/limit/log and this phone's alert filters.
- `GET /child/{childId}` - parent reads one child.
- `POST /child/{childId}/settings` - parent writes settings. The server bumps
  `version`. If the body carries a `version` older than the stored one it answers
  409 with the current `settings`. A change records a `parent` event and pushes
  the child phone.
- `POST /child/{childId}/name` - parent renames a child.
- `POST /child/{childId}/request` - parent answers a site request. Body
  `{ id, allow, minutes }` (`minutes` null = always). Allowing adds the site to
  the child's `allow` list and bumps the settings version. Returns `{ request, settings }`.
  Open requests older than 14 days are marked `expired` when loaded.
- `POST /child/{childId}/event-request` - parent answers a change request event.
  Body `{ eventId, allow }`. Sets `decision` (`allowed` or `denied`) and
  `decidedAt` on the event and pushes the child phone. Returns `{ event }`.
  404 for an unknown event, 409 if it was already answered.
- `POST /child/{childId}/backup` - saves a settings copy `{ name }` (max 5).
- `POST /child/{childId}/restore` - restores a copy `{ backupId }` and pushes the child.
- `POST /child/{childId}/unlink` - parent removes the child and deletes its records.
- `POST /parent/push` - parent registers its push token `{ platform, token }`.
  `DELETE /parent/push` removes it.
- `POST /parent/refresh` - rotates the parent token; the old token stays valid
  for 1 day. Returns `{ token, expiresAt, familyId }`.
- `POST /parent/revoke` - ends this parent phone's link on the server.
- `GET /parent/alerts` and `POST /parent/alerts` - read/save this parent phone's
  alert filters. Push skips kinds this phone turned off.
- `POST /admin/unlock` - checks the admin password and turns on unlimited children
  or a custom limit. `POST /admin/lock` turns admin access off again.
- `POST /family/invite` - makes an 8-character code for a second parent phone.
- `POST /family/join` - body `{ code, parentName }`. Joins that parent phone to
  the family. Returns `{ token, expiresAt, familyId, children }`.
- `POST /family/reset-parents` - removes every other parent phone. This phone stays linked.
- `POST /family/delete` - deletes the family, all children, tokens and push devices.
- `GET /sync` - child reads link state, parent name, settings and `requests`.
- `POST /status` - child reports filter state, counts, optional `screenMinutes`,
  leak check, app version and last seen. The worker adds daily totals for the
  7-day report and limits writes to one per 20 seconds per child.
- `POST /apps` - child sends the apps on the phone. Body `{ apps: [{ id, name }] }`.
- `POST /push` - child registers its push token `{ platform, token }`.
  `DELETE /push` removes it.
- `POST /request` - child asks for a blocked site. Body `{ domain, note? }`.
  Returns `{ request }`. One open request per domain, at most 5 open.
- `POST /event` - child reports an event. Body `{ kind, detail, change? }`.
  `change` is optional `{ key, value }` for a setting change request; only known
  primitive settings keys with a matching bool or number value are kept, and
  the worker stores them on the event as `change`.
- `POST /unlink` - child asks to end the link. It does not end it: the server
  records an `unlink` event and pushes the parent, who confirms from the parent app.

## Settings record

```json
{
  "adultFilter": true,
  "skinMask": true,
  "sites": ["games.example.com"],
  "allow": [{ "domain": "maths.example.com", "until": 1766000000000 }],
  "blockedApps": ["com.burbn.instagram"],
  "scheduleApps": ["com.burbn.instagram"],
  "extraSchedules": [{ "id": "school", "label": "School day", "on": true, "start": 840, "end": 900 }],
  "quietOn": false,
  "quietStart": 1260,
  "quietEnd": 420,
  "paused": false,
  "dailyLimit": 0,
  "keepEssentials": true,
  "allowOtherVPN": false,
  "denyRemoval": true,
  "denyInstalls": true,
  "version": 3,
  "updatedAt": 1766000000000
}
```

- `sites` are blocked in every app by the filter VPN and in Safari (max 50).
- `allow` entries win over the blocklist and keywords. `until` is milliseconds
  since 1970, or `null` for always (max 50).
- `blockedApps` are bundle ids of apps the parent chose to block on the child
  phone (max 100). The child phone makes the Screen Time tokens itself.
- `quietOn`, `quietStart`, `quietEnd` are bedtime mode, in minutes from
  midnight.
- `paused` pauses Screen Time restrictions until the parent turns it off.
- `dailyLimit` is the whole-device daily screen time limit in minutes. `0` is
  off. When on, it is clamped to 15-720 minutes.
- `keepEssentials` keeps Phone, FaceTime and Messages usable during quiet hours
  and lockdown.
- `allowOtherVPN` lets another VPN run for 1 hour before Netlock reconnects.
- `denyRemoval` stops Netlock from being deleted. `denyInstalls` stops new app
  installs.

## Limits and safety

- The server is public and shared by every family. Each family has its own
  parent tokens. A parent can only list, read and change the children in its
  own family. A child phone can only read and write its own record with its
  own `childId` and `secret`. Parent tokens and child secrets are stored hashed.
- One family has up to 5 parent phones and up to 10 children. `POST /admin/unlock` with the admin password lifts the child cap for that family. Set the `ADMIN_PASSWORD` Worker secret to change the password; the code has a default fallback.
- A pair code works once and expires after 10 minutes. A code gets 5 guesses,
  then it is dead. 20 wrong codes per IP address per hour, then a wait.
- `POST /pair/start` is limited to 10 per IP per hour.
- A child that links to a new family is removed from the old one.
- Settings and status live in separate keys, so a child status write cannot
  overwrite parent settings.
- A settings write with an old `version` gets 409 instead of overwriting a
  newer change from another parent phone.
- KV is eventually consistent and has no transactions. A change can take up to
  about a minute to show on the other phone. Two claims of the same code at the
  same instant are narrowed by a short claim lock, not a true transaction.
- The parent token lasts 400 days. The parent app renews it with
  `/parent/refresh` when fewer than 30 days are left.

## Data stored

- `parent:{sha256(token)}` - family id and expiry.
- `family:{familyId}` - parent name, creation time, `childIds` index, and admin state, custom child limit and admin log.
- `family:{familyId}:child:{childId}` - membership marker.
- `family:{familyId}:parent:{deviceId}` - parent phone marker.
- `family:{familyId}:push:{deviceId}` - parent push token.
- `family:{familyId}:alerts:{deviceId}` - alert filters for one parent phone.
- `invite:{code}` - 10-minute invite code for a second parent.
- `child:{childId}:meta` - child name, platform, model, secret hash, family id.
- `child:{childId}:settings` - the settings record above.
- `child:{childId}:status` - last reported state.
- `child:{childId}:events` - newest 20 child events for the parent alerts.
- `child:{childId}:apps` - apps installed on the child phone, as `{ id, name }`.
- `child:{childId}:requests` - newest 50 site requests, kept as history.
- `child:{childId}:daily` - last 7 days of report counters.
- `child:{childId}:backups` - up to 5 saved settings copies.
- `child:{childId}:push` - child push token.
- `pair:{code}` - one-time code, 10-minute expiry.
- `claimfail:{ip}`, `startfail:{ip}`, `pairtries:{code}` - short-lived limits.
