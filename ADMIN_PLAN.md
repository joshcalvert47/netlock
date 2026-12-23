# Owner-only admin and extra-child codes

> **Built.** The Worker, D1 schema, iOS parent app and Android parent app now
> follow this plan. See `worker/README.md` for the D1 and owner-secret setup.
> Small build details: `owner_sessions.password_version` is text (a hash of the
> owner secret), code creation answers `201`, and old admin routes answer `410`.
> The Extra children card shows totals, not a redemption history.

The goal is simple:

- One person knows the **owner password**. That person is the owner.
- The owner can make **extra-child codes**.
- A code gives a family a set number of extra child places when a parent redeems it.
- A code never gives owner access. Only the owner password does that.

## 1. Why the current admin system must change

Today the Worker has `/admin/unlock` and `/admin/lock`.

- The Worker source contains a hard-coded fallback admin password. The repository is public, so that password must be treated as leaked. Do not repeat it in this plan.
- Admin access belongs to a family, not a person. When one parent phone unlocks admin, every parent phone in that family sees admin as on. Any one of them can turn it off without a password.
- Admin gives "unlimited" or one custom cap. It cannot give a set number of extra places through a separate code.
- The family record is stored in KV. KV has no transactions. KV cannot prove that a one-time code was used only once when two requests arrive together.

The old password must be replaced. The old admin routes must be removed.

## 2. Words used in this plan

| Word | Meaning |
| --- | --- |
| Owner | The one person who knows the owner password. |
| Owner password | The real admin password. Only the owner knows it. It is never stored in an app, a database, logs, or source code. |
| Owner console | The owner-only screen in the parent app. It makes and revokes codes. |
| Extra-child code | A random one-time code made by the owner. It adds child places to one family. It is not an admin password. |
| Extra place | One more child slot above the normal limit of 10. |

On screen, always say "owner password" or "extra-child code". Do not call both "password".

## 3. Rules that must always be true

| Person | Can do | Cannot do |
| --- | --- | --- |
| Owner | Sign in with the owner password. Make codes. Revoke unused codes. Read the owner audit list. Redeem a code in their own family. | Read a family's children, settings, sites, or reports from the owner console. |
| Any parent phone in a family | Redeem a valid code once. See the family's child count and extra places. Add children up to the new cap. | Make codes. See the owner password. Give owner access to anyone. Raise the cap in any other way. |
| Child phone | Nothing new. | Redeem codes or change the cap. |

Other rules:

- A family can link children up to `10 + total extra places`.
- There is no "unlimited" option.
- Each code gives 1 to 100 extra places.
- A family can hold at most 500 extra places in total.
- Extra places add together. They do not replace the old total.
- A code works once, for one family. It expires after the time the owner sets. The default is 30 days. The range is 1 to 180 days.
- A redeemed code cannot be taken back in this version. An unused code can be revoked.
- A code is a bearer secret. Whoever redeems it first gets the places. Treat an unused code like cash.
- A code is not tied to one parent phone. Any parent phone in the family can redeem it.
- Extra places belong to the family. If a child moves to another family, the places stay with the first family.
- When a family is deleted, its extra places are deleted. The used code stays used and cannot be redeemed again.
- A lower cap never unlinks a child. It only blocks new child links until the family is under the cap again.

## 4. Owner login

Use a separate login. A parent token must never pass an owner check.

1. The owner sets the password hash in a Worker secret named `OWNER_PASSWORD_HASH`. The secret holds a salted, slow hash, not the password. Use PBKDF2-SHA-256 with a random salt and an iteration count that fits the Worker CPU limit.
2. There is no fallback value. If the secret is missing, every owner route returns `503`.
3. In the parent app, Settings has an **Owner** row. It works even when the phone is not linked to a family.
4. The owner enters the password in a secure field. The app sends it in a POST body over TLS. It never saves the password. It clears the field on close, background, or failure.
5. On success, the Worker returns a random owner token. It stores only the token hash. The token lasts 12 hours. The app keeps it in the Keychain on iOS and private app storage on Android, apart from the parent token.
6. The owner can sign out. Signing out deletes the session on the server.
7. Changing the owner password must invalidate all owner sessions. Store a password version in each session and reject old versions, or delete all sessions when the hash changes.
8. Limit owner login to 5 tries per IP per 15 minutes. Add a small delay after each failure. Keep the owner password long: at least 20 random characters from a password manager. Online rate limits slow an attacker. A strong password is the real protection.
9. Optional later step: add a second factor, such as a passkey or an authenticator code. It is not needed for the first version.

