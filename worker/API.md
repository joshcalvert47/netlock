# Family link API contract (current)

Base URL: `https://netlock.jcalv.workers.dev` (can be overridden per app: see below).
All bodies and answers are JSON. Errors are `{ "error": "text" }` with status 4xx.

## Auth

- Parent routes: `Authorization: Bearer <parentToken>`.
- Child routes: `Authorization: Bearer <childSecret>` and `X-Child-Id: <childId>`.
  The secret is read from headers only. `?childId=&secret=` in the URL is
  refused with 401.
- Owner routes: `Authorization: Bearer <ownerToken>`. A parent token is not
  accepted. The owner password is sent only to `POST /owner/login`.
- Request bodies are limited to 64 KB; larger bodies get 413.
- Every API route except `/health` and the DNS routes has a general limit of
  300 requests per IP per minute and 120 requests per bearer token per minute.
  Over the limit answers `429 { "error": "Too many requests. Try again later." }`.
- Mail limits: one mail per address per purpose (verify, reset, invite) per 60
  seconds, 5 per hour and 20 per day per address, plus 20 per minute and 200
  per day for all mail together (`MAIL_MINUTE_LIMIT`, `MAIL_DAILY_LIMIT`).
- Child secret, parent token and owner token are stored hashed on the server.
  Owner data, codes, family credits, parent accounts and email codes live in D1 (`ADMIN_DB`).
- Parent accounts use email + password. Verify and reset codes are 6 digits and
  live for 10 minutes. Passwords are stored as salted PBKDF2-SHA256 hashes.
  Email is sent with Brevo when `BREVO_API_KEY` is set, then Resend when
  `RESEND_API_KEY` is set, or with a Cloudflare Email Service binding named
  `EMAIL` when it exists. `MAIL_FROM` sets the sender. Without a sender the
  `/auth/*` routes answer 503.
- A parent must have an account and be signed in before claiming a child phone
  (`POST /pair/claim` without a bearer token answers 403).
- The admin email (Worker variable `OWNER_EMAIL`, default
  `joshuacalvert1@gmail.com`) gets the owner routes with its normal parent
  token. No separate owner login is needed. Other accounts still use
  `POST /owner/login` with the owner password.
- Another parent joins by email invitation. The invite lasts 7 days. A new
  email signs up, enters the 6-digit code, and joins the inviting family. An
  email that already has an account joins when it signs in.

## Parent account endpoints

- `POST /auth/signup` body `{ email, password, name? }`. Optional parent bearer
  attaches an already-linked family to the new account. Password must be 8 to
  128 characters. -> `200 { ok, email, verifyRequired: true }` and a 6-digit
  code is mailed. 400 bad email or short password, 409 email already has an
  account (or the family already has an account), 429 rate limit or mail limit
  (no account is made when the mail limit stops the signup), 503 not set up.
- `POST /auth/verify` body `{ email, code }` -> `200 { token, expiresAt, familyId, children }`.
  Marks the email verified and signs this phone in. 400 wrong or expired code,
  409 already verified, 429 too many tries (5 wrong tries end a code).
- `POST /auth/resend` body `{ email }` -> `200 { ok: true }` always. Sends a
  fresh verify code only when the account exists, is not verified and the mail
  limits allow it. 10 per IP per hour: 429.
- `POST /auth/login` body `{ email, password }` -> `200 { token, expiresAt, familyId, children }`.
  401 wrong email or password, 403 `{ error, verifyRequired: true }` when the
  email is not verified (a fresh code is mailed when the mail limits allow it),
  429 after 5 wrong tries per email or 20 per IP in 15 minutes.
- `POST /auth/reset/request` body `{ email }` -> `200 { ok: true }` always. Mails
  a reset code only when the account exists and the mail limits allow it. 10 per
  IP per hour: 429.
- `POST /auth/reset/confirm` body `{ email, code, newPassword }` ->
  `200 { token, expiresAt, familyId, children }`. Sets the new password, marks
  the email verified, and ends every old parent phone session in the family.
  400 wrong or expired code or short password, 429 too many tries.

## Owner endpoints

