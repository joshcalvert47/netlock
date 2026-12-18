# Netlock parent API (Cloudflare Worker)

Small API for linking one parent phone to up to 10 child phones and syncing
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

   Wrangler prints the public address. Both apps use the fixed address
   `https://netlock.jcalv.workers.dev` and it cannot be changed.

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

## Endpoints

Parent routes need `Authorization: Bearer <token>`. Child routes need
`childId` and `secret` as query parameters.

- `POST /pair/start` — child starts linking. Body: `{ name, platform, model,
  settings? }`. Returns `{ childId, secret, code, expiresIn }`.
- `POST /pair/claim` — parent sends `{ code, parentName }`. With no token it
  creates a family and returns `{ token, familyId, childId, child, children }`.
  With a token it adds the child to that family.
- `GET /children` — parent lists every linked child with settings and status.
- `GET /child/{childId}` — parent reads one child.
- `POST /child/{childId}/settings` — parent writes settings. The server bumps
  `version` and returns the saved record.
- `POST /child/{childId}/name` — parent renames a child.
- `POST /child/{childId}/unlink` — parent removes the child and deletes its
  records.
- `GET /sync?childId=...&secret=...` — child reads link state, parent name and
  settings.
- `POST /status?childId=...&secret=...` — child reports filter state, counts,
  leak check, app version and last seen. Writes are limited to one per 20
  seconds per child.
- `POST /apps?childId=...&secret=...` — child sends the apps on the phone.
  Body: `{ apps: [{ id, name }] }`, where `id` is the bundle id. The Worker
  cleans and dedupes the list (max 300) and includes it as `installedApps` in
  `/children` and `/child/{childId}`.
- `POST /event?childId=...&secret=...` — child reports something the parent
  should know about. Body: `{ kind, detail }` (`kind` is `pin`, `setting` or
  `tamper`). The Worker keeps the newest 20 events per child and drops repeats
  of the same event within one minute. The parent reads them through `/children`
  and `/child/{childId}`.
- `POST /unlink?childId=...&secret=...` — child ends the link itself.

## Settings record

```json
{
  "adultFilter": true,
  "skinMask": true,
  "sites": ["games.example.com"],
  "allow": [{ "domain": "maths.example.com", "until": 1766000000000 }],
  "blockedApps": ["com.burbn.instagram"],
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
  off. When on, it is clamped to 15–720 minutes.
- `keepEssentials` keeps Phone, FaceTime and Messages usable during quiet hours
  and lockdown.
- `allowOtherVPN` lets another VPN run for 1 hour before Netlock reconnects.
- `denyRemoval` stops Netlock from being deleted. `denyInstalls` stops new app
  installs.

## Limits and safety

- The server is public and shared by every family. Each family has its own
  parent token. A parent can only list, read and change the children in its
  own family. A child phone can only read and write its own record with its
  own `childId` and `secret`.
- One parent token belongs to one family. A family holds up to 10 children.
- A code works once and expires after 10 minutes.
- 5 wrong codes per IP address per hour, then a 1-hour wait.
- A child cannot read or write settings without the parent token. A parent
  cannot read or change a child in another family.
- A child that links to a new family is removed from the old one.
- Settings and status live in separate keys, so a child status write cannot
  overwrite parent settings.
- KV is eventually consistent and has no transactions. A change can take up to
  about a minute to show on the other phone. Two claims of the same code at the
  same instant are not atomic; the code is deleted on the first claim.
- The parent token lasts 400 days. If it expires, the parent app asks to add a
  child again.

## Data stored

- `parent:{token}` — family id and expiry.
- `family:{familyId}` — parent name and creation time.
- `family:{familyId}:child:{childId}` — membership marker.
- `child:{childId}:meta` — child name, platform, model, secret, family id.
- `child:{childId}:settings` — the settings record above.
- `child:{childId}:status` — last reported state.
- `child:{childId}:events` — newest 20 child events for the parent alerts.
- `child:{childId}:apps` — apps installed on the child phone, as `{ id, name }`.
- `pair:{code}` — one-time code, 10-minute expiry.
- `claimfail:{ip}` — wrong-code counter, 1-hour expiry.