The owner password is entered only in the owner console. Family screens never ask for it.

## 5. Owner makes a code

1. The owner opens **Owner** and signs in.
2. The owner enters:
   - extra places: 1 to 100,
   - days until expiry: 1 to 180, default 30,
   - a private note, such as "For the Smith family".
3. The Worker makes a 16-character code from a clear alphabet that leaves out `0/O` and `1/I`. Group it as `XXXX-XXXX-XXXX-XXXX`. That is about 80 bits of randomness.
4. The Worker stores the code hash, the amount, the note, the expiry, and who made it. It does not store the full code.
5. The app shows the full code once, with a copy button. After the owner closes that screen, the code cannot be shown again. The list shows only the note, amount, expiry, status, and the family that used it.
6. The owner can revoke a code until it is redeemed. "Revoked" is final.
7. Codes must never be written to logs, analytics, crash reports, URLs, or push messages. Send them only in a POST body.

## 6. A family redeems a code

1. A parent phone opens Settings → **Extra children**.
2. The card shows: `3 of 10 children`, `Extra places: 5`, and `Limit: 15`.
3. The parent enters a code. The app removes spaces and hyphens and changes letters to capitals.
4. The app calls `POST /family/redeem` with the parent token and the code in the body.
5. The Worker hashes the code and looks it up. It checks that the code exists, is not revoked, is not expired, and is not used.
6. In one database transaction, the Worker marks the code as used by this family, adds the extra places to the family's credit, and writes an audit row. If two phones redeem the same code at the same moment, only one succeeds.
7. The answer shows the added places, the new total, and the new child limit. The screen updates at once.
8. If the code is wrong, used, revoked, or expired, the app says so in plain words and changes nothing. Limit attempts to 5 per family per 15 minutes and 10 per IP per 15 minutes.
9. If the database is down, redemption fails with "Try again". It never adds places without recording the code as used.

The pairing endpoint must use the same credit total for its cap check. A family at its limit gets a clear message:

> This family has reached its child limit. Redeem an extra-child code in Settings to add more places.

## 7. Data and storage

Keep existing family and child data in KV. KV works for that data, and moving it is not needed.

Add a D1 database for owner control data. D1 gives one database that can run a conditional update and a credit change in one transaction. KV cannot do that.

Binding: `ADMIN_DB` in `wrangler.toml` and in the Cloudflare dashboard.

### Tables

```text
owner_sessions
  token_hash TEXT PRIMARY KEY
  password_version TEXT NOT NULL -- sha256 of OWNER_PASSWORD_HASH
  created_at INTEGER NOT NULL
  expires_at INTEGER NOT NULL

extra_child_codes
  id TEXT PRIMARY KEY
  code_hash TEXT NOT NULL UNIQUE
  extra_children INTEGER NOT NULL
  note TEXT NOT NULL
  created_at INTEGER NOT NULL
  expires_at INTEGER NOT NULL
  revoked_at INTEGER
  redeemed_at INTEGER
  redeemed_by_family_id TEXT

family_credits
  family_id TEXT PRIMARY KEY
  extra_children INTEGER NOT NULL
  updated_at INTEGER NOT NULL

owner_audit
  id TEXT PRIMARY KEY
  at INTEGER NOT NULL
  action TEXT NOT NULL          -- login, logout, code_created, code_revoked, code_redeemed
  target_id TEXT
  family_id TEXT
  detail TEXT NOT NULL
```

The redeem transaction must be one atomic unit:

