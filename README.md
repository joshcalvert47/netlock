# Netlock

On-device protection for iPhone: a DNS-filtering VPN, Screen Time adult filtering, and a
Safari content blocker. The child phone needs no account. There is no analytics. Parent
mode links phones through a small Cloudflare Worker, and a parent can sign in there with
an email account.

## Requirements

- Xcode 27+, iOS 26.5+ (the Netlock app target builds for iOS 26.5; the extensions build for iOS 18+)
- A paid Apple Developer team for device builds (the app needs three capabilities)
- For the Screen Time layer: an iCloud account (`.individual`) or a child in an iCloud
  family (`.child`)

## First run

1. Open `IOS/Netlock.xcodeproj`, select the **Netlock** target → Signing & Capabilities,
   choose your team, and change the bundle identifier from `com.joshc.Netlock` to your own.
   Do the same for **NetlockSafari** (`com.joshc.Netlock.SafariBlocker`),
   **NetlockSkin** (`com.joshc.Netlock.SkinFilter`), **NetlockVPN** (`com.joshc.Netlock.VPN`),
   **NetlockActivity** (`com.joshc.Netlock.Activity`) and **NetlockParent**
   (`com.joshc.Netlock.Parent`), keeping every identifier prefixed by the app's.
   NetlockParent is the parent phone app. It needs no capabilities, entitlements or
   App Group.
2. In the developer portal, enable these on the App IDs:
   - **Family Controls** (`com.apple.developer.family-controls`) — Netlock, NetlockVPN and
     NetlockActivity
   - **Family Controls App and Website Usage**
     (`com.apple.developer.family-controls.app-and-website-usage`) — Netlock; needed for the
     installed-app list, without it app detection falls back to URL schemes
      - **Network Extensions → Packet Tunnel** (`packet-tunnel-provider`) — Netlock and NetlockVPN
   - **App Groups** — `group.com.joshc.Netlock` on all five (Netlock, NetlockVPN,
     NetlockActivity, NetlockSafari and NetlockSkin). The shared event log, the lockdown marker, the
     essentials list and the keyword list live in that container; the Safari blocker reads
     the keyword list from it on every reload. Without it the extensions fall back to
     writing nowhere the app reads, and the Safari extension cannot read the keyword list.
   Family Controls works for development immediately; App Store distribution needs a
   separate entitlement request from Apple, and the Network Extension entitlement is
   reviewed when you submit.
3. Run on a device. The simulator cannot authorize Screen Time, and a packet tunnel is not
   useful there.

If you change the bundle identifiers, update `SafariBlockerController.identifier` in
`IOS/Netlock/Services/SafariBlockerController.swift` and the two identifiers in
`IOS/Netlock/Services/SystemSettings.swift` to match the extensions.

**NetlockSkin** is a Safari web extension. It runs a content script on web pages that
samples each visible image and covers images with a large skin-toned area with a solid
block of the image's main non-skin colour. It reads the on/off switch from the App Group.
The user turns it on under Safari → Extensions, like the content blocker.

### "unable to read input file ... .mobileprovision: No such file or directory"

Xcode is reusing a provisioning profile that has since been deleted or expired. Build once
with `-allowProvisioningUpdates` so it issues a fresh profile:

