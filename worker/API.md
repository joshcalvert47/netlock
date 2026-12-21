# Family link API contract (current)

Base URL: `https://netlock.jcalv.workers.dev` (can be overridden per app: see below).
All bodies and answers are JSON. Errors are `{ "error": "text" }` with status 4xx.

## Auth

- Parent routes: `Authorization: Bearer <parentToken>`.
- Child routes: `Authorization: Bearer <childSecret>` and `X-Child-Id: <childId>`.
  The secret is read from headers only. `?childId=&secret=` in the URL is
  refused with 401.
- Request bodies are limited to 64 KB; larger bodies get 413.
- Child secret and parent token are stored hashed on the server.

## Endpoints

### Pairing
- `POST /pair/start` body `{ name, platform: "ios"|"android", model, settings? }`
  -> `{ childId, secret, code, expiresIn }`. Rate limit 10/hour per IP (429).
  Unclaimed records expire after 24 hours.
- `POST /pair/claim` body `{ code, parentName?, parentToken? }` with optional
  parent bearer -> `{ token, expiresAt, familyId, childId, child, children }`.
  5 guesses per code (429), 20 wrong codes/hour per IP (429), 409 when another
  claim is using the code at the same time, 404 wrong/expired.

### Parent
- `GET /children` -> `{ familyId, expiresAt, renewSoon, children }`.
  `expiresAt` = ms since 1970. `renewSoon` true when under 30 days are left.
- `GET /child/{childId}` -> `{ child }`.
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
- `POST /parent/revoke` -> `{ ok }`. Ends this phone's server link (logout).
- `POST /family/invite` -> `{ code, expiresIn }`. 8-char code for a second parent.
- `POST /family/join` body `{ code, parentName }` -> `{ token, expiresAt, familyId, children }`.
- `POST /family/delete` -> `{ ok }`. Deletes the family and all children and
  parent tokens.

### Child
- `GET /sync` -> `{ linked, name, parentName, linkedAt, settings, settingsVersion, requests, pendingPin, serverTime }`.
  `requests` = newest 20, each `{ id, domain, note, state: "open"|"allowed"|"denied", at, decidedAt, until }`.
- `POST /status` body as before, plus optional `deviceName` and `deviceModel` -> `{ ok }`.
  The server stores the reported device name and model with the child.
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

## Server address override
Both apps keep the constant default `https://netlock.jcalv.workers.dev` and
also read `FamilyServerURL` from Info.plist (iOS) / a `BuildConfig` or string
resource override (Android) when it is not empty.