1. Update the code only when `redeemed_at IS NULL`, `revoked_at IS NULL`, and `expires_at > now`. Set `redeemed_at` and `redeemed_by_family_id`.
2. If no row changed, stop and return "wrong, used, revoked, or expired" without saying which one.
3. Add the amount to `family_credits` for that family.
4. Add the audit row.

A D1 batch or a SQLite trigger can enforce all four steps together. Do not do them as separate reads and writes.

Do not keep a second copy of the cap in the KV family record. Read `sum(extra_children)` from `family_credits` when the Worker checks the cap, and return the total in `GET /children`. If D1 is unavailable, use 10 as the cap for new links. Existing linked children keep working.

The existing `admin`, `childLimit`, `adminAt`, and `adminLog` fields in the KV family record become legacy fields. New code must ignore them.

## 8. API changes

### New owner routes

All need `Authorization: Bearer <ownerToken>`. A parent token gets `401`.

- `POST /owner/login` body `{ password }` → `{ token, expiresAt }`.
  Wrong password: `401`. Too many tries: `429`. No owner hash configured: `503`.
- `POST /owner/logout` → `{ ok: true }`. Deletes this session.
- `GET /owner/codes` → `{ codes, totals }`.
  Each code has `id`, `extraChildren`, `note`, `createdAt`, `expiresAt`, `status`, and `redeemedByFamilyId` when used. Never return `code` or `codeHash`.
- `POST /owner/codes` body `{ extraChildren, expiresInDays, note }` → `201 { code, record }`.
  This is the only response that contains the full code.
- `POST /owner/codes/{id}/revoke` → `{ record }`.
  Refuse with `409` when the code is already redeemed.

### Changed family routes

- `GET /children` keeps its current shape but:
  - adds `extraChildren`, `maxChildren`, and `childCount`,
  - removes `admin`, `childLimit`, and `adminLog`.
- `POST /pair/claim` uses `10 + extraChildren` as the cap.
- `POST /family/redeem` body `{ code }` with parent auth → `{ extraChildren, totalExtraChildren, maxChildren, childCount }`.
  Invalid code: `404`. Rate limit: `429`. Database unavailable: `503`.
- `POST /family/delete` also deletes this family's row in `family_credits`. It does not delete used codes from `extra_child_codes`.

### Removed family routes

- `POST /admin/unlock` is removed.
- `POST /admin/lock` is removed.

After the new server is live, any old app that calls these routes must get a clear error telling the user to update the app. The old password must not work anywhere.

## 9. App changes

Do the same work in the iOS parent app and the Android parent app.

### Parent Settings

Remove the **Admin access** card, the admin login alert, the limit field, the "Turn Off Admin Access" action, and the admin activity list.

Add an **Extra children** card for linked families:

- child count and limit,
- total extra places,
- a code field and **Redeem** button,
- plain error text for wrong, used, revoked, expired, and offline cases.

### Owner screen

Add an **Owner** row in parent Settings. It is separate from the family link.

- Signed out: short explanation and an owner password field. No "forgot password" flow in the app. Only the owner can reset the password in Cloudflare by setting a new `OWNER_PASSWORD_HASH`.
- Signed in: make-code form, one-time code display with copy and warning, code list with status and revoke button, sign-out button, and session expiry time.
- Never show the owner password. Never prefill it.
- Clear the password field when the app leaves the foreground.

### Current files to change

- Worker: `worker/src/index.js`, `worker/wrangler.toml`, `worker/API.md`, `worker/README.md`, `worker/test.mjs`.
- iOS: `IOS/Netlock/Parent/ParentSettingsView.swift`, `ParentModel.swift`, `ParentAPI.swift`.
- Android: `Android/app/src/main/java/com/joshc/netlock/parent/ParentApp.kt`, `ParentModel.kt`, `ParentAPI.kt`.
- Root docs: `README.md`.

## 10. Move from the old system

