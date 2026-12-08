# Netlock

On-device protection for iPhone: Screen Time adult filtering, encrypted DNS, and a
Safari content blocker. No account, no backend, no analytics.

## Requirements

- Xcode 27+, iOS 18+ deployment target
- A paid Apple Developer team for device builds (the app needs two capabilities)
- For the Screen Time layer: an iCloud account (`.individual`) or a child in an iCloud
  family (`.child`)

## First run

1. Open `IOS/Netlock.xcodeproj`, select the **Netlock** target → Signing & Capabilities,
   choose your team, and change the bundle identifier from `com.joshc.Netlock` to your own.
   Do the same for **NetlockSafari** (`com.joshc.Netlock.SafariBlocker`), keeping the
   extension's identifier prefixed by the app's.
2. In the developer portal, enable these on both App IDs:
   - **Family Controls** (`com.apple.developer.family-controls`)
   - **Network Extensions → DNS Settings** (`dns-settings`)
   Family Controls works for development immediately; App Store distribution needs a
   separate entitlement request from Apple.
3. Run on a device. The simulator cannot authorize Screen Time or install DNS settings.

If you change the bundle identifiers, update `SafariBlockerController.identifier` in
`IOS/Netlock/Services/SafariBlockerController.swift` to match the extension.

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
| Screen Time | App locks, browser locks, VPN locks, app removal | `ManagedSettings` shields |
| DNS | Encrypted DNS | `NEDNSSettingsManager` → Cloudflare for Families (needs Screen Time access) |
| Safari | Content blocker, adult web filter | Bundled rule list in a Safari extension, plus the `ManagedSettings` web filter |

The Screen Time tab lists the browsers and VPN apps it can find on the iPhone (Chrome,
Firefox, Edge, Brave, DuckDuckGo and the rest of `AppDetector.browsers`, plus NordVPN,
ExpressVPN, WireGuard and the rest of `AppDetector.vpns`) and refuses to report "Only
Safari" as complete until each browser is blocked. **Block all** shields the whole list in
one step. The detected bundle IDs are stored beside the system picker's selection, because
tokens read back out of a stored `FamilyActivitySelection` don't compare equal to freshly
made ones — which is why the old button appeared to do nothing.

The Protection tab has a reload button (and pull to refresh); nothing is cached, so it
always shows the state the system reports.

The DNS resolver is fixed to Cloudflare for Families (`DoHProvider.standard`). There is no
picker: a filtered resolver that could be swapped for an unfiltered one would quietly undo
the layer, so the app always installs the same one.

## First launch setup

The app opens an ordered wizard on first launch (re-runnable from Settings → **Run Setup
Again**). The order matters:

1. **Safari blocker.** Must be enabled *before* Screen Time. iOS greys out Safari extension
   switches while any app holds Screen Time access, so doing this second can leave the
   toggle stuck until access is revoked and granted again.
2. **Screen Time access.**
3. **Adult content filter** — switched on automatically when the step opens.
4. **Encrypted DNS** — requires Screen Time access, enforced in the app and the UI.
5. **Chrome and other browsers** — the wizard will not continue until at least one browser
   is selected and **Only Safari** is on.
6. **VPN apps** — selected apps are blocked automatically whenever Screen Time access is
   granted, and released if the selection is emptied or access is revoked.
7. **Apps to lock.**
8. **Parent PIN**, plus a link for setting the separate Screen Time passcode.

## Parent PIN

Settings → gear → **Set a Parent PIN**. The PIN is stored only as a salted SHA-256 hash in
the keychain, and five wrong attempts lock entry for a minute. Once set, it is required to:

- turn the adult filter off
- unlock apps, or change which apps are locked
- allow other browsers, or change which browsers are blocked
- allow Netlock to be deleted
- remove the DNS profile
- change or turn off the PIN itself

Turning protection **on** never asks for the PIN.

## Settings paths

iOS has no supported deep link into Settings, and the private `prefs:root=` routes do not
resolve reliably from a third-party app, so opening one fell through to
`openSettingsURLString` and landed on Netlock's own page — close enough to look like a bug.
Each destination lists its routes in order (`Services/SystemSettings.swift`) and stops at the
first one that opens. DNS and VPN deliberately use the `prefs:root=General&path=…` spellings
for the device-management panes, because the `settings-navigation:` identifiers for those
panes are guesses that land on the wrong screen; the `settings-navigation:` General root is
only the last resort. If none open, the row does nothing — the path below stays on screen to
follow by hand:

- **DNS:** Settings → General → VPN & Device Management → DNS
- **VPN:** Settings → General → VPN & Device Management → VPN
- **Screen Time passcode:** Settings → Screen Time → Lock Screen Time Settings
- **Install restrictions:** Settings → Screen Time → Content & Privacy Restrictions →
  iTunes & App Store Purchases → Installing Apps → Don't Allow
- **Safari extension:** Settings → Apps → Safari → Extensions → Netlock

The one exception is Safari extensions: on iOS 26.2+ Apple's
`SFSafariSettings.openExtensionsSettings(forIdentifiers:)` opens the pane directly, so the
Safari tab keeps a button there and shows the path on older releases.

## Updating the blocklist

```bash
python3 Scripts/make_blocklist.py
```

This pulls the StevenBlack porn list and the phishing.army feed, caps them at 100k / 40k
domains, groups 40 domains per rule (3,500 rules, ~3.4 MB), and rewrites
`IOS/NetlockSafari/blockerList.json`. Rebuild the app to pick it up.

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
  but iOS only lets an app protect *itself* from removal (`denyAppRemoval`), which is the
  "Prevent Netlock from being deleted" switch. No App Store app can mark Chrome or any
  other third-party app as non-removable.
- **Screen Time access can be revoked, and the passcode cannot be set by an app.** There
  is no public API to create or change the Screen Time passcode, so Netlock links to the
  pane and warns when access disappears. Its own PIN cannot stop someone changing Screen
  Time settings from Settings.
- **Safari extension switches are greyed out while any app holds Screen Time access**
  (confirmed on iOS 27). To change them, revoke Netlock's Screen Time access, toggle the
  extension, then grant access again. This is why setup enables Safari first.
- **App detection is a known list, not an API.** iOS publishes no list of installed apps,
  so Netlock queries the URL schemes of 14 non-Safari browsers and 18 VPN apps
  (declared under `LSApplicationQueriesSchemes` in `Info.plist`) and resolves the ones it
  finds to shield tokens with `Application(bundleIdentifier:)`. Every detected browser and
  VPN app must be blocked before setup continues; anything missing from
  `AppDetector.catalogue` still has to be picked by hand. If a vendor changes its bundle
  identifier, the app still detects it but iOS returns no token — the block-all action
  names the app it could not resolve instead of failing silently. Safari cannot be forced
  as the default browser by an app.
- **VPNs cannot be blocked outright, but new ones can be prevented.** iOS gives an app no
  way to stop a VPN connecting or to remove a VPN configuration — that needs supervision or
  MDM. Netlock does everything that is possible without either: it shields the VPN apps
  a parent selects for as long as Screen Time access is granted, detects a connected VPN (a
  tunnel interface in the system proxy settings) and reports the DNS layer as bypassed on
  the dashboard, DNS and VPN screens, and links to Screen Time → Content & Privacy
  Restrictions → iTunes & App Store Purchases, where **Installing Apps → Don't Allow** stops
  any new VPN app being added.
- The DNS configuration must be switched on in Settings → General → VPN & Device Management
  → DNS.
