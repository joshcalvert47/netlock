#!/usr/bin/env python3
"""Build the Safari content blocker list bundled in NetlockSafari.

Sources are fetched once and cached in Scripts/lists/ (git-ignored). Domains are
validated, deduplicated, and grouped so the compiled rule count stays small.
Safari caps a blocker at ~150,000 rules and silently drops rules it cannot
compile, and very large JSON payloads are known to crash the blocker service.

Usage:
    python3 Scripts/make_blocklist.py
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / "Scripts" / "lists"
OUTPUT = ROOT / "IOS" / "NetlockSafari" / "blockerList.json"
# The filter VPN answers these names itself, so it ships a plain list instead of
# Safari rules. It is deliberately smaller than the blocker: the tunnel holds it
# in memory while it runs, and untested names still go to the filtered resolver.
TUNNEL_OUTPUT = ROOT / "IOS" / "NetlockVPN" / "blocklist.txt"
ANDROID_TUNNEL_OUTPUT = ROOT / "Android" / "app" / "src" / "main" / "assets" / "blocklist.txt"
TUNNEL_ADULT_BUDGET = 60_000
TUNNEL_THREAT_BUDGET = 25_000
# Gambling lives in its own list so the parent can switch it on or off.
GAMBLING_TUNNEL_OUTPUT = ROOT / "IOS" / "NetlockVPN" / "gambling.txt"
ANDROID_GAMBLING_OUTPUT = ROOT / "Android" / "app" / "src" / "main" / "assets" / "gambling.txt"
SAFARI_GAMBLING_OUTPUT = ROOT / "IOS" / "NetlockSafari" / "gamblingList.json"
TUNNEL_GAMBLING_BUDGET = 20_000

# Public encrypted-DNS resolvers. An app that hard-codes one of these hostnames
# would otherwise resolve it through the tunnel and then talk DoH/DoT straight
# past the filter. (A hard-coded IP address still gets through; that needs a
# full tunnel, not a DNS one.)
#
# `DomainFilter.bypassDomains` in the extension ships the same hosts in code, so
# an older list cannot reopen the hole. Keep the two in step.
DOH_DOMAINS = {
    "dns.google",
    "dns.google.com",
    "dns64.dns.google",
    "cloudflare-dns.com",
    "mozilla.cloudflare-dns.com",
    "one.one.one.one",
    "1dot1dot1dot1.cloudflare-dns.com",
    "doh.opendns.com",
    "dns.quad9.net",
    "dns9.quad9.net",
    "doh.quad9.net",
    "doh.cleanbrowsing.org",
    "dns.cleanbrowsing.org",
    "dns.adguard-dns.com",
    "dns.adguard.com",
    "doh.adguard-dns.com",
    "doh.libredns.gr",
    "dns.nextdns.io",
    "doh.nextdns.io",
    "doh.mullvad.net",
    "dns.mullvad.net",
    "doh.controld.com",
    "dns.controld.com",
    "doh.dns.sb",
    "doh.applied-privacy.net",
    "doh.ffmuc.net",
    "doh.digitale-gesellschaft.ch",
    "dnsforge.de",
    "doh.dnsforge.de",
    "dns.alidns.com",
    "doh.alidns.com",
    "doh.pub",
    "dot.pub",
    "doh.360.cn",
    "doh.bunny.net",
    "dns0.eu",
    "zero.dns0.eu",
    "public.dns.iij.jp",
}

ADULT_URL = "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn/hosts"
GAMBLING_URL = "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/gambling/hosts"
THREAT_URL = "https://phishing.army/download/phishing_army_blocklist_extended.txt"

# Used when the gambling feed cannot be fetched. Well-known betting, casino and
# lottery sites. The live feed adds many more.
FALLBACK_GAMBLING = [
    "1xbet.com",
    "888casino.com",
    "888poker.com",
    "bet365.com",
    "betfair.com",
    "betmgm.com",
    "betway.com",
    "bovada.lv",
    "bwin.com",
    "casumo.com",
    "draftkings.com",
    "fanduel.com",
    "jackpotjoy.com",
    "ladbrokes.com",
    "leovegas.com",
    "paddypower.com",
    "partypoker.com",
    "pokerstars.com",
    "skybet.com",
    "unibet.com",
    "williamhill.com",
    "winamax.com",
]

# Kept deliberately small and unambiguous: providers' documented test hosts.
FALLBACK_THREAT = [
    "malware.testcategory.com",
    "nudity.testcategory.com",
    "malware.wicar.org",
]

# Apple recommends staying well under 150k rules; total domain patterns are what
# matter for compile time, so budget the two categories separately.
ADULT_BUDGET = 100_000
THREAT_BUDGET = 40_000
GAMBLING_BUDGET = 25_000

DOMAINS_PER_RULE = 40

DOMAIN_RE = re.compile(
    r"^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"
)

ALLOW = {
    "localhost",
    "localhost.localdomain",
    "local",
    "broadcasthost",
    "ip6-localhost",
    "ip6-loopback",
    "example.com",
    "example.org",
    "example.net",
    "apple.com",
    "icloud.com",
    "microsoft.com",
    "google.com",
}

SKIP_SUFFIXES = (".local", ".arpa", ".invalid", ".test", ".localhost")

# Legitimate app and service hosts that the feeds also list as ads or telemetry.
# Blocking them breaks apps such as YouTube Music and Spotify, for example when
# the app fails playback after an ad lookup fails. The bundled list drops them.
# A parent can still block one of these sites on purpose with a custom site or
# word. Keep this list in step with DNS_SAFE_DOMAINS in worker/src/index.js.
SAFE_DOMAINS = {
    "2mdn.net",
    "app-measurement.com",
    "crashlytics.com",
    "crashlyticsreports-pa.googleapis.com",
    "doubleclick.net",
    "firebaselogging-pa.googleapis.com",
    "firebaselogging.googleapis.com",
    "google-analytics.com",
    "google.com",
    "googleadservices.com",
    "googlesyndication.com",
    "googletagmanager.com",
    "googletagservices.com",
    "googleusercontent.com",
    "gstatic.com",
    "gvt1.com",
    "gvt2.com",
    "youtube-nocookie.com",
    "youtube.googleapis.com",
    "youtube.com",
    "youtubei.googleapis.com",
    "youtubekids.com",
    "youtu.be",
    "ytimg.com",
    "ggpht.com",
    "googlevideo.com",
    "pscdn.co",
    "scdn.co",
    "spoti.fi",
    "spotify.com",
    "spotifycdn.com",
    "spotifycdn.net",
    "netflix.com",
    "nflxext.com",
    "nflximg.net",
    "nflxvideo.net",
    "cdninstagram.com",
    "facebook.com",
    "fbcdn.net",
    "fbsbx.com",
    "instagram.com",
    "messenger.com",
    "whatsapp.com",
    "whatsapp.net",
    "byteoversea.com",
    "ibytedtos.com",
    "tiktok.com",
    "tiktokcdn.com",
    "tiktokv.com",
    "snap.com",
    "snapchat.com",
    "sc-cdn.net",
    "twimg.com",
    "twitter.com",
    "x.com",
    "discord.com",
    "discord.gg",
    "discordapp.com",
    "discordcdn.com",
    "telegram.me",
    "telegram.org",
    "t.me",
    "linkedin.com",
    "licdn.com",
    "pinimg.com",
    "pinterest.com",
    "zoom.us",
    "soundcloud.com",
    "sndcdn.com",
    "ttvnw.net",
    "twitch.tv",
    "amazon.com",
    "media-amazon.com",
    "ssl-images-amazon.com",
    "aaplimg.com",
    "apple.com",
    "icloud.com",
    "mzstatic.com",
    "live.com",
    "microsoft.com",
    "microsoftonline.com",
    "office.com",
}


def is_safe(host: str) -> bool:
    return any(host == domain or host.endswith("." + domain) for domain in SAFE_DOMAINS)


def fetch(url: str, name: str) -> str:
    CACHE.mkdir(parents=True, exist_ok=True)
    cached = CACHE / name
    if cached.exists() and cached.stat().st_size > 1024:
        return cached.read_text(errors="ignore")
    print(f"fetching {url}")
    request = urllib.request.Request(url, headers={"User-Agent": "Netlock-blocklist/1.0"})
    with urllib.request.urlopen(request, timeout=90) as response:
        body = response.read().decode("utf-8", errors="ignore")
    cached.write_text(body)
    return body


def clean_host(raw: str) -> str | None:
    host = raw.lower().strip().rstrip(".")
    # Hosts feeds sometimes carry entries that already include the sink address.
    for prefix in ("0.0.0.0.", "127.0.0.1.", "::1."):
        if host.startswith(prefix):
            host = host[len(prefix) :]
    if host in ALLOW:
        return None
    if host.endswith(SKIP_SUFFIXES):
        return None
    if not DOMAIN_RE.match(host):
        return None
    # Reject IPv4 literals that slipped through the regex.
    if all(part.isdigit() for part in host.split(".")):
        return None
    return host


def parse_hosts(text: str) -> set[str]:
    domains: set[str] = set()
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) < 2:
            continue
        if parts[0] not in {"0.0.0.0", "127.0.0.1", "::1"}:
            continue
        host = clean_host(parts[1])
        if host:
            domains.add(host)
    return domains


def parse_plain(text: str) -> set[str]:
    """For feeds that list one domain per line without a sink address."""
    domains: set[str] = set()
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        host = clean_host(line.split()[-1])
        if host:
            domains.add(host)
    return domains


def sample(domains: set[str], budget: int) -> set[str]:
    """A deterministic, alphabetically unbiased slice of a larger feed.

    Taking the first N sorted names would block only the beginning of the
    alphabet; hashing first spreads the selection over the whole list.
    """
    if len(domains) <= budget:
        return domains
    ordered = sorted(domains, key=lambda d: hashlib.sha256(d.encode()).hexdigest())
    return set(ordered[:budget])


def write_tunnel_list(adult: set[str], threat: set[str]) -> None:
    sampled = sample(adult, TUNNEL_ADULT_BUDGET) | sample(threat, TUNNEL_THREAT_BUDGET)
    domains = sorted({d for d in sampled if not is_safe(d)} | DOH_DOMAINS)
    TUNNEL_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    TUNNEL_OUTPUT.write_text("\n".join(domains) + "\n")
    size = TUNNEL_OUTPUT.stat().st_size
    print(
        f"tunnel domains={len(domains)} size={size / 1024:.0f}KB "
        f"-> {TUNNEL_OUTPUT.relative_to(ROOT)}"
    )
    if not ANDROID_TUNNEL_OUTPUT.exists() or ANDROID_TUNNEL_OUTPUT.read_text() == "":
        ANDROID_TUNNEL_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        ANDROID_TUNNEL_OUTPUT.write_text("\n".join(domains) + "\n")


def write_gambling_list(gambling: set[str]) -> None:
    domains = sorted({d for d in sample(gambling, TUNNEL_GAMBLING_BUDGET) if not is_safe(d)})
    text = "\n".join(domains) + "\n"
    for path in (GAMBLING_TUNNEL_OUTPUT, ANDROID_GAMBLING_OUTPUT):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    rules = rules_for(set(domains))
    SAFARI_GAMBLING_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    SAFARI_GAMBLING_OUTPUT.write_text(json.dumps(rules, separators=(",", ":")) + "\n")
    print(
        f"gambling domains={len(domains)} rules={len(rules)} "
        f"-> {GAMBLING_TUNNEL_OUTPUT.relative_to(ROOT)} and Android assets"
    )


def rules_for(domains: set[str]) -> list[dict]:
    ordered = sorted(domains)
    rules: list[dict] = []
    for start in range(0, len(ordered), DOMAINS_PER_RULE):
        chunk = ordered[start : start + DOMAINS_PER_RULE]
        # "*domain" covers the domain and every subdomain, so one pattern each
        # is enough. Duplicating patterns would double the JSON for no coverage.
        patterns = [f"*{domain}" for domain in chunk]
        rules.append(
            {
                "trigger": {"url-filter": ".*", "if-domain": patterns},
                "action": {"type": "block"},
            }
        )
    return rules


def main() -> int:
    adult: set[str] = set()
    threat: set[str] = set()

    try:
        adult = parse_hosts(fetch(ADULT_URL, "porn.hosts"))
    except Exception as error:  # noqa: BLE001 - feed availability varies
        print(f"warning: adult feed unavailable ({error})", file=sys.stderr)

    try:
        raw = fetch(THREAT_URL, "phishing.hosts")
        threat = parse_hosts(raw)
        if not threat:
            threat = parse_plain(raw)
    except Exception as error:  # noqa: BLE001
        print(f"warning: threat feed unavailable ({error}); using fallback", file=sys.stderr)
        threat = set(FALLBACK_THREAT)

    gambling: set[str] = set()
    try:
        gambling = parse_hosts(fetch(GAMBLING_URL, "gambling.hosts"))
    except Exception as error:  # noqa: BLE001 - feed availability varies
        print(f"warning: gambling feed unavailable ({error}); using fallback", file=sys.stderr)
    if len(gambling) < 100:
        gambling |= set(FALLBACK_GAMBLING)

    if not adult:
        print("error: no adult domains parsed, refusing to ship an empty list", file=sys.stderr)
        return 1

    adult = set(sorted(adult)[:ADULT_BUDGET])
    threat = set(sorted(threat - adult)[:THREAT_BUDGET])
    gambling = set(sorted(gambling - adult - threat)[:GAMBLING_BUDGET])
    combined = {d for d in adult | threat if not is_safe(d)}

    write_tunnel_list(adult, threat)
    write_gambling_list(gambling)

    rules = rules_for(combined)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(rules, separators=(",", ":")) + "\n")

    size = OUTPUT.stat().st_size
    print(
        f"adult={len(adult)} threat={len(threat)} unique={len(combined)} "
        f"rules={len(rules)} size={size / 1024:.0f}KB -> {OUTPUT.relative_to(ROOT)}"
    )
    if len(rules) > 150_000:
        print("error: over Safari's 150k rule ceiling", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