```sh
xcodebuild -project IOS/Netlock.xcodeproj -scheme Netlock -configuration Debug \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

In the Xcode GUI the equivalent is Product → Clean Build Folder, then unchecking and
re-checking *Automatically manage signing* in Signing & Capabilities. Old profile UUIDs are
only cached in the workspace's `xcuserstate`, never in the project file.

## What each tab does

| Tab | Layer | Mechanism |
|---|---|---|
| Protection | Status | Reads every layer back from the system and scores it |
| Screen Time | App locks, browser filtering, VPN locks, app removal | `ManagedSettings` shields |
| VPN | Filter VPN | `NEPacketTunnelProvider` that answers DNS itself, resolves the rest over DoH |
| Safari | Content blocker, adult web filter | Bundled rule list in a Safari extension, plus the `ManagedSettings` web filter |

The Screen Time tab lists the browsers it can find on the iPhone (Chrome, Firefox, Edge,
Brave, DuckDuckGo and the rest of `AppDetector.browsers`). Other browsers are **filtered,
not blocked**: the adult web filter and the DNS filter reach every WebKit page, so Chrome
and Firefox stay usable with clean content. Blocking is an optional extra
(**Block other browsers**, and **Block all** to shield every browser found). The detected
bundle IDs are stored beside the system picker's selection, because tokens read back out of
a stored `FamilyActivitySelection` don't compare equal to freshly made ones — which is why
the old button appeared to do nothing.

**VPN apps are not detected or blocked.** iOS allows one VPN at a time, so another VPN cannot
run beside the filter — it stops the filter tunnel, and the dead-man switch locks the phone.
That is what keeps a child from browsing unfiltered. To use a tailnet on purpose, a parent
pauses the filter first (**Pause filter for another VPN** on the VPN tab, PIN-gated). The
tunnel stops, the on-demand rule is cleared and the lock comes off, so Tailscale or any other
VPN can connect. **Resume filtering** puts it all back and needs no PIN.

Detection has two sources. On iOS 26.4 and later,
`FamilyActivityData.installedApplications` returns the apps actually installed, which is how
a browser outside the catalogue is still found. That call needs the *Family Controls App and
Website Usage* entitlement and `.approvedWithDataAccess`; without them it fails and the app
falls back silently. On older releases, `AppDetector` probes the URL schemes declared under
`LSApplicationQueriesSchemes` for the 14 browsers it knows.

A background refresh (`BGAppRefreshTask`, `com.joshc.Netlock.refresh`) re-runs the whole
check — the tunnel's on-demand rule and the browser scan — while the app is closed, next to
the 20-second heartbeat that runs while it is open.

The Protection tab has a reload button (and pull to refresh); nothing is cached, so it
always shows the state the system reports.

## The filter VPN

The VPN tab is the DNS layer, and it works the way Techloq does on iOS: Netlock installs
its own packet tunnel (`IOS/NetlockVPN`) instead of pointing the system at somebody else's
resolver.

- The tunnel routes **only** the DNS server's address (`198.18.0.0/24`) into itself, so
  everything else keeps its normal path and filtering costs no throughput.
- Blocked names are answered by the extension itself with `NXDOMAIN` — no request leaves
  the iPhone for them. The list is `IOS/NetlockVPN/blocklist.txt`, plus the sites the
  parent adds. The gambling list (`IOS/NetlockVPN/gambling.txt`) is checked the same
  way while the Gambling filter is on.
- Everything else is resolved over **DoH** to Cloudflare for Families
  (`DoHProvider.standard`), with a plain-DNS retry to the same resolver if HTTPS fails.
  The resolver filters as well, so the bundled list can stay a size that fits in memory.
- The extension answers the resolver's own hostname locally, so bootstrapping encrypted
  DNS can never loop back into the tunnel. That answer is checked before the blocklist,
  and the resolver host is allowed through `DomainFilter`, because the public-DoH list
  also names its parent domain.
- Public encrypted-DNS endpoints are blocked by name (`dns.google`, `cloudflare-dns.com`,
  Quad9, NextDNS, AdGuard and the rest of `DomainFilter.bypassDomains`), so an app cannot
  switch to its own resolver by hostname. The list ships in the extension as well as in
  `blocklist.txt`, so an older list cannot reopen the hole.
- Every upstream answer is checked for a blocked host in its **CNAME chain**
  (`DNSMessage.containsBlockedCNAME`). A tracker hidden behind a clean first-party name
  is refused, which a lookup of the query name alone would miss.

The tunnel is installed **on-demand**, which is what keeps it up across reboots and network
changes: iOS allows one active VPN at a time. When another VPN takes the slot, Netlock
reports the layer as bypassed and reconnects its own tunnel on the next refresh — unless the
parent paused the filter on purpose, in which case the tunnel stays off and nothing locks.

**Screen Time is the root of everything.** Every lock — the dead-man switch, app locks, browser
blocking, denial of removal — is applied through Screen Time, so revoking
access in Settings switches all of it off and there is no API an app can use to stop that.
Netlock makes it visible instead: a tamper-log entry is written, and the app replaces its
tabs with a "Screen Time access is off" screen offering only *Restore Screen Time Access*.
What actually prevents it is the **Screen Time passcode**, which only a parent can set —
Settings → Screen Time → Lock Screen Time Settings.

**Dead-man switch.** Once setup is finished, a missing tunnel locks the phone. The lock is
armed from two places, because a takeover usually happens with Netlock closed: the app arms
it on refresh, and `PacketTunnelProvider.stopTunnel` arms it inside the VPN extension, which
is the code iOS is running at the moment another VPN claims the one VPN slot. It is lifted
only when the filter tunnel is verifiably connected — from the app, or from the extension's
`startTunnel` — never merely because a reconnect started, so force-quitting the app is not a
way out. `stopTunnel` shields every app except Netlock and the essentials, marks the lock
as armed, and logs the stop reason (turned off, taken over, and so on). The screen the parent sees is described below. Every app
category is shielded (Netlock itself exempt) until filtering is back, and the app shows a
single "Protection is off" screen with *Reconnect Filter VPN* and a PIN-gated way out. The
lock is applied by Screen Time, so quitting or deleting the app does not lift it; the PIN is
the only in-app way to clear it. Each takeover is also written to a tamper log on the VPN
tab.

**Pause for a tailnet.** `FilterVPNController.pause()` clears the on-demand rule and stops
the tunnel, but keeps the configuration, so resuming needs no new VPN permission prompt. The
model stores the pause in `UserDefaults` (`filterVPNPaused`), and every path that would
normally recover a stopped tunnel (`recoverFilterVPN`, the on-demand re-arm, the canary and
the lockdown check) skips while it is set. The pause is mirrored into the App Group
(`NetlockShared.isPaused`), so `PacketTunnelProvider.stopTunnel` does not arm the
dead-man switch for a deliberate stop. Pausing is PIN-gated because it removes protection;
resuming is not.

**Shared state (`IOS/NetlockShared`).** The app and both extensions used to be unable to tell
each other anything: a takeover at 2am was only visible on the app's next launch, and the
DeviceActivity extension (now idle) could not see what the app had decided. They now share an App Group
container holding an event log, a lockdown marker (when the lock was armed and by which
path) and the essentials list. `PacketTunnelProvider.stopTunnel` writes the marker and the
reason, so *Protection is off* can say "Locked since 02:14".

**Canary check.** Tunnel status is a claim; the canary is evidence. Every minute while the
filter is on, `Services/CanaryCheck.swift` looks up two hosts that Netlock's own blocklist
refuses but Cloudflare for Families does not (`dns.google`, `one.one.one.one`). If they
resolve, lookups are escaping — another VPN, a hard-coded DoH client, a misinstalled
configuration — and the app records it and notifies. The VPN tab shows the result as **Leak
check**: *Confirmed*, *Bypassed* or *Not tested*. macOS DNS caches an answer for its TTL, so a
bypass can take a minute to show; the simulator always reports *Not tested*.

**Notifications.** Local only (`UNUserNotificationCenter`, no server): a takeover, Screen
Time access turned off, and the canary seeing a bypass. This is how a parent learns
filtering stopped while the app was closed.

**Essentials during an outage.** Lockdown shields every app except Netlock and, by default,
Phone, FaceTime and Messages, so an outage can never leave a child unable to call home.
*Keep Phone and Messages usable* on the Screen Time tab turns that exemption off; it is not
PIN-gated, because it only ever makes lockdown stricter.

The resolver is fixed. There is no picker: a filtered resolver that could be swapped for an
unfiltered one would quietly undo the layer, so the app always uses the same one.

## First launch setup

The app opens an ordered wizard on first launch (re-runnable from Settings → **Run Setup
Again**). The order matters:

1. **Safari blocker.** Must be enabled *before* Screen Time. iOS greys out Safari extension
   switches while any app holds Screen Time access, so doing this second can leave the
   toggle stuck until access is revoked and granted again.
2. **Screen Time access.**
3. **Adult content filter** — switched on automatically when the step opens.
4. **Filter VPN** — Netlock installs its tunnel and iOS asks for VPN permission once.
5. **Browsers** — a check step: the adult filter and the filter VPN already cover Chrome
   and the other browsers, so nothing has to be blocked to continue.
6. **Apps to lock.**
7. **Parent PIN**, plus a link for setting the separate Screen Time passcode.
8. **Screen Time passcode.** The parent opens Screen Time in Settings, sets the passcode
   and taps *I Have Set the Passcode*. A passcode a parent already set for this iPhone in
   iCloud Family Sharing counts, so there is nothing more to do. iOS gives an app no way
   to read the passcode, so this step records the parent's confirmation
   (`screenTimePasscodeConfirmed`) and cannot verify it.

VPN apps are not a setup step. Another VPN stops the filter instead of slipping past it, so
the wizard has nothing to check.

## Keyword filter

On by default and with no switch: the built-in words (`NetlockShared.defaultKeywords` on
iOS, `Keywords.defaults` on Android, the same list) cannot be turned off or removed. The
only user choice is to add up to 50 words of their own. A word is one lowercase token of 3
to 30 letters, digits or hyphens.

- **DNS (both apps).** A lookup for a host name that holds a keyword is answered with
  `NXDOMAIN` by the tunnel, in every app. The allowed resolver name still wins over the
  keyword check so the tunnel's own DoH lookups keep working. Built-in words are names
  like `porn`, `sextube` or `nudity`, not short fragments, so ordinary names such as
  `sussex.gov.uk` are not caught.
- **Safari search pages (iOS).** The Safari content blocker gets one rule per word that
  blocks a result page whose URL holds the word on the engines in
  `NetlockShared.searchEngineDomains` (Google, Bing, DuckDuckGo, Yahoo, Yandex, Ecosia,
  Brave, Startpage, Qwant, YouTube, Mojeek).
- **Safari web images (iOS).** One more rule per word blocks image resources whose link
  holds the word. It applies in Safari and SFSafariViewController only, so nothing outside
  the browser is touched.

The Safari rules are not in `blockerList.json`. `ContentBlockerRequestHandler` joins the
bundled domain rules with `NetlockShared.keywordRules()` as text on each reload, so a word
the parent adds is live after `SafariBlockerController.reload()`. The keyword rules are
plain keyword patterns so they stay inside Safari's regex subset (no `{n,m}`, no `|`).

## Parent app and family link

The parent phone uses the same unified app in parent mode (its views live under
`IOS/Netlock/Parent`, and the Android build is the `:parent` module under
`Android/parent`). In parent mode it has no VPN, no Screen Time and no
extensions. It talks to a small Cloudflare Worker (`worker/`) that keeps one
family per parent phone with up to 5 parent phones and 2 children by default. Extra children need owner codes. A parent redeems a code in Settings > Extra children. The owner opens Owner access by tapping the Server row in Settings seven times, then signs in with the owner password and makes one-time
extra-child codes. A parent phone redeems a code in Settings to add 1 to 100
places to its family. Codes never give owner access. Parent tools include
alert filters, a 7-day report, settings backups, extra schedule windows, app
category blocks and request history. Child tools include request templates,
asking for 15 more minutes, a daily screen-time goal, focus mode and a "Your
week" view. The child phone shows a QR code for the link code, and the parent
app can scan it. To move a child to a new phone, claim the new phone's code in
the parent app and pick the old child under "Copy settings from": the settings,
backups, report and app list move over and the old phone is unlinked. Parents
can also open `https://netlock.jcalv.workers.dev/` in a browser to do the same
settings work from a computer. It uses the
same card, tab bar and colour design as the child app.

