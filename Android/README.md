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
| CNAME-cloaking check | Works |
| Leak check (canary) | Works |
| Pause for a tailnet | Works (Stop, then start the other VPN) |
| Restart after reboot | Works (`BootReceiver`) |
| Takeover by another VPN | Detected; notification only |
| Usage counters | Works in memory |

## What Android cannot do without Device Owner

| iOS feature | Android equivalent |
|---|---|
| Screen Time app shields | None for third-party apps. `setPackagesSuspended` needs Device Owner. |
| Browser blocking, Safari-only | None. Others need Accessibility or Device Owner. |
| Adult web filter for all browsers | None system-wide. The DNS filter covers known domains. |
| Deny installs / protect from uninstall | Device Owner only. |
| Lock the phone when the tunnel drops | Device Owner (`setLockTaskPackages`) or Accessibility. |
| Parent PIN gate | Not needed for the filter. Adding a PIN would only guard this app's own UI. |

The app states these limits on screen instead of pretending they are enforced.

## Design

- `vpn/FilterVpnService` builds the tunnel and routes only `10.111.222.2/32`
  into it, so every other packet keeps its normal path.
- `vpn/DnsProxy` reads DNS datagrams, answers blocked names with `NXDOMAIN`, and
  forwards the rest to `dns/DohClient`.
- `dns/DomainFilter` suffix-matches the bundled list plus the parent's sites, and
  always allows the resolver's own hostname.
- `dns/Dns` parses the wire format and walks CNAME chains.
- `vm/MainViewModel` and `ui/` draw the dashboard, filter, sites and limits
  screens.
