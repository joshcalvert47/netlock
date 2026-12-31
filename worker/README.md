# Netlock parent API (Cloudflare Worker)

Small API for linking parent phones to child phones and syncing settings and
status. A family has a base limit of 2 children. The owner can make one-time
extra-child codes, and a parent phone redeems a code to add places to its
family. It stores link data, settings, child status, owner codes and family
credits. It never stores browsing history.

## Setup with the Cloudflare dashboard (no tools)

If the Worker and the `NETLOCK` KV namespace already exist, **do not create or
replace the KV namespace**. Keep its data. Do only steps 3, 6 (D1 binding),
8 and 9, then paste the new `worker/src/index.js` and deploy.

1. Sign in at <https://dash.cloudflare.com>.
2. Open **Storage & Databases → KV** and click **Create a namespace**. Name it
   `NETLOCK` and save.
3. Open **Storage & Databases → D1** and click **Create database**. Name it
   `netlock-admin`. Open the database → **Console**. Paste the full contents of
   `worker/schema.sql` and run it. This makes the owner and credit tables.
4. Open **Workers & Pages → Create → Create Worker**. Give it a name, for
   example `netlock-parent-api`, and deploy the starter code.
5. Click **Edit code**. Delete all starter code. Paste the full contents of
   `worker/src/index.js`. Click **Deploy**.
6. Open the Worker → **Settings → Bindings → Add**.
   - Add a **KV namespace** binding. Variable name: `NETLOCK`. Pick the
     `NETLOCK` namespace.
   - Add a **D1 database** binding. Variable name: `ADMIN_DB`. Pick the
     `netlock-admin` database.
   Save and deploy again.
7. Open the Worker → **Settings → Runtime** and set the compatibility date to
   `2026-12-01` (or a later date).
8. Make the owner password hash on your computer. From the repository root run
   `node worker/owner-password.mjs`. Type a new password of at least 20 random
   characters twice. Copy the one line it prints. It starts with
   `pbkdf2_sha256$`.
9. Open the Worker → **Settings → Variables and Secrets → Add**.
   - Type: **Secret**.
   - Name: `OWNER_PASSWORD_HASH`.
   - Value: paste the line from step 8.
   Save and deploy again. If an old `ADMIN_PASSWORD` secret exists, delete it.

Both apps use the fixed address `https://netlock.jcalv.workers.dev`. You do
not need to paste it anywhere. You do not need `wrangler.toml` for this
method.

## Setup with Wrangler

Run these commands from the repository root. If the Worker already uses the
KV id in `worker/wrangler.toml`, **do not run steps 2 and 3**. Keep the
existing KV namespace and its data; do only steps 4 to 7.

1. Install Wrangler and log in:

   ```sh
   npm install -g wrangler
   wrangler login
   ```

2. Only for a new Worker: create the KV store.

   ```sh
   (cd worker && wrangler kv namespace create NETLOCK)
   ```

3. Copy the printed `id` into `worker/wrangler.toml` under `[[kv_namespaces]]`.

4. Create the D1 database for owner codes and credits:

   ```sh
   (cd worker && wrangler d1 create netlock-admin)
   ```

   Copy the printed `database_id` into `worker/wrangler.toml` in place of
   `REPLACE_WITH_YOUR_D1_DATABASE_ID`.

5. Apply the schema to the remote database:

   ```sh
   (cd worker && wrangler d1 execute netlock-admin --remote --file=schema.sql)
   ```

6. Make the owner password hash and set it as a Worker secret. The password
   prompt does not echo what you type:

   ```sh
   node worker/owner-password.mjs
   (cd worker && wrangler secret put OWNER_PASSWORD_HASH)
   ```

   Paste the single `pbkdf2_sha256$...` line when Wrangler asks. The owner
   password itself is never stored in Cloudflare or in this repository. Delete
   the old secret if it exists: `wrangler secret delete ADMIN_PASSWORD`.

7. Deploy:

   ```sh
   (cd worker && wrangler deploy)
   ```

   Wrangler prints the public address. Both apps default to
   `https://netlock.jcalv.workers.dev`. Set `FamilyServerURL` in the iOS
   Info.plist or the Android `family_server_url` string to use your own
   deployment.