Setup:

1. The Worker is public and shared by every family at
   `https://netlock.jcalv.workers.dev` by default. Set `FamilyServerURL` in the
   iOS Info.plist or the Android `family_server_url` string to use your own
   deployment. The deploy steps are in `worker/README.md`.
2. On the child iPhone: Netlock -> Settings -> Family link -> Link to a Parent.
   (Android: Netlock -> Settings -> Family link.)
   Tap **Get Link Code**. The phone shows an 8-character code for 10 minutes.
3. On the parent iPhone: open Netlock, set it up as **Parent**, then **Create
   Account** (or **Sign In**). A parent must have an email account before
   adding a child. Then tap **+**, type the code, and tap **Add Child**. Repeat
   for each child; every code adds to the same family.
4. The child phone shows **Linked to <parent name>**. It checks for changes
automatically while the app is open, on each background refresh, and at once
when a push arrives from the family server. When a parent change is applied,
the child phone shows a **Synced with parent** notification and a matching
line in the family link sheet. Without push it still works by polling.
   The parent app code is open source and lives under `IOS/Netlock/Parent`.
5. A parent can sign in to the same account on another phone and see every
   child in the family. To add another parent, open **Settings -> Parent
   phones** and send an invitation to their email. They set up Netlock as
   **Parent** and sign up with that email; after the 6-digit code they join the
   same family as parents. If that email already has an account, they sign in
   with it and join the same family. Pending invitations can be revoked
   from the same card. Email sending needs the Worker secrets `BREVO_API_KEY`
   and `MAIL_FROM` (see `worker/README.md`).
