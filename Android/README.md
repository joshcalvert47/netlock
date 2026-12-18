# Netlock for Android

The filter from the iOS app, rebuilt on Android's `VpnService`. It takes DNS from
every app, answers blocked names itself, and resolves the rest over DoH to
Cloudflare for Families. No account, no server, nothing leaves the phone except
the DNS queries the resolver needs.

## Build

1. Open `Android/` in Android Studio. It offers to download Gradle 8.9 and the
   SDK; accept.
2. Run on a phone or emulator with **API 26 or newer**.
3. On first launch, tap **Turn on filter VPN** and accept Android's VPN request.

Modules:

- `:app` is the child phone app (Netlock).
- `:parent` is the parent phone app (Netlock Parent, package
  `com.joshc.netlock.parent`).

Build both from the `Android/` folder:

```
gradle :app:assembleDebug :parent:assembleDebug
```

The Gradle wrapper JAR is not committed. Android Studio supplies it. From a
terminal with Gradle installed, run `gradle wrapper` once in `Android/`, then
`./gradlew assembleDebug`.

## What works

| Feature | State |
|---|---|
| DNS filter for every app | Works (`FilterVpnService`) |
| Bundled blocklist (85k names) | Works, same file as iOS |
| Extra blocked sites (50) | Works |
| DoH to Cloudflare for Families | Works, plain-DNS retry |
| Public DoH/DoT endpoints blocked by name | Works |
| App store pass-through (Google Play, Apple App Store hosts) | Always allowed, so the filter never blocks app installs |
| CNAME-cloaking check | Works |
| Leak check (canary) | Works |
| Pause for a tailnet | Works (Stop, then start the other VPN) |
| Restart after reboot | Works (`BootReceiver`) |
| Takeover by another VPN | Detected; notification only |
| Usage counters | Works in memory |
| Parent PIN on stop, pause and site removal | Works (salted hash, 5-try lockout) |
| Authenticator recovery for a forgotten PIN | Works (TOTP, Google Authenticator or Authy) |
| Log of filter and PIN events | Works, on this phone only |
| Dark theme | Follows the system setting |
| IPv6 DNS | Works: the tunnel has an IPv6 resolver too |
| German language | Works; more languages are one file each |
| App locks | Works with the App lock service (Accessibility) or Device Owner. Android can turn the service off after an app update; Netlock then shows a prompt and a notification to turn it on again. |
| Device Owner mode | Adds uninstall block and always-on. Works with one adb command after removing accounts. See [DEVICE_OWNER.md](DEVICE_OWNER.md) |
| Family link (parent phone) | Works with Netlock Parent (`:parent`). The child phone gets a code under Family Link, and the parent claims it. The server is `https://netlock.jcalv.workers.dev`. |
| Parent settings on Android | Works: adult filter, blocked and allowed sites, blocked apps, quiet hours, daily limit, pause, uninstall block, install block (last two need Device Owner), other VPN. |

## What Android cannot do without Device Owner

| iOS feature | Android equivalent |
|---|---|
| Screen Time app shields | None for third-party apps. `setPackagesSuspended` needs Device Owner. |
| Browser blocking, Safari-only | None. Others need Accessibility or Device Owner. |
| Skin masking in images | Not available. Intercepting HTTPS breaks apps that do not trust the proxy certificate. |
| Adult web filter for all browsers | None system-wide. The DNS filter covers known domains. |
| Deny installs / protect from uninstall | Device Owner only. |
| Lock the phone when the tunnel drops | Device Owner (`setLockTaskPackages`) or Accessibility. |

The parent PIN guards this app's own controls (turn off, pause, remove a blocked
site). It cannot stop a child from changing Android's VPN settings, because
that screen belongs to the system. On a managed phone, Device Owner mode covers
app locks, the uninstall block and always-on VPN; see [DEVICE_OWNER.md](DEVICE_OWNER.md).

The app states these limits on screen instead of pretending they are enforced.

## Design

- `vpn/FilterVpnService` builds the tunnel and routes only `10.111.222.2/32`
  into it, so every other packet keeps its normal path.
- `vpn/DnsProxy` reads DNS datagrams, answers blocked names with `NXDOMAIN`, and
  forwards the rest to `dns/DohClient`.
- `dns/DomainFilter` suffix-matches the bundled list plus the parent's sites, and
  always allows the resolver's own hostname.
- `dns/Dns` parses the wire format and walks CNAME chains.
- `data/PinStore` keeps a salted SHA-256 hash of the parent PIN, with a lockout
  that grows from 1 minute to 1 hour.
- `data/EventLog` keeps the last 50 events as JSON in the app's preferences.
- `data/Totp` makes and checks RFC 6238 codes, so a parent can clear a forgotten
  PIN from an authenticator app.
- `data/Schedule` holds the old quiet-hours setting; the setting is no longer shown in the UI; `vpn/ScheduleReceiver` arms an alarm for the
  next open or close and pauses only for the window it started.
- `admin/AdminManager` holds the Device Owner calls. Each one is a no-op when the
  app is not the owner.
- Screen text lives in `res/values/strings.xml`, with German in `values-de`.
- `vm/MainViewModel` and `ui/` draw the dashboard, filter, sites, PIN, log and
  limits screens.