8. Check the API without a phone (uses an in-memory KV and SQLite D1):

   ```sh
   node worker/test.mjs
   ```

## Parent web page

Open `https://netlock.jcalv.workers.dev/` in a browser. Sign in with the same
parent email and password as the app. The page can do everything the parent app
does except push: change all child settings, answer requests, save and restore
backups, rename a child, set the child PIN, unlink a child, change alert
filters, invite other parents, redeem extra-child codes, delete the family and
use the owner console when signed in as the admin email.

The page is served by the Worker itself, so no extra hosting is needed and the
existing setup steps do not change. The HTML source is `worker/web/index.html`.
After you edit it, run `node worker/embed-web.mjs` from the repo root so the
copy inside `worker/src/index.js` stays in step, then deploy as usual.

## Pairing a child

1. On the child iPhone, open Netlock → Settings → Family link → Link to a
   Parent and tap **Get Link Code**.
2. The child phone shows an 8-character code and a 10-minute countdown.
3. On the parent iPhone, open Netlock in Parent mode and tap **+**. Type the code and
   tap **Add Child**.
4. The parent signs up with an email address first. The 6-digit code confirms
   the email and signs the phone in. Each child code then adds a child to that
   family. The parent app keeps the token on the phone.
5. The child phone shows **Linked to <parent name>** and applies the settings
   the parent phone sends.

## Owner console and extra-child codes

1. On the parent app, open **Settings → Owner**. This works even when the phone
   is not linked to a family.
2. Sign in with the owner password. The owner token is kept separate from the
   parent token. The password itself is not saved.
3. Enter 1 to 100 extra places, days until expiry, and an optional note. The
   full code is shown once. Copy it then.
4. On the family's parent phone, open **Settings → Extra children**. Enter the
   code and tap **Redeem**. The family limit goes up by the code amount at once.
5. A code can be revoked until it is used. A used code cannot be taken back.
   A family can hold at most 500 extra places.
6. Sign out of the Owner screen when done. Changing `OWNER_PASSWORD_HASH` ends
   every owner session.

## Parent email accounts (sign up, verify, sign in, forgot password)

A parent must sign up and sign in before adding a child. The Worker needs a
mail sender for the `/auth/*` routes and for parent invitations:

| Secret | Used for |
|---|---|
| `BREVO_API_KEY` | Brevo API key (starts with `xkeysib-`). The free plan sends up to 300 emails a day. Used first when set. |
| `RESEND_API_KEY` | Resend API key. The free plan sends 100 emails a day and 3,000 a month. Used when `BREVO_API_KEY` is not set. |
| `MAIL_FROM` | Sender address, for example `Netlock <no-reply@your-domain>`. For Brevo it must be a sender or domain verified in Brevo. Without it Brevo sends from `OWNER_EMAIL`. Without it Resend uses `Netlock <onboarding@resend.dev>`, which can only send to your own Resend account email. |
| `MAIL_MINUTE_LIMIT` | Optional. Most emails the Worker sends in one minute. Default `20`. |
| `MAIL_DAILY_LIMIT` | Optional. Most emails the Worker sends in one day. Default `200`. Keep it under the mail plan limit. |
| `OWNER_EMAIL` | Optional. The parent account email that gets the owner console with its normal sign-in. Default `joshuacalvert1@gmail.com`. |

The admin email account signs up like any other parent. After the 6-digit code
it gets `isOwner: true` from `GET /children`, and its parent token works on the
owner routes with no separate owner login. The owner password login still works
for any other account.

First apply the new tables: run `wrangler d1 execute netlock-admin --remote --file=schema.sql`
(or paste `schema.sql` into the D1 console) so `accounts`, `email_codes`,
`family_invites` and `rate_limits` exist. Without `rate_limits` the Worker still
works and keeps rate limit counters in KV. Codes are 6 digits and live 10
minutes. Five wrong tries end a code.