6. The admin email account (`joshuacalvert1@gmail.com` by default, set with the
   Worker variable `OWNER_EMAIL`) gets the Owner console with its normal parent
   sign-in, with no separate owner login. Other accounts still use the owner
   password. A linked family phone from before accounts can tap **Create
   Account** in **Settings -> Parent phones** to add an account to its family.

What the parent app can see and change for each child:

- State: filter on or off, paused, Screen Time access off, PIN set, blocked and
  lookup counts today, leak check, app version, last seen.
- Adult content filter, gambling filter and Safari skin filter.
- Quiet hours (bedtime mode) with start and end times, plus the restriction
  pause, the whole-device daily screen time limit (15–720 minutes), keep Phone
  and Messages usable, allow other VPNs for 1 hour, stop Netlock from being
  deleted and block new app installs.
- Blocked apps: the parent sees the apps installed on the child phone and
  switches on the ones to block. The child phone shares its app list when it
  syncs (iOS 26.4 or later, with Screen Time access), gets the bundle ids back
  and makes the Screen Time tokens itself, because tokens cannot move between
  devices. Apps chosen by a parent stay locked even if the child turns the
  child-side app lock off.
- Blocked sites (up to 50) and allowed sites with an optional end time
  (30 minutes, 1 hour, 1 day, 1 week or always). An allowed site wins over the
  blocklist and the keyword list, in the filter VPN and in the adult filter.