A parent token whose account email is the admin email (`OWNER_EMAIL`, default
`joshuacalvert1@gmail.com`) works on every owner route below. `POST /owner/logout`
with that token only answers `{ ok: true }` and does not end the parent session.

The owner password is checked against the `OWNER_PASSWORD_HASH` Worker secret.
There is no default password. If the secret or `ADMIN_DB` is missing, owner
login returns 503.

- `POST /owner/login` body `{ password }` -> `{ token, expiresAt }`.
  Wrong password: 401. 5 wrong tries per IP per 15 minutes: 429. The token lasts
  12 hours. Changing `OWNER_PASSWORD_HASH` ends every old session.
- `POST /owner/logout` -> `{ ok: true }`. Deletes this owner session.
- `GET /owner/codes` -> `{ codes, totals }`. Each code is
  `{ id, extraChildren, note, createdAt, expiresAt, revokedAt, redeemedAt, redeemedByFamilyId, status }`.
  `status` is `active`, `used`, `revoked` or `expired`. The full code and its hash
  are never returned here. `totals` has `issued`, `active`, `used`, `revoked`,
  `expired`, `extraChildrenIssued` and `extraChildrenRedeemed`.
- `POST /owner/codes` body `{ extraChildren, expiresInDays, note }` ->
  `201 { code, record }`. `extraChildren` is 1..100. `expiresInDays` is 1..180
  and defaults to 30. The full code is shown only in this response. The server
  stores only its SHA-256 hash.
- `POST /owner/codes/{id}/revoke` -> `{ record }`. Only an unused code can be
  revoked. 409 if it is already used or already revoked.

## Endpoints

### Pairing
- `POST /pair/start` body `{ name, platform: "ios"|"android", model, settings? }`
  -> `{ childId, secret, code, expiresIn }`. Rate limit 10/hour per IP (429).
  Unclaimed records expire after 24 hours.
- `POST /pair/claim` body `{ code, parentName?, fromChildId? }` with a required parent
  bearer -> `{ token, expiresAt, familyId, childId, child, children }`.
  No bearer: 403 "Create a parent account or sign in first." 5 guesses per code
  (429), 20 wrong codes/hour per IP (429), 409 when another claim is using the
  code at the same time, 404 wrong/expired.
  Optional `fromChildId` moves a child to a new phone: when that child is in the
  same family, its settings, backups, 7-day report and installed apps are copied
  to the new child, the old phone gets an unlink push and the old record is
  deleted. A move does not need a free child place. An unknown id is ignored.

### Parent web page
- `GET /` and `GET /parent` -> the parent web page (HTML). It uses the same
  parent endpoints below with the bearer token from `/auth/login`. It can sign
  up, verify email, sign in, reset the password, list and open children, change
  every child setting, answer site and change requests, save and restore
  backups, rename a child, set a child PIN, unlink a child, manage alerts,
  invite or remove parents, redeem extra-child codes, delete the family and
  (for the admin email account) make and revoke owner codes. No push support in
  the browser.
- Source: `worker/web/index.html`. After editing it, run
  `node worker/embed-web.mjs` to copy it into `worker/src/index.js`.

### Parent
- `GET /children` -> `{ familyId, expiresAt, renewSoon, alertFilters, extraChildren, maxChildren, childCount, children }`.
  `expiresAt` = ms since 1970. `renewSoon` true when under 30 days are left.
  `extraChildren` is the total of redeemed codes for this family.
  `maxChildren` is `2 + extraChildren`. `childCount` is the number of linked
  children. `accountEmail` is the signed-in account email, or null.
  `isOwner` is true when that email is the admin email. `alertFilters` holds
  booleans for `request`, `setting`, `pin`, `tamper`, `unlink` and `parent`.
- `POST /family/redeem` body `{ code }` -> `{ extraChildren, totalExtraChildren, maxChildren, childCount, alreadyRedeemed? }`.
  The code is trimmed to letters and digits and capitalised. It works once for
  one family. A retry by the same family answers 200 with the current totals and
  `alreadyRedeemed: true`, and adds no places twice. 404 means wrong, used by
  another family, revoked or expired. 409 means the family would hold more than
  500 extra places. 429 is the try limit (5 per family and 10 per IP per 15
  minutes). 503 means the database is not available. A code only adds child
  places; it never gives owner access.
