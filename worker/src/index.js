// Netlock family link API. Stores only link data and settings, never browsing history.
// Bind a KV namespace named NETLOCK in wrangler.toml.
//
// One family has up to 5 parent phones and a base cap of 2 children. The owner
// can make one-time extra-child codes. A parent phone redeems a code to add
// places to its family. Owner data and credits live in D1 (ADMIN_DB) so a code
// cannot be redeemed twice at the same moment. Family data stays in KV, split
// across small keys so that a child phone writing status never overwrites
// settings a parent phone is writing.
//
// Push (optional): set these Worker secrets to turn on remote push.
//   APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC_PARENT, APNS_TOPIC_CHILD,
//   APNS_ENV ("sandbox" for debug builds)
//   FCM_SERVICE_ACCOUNT (the whole service account JSON as one string)
// Without them the apps still work and fall back to polling.

const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const CODE_LIFE_MS = 10 * 60 * 1000;
const TOKEN_LIFE_MS = 400 * 24 * 60 * 60 * 1000;
const TOKEN_RENEW_BEFORE_MS = 30 * 24 * 60 * 60 * 1000;
const UNCLAIMED_LIFE_SECONDS = 24 * 60 * 60;
const MAX_CHILDREN = 2;
const MAX_EXTRA_PER_CODE = 100;
const MAX_EXTRA_TOTAL = 500;
const MAX_PARENTS = 5;
const EXTRA_CODE_LENGTH = 16;
const EXTRA_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const EXTRA_CODE_DAYS_DEFAULT = 30;
const EXTRA_CODE_DAYS_MAX = 180;
const OWNER_SESSION_LIFE_MS = 12 * 60 * 60 * 1000;
const OWNER_TRIES = 5;
const OWNER_WINDOW_SECONDS = 15 * 60;
const REDEEM_FAMILY_TRIES = 5;
const REDEEM_IP_TRIES = 10;
const REDEEM_WINDOW_SECONDS = 15 * 60;
const CLAIM_LIMIT = 20;
const CLAIM_WINDOW_SECONDS = 3600;
const CODE_TRIES = 5;
const START_LIMIT = 10;
const START_WINDOW_SECONDS = 3600;
const MAX_SITES = 50;
const MAX_ALLOW = 50;
const MAX_BLOCKED_APPS = 100;
const MAX_KEYWORDS = 50;
const MAX_INSTALLED_APPS = 300;
const MAX_NAME = 60;
const MAX_EVENTS = 20;
const MAX_REQUESTS = 50;
const MAX_OPEN_REQUESTS = 5;
const MAX_EXTRA_SCHEDULES = 5;
const MAX_BACKUPS = 5;
const MAX_REPORT_DAYS = 7;
const ALERT_KINDS = ["request", "setting", "pin", "tamper", "unlink", "parent"];
const MAX_PARENT_DEVICES = 10;
const EVENT_DEDUPE_MS = 60 * 1000;
// An open site request older than this stops counting as open.
const REQUEST_TTL_MS = 14 * 24 * 60 * 60 * 1000;
// Largest request body the API accepts. Every valid body is a few kilobytes.
const MAX_BODY_BYTES = 64 * 1024;

// DNS Settings profile for unsupervised iOS devices. Without a token it points
// system DNS at Cloudflare for Families over DNS over HTTPS (same content as
// NetlockDNS.mobileconfig in the repository root). With a phone's rule token it
// points at this Worker's own filtered resolver, which forwards to Cloudflare
// for Families and also blocks the phone's custom sites, keywords and DNS
// bypass hosts. The Worker never logs query names.
const DNS_PROFILE_PATH = "/profile/netlock-dns.mobileconfig";
const DNS_PROFILE_RULES_PATH = "/profile/rules";
const DNS_QUERY_PATH = "/dns-query";
const DNS_UPSTREAM_URL = "https://family.cloudflare-dns.com/dns-query";
const DNS_PROFILE_TOKEN = /^[a-f0-9]{32,64}$/;
const DNS_MAX_RULES = 50;
const DNS_INSTALL_DOMAINS = [
  "apps.apple.com",
  "itunes.apple.com",
  "mzstatic.com",
  "appstore.apple.com",
  "storekit.apple.com",
  "aaplimg.com",
];
// Same list as DomainFilter.bypassDomains in IOS/NetlockVPN/DomainFilter.swift.
const DNS_BYPASS_DOMAINS = [
  "dns.google",
  "dns.google.com",
  "dns64.dns.google",
  "cloudflare-dns.com",
  "mozilla.cloudflare-dns.com",
  "one.one.one.one",
  "1dot1dot1dot1.cloudflare-dns.com",
  "dns.quad9.net",
  "dns9.quad9.net",
  "doh.quad9.net",
  "doh.opendns.com",
  "doh.cleanbrowsing.org",
  "dns.cleanbrowsing.org",
  "dns.adguard.com",
  "dns.adguard-dns.com",
  "doh.adguard-dns.com",
  "dns.nextdns.io",
  "doh.nextdns.io",
  "doh.mullvad.net",
  "dns.mullvad.net",
  "doh.controld.com",
  "dns.controld.com",
  "doh.libredns.gr",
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
];
// Same list as NetlockShared.defaultKeywords in IOS/NetlockShared.
const DNS_DEFAULT_KEYWORDS = [
  "bdsm", "blowjob", "bongacams", "brazzers", "camgirl", "camwhores",
  "chaturbate", "childporn", "daftsex", "e621", "eporner", "erotic",
  "fansly", "fapello", "fetish", "handjob", "hentai", "hqporner",
  "jailbait", "livejasmin", "lolicon", "milf", "motherless", "nhentai",
  "nude", "nudes", "nudity", "onlyfans", "playboy", "porn", "porno",
  "pornhub", "redtube", "rule34", "sexcam", "sexchat", "sexting",
  "sextube", "sexy", "shotacon", "spankbang", "stripchat", "threesome",
  "upskirt", "voyeur", "xhamster", "xnxx", "xvideo", "xvideos", "xxx",
  "youporn",
];