- **Site requests.** The child phone lists blocked sites and a small form in
  **Link to a Parent -> Ask a parent for a site**. The parent phone gets a push
  and sees the request in the child page (and in Alerts). The parent picks
  Allow 30 min, 1 hour, 1 day, 1 week, Always, or Deny. Allowing adds the site
  to the child's allowed list at once and the child phone applies it on the next
  sync or push. Up to 5 open requests per child.
- Rename the child, or unlink it. A child phone cannot end the link by itself:
  **Ask parent to unlink** sends a request, and a parent confirms with **Unlink
  This Child** in the parent app.
- A list of child activity, and a notification when a child phone changes a
  setting, enters a wrong PIN, loses protection, or asks to unlink. A parent
  settings change also appears in the list. The parent app uses push when the
  server has push keys, and background refresh as the fallback.
- **Delete Family Data** in Settings deletes the family, its children, tokens and
  push devices from the server.
- The parent token renews itself when fewer than 30 days are left. **Disconnect
  This Parent Phone** also revokes the token on the server.

Per-app time limits and the child-side lock list are chosen on the child phone.
Parents pick blocked apps from the child's installed-app list instead. On iOS
older than 26.4, or without the app-and-website-usage data access, that list
only holds the browsers Netlock can detect.

Each parent phone has its own token. A parent phone can only see and change
its own children. A child phone can only read and write its own record with its
own `childId` and `secret`, sent in request headers (not in the URL). Parent
tokens and child secrets are stored hashed on the server, and the apps keep them
in the Keychain on iOS. The server address defaults to
`https://netlock.jcalv.workers.dev`; set `FamilyServerURL` in the iOS Info.plist
(or the `family_server_url` string on Android) to point at your own Worker.

### Push setup (APNs and FCM)

Push is optional. Without the secrets the apps compile and poll instead.

