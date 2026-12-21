# Link a parent phone to a child phone

> **Superseded.** This is the original plan. The family link is now built on a
> Cloudflare Worker (`worker/`), not Firebase. See `README.md` and
> `worker/API.md` for how it works today. Keep this file only as history.

This is a plan, not code. It says how a parent phone can pair with a child
phone, see the child's state, and allow or deny sites.

## 1. The problem

Today each phone is alone. The settings, the PIN, the extra sites and the event
log live only on that phone. Two phones cannot talk. So a parent cannot see the
child's filter and cannot answer "can I use this site?".

The filter must keep working with no network. The link is only for updates.

## 2. What a link needs

A link needs a meeting point both phones can reach. That is a small cloud
service. It holds:

- which phones belong to one family,
- the child's last state,
- the child's site requests,
- the parent's answers.

It holds no browsing history. It never sees the pages the child opens.

**Choice: Firebase.** Firestore for the data, Firebase Auth for the device
identity, Firebase Cloud Messaging for push. Why:

- Firestore works on Android and iOS, and caches data offline.
- Push reaches Android with Firebase Cloud Messaging, and reaches iOS through
  APNs with the same call.
- Security rules run on the server, so a child phone cannot approve its own
  request.

Other option: Supabase. It is good for Postgres and realtime data. But it has
no push for phones. We would write the APNs and FCM calls by hand in an edge
function. More work for the same result.

## 3. Data model

```
families/{familyId}
  name                 "Our family"
  owner                parent device id
  members/{deviceId}
    role               "parent" | "child"
    name               "Mia's phone"          (typed by the parent)
    platform           "android" | "ios"
    model              "Pixel 7a"
    pushToken          set by the app
    linkedAt           time
    lastSeen           time
    status             running, paused, revoked, pinSet, queries, blocked
  children/{deviceId}/settings
    allow              [ { domain, until } ]    until = null means always
    sites              [ domain ]               parent block list
    quietStart, quietEnd
    paused             true | false
  children/{deviceId}/requests/{requestId}
    domain, at, note
    state              "open" | "allowed" | "denied"
    decidedAt, decidedBy, until
  children/{deviceId}/events/{eventId}
    at, kind, detail                            last 7 days, first 30
```

Rules, enforced on the server:

- Parent: read and write the family, the settings, the request answers.
- Child: read its own settings, write its own status, events and requests.
- Child: cannot change a request answer. Cannot write settings.
- No one reads another family.

## 4. How pairing works

1. Child phone, in Settings, taps **Link to a parent**. The phone is online.
2. The server makes a code of 8 letters and digits. It avoids 0/O and 1/I.
   The code lives 10 minutes and works once.
3. The child phone shows the code big, with a countdown.
4. Parent phone taps **Add a child** and types the code.
5. The server checks the code, joins the child to the family, and deletes the
   code. The parent sees "Mia's phone, Pixel 7a" and confirms the name.
6. The child phone shows **Linked to Mum's iPhone**.

Wrong codes: 5 tries per parent phone per hour. Then a 15 minute wait. A code
is short, so the limit matters more than the length.

Phase 3 adds a QR code. The parent scans the child's screen. No typing, no
guessing.

## 5. How a request works

1. The child phone lists the last 5 sites the filter blocked. The child taps
   **Ask a parent** on one, or types a site name.
2. The request is saved on the phone first. It leaves when the phone is online.
3. The parent phone gets a push: "Mia asks for mathsisfun.com".
4. The parent taps it and picks **30 minutes**, **1 day**, **Always** or
   **No**. A note can be added.
5. The answer goes to the child phone. The filter adds the site to its allow
   list and reloads. No restart of the filter.
6. The child phone shows the answer and the time left.

An allow entry has an end time, or none. The filter checks the allow list
before the block list. Today there is only a block list in the UI, so this is
new work:

- Android: `data/Sites.kt` stays the block list. A sibling `data/Allow.kt`
  holds the allow entries and drops the ones that are past their end time.
  `dns/DomainFilter.blocks` already lets an allowed name win; it takes the
  parent's allow set beside `extra`. The running proxy needs a `reload` so a
  new answer applies without a restart.
- iOS: the same two lists in `ProtectionModel`, and the DNS extension checks
  the allow list first.

## 6. What the parent sees

For each child: filter on or off, paused, revoked, PIN set, queries and blocks
today, last seen, canary result, and the last 20 events. The parent can:

- pause or resume the filter,
- set quiet hours,
- add or remove a blocked site,
- answer requests.

These changes pass the family rules, not the child's PIN. The child's PIN stays
the lock on the child's own phone. The child phone shows **Changed by a
parent** so the child knows why the filter changed.