function xmlEscape(text) {
  return String(text)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function dnsProfileXml(serverURL, custom) {
  const resolverNote = custom
    ? "Sends all DNS queries to Netlock's encrypted resolver. It blocks adult sites through Cloudflare for Families and also blocks this phone's custom sites and words, and public DNS bypass hosts."
    : "Sends all DNS queries to Cloudflare for Families over DNS over HTTPS. This is the same resolver the Netlock filter VPN uses.";
  const payloadNote = custom
    ? "Keeps encrypted, filtered DNS on an unsupervised iPhone or iPad and applies this phone's custom rules. Works beside the Netlock filter VPN: the VPN answers DNS itself while it is connected, and this profile covers the DNS when the VPN is off or paused."
    : "Keeps encrypted, filtered DNS (Cloudflare for Families) on an unsupervised iPhone or iPad. Works beside the Netlock filter VPN: the VPN answers DNS itself while it is connected, and this profile covers the DNS when the VPN is off or paused.";
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>DNSSettings</key>
      <dict>
        <key>AllowFailover</key>
        <false/>
        <key>DNSProtocol</key>
        <string>HTTPS</string>
        <key>ServerAddresses</key>
        <array>
          <string>1.1.1.3</string>
          <string>1.0.0.3</string>
          <string>2606:4700:4700::1113</string>
          <string>2606:4700:4700::1003</string>
        </array>
        <key>ServerURL</key>
        <string>${xmlEscape(serverURL)}</string>
      </dict>
      <key>PayloadDescription</key>
      <string>${xmlEscape(resolverNote)} It stays active when the VPN tunnel is off or paused, and it cannot silently fall back to the network's DNS server.</string>
      <key>PayloadDisplayName</key>
      <string>Netlock DNS</string>
      <key>PayloadIdentifier</key>
      <string>com.joshc.Netlock.dns</string>
      <key>PayloadType</key>
      <string>com.apple.dnsSettings.managed</string>
      <key>PayloadUUID</key>
      <string>AAE81B4F-8014-4F60-AC0C-9A060D0DCA21</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
    </dict>
  </array>
  <key>PayloadDescription</key>
  <string>${xmlEscape(payloadNote)}</string>
  <key>PayloadDisplayName</key>
  <string>Netlock DNS</string>
  <key>PayloadIdentifier</key>
  <string>com.joshc.Netlock.profile</string>
  <key>PayloadOrganization</key>
  <string>Netlock</string>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>91354B6E-3224-48A7-836D-F12C6CDBD07D</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
`;
}

// MARK: - Netlock DNS over HTTPS

function keyProfileRules(token) {
  return `profile:rules:${token}`;
}

function dnsNormaliseDomain(raw) {
  let name = String(raw ?? "").trim().toLowerCase();
  for (const prefix of ["https://", "http://"]) {
    if (name.startsWith(prefix)) name = name.slice(prefix.length);
  }
  const slash = name.indexOf("/");
  if (slash >= 0) name = name.slice(0, slash);
  if (name.endsWith(".")) name = name.slice(0, -1);
  if (!name.includes(".") || name.includes(" ") || name.length > 253) return null;
  if (!/^[a-z0-9.-]+$/.test(name)) return null;
  return name;
}

function dnsNormaliseKeyword(raw) {
  const word = String(raw ?? "").trim().toLowerCase();
  if (word.length < 3 || word.length > 30) return null;
  if (!/^[a-z0-9][a-z0-9-]*[a-z0-9]$/.test(word)) return null;
  return word;
}

function sanitiseProfileRules(body) {
  if (!body || typeof body !== "object") return null;
  const domains = [];
  for (const raw of Array.isArray(body.domains) ? body.domains : []) {
    const domain = dnsNormaliseDomain(raw);
    if (domain && !domains.includes(domain)) domains.push(domain);
    if (domains.length >= DNS_MAX_RULES) break;
  }
  const keywords = [];
  for (const raw of Array.isArray(body.keywords) ? body.keywords : []) {
    const word = dnsNormaliseKeyword(raw);
    if (word && !keywords.includes(word)) keywords.push(word);
    if (keywords.length >= DNS_MAX_RULES) break;
  }
  const allowedSites = [];
  for (const raw of Array.isArray(body.allowedSites) ? body.allowedSites : []) {
    const entry = typeof raw === "string" ? { domain: raw } : raw;
    const domain = entry ? dnsNormaliseDomain(entry.domain) : null;
    if (!domain) continue;
    const until = Number(entry.until);
    allowedSites.push({ domain, until: Number.isFinite(until) && until > 0 ? until : null });
    if (allowedSites.length >= DNS_MAX_RULES) break;
  }
  return { domains, keywords, allowedSites };
}

async function dnsRulesFor(env, token) {
  const domains = new Set(DNS_BYPASS_DOMAINS);
  const rules = { domains, keywords: [], allowedSites: [] };
  if (!token) return rules;
  const stored = await env.NETLOCK.get(keyProfileRules(token), "json");
  if (stored) {
    for (const domain of Array.isArray(stored.domains) ? stored.domains : []) {
      if (typeof domain === "string" && domain) domains.add(domain);
    }
    rules.keywords = (Array.isArray(stored.keywords) ? stored.keywords : []).filter((w) => typeof w === "string" && w);
    rules.allowedSites = (Array.isArray(stored.allowedSites) ? stored.allowedSites : []).filter((e) => e && typeof e.domain === "string");
  }
  return rules;
}

function dnsRulesBlock(host, rules, now = Date.now()) {
  let name = String(host || "").toLowerCase();
  if (name.endsWith(".")) name = name.slice(0, -1);
  if (!name) return false;
  const suffixes = [];
  let cursor = name;
  while (cursor) {
    suffixes.push(cursor);
    const dot = cursor.indexOf(".");
    if (dot < 0) break;
    cursor = cursor.slice(dot + 1);
  }
  const allowed = rules.allowedSites.filter((e) => e.until == null || e.until > now).map((e) => e.domain);
  for (const suffix of suffixes) {
    if (DNS_INSTALL_DOMAINS.includes(suffix)) return false;
    if (allowed.includes(suffix)) return false;
  }
  for (const word of DNS_DEFAULT_KEYWORDS) {
    if (word && name.includes(word)) return true;
  }
  for (const word of rules.keywords) {
    if (name.includes(word)) return true;
  }
  for (const suffix of suffixes) {
    if (rules.domains.has(suffix)) return true;
  }
  return false;
}

function dnsReadName(bytes, offset) {
  const labels = [];
  let pos = offset;
  let next = -1;
  let steps = 0;
  while (pos < bytes.length && steps < 128) {
    steps += 1;
    const length = bytes[pos];
    if (length === 0) {
      pos += 1;
      if (next < 0) next = pos;
      break;
    }
    if ((length & 0xc0) === 0xc0) {
      if (pos + 1 >= bytes.length) return null;
      const pointer = ((length & 0x3f) << 8) | bytes[pos + 1];
      if (next < 0) next = pos + 2;
      if (pointer >= bytes.length) return null;
      pos = pointer;
      continue;
    }
    if (length > 63 || pos + 1 + length > bytes.length) return null;
    labels.push(String.fromCharCode(...bytes.slice(pos + 1, pos + 1 + length)));
    pos += 1 + length;
  }
  if (next < 0) next = pos;
  return { name: labels.join(".").toLowerCase(), next };
}

function dnsParseQuery(bytes) {
  if (!bytes || bytes.length < 12) return null;
  const questions = (bytes[4] << 8) | bytes[5];
  if (questions < 1) return null;
  const question = dnsReadName(bytes, 12);
  if (!question || question.next + 4 > bytes.length) return null;
  return {
    name: question.name,
    questionEnd: question.next + 4,
    rd: (bytes[2] & 0x01) === 1,
  };
}

function dnsReply(queryBytes, question, rcode) {
  const out = new Uint8Array(question.questionEnd);
  out.set(queryBytes.slice(0, question.questionEnd), 0);
  out[2] = 0x80 | (question.rd ? 0x01 : 0x00);
  out[3] = 0x80 | (rcode & 0x0f);
  out[6] = 0;
  out[7] = 0;
  out[8] = 0;
  out[9] = 0;
  out[10] = 0;
  out[11] = 0;
  return out;
}

function dnsHasBlockedCname(bytes, isBlocked) {
  if (!bytes || bytes.length < 12) return false;
  const questions = (bytes[4] << 8) | bytes[5];
  const answers = (bytes[6] << 8) | bytes[7];
  let pos = 12;
  for (let i = 0; i < questions; i += 1) {
    const name = dnsReadName(bytes, pos);
    if (!name) return false;
    pos = name.next + 4;
  }
  for (let i = 0; i < answers; i += 1) {
    const owner = dnsReadName(bytes, pos);
    if (!owner) return false;
    pos = owner.next;
    if (pos + 10 > bytes.length) return false;
    const type = (bytes[pos] << 8) | bytes[pos + 1];
    const length = (bytes[pos + 8] << 8) | bytes[pos + 9];
    const dataStart = pos + 10;
    if (dataStart + length > bytes.length) return false;
    if (type === 5) {
      const target = dnsReadName(bytes, dataStart);
      if (target && isBlocked(target.name)) return true;
    }
    pos = dataStart + length;
  }
  return false;
}

function base64UrlToBytes(value) {
  const clean = String(value || "").replace(/-/g, "+").replace(/_/g, "/");
  const padded = clean + "=".repeat((4 - (clean.length % 4)) % 4);
  try {
    const binary = atob(padded);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) out[i] = binary.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

function dnsResponse(bytes, status = 200) {
  return new Response(bytes, {
    status,
    headers: {
      "content-type": "application/dns-message",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    },
  });
}

async function handleDnsQuery(request, env, url) {
  const rawToken = url.searchParams.get("t") || "";
  const token = DNS_PROFILE_TOKEN.test(rawToken) ? rawToken.toLowerCase() : "";
  let queryBytes;
  if (request.method === "GET") {
    queryBytes = base64UrlToBytes(url.searchParams.get("dns"));
  } else if (request.method === "POST") {
    queryBytes = new Uint8Array(await request.arrayBuffer());
  } else {
    return new Response(null, { status: 405 });
  }
  if (!queryBytes || queryBytes.length < 12 || queryBytes.length > 4096) {
    return new Response(null, { status: 400 });
  }
  const question = dnsParseQuery(queryBytes);
  if (!question) return new Response(null, { status: 400 });

  const rules = await dnsRulesFor(env, token);
  // NXDOMAIN, the same answer the filter VPN gives for a blocked name.
  if (dnsRulesBlock(question.name, rules)) return dnsResponse(dnsReply(queryBytes, question, 3));

  let upstream;
  try {
    upstream = await fetch(DNS_UPSTREAM_URL, {
      method: "POST",
      headers: { "content-type": "application/dns-message", "accept": "application/dns-message" },
      body: queryBytes,
    });
  } catch {
    return dnsResponse(dnsReply(queryBytes, question, 2));
  }
  if (!upstream.ok) return dnsResponse(dnsReply(queryBytes, question, 2));
  const answer = new Uint8Array(await upstream.arrayBuffer());
  // The query name was clean, but the answer can point at a blocked host
  // through a CNAME. Refuse it instead of leaking the address.
  if (dnsHasBlockedCname(answer, (host) => dnsRulesBlock(host, rules))) {
    return dnsResponse(dnsReply(queryBytes, question, 3));
  }
  return dnsResponse(answer);
}

// MARK: - Small helpers

function securityHeaders(env, request) {
  const headers = {
    "content-type": "application/json",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
  };
  // Apps do not need CORS. Only answer a browser when an allowed origin is set.
  const allowed = env.CORS_ORIGIN;
  const origin = request && request.headers.get("origin");
  if (allowed && origin && allowed === origin) {
    headers["access-control-allow-origin"] = allowed;
    headers["access-control-allow-headers"] = "authorization,content-type,x-child-id";
    headers["access-control-allow-methods"] = "GET,POST,DELETE,OPTIONS";
    headers["vary"] = "Origin";
  }
  return headers;
}

function json(data, status = 200, env = {}, request = null) {
  return new Response(JSON.stringify(data), {
    status,
    headers: securityHeaders(env, request),
  });
}

function randomText(length, alphabet = CODE_ALPHABET) {
  const bytes = new Uint8Array(length);
  crypto.getRandomValues(bytes);
  let out = "";
  for (const b of bytes) out += alphabet[b % alphabet.length];
  return out;
}

function randomToken() {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256(text) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(String(text)));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

class PayloadTooLarge extends Error {}

async function readJson(request) {
  const declared = Number(request.headers.get("content-length") || 0);
  if (declared > MAX_BODY_BYTES) throw new PayloadTooLarge();
  try {
    const text = await request.text();
    if (text.length > MAX_BODY_BYTES) throw new PayloadTooLarge();
    const body = JSON.parse(text);
    return body && typeof body === "object" ? body : {};
  } catch (error) {
    if (error instanceof PayloadTooLarge) throw error;
    return {};
  }
}

/// Compares two strings without leaking how many leading characters match.
function timingSafeEqual(left, right) {
  if (typeof left !== "string" || typeof right !== "string") return false;
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let i = 0; i < left.length; i += 1) {
    difference |= left.charCodeAt(i) ^ right.charCodeAt(i);
  }
  return difference === 0;
}

function cleanName(raw, fallback) {
  const text = String(raw ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, MAX_NAME);
  return text || fallback;
}

function normaliseCode(raw) {
  return String(raw ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

// MARK: - Owner password and extra-child codes

function bytesToHex(bytes) {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function hexToBytes(hex) {
  const clean = String(hex || "");
  if (clean.length % 2 !== 0 || !/^[0-9a-f]+$/i.test(clean)) return null;
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i += 1) out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

/// Parses the OWNER_PASSWORD_HASH secret: pbkdf2_sha256$iterations$saltHex$hashHex.
function parseOwnerHash(value) {
  const parts = String(value || "").split("$");
  if (parts.length !== 4 || parts[0] !== "pbkdf2_sha256") return null;
  const iterations = Number(parts[1]);
  const salt = hexToBytes(parts[2]);
  const hash = hexToBytes(parts[3]);
  if (!Number.isInteger(iterations) || iterations < 10000 || iterations > 1000000) return null;
  if (!salt || salt.length < 8 || salt.length > 64) return null;
  if (!hash || hash.length !== 32) return null;
  return { iterations, salt, hashHex: String(parts[3]).toLowerCase() };
}

async function verifyOwnerPassword(password, stored) {
  const parsed = parseOwnerHash(stored);
  if (!parsed || typeof password !== "string" || !password) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(password),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt: parsed.salt, iterations: parsed.iterations, hash: "SHA-256" },
    key,
    256
  );
  return timingSafeEqual(bytesToHex(bits), parsed.hashHex);
}

/// Changing OWNER_PASSWORD_HASH changes this value, so old owner sessions stop.
async function ownerPasswordVersion(env) {
  return sha256(String(env.OWNER_PASSWORD_HASH || ""));
}

function ownerIsConfigured(env) {
  return !!env.ADMIN_DB && !!parseOwnerHash(env.OWNER_PASSWORD_HASH);
}

function normaliseExtraChildCode(raw) {
  return String(raw ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function isExtraChildCode(code) {
  return new RegExp(`^[${EXTRA_CODE_ALPHABET}]{${EXTRA_CODE_LENGTH}}$`).test(code);
}

function formatExtraChildCode(code) {
  return code.match(/.{1,4}/g)?.join("-") || code;
}

function publicCodeRecord(row, now = Date.now()) {
  const revokedAt = row.revoked_at == null ? null : Number(row.revoked_at);
  const redeemedAt = row.redeemed_at == null ? null : Number(row.redeemed_at);
  let status = "active";
  if (revokedAt) status = "revoked";
  else if (redeemedAt) status = "used";
  else if (Number(row.expires_at) <= now) status = "expired";
  return {
    id: row.id,
    extraChildren: Number(row.extra_children),
    note: row.note || "",
    createdAt: Number(row.created_at),
    expiresAt: Number(row.expires_at),
    revokedAt,
    redeemedAt,
    redeemedByFamilyId: row.redeemed_by_family_id || null,
    status,
  };
}

async function getExtraChildren(env, familyId) {
  if (!env.ADMIN_DB || !familyId) return 0;
  try {
    const row = await env.ADMIN_DB.prepare(
      "SELECT extra_children FROM family_credits WHERE family_id = ?"
    ).bind(familyId).first();
    const n = Number(row?.extra_children) || 0;
    return Math.min(MAX_EXTRA_TOTAL, Math.max(0, Math.floor(n)));
  } catch (error) {
    // Credits live in D1. If it is down, the family keeps the base cap.
    console.warn("Could not read family credits.");
    return 0;
  }
}

async function writeOwnerAudit(env, action, targetId = null, familyId = null, detail = "") {
  await env.ADMIN_DB.prepare(
    "INSERT INTO owner_audit (id, at, action, target_id, family_id, detail) VALUES (?, ?, ?, ?, ?, ?)"
  ).bind(randomToken().slice(0, 24), Date.now(), action, targetId, familyId, detail).run();
}

async function ownerSession(env, request) {
  if (!ownerIsConfigured(env)) return null;
  const header = request.headers.get("authorization") || "";
  const token = header.replace(/^Bearer\s+/i, "").trim();
  if (!token) return null;
  const tokenHash = await sha256(token);
  const row = await env.ADMIN_DB.prepare(
    "SELECT password_version, expires_at FROM owner_sessions WHERE token_hash = ?"
  ).bind(tokenHash).first();
  if (!row || Number(row.expires_at) <= Date.now()) return null;
  if (!timingSafeEqual(String(row.password_version), await ownerPasswordVersion(env))) return null;
  return { token, tokenHash, expiresAt: Number(row.expires_at) };
}

function normaliseDomain(raw) {
  let name = String(raw ?? "").trim().toLowerCase();
  for (const prefix of ["https://", "http://"]) {
    if (name.startsWith(prefix)) name = name.slice(prefix.length);
  }
  const slash = name.indexOf("/");
  if (slash >= 0) name = name.slice(0, slash);
  if (name.endsWith(".")) name = name.slice(0, -1);
  if (!name || name.length > 253 || !name.includes(".") || /\s/.test(name)) return null;
  if (!/^[a-z0-9.-]+$/.test(name) || name.includes("..")) return null;
  return name;
}

function sanitiseAllow(raw) {
  if (!Array.isArray(raw)) return [];
  const out = [];
  for (const entry of raw) {
    const domain = normaliseDomain(entry && entry.domain);
    if (!domain || out.some((item) => item.domain === domain)) continue;
    let until = null;
    if (entry.until !== null && entry.until !== undefined) {
      const value = Number(entry.until);
      if (Number.isFinite(value) && value > 0) until = Math.floor(value);
    }
    out.push({ domain, until });
    if (out.length >= MAX_ALLOW) break;
  }
  return out;
}

function defaultSettings() {
  return {
    adultFilter: true,
    skinMask: true,
    filterVpn: true,
    safeSearch: true,
    sites: [],
    allow: [],
    keywords: [],
    blockedApps: [],
    appsLocked: false,
    appLimits: [],
    scheduleOn: false,
    scheduleStart: 21 * 60,
    scheduleEnd: 7 * 60,
    scheduleApps: [],
    extraSchedules: [],
    quietOn: false,
    quietStart: 21 * 60,
    quietEnd: 7 * 60,
    paused: false,
    dailyLimit: 0,
    keepEssentials: true,
    allowOtherVPN: false,
    denyRemoval: true,
    denyInstalls: true,
    parentOnly: false,
    version: 1,
    updatedAt: Date.now(),
  };
}

/// Older settings records may not hold the newer fields. Fill them in so the
/// apps always read the full record.
function fullSettings(stored) {
  return { ...defaultSettings(), ...(stored || {}) };
}

/// Builds a full settings record from a request body. Any field that is not
/// sent keeps its old value, so a parent app on an older build cannot wipe a
/// field it does not know about.
function sanitiseSettings(body, previous) {
  const base = { ...defaultSettings(), ...(previous || {}) };
  const sites = Array.isArray(body.sites)
    ? [...new Set(body.sites.map(normaliseDomain).filter(Boolean))].slice(0, MAX_SITES)
    : base.sites;
  const allow = Array.isArray(body.allow) ? sanitiseAllow(body.allow) : base.allow;
  const blockedApps = Array.isArray(body.blockedApps)
    ? [...new Set(
        body.blockedApps
          .map((id) => String(id ?? "").trim())
          .filter((id) => id && id.length <= 128 && /^[A-Za-z0-9._-]+$/.test(id))
      )].slice(0, MAX_BLOCKED_APPS)
    : (Array.isArray(base.blockedApps) ? base.blockedApps : []);
  const keywords = Array.isArray(body.keywords)
    ? [...new Set(
        body.keywords
          .map((word) => String(word ?? "").trim().toLowerCase())
          .filter((word) => word.length >= 3 && word.length <= 30 && /^[a-z0-9-]+$/.test(word))
      )].slice(0, MAX_KEYWORDS)
    : (Array.isArray(base.keywords) ? base.keywords : []);
  const appIds = (raw) => Array.isArray(raw)
    ? [...new Set(
        raw
          .map((id) => String(id ?? "").trim())
          .filter((id) => id && id.length <= 128 && /^[A-Za-z0-9._-]+$/.test(id))
      )].slice(0, MAX_BLOCKED_APPS)
    : null;
  const appLimits = Array.isArray(body.appLimits)
    ? (() => {
        const seen = new Set();
        const out = [];
        for (const entry of body.appLimits) {
          const id = String(entry && entry.id != null ? entry.id : "").trim();
          if (!id || seen.has(id) || id.length > 128 || !/^[A-Za-z0-9._-]+$/.test(id)) continue;
          const minutes = Number(entry && entry.minutes);
          if (!Number.isFinite(minutes) || minutes <= 0) continue;
          seen.add(id);
          out.push({ id, minutes: Math.min(Math.max(Math.round(minutes), 15), 12 * 60) });
          if (out.length >= MAX_BLOCKED_APPS) break;
        }
        return out;
      })()
    : (Array.isArray(base.appLimits) ? base.appLimits : []);
  const scheduleApps = appIds(body.scheduleApps) ?? appIds(base.scheduleApps) ?? [];
  const minute = (value, fallback) => {
    if (value === undefined || value === null) return fallback;
    const n = Number(value);
    if (!Number.isFinite(n)) return fallback;
    return Math.min(Math.max(Math.round(n), 0), 1439);
  };
  const bool = (value, fallback) => (typeof value === "boolean" ? value : fallback);
  const extraSchedules = Array.isArray(body.extraSchedules)
    ? (() => {
        const seen = new Set();
        const out = [];
        for (const entry of body.extraSchedules) {
          if (!entry || typeof entry !== "object") continue;
          let id = String(entry.id ?? "").trim().replace(/[^A-Za-z0-9_-]/g, "").slice(0, 24);
          if (!id || seen.has(id)) id = randomToken().slice(0, 8);
          if (seen.has(id)) continue;
          seen.add(id);
          out.push({
            id,
            label: cleanName(entry.label, "Schedule").slice(0, 40),
            on: bool(entry.on, true),
            start: minute(entry.start, 15 * 60),
            end: minute(entry.end, 17 * 60),
          });
          if (out.length >= MAX_EXTRA_SCHEDULES) break;
        }
        return out;
      })()
    : (Array.isArray(base.extraSchedules) ? base.extraSchedules : []);
  const dailyLimit = (() => {
    if (body.dailyLimit === undefined || body.dailyLimit === null) return base.dailyLimit ?? 0;
    const n = Number(body.dailyLimit);
    if (!Number.isFinite(n) || n <= 0) return 0;
    return Math.min(Math.max(Math.round(n), 15), 12 * 60);
  })();
  return {
    adultFilter: bool(body.adultFilter, base.adultFilter),
    skinMask: bool(body.skinMask, base.skinMask),
    filterVpn: bool(body.filterVpn, base.filterVpn ?? true),
    safeSearch: bool(body.safeSearch, base.safeSearch ?? true),
    sites,
    allow,
    keywords,
    blockedApps,
    appsLocked: bool(body.appsLocked, base.appsLocked ?? false),
    appLimits,
    scheduleOn: bool(body.scheduleOn, base.scheduleOn ?? false),
    scheduleStart: minute(body.scheduleStart, base.scheduleStart ?? 21 * 60),
    scheduleEnd: minute(body.scheduleEnd, base.scheduleEnd ?? 7 * 60),
    scheduleApps,
    extraSchedules,
    quietOn: bool(body.quietOn, base.quietOn),
    quietStart: minute(body.quietStart, base.quietStart),
    quietEnd: minute(body.quietEnd, base.quietEnd),
    paused: bool(body.paused, base.paused),
    dailyLimit,
    keepEssentials: bool(body.keepEssentials, base.keepEssentials ?? true),
    allowOtherVPN: bool(body.allowOtherVPN, base.allowOtherVPN ?? false),
    denyRemoval: bool(body.denyRemoval, base.denyRemoval ?? true),
    denyInstalls: bool(body.denyInstalls, base.denyInstalls ?? true),
    parentOnly: bool(body.parentOnly, base.parentOnly ?? false),
    version: Number(previous?.version || 0) + 1,
    updatedAt: Date.now(),
  };
}

// Setting fields a child phone may ask to change through a structured event.
// Only primitive settings are allowed: lists and objects are not changes.
const EVENT_CHANGE_KEYS = {
  adultFilter: "bool",
  skinMask: "bool",
  filterVpn: "bool",
  safeSearch: "bool",
  appsLocked: "bool",
  scheduleOn: "bool",
  scheduleStart: "number",
  scheduleEnd: "number",
  quietOn: "bool",
  quietStart: "number",
  quietEnd: "number",
  paused: "bool",
  dailyLimit: "number",
  keepEssentials: "bool",
  allowOtherVPN: "bool",
  denyRemoval: "bool",
  denyInstalls: "bool",
  parentOnly: "bool",
};

function sanitiseChange(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return undefined;
  const key = String(raw.key ?? "").trim();
  const type = EVENT_CHANGE_KEYS[key];
  if (!type) return undefined;
  const value = raw.value;
  if (type === "bool") {
    if (typeof value !== "boolean") return undefined;
    return { key, value };
  }
  if (type === "number") {
    if (typeof value !== "number" || !Number.isFinite(value)) return undefined;
    return { key, value: Math.round(value) };
  }
  return undefined;
}

function sanitiseEvent(body) {
  const kind = String(body.kind ?? "other").toLowerCase().replace(/[^a-z]/g, "").slice(0, 16) || "other";
  const detail = String(body.detail ?? "")
    .replace(/[\u0000-\u001f]/g, " ")
    .trim()
    .slice(0, 140);
  if (!detail) return null;
  const event = {
    id: randomToken().slice(0, 16),
    kind,
    detail,
    at: Date.now(),
  };
  const change = sanitiseChange(body.change);
  if (change) event.change = change;
  return event;
}

/// The apps a child phone reported as installed. Only the bundle id and the
/// display name are kept, so the parent can pick which ones to block.
function sanitiseInstalledApps(raw) {
  if (!Array.isArray(raw)) return [];
  const seen = new Set();
  const out = [];
  for (const entry of raw) {
    const id = String(entry && entry.id != null ? entry.id : "").trim().slice(0, 128);
    if (!id || seen.has(id) || !/^[A-Za-z0-9._-]+$/.test(id)) continue;
    seen.add(id);
    const name = cleanName(entry && entry.name, id).slice(0, 60);
    out.push({ id, name });
    if (out.length >= MAX_INSTALLED_APPS) break;
  }
  return out;
}

function sanitiseStatus(body) {
  const int = (value) => {
    const n = Number(value);
    return Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
  };
  const canary = ["filtered", "leaking", "unknown"].includes(body.canary)
    ? body.canary
    : "unknown";
  return {
    running: !!body.running,
    paused: !!body.paused,
    revoked: !!body.revoked,
    pinSet: !!body.pinSet,
    queries: int(body.queries),
    blocked: int(body.blocked),
    canary,
    screenMinutes: Math.min(int(body.screenMinutes), 24 * 60),
    appVersion: String(body.appVersion ?? "").slice(0, 20),
    deviceName: cleanName(body.deviceName, "").slice(0, 60),
    deviceModel: cleanName(body.deviceModel, "").slice(0, 60),
    lastSeen: Date.now(),
  };
}

// MARK: - Keys

const keyParent = (tokenHash) => `parent:${tokenHash}`;
const keyFamily = (familyId) => `family:${familyId}`;
const keyMember = (familyId, childId) => `family:${familyId}:child:${childId}`;
const keyParentMember = (familyId, deviceId) => `family:${familyId}:parent:${deviceId}`;
const keyParentPush = (familyId, deviceId) => `family:${familyId}:push:${deviceId}`;
const keyParentAlerts = (familyId, deviceId) => `family:${familyId}:alerts:${deviceId}`;
const keyInvite = (code) => `invite:${code}`;
const keyMeta = (childId) => `child:${childId}:meta`;
const keySettings = (childId) => `child:${childId}:settings`;
const keyStatus = (childId) => `child:${childId}:status`;
const keyEvents = (childId) => `child:${childId}:events`;
const keyApps = (childId) => `child:${childId}:apps`;
const keyRequests = (childId) => `child:${childId}:requests`;
const keyDaily = (childId) => `child:${childId}:daily`;
const keyBackups = (childId) => `child:${childId}:backups`;
const keyChildPush = (childId) => `child:${childId}:push`;
const keyChildPin = (childId) => `child:${childId}:pin`;
const keyPair = (code) => `pair:${code}`;
const keyPairLock = (code) => `pairlock:${code}`;
const keyPairTries = (code) => `pairtries:${code}`;
const keyClaimFail = (ip) => `claimfail:${ip}`;
const keyStartFail = (ip) => `startfail:${ip}`;
const keyOwnerFail = (ip) => `ownerfail:${ip}`;
const keyRedeemFailFamily = (familyId) => `redeemfail:family:${familyId}`;
const keyRedeemFailIp = (ip) => `redeemfail:ip:${ip}`;
const pushDeviceId = (token) => sha256(token).then((hash) => hash.slice(0, 16));

// MARK: - Auth

async function parentSession(env, request) {
  const header = request.headers.get("authorization") || "";
  const token = header.replace(/^Bearer\s+/i, "").trim();
  if (!token) return null;
  const hash = await sha256(token);
  const entry = await env.NETLOCK.get(keyParent(hash), "json");
  if (!entry || !entry.familyId || entry.expiresAt < Date.now()) return null;
  return { token, familyId: entry.familyId, expiresAt: entry.expiresAt, deviceId: hash.slice(0, 16) };
}

/// Child auth. The secret and child id come only from headers, never the URL.
async function childAuth(env, request) {
  const header = request.headers.get("authorization") || "";
  const secret = header.replace(/^Bearer\s+/i, "").trim();
  const childId = (request.headers.get("x-child-id") || "").trim();
  if (!childId || !secret) return null;
  const meta = await env.NETLOCK.get(keyMeta(childId), "json");
  if (!meta || !meta.secretHash) return null;
  const hash = await sha256(secret);
  if (!timingSafeEqual(meta.secretHash, hash)) return null;
  return { childId, meta };
}

// MARK: - Rate limits

async function bumpCounter(env, key, limitSeconds, windowMs) {
  const current = await env.NETLOCK.get(key, "json");
  const now = Date.now();
  const fresh = current && current.expiresAt > now ? current : { count: 0, expiresAt: now + windowMs };
  fresh.count += 1;
  await env.NETLOCK.put(key, JSON.stringify(fresh), {
    expirationTtl: Math.max(60, Math.ceil((fresh.expiresAt - now) / 1000)),
  });
  return fresh.count;
}

async function counterOver(env, key, limit) {
  const record = await env.NETLOCK.get(key, "json");
  return !!record && record.expiresAt > Date.now() && record.count >= limit;
}

/// One read and one write: counts a try if it is under the limit.
/// Returns true when the limit is already reached (and writes nothing).
async function takeTry(env, key, limit, windowMs) {
  const current = await env.NETLOCK.get(key, "json");
  const now = Date.now();
  const fresh = current && current.expiresAt > now ? current : { count: 0, expiresAt: now + windowMs };
  if (fresh.count >= limit) return true;
  fresh.count += 1;
  await env.NETLOCK.put(key, JSON.stringify(fresh), {
    expirationTtl: Math.max(60, Math.ceil((fresh.expiresAt - now) / 1000)),
  });
  return false;
}

// MARK: - Records

/// Open site requests older than REQUEST_TTL_MS become expired, so they stop
/// showing as waiting for an answer in both apps.
function normaliseRequests(list, now = Date.now()) {
  if (!Array.isArray(list)) return [];
  return list.map((item) => {
    if (
      item &&
      item.state === "open" &&
      Number.isFinite(Number(item.at)) &&
      now - Number(item.at) > REQUEST_TTL_MS
    ) {
      return { ...item, state: "expired" };
    }
    return item;
  });
}

function dayKey(now = Date.now()) {
  return new Date(now).toISOString().slice(0, 10);
}

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

function pruneDaily(stored, now = Date.now()) {
  const cut = dayKey(now - (MAX_REPORT_DAYS - 1) * 24 * 60 * 60 * 1000);
  const out = {};
  for (const date of Object.keys(stored || {}).filter((key) => DATE_KEY.test(key)).sort().slice(-MAX_REPORT_DAYS)) {
    if (date >= cut) out[date] = stored[date];
  }
  if (stored && stored.__last) out.__last = stored.__last;
  return out;
}

function normaliseReport(stored) {
  const map = stored && typeof stored === "object" ? stored : {};
  return Object.keys(map)
    .filter((key) => DATE_KEY.test(key))
    .sort()
    .slice(-MAX_REPORT_DAYS)
    .map((date) => ({
      date,
      queries: Number(map[date]?.queries) || 0,
      blocked: Number(map[date]?.blocked) || 0,
      requests: Number(map[date]?.requests) || 0,
      events: Number(map[date]?.events) || 0,
      screenMinutes: Number(map[date]?.screenMinutes) || 0,
    }));
}

/// Adds the day's activity. Counters are deltas from the last status report;
/// screen minutes is the phone's own total for today, so keep the largest.
async function recordDailyStatus(env, childId, existing, status) {
  const key = keyDaily(childId);
  const stored = (await env.NETLOCK.get(key, "json")) || {};
  const date = dayKey();
  const prev = stored[date] || { queries: 0, blocked: 0, requests: 0, events: 0, screenMinutes: 0 };
  const baseline = stored.__last || {};
  const delta = (current, before) => (current >= before ? current - before : current);
  const next = {
    ...prev,
    queries: (Number(prev.queries) || 0) + delta(Number(status.queries) || 0, Number(baseline.queries) || 0),
    blocked: (Number(prev.blocked) || 0) + delta(Number(status.blocked) || 0, Number(baseline.blocked) || 0),
    screenMinutes: Math.max(Number(prev.screenMinutes) || 0, Number(status.screenMinutes) || 0),
  };
  const nextLast = { queries: Number(status.queries) || 0, blocked: Number(status.blocked) || 0 };
  const changed = JSON.stringify(next) !== JSON.stringify(prev) ||
    JSON.stringify(nextLast) !== JSON.stringify(baseline);
  if (!changed) return;
  stored[date] = next;
  stored.__last = nextLast;
  await env.NETLOCK.put(key, JSON.stringify(pruneDaily(stored)));
}

async function bumpDaily(env, childId, field, amount = 1) {
  const key = keyDaily(childId);
  const stored = (await env.NETLOCK.get(key, "json")) || {};
  const date = dayKey();
  const prev = stored[date] || { queries: 0, blocked: 0, requests: 0, events: 0, screenMinutes: 0 };
  stored[date] = { ...prev, [field]: (Number(prev[field]) || 0) + amount };
  await env.NETLOCK.put(key, JSON.stringify(pruneDaily(stored)));
}

function cleanAlertFilters(raw) {
  const source = raw && typeof raw === "object"
    ? (raw.filters && typeof raw.filters === "object" ? raw.filters : raw)
    : {};
  const out = {};
  for (const kind of ALERT_KINDS) out[kind] = typeof source[kind] === "boolean" ? source[kind] : true;
  return out;
}

function summariseChild(childId, meta, settings, status, events, apps, requests, daily, backups) {
  return {
    childId,
    name: meta.name,
    deviceName: meta.deviceName || "",
    platform: meta.platform || "unknown",
    model: meta.model || "",
    linkedAt: meta.linkedAt || 0,
    settings: fullSettings(settings),
    status: status || {},
    events: Array.isArray(events) ? events : [],
    requests: normaliseRequests(requests),
    installedApps: Array.isArray(apps && apps.apps) ? apps.apps : [],
    report: normaliseReport(daily),
    backups: Array.isArray(backups) ? backups : [],
  };
}

async function loadChild(env, familyId, childId) {
  // The meta record names the family, so the member key needs no extra read.
  const [meta, settings, status, events, apps, requests, daily, backups] = await Promise.all([
    env.NETLOCK.get(keyMeta(childId), "json"),
    env.NETLOCK.get(keySettings(childId), "json"),
    env.NETLOCK.get(keyStatus(childId), "json"),
    env.NETLOCK.get(keyEvents(childId), "json"),
    env.NETLOCK.get(keyApps(childId), "json"),
    loadRequests(env, childId),
    env.NETLOCK.get(keyDaily(childId), "json"),
    env.NETLOCK.get(keyBackups(childId), "json"),
  ]);
  if (!meta || meta.familyId !== familyId) return null;
  return summariseChild(childId, meta, settings, status, events, apps, requests, daily, backups);
}

/// Child ids linked to a family. The family record keeps an index, so a
/// parent poll needs one read and no list(). A family created before the
/// index existed falls back to list() until the next link adds the index.
async function familyChildIds(env, familyId) {
  const family = await env.NETLOCK.get(keyFamily(familyId), "json");
  if (Array.isArray(family?.childIds)) return family.childIds.filter(Boolean);
  const prefix = `family:${familyId}:child:`;
  return (await listKeys(env, prefix)).map((key) => key.slice(prefix.length)).filter(Boolean);
}

async function addFamilyChild(env, familyId, childId) {
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const family = (await env.NETLOCK.get(keyFamily(familyId), "json")) || { name: "Parent phone", createdAt: Date.now() };
    let ids = Array.isArray(family.childIds) ? family.childIds : null;
    if (ids) {
      if (ids.includes(childId)) return;
      ids = [...ids, childId];
    } else {
      // First link on a family without an index: keep children linked before.
      // The member key for this child may already be listed, so add once.
      const prefix = `family:${familyId}:child:`;
      ids = (await listKeys(env, prefix)).map((key) => key.slice(prefix.length)).filter(Boolean);
      if (!ids.includes(childId)) ids.push(childId);
    }
    await env.NETLOCK.put(keyFamily(familyId), JSON.stringify({ ...family, childIds: ids }));
    const check = await env.NETLOCK.get(keyFamily(familyId), "json");
    if (Array.isArray(check?.childIds) && check.childIds.includes(childId)) return;
  }
}

async function removeFamilyChild(env, familyId, childId) {
  const family = await env.NETLOCK.get(keyFamily(familyId), "json");
  if (!family) return;
  const ids = Array.isArray(family.childIds) ? family.childIds : null;
  if (ids && !ids.includes(childId)) return;
  const next = ids ? ids.filter((id) => id !== childId) : [];
  await env.NETLOCK.put(keyFamily(familyId), JSON.stringify({ ...family, childIds: next }));
}

async function listChildren(env, familyId) {
  const ids = await familyChildIds(env, familyId);
  // loadChild checks the family id in the meta record, so a stale index entry is never shown.
  const records = await Promise.all(ids.map((childId) => loadChild(env, familyId, childId)));
  return records.filter(Boolean).sort((a, b) => (a.linkedAt || 0) - (b.linkedAt || 0));
}

async function deleteChild(env, childId) {
  await Promise.all([
    env.NETLOCK.delete(keyMeta(childId)),
    env.NETLOCK.delete(keySettings(childId)),
    env.NETLOCK.delete(keyStatus(childId)),
    env.NETLOCK.delete(keyEvents(childId)),
    env.NETLOCK.delete(keyApps(childId)),
    env.NETLOCK.delete(keyRequests(childId)),
    env.NETLOCK.delete(keyDaily(childId)),
    env.NETLOCK.delete(keyBackups(childId)),
    env.NETLOCK.delete(keyChildPush(childId)),
    env.NETLOCK.delete(keyChildPin(childId)),
  ]);
}

async function listKeys(env, prefix) {
  const names = [];
  let cursor;
  do {
    const page = await env.NETLOCK.list({ prefix, cursor, limit: 1000 });
    for (const key of page.keys || []) names.push(key.name);
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return names;
}

async function parentCount(env, familyId) {
  const keys = await listKeys(env, `family:${familyId}:parent:`);
  return keys.length;
}

/// Creates a parent token for a family, hashed at rest.
async function createParentToken(env, familyId) {
  const token = randomToken();
  const hash = await sha256(token);
  const expiresAt = Date.now() + TOKEN_LIFE_MS;
  const deviceId = hash.slice(0, 16);
  await Promise.all([
    env.NETLOCK.put(keyParent(hash), JSON.stringify({ familyId, expiresAt, deviceId })),
    env.NETLOCK.put(keyParentMember(familyId, deviceId), JSON.stringify({ at: Date.now(), hash })),
  ]);
  return { token, hash, expiresAt, deviceId };
}

async function loadRequests(env, childId) {
  const stored = await env.NETLOCK.get(keyRequests(childId), "json");
  const list = Array.isArray(stored) ? stored : [];
  const normalised = normaliseRequests(list);
  const changed = normalised.some(
    (item, index) => item && list[index] && list[index].state === "open" && item.state === "expired"
  );
  if (changed) {
    // Best effort: save the expired state so later reads see it too.
    try {
      await env.NETLOCK.put(keyRequests(childId), JSON.stringify(normalised));
    } catch {
      // Ignore a failed write; the answer is still normalised below.
    }
  }
  return normalised;
}

async function appendEvent(env, childId, event) {
  const existing = await env.NETLOCK.get(keyEvents(childId), "json");
  const events = Array.isArray(existing) ? existing : [];
  const latest = events[0];
  if (latest && latest.kind === event.kind && latest.detail === event.detail && event.at - latest.at < EVENT_DEDUPE_MS) {
    return { event: latest, deduped: true };
  }
  const next = [event, ...events].slice(0, MAX_EVENTS);
  await env.NETLOCK.put(keyEvents(childId), JSON.stringify(next));
  return { event, deduped: false };
}

function background(ctx, promise) {
  const safe = Promise.resolve(promise).catch(() => {});
  if (ctx && typeof ctx.waitUntil === "function") ctx.waitUntil(safe);
  return safe;
}

// MARK: - Push (APNs and FCM)

let cachedApns = null;
let cachedGoogle = null;

function base64Url(bytes) {
  let binary = "";
  const view = new Uint8Array(bytes);
  for (let i = 0; i < view.length; i += 0x8000) {
    binary += String.fromCharCode(...view.subarray(i, i + 0x8000));
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToDer(pem) {
  const body = String(pem).replace(/\\n/g, "\n").replace(/-----(BEGIN|END)[^-]+-----/g, "").replace(/\s+/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

/// Picks the APNs key for one environment. Apple now lets a key be limited to
/// sandbox or production, so a separate sandbox key is supported. When it is
/// not set, the main key is used for both environments.
function apnsCredentials(env, sandbox) {
  const sandboxKey = sandbox ? String(env.APNS_KEY_P8_SANDBOX || "").trim() : "";
  const sandboxId = sandbox ? String(env.APNS_KEY_ID_SANDBOX || "").trim() : "";
  return {
    key: sandboxKey || String(env.APNS_KEY_P8 || "").trim(),
    keyId: sandboxId || String(env.APNS_KEY_ID || "").trim(),
    teamId: String(env.APNS_TEAM_ID || "").trim(),
  };
}

async function apnsToken(env, sandbox) {
  const now = Math.floor(Date.now() / 1000);
  const creds = apnsCredentials(env, sandbox);
  const cacheKey = `${creds.key.slice(-24)}:${creds.keyId}:${creds.teamId}`;
  if (cachedApns && cachedApns.expiresAt > now + 60 && cachedApns.cacheKey === cacheKey) {
    return cachedApns.token;
  }
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(creds.key),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"]
  );
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", kid: creds.keyId })));
  const payload = base64Url(new TextEncoder().encode(JSON.stringify({ iss: creds.teamId, iat: now })));
  const input = new TextEncoder().encode(`${header}.${payload}`);
  // WebCrypto returns the raw r||s pair, which is what ES256 JWT expects.
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, input);
  const token = `${header}.${payload}.${base64Url(signature)}`;
  cachedApns = { token, expiresAt: now + 50 * 60, cacheKey };
  return token;
}

async function sendApns(env, token, topic, message, forceSandbox) {
  // Debug builds use the sandbox. Accept the common names for it.
  const apnsEnv = String(env.APNS_ENV || "").trim().toLowerCase();
  const sandbox = forceSandbox !== undefined
    ? forceSandbox
    : apnsEnv === "sandbox" || apnsEnv === "development" || apnsEnv === "dev";
  const creds = apnsCredentials(env, sandbox);
  if (!creds.key || !creds.keyId || !creds.teamId) {
    return { ok: false, status: 0, reason: "APNs key is not set", gone: false };
  }
  const jwt = await apnsToken(env, sandbox);
  const host = sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  const payload = {
    aps: {
      alert: { title: message.title, body: message.body },
      sound: "default",
      ...(message.category ? { category: message.category } : {}),
    },
    ...(message.data || {}),
  };
  const response = await fetch(`https://${host}/3/device/${encodeURIComponent(token)}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${jwt}`,
      "apns-topic": topic,
      "apns-push-type": "alert",
      "apns-priority": "10",
    },
    body: JSON.stringify(payload),
  });
  let reason = "";
  if (!response.ok) {
    try {
      const body = await response.json();
      reason = String(body && body.reason ? body.reason : "");
    } catch {
      reason = "";
    }
  }
  return {
    ok: response.ok,
    status: response.status,
    reason,
    gone: response.status === 410 || response.status === 400,
  };
}