- `GET /child/{childId}` -> `{ child }`. The child includes `report` (last 7 days)
  and `backups` (up to 5 saved settings copies).
- `POST /child/{childId}/backup` body `{ name }` -> `{ backup, backups }`.
- `POST /child/{childId}/restore` body `{ backupId }` -> `{ settings, backups }`.
- `POST /child/{childId}/settings` body = full settings object.
  Bump version on the server. If body has `version > 0` and it is older than the
  stored version -> `409 { error, settings }` with the current settings.
  On success -> `{ settings }`. Records a `parent` event and pushes the child.
- `POST /child/{childId}/name` body `{ name }` -> `{ name }`.
- `POST /child/{childId}/request` body `{ id, allow: true|false, minutes: number|null }`.
  `allow:true` adds/replaces an allow entry for the request's domain in the
  child's settings (`until = now + minutes*60000`, or `null` = always) and bumps
  the settings version. Returns `{ request, settings }`. 409 when already
  answered (returns `{ error, request }`), 404 not found / not this family.
- `POST /child/{childId}/pin` body `{ pin }` (6 digits) -> `{ ok: true }`. Stores a
  pending PIN for the child phone for up to 24 hours, logs a `parent` event and
  pushes the child. The child phone reads `pendingPin` from `GET /sync`, saves it
  and calls `POST /pin/ack` to delete it from the server.
- `POST /child/{childId}/unlink` -> `{ ok: true }`. Deletes the child record.
- `POST /parent/push` body `{ platform: "ios"|"android", token }` -> `{ ok }`.
  Registers this phone for push. `DELETE /parent/push` removes it.
- `POST /parent/refresh` -> `{ token, expiresAt, familyId }`. New token; the old
  token stays valid for 1 day. The app must save the new token and re-register
  push with it.
- `POST /parent/revoke` -> `{ ok }`. Ends this phone's server link (logout). If no other parent phone stays signed in to the family, the children are unlinked from the family too.
- `GET /parent/alerts` -> `{ filters }`. `POST /parent/alerts` body `{ filters }` -> `{ filters }`.
  Saves which alert kinds send push to this parent phone.
- `POST /admin/unlock` and `POST /admin/lock` are removed and answer `410`.
  Update old apps. The owner password is used only in the owner console.
- `POST /family/invite` body `{ email }` with parent bearer ->
  `200 { invite: { id, email, createdAt, expiresAt, status } }`. Mails the
  invited email. They join this family by signing up with that email and
  entering the 6-digit code, or, when the email already has an account, by
  signing in with it (the account then moves to this family). 400 bad email or
  your own email, 409 already in this family / already invited / family
  already has 2 pending invitations / family already has 5 parent phones or
  invitations, 429 mail limit or 10 invites per account per day, 502 mail failed.
- `GET /family/invites` -> `{ invites }` pending invites for this family.
- `POST /family/invites/{id}/revoke` -> `{ ok: true }`. A used invite answers 409.
- `POST /family/join` is removed and answers `410`. A second parent phone joins
  by signing up with an invited email, or by signing in with its own account.
- `POST /family/reset-parents` -> `{ ok, removed }`. Removes every other parent phone
  from the family. The phone that calls it stays linked.
- `POST /family/delete` -> `{ ok }`. Deletes the family and all children,
  parent tokens, the family's account and its email codes.

### Child
- `GET /sync` -> `{ linked, name, parentName, linkedAt, settings, settingsVersion, requests, pendingPin, serverTime }`.
  `requests` = newest 50, each `{ id, domain, note, state: "open"|"allowed"|"denied"|"expired", at, decidedAt, until }`.
- `POST /status` body as before, plus optional `deviceName`, `deviceModel` and `screenMinutes` -> `{ ok }`.
  The server stores the reported device name and model, and adds daily report counts.
- `POST /apps` body `{ apps: [{ id, name }] }` -> `{ ok, count }`.
- `POST /push` body `{ platform, token }` -> `{ ok }`; `DELETE /push` removes it.
- `POST /request` body `{ domain, note? }` -> `{ request }`. 409 when the same
  domain already has an open request, 429 when 5 open requests exist.