- **iOS (APNs).** Enable Push Notifications on the `com.joshc.Netlock` and
  `com.joshc.Netlock.Parent` App IDs. Create an APNs `.p8` key in the Apple
  developer account. Set these Worker secrets (see `worker/README.md`):
  `APNS_KEY_P8`, `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_TOPIC_PARENT`,
  `APNS_TOPIC_CHILD`, and `APNS_ENV=sandbox` for debug builds. Apple can limit a
  key to sandbox or production only. If the main key fails in sandbox with
  `BadEnvironmentKeyInToken`, create a key with Sandbox & Production (or
  Sandbox) scope and set `APNS_KEY_P8_SANDBOX` and `APNS_KEY_ID_SANDBOX`. Both
  apps already have the `aps-environment` entitlement. The apps register their
  device token with the Worker; no Firebase SDK is needed on iOS.
- **Android (FCM).** Create a Firebase project, add both Android apps
  (`com.joshc.netlock` and `com.joshc.netlock.parent`), put
  `google-services.json` in `Android/app/` and `Android/parent/`, and set the
  Worker secret `FCM_SERVICE_ACCOUNT` to the service account JSON. The Gradle
  google-services plugin only runs when `google-services.json` is present, so a
  build without it still works.
- Wrangler example: `wrangler secret put APNS_KEY_P8` and so on. Do not commit
  any key or `google-services.json` to git.

The child can ask to unlink from the same Settings section (PIN-gated when a
PIN is set); a parent confirms the unlink in the parent app. The filter keeps
working with the last settings when the server is unreachable. The Worker stores
link data, settings, the small status record, the newest 20 child events and the
newest 20 site requests only; it never stores browsing history.

## Parent PIN

Settings → gear → **Set a Parent PIN**. The PIN is stored only as a salted, slow hash
(100,000 rounds of SHA-256 on iOS, PBKDF2-SHA256 on Android) in the keychain, and five
wrong attempts lock entry for a minute. The authenticator recovery secret is also kept
in the keychain on iOS; older plain-text values are moved there on first read. Once set, it is required to:

- turn the adult filter off
- unlock apps, or change which apps are locked
- allow other browsers, or change which browsers are blocked
- allow Netlock to be deleted
- remove the filter VPN, or pause it for another VPN
- change or turn off the PIN itself

Turning protection **on** never asks for the PIN.

## Settings paths

iOS has no supported deep link into Settings, and the private `prefs:root=` routes do not
resolve reliably from a third-party app, so opening one fell through to
`openSettingsURLString` and landed on Netlock's own page — close enough to look like a bug.
Each destination lists its routes in order (`Services/SystemSettings.swift`) and stops at the
first one that opens. VPN deliberately uses the `prefs:root=General&path=…` spellings
for the device-management panes, because the `settings-navigation:` identifiers for those
panes are guesses that land on the wrong screen; the `settings-navigation:` General root is
only the last resort. If none open, the row does nothing — the path below stays on screen to
follow by hand:

- **VPN:** Settings → General → VPN & Device Management → VPN
- **Screen Time passcode:** Settings → Screen Time → Lock Screen Time Settings

Deletion and install restrictions are no longer pointed at in Settings: Netlock applies
`denyAppRemoval` and `denyAppInstallation` itself, so both live as switches on the Screen
Time tab under *This app*.

The one exception is Safari extensions: on iOS 26.2+ Apple's
`SFSafariSettings.openExtensionsSettings(forIdentifiers:)` opens the pane directly, so the
Safari tab keeps a button there and shows the path on older releases.

## Updating the blocklist

```bash
python3 Scripts/make_blocklist.py
```

This pulls the StevenBlack porn list, the StevenBlack gambling list and the
phishing.army feed and writes:

- `IOS/NetlockSafari/blockerList.json` — every adult and threat domain, grouped 40 per
  rule (3,500 rules, ~3.4 MB), for the Safari extension.
- `IOS/NetlockSafari/gamblingList.json` — the gambling domains as Safari rules (500
  rules). The Safari extension adds them only while the Gambling filter is on.
- `IOS/NetlockVPN/blocklist.txt` — a smaller plain list (60k adult + 25k threat domains,
  picked by hash so the slice isn't the start of the alphabet, plus the public DoH hosts,
  ~1.7 MB) that the tunnel holds in memory and answers itself.
- `IOS/NetlockVPN/gambling.txt` and `Android/app/src/main/assets/gambling.txt` — 20k
  gambling domains, used while the Gambling filter is on.

Rebuild the app to pick either one up.

Safari limits a blocker to ~150,000 rules and silently drops rules it cannot compile, so
the generator stays well under that. Feeds are cached in `Scripts/lists/` and are not
committed.