async function googleAccessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedGoogle && cachedGoogle.expiresAt > now + 60 && cachedGoogle.key === env.FCM_SERVICE_ACCOUNT) {
    return cachedGoogle;
  }
  const account = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const claims = {
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };
  const payload = base64Url(new TextEncoder().encode(JSON.stringify(claims)));
  const input = new TextEncoder().encode(`${header}.${payload}`);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, input);
  const assertion = `${header}.${payload}.${base64Url(signature)}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${encodeURIComponent(assertion)}`,
  });
  if (!response.ok) throw new Error(`Google token failed: ${response.status}`);
  const data = await response.json();
  const expiresAt = now + Math.max(60, (Number(data.expires_in) || 3600) - 120);
  cachedGoogle = { token: data.access_token, projectId: account.project_id, expiresAt, key: env.FCM_SERVICE_ACCOUNT };
  return cachedGoogle;
}

async function sendFcm(env, token, message) {
  const access = await googleAccessToken(env);
  // Data-only message. A `notification` payload is drawn by Android itself,
  // and its tap opens the app with no extras — so the parent could not land on
  // the allow-or-deny screen. The app draws the notification instead, with
  // childId and eventId kept on the tap intent.
  const data = {
    title: String(message.title ?? ""),
    body: String(message.body ?? ""),
  };
  for (const [name, value] of Object.entries(message.data || {})) {
    if (value !== undefined && value !== null) data[name] = String(value);
  }
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${access.projectId}/messages:send`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${access.token}`,
      "content-type": "application/json",
    },
    body: JSON.stringify({
      message: {
        token,
        data,
        android: {
          priority: "HIGH",
        },
      },
    }),
  });
  return { ok: response.ok, status: response.status, gone: response.status === 404 };
}