- `POST /event` body `{ kind, detail }` -> `{ ok, event, deduped? }`. The server
  pushes the parent for new events.
- `POST /unlink` -> `{ ok: true, pending: true }`. The link stays until the
  parent confirms from the parent app. The server records an `unlink` event and
  pushes the parent. The child app must NOT clear its credentials on this call.
  It clears them when `/sync` later returns `linked:false` or 401.

### Settings additions
- `extraSchedules`: up to 5 `{ id, label, on, start, end }` entries. Each is a
  time window in minutes from midnight. They use the same `scheduleApps` as the
  first schedule. `report` days contain `{ date, queries, blocked, requests, events, screenMinutes }`.

### Event kinds
`pin`, `setting`, `tamper`, `request` (parent answer), `unlink` (child asks to
unlink), `parent` (settings changed by a parent).

## Push
The Worker sends push when secrets are set. Apps only register tokens; without
server secrets the apps still work and fall back to polling. For APNs, when the
configured environment rejects a device token as bad, the Worker tries the
other APNs environment once before it drops the token, so debug and release
builds both get pushes.
- Parent payload: title, body, data `{ kind, childId, eventId }`, category `NETLOCK_REQUEST` on iOS.
  Android channel id: `child_alerts`.
- Child payload: data `{ kind: "settings"|"request"|"unlink", childId }`.
  Android channel id: `family_link`.
- On iOS the app registers the APNs device token (hex) with `POST /parent/push`
  or `POST /push` (child). On Android the app registers the FCM token.
- Android pushes are data-only messages with `title` and `body` inside `data`,
  plus the same `kind`, `childId` and `eventId` fields. The app draws the
  notification itself, so a tap carries those fields and opens the allow-or-deny
  screen for a site request or the accept-or-decline screen for a change request.

## DNS profile endpoints (public, no auth)

- `GET /profile/netlock-dns.mobileconfig` -> iOS configuration profile that
  sends DNS to Cloudflare for Families over HTTPS.
- `GET /profile/netlock-dns.mobileconfig?t=<token>` -> same profile, but DNS
  goes to that phone's NextDNS profile at `https://dns.nextdns.io/<id>`. The
  Worker is never in the DNS path, so DNS load cannot overload it. NextDNS
  blocks adult sites through its `porn` category and gambling sites through its
  `gambling` category, plus the phone's blocked sites and allowed sites.
  Without `NEXTDNS_API_KEY` the answer is the same as the no-token profile
  (Cloudflare for Families only). `token` is 32 to 64 hex characters.
- `POST /profile/rules` body `{ token, domains?, keywords?, allowedSites?, gambling? }`
  -> `{ ok: true, domains, keywords, allowedSites }`. Stores up to 50 of each
  for the token and copies the domains to the phone's NextDNS denylist and
  allowlist. `allowedSites` entries are `{ domain, until }` with `until` in
  ms since 1970, or `null` for always. `gambling` (boolean, default true) says
  whether the phone's gambling filter is on: the NextDNS `gambling` category
  and the Worker's `/dns-query` bundled gambling list follow it. Bad token or
  body: 400. `keywords` are kept for the filter VPN; DNS cannot match part of
  a name.
- `GET /dns-query?t=<token>&dns=<base64url>` and `POST /dns-query?t=<token>`
  (body = `application/dns-message`) -> `application/dns-message`. Kept for
  profiles installed before the move to NextDNS; current profiles do not call
  it. Blocked names get NXDOMAIN. Clean names go to Cloudflare for Families.
  The name `netlock-profile.netlock.invalid` answers `0.0.0.0`.

### NextDNS setup (optional)
Create a free account at nextdns.io (300,000 queries/month). Put the API key
from `my.nextdns.io/account` into the Worker secret `NEXTDNS_API_KEY`, then
redeploy the Worker (`wrangler deploy`). Each phone gets its own NextDNS profile
when it downloads its profile. Reinstall the DNS profile on the phone after the
secret is set, so the profile uses the NextDNS address.

## Server address override
Both apps keep the constant default `https://netlock.jcalv.workers.dev` and
also read `FamilyServerURL` from Info.plist (iOS) / a `BuildConfig` or string
resource override (Android) when it is not empty.