## Regenerating the app icon

```bash
swift Scripts/make_icon.swift IOS/Netlock/Assets.xcassets/AppIcon.appiconset
```

Draws the shield-and-padlock mark with CoreGraphics and writes the three appearances the
catalog expects: `AppIcon.png`, `AppIcon-Dark.png`, `AppIcon-Tinted.png` (all 1024×1024,
opaque, no alpha). Colours live at the bottom of the script.

## Known limits

- A normal app cannot filter arbitrary HTTPS traffic on an adult's own iPhone; Apple
  reserves content filters for supervised devices. On a child's device with Screen Time
  authorization, this app can enforce much more.
- **Apps cannot be made undeletable.** Screen Time shields stop a selected app from opening,
  but iOS only lets an app protect *itself* from removal (`denyAppRemoval`). Netlock applies
  that to itself automatically the moment Screen Time access is granted — no switch to find
  and flip — and turning it off requires the parent PIN. No App Store app can mark Chrome or
  any other third-party app as non-removable.
- **Screen Time access can be revoked, and the passcode cannot be set by an app.** There
  is no public API to create or change the Screen Time passcode, so Netlock links to the
  pane and warns when access disappears. Its own PIN cannot stop someone changing Screen
  Time settings from Settings.
- **Safari extension switches are greyed out while any app holds Screen Time access**
  (confirmed on iOS 27). To change them, revoke Netlock's Screen Time access, toggle the
  extension, then grant access again. This is why setup enables Safari first.
- **Full app detection needs the iOS 26.4 data-access entitlement.**
  `FamilyActivityData.installedApplications` lists what is installed, but only with
  *Family Controls App and Website Usage*
  (`com.apple.developer.family-controls.app-and-website-usage`) and
  `.approvedWithDataAccess`. On earlier releases, or without that entitlement, Netlock
  falls back to URL-scheme probes of the 14 browsers declared in
  `LSApplicationQueriesSchemes`, and a browser outside that list cannot be found. Safari
  cannot be forced as the default browser by an app.
- **VPN apps are allowed; another VPN stops the filter.** iOS gives an app no way to stop a
  VPN connecting, so Netlock does not pretend otherwise. It detects a connected VPN (a tunnel
  interface in the system proxy settings), reports the DNS layer as bypassed, reconnects its
  own tunnel, and blocks new installs with `denyAppInstallation` (*Block new app installs* on
  the Screen Time tab). While another VPN holds the slot, `stopTunnel` arms the dead-man switch,
  so the phone locks instead of browsing unfiltered. A parent who wants a tailnet pauses the
  filter, which is the supported way to hand the slot over.
- **The filter VPN cannot be made unremovable.** iOS lets a user remove a VPN
  configuration, or switch to another VPN app, at any time; only supervision/MDM can stop
  that. The tunnel is on-demand, so it comes back by itself, and Netlock re-asserts it on
  the next refresh — but it cannot force another VPN off. The pause on the VPN tab is the
  deliberate version of the same handover, and it needs the parent PIN.
- **Only system DNS is filtered.** Apps that hard-code their own DoH/DoT server by IP
  address, or that tunnel their traffic, are out of reach. DoH and DoT hostnames are
  blocked, but an address in the app itself needs a full tunnel. A VPN app that takes the
  slot stops the filter, and the lock follows.
- **Keyword filtering has limits.** The DNS part blocks host names, not page content. The
  search-page and web-image rules are Safari content-blocker rules, so they apply in
  Safari only: other iOS browsers do not load Safari content blockers (they are still
  covered by the adult web filter and the DNS filter), and Android has no content blocker
  (the Android app says so on screen). Web images are matched by keyword in the link, not
  by what the picture shows: an image on an allowed site with an innocent file name cannot
  be judged by a content blocker. A search whose URL does not hold the word after the
  search engine's redirect is not matched either.
- **The Screen Time passcode cannot be checked by an app.** Setup records the parent's
  confirmation that it is set; the app cannot read the passcode or see whether it was
  removed later.
- **A packet tunnel needs the Network Extension entitlement.** Building for a device needs
  the capability enabled on the App ID; App Store distribution needs Apple's approval.