/// Sends one push to one device. Returns true when it was delivered, and
/// `gone` when the token is dead and should be removed.
async function pushDevice(env, platform, token, message) {
  try {
    if (platform === "ios") {
      const hasMain = !!(env.APNS_KEY_P8 && env.APNS_KEY_ID && env.APNS_TEAM_ID);
      const hasSandbox = !!(env.APNS_KEY_P8_SANDBOX && env.APNS_KEY_ID_SANDBOX && env.APNS_TEAM_ID);
      if (!hasMain && !hasSandbox) {
        console.warn("APNs push skipped: APNS_KEY_P8, APNS_KEY_ID and APNS_TEAM_ID are not set");
        return { sent: false };
      }
      // One app now serves both parent and child mode, so one bundle id gets
      // every push.
      const topic = env.APNS_TOPIC_CHILD || env.APNS_TOPIC_PARENT || "com.joshc.Netlock";
      const apnsEnv = String(env.APNS_ENV || "").trim().toLowerCase();
      const configuredSandbox = apnsEnv === "sandbox" || apnsEnv === "development" || apnsEnv === "dev";
      let result = await sendApns(env, token, topic, message, configuredSandbox);
      // A debug build has a sandbox token and a release build has a production
      // token. If APNs says the token or the key is for the other environment,
      // try it once instead of throwing the push token away.
      const wrongEnv = result.status === 400 && /BadDeviceToken|DeviceToken/i.test(result.reason || "");
      const wrongKey = result.status === 403 && /BadEnvironmentKey|InvalidProviderToken/i.test(result.reason || "");
      if (!result.ok && (wrongEnv || wrongKey)) {
        const other = await sendApns(env, token, topic, message, !configuredSandbox);
        if (other.ok) result = other;
        else result = { ...other, gone: result.gone && other.gone };
      }
      if (!result.ok) {
        console.warn(`APNs push failed: ${result.status} ${result.reason || ""} (${configuredSandbox ? "sandbox" : "production"})`.trim());
      }
      return { sent: result.ok, gone: result.gone && !result.ok };
    }
    if (platform === "android") {
      if (!env.FCM_SERVICE_ACCOUNT) {
        console.warn("FCM push skipped: FCM_SERVICE_ACCOUNT is not set");
        return { sent: false };
      }
      const result = await sendFcm(env, token, message);
      if (!result.ok) console.warn(`FCM push failed: ${result.status}`);
      return { sent: result.ok, gone: result.gone && !result.ok };
    }
  } catch (error) {
    // A push failure never fails the request that caused it.
    console.warn(`Push failed: ${error && error.message ? error.message : "unknown error"}`);
  }
  return { sent: false };
}