1. **Contain the leak first.** Generate a new random owner password. Store only its hash as `OWNER_PASSWORD_HASH` in Cloudflare. Remove the hard-coded fallback and old `ADMIN_PASSWORD` use from source, tests, and docs. Treat the old password as public forever. Changing it in a later commit does not remove it from git history.
2. **Create D1 and apply the schema.** Add the binding in `wrangler.toml` and in the Cloudflare dashboard.
3. **Deploy the server.** Add owner and redeem routes. Remove `/admin/unlock` and `/admin/lock`. Make cap checks read `family_credits`.
4. **Handle old admin families.** Before removing the old fields, run a one-time private report of families where `admin` was true, with their child count and old limit. Do not make this report public. Existing children stay linked. The owner decides which families get extra places. Send those families a code or apply an audited owner credit. Do not carry over "unlimited" automatically.
5. **Update the apps.** Ship the Extra children and Owner screens. Old app admin screens stop working when the server routes are removed.
6. **Update docs and checks.** Add the new routes and tables to the API doc. Remove every mention of an admin default password.

Reset path for a lost owner password: the owner signs in to Cloudflare, sets a new `OWNER_PASSWORD_HASH` secret, and deploys. This ends all owner sessions. No family data is lost.

## 11. How we prove it works

These checks are the proof. "Done" means every one passes.

### Automatic Worker checks

- No owner secret set → owner login returns `503`. No owner route works.
- Wrong owner password → `401`. The sixth try in 15 minutes → `429`.
- A parent token on an owner route → `401`.
- An owner token on `/children` or `/child/{id}` → `401`. Owner access never reads family data.
- Creating a code returns the full code once. `GET /owner/codes` never returns it. No log or stored record contains the full code.
- A valid code adds exactly its amount once. The new cap is `10 + total`.
- A second sequential redeem fails. Two simultaneous redeems produce exactly one success and one credit.
- A code cannot be redeemed by a second family after the first redeem.
- Wrong, malformed, expired, and revoked codes add no places.
- A family can redeem several codes; the amounts add.
- A redeemed code cannot be revoked. An unused code can be revoked and then fails to redeem.
- At the cap, a new child is refused. After redeem, the same child can be linked. The 11th child test moves from the old admin route to the new code flow.
- Existing children are never removed when credits are lower than the child count.
- A second parent phone in the family sees the same cap. It can redeem. It cannot use owner routes.
- Deleting a family removes its credits. Its used code stays used.
- Changing the password version rejects all old owner sessions.
- Creating, revoking, and redeeming a code each add an audit row.
- The old admin password fails on every route, and `/admin/unlock` and `/admin/lock` no longer exist.
- No source file, test fixture, or doc contains a real owner password or a fallback password. Tests use a test-only secret set by the test runner.

### Manual checks on two parent phones

1. Owner signs in without linking a family, makes a code, copies it, signs out. The code cannot be viewed again.
2. A linked parent phone redeems it and sees the larger limit.
3. Linking the next child works up to the new limit.
4. Reusing the code shows "already used".
5. A revoked code and an expired code show the correct message.
6. A second parent phone in the same family sees the same extra places, redeems another code, and has no way to create codes.
7. The old admin password is refused.

This machine cannot run iOS or Android UI tests. Those checks need two phones or simulators.

## 12. Build order

1. **Server and database.** Schema, owner login, code creation and revoke, atomic redeem, cap check, remove old admin routes, Worker tests.
2. **iOS parent app.** Remove admin UI. Add Extra children and Owner screens.
3. **Android parent app.** Same changes, same wording.
4. **Migration and docs.** Private legacy report, owner credits, API and README updates, manual two-phone checks.

Rough size: server about 1 to 1.5 days, each app about 1 day, migration and checks about half a day.

## 13. Choices in this plan

These are the chosen defaults. Say if any should change before the build:

- Extra-child codes give child places only. They never give admin or owner access.
- Places are additive, single-use, and belong to the family.
- There is no "unlimited" option.
- A redeemed code gives no refund. Only unused codes can be revoked.
- The owner console is in the parent app. There is no web console.
- The owner password is set only in Cloudflare. The app has no password reset.