**Moving to Workers Paid email later:** buy the Workers Paid plan, add a
Cloudflare Email Service sending domain, and add a send Email binding named
`EMAIL` in `wrangler.toml`. The Worker uses `EMAIL` when `BREVO_API_KEY` and
`RESEND_API_KEY` are not set, so you only need to remove those secrets. Workers Paid
includes 3,000 emails a month, then $0.35 per 1,000.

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
`Authorization: Bearer <secret>` and `X-Child-Id: <childId>`. Owner routes
need `Authorization: Bearer <ownerToken>` from `POST /owner/login`. The Worker
reads the child secret only from headers; `?childId=&secret=` in the URL is
refused with 401. Request bodies over 64 KB get 413.

- `GET /health` - no auth. Returns `{ ok: true }`.
- `POST /pair/start` - child starts linking. Body `{ name, platform, model, settings? }`.
  Returns `{ childId, secret, code, expiresIn }`. Limited to 10 per IP per hour.
  Unclaimed records expire after 24 hours.
- `POST /pair/claim` - parent sends `{ code, parentName }` with a required parent
  bearer. Without one it answers 403. Returns `{ token, expiresAt, familyId, childId, child, children }`.
  5 guesses per code, 20 wrong codes per IP per hour, 409 if another claim holds the code.
- `GET /children` - parent lists every linked child, also returns `expiresAt`,
  `renewSoon`, `extraChildren`, `maxChildren`, `childCount`, `accountEmail`
  (the signed-in account email), `isOwner` (true for the admin email account)
  and this phone's alert filters. `maxChildren` is `2 + extraChildren`.
- `POST /auth/signup` - body `{ email, password, name? }` with an optional parent
  bearer to attach a linked family. Mails a 6-digit verify code and returns
  `{ ok, email, verifyRequired: true }`. 409 when the email or family already
  has an account.
- `POST /auth/verify` - body `{ email, code }`. Marks the email verified and
  returns `{ token, expiresAt, familyId, children }`.
- `POST /auth/resend` - body `{ email }`. Mails a fresh verify code when the
  account exists and is not verified. Always answers `{ ok: true }`.
- `POST /auth/login` - body `{ email, password }`. Returns
  `{ token, expiresAt, familyId, children }`. 401 wrong email or password, 403
  `{ error, verifyRequired: true }` when the email is not verified yet (a fresh
  code is mailed), 429 after too many tries.
- `POST /auth/reset/request` - body `{ email }`. Mails a 6-digit reset code when
  the account exists. Always answers `{ ok: true }`.
- `POST /auth/reset/confirm` - body `{ email, code, newPassword }`. Sets the new
  password, ends every old parent phone session in the family and returns
  `{ token, expiresAt, familyId, children }`.
- `POST /family/redeem` - parent redeems an extra-child code. Body `{ code }`.
  Returns `{ extraChildren, totalExtraChildren, maxChildren, childCount }`.
  A retry by the family that already used the code returns 200 with
  `alreadyRedeemed: true` and the current totals. 404 for a wrong code, a code
  used by another family, a revoked code or an expired code. 409 when the
  family would hold more than 500 extra places. 429 after too many wrong codes.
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
- `POST /parent/revoke` - ends this parent phone's link on the server. When no other parent phone stays signed in, the family's children are unlinked too.
- `GET /parent/alerts` and `POST /parent/alerts` - read/save this parent phone's
  alert filters. Push skips kinds this phone turned off.
- `POST /admin/unlock` and `POST /admin/lock` are removed and answer `410`.
- `POST /owner/login` - owner sends `{ password }` and gets `{ token, expiresAt }`.
  The token lasts 12 hours. Wrong password: 401. Five wrong tries per IP per 15
  minutes: 429. If `OWNER_PASSWORD_HASH` or `ADMIN_DB` is missing: 503.
- `POST /owner/logout` - ends the current owner session.
- `GET /owner/codes` - lists code records, totals and statuses. It never returns
  a full code or its hash.
- `POST /owner/codes` - body `{ extraChildren, expiresInDays, note }`. Makes a
  one-time code for 1 to 100 extra places, valid for 1 to 180 days. Returns
  `{ code, record }` once. Only the hash is stored.
- `POST /owner/codes/{id}/revoke` - revokes an unused code. A used code cannot
  be revoked.
- `POST /family/invite` - body `{ email }`. Mails an invitation to join this
  family as another parent phone. A new email signs up, enters the 6-digit
  code and joins the family. An email that already has an account joins the
  family when it signs in with its account. 409 when the email is already in
  this family, is already invited, or the family has 5 parent phones or
  invitations.