async function notifyParents(env, ctx, familyId, message) {
  if (!env.NETLOCK) return;
  const send = async () => {
    const prefix = `family:${familyId}:push:`;
    const keys = await listKeys(env, prefix);
    await Promise.all(
      keys.map(async (key) => {
        const device = await env.NETLOCK.get(key, "json");
        if (!device || !device.token || !device.platform) return;
        const kind = message.data && message.data.kind;
        const deviceId = key.slice(prefix.length);
        const alerts = await env.NETLOCK.get(keyParentAlerts(familyId, deviceId), "json");
        if (kind && alerts && alerts[kind] === false) return;
        const result = await pushDevice(env, device.platform, device.token, { ...message, parent: true });
        if (result.gone) await env.NETLOCK.delete(key);
      })
    );
  };
  await background(ctx, send());
}

async function notifyChild(env, ctx, childId, message) {
  const send = async () => {
    const device = await env.NETLOCK.get(keyChildPush(childId), "json");
    if (!device || !device.token || !device.platform) return;
    const result = await pushDevice(env, device.platform, device.token, { ...message, parent: false, channel: "family_link" });
    if (result.gone) await env.NETLOCK.delete(keyChildPush(childId));
  };
  await background(ctx, send());
}

// MARK: - Routes

async function route(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    const method = request.method;
    const ok = (data, status = 200) => json(data, status, env, request);
    const fail = (error, status) => json({ error }, status, env, request);

    if (method === "OPTIONS") {
      return new Response(null, { status: 204, headers: securityHeaders(env, request) });
    }

    const declaredLength = Number(request.headers.get("content-length") || 0);
    if (declaredLength > MAX_BODY_BYTES) {
      return fail("Request body is too large.", 413);
    }

    // Simple health check before any auth.
    if (path === "/health" && method === "GET") {
      return ok({ ok: true });
    }

    // Public DNS profile. Safari downloads it and the user approves the
    // install in Settings. It holds no secrets and needs no auth. With a
    // phone's rule token (`?t=`) it points at this Worker's own filtered
    // resolver, so the profile blocks that phone's custom sites and words.
    if (path === DNS_PROFILE_PATH && method === "GET") {
      const rawToken = url.searchParams.get("t") || "";
      const token = DNS_PROFILE_TOKEN.test(rawToken) ? rawToken.toLowerCase() : "";
      const serverURL = token
        ? `https://${url.host}${DNS_QUERY_PATH}?t=${token}`
        : DNS_UPSTREAM_URL;
      return new Response(dnsProfileXml(serverURL, !!token), {
        status: 200,
        headers: {
          "content-type": "application/x-apple-aspen-config",
          "content-disposition": 'inline; filename="NetlockDNS.mobileconfig"',
          "cache-control": token ? "no-store" : "public, max-age=300",
          "x-content-type-options": "nosniff",
        },
      });
    }

    // A phone uploads its custom rules under a random token. The profile URL
    // carries the same token, so this Worker's DNS endpoint applies the rules.
    if (path === DNS_PROFILE_RULES_PATH && method === "POST") {
      const body = await readJson(request);
      const rawToken = typeof body.token === "string" ? body.token.toLowerCase() : "";
      if (!DNS_PROFILE_TOKEN.test(rawToken)) return fail("Invalid profile token.", 400);
      const rules = sanitiseProfileRules(body);
      if (!rules) return fail("Invalid rules.", 400);
      await env.NETLOCK.put(keyProfileRules(rawToken), JSON.stringify(rules));
      return ok({
        ok: true,
        domains: rules.domains.length,
        keywords: rules.keywords.length,
        allowedSites: rules.allowedSites.length,
      });
    }

    // Filtered DNS over HTTPS for the installed profile. The Worker checks the
    // phone's rules, forwards clean queries to Cloudflare for Families, and
    // refuses blocked names with NXDOMAIN. Query names are never stored.
    if (path === DNS_QUERY_PATH) {
      return handleDnsQuery(request, env, url);
    }

    // MARK: Owner console (owner password only; never a parent token)

    if (path === "/owner/login" && method === "POST") {
      if (!ownerIsConfigured(env)) return fail("Owner login is not set up.", 503);
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const failKey = keyOwnerFail(ip);
      if (await counterOver(env, failKey, OWNER_TRIES)) {
        return fail("Too many wrong owner passwords. Try again later.", 429);
      }
      const body = await readJson(request);
      const password = typeof body.password === "string" ? body.password : "";
      if (!(await verifyOwnerPassword(password, env.OWNER_PASSWORD_HASH))) {
        await bumpCounter(env, failKey, OWNER_TRIES, OWNER_WINDOW_SECONDS * 1000);
        return fail("Wrong owner password.", 401);
      }
      const now = Date.now();
      const token = randomToken();
      const tokenHash = await sha256(token);
      const expiresAt = now + OWNER_SESSION_LIFE_MS;
      const passwordVersion = await ownerPasswordVersion(env);
      await env.ADMIN_DB.batch([
        env.ADMIN_DB.prepare("DELETE FROM owner_sessions WHERE expires_at <= ?").bind(now),
        env.ADMIN_DB.prepare(
          "INSERT INTO owner_sessions (token_hash, password_version, created_at, expires_at) VALUES (?, ?, ?, ?)"
        ).bind(tokenHash, passwordVersion, now, expiresAt),
        env.ADMIN_DB.prepare(
          "INSERT INTO owner_audit (id, at, action, target_id, family_id, detail) VALUES (?, ?, ?, ?, ?, ?)"
        ).bind(randomToken().slice(0, 24), now, "login", null, null, "Owner signed in."),
      ]);
      await env.NETLOCK.delete(failKey);
      return ok({ token, expiresAt });
    }

    if (path === "/owner/logout" && method === "POST") {
      const owner = await ownerSession(env, request);
      if (!owner) return fail("Owner sign-in is invalid or has expired.", 401);
      await env.ADMIN_DB.prepare("DELETE FROM owner_sessions WHERE token_hash = ?").bind(owner.tokenHash).run();
      await writeOwnerAudit(env, "logout", owner.tokenHash.slice(0, 12), null, "Owner signed out.");
      return ok({ ok: true });
    }

    if (path === "/owner/codes" && method === "GET") {
      const owner = await ownerSession(env, request);
      if (!owner) return fail("Owner sign-in is invalid or has expired.", 401);
      const now = Date.now();
      const result = await env.ADMIN_DB.prepare(
        "SELECT id, extra_children, note, created_at, expires_at, revoked_at, redeemed_at, redeemed_by_family_id FROM extra_child_codes ORDER BY created_at DESC LIMIT 200"
      ).all();
      const codes = (result.results || []).map((row) => publicCodeRecord(row, now));
      const totals = {
        issued: codes.length,
        active: 0,
        used: 0,
        revoked: 0,
        expired: 0,
        extraChildrenIssued: 0,
        extraChildrenRedeemed: 0,
      };
      for (const entry of codes) {
        totals[entry.status] += 1;
        totals.extraChildrenIssued += entry.extraChildren;
        if (entry.status === "used") totals.extraChildrenRedeemed += entry.extraChildren;
      }
      return ok({ codes, totals });
    }

    if (path === "/owner/codes" && method === "POST") {
      const owner = await ownerSession(env, request);
      if (!owner) return fail("Owner sign-in is invalid or has expired.", 401);
      const body = await readJson(request);
      const extraChildren = Number(body.extraChildren);
      if (!Number.isInteger(extraChildren) || extraChildren < 1 || extraChildren > MAX_EXTRA_PER_CODE) {
        return fail(`Enter extra places from 1 to ${MAX_EXTRA_PER_CODE}.`, 400);
      }
      const rawDays = body.expiresInDays === undefined || body.expiresInDays === null || body.expiresInDays === ""
        ? EXTRA_CODE_DAYS_DEFAULT
        : Number(body.expiresInDays);
      if (!Number.isInteger(rawDays) || rawDays < 1 || rawDays > EXTRA_CODE_DAYS_MAX) {
        return fail(`Enter days until expiry from 1 to ${EXTRA_CODE_DAYS_MAX}.`, 400);
      }
      const note = String(body.note ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, 80);
      const now = Date.now();
      const expiresAt = now + rawDays * 24 * 60 * 60 * 1000;
      const id = randomToken().slice(0, 16);
      const code = randomText(EXTRA_CODE_LENGTH, EXTRA_CODE_ALPHABET);
      const codeHash = await sha256(code);
      const row = {
        id,
        extra_children: extraChildren,
        note,
        created_at: now,
        expires_at: expiresAt,
        revoked_at: null,
        redeemed_at: null,
        redeemed_by_family_id: null,
      };
      await env.ADMIN_DB.batch([
        env.ADMIN_DB.prepare(
          "INSERT INTO extra_child_codes (id, code_hash, extra_children, note, created_at, expires_at, revoked_at, redeemed_at, redeemed_by_family_id) VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, NULL)"
        ).bind(id, codeHash, extraChildren, note, now, expiresAt),
        env.ADMIN_DB.prepare(
          "INSERT INTO owner_audit (id, at, action, target_id, family_id, detail) VALUES (?, ?, ?, ?, ?, ?)"
        ).bind(
          randomToken().slice(0, 24),
          now,
          "code_created",
          id,
          null,
          `Extra-child code made for ${extraChildren} places.`
        ),
      ]);
      return ok({ code: formatExtraChildCode(code), record: publicCodeRecord(row, now) }, 201);
    }

    const revokeCodeMatch = path.match(/^\/owner\/codes\/([A-Za-z0-9]+)\/revoke$/);
    if (revokeCodeMatch && method === "POST") {
      const owner = await ownerSession(env, request);
      if (!owner) return fail("Owner sign-in is invalid or has expired.", 401);
      const id = revokeCodeMatch[1];
      const now = Date.now();
      const result = await env.ADMIN_DB.prepare(
        "UPDATE extra_child_codes SET revoked_at = ? WHERE id = ? AND redeemed_at IS NULL AND revoked_at IS NULL"
      ).bind(now, id).run();
      const row = await env.ADMIN_DB.prepare(
        "SELECT id, extra_children, note, created_at, expires_at, revoked_at, redeemed_at, redeemed_by_family_id FROM extra_child_codes WHERE id = ?"
      ).bind(id).first();
      if (!row) return fail("That code was not found.", 404);
      if (Number(result?.meta?.changes || 0) !== 1) {
        return fail(row.redeemed_at ? "This code was already used." : "This code is already revoked.", 409);
      }
      await writeOwnerAudit(env, "code_revoked", id, null, "Unused extra-child code revoked.");
      return ok({ record: publicCodeRecord(row, now) });
    }

    // Child starts a link. The child phone keeps childId and secret; the
    // parent only ever sees the 8-character code.
    if (path === "/pair/start" && method === "POST") {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      if (await takeTry(env, keyStartFail(ip), START_LIMIT, START_WINDOW_SECONDS * 1000)) {
        return fail("Too many link codes requested. Try again later.", 429);
      }
      const body = await readJson(request);
      const childId = randomToken().slice(0, 16);
      const secret = randomToken();
      const secretHash = await sha256(secret);
      const code = randomText(8);
      const meta = {
        secretHash,
        name: cleanName(body.name, "Child phone"),
        deviceName: cleanName(body.deviceName || body.name, "Child phone"),
        platform: ["ios", "android"].includes(body.platform) ? body.platform : "unknown",
        model: cleanName(body.model, ""),
        familyId: null,
        linkedAt: 0,
        createdAt: Date.now(),
      };
      // The child phone sends its current settings so the parent sees the real
      // state on the first link instead of a blank default.
      const initial = sanitiseSettings(
        body.settings && typeof body.settings === "object" ? body.settings : {},
        null
      );
      // Unclaimed link records expire by themselves, so abandoned codes cannot
      // pile up in the KV store.
      const ttl = { expirationTtl: UNCLAIMED_LIFE_SECONDS };
      await Promise.all([
        env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta), ttl),
        env.NETLOCK.put(keySettings(childId), JSON.stringify(initial), ttl),
        env.NETLOCK.put(keyStatus(childId), JSON.stringify({}), ttl),
        env.NETLOCK.put(keyPair(code), JSON.stringify({ childId, expiresAt: Date.now() + CODE_LIFE_MS }), {
          expirationTtl: Math.ceil(CODE_LIFE_MS / 1000),
        }),
      ]);
      return ok({
        childId,
        secret,
        code,
        expiresIn: Math.floor(CODE_LIFE_MS / 1000),
      });
    }

    // Parent claims a code. Without a token it starts a new family; with a
    // token it adds the child to the same family.
    if (path === "/pair/claim" && method === "POST") {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const failKey = keyClaimFail(ip);
      const failWindow = CLAIM_WINDOW_SECONDS * 1000;
      if (await counterOver(env, failKey, CLAIM_LIMIT)) {
        return fail("Too many wrong codes. Try again later.", 429);
      }

      const body = await readJson(request);
      const code = normaliseCode(body.code);
      if (code.length !== 8) {
        await bumpCounter(env, failKey, CLAIM_LIMIT, failWindow);
        return fail("Enter the 8-character code shown on the child phone.", 400);
      }
      // A single code gets only 5 guesses, wherever the guesses come from. The
      // per-IP limit is looser so families behind one shared address do not
      // lock each other out.
      const pairKey = keyPairTries(code);
      const codeOver = await takeTry(env, pairKey, CODE_TRIES, CODE_LIFE_MS);

      const pair = await env.NETLOCK.get(keyPair(code), "json");
      if (!pair || pair.expiresAt < Date.now()) {
        if (codeOver) {
          return fail("Too many tries for this code. Get a new code on the child phone.", 429);
        }
        await bumpCounter(env, failKey, CLAIM_LIMIT, failWindow);
        return fail("That code is wrong or has expired.", 404);
      }
      if (codeOver) {
        return fail("Too many tries for this code. Get a new code on the child phone.", 429);
      }

      const header = request.headers.get("authorization") || "";
      let session = null;
      if (header.trim().length > 0) {
        session = await parentSession(env, request);
        if (!session) {
          return fail("This parent link has expired. Pair this child again.", 401);
        }
      }

      // Claim lock: KV has no transactions, so a second claim is refused once
      // the first one has taken the code. The code is deleted before any
      // membership is written and re-checked under the lock.
      if (await env.NETLOCK.get(keyPairLock(code), "json")) {
        return fail("This code is already being used. Get a new code on the child phone.", 409);
      }
      await env.NETLOCK.put(keyPairLock(code), JSON.stringify({ at: Date.now() }), { expirationTtl: 60 });
      const again = await env.NETLOCK.get(keyPair(code), "json");
      if (!again || again.childId !== pair.childId || again.expiresAt < Date.now()) {
        return fail("That code is wrong or has expired.", 404);
      }

      const childId = pair.childId;
      const meta = await env.NETLOCK.get(keyMeta(childId), "json");
      if (!meta) {
        await env.NETLOCK.delete(keyPair(code));
        return fail("That child phone is no longer waiting.", 404);
      }

      let familyId = session?.familyId;
      let token = session?.token;
      let expiresAt = session?.expiresAt;
      if (!familyId) {
        familyId = randomToken().slice(0, 16);
        await env.NETLOCK.put(
          keyFamily(familyId),
          JSON.stringify({
            name: cleanName(body.parentName, "Parent phone"),
            createdAt: Date.now(),
          })
        );
        const created = await createParentToken(env, familyId);
        token = created.token;
        expiresAt = created.expiresAt;
      }

      const already = await env.NETLOCK.get(keyMember(familyId, childId), "json");
      if (!already) {
        // Count the index only; loading every child here would cost more reads.
        // Extra places come from D1 in the same way as GET /children.
        const ids = await familyChildIds(env, familyId);
        const extraChildren = await getExtraChildren(env, familyId);
        const cap = MAX_CHILDREN + extraChildren;
        if (ids.length >= cap) {
          await env.NETLOCK.delete(keyPairLock(code));
          return fail(
            "This family has reached its child limit. Redeem an extra-child code in Settings to add more places.",
            409
          );
        }
      }

      // Consume the code first, so a parallel claim fails the re-check above.
      await env.NETLOCK.delete(keyPair(code));
      await env.NETLOCK.put(
        keyMember(familyId, childId),
        JSON.stringify({ childId, name: meta.name, linkedAt: Date.now() })
      );
      await addFamilyChild(env, familyId, childId);

      // A child that was linked to another family before must leave that
      // family, or the old parent phone could still read and change it.
      if (meta.familyId && meta.familyId !== familyId) {
        await env.NETLOCK.delete(keyMember(meta.familyId, childId));
        await removeFamilyChild(env, meta.familyId, childId);
      }
      meta.familyId = familyId;
      meta.linkedAt = meta.linkedAt || Date.now();
      // Re-save without the unclaimed TTL.
      await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
      const [settings, status] = await Promise.all([
        env.NETLOCK.get(keySettings(childId), "json"),
        env.NETLOCK.get(keyStatus(childId), "json"),
      ]);
      if (settings) await env.NETLOCK.put(keySettings(childId), JSON.stringify(settings));
      if (status) await env.NETLOCK.put(keyStatus(childId), JSON.stringify(status));
      await env.NETLOCK.delete(pairKey);
      await env.NETLOCK.delete(failKey);
      await env.NETLOCK.delete(keyPairLock(code));

      const [child, children] = await Promise.all([
        loadChild(env, familyId, childId),
        listChildren(env, familyId),
      ]);
      // KV list can still be stale here, so the new child is always in the list.
      const merged = child && !children.some((item) => item.childId === childId) ? [...children, child] : children;
      return ok({ token, expiresAt, familyId, childId, child, children: merged });
    }

    // Parent: list every linked child and the family's extra places.
    if (path === "/children" && method === "GET") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const [children, alerts, extraChildren] = await Promise.all([
        listChildren(env, session.familyId),
        env.NETLOCK.get(keyParentAlerts(session.familyId, session.deviceId), "json"),
        getExtraChildren(env, session.familyId),
      ]);
      return ok({
        familyId: session.familyId,
        expiresAt: session.expiresAt,
        renewSoon: session.expiresAt - Date.now() < TOKEN_RENEW_BEFORE_MS,
        alertFilters: cleanAlertFilters(alerts),
        extraChildren,
        maxChildren: MAX_CHILDREN + extraChildren,
        childCount: children.length,
        children,
      });
    }

    // Parent: redeem a one-time extra-child code for this family.
    if (path === "/family/redeem" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      if (!ownerIsConfigured(env)) return fail("Extra-child codes are not available. Try again.", 503);
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const familyFailKey = keyRedeemFailFamily(session.familyId);
      const ipFailKey = keyRedeemFailIp(ip);
      if (await counterOver(env, familyFailKey, REDEEM_FAMILY_TRIES) || await counterOver(env, ipFailKey, REDEEM_IP_TRIES)) {
        return fail("Too many wrong extra-child codes. Try again later.", 429);
      }
      const body = await readJson(request);
      const code = normaliseExtraChildCode(body.code);
      const wrongAnswer = async () => {
        await Promise.all([
          bumpCounter(env, familyFailKey, REDEEM_FAMILY_TRIES, REDEEM_WINDOW_SECONDS * 1000),
          bumpCounter(env, ipFailKey, REDEEM_IP_TRIES, REDEEM_WINDOW_SECONDS * 1000),
        ]);
        return fail("That code is wrong. Check the 16 characters and try again.", 404);
      };
      if (!isExtraChildCode(code)) return wrongAnswer();
      const codeHash = await sha256(code);
      const now = Date.now();
      let changes = 0;
      try {
        const result = await env.ADMIN_DB.prepare(
          "UPDATE extra_child_codes SET redeemed_at = ?, redeemed_by_family_id = ? WHERE code_hash = ? AND redeemed_at IS NULL AND revoked_at IS NULL AND expires_at > ?"
        ).bind(now, session.familyId, codeHash, now).run();
        changes = Number(result?.meta?.changes || 0);
      } catch (error) {
        const message = String(error && error.message ? error.message : error);
        if (/FAMILY_LIMIT/.test(message)) {
          return fail("This family cannot hold more extra places.", 409);
        }
        console.warn("Extra-child code redemption failed.");
        return fail("Extra-child codes are not available. Try again.", 503);
      }
      if (changes !== 1) {
        const existing = await env.ADMIN_DB.prepare(
          "SELECT extra_children, redeemed_at, redeemed_by_family_id, revoked_at, expires_at FROM extra_child_codes WHERE code_hash = ?"
        ).bind(codeHash).first();
        if (!existing) return wrongAnswer();
        if (existing.redeemed_at != null) {
          // A retry from the family that used the code is not an error. The
          // first request added the places, so answer with the current totals.
          if (existing.redeemed_by_family_id === session.familyId) {
            const [credit, childIds] = await Promise.all([
              env.ADMIN_DB.prepare("SELECT extra_children FROM family_credits WHERE family_id = ?").bind(session.familyId).first(),
              familyChildIds(env, session.familyId),
            ]);
            const totalExtraChildren = Number(credit?.extra_children) || 0;
            await Promise.all([env.NETLOCK.delete(familyFailKey), env.NETLOCK.delete(ipFailKey)]);
            return ok({
              extraChildren: Number(existing.extra_children),
              totalExtraChildren,
              maxChildren: MAX_CHILDREN + totalExtraChildren,
              childCount: childIds.length,
              alreadyRedeemed: true,
            });
          }
          return fail("That code was already used by another family.", 404);
        }
        if (existing.revoked_at != null) return fail("That code was revoked by the owner.", 404);
        if (Number(existing.expires_at) <= now) return fail("That code has expired. Ask the owner for a new code.", 404);
        return wrongAnswer();
      }
      try {
        const [row, credit, childIds] = await Promise.all([
          env.ADMIN_DB.prepare("SELECT extra_children FROM extra_child_codes WHERE code_hash = ?").bind(codeHash).first(),
          env.ADMIN_DB.prepare("SELECT extra_children FROM family_credits WHERE family_id = ?").bind(session.familyId).first(),
          familyChildIds(env, session.familyId),
        ]);
        if (!row || !credit) throw new Error("Missing credit after redeem");
        const extraChildren = Number(row.extra_children);
        const totalExtraChildren = Number(credit.extra_children);
        await Promise.all([env.NETLOCK.delete(familyFailKey), env.NETLOCK.delete(ipFailKey)]);
        return ok({
          extraChildren,
          totalExtraChildren,
          maxChildren: MAX_CHILDREN + totalExtraChildren,
          childCount: childIds.length,
        });
      } catch (error) {
        console.warn("Extra-child code redeemed, but the new credit could not be read.");
        return fail("Code redeemed. Refresh to see the new limit.", 503);
      }
    }

    // Parent: choose which child alerts notify this parent phone.
    if (path === "/parent/alerts" && method === "GET") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const stored = await env.NETLOCK.get(keyParentAlerts(session.familyId, session.deviceId), "json");
      return ok({ filters: cleanAlertFilters(stored) });
    }
    if (path === "/parent/alerts" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const body = await readJson(request);
      const filters = cleanAlertFilters(body.filters ?? body);
      await env.NETLOCK.put(keyParentAlerts(session.familyId, session.deviceId), JSON.stringify(filters));
      return ok({ filters });
    }

    // Parent: rotate the token for this family. Extends the link and lets the
    // app replace a token that is close to expiry.
    if (path === "/parent/refresh" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const hash = await sha256(session.token);
      const deviceId = hash.slice(0, 16);
      const [oldPush, oldAlerts] = await Promise.all([
        env.NETLOCK.get(keyParentPush(session.familyId, deviceId), "json"),
        env.NETLOCK.get(keyParentAlerts(session.familyId, deviceId), "json"),
      ]);
      const created = await createParentToken(env, session.familyId);
      // Keep the old token valid for a day so a phone that loses the response
      // (for example a network drop) can retry the refresh.
      await env.NETLOCK.put(
        keyParent(hash),
        JSON.stringify({ familyId: session.familyId, expiresAt: Date.now() + 24 * 60 * 60 * 1000, deviceId })
      );
      await env.NETLOCK.delete(keyParentMember(session.familyId, deviceId));
      if (oldPush) {
        await env.NETLOCK.put(keyParentPush(session.familyId, created.deviceId), JSON.stringify(oldPush));
      }
      if (oldAlerts) {
        await env.NETLOCK.put(keyParentAlerts(session.familyId, created.deviceId), JSON.stringify(oldAlerts));
      }
      await env.NETLOCK.delete(keyParentPush(session.familyId, deviceId));
      await env.NETLOCK.delete(keyParentAlerts(session.familyId, deviceId));
      return ok({ token: created.token, expiresAt: created.expiresAt, familyId: session.familyId });
    }

    // Parent: end this phone's link on the server and forget its push device.
    if (path === "/parent/revoke" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired.", 401);
      const hash = await sha256(session.token);
      const deviceId = hash.slice(0, 16);
      const keys = [
        keyParent(hash),
        keyParentMember(session.familyId, deviceId),
        keyParentPush(session.familyId, deviceId),
        keyParentAlerts(session.familyId, deviceId),
      ];
      await Promise.all(keys.map((key) => env.NETLOCK.delete(key)));
      return ok({ ok: true });
    }

    // Parent: register or remove the push device for this phone.
    if (path === "/parent/push" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const body = await readJson(request);
      const platform = ["ios", "android"].includes(body.platform) ? body.platform : "";
      const token = String(body.token ?? "").trim().slice(0, 512);
      if (!platform || !token) return fail("Send platform and push token.", 400);
      const deviceId = await pushDeviceId(session.token);
      const existing = await listKeys(env, `family:${session.familyId}:push:`);
      const others = existing.filter((key) => key !== keyParentPush(session.familyId, deviceId));
      if (others.length >= MAX_PARENT_DEVICES) {
        // Drop the oldest device so a family can never grow without bound.
        const records = await Promise.all(
          others.map(async (key) => ({ key, at: (await env.NETLOCK.get(key, "json"))?.at || 0 }))
        );
        records.sort((a, b) => a.at - b.at);
        await env.NETLOCK.delete(records[0].key);
      }
      await env.NETLOCK.put(
        keyParentPush(session.familyId, deviceId),
        JSON.stringify({ platform, token, at: Date.now() })
      );
      return ok({ ok: true });
    }
    if (path === "/parent/push" && method === "DELETE") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired.", 401);
      const deviceId = await pushDeviceId(session.token);
      await env.NETLOCK.delete(keyParentPush(session.familyId, deviceId));
      return ok({ ok: true });
    }

    // The old family admin routes are gone. The owner password now lives only
    // in the owner console, and extra places come from redeemed codes.
    if (path === "/admin/unlock" || path === "/admin/lock") {
      return fail("Admin access moved to Extra-child codes. Update the app.", 410);
    }

    // Parent: remove every other parent phone from this family. This phone
    // stays linked. Useful when another parent phone was lost or replaced.
    if (path === "/family/reset-parents" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const prefix = `family:${session.familyId}:parent:`;
      const memberKeys = await listKeys(env, prefix);
      let removed = 0;
      for (const key of memberKeys) {
        const deviceId = key.slice(prefix.length);
        if (deviceId === session.deviceId) continue;
        const marker = await env.NETLOCK.get(key, "json");
        if (marker && marker.hash) await env.NETLOCK.delete(keyParent(marker.hash));
        await env.NETLOCK.delete(key);
        await env.NETLOCK.delete(keyParentPush(session.familyId, deviceId));
        await env.NETLOCK.delete(keyParentAlerts(session.familyId, deviceId));
        removed += 1;
      }
      return ok({ ok: true, removed });
    }

    // Parent: second parent phone. An invite code joins another parent phone to
    // this same family without touching the children.
    if (path === "/family/invite" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      if ((await parentCount(env, session.familyId)) >= MAX_PARENTS) {
        return fail(`This family already has ${MAX_PARENTS} parent phones.`, 409);
      }
      const code = randomText(8);
      await env.NETLOCK.put(keyInvite(code), JSON.stringify({ familyId: session.familyId, expiresAt: Date.now() + CODE_LIFE_MS }), {
        expirationTtl: Math.ceil(CODE_LIFE_MS / 1000),
      });
      return ok({ code, expiresIn: Math.floor(CODE_LIFE_MS / 1000) });
    }

    if (path === "/family/join" && method === "POST") {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      if (await counterOver(env, keyClaimFail(ip), CLAIM_LIMIT)) {
        return fail("Too many wrong codes. Try again later.", 429);
      }
      const body = await readJson(request);
      const code = normaliseCode(body.code);
      if (code.length !== 8) {
        await bumpCounter(env, keyClaimFail(ip), CLAIM_LIMIT, CLAIM_WINDOW_SECONDS * 1000);
        return fail("Enter the 8-character invite code shown on the parent phone.", 400);
      }
      if (await counterOver(env, keyPairTries(code), CODE_TRIES)) {
        return fail("Too many tries for this code. Get a new invite code.", 429);
      }
      const invite = await env.NETLOCK.get(keyInvite(code), "json");
      if (!invite || invite.expiresAt < Date.now()) {
        await Promise.all([
          bumpCounter(env, keyClaimFail(ip), CLAIM_LIMIT, CLAIM_WINDOW_SECONDS * 1000),
          bumpCounter(env, keyPairTries(code), CODE_TRIES, CODE_LIFE_MS),
        ]);
        return fail("That invite code is wrong or has expired.", 404);
      }
      if (await env.NETLOCK.get(keyPairLock(code), "json")) {
        return fail("This invite code is already being used.", 409);
      }
      await env.NETLOCK.put(keyPairLock(code), JSON.stringify({ at: Date.now() }), { expirationTtl: 60 });
      if ((await parentCount(env, invite.familyId)) >= MAX_PARENTS) {
        await env.NETLOCK.delete(keyPairLock(code));
        return fail(`This family already has ${MAX_PARENTS} parent phones.`, 409);
      }
      await env.NETLOCK.delete(keyInvite(code));
      const created = await createParentToken(env, invite.familyId);
      const children = await listChildren(env, invite.familyId);
      await Promise.all([env.NETLOCK.delete(keyPairTries(code)), env.NETLOCK.delete(keyClaimFail(ip)), env.NETLOCK.delete(keyPairLock(code))]);
      return ok({ token: created.token, expiresAt: created.expiresAt, familyId: invite.familyId, children });
    }

    // Parent: delete the whole family and everything stored for it.
    if (path === "/family/delete" && method === "POST") {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      if (env.ADMIN_DB) {
        try {
          await env.ADMIN_DB.prepare("DELETE FROM family_credits WHERE family_id = ?").bind(session.familyId).run();
        } catch (error) {
          return fail("Extra-child data is not available. Try again.", 503);
        }
      }
      const childIds = await familyChildIds(env, session.familyId);
      for (const childId of childIds) {
        await Promise.all([deleteChild(env, childId), env.NETLOCK.delete(keyMember(session.familyId, childId))]);
      }
      const memberKeys = await listKeys(env, `family:${session.familyId}:parent:`);
      const pushKeys = await listKeys(env, `family:${session.familyId}:push:`);
      const alertKeys = await listKeys(env, `family:${session.familyId}:alerts:`);
      for (const key of memberKeys) {
        const deviceId = key.slice(`family:${session.familyId}:parent:`.length);
        const marker = await env.NETLOCK.get(key, "json");
        if (marker && marker.hash) await env.NETLOCK.delete(keyParent(marker.hash));
        await env.NETLOCK.delete(key);
        await env.NETLOCK.delete(keyParentPush(session.familyId, deviceId));
        await env.NETLOCK.delete(keyParentAlerts(session.familyId, deviceId));
      }
      for (const key of pushKeys) await env.NETLOCK.delete(key);
      for (const key of alertKeys) await env.NETLOCK.delete(key);
      await env.NETLOCK.delete(keyFamily(session.familyId));
      return ok({ ok: true });
    }

    // Parent routes for one child.
    const childMatch = path.match(/^\/child\/([A-Za-z0-9]+)(?:\/(name|settings|backup|restore|unlink|request|event-request|pin))?$/);
    if (childMatch) {
      const session = await parentSession(env, request);
      if (!session) return fail("This parent link has expired. Pair a child again.", 401);
      const childId = childMatch[1];
      const action = childMatch[2] || "";
      if (!(await env.NETLOCK.get(keyMember(session.familyId, childId), "json"))) {
        return fail("That child is not linked to this parent phone.", 404);
      }

      if (action === "" && method === "GET") {
        const child = await loadChild(env, session.familyId, childId);
        if (!child) return fail("Child phone not found.", 404);
        return ok({ child });
      }

      if (action === "name" && method === "POST") {
        const body = await readJson(request);
        const name = cleanName(body.name, "");
        if (!name) return fail("Enter a name.", 400);
        const meta = await env.NETLOCK.get(keyMeta(childId), "json");
        if (!meta) return fail("Child phone not found.", 404);
        meta.name = name;
        await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
        const member = await env.NETLOCK.get(keyMember(session.familyId, childId), "json");
        if (member) {
          member.name = name;
          await env.NETLOCK.put(keyMember(session.familyId, childId), JSON.stringify(member));
        }
        return ok({ name });
      }

      if (action === "settings") {
        const existing = await env.NETLOCK.get(keySettings(childId), "json");
        if (method === "GET") {
          return ok({ settings: fullSettings(existing) });
        }
        if (method === "POST") {
          const body = await readJson(request);
          // Optimistic check: a parent phone that edited an old copy must not
          // silently overwrite a newer change.
          if (typeof body.version === "number" && body.version > 0 && existing && existing.version && body.version !== existing.version) {
            return json(
              { error: "These settings changed on another parent phone. Refresh and try again.", settings: fullSettings(existing) },
              409,
              env,
              request
            );
          }
          const settings = sanitiseSettings(body, existing);
          await env.NETLOCK.put(keySettings(childId), JSON.stringify(settings));
          const event = sanitiseEvent({ kind: "parent", detail: "Settings changed by a parent." });
          if (event) await appendEvent(env, childId, event);
          // A settings write made as part of answering a child request can ask
          // for no extra push; the request answer already sends one.
          if (body.quiet !== true) {
            await notifyChild(env, ctx, childId, {
              title: "Settings changed by a parent",
              body: "Open Netlock to apply the new settings.",
              data: { kind: "settings", childId },
            });
          }
          return ok({ settings });
        }
      }

      // Parent: save a copy of this child's settings, or restore one.
      if (action === "backup" && method === "POST") {
        const body = await readJson(request);
        const existing = await env.NETLOCK.get(keySettings(childId), "json");
        const stored = await env.NETLOCK.get(keyBackups(childId), "json");
        const list = Array.isArray(stored) ? stored : [];
        const backup = {
          id: randomToken().slice(0, 12),
          name: cleanName(body.name, "Backup").slice(0, 40),
          at: Date.now(),
          settings: fullSettings(existing),
        };
        const backups = [backup, ...list].slice(0, MAX_BACKUPS);
        await env.NETLOCK.put(keyBackups(childId), JSON.stringify(backups));
        return ok({ backup, backups });
      }
      if (action === "restore" && method === "POST") {
        const body = await readJson(request);
        const backupId = String(body.backupId ?? "").trim();
        const stored = await env.NETLOCK.get(keyBackups(childId), "json");
        const list = Array.isArray(stored) ? stored : [];
        const backup = list.find((item) => item && item.id === backupId);
        if (!backup) return fail("That backup was not found.", 404);
        const existing = await env.NETLOCK.get(keySettings(childId), "json");
        const settings = {
          ...fullSettings(backup.settings),
          version: Number(existing?.version || 0) + 1,
          updatedAt: Date.now(),
        };
        await env.NETLOCK.put(keySettings(childId), JSON.stringify(settings));
        const event = sanitiseEvent({ kind: "parent", detail: `Settings restored from backup: ${backup.name}.` });
        if (event) await appendEvent(env, childId, event);
        await notifyChild(env, ctx, childId, {
          title: "Settings restored by a parent",
          body: "Open Netlock to apply the restored settings.",
          data: { kind: "settings", childId },
        });
        return ok({ settings: fullSettings(settings), backups: list });
      }

      // Answers a change request the child phone sent as an event (for
      // example a PIN-gated setting the child asked a parent to change).
      if (action === "event-request" && method === "POST") {
        const body = await readJson(request);
        const eventId = String(body.eventId ?? "").trim();
        const allow = body.allow === true;
        const stored = await env.NETLOCK.get(keyEvents(childId), "json");
        const list = Array.isArray(stored) ? stored : [];
        const index = list.findIndex((item) => item && item.id === eventId && item.kind === "request");
        if (index < 0) return fail("That request was not found.", 404);
        if (list[index].decision) {
          return json({ error: "This request was already answered.", event: list[index] }, 409, env, request);
        }
        const answered = {
          ...list[index],
          decision: allow ? "allowed" : "denied",
          decidedAt: Date.now(),
        };
        list[index] = answered;
        await env.NETLOCK.put(keyEvents(childId), JSON.stringify(list));
        await notifyChild(env, ctx, childId, {
          title: allow ? "Request accepted" : "Request declined",
          body: allow
            ? "Your parent accepted your request. Open Netlock to continue."
            : "Your parent declined your request.",
          data: { kind: "request-answer", childId },
        });
        return ok({ event: answered });
      }

      if (action === "request" && method === "POST") {
        const body = await readJson(request);
        const requests = await loadRequests(env, childId);
        const index = requests.findIndex((item) => item && item.id === String(body.id ?? ""));
        if (index < 0) return fail("That request was not found.", 404);
        const siteRequest = requests[index];
        if (siteRequest.state !== "open") {
          return json({ error: "This request was already answered.", request: siteRequest }, 409, env, request);
        }
        const allow = body.allow === true;
        let settings = null;
        if (allow) {
          const existing = await env.NETLOCK.get(keySettings(childId), "json");
          const current = fullSettings(existing);
          const domain = normaliseDomain(siteRequest.domain);
          if (!domain) return fail("That request has no valid site.", 400);
          const minutes = Number(body.minutes);
          let until = null;
          if (body.minutes !== null && body.minutes !== undefined) {
            if (!Number.isFinite(minutes) || minutes <= 0) return fail("Send a positive number of minutes, or null for always.", 400);
            until = Date.now() + Math.floor(minutes) * 60 * 1000;
          }
          const allowList = current.allow.filter((entry) => entry.domain !== domain);
          if (allowList.length >= MAX_ALLOW) allowList.shift();
          allowList.push({ domain, until });
          settings = {
            ...current,
            allow: allowList,
            version: (Number(existing?.version) || 0) + 1,
            updatedAt: Date.now(),
          };
          await env.NETLOCK.put(keySettings(childId), JSON.stringify(settings));
          siteRequest.state = "allowed";
          siteRequest.until = until;
        } else {
          siteRequest.state = "denied";
          siteRequest.until = null;
        }
        siteRequest.decidedAt = Date.now();
        requests[index] = siteRequest;
        await env.NETLOCK.put(keyRequests(childId), JSON.stringify(requests));
        const event = sanitiseEvent({
          kind: "request",
          detail: allow ? `${siteRequest.domain} was allowed by a parent.` : `${siteRequest.domain} was denied by a parent.`,
        });
        if (event) await appendEvent(env, childId, event);
        await notifyChild(env, ctx, childId, {
          title: allow ? "Site allowed" : "Site request denied",
          body: allow ? `${siteRequest.domain} is now allowed on this phone.` : `${siteRequest.domain} was not allowed.`,
          data: { kind: "request", childId },
        });
        return ok({ request: siteRequest, settings: settings || fullSettings(await env.NETLOCK.get(keySettings(childId), "json")) });
      }

      // A parent sets a new PIN for the child phone. The PIN waits under its
      // own key until the child phone syncs, applies it and acknowledges it.
      if (action === "pin" && method === "POST") {
        const body = await readJson(request);
        const pin = String(body.pin ?? "").trim();
        if (!/^\d{6}$/.test(pin)) return fail("Enter a 6-digit PIN.", 400);
        await env.NETLOCK.put(keyChildPin(childId), JSON.stringify({ pin, at: Date.now() }), {
          expirationTtl: 24 * 60 * 60,
        });
        const event = sanitiseEvent({ kind: "parent", detail: "Parent changed the child PIN." });
        if (event) await appendEvent(env, childId, event);
        await notifyChild(env, ctx, childId, {
          title: "PIN changed by a parent",
          body: "Open Netlock to apply the new PIN.",
          data: { kind: "settings", childId },
        });
        return ok({ ok: true });
      }

      if (action === "unlink" && method === "POST") {
        await env.NETLOCK.delete(keyMember(session.familyId, childId));
        await removeFamilyChild(env, session.familyId, childId);
        await deleteChild(env, childId);
        await notifyChild(env, ctx, childId, {
          title: "Unlinked from parent",
          body: "A parent removed this phone from the family link.",
          data: { kind: "unlink", childId },
        });
        return ok({ ok: true });
      }

      return fail("Not found.", 404);
    }

    // Child phone pulls its link state and settings.
    if (path === "/sync" && method === "GET") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const { childId, meta } = auth;
      const familyId = meta.familyId;
      const linked = !!familyId && !!(await env.NETLOCK.get(keyMember(familyId, childId), "json"));
      const [settingsRaw, requestsRaw, family, pinRaw] = await Promise.all([
        env.NETLOCK.get(keySettings(childId), "json"),
        loadRequests(env, childId),
        linked ? env.NETLOCK.get(keyFamily(familyId), "json") : Promise.resolve(null),
        env.NETLOCK.get(keyChildPin(childId), "json"),
      ]);
      const settings = fullSettings(settingsRaw);
      const pendingPin = typeof pinRaw?.pin === "string" && /^\d{6}$/.test(pinRaw.pin) ? pinRaw.pin : null;
      return ok({
        linked,
        name: meta.name,
        parentName: linked ? family?.name || "Parent phone" : null,
        linkedAt: meta.linkedAt || 0,
        settings,
        settingsVersion: settings.version || 0,
        requests: requestsRaw,
        pendingPin,
        serverTime: Date.now(),
      });
    }

    // Child phone reports its current state.
    if (path === "/status" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const { childId, meta } = auth;
      const existing = await env.NETLOCK.get(keyStatus(childId), "json");
      const body = await readJson(request);
      const status = sanitiseStatus(body);
      await recordDailyStatus(env, childId, existing, status);
      // KV allows only 1,000 writes a day on the free plan. A status write
      // every sync would use that up with one phone. Write at once when the
      // state changes, otherwise refresh the heartbeat every 15 minutes.
      const core = (value) => JSON.stringify({
        running: !!value.running,
        paused: !!value.paused,
        revoked: !!value.revoked,
        pinSet: !!value.pinSet,
        canary: value.canary || "unknown",
        appVersion: value.appVersion || "",
        deviceName: value.deviceName || "",
        deviceModel: value.deviceModel || "",
      });
      const unchanged = existing && core(existing) === core(status);
      const fresh = existing && existing.lastSeen && Date.now() - existing.lastSeen < 15 * 60 * 1000;
      if (unchanged && fresh) {
        return ok({ ok: true, throttled: true });
      }
      await env.NETLOCK.put(keyStatus(childId), JSON.stringify(status));
      // Keep the device name and model the child phone reports, so a parent
      // phone always sees which phone it is looking at. auth already read meta.
      if (meta) {
        let changed = false;
        if (status.deviceModel && meta.model !== status.deviceModel) {
          meta.model = status.deviceModel;
          changed = true;
        }
        if (status.deviceName && meta.deviceName !== status.deviceName) {
          // Older iPhones reported the generic word "iPhone" as their name.
          // When the child name is still that default (not a parent rename),
          // replace it with the real model name now reported by the phone.
          const genericNames = ["", "iPhone", "iPad", "iPod touch", "My iPhone", "Android phone", "Child phone"];
          const oldDevice = meta.deviceName || "";
          if ((genericNames.includes(meta.name || "") || meta.name === oldDevice) && meta.name !== status.deviceName) {
            meta.name = status.deviceName;
          }
          meta.deviceName = status.deviceName;
          changed = true;
        }
        if (changed) await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
      }
      return ok({ ok: true });
    }

    // Child phone reports the apps installed on it, so the parent can choose
    // which ones to block. The parent never sends Screen Time tokens: it sends
    // bundle ids back, and the child phone makes the tokens itself.
    if (path === "/apps" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const body = await readJson(request);
      const apps = sanitiseInstalledApps(body.apps);
      const existing = await env.NETLOCK.get(keyApps(auth.childId), "json");
      const same = existing && JSON.stringify(existing.apps || []) === JSON.stringify(apps);
      if (!same) {
        await env.NETLOCK.put(keyApps(auth.childId), JSON.stringify({ apps, at: Date.now() }));
      }
      return ok({ ok: true, count: apps.length });
    }

    // Child phone registers its push token.
    if (path === "/push" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const body = await readJson(request);
      const platform = ["ios", "android"].includes(body.platform) ? body.platform : "";
      const token = String(body.token ?? "").trim().slice(0, 512);
      if (!platform || !token) return fail("Send platform and push token.", 400);
      await env.NETLOCK.put(keyChildPush(auth.childId), JSON.stringify({ platform, token, at: Date.now() }));
      return ok({ ok: true });
    }
    if (path === "/push" && method === "DELETE") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      await env.NETLOCK.delete(keyChildPush(auth.childId));
      return ok({ ok: true });
    }

    // The child phone applied the new PIN from its parent. Drop the pending
    // PIN now, so it is not kept on the server after it has been used.
    if (path === "/pin/ack" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      await env.NETLOCK.delete(keyChildPin(auth.childId));
      return ok({ ok: true });
    }

    // Child phone asks its parent for a blocked site.
    if (path === "/request" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const { childId, meta } = auth;
      if (!meta.familyId || !(await env.NETLOCK.get(keyMember(meta.familyId, childId), "json"))) {
        return fail("This child is not linked.", 404);
      }
      const body = await readJson(request);
      const domain = normaliseDomain(body.domain);
      if (!domain) return fail("Enter a site name like example.com.", 400);
      const note = String(body.note ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, 140);
      const requests = await loadRequests(env, childId);
      const open = requests.filter((item) => item && item.state === "open");
      if (open.length >= MAX_OPEN_REQUESTS) {
        return fail("You already have open requests. Wait for a parent to answer.", 429);
      }
      if (open.some((item) => item.domain === domain)) {
        return fail("You already asked for that site.", 409);
      }
      const siteRequest = {
        id: randomToken().slice(0, 12),
        domain,
        note,
        state: "open",
        at: Date.now(),
        decidedAt: null,
        until: null,
      };
      const next = [siteRequest, ...requests].slice(0, MAX_REQUESTS);
      await env.NETLOCK.put(keyRequests(childId), JSON.stringify(next));
      await bumpDaily(env, childId, "requests");
      await notifyParents(env, ctx, meta.familyId, {
        title: `${meta.name} asks for ${domain}`,
        body: note || "Tap to allow or deny this site.",
        data: { kind: "request", childId, eventId: siteRequest.id },
        category: "NETLOCK_REQUEST",
      });
      return ok({ request: siteRequest });
    }

    // Child phone reports something the parent should know about: a change
    // done on the child phone, a wrong PIN, or protection trouble.
    if (path === "/event" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const { childId, meta } = auth;
      if (!meta.familyId) return fail("This child is not linked.", 404);
      const body = await readJson(request);
      const event = sanitiseEvent(body);
      if (!event) return fail("Enter an event detail.", 400);
      const result = await appendEvent(env, childId, event);
      if (!result.deduped) {
        await bumpDaily(env, childId, "events");
        const titleByKind = {
          pin: "Wrong PIN entered",
          setting: "Setting changed on the child phone",
          tamper: "Protection trouble",
          request: "Change request from child",
          unlink: "Unlink request from child",
          parent: "Settings changed by a parent",
        };
        await notifyParents(env, ctx, meta.familyId, {
          title: `${meta.name}: ${titleByKind[event.kind] || "Child phone activity"}`,
          body: event.detail,
          data: { kind: event.kind, childId, eventId: event.id },
          category: event.kind === "request" || event.kind === "unlink" ? "NETLOCK_REQUEST" : undefined,
        });
      }
      return ok({ ok: true, event: result.event, deduped: result.deduped || undefined });
    }

    // Child phone asks to end the link. The parent phone confirms from its own
    // app, so a child phone cannot silently drop off the family.
    if (path === "/unlink" && method === "POST") {
      const auth = await childAuth(env, request, url);
      if (!auth) return fail("This link is not valid any more.", 401);
      const { childId, meta } = auth;
      if (!meta.familyId || !(await env.NETLOCK.get(keyMember(meta.familyId, childId), "json"))) {
        return fail("This child is not linked.", 404);
      }
      const event = sanitiseEvent({
        kind: "unlink",
        detail: `${meta.name} asked to end the family link. Open the parent app to confirm.`,
      });
      let deduped = false;
      if (event) deduped = (await appendEvent(env, childId, event)).deduped;
      if (!deduped) {
        await notifyParents(env, ctx, meta.familyId, {
          title: `${meta.name} asks to unlink`,
          body: "Open Netlock Parent to confirm or keep the link.",
          data: { kind: "unlink", childId, eventId: event ? event.id : "" },
          category: "NETLOCK_REQUEST",
        });
      }
      return ok({ ok: true, pending: true });
    }

    return fail("Not found.", 404);
}

export default {
  async fetch(request, env, ctx) {
    try {
      return await route(request, env, ctx);
    } catch (error) {
      if (error instanceof PayloadTooLarge) {
        return json({ error: "Request body is too large." }, 413, env, request);
      }
      return json({ error: "Server error." }, 500, env, request);
    }
  },
};