The parent can set a new child PIN from the parent phone. This is useful when a
PIN is forgotten. It is off by default, with a clear warning, because a parent
phone left unlocked then gives access to the child's settings.

There is no remote uninstall and no remote phone lock. See section 9.

## 7. What never leaves the child phone

- Site names the filter allowed. We send counts only.
- The page content. It never passes through the service.
- The PIN and the recovery secret. They stay on the phone.

The child phone has a **What is shared** screen with a plain list. The child can
unlink with the child PIN, and the parent can unlink from the parent phone. An
unlink stops sync. The filter keeps working.

## 8. Push and offline

- Android: a high priority Firebase message opens the app or shows a
  notification. A "requests" channel, so a parent can mute the rest.
- iOS: an APNs alert through Firebase. Needs an APNs key from the Apple
  developer account.
- If push fails, the parent app shows the request on next open. Nothing is lost.
- Child phone offline: requests queue. They send on the next connection.
- Parent phone offline: answers queue. They apply on the next connection.
- Tapping a parent notification opens that request. Tapping a child
  notification opens the child's status card.

## 9. Limits we must state on screen

These do not change with a link:

- Android, normal install: no app locks, no install block, no phone lock. A
  parent phone cannot do these on a child phone.
- Android, Device Owner: app suspension, uninstall block and always-on filter
  are possible. They stay behind owner setup on the child phone. A remote
  switch is only honest if the child phone says "managed by a parent" and
  shows what is on.
- The child can always take the VPN slot with another VPN app. The phone
  reports **revoked** to the parent. It cannot prevent it.
- The child can turn off the network. Then the parent sees **last seen** go
  stale, not a live state.

## 10. Phases

**Phase 1 - foundation (about half a day, plus your setup)**
Firebase project, `google-services.json` for Android, `GoogleService-Info.plist`
for iOS. Auth on both: anonymous sign in, kept across launches. Security rules
for the model above. Rules tests on the emulator.

**Phase 2 - pairing**
Server: make code, redeem code, limits. Android: link card, code screen, device
name. iOS: the same under Settings. No requests yet.

**Phase 3 - requests, end to end**
Allow list and filter reload on both apps (works with no cloud). Request
screen, queued send, parent inbox, approve with a time limit, push on both
platforms. QR pairing at the end of this phase.

**Phase 4 - parent view and remote settings**
Child list with state and last seen, events, pause, quiet hours, sites. New
child PIN, off by default. Unlink on both sides.

**Phase 5 - finish**
Rules tests, a two phone test list, German strings for the new text, honest
limit text, README rows, and a short privacy note.

Phase 3 is the biggest. Do phase 1 and 2 first: they prove the link.

## 11. Tests

Automatic:

- Rules tests: a child cannot approve its own request, a child cannot write
  settings, a parent cannot read another family, an expired code fails.
- Unit tests: code alphabet, code life, allow list with an end time, allow
  beats block, filter reload keeps running.

On two phones, by hand:

- Pair with a good code, a wrong code, an expired code, a full list.
- Request a site with the child offline. Go online. Answer on the parent phone.
- Push arrives with the parent app closed, and on iOS.
- Unlink. The filter still works.
- Revoke the VPN on the child. The parent sees revoked.

I can run the unit tests and the rules tests here. I cannot run two phones, push
delivery or iOS: this machine has no Xcode and no phone.

## 12. What I need from you

1. A Firebase project. Send `google-services.json` (Android) and
   `GoogleService-Info.plist` (iOS) when you have them. Do not paste keys in
   chat: put them in Settings, Project settings, Secrets.
2. Push needs the Blaze plan. Use is tiny, likely cents per month. Set a budget
   alarm. Without Cloud Functions, push and code checks do not run.
3. For iOS push: an APNs key from your Apple developer account, uploaded to the
   Firebase console.
4. A yes on the order, and a family name for the first screen.

## 13. Risks

- Push is not instant. A parent can wait a minute. The app must say "waiting",
  not look broken.
- Codes are short. The time limit and the try limit carry the safety.
- A parent who loses the parent phone can lock the child out of changes. Keep a
  recovery code on the parent phone too.
- Firebase is not reachable in some countries. The app must work without it,
  and say "link not available" instead of failing silently.
- Two apps to keep in step. Each new field goes into the model on both sides
  and into the rules in the same change.

## 14. Not in this plan

- A web dashboard for the parent.
- More than one parent phone per family. (Easy to add later: a second role.)
- Remote uninstall of Netlock.
- Reading the child's allowed sites.