- `GET /family/invites` - pending invites for this family.
- `POST /family/invites/{id}/revoke` - cancels a pending invite.
- `POST /family/join` is removed and answers `410`.
- `POST /family/reset-parents` - removes every other parent phone. This phone stays linked.
- `POST /family/delete` - deletes the family, all children, tokens, push devices, its account and its email codes.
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
  "gamblingFilter": true,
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

- `gamblingFilter` blocks betting and casino sites when true (default). It
  covers the bundled gambling list in the filter VPN and Safari, and the
  gambling category in the NextDNS profile.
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
- One family has up to 5 parent phones and a base cap of 2 children. Extra places come only from one-time codes made by the owner. Each code adds 1 to 100 places, and a family can hold at most 500 extra places. Codes belong to the family and can only be redeemed once.
- Only the owner knows the owner password. The Worker stores its salted PBKDF2 hash in the `OWNER_PASSWORD_HASH` secret. There is no default or fallback. If that secret is missing, owner login is off.
- An owner session cannot read family children or settings. A parent token cannot call owner routes.
- A code that is redeemed is final. Only an unused code can be revoked. Codes are shown once when made; only their SHA-256 hash is stored.
- D1 has a trigger that marks a code used, adds the family's credit and writes the audit row in one transaction. If the family would exceed 500 extra places, the whole step fails.
- A pair code works once and expires after 10 minutes. A code gets 5 guesses,
  then it is dead. 20 wrong codes per IP address per hour, then a wait.
- `POST /pair/start` is limited to 10 per IP per hour.
- Every API route except `/health` and the DNS routes is limited to 300
  requests per IP per minute and 120 requests per signed-in token per minute:
  429. DNS routes are left out so a phone can send its DNS queries freely.
- Mail limits run before any email is sent. One address gets one mail per
  purpose (verify, reset, invite) per 60 seconds, 5 per hour and 20 per day.
  All mail together is capped at 20 per minute and 200 per day (change these
  with `MAIL_MINUTE_LIMIT` and `MAIL_DAILY_LIMIT`). When a limit is reached the
  mail is not sent: signup and invite answer 429, and resend and reset still
  answer `{ ok: true }`. A repeated login for an unverified email still answers
  403 without sending a new mail.
- Invites are capped at 2 pending per family, 10 per account per day and 20
  per IP per hour.
- Rate limit counters live in D1 `rate_limits`, so each count is one atomic
  upsert and two requests cannot both pass a limit at the same moment.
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
- `family:{familyId}` - parent name, creation time and the `childIds` index. Old admin fields, when present, are ignored.
- `family:{familyId}:child:{childId}` - membership marker.
- `family:{familyId}:parent:{deviceId}` - parent phone marker.
- `family:{familyId}:push:{deviceId}` - parent push token.
- `family:{familyId}:alerts:{deviceId}` - alert filters for one parent phone.
- `signupip:{ip}`, `resendip:{ip}`, `resetip:{ip}`, `inviteip:{ip}`,
  `loginfail:email:{hash}`, `loginfail:ip:{ip}` - fallback counters for parent
  email accounts and invitations, used only when D1 `rate_limits` is not ready.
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
- `ownerfail:{ip}`, `redeemfail:family:{familyId}`, `redeemfail:ip:{ip}` - short-lived limits for owner login and code redemption.

## D1 data

- `owner_sessions` - hashed owner token, the owner password version, creation and expiry. Changing `OWNER_PASSWORD_HASH` changes the version, so old sessions stop.
- `extra_child_codes` - code id, code hash, amount, private note, times and the family that redeemed it.
- `family_credits` - total extra places for each family.
- `owner_audit` - login, logout, code created, code revoked and code redeemed events. It holds no owner password or full code.
- `accounts` - parent email account: email, name, salted PBKDF2 password hash, family id, verify time.
- `email_codes` - hashed 6-digit verify and reset codes with expiry and wrong-try count.
- `family_invites` - email invitations to join a family, with expiry, accepted time and revoked time.
- `rate_limits` - short-lived rate limit counters: key, count and expiry. Covers mail limits, invite limits and general API limits. Expired rows are cleared as new windows start.
