// Runs the Worker against an in-memory KV store and an in-memory SQLite D1
// stand-in. No network or Cloudflare account needed: node worker/test.mjs
import { pbkdf2Sync, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import worker from "./src/index.js";

// Resend and Brevo are the mail senders. Tests capture calls and read the 6-digit code.
const sentMails = [];
const brevoMails = [];
const realFetch = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  const url = typeof input === "string" ? input : input.url;
  if (url.startsWith("https://api.resend.com/")) {
    const payload = JSON.parse(init?.body || "{}");
    sentMails.push(payload);
    return new Response(JSON.stringify({ id: `test-mail-${sentMails.length}` }), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  }
  if (url.startsWith("https://api.brevo.com/")) {
    const payload = JSON.parse(init?.body || "{}");
    brevoMails.push({ payload, headers: init?.headers || {} });
    return new Response(JSON.stringify({ messageId: `test-brevo-${brevoMails.length}` }), {
      status: 201,
      headers: { "content-type": "application/json" },
    });
  }
  return realFetch(input, init);
};

function lastCodeFor(email, subjectPart) {
  for (let i = sentMails.length - 1; i >= 0; i -= 1) {
    const mail = sentMails[i];
    if (!Array.isArray(mail.to) || !mail.to.includes(email)) continue;
    if (subjectPart && !String(mail.subject || "").includes(subjectPart)) continue;
    const match = String(mail.text || "").match(/\b(\d{6})\b/);
    if (match) return match[1];
  }
  return null;
}

const SCHEMA = readFileSync(new URL("./schema.sql", import.meta.url), "utf8");

class MemoryD1Statement {
  constructor(db, sql, params = []) {
    this.db = db;
    this.sql = sql;
    this.params = params;
  }
  bind(...params) {
    return new MemoryD1Statement(this.db, this.sql, params);
  }
  async run() {
    const info = this.db.prepare(this.sql).run(...this.params);
    return {
      success: true,
      meta: { changes: Number(info.changes || 0), last_row_id: Number(info.lastInsertRowid || 0) },
    };
  }
  async first() {
    const row = this.db.prepare(this.sql).get(...this.params);
    return row ? { ...row } : null;
  }
  async all() {
    const rows = this.db.prepare(this.sql).all(...this.params);
    return { success: true, results: rows.map((row) => ({ ...row })), meta: {} };
  }
}

class MemoryD1 {
  constructor() {
    this.db = new DatabaseSync(":memory:");
    this.db.exec(SCHEMA);
  }
  prepare(sql) {
    return new MemoryD1Statement(this.db, sql);
  }
  async batch(statements) {
    this.db.exec("BEGIN");
    try {
      const results = [];
      for (const statement of statements) results.push(await statement.run());
      this.db.exec("COMMIT");
      return results;
    } catch (error) {
      this.db.exec("ROLLBACK");
      throw error;
    }
  }
}

function makeOwnerHash(password, iterations = 10000) {
  const salt = randomBytes(16);
  const hash = pbkdf2Sync(password, salt, iterations, 32, "sha256");
  return `pbkdf2_sha256$${iterations}$${salt.toString("hex")}$${hash.toString("hex")}`;
}

const OWNER_PASSWORD = "test-owner-password-long-enough";
const OWNER_HASH = makeOwnerHash(OWNER_PASSWORD);
const OWNER_HASH_2 = makeOwnerHash("a-different-owner-password-long");

class MemoryKV {
  constructor() {
    this.store = new Map();
  }
  async get(key, type) {
    const entry = this.store.get(key);
    if (!entry) return null;
    if (entry.expiresAt && entry.expiresAt < Date.now()) {
      this.store.delete(key);
      return null;
    }
    if (type === "json") return JSON.parse(entry.value);
    return entry.value;
  }
  async put(key, value, options = {}) {
    const expiresAt = options.expirationTtl
      ? Date.now() + options.expirationTtl * 1000
      : 0;
    this.store.set(key, { value, expiresAt });
  }
  async delete(key) {
    this.store.delete(key);
  }
  async list({ prefix = "", cursor, limit = 1000 } = {}) {
    const names = [...this.store.keys()]
      .filter((key) => key.startsWith(prefix))
      .sort();
    const start = cursor ? Number(cursor) : 0;
    const page = names.slice(start, start + limit);
    const done = start + limit >= names.length;
    return {
      keys: page.map((name) => ({ name })),
      list_complete: done,
      cursor: done ? undefined : String(start + limit),
    };
  }
}

const env = {
  NETLOCK: new MemoryKV(),
  ADMIN_DB: new MemoryD1(),
  OWNER_PASSWORD_HASH: OWNER_HASH,
  RESEND_API_KEY: "test-resend-key",
  MAIL_FROM: "Netlock <test@netlock.local>",
};
let failures = 0;
const pending = [];
const ctx = { waitUntil(promise) { pending.push(promise); } };

function check(name, condition, detail = "") {
  if (condition) {
    console.log(`ok   ${name}`);
  } else {
    failures += 1;
    console.log(`FAIL ${name} ${detail}`);
  }
}

async function call(method, path, { body, token, headers = {}, ip = "1.1.1.1", useEnv = env } = {}) {
  const all = { "cf-connecting-ip": ip, ...headers };
  if (body !== undefined) all["content-type"] = "application/json";
  if (token) all.authorization = `Bearer ${token}`;
  const request = new Request(`https://worker.test${path}`, {
    method,
    headers: all,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const response = await worker.fetch(request, useEnv, ctx);
  const data = await response.json().catch(() => ({}));
  await Promise.all(pending.splice(0));
  return { status: response.status, data, headers: response.headers };
}

function childHeaders(child) {
  return { authorization: `Bearer ${child.secret}`, "x-child-id": child.childId };
}

async function childCall(method, path, child, body, extra = {}) {
  return call(method, path, { body, headers: childHeaders(child), ...extra });
}

let authIpCounter = 0;
function authIp() {
  authIpCounter += 1;
  return `20.0.${Math.floor(authIpCounter / 250)}.${(authIpCounter % 250) + 1}`;
}

async function signUp(email, password, { token, ip, name, useEnv } = {}) {
  const body = { email, password };
  if (name) body.name = name;
  return call("POST", "/auth/signup", { body, token, ip: ip || authIp(), useEnv });
}

async function signUpVerified(email, password, { token, ip, name, useEnv } = {}) {
  const res = await signUp(email, password, { token, ip, name, useEnv });
  if (res.status !== 200) return res;
  const code = lastCodeFor(email, "verification");
  return call("POST", "/auth/verify", { body: { email, code }, ip: ip || authIp(), useEnv });
}

let startIpCounter = 0;
async function startChild(name) {
  startIpCounter += 1;
  const res = await call("POST", "/pair/start", {
    body: { name, platform: "ios", model: "iPhone" },
    ip: `10.0.0.${startIpCounter}`,
  });
  return res.data;
}

// DNS profile route is public and serves an installable profile.
const profileRes = await worker.fetch(
  new Request("https://worker.test/profile/netlock-dns.mobileconfig"),
  env,
  ctx
);
const profileText = await profileRes.text();
check(
  "DNS profile downloads without auth",
  profileRes.status === 200 &&
    (profileRes.headers.get("content-type") || "").includes("x-apple-aspen-config") &&
    profileText.includes("com.apple.dnsSettings.managed") &&
    profileText.includes("https://family.cloudflare-dns.com/dns-query")
);

// The DNS profile with a phone token uses Netlock's filtered resolver and
// blocks that phone's custom sites, words, bypass hosts and blocked CNAMEs.
{
  const PROFILE_TOKEN = "a1b2c3d4e5f60718293a4b5c6d7e8f90";
  const queryFor = (name, type = 1) => {
    const labels = [];
    for (const label of name.split(".")) {
      labels.push(label.length, ...[...label].map((c) => c.charCodeAt(0)));
    }
    labels.push(0);
    const bytes = new Uint8Array(12 + labels.length + 4);
    bytes[0] = 0x12;
    bytes[1] = 0x34;
    bytes[2] = 0x01;
    bytes[5] = 1;
    bytes.set(labels, 12);
    const off = 12 + labels.length;
    bytes[off] = type >> 8;
    bytes[off + 1] = type & 0xff;
    bytes[off + 3] = 1;
    return bytes;
  };
  const toBase64Url = (bytes) => Buffer.from(bytes).toString("base64url");
  const questionEnd = (bytes) => {
    let pos = 12;
    while (bytes[pos] !== 0) pos += 1 + bytes[pos];
    return pos + 1 + 4;
  };
  const answerResponse = (query, answers = []) => {
    const qend = questionEnd(query);
    const total = qend + answers.reduce((sum, a) => sum + a.length, 0);
    const out = new Uint8Array(total);
    out.set(query.slice(0, qend), 0);
    out[2] = 0x81;
    out[3] = 0x80;
    out[6] = 0;
    out[7] = answers.length;
    let pos = qend;
    for (const answer of answers) {
      out.set(answer, pos);
      pos += answer.length;
    }
    return out;
  };
  const cnameAnswer = (target) => {
    const rdata = [];
    for (const label of target.split(".")) rdata.push(label.length, ...[...label].map((c) => c.charCodeAt(0)));
    rdata.push(0);
    const bytes = new Uint8Array(12 + rdata.length);
    bytes[0] = 0xc0;
    bytes[1] = 0x0c;
    bytes[3] = 5;
    bytes[5] = 1;
    bytes[9] = 60;
    bytes[11] = rdata.length;
    bytes.set(rdata, 12);
    return bytes;
  };
  const rcodeOf = (bytes) => bytes[3] & 0x0f;

  const badRules = await call("POST", "/profile/rules", { body: { token: "short", domains: [] } });
  check("profile rules need a valid token", badRules.status === 400);

  const storedRules = await call("POST", "/profile/rules", {
    body: {
      token: PROFILE_TOKEN,
      domains: ["blocksite.example", "https://www.dup.example/path", "spotify.com"],
      keywords: ["customword"],
      allowedSites: [{ domain: "oksite.example", until: null }, { domain: "expired.example", until: 1 }],
    },
  });
  check("profile rules upload without auth", storedRules.status === 200 && storedRules.data.domains === 3);

  const tokenProfile = await worker.fetch(
    new Request(`https://worker.test/profile/netlock-dns.mobileconfig?t=${PROFILE_TOKEN}`),
    env,
    ctx
  );
  const tokenProfileText = await tokenProfile.text();
  check(
    "profile with token falls back to Cloudflare when NextDNS is not set",
    tokenProfile.status === 200 &&
      tokenProfileText.includes("<string>https://family.cloudflare-dns.com/dns-query</string>") &&
      !tokenProfileText.includes("worker.test/dns-query")
  );

  const doh = (name, token = PROFILE_TOKEN) => {
    const query = queryFor(name);
    const qs = `dns=${encodeURIComponent(toBase64Url(query))}${token ? `&t=${token}` : ""}`;
    return worker.fetch(new Request(`https://worker.test/dns-query?${qs}`), env, ctx);
  };
  const answerBytes = async (response) => new Uint8Array(await response.arrayBuffer());

  const blockedSite = await doh("blocksite.example");
  check(
    "DoH blocks a custom site",
    blockedSite.headers.get("content-type") === "application/dns-message" &&
      rcodeOf(await answerBytes(blockedSite)) === 3
  );
  const blockedSub = await doh("a.b.blocksite.example");
  check("DoH blocks a subdomain of a custom site", rcodeOf(await answerBytes(blockedSub)) === 3);
  const blockedWord = await doh("mycustomword.example");
  check("DoH blocks a custom keyword host", rcodeOf(await answerBytes(blockedWord)) === 3);
  const blockedDefault = await doh("somepornsite.example");
  check("DoH blocks a built-in keyword host", rcodeOf(await answerBytes(blockedDefault)) === 3);
  const blockedBypass = await doh("dns.google", "");
  check("DoH blocks a DNS bypass host without a token", rcodeOf(await answerBytes(blockedBypass)) === 3);
  const blockedBypassSafe = await doh("dns.google.com", "");
  check("DoH blocks a DNS bypass host under a safe domain", rcodeOf(await answerBytes(blockedBypassSafe)) === 3);
  const blockedCustomSafe = await doh("spclient.wg.spotify.com");
  check(
    "DoH blocks a custom site under a safe service domain",
    rcodeOf(await answerBytes(blockedCustomSafe)) === 3
  );

  const bundledHosts = readFileSync(new URL("../IOS/NetlockVPN/blocklist.txt", import.meta.url), "utf8")
    .split("\n")
    .map((line) => line.trim().toLowerCase())
    .filter((line) => line && !line.startsWith("#"));
  const bundledHost = bundledHosts[Math.floor(bundledHosts.length / 2)];
  const blockedBundled = await doh(bundledHost, "");
  check("DoH blocks a host from the bundled list", rcodeOf(await answerBytes(blockedBundled)) === 3);
  const blockedBundledSub = await doh(`sub.${bundledHost}`, "");
  check("DoH blocks a subdomain of a bundled host", rcodeOf(await answerBytes(blockedBundledSub)) === 3);

  const markerReply = await answerBytes(await doh("netlock-profile.netlock.invalid", ""));
  check(
    "DoH answers the Worker marker with 0.0.0.0",
    rcodeOf(markerReply) === 0 &&
      ((markerReply[6] << 8) | markerReply[7]) === 1 &&
      markerReply.slice(-4).every((b) => b === 0)
  );

  const realFetch = globalThis.fetch;
  let upstreamAnswers = [];
  const seenUpstream = [];
  globalThis.fetch = async (input, init) => {
    const bytes = new Uint8Array(init.body);
    seenUpstream.push(Buffer.from(bytes).toString("base64url"));
    return new Response(answerResponse(bytes, upstreamAnswers), {
      status: 200,
      headers: { "content-type": "application/dns-message" },
    });
  };
  try {
    upstreamAnswers = [];
    const clean = await doh("example.com");
    const cleanBytes = await answerBytes(clean);
    check("DoH forwards a clean name to Cloudflare for Families", clean.status === 200 && rcodeOf(cleanBytes) === 0 && seenUpstream.length === 1);

    const youtubeMusic = await doh("music.youtube.com");
    check("DoH lets YouTube Music through", rcodeOf(await answerBytes(youtubeMusic)) === 0);
    const youtubeAds = await doh("ads.youtube.com");
    check("DoH lets YouTube ad host through", rcodeOf(await answerBytes(youtubeAds)) === 0);

    const allowedSite = await doh("oksite.example");
    check("DoH lets an allowed site pass", rcodeOf(await answerBytes(allowedSite)) === 0);
    const beforePass = seenUpstream.length;
    const keywordAllowed = await doh("oksite.example");
    check("DoH re-checks allowed sites on every query", seenUpstream.length === beforePass + 1 && rcodeOf(await answerBytes(keywordAllowed)) === 0);
    const appStore = await doh("mzstatic.com");
    check("DoH keeps the App Store install hosts open", rcodeOf(await answerBytes(appStore)) === 0);

    upstreamAnswers = [cnameAnswer("blocksite.example")];
    const hidden = await doh("tracker.example");
    check("DoH refuses a clean name that points at a blocked host", rcodeOf(await answerBytes(hidden)) === 3);

    const gamblingHosts = readFileSync(new URL("../IOS/NetlockVPN/gambling.txt", import.meta.url), "utf8")
      .split("\n")
      .map((line) => line.trim().toLowerCase())
      .filter((line) => line && !line.startsWith("#"));
    upstreamAnswers = [];
    const gamblingHost = gamblingHosts[Math.floor(gamblingHosts.length / 2)];
    const blockedGambling = await doh(gamblingHost, PROFILE_TOKEN);
    check("DoH blocks a gambling host by default", rcodeOf(await answerBytes(blockedGambling)) === 3);
    await call("POST", "/profile/rules", {
      body: {
        token: PROFILE_TOKEN,
        domains: ["blocksite.example"],
        keywords: ["customword"],
        allowedSites: [{ domain: "oksite.example", until: null }],
        gambling: false,
      },
    });
    const openGambling = await doh(gamblingHost, PROFILE_TOKEN);
    check(
      "DoH lets a gambling host pass when the phone turned the gambling filter off",
      rcodeOf(await answerBytes(openGambling)) === 0
    );
  } finally {
    globalThis.fetch = realFetch;
  }
}

// 1. Pair first child. A parent must sign up first; claiming without an
// account is refused.
const childA = await startChild("Mia's iPhone");
check("pair start returns code and secret", childA.code?.length === 8 && !!childA.secret && !!childA.childId);

const signedOutClaim = await call("POST", "/pair/claim", { body: { code: childA.code }, ip: "2.2.2.2" });
check("claim without a signed-in parent is refused", signedOutClaim.status === 403);

const firstParent = await signUpVerified("mum@example.com", "test-password-1", { ip: authIp(), name: "Mum's iPhone" });
check("first parent signs up and verifies", firstParent.status === 200 && !!firstParent.data.token && firstParent.data.children.length === 0);

const badCode = await call("POST", "/pair/claim", { body: { code: "ZZZZZZZZ" }, token: firstParent.data.token, ip: "2.2.2.2" });
check("wrong code is refused", badCode.status === 404);

const claimA = await call("POST", "/pair/claim", {
  body: { code: childA.code, parentName: "Mum's iPhone" },
  token: firstParent.data.token,
  ip: "2.2.2.2",
});
check("first claim returns token and child", claimA.status === 200 && claimA.data.token === firstParent.data.token && claimA.data.children.length === 1);
check("claim returns token expiry", claimA.data.expiresAt > Date.now());
const token = claimA.data.token;
const tokenFamilyId = firstParent.data.familyId;

const reuse = await call("POST", "/pair/claim", { body: { code: childA.code }, token, ip: "2.2.2.2" });
check("code works only once", reuse.status === 404);

// 2. Add a second and third child to the same family. The default cap is two,
// so the third place comes from an owner code.
const childB = await startChild("Leo's iPhone");
const claimB = await call("POST", "/pair/claim", {
  body: { code: childB.code, parentName: "Mum's iPhone" },
  token,
  ip: "2.2.2.2",
});
check("second claim keeps the same token and family", claimB.status === 200 && claimB.data.token === token && claimB.data.children.length === 2);

const childC = await startChild("Ana's iPhone");
const thirdAtCap = await call("POST", "/pair/claim", { body: { code: childC.code }, token, ip: "2.2.2.2" });
check("third child is refused at the default cap of two", thirdAtCap.status === 409);
const earlyOwnerLogin = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  ip: "15.0.0.99",
});
const earlyCode = await call("POST", "/owner/codes", {
  token: earlyOwnerLogin.data.token,
  body: { extraChildren: 1, expiresInDays: 30, note: "Early place" },
  ip: "15.0.0.99",
});
const earlyRedeem = await call("POST", "/family/redeem", {
  token,
  body: { code: earlyCode.data.code },
  ip: "2.2.2.9",
});
check(
  "one extra-child code adds a third place",
  earlyRedeem.status === 200 && earlyRedeem.data.maxChildren === 3,
  JSON.stringify(earlyRedeem.data)
);
const claimC = await call("POST", "/pair/claim", { body: { code: childC.code }, token, ip: "2.2.2.2" });
check("third child joins the family", claimC.status === 200 && claimC.data.children.length === 3);

const list = await call("GET", "/children", { token });
check("children list has all three", list.status === 200 && list.data.children.length === 3);
check("children list has no secrets", !JSON.stringify(list.data).includes(childA.secret));
check("children list carries token expiry", list.data.expiresAt > Date.now() && list.data.renewSoon === false);
check("no CORS wildcard by default", !list.headers.get("access-control-allow-origin"));

// 3. Child sync sees the link and the parent name. Header auth is the new way.
const syncA = await childCall("GET", "/sync", childA);
check("child sync works with header auth", syncA.status === 200 && syncA.data.linked === true && syncA.data.parentName === "Mum's iPhone");
check("child sync has default settings", syncA.data.settings.adultFilter === true && syncA.data.settings.version === 1);
check("child sync carries requests", Array.isArray(syncA.data.requests) && syncA.data.requests.length === 0);
const syncLegacy = await call("GET", `/sync?childId=${childA.childId}&secret=${childA.secret}`);
check("secret in the query string is refused", syncLegacy.status === 401);

// 3b. Request body size limit.
const huge = await call("POST", "/pair/start", { body: { name: "x".repeat(70 * 1024) }, ip: "10.9.9.9" });
check("oversized request body is refused with 413", huge.status === 413);
const metaStored = await env.NETLOCK.get(`child:${childA.childId}:meta`, "json");
check("child secret is stored hashed", !JSON.stringify(metaStored).includes(childA.secret) && !!metaStored.secretHash);

// 4. Parent writes settings; version goes up and child sees them.
const save = await call("POST", `/child/${childA.childId}/settings`, {
  token,
  body: {
    adultFilter: true,
    skinMask: false,
    sites: ["games.example.com", "https://Games.example.com/", "bad"],
    allow: [{ domain: "maths.example.com", until: Date.now() + 3600_000 }],
    blockedApps: ["com.burbn.instagram", "com.zhiliaoapp.musically", "com.burbn.instagram", "bad id!", ""],
    quietOn: true,
    quietStart: 20 * 60,
    quietEnd: 6 * 60,
    paused: false,
  },
});
check("settings saved with new version", save.status === 200 && save.data.settings.version === 2);
check("sites are normalised and deduped", JSON.stringify(save.data.settings.sites) === JSON.stringify(["games.example.com"]));
check("allow entry is kept", save.data.settings.allow.length === 1 && save.data.settings.allow[0].domain === "maths.example.com");
check(
  "blocked apps are cleaned and deduped",
  JSON.stringify(save.data.settings.blockedApps) ===
    JSON.stringify(["com.burbn.instagram", "com.zhiliaoapp.musically"])
);

const syncA2 = await childCall("GET", "/sync", childA);
check("child sees new settings", syncA2.data.settings.version === 2 && syncA2.data.settings.skinMask === false && syncA2.data.settings.quietOn === true);
check("child sees blocked apps", syncA2.data.settings.blockedApps.includes("com.burbn.instagram"));

// Parent change is logged and an older version is refused (409).
const stale = await call("POST", `/child/${childA.childId}/settings`, { token, body: { version: 1, skinMask: true } });
check("stale settings write is refused with 409", stale.status === 409 && stale.data.settings.version === 2);
const childAfterSave = await call("GET", `/child/${childA.childId}`, { token });
check("parent settings change is logged as an event", childAfterSave.data.child.events.some((e) => e.kind === "parent"));

// 5. Child status write does not touch settings.
const status = await childCall("POST", "/status", childA, { running: true, paused: false, revoked: false, pinSet: true, queries: 120, blocked: 9, canary: "filtered", appVersion: "1.7" });
check("status accepted", status.status === 200 && status.data.ok === true);

const childRead = await call("GET", `/child/${childA.childId}`, { token });
check("status and settings both survive", childRead.data.child.status.queries === 120 && childRead.data.child.settings.version === 2);

const appsPost = await childCall("POST", "/apps", childA, {
  apps: [
    { id: "com.burbn.instagram", name: "Instagram" },
    { id: "com.burbn.instagram", name: "Instagram again" },
    { id: "com.example.game", name: "" },
    { id: "bad id!", name: "Bad" },
  ],
});
check("child app list accepted", appsPost.status === 200 && appsPost.data.ok === true);
const appsRead = await call("GET", `/child/${childA.childId}`, { token });
check(
  "parent sees cleaned installed apps",
  appsRead.data.child.installedApps.length === 2 &&
    appsRead.data.child.installedApps[0].name === "Instagram" &&
    appsRead.data.child.installedApps[1].id === "com.example.game" &&
    appsRead.data.child.installedApps[1].name === "com.example.game"
);
const appsList = await call("GET", "/children", { token });
const listedApps = appsList.data.children.find((c) => c.childId === childA.childId);
check("children list carries installed apps", listedApps && listedApps.installedApps.length === 2);
const appsBadAuth = await call("POST", `/apps?childId=${childA.childId}&secret=wrong`, { body: { apps: [] } });
check("app list needs the child secret", appsBadAuth.status === 401);

const throttled = await childCall("POST", "/status", childA, { running: true, paused: false, revoked: false, pinSet: true, queries: 999, blocked: 1, canary: "filtered", appVersion: "1.7" });
check("unchanged status is throttled within the heartbeat", throttled.data.throttled === true);
const changedStatus = await childCall("POST", "/status", childA, { running: false, paused: false, revoked: false, pinSet: true, queries: 999, canary: "filtered", appVersion: "1.7" });
check("changed status is written at once", changedStatus.status === 200 && !changedStatus.data.throttled);

// 6. Ownership: another parent family cannot read or change this child.
const otherChild = await startChild("Other child");
const otherParent = await signUpVerified("other-parent@example.com", "test-password-1", { ip: authIp() });
const otherToken = otherParent.data.token;
const otherClaim = await call("POST", "/pair/claim", { body: { code: otherChild.code }, token: otherToken, ip: "3.3.3.3" });
check("another parent account claims its own child", otherClaim.status === 200 && otherClaim.data.familyId !== firstParent.data.familyId);
const peek = await call("GET", `/child/${childA.childId}`, { token: otherToken });
check("other family cannot read the child", peek.status === 404);
const poke = await call("POST", `/child/${childA.childId}/settings`, { token: otherToken, body: { skinMask: true } });
check("other family cannot change the child", poke.status === 404);
const badToken = await call("GET", "/children", { token: "nope" });
check("bad token is refused", badToken.status === 401);

// 7. Child cannot write settings or read another child.
const childWrite = await call("POST", `/child/${childA.childId}/settings`, { body: { skinMask: true } });
check("child without parent token cannot write settings", childWrite.status === 401);
const wrongSecret = await call("GET", "/sync", { headers: { authorization: "Bearer wrong", "x-child-id": childA.childId } });
check("wrong child secret is refused", wrongSecret.status === 401);

// 7b. Parent-controlled extras and child change events.
const childExtras = await startChild("Extra settings child");
const extrasClaim = await call("POST", "/pair/claim", { body: { code: childExtras.code }, token: otherToken, ip: "3.3.3.3" });
check("extra child joins family", extrasClaim.status === 200);
const extrasDefault = await childCall("GET", "/sync", childExtras);
check(
  "new settings fields have defaults",
  extrasDefault.data.settings.dailyLimit === 0 &&
    extrasDefault.data.settings.gamblingFilter === true &&
    extrasDefault.data.settings.keepEssentials === true &&
    extrasDefault.data.settings.allowOtherVPN === false &&
    extrasDefault.data.settings.denyRemoval === true &&
    extrasDefault.data.settings.denyInstalls === true
);
const extrasSave = await call("POST", `/child/${childExtras.childId}/settings`, {
  token: otherToken,
  body: { dailyLimit: 5, gamblingFilter: false, keepEssentials: false, allowOtherVPN: true, denyRemoval: false, denyInstalls: false },
});
check(
  "new settings fields are saved and clamped",
  extrasSave.data.settings.dailyLimit === 15 &&
    extrasSave.data.settings.gamblingFilter === false &&
    extrasSave.data.settings.keepEssentials === false &&
    extrasSave.data.settings.allowOtherVPN === true &&
    extrasSave.data.settings.denyRemoval === false &&
    extrasSave.data.settings.denyInstalls === false
);

const eventPost = await childCall("POST", "/event", childExtras, { kind: "pin", detail: "Someone entered a wrong PIN." });
check("child event accepted", eventPost.status === 200 && eventPost.data.ok === true && !!eventPost.data.event);
const eventDup = await childCall("POST", "/event", childExtras, { kind: "pin", detail: "Someone entered a wrong PIN." });
check("same event is deduped within a minute", eventDup.data.deduped === true);
await childCall("POST", "/event", childExtras, { kind: "setting", detail: "Adult filter was turned off on the child phone." });
const eventRead = await call("GET", `/child/${childExtras.childId}`, { token: otherToken });
const childEvents = eventRead.data.child.events.filter((e) => e.kind !== "parent");
check(
  "parent sees child events newest first",
  childEvents.length === 2 &&
    childEvents[0].detail === "Adult filter was turned off on the child phone."
);
const eventList = await call("GET", "/children", { token: otherToken });
const listedExtra = eventList.data.children.find((c) => c.childId === childExtras.childId);
check("children list carries events", listedExtra && listedExtra.events.filter((e) => e.kind !== "parent").length === 2);
const eventOther = await call("GET", `/child/${childA.childId}`, { token: otherToken });
check("other family cannot read child events", eventOther.status === 404);
const eventAuth = await childCall("POST", "/event", { ...childExtras, secret: "wrong" }, { kind: "pin", detail: "x" });
check("event needs the child secret", eventAuth.status === 401);

// 8. Rename.
const rename = await call("POST", `/child/${childB.childId}/name`, { token, body: { name: "Leo's iPad" } });
check("rename works", rename.status === 200 && rename.data.name === "Leo's iPad");
const list2 = await call("GET", "/children", { token });
check("renamed child shows in list", list2.data.children.some((c) => c.name === "Leo's iPad"));

// 9. Parent unlink removes the child and stops its sync.
const unlink = await call("POST", `/child/${childB.childId}/unlink`, { token });
check("parent unlink works", unlink.status === 200);
const list3 = await call("GET", "/children", { token });
check("unlinked child is gone from list", list3.data.children.length === 2);
const syncB = await childCall("GET", "/sync", childB);
check("unlinked child sync is refused", syncB.status === 401);

// 10. Child unlink is a request to the parent; the link stays until the parent confirms.
const childUnlink = await childCall("POST", "/unlink", childC);
check("child unlink returns pending", childUnlink.status === 200 && childUnlink.data.pending === true);
const list4 = await call("GET", "/children", { token });
check("child stays linked until the parent confirms", list4.data.children.some((c) => c.childId === childC.childId));
const unlinkEvent = list4.data.children.find((c) => c.childId === childC.childId).events.find((e) => e.kind === "unlink");
check("parent sees the unlink request", !!unlinkEvent);
await call("POST", `/child/${childC.childId}/unlink`, { token });
const list4b = await call("GET", "/children", { token });
check("parent confirm removes the child", !list4b.data.children.some((c) => c.childId === childC.childId));

// 10b. Site requests: child asks, parent allows for a time, allow list updates.
const reqStart = await childCall("POST", "/request", childA, { domain: "https://Mathsisfun.com/page", note: "For homework" });
check("child can ask for a site", reqStart.status === 200 && reqStart.data.request.domain === "mathsisfun.com" && reqStart.data.request.state === "open");
const reqId = reqStart.data.request.id;
const reqDup = await childCall("POST", "/request", childA, { domain: "mathsisfun.com" });
check("same open request is refused", reqDup.status === 409);
const syncReq = await childCall("GET", "/sync", childA);
check("child sync shows the open request", syncReq.data.requests.length === 1 && syncReq.data.requests[0].state === "open");
const reqList = await call("GET", `/child/${childA.childId}`, { token });
check("parent sees the request", reqList.data.child.requests.length === 1);
const answer = await call("POST", `/child/${childA.childId}/request`, { token, body: { id: reqId, allow: true, minutes: 30 } });
check(
  "parent allows the request and the allow list updates",
  answer.status === 200 &&
    answer.data.request.state === "allowed" &&
    answer.data.settings.allow.some((e) => e.domain === "mathsisfun.com" && e.until > Date.now()) &&
    answer.data.settings.version === 3
);
const answerAgain = await call("POST", `/child/${childA.childId}/request`, { token, body: { id: reqId, allow: false } });
check("answered request cannot be answered twice", answerAgain.status === 409);
const syncAllowed = await childCall("GET", "/sync", childA);
check("child sees the answer and the new allow entry", syncAllowed.data.requests[0].state === "allowed" && syncAllowed.data.settings.allow.some((e) => e.domain === "mathsisfun.com"));
const reqDenyStart = await childCall("POST", "/request", childA, { domain: "games2.example.com" });
const reqDeny = await call("POST", `/child/${childA.childId}/request`, { token, body: { id: reqDenyStart.data.request.id, allow: false } });
check("parent can deny a request", reqDeny.status === 200 && reqDeny.data.request.state === "denied");
const reqOther = await call("POST", `/child/${childA.childId}/request`, { token: otherToken, body: { id: reqDenyStart.data.request.id, allow: true } });
check("other family cannot answer a request", reqOther.status === 404);
await childCall("POST", "/request", childA, { domain: "a1.example.com" });
await childCall("POST", "/request", childA, { domain: "a2.example.com" });
await childCall("POST", "/request", childA, { domain: "a3.example.com" });
await childCall("POST", "/request", childA, { domain: "a4.example.com" });
await childCall("POST", "/request", childA, { domain: "a5.example.com" });
const reqFull = await childCall("POST", "/request", childA, { domain: "a6.example.com" });
check("open request cap is enforced", reqFull.status === 429);
const reqBadDomain = await childCall("POST", "/request", childA, { domain: "not a site" });
check("invalid request domain is refused", reqBadDomain.status === 400);

// 11. Child sends its current settings on pair start.
const childD = await call("POST", "/pair/start", {
  ip: "10.9.9.9",
  body: {
    name: "D's iPhone",
    platform: "ios",
    settings: { skinMask: false, sites: ["school.example.com"], quietOn: true, quietStart: 600, quietEnd: 420 },
  },
});
const syncD = await childCall("GET", "/sync", childD.data);
check(
  "initial settings from the child are kept",
  syncD.data.settings.skinMask === false &&
    syncD.data.settings.sites[0] === "school.example.com" &&
    syncD.data.settings.quietStart === 600
);

// 12. Moving a child to another family removes it from the old family.
const childE = await startChild("E's iPhone");
const familyOneAcc = await signUpVerified("family-one@example.com", "test-password-1", { ip: authIp() });
const familyOne = await call("POST", "/pair/claim", { body: { code: childE.code }, token: familyOneAcc.data.token, ip: "6.6.6.6" });
const familyTwoChild = await startChild("F's iPhone");
const familyTwoAcc = await signUpVerified("family-two@example.com", "test-password-1", { ip: authIp() });
const familyTwo = await call("POST", "/pair/claim", { body: { code: familyTwoChild.code }, token: familyTwoAcc.data.token, ip: "7.7.7.7" });
const moveCode = "ABCDEFGH";
await env.NETLOCK.put(`pair:${moveCode}`, JSON.stringify({ childId: childE.childId, expiresAt: Date.now() + 600_000 }));
const move = await call("POST", "/pair/claim", { body: { code: moveCode }, token: familyTwo.data.token, ip: "7.7.7.7" });
check("child moves to the new family", move.status === 200);
const oldRead = await call("GET", `/child/${childE.childId}`, { token: familyOne.data.token });
check("old family can no longer read the moved child", oldRead.status === 404);
const newRead = await call("GET", `/child/${childE.childId}`, { token: familyTwo.data.token });
check("new family can read the moved child", newRead.status === 200);

// 12b. Parent accounts: sign up, verify by email code, sign in.
const accountEmail = "parent@example.com";
const accountPassword = "correct-horse-9";
const badSignup = await signUp("not-an-email", accountPassword);
check("signup needs a valid email", badSignup.status === 400);
const weakSignup = await signUp("weak@example.com", "short");
check("signup needs an 8-character password", weakSignup.status === 400);
const signup = await signUp(accountEmail, accountPassword);
check("signup creates an account and mails a 6-digit code", signup.status === 200 && signup.data.verifyRequired === true && !!lastCodeFor(accountEmail, "verification"));
const duplicateSignup = await signUp(accountEmail, accountPassword);
check("signup refuses an existing email", duplicateSignup.status === 409);
const earlyLogin = await call("POST", "/auth/login", { body: { email: accountEmail, password: accountPassword }, ip: authIp() });
check("login before verify asks for the code", earlyLogin.status === 403 && earlyLogin.data.verifyRequired === true && !!lastCodeFor(accountEmail, "verification"));
const wrongCode = await call("POST", "/auth/verify", { body: { email: accountEmail, code: "000000" }, ip: authIp() });
check("wrong verify code is refused", wrongCode.status === 400);
const resend = await call("POST", "/auth/resend", { body: { email: accountEmail }, ip: authIp() });
check("resend always answers ok", resend.status === 200 && resend.data.ok === true);
const verifyCode = lastCodeFor(accountEmail, "verification");
const verified = await call("POST", "/auth/verify", { body: { email: accountEmail, code: verifyCode }, ip: authIp() });
check("verify email signs the phone in", verified.status === 200 && !!verified.data.token && !!verified.data.familyId && Array.isArray(verified.data.children));
const verifyAgain = await call("POST", "/auth/verify", { body: { email: accountEmail, code: verifyCode }, ip: authIp() });
check("a verified email cannot be verified again", verifyAgain.status === 409);
const wrongLogin = await call("POST", "/auth/login", { body: { email: accountEmail, password: "wrong-password" }, ip: authIp() });
check("wrong password is refused", wrongLogin.status === 401);
const login = await call("POST", "/auth/login", { body: { email: accountEmail, password: accountPassword }, ip: authIp() });
check("login signs in on a second phone", login.status === 200 && !!login.data.token && login.data.familyId === verified.data.familyId && login.data.token !== verified.data.token);
const loginList = await call("GET", "/children", { token: login.data.token });
check("second signed-in phone sees the same family", loginList.status === 200 && loginList.data.accountEmail === accountEmail);
const oldJoin = await call("POST", "/family/join", { body: { code: "ABCDEFGH" }, ip: "8.8.8.8" });
check("the old join route is gone", oldJoin.status === 410);

// 12c. Parent token refresh and revoke.
const refreshed = await call("POST", "/parent/refresh", { token: login.data.token });
check("parent token refresh returns a new token", refreshed.status === 200 && refreshed.data.token && refreshed.data.token !== login.data.token);
const oldStill = await call("GET", "/children", { token: login.data.token });
check("old token works briefly after refresh", oldStill.status === 200);
const newWorks = await call("GET", "/children", { token: refreshed.data.token });
check("new token works", newWorks.status === 200);
const revoke = await call("POST", "/parent/revoke", { token: refreshed.data.token });
check("revoke works", revoke.status === 200);
const revoked = await call("GET", "/children", { token: refreshed.data.token });
check("revoked token is refused", revoked.status === 401);

// 12c2. Signing out the last parent phone unlinks the family's children.
const signOutAcc = await signUpVerified("sign-out@example.com", "test-password-1", { ip: authIp() });
const signOutChild = await startChild("Sign-out child");
const signOutClaim = await call("POST", "/pair/claim", {
  body: { code: signOutChild.code },
  token: signOutAcc.data.token,
  ip: "5.5.5.5",
});
check("child links before sign out", signOutClaim.status === 200);
const signOutRevoke = await call("POST", "/parent/revoke", { token: signOutAcc.data.token });
check("sign out ends the parent session", signOutRevoke.status === 200);
const afterSignOutSync = await childCall("GET", "/sync", signOutChild);
check("child is unlinked when the last parent signs out", afterSignOutSync.status === 401);
const signOutLogin = await call("POST", "/auth/login", {
  body: { email: "sign-out@example.com", password: "test-password-1" },
  ip: authIp(),
});
const signOutKids = await call("GET", "/children", { token: signOutLogin.data.token });
check("signed-in family has no linked children after sign out", signOutKids.status === 200 && signOutKids.data.children.length === 0);

// 12d. Push device registration (no push credentials set: requests still succeed).
const parentPush = await call("POST", "/parent/push", { token, body: { platform: "ios", token: "a".repeat(64) } });
check("parent push device is accepted", parentPush.status === 200);
const parentPushBad = await call("POST", "/parent/push", { token, body: { platform: "ios" } });
check("parent push needs a token", parentPushBad.status === 400);
const childPush = await childCall("POST", "/push", childA, { platform: "android", token: "fcm-token-1" });
check("child push device is accepted", childPush.status === 200);
const childPushBad = await call("POST", "/push", { body: { platform: "ios", token: "x" } });
check("child push needs the child secret", childPushBad.status == 401);
const childPushRemove = await childCall("DELETE", "/push", childA);
check("child push device can be removed", childPushRemove.status === 200);

// 12e. Forgot password: the reset code sets a new password and ends old sessions.
const resetUnknown = await call("POST", "/auth/reset/request", { body: { email: "nobody@example.com" }, ip: authIp() });
check("reset request answers ok for an unknown email", resetUnknown.status === 200 && resetUnknown.data.ok === true);
const resetRequest = await call("POST", "/auth/reset/request", { body: { email: accountEmail }, ip: authIp() });
check("reset request answers ok and mails a code", resetRequest.status === 200 && !!lastCodeFor(accountEmail, "Reset"));
const resetWrong = await call("POST", "/auth/reset/confirm", { body: { email: accountEmail, code: "000000", newPassword: "new-password-1" }, ip: authIp() });
check("wrong reset code is refused", resetWrong.status === 400);
const resetShort = await call("POST", "/auth/reset/confirm", { body: { email: accountEmail, code: lastCodeFor(accountEmail, "Reset"), newPassword: "short" }, ip: authIp() });
check("reset needs an 8-character password", resetShort.status === 400);
const resetDone = await call("POST", "/auth/reset/confirm", { body: { email: accountEmail, code: lastCodeFor(accountEmail, "Reset"), newPassword: "new-password-1" }, ip: authIp() });
check("reset sets a new password and signs this phone in", resetDone.status === 200 && !!resetDone.data.token && resetDone.data.familyId === verified.data.familyId);
const oldSessionAfterReset = await call("GET", "/children", { token: verified.data.token });
check("reset ends old parent sessions on every phone", oldSessionAfterReset.status === 401 && resetDone.data.token !== verified.data.token);
const oldPassLogin = await call("POST", "/auth/login", { body: { email: accountEmail, password: accountPassword }, ip: authIp() });
const newPassLogin = await call("POST", "/auth/login", { body: { email: accountEmail, password: "new-password-1" }, ip: authIp() });
check("only the new password works after reset", oldPassLogin.status === 401 && newPassLogin.status === 200 && newPassLogin.data.familyId === verified.data.familyId);

// 12f. Admin email gets the owner console with its normal parent sign-in.
const adminAcc = await signUpVerified("joshuacalvert1@gmail.com", "admin-password-1", { ip: authIp() });
check("admin email account signs up", adminAcc.status === 200 && !!adminAcc.data.token);
const adminChildren = await call("GET", "/children", { token: adminAcc.data.token });
check("admin account is marked as owner", adminChildren.status === 200 && adminChildren.data.isOwner === true && adminChildren.data.accountEmail === "joshuacalvert1@gmail.com");
const normalChildren = await call("GET", "/children", { token });
check("normal parent is not owner", normalChildren.status === 200 && normalChildren.data.isOwner === false);
const adminOnOwner = await call("GET", "/owner/codes", { token: adminAcc.data.token, ip: "30.30.30.1" });
check("admin parent token reads owner codes without a separate login", adminOnOwner.status === 200 && Array.isArray(adminOnOwner.data.codes));
const adminMakes = await call("POST", "/owner/codes", {
  token: adminAcc.data.token,
  body: { extraChildren: 1, expiresInDays: 7, note: "Admin console" },
  ip: "30.30.30.2",
});
check("admin parent token makes an extra-child code", adminMakes.status === 201 && !!adminMakes.data.code);
const adminRevoke = await call("POST", `/owner/codes/${adminMakes.data.record.id}/revoke`, { token: adminAcc.data.token, ip: "30.30.30.3" });
check("admin parent token revokes a code", adminRevoke.status === 200 && adminRevoke.data.record?.status === "revoked");
const normalOnOwner = await call("GET", "/owner/codes", { token });
check("a normal parent token is not accepted on owner routes", normalOnOwner.status === 401);
const adminLogout = await call("POST", "/owner/logout", { token: adminAcc.data.token, ip: "30.30.30.4" });
const adminStill = await call("GET", "/children", { token: adminAcc.data.token });
check("admin owner sign out does not end the parent session", adminLogout.status === 200 && adminStill.status === 200);

// 12g. Invite another parent by email. They sign up with that email, join this
// family, and see all children on any device they sign in on.
const inviteEmail = "co-parent@example.com";
const badInvite = await call("POST", "/family/invite", { token, body: { email: "not-an-email" } });
check("invite needs a valid email", badInvite.status === 400);
const ownInvite = await call("POST", "/family/invite", { token, body: { email: "mum@example.com" } });
check("invite refuses your own email", ownInvite.status === 400);
const takenInvite = await call("POST", "/family/invite", { token, body: { email: "parent@example.com" } });
check(
  "invite is sent to an email that already has an account",
  takenInvite.status === 200 &&
    sentMails.some((m) => Array.isArray(m.to) && m.to.includes("parent@example.com") && /sign in with your existing account/i.test(m.text || ""))
);
const existingInviteLogin = await call("POST", "/auth/login", { body: { email: "parent@example.com", password: "new-password-1" }, ip: authIp() });
const existingInviteChildren = await call("GET", "/children", { token: existingInviteLogin.data.token });
check(
  "an invited existing account joins the inviting family when it signs in",
  existingInviteLogin.status === 200 &&
    existingInviteLogin.data.familyId === tokenFamilyId &&
    existingInviteChildren.status === 200 &&
    existingInviteChildren.data.familyId === tokenFamilyId
);
const invite = await call("POST", "/family/invite", { token, body: { email: inviteEmail } });
check(
  "invite mails the invited email and returns the invite",
  invite.status === 200 && invite.data.invite?.email === inviteEmail && sentMails.some((m) => Array.isArray(m.to) && m.to.includes(inviteEmail) && /invited/i.test(m.subject || ""))
);
const inviteAgain = await call("POST", "/family/invite", { token, body: { email: inviteEmail } });
check("the same email cannot be invited twice", inviteAgain.status === 409);
const inviteList = await call("GET", "/family/invites", { token });
check("pending invites are listed", inviteList.status === 200 && inviteList.data.invites.some((i) => i.email === inviteEmail));
const inviteNoAuth = await call("GET", "/family/invites");
check("pending invites need a parent token", inviteNoAuth.status === 401);
const revokedEmail = "revoked-invite@example.com";
const toRevoke = await call("POST", "/family/invite", { token, body: { email: revokedEmail } });
const revokeRes = await call("POST", `/family/invites/${toRevoke.data.invite.id}/revoke`, { token });
check("an invite can be revoked", revokeRes.status === 200 && revokeRes.data.ok === true);
const revokedSignup = await signUpVerified(revokedEmail, "test-password-1", { ip: authIp() });
check("a revoked invite does not join the family", revokedSignup.status === 200 && revokedSignup.data.familyId !== tokenFamilyId);
const invitedParent = await signUpVerified(inviteEmail, "co-parent-password", { ip: authIp() });
check("the invited email signs up and joins the inviting family", invitedParent.status === 200 && invitedParent.data.familyId === tokenFamilyId);
const invitedList = await call("GET", "/children", { token: invitedParent.data.token });
const ownerList = await call("GET", "/children", { token });
check(
  "the invited parent sees all family children",
  invitedList.status === 200 && ownerList.status === 200 && ownerList.data.children.length > 0 && invitedList.data.children.length === ownerList.data.children.length
);
check("the invited parent is not owner", invitedList.data.isOwner === false);
const invitedAfter = await call("GET", "/family/invites", { token });
check("the used invite is no longer pending", invitedAfter.status === 200 && !invitedAfter.data.invites.some((i) => i.email === inviteEmail));
const invitedOnOwner = await call("GET", "/owner/codes", { token: invitedParent.data.token });
check("the invited parent cannot use owner routes", invitedOnOwner.status === 401);
const invitedLogin = await call("POST", "/auth/login", { body: { email: inviteEmail, password: "co-parent-password" }, ip: authIp() });
const invitedNewPhone = await call("GET", "/children", { token: invitedLogin.data.token });
check(
  "an invited parent can sign in on another device and sees all children",
  invitedLogin.status === 200 && invitedNewPhone.status === 200 && invitedNewPhone.data.familyId === tokenFamilyId && invitedNewPhone.data.children.length === ownerList.data.children.length
);

// 13. Family cap: 2 children by default, plus one place from the early code.
for (let i = 0; i < 2; i += 1) {
  const extra = await startChild(`Extra ${i}`);
  const res = await call("POST", "/pair/claim", { body: { code: extra.code }, token, ip: "4.4.4.4" });
  if (res.status !== 200) check(`extra child ${i} joins`, false, JSON.stringify(res.data));
}
const eleventh = await startChild("Eleventh");
const full = await call("POST", "/pair/claim", { body: { code: eleventh.code }, token, ip: "4.4.4.4" });
check("child above the cap is refused", full.status === 409);
check("limit message points to extra-child codes", /extra-child code/i.test(full.data.error || ""));
const cappedList = await call("GET", "/children", { token });
check(
  "family is at its cap of 3 with one extra place",
  cappedList.data.extraChildren === 1 && cappedList.data.maxChildren === 3 && cappedList.data.childCount === 3
);
check(
  "children list has no old admin fields",
  !("admin" in cappedList.data) && !("childLimit" in cappedList.data) && !("adminLog" in cappedList.data)
);

// The old family admin routes are gone.
const oldUnlock = await call("POST", "/admin/unlock", {
  token,
  body: { password: "old-admin-password" },
  ip: "15.0.0.1",
});
check("old admin unlock route is gone", oldUnlock.status === 410);
const oldLock = await call("POST", "/admin/lock", { token, ip: "15.0.0.1" });
check("old admin lock route is gone", oldLock.status === 410);

// Owner login needs both the hash secret and the D1 binding.
const noOwnerEnv = { ...env, OWNER_PASSWORD_HASH: undefined };
const ownerNotSet = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  useEnv: noOwnerEnv,
  ip: "15.0.0.2",
});
check("owner login refuses when not set up", ownerNotSet.status === 503);
const noDbEnv = { ...env, ADMIN_DB: undefined };
const ownerNoDb = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  useEnv: noDbEnv,
  ip: "15.0.0.3",
});
check("owner login needs the database", ownerNoDb.status === 503);

// Wrong owner password and the per-IP limit.
let wrongOwner = null;
for (let i = 0; i < 5; i += 1) {
  wrongOwner = await call("POST", "/owner/login", {
    body: { password: "wrong-owner-password" },
    ip: "15.0.0.4",
  });
}
check("wrong owner password is refused", wrongOwner.status === 401);
const ownerLimited = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  ip: "15.0.0.4",
});
check("owner login is rate limited", ownerLimited.status === 429);

const ownerLogin = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  ip: "15.0.0.5",
});
check(
  "owner login returns a short-lived token",
  ownerLogin.status === 200 && !!ownerLogin.data.token && ownerLogin.data.expiresAt > Date.now()
);
const ownerToken = ownerLogin.data.token;
const parentOnOwner = await call("GET", "/owner/codes", { token, ip: "15.0.0.5" });
check("parent token cannot call owner routes", parentOnOwner.status === 401);
const ownerOnFamily = await call("GET", "/children", { token: ownerToken, ip: "15.0.0.5" });
check("owner token cannot read family data", ownerOnFamily.status === 401);

const badAmount = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 0, expiresInDays: 30, note: "bad" },
  ip: "15.0.0.5",
});
check("owner code needs 1 to 100 places", badAmount.status === 400);
const badDays = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 2, expiresInDays: 181, note: "bad" },
  ip: "15.0.0.5",
});
check("owner code expiry is capped at 180 days", badDays.status === 400);

const madeCode1 = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 2, expiresInDays: 30, note: "Test family" },
  ip: "15.0.0.5",
});
check(
  "owner makes a formatted one-time code",
  madeCode1.status === 201 &&
    /^[A-HJ-NP-Z2-9]{4}(-[A-HJ-NP-Z2-9]{4}){3}$/.test(madeCode1.data.code || "") &&
    madeCode1.data.record.status === "active"
);
const code1 = madeCode1.data.code;
const code1Id = madeCode1.data.record.id;
const ownerList1 = await call("GET", "/owner/codes", { token: ownerToken, ip: "15.0.0.5" });
check(
  "owner code list hides the full code",
  ownerList1.status === 200 &&
    ownerList1.data.codes.some((c) => c.id === code1Id) &&
    !JSON.stringify(ownerList1.data).includes(code1.replace(/-/g, ""))
);
const storedCodes = JSON.stringify(env.ADMIN_DB.db.prepare("SELECT * FROM extra_child_codes").all());
check(
  "the plaintext code is not stored",
  !storedCodes.includes(code1.replace(/-/g, "")) && !storedCodes.includes(code1)
);

const redeem1 = await call("POST", "/family/redeem", {
  token,
  body: { code: code1 },
  ip: "15.0.0.6",
});
check(
  "family redeems a code for its exact amount",
  redeem1.status === 200 &&
    redeem1.data.extraChildren === 2 &&
    redeem1.data.totalExtraChildren === 3 &&
    redeem1.data.maxChildren === 5 &&
    redeem1.data.childCount === 3,
  JSON.stringify(redeem1.data)
);
const redeemAgain = await call("POST", "/family/redeem", {
  token,
  body: { code: code1 },
  ip: "15.0.0.6",
});
check(
  "a used code answers ok for the same family and adds no places twice",
  redeemAgain.status === 200 &&
    redeemAgain.data.alreadyRedeemed === true &&
    redeemAgain.data.extraChildren === 2 &&
    redeemAgain.data.totalExtraChildren === 3 &&
    redeemAgain.data.maxChildren === 5,
  JSON.stringify(redeemAgain.data)
);
const extraList = await call("GET", "/children", { token });
check(
  "children list shows extra places",
  extraList.data.extraChildren === 3 && extraList.data.maxChildren === 5 && extraList.data.childCount === 3
);
const eleventhAgain = await call("POST", "/pair/claim", { body: { code: eleventh.code }, token, ip: "4.4.4.4" });
check(
  "refused child is accepted after a redeemed code",
  eleventhAgain.status === 200 && eleventhAgain.data.children.length === 4,
  JSON.stringify(eleventhAgain.data)
);
const twelfth = await startChild("Twelfth");
const twelfthClaim = await call("POST", "/pair/claim", { body: { code: twelfth.code }, token, ip: "4.4.4.4" });
check("next child fits the new cap of 5", twelfthClaim.status === 200);
const thirteenth = await startChild("Thirteenth");
const thirteenthClaim = await call("POST", "/pair/claim", { body: { code: thirteenth.code }, token, ip: "4.4.4.4" });
check("child above the new cap is refused", thirteenthClaim.status === 409);

// A second parent phone shares the cap and can redeem, but cannot make codes.
// The first linked phone creates an account for its family; the second phone
// signs in with the same email and password.
const secondJoin = await call("POST", "/auth/login", {
  body: { email: "mum@example.com", password: "test-password-1" },
  ip: "15.0.0.7",
});
const secondToken = secondJoin.data.token;
const secondList = await call("GET", "/children", { token: secondToken });
check("second parent sees the same cap", secondList.status === 200 && secondList.data.maxChildren === 5);
const codeSecond = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 1, expiresInDays: 7, note: "Second parent redeem" },
  ip: "15.0.0.5",
});
const secondRedeem = await call("POST", "/family/redeem", {
  token: secondToken,
  body: { code: codeSecond.data.code },
  ip: "15.0.0.8",
});
check(
  "second parent can redeem a code",
  secondRedeem.status === 200 &&
    secondRedeem.data.totalExtraChildren === 4 &&
    secondRedeem.data.maxChildren === 6 &&
    secondRedeem.data.childCount === 5
);
const secondCreate = await call("POST", "/owner/codes", {
  token: secondToken,
  body: { extraChildren: 5, expiresInDays: 30, note: "No" },
  ip: "15.0.0.8",
});
check("second parent cannot make owner codes", secondCreate.status === 401);

// Expired and revoked codes add nothing.
const codeExpired = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 3, expiresInDays: 1, note: "Will expire" },
  ip: "15.0.0.5",
});
env.ADMIN_DB.db.prepare("UPDATE extra_child_codes SET expires_at = ? WHERE id = ?").run(
  Date.now() - 1000,
  codeExpired.data.record.id
);
const redeemExpired = await call("POST", "/family/redeem", {
  token,
  body: { code: codeExpired.data.code },
  ip: "15.0.0.9",
});
check("an expired code is refused", redeemExpired.status === 404);
const codeRevoked = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 3, expiresInDays: 30, note: "Will revoke" },
  ip: "15.0.0.5",
});
const revokedCode = await call("POST", `/owner/codes/${codeRevoked.data.record.id}/revoke`, {
  token: ownerToken,
  ip: "15.0.0.5",
});
check("owner can revoke an unused code", revokedCode.status === 200 && revokedCode.data.record.status === "revoked");
const redeemRevoked = await call("POST", "/family/redeem", {
  token,
  body: { code: codeRevoked.data.code },
  ip: "15.0.0.9",
});
check("a revoked code is refused", redeemRevoked.status === 404);
const revokeAgain = await call("POST", `/owner/codes/${codeRevoked.data.record.id}/revoke`, {
  token: ownerToken,
  ip: "15.0.0.5",
});
check("a revoked code cannot be revoked again", revokeAgain.status === 409);
const revokeUsed = await call("POST", `/owner/codes/${code1Id}/revoke`, {
  token: ownerToken,
  ip: "15.0.0.5",
});
check("a used code cannot be revoked", revokeUsed.status === 409);
const expiredList = await call("GET", "/owner/codes", { token: ownerToken, ip: "15.0.0.5" });
check(
  "owner list reports expired and revoked codes",
  expiredList.data.codes.find((c) => c.id === codeExpired.data.record.id)?.status === "expired" &&
    expiredList.data.codes.find((c) => c.id === codeRevoked.data.record.id)?.status === "revoked"
);

// Two simultaneous redeems: exactly one wins and credits once.
const codeRace = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 4, expiresInDays: 30, note: "Race" },
  ip: "15.0.0.5",
});
const [raceRedeemA, raceRedeemB] = await Promise.all([
  call("POST", "/family/redeem", { token, body: { code: codeRace.data.code }, ip: "15.0.0.10" }),
  call("POST", "/family/redeem", { token, body: { code: codeRace.data.code }, ip: "15.0.0.11" }),
]);
const raceStatuses = [raceRedeemA.status, raceRedeemB.status].sort();
const raceFlags = [raceRedeemA.data.alreadyRedeemed === true, raceRedeemB.data.alreadyRedeemed === true].sort();
check(
  "two simultaneous redeems from one family both answer ok, with one real redeem",
  raceStatuses[0] === 200 && raceStatuses[1] === 200 && raceFlags[0] === false && raceFlags[1] === true,
  JSON.stringify({ statuses: raceStatuses, already: raceFlags })
);
const afterRace = await call("GET", "/children", { token });
check(
  "a race adds only one credit",
  afterRace.data.extraChildren === 8 && afterRace.data.maxChildren === 10,
  JSON.stringify({ extra: afterRace.data.extraChildren, max: afterRace.data.maxChildren })
);

const auditRows = env.ADMIN_DB.db.prepare("SELECT action FROM owner_audit").all();
const auditActions = new Set(auditRows.map((row) => row.action));
check(
  "owner audit records login, create, revoke and redeem",
  ["login", "code_created", "code_revoked", "code_redeemed"].every((action) => auditActions.has(action))
);

// A family can hold at most 500 extra places, and deleting it removes credits.
const capStart = await startChild("Cap start");
const capAcc = await signUpVerified("cap-parent@example.com", "test-password-1", { ip: authIp() });
const capClaim = await call("POST", "/pair/claim", {
  body: { code: capStart.code, parentName: "Cap family" },
  token: capAcc.data.token,
  ip: "15.0.1.1",
});
const capToken = capClaim.data.token;
const capFamily = capClaim.data.familyId;
for (let i = 0; i < 5; i += 1) {
  const made = await call("POST", "/owner/codes", {
    token: ownerToken,
    body: { extraChildren: 100, expiresInDays: 30, note: `Cap ${i}` },
    ip: "15.0.0.5",
  });
  const used = await call("POST", "/family/redeem", {
    token: capToken,
    body: { code: made.data.code },
    ip: "15.0.1.2",
  });
  check(`large code ${i + 1} adds its places`, used.status === 200 && used.data.totalExtraChildren === (i + 1) * 100);
}
const codeOverCap = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 100, expiresInDays: 30, note: "Over cap" },
  ip: "15.0.0.5",
});
const overCap = await call("POST", "/family/redeem", {
  token: capToken,
  body: { code: codeOverCap.data.code },
  ip: "15.0.1.2",
});
check("a family cannot hold more than 500 extra places", overCap.status === 409);
const capList = await call("GET", "/children", { token: capToken });
check("cap stays at 500 after the refused code", capList.data.extraChildren === 500 && capList.data.maxChildren === 502);
const capDelete = await call("POST", "/family/delete", { token: capToken });
check("family delete works for a family with credits", capDelete.status === 200);
const orphanCredit = env.ADMIN_DB.db.prepare("SELECT extra_children FROM family_credits WHERE family_id = ?").get(capFamily);
check("family delete removes its credits", !orphanCredit);

// Wrong redemption codes are rate limited per family and IP.
const rateStart = await startChild("Rate start");
const rateAcc = await signUpVerified("rate-parent@example.com", "test-password-1", { ip: authIp() });
const rateClaim = await call("POST", "/pair/claim", {
  body: { code: rateStart.code, parentName: "Rate family" },
  token: rateAcc.data.token,
  ip: "15.0.2.1",
});
const rateToken = rateClaim.data.token;
const rateCode = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 1, expiresInDays: 30, note: "Rate" },
  ip: "15.0.0.5",
});
let wrongRedeem = null;
for (let i = 0; i < 5; i += 1) {
  wrongRedeem = await call("POST", "/family/redeem", {
    token: rateToken,
    body: { code: "NOT-A-CODE" },
    ip: "15.0.2.2",
  });
}
check("a wrong extra-child code is refused", wrongRedeem.status === 404);
const blockedRedeem = await call("POST", "/family/redeem", {
  token: rateToken,
  body: { code: rateCode.data.code },
  ip: "15.0.2.2",
});
check("code redemption is rate limited", blockedRedeem.status === 429);

// 13b. New family features: extra places, alert filters, reset other parents,
// backups, report, extra schedules.
const featureFirst = await startChild("Feature first");
const featureAcc = await signUpVerified("feature@example.com", "test-password-1", { ip: authIp() });
const featureClaim = await call("POST", "/pair/claim", { body: { code: featureFirst.code }, token: featureAcc.data.token, ip: "16.16.16.16" });
const featureToken = featureClaim.data.token;
const featureChild = featureFirst;
for (let i = 0; i < 1; i += 1) {
  const extra = await startChild(`Feature ${i}`);
  const res = await call("POST", "/pair/claim", { body: { code: extra.code }, token: featureToken, ip: "16.16.16.16" });
  if (res.status !== 200) check(`feature child ${i} joins`, false, JSON.stringify(res.data));
}
const featureEleventh = await startChild("Feature eleventh");
const featureTwelfth = await startChild("Feature twelfth");
const featureThirteenth = await startChild("Feature thirteenth");
const featureCode = await call("POST", "/owner/codes", {
  token: ownerToken,
  body: { extraChildren: 2, expiresInDays: 14, note: "Feature family" },
  ip: "15.0.0.5",
});
const featureRedeem = await call("POST", "/family/redeem", {
  token: featureToken,
  body: { code: featureCode.data.code },
  ip: "16.16.16.17",
});
check(
  "feature family redeems two extra places",
  featureRedeem.status === 200 && featureRedeem.data.maxChildren === 4 && featureRedeem.data.childCount === 2
);
const claimEleven = await call("POST", "/pair/claim", { body: { code: featureEleventh.code }, token: featureToken, ip: "16.16.16.16" });
check("next child fits the new cap of 4", claimEleven.status === 200);
const claimTwelve = await call("POST", "/pair/claim", { body: { code: featureTwelfth.code }, token: featureToken, ip: "16.16.16.16" });
check("last child fits the new cap of 4", claimTwelve.status === 200);
const overTwelve = await call("POST", "/pair/claim", { body: { code: featureThirteenth.code }, token: featureToken, ip: "16.16.16.16" });
check("child above the new cap is refused", overTwelve.status === 409);

// Changing the owner password hash ends existing owner sessions. Signing out
// ends only the current session.
const versionLogin = await call("POST", "/owner/login", {
  body: { password: OWNER_PASSWORD },
  ip: "15.0.3.1",
});
const versionCheck = await call("GET", "/owner/codes", {
  token: versionLogin.data.token,
  useEnv: { ...env, OWNER_PASSWORD_HASH: OWNER_HASH_2 },
  ip: "15.0.3.1",
});
check("a changed owner password ends old sessions", versionCheck.status === 401);
const logout = await call("POST", "/owner/logout", { token: ownerToken, ip: "15.0.0.5" });
check("owner can sign out", logout.status === 200 && logout.data.ok === true);
const afterLogout = await call("GET", "/owner/codes", { token: ownerToken, ip: "15.0.0.5" });
check("a signed-out owner token no longer works", afterLogout.status === 401);

// Alert filters are stored per parent phone.
const defaultFilters = await call("GET", "/parent/alerts", { token: featureToken });
check("alert filters default to on", defaultFilters.status === 200 && defaultFilters.data.filters.pin === true && defaultFilters.data.filters.request === true);
const savedFilters = await call("POST", "/parent/alerts", { token: featureToken, body: { filters: { pin: false, request: false } } });
check("alert filters can be changed", savedFilters.status === 200 && savedFilters.data.filters.pin === false && savedFilters.data.filters.tamper === true);
const listedFilters = await call("GET", "/children", { token: featureToken });
check("children list carries alert filters", listedFilters.data.alertFilters?.pin === false);

// Reset other parent phones keeps this phone linked. The first phone creates
// the family account; the second phone signs in with it.
const joinedReset = await call("POST", "/auth/login", {
  body: { email: "feature@example.com", password: "test-password-1" },
  ip: authIp(),
});
const joinedToken = joinedReset.data.token;
const resetParents = await call("POST", "/family/reset-parents", { token: featureToken });
check("reset other parents removes the other phones", resetParents.status === 200 && resetParents.data.removed === 1);
const joinedAfterReset = await call("GET", "/children", { token: joinedToken });
check("removed parent token no longer works", joinedAfterReset.status === 401);
const keptAfterReset = await call("GET", "/children", { token: featureToken });
check("this parent phone stays linked after reset", keptAfterReset.status === 200);

// Settings backup and restore.
const backup1 = await call("POST", `/child/${featureChild.childId}/backup`, { token: featureToken, body: { name: "Good settings" } });
check("backup saves the settings", backup1.status === 200 && backup1.data.backup?.name === "Good settings" && backup1.data.backups.length === 1);
await call("POST", `/child/${featureChild.childId}/settings`, { token: featureToken, body: { adultFilter: false } });
const changedSettings = await childCall("GET", "/sync", featureChild);
check("settings changed before restore", changedSettings.data.settings.adultFilter === false);
const restored = await call("POST", `/child/${featureChild.childId}/restore`, {
  token: featureToken,
  body: { backupId: backup1.data.backup.id },
});
check("restore brings the backup back", restored.status === 200 && restored.data.settings.adultFilter === true);
const childWithBackups = await call("GET", `/child/${featureChild.childId}`, { token: featureToken });
check("child details carry backups", childWithBackups.data.child.backups?.length === 1);

// Extra schedules are saved with the child settings.
const multi = await call("POST", `/child/${featureChild.childId}/settings`, {
  token: featureToken,
  body: {
    extraSchedules: [
      { id: "school", label: "School day", on: true, start: 840, end: 900 },
      { id: "weekend", label: "Weekend", on: true, start: 600, end: 1080 },
    ],
  },
});
check(
  "extra schedules are saved",
  multi.status === 200 && multi.data.settings.extraSchedules?.length === 2 && multi.data.settings.extraSchedules[0].label === "School day"
);
const childMulti = await call("GET", `/child/${featureChild.childId}`, { token: featureToken });
check("child details carry extra schedules", childMulti.data.child.settings.extraSchedules?.[1]?.start === 600);

// Weekly report adds status deltas and keeps the day's screen minutes.
await childCall("POST", "/status", featureChild, { running: true, queries: 25, blocked: 7, screenMinutes: 40 });
await childCall("POST", "/status", featureChild, { running: true, queries: 30, blocked: 9, screenMinutes: 50 });
const reported = await call("GET", `/child/${featureChild.childId}`, { token: featureToken });
const todayReport = reported.data.child.report?.at(-1);
check(
  "weekly report records today",
  todayReport && todayReport.queries === 30 && todayReport.blocked === 9 && todayReport.screenMinutes === 50,
  JSON.stringify(todayReport)
);

// 14. Limits: 5 guesses per code, 20 per IP per hour, 10 new codes per IP per hour.
for (let i = 0; i < 5; i += 1) {
  await call("POST", "/pair/claim", { body: { code: "AAAAAAAA" }, ip: "9.9.9.9" });
}
const codeLimited = await call("POST", "/pair/claim", { body: { code: "AAAAAAAA" }, ip: "9.9.9.9" });
check("6th guess on one code is rate limited", codeLimited.status === 429);
for (let i = 0; i < 15; i += 1) {
  const res = await call("POST", "/pair/claim", { body: { code: `BBBBBB${String.fromCharCode(65 + i)}A` }, ip: "9.9.9.9" });
  if (res.status === 429) break;
}
const ipLimited = await call("POST", "/pair/claim", { body: { code: "CCCCCCCC" }, ip: "9.9.9.9" });
check("IP claim limit is enforced", ipLimited.status === 429);
let startLimited = false;
for (let i = 0; i < 12; i += 1) {
  const res = await call("POST", "/pair/start", { body: { name: "Spam" }, ip: "12.12.12.12" });
  if (res.status === 429) { startLimited = true; break; }
}
check("pair start is rate limited per IP", startLimited);

// 15. Expired code fails.
const expired = await startChild("Expired");
const pairKey = `pair:${expired.code}`;
const stored = await env.NETLOCK.get(pairKey, "json");
stored.expiresAt = Date.now() - 1;
await env.NETLOCK.put(pairKey, JSON.stringify(stored));
const expiredClaim = await call("POST", "/pair/claim", { body: { code: expired.code }, token, ip: "5.5.5.5" });
check("expired code is refused", expiredClaim.status === 404);

// 16. Concurrent claim: the lock stops the second claimant.
const raceChild = await startChild("Race");
await env.NETLOCK.put(`pairlock:${raceChild.code}`, JSON.stringify({ at: Date.now() }), { expirationTtl: 60 });
const raceClaim = await call("POST", "/pair/claim", { body: { code: raceChild.code }, token, ip: "13.13.13.13" });
check("claim lock refuses a parallel claim", raceClaim.status === 409);

// 17. Delete family removes children and parent access.
const deleteChildX = await startChild("To delete");
const delAcc = await signUpVerified("delete-parent@example.com", "test-password-1", { ip: authIp() });
const delClaim = await call("POST", "/pair/claim", { body: { code: deleteChildX.code }, token: delAcc.data.token, ip: "14.14.14.14" });
const delToken = delClaim.data.token;
const delBefore = await call("POST", "/parent/push", { token: delToken, body: { platform: "ios", token: "b".repeat(64) } });
check("push registered before delete", delBefore.status === 200);
const del = await call("POST", "/family/delete", { token: delToken });
check("family delete works", del.status === 200);
const delSync = await childCall("GET", "/sync", deleteChildX);
check("child record is gone after family delete", delSync.status === 401);
const delList = await call("GET", "/children", { token: delToken });
check("parent token is gone after family delete", delList.status === 401);

// 17b. Health check needs no auth.
const health = await call("GET", "/health");
check("health check returns ok", health.status === 200 && health.data.ok === true);

// 17c. Structured change requests on events.
const changeEvent = await childCall("POST", "/event", childExtras, {
  kind: "request",
  detail: "Turn off the adult filter.",
  change: { key: "adultFilter", value: false },
});
check(
  "structured event change is stored",
  changeEvent.status === 200 &&
    changeEvent.data.event.change?.key === "adultFilter" &&
    changeEvent.data.event.change?.value === false
);
const changeRead = await call("GET", `/child/${childExtras.childId}`, { token: otherToken });
const storedChange = changeRead.data.child.events.find((e) => e.id === changeEvent.data.event.id);
check("parent sees the structured change", storedChange && storedChange.change?.key === "adultFilter" && storedChange.change?.value === false);
const changeList = await call("GET", "/children", { token: otherToken });
const listedChange = changeList.data.children
  .find((c) => c.childId === childExtras.childId)
  .events.find((e) => e.id === changeEvent.data.event.id);
check("children list carries the structured change", listedChange && listedChange.change?.value === false);
const badKey = await childCall("POST", "/event", childExtras, {
  kind: "request",
  detail: "Unknown setting change.",
  change: { key: "appLimits", value: [] },
});
check("unknown change key is dropped", badKey.status === 200 && !badKey.data.event.change);
const badValue = await childCall("POST", "/event", childExtras, {
  kind: "request",
  detail: "Bad value for a known setting.",
  change: { key: "adultFilter", value: "off" },
});
check("bad change value is dropped", badValue.status === 200 && !badValue.data.event.change);
const numberChange = await childCall("POST", "/event", childExtras, {
  kind: "request",
  detail: "Change the daily limit.",
  change: { key: "dailyLimit", value: 90 },
});
check(
  "number change is stored",
  numberChange.status === 200 && numberChange.data.event.change?.key === "dailyLimit" && numberChange.data.event.change?.value === 90
);

// 17d. Answering an event request (change request).
const answerChange = await call("POST", `/child/${childExtras.childId}/event-request`, {
  token: otherToken,
  body: { eventId: changeEvent.data.event.id, allow: true },
});
check(
  "parent accepts a change request",
  answerChange.status === 200 &&
    answerChange.data.event.decision === "allowed" &&
    answerChange.data.event.decidedAt > 0
);
const answerChangeAgain = await call("POST", `/child/${childExtras.childId}/event-request`, {
  token: otherToken,
  body: { eventId: changeEvent.data.event.id, allow: false },
});
check("answered change request cannot be answered twice", answerChangeAgain.status === 409);
const answerDecline = await call("POST", `/child/${childExtras.childId}/event-request`, {
  token: otherToken,
  body: { eventId: numberChange.data.event.id, allow: false },
});
check(
  "parent declines a change request",
  answerDecline.status === 200 && answerDecline.data.event.decision === "denied"
);
const answerUnknown = await call("POST", `/child/${childExtras.childId}/event-request`, {
  token: otherToken,
  body: { eventId: "missing-event", allow: true },
});
check("unknown event request is not found", answerUnknown.status === 404);
const answerWrongFamily = await call("POST", `/child/${childExtras.childId}/event-request`, {
  token,
  body: { eventId: numberChange.data.event.id, allow: true },
});
check("other family cannot answer a change request", answerWrongFamily.status === 404);
const answerBadAuth = await call("POST", `/child/${childExtras.childId}/event-request`, {
  body: { eventId: numberChange.data.event.id, allow: true },
});
check("change request answer needs a parent token", answerBadAuth.status === 401);

// 17e. Open site requests expire after the TTL.
const oldReqRes = await childCall("POST", "/request", childExtras, { domain: "old.example.com" });
check("child can ask for a site before expiry test", oldReqRes.status === 200 && oldReqRes.data.request.state === "open");
const freshReqRes = await childCall("POST", "/request", childExtras, { domain: "fresh.example.com" });
const reqKey = `child:${childExtras.childId}:requests`;
const storedReqs = await env.NETLOCK.get(reqKey, "json");
const oldAt = Date.now() - 15 * 24 * 60 * 60 * 1000;
for (const item of storedReqs) {
  if (item.id === oldReqRes.data.request.id) item.at = oldAt;
}
await env.NETLOCK.put(reqKey, JSON.stringify(storedReqs));
const expiredRead = await call("GET", `/child/${childExtras.childId}`, { token: otherToken });
const expiredItem = expiredRead.data.child.requests.find((r) => r.id === oldReqRes.data.request.id);
const freshItem = expiredRead.data.child.requests.find((r) => r.id === freshReqRes.data.request.id);
check("old open request is shown as expired", expiredItem && expiredItem.state === "expired");
check("fresh open request stays open", freshItem && freshItem.state === "open");
const expiredStored = await env.NETLOCK.get(reqKey, "json");
check(
  "expired state is saved on load",
  expiredStored.find((r) => r.id === oldReqRes.data.request.id)?.state === "expired"
);
const syncExpired = await childCall("GET", "/sync", childExtras);
check(
  "child sync shows the request as expired",
  syncExpired.data.requests.find((r) => r.id === oldReqRes.data.request.id)?.state === "expired"
);
const expiredAnswer = await call("POST", `/child/${childExtras.childId}/request`, {
  token: otherToken,
  body: { id: oldReqRes.data.request.id, allow: true },
});
check("expired request cannot be answered", expiredAnswer.status === 409);
const openCount = expiredRead.data.child.requests.filter((r) => r.state === "open").length;
check("expired request does not count as open", openCount === 1 && freshItem.state === "open");

// 17f. Older iPhones report the generic name "iPhone". A later status with the
// real model name replaces that default name, but not a parent rename.
const genericStart = await call("POST", "/pair/start", {
  body: { name: "iPhone", deviceName: "iPhone", platform: "ios", model: "iPhone16,2" },
  ip: "10.7.7.1",
});
const genericAcc = await signUpVerified("generic@example.com", "test-password-1", { ip: authIp() });
const genericClaim = await call("POST", "/pair/claim", {
  body: { code: genericStart.data.code, parentName: "Mum's iPhone" },
  token: genericAcc.data.token,
  ip: "4.4.4.1",
});
const genericChild = { childId: genericStart.data.childId, secret: genericStart.data.secret };
check("generic iPhone link starts with the generic name", genericClaim.data.child.name === "iPhone");
await childCall("POST", "/status", genericChild, {
  running: true,
  paused: false,
  revoked: false,
  pinSet: false,
  canary: "filtered",
  appVersion: "1.8",
  deviceName: "iPhone 16 Pro",
  deviceModel: "iPhone 16 Pro",
});
const genericRead = await call("GET", `/child/${genericChild.childId}`, { token: genericClaim.data.token });
check(
  "generic name is replaced by the real model name",
  genericRead.data.child.name === "iPhone 16 Pro" && genericRead.data.child.deviceName === "iPhone 16 Pro"
);
const renamed = await call("POST", `/child/${genericChild.childId}/name`, {
  token: genericClaim.data.token,
  body: { name: "Mia's iPhone" },
});
const renamedChild = await call("GET", `/child/${genericChild.childId}`, { token: genericClaim.data.token });
check("parent rename still wins", renamed.status === 200 && renamedChild.data.child.name === "Mia's iPhone");

// 17b. Parent changes the child phone PIN.
const childPinToken = genericClaim.data.token;
const pinBad = await call("POST", `/child/${genericChild.childId}/pin`, { token: childPinToken, body: { pin: "12345" } });
check("short child PIN is refused", pinBad.status === 400);
const pinOther = await call("POST", `/child/${genericChild.childId}/pin`, { token: otherToken, body: { pin: "246810" } });
check("other family cannot change the child PIN", pinOther.status === 404);
const pinSet = await call("POST", `/child/${genericChild.childId}/pin`, { token: childPinToken, body: { pin: "246810" } });
check("parent sets a child PIN", pinSet.status === 200 && pinSet.data.ok === true);
const pinSync = await childCall("GET", "/sync", genericChild);
check("child sync carries the pending PIN", pinSync.status === 200 && pinSync.data.pendingPin === "246810");
const pinAck = await childCall("POST", "/pin/ack", genericChild, {});
check("child acknowledges the PIN", pinAck.status === 200 && pinAck.data.ok === true);
const pinSyncAfter = await childCall("GET", "/sync", genericChild);
check("pending PIN is gone after ack", pinSyncAfter.status === 200 && pinSyncAfter.data.pendingPin === null);

// 18. Optional CORS origin.
const corsEnv = { ...env, CORS_ORIGIN: "https://app.example" };
const corsReq = new Request("https://worker.test/children", { headers: { origin: "https://app.example" } });
const corsRes = await worker.fetch(corsReq, corsEnv, ctx);
check("CORS answers only the allowed origin", corsRes.headers.get("access-control-allow-origin") === "https://app.example");
const corsBad = new Request("https://worker.test/children", { headers: { origin: "https://evil.example" } });
const corsBadRes = await worker.fetch(corsBad, corsEnv, ctx);
check("CORS refuses other origins", !corsBadRes.headers.get("access-control-allow-origin"));

// 19. Optional NextDNS: DNS goes straight to NextDNS, not through the Worker.
{
  const TOKEN = "ff00ff00ff00ff00ff00ff00ff00ff00";
  const env2 = { ...env, NEXTDNS_API_KEY: "test-key" };
  const realFetch = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    const target = String(url);
    const method = (init.method || "GET").toUpperCase();
    calls.push({ target, method, body: init.body ? String(init.body) : "" });
    const json = (data) => new Response(JSON.stringify(data), { status: 200 });
    if (target === "https://api.nextdns.io/profiles" && method === "POST") {
      return json({ data: { id: "abc123" } });
    }
    if (/(denylist|allowlist)$/.test(target)) {
      return method === "GET" ? json({ data: [] }) : new Response(null, { status: 204 });
    }
    if (method === "DELETE") return new Response(null, { status: 204 });
    return new Response(null, { status: 404 });
  };
  try {
    const res = await worker.fetch(
      new Request(`https://worker.test/profile/netlock-dns.mobileconfig?t=${TOKEN}`),
      env2,
      ctx
    );
    const text = await res.text();
    check(
      "profile with NextDNS set points straight at NextDNS",
      res.status === 200 &&
        text.includes("<string>https://dns.nextdns.io/abc123</string>") &&
        !text.includes("worker.test") &&
        !text.includes("family.cloudflare-dns.com")
    );

    await call("POST", "/profile/rules", {
      useEnv: env2,
      body: {
        token: TOKEN,
        domains: ["bad.example", "allowed.example"],
        keywords: [],
        allowedSites: [{ domain: "allowed.example", until: null }],
      },
    });
    await Promise.all(pending.splice(0));
    const denyAdd = calls.find(
      (entry) => entry.target.endsWith("/profiles/abc123/denylist") && entry.method === "POST"
    );
    const allowAdd = calls.find(
      (entry) => entry.target.endsWith("/profiles/abc123/allowlist") && entry.method === "POST"
    );
    check(
      "blocked sites go to the NextDNS denylist",
      !!denyAdd && denyAdd.body.includes("bad.example") && !denyAdd.body.includes("allowed.example")
    );
    check("allowed sites go to the NextDNS allowlist", !!allowAdd && allowAdd.body.includes("allowed.example"));

    const reuse = await worker.fetch(
      new Request(`https://worker.test/profile/netlock-dns.mobileconfig?t=${TOKEN}`),
      env2,
      ctx
    );
    await reuse.text();
    check(
      "the phone's NextDNS profile is created only once",
      calls.filter((entry) => entry.target === "https://api.nextdns.io/profiles" && entry.method === "POST").length === 1
    );
  } finally {
    globalThis.fetch = realFetch;
  }
}

// 20. Rate limits for mail and general API use.
{
  const clearLimits = (pattern) =>
    env.ADMIN_DB.db.prepare("DELETE FROM rate_limits WHERE key LIKE ?").run(pattern);
  const sentCount = () => sentMails.length;

  // 20a. A repeated verify mail to the same address waits for the cooldown.
  clearLimits("mail:%");
  const cooldownEmail = "mail-cooldown@example.com";
  const cooldownSignup = await signUp(cooldownEmail, "test-password-1", { ip: "41.0.0.1" });
  const afterSignup = sentCount();
  const cooldownResend = await call("POST", "/auth/resend", { body: { email: cooldownEmail }, ip: "41.0.0.2" });
  const cooldownLogin = await call("POST", "/auth/login", {
    body: { email: cooldownEmail, password: "test-password-1" },
    ip: "41.0.0.3",
  });
  check(
    "repeated verify mail waits for the cooldown",
    cooldownSignup.status === 200 &&
      cooldownResend.status === 200 &&
      cooldownResend.data.ok === true &&
      cooldownLogin.status === 403 &&
      cooldownLogin.data.verifyRequired === true &&
      sentCount() === afterSignup
  );
  const cooldownCode = lastCodeFor(cooldownEmail, "verification");
  const cooldownVerify = await call("POST", "/auth/verify", {
    body: { email: cooldownEmail, code: cooldownCode },
    ip: "41.0.0.4",
  });
  check("the first verification code still works during cooldown", cooldownVerify.status === 200);

  // 20b. An invite mail does not block the invited person's verify mail.
  clearLimits("mail:%");
  const inviteOwner = await signUpVerified("mail-invite-owner@example.com", "test-password-1", { ip: "41.0.1.0" });
  const inviteMailRes = await call("POST", "/family/invite", {
    token: inviteOwner.data.token,
    body: { email: "mail-invited@example.com" },
    ip: "41.0.1.1",
  });
  const invitedSignup = await signUp("mail-invited@example.com", "test-password-1", { ip: "41.0.1.2" });
  const invitedJoined = await call("POST", "/auth/verify", {
    body: { email: "mail-invited@example.com", code: lastCodeFor("mail-invited@example.com", "verification") },
    ip: "41.0.1.3",
  });
  check(
    "an invite mail does not block the invited verify mail",
    inviteMailRes.status === 200 &&
      invitedSignup.status === 200 &&
      invitedJoined.status === 200 &&
      invitedJoined.data.familyId === inviteOwner.data.familyId
  );

  // 20c. A single address is capped each hour across mail purposes.
  const hourlyEmail = "mail-hourly@example.com";
  const hourlyAcc = await signUpVerified(hourlyEmail, "test-password-1", { ip: "41.0.2.1" });
  const hourlyEnv = { ...env, MAIL_COOLDOWN_SECONDS: "0", MAIL_ADDRESS_HOURLY: "2" };
  const hourlyBefore = sentCount();
  const hourlyFirst = await call("POST", "/auth/reset/request", {
    body: { email: hourlyEmail },
    useEnv: hourlyEnv,
    ip: "41.0.2.2",
  });
  const hourlyAfterFirst = sentCount();
  const hourlySecond = await call("POST", "/auth/reset/request", {
    body: { email: hourlyEmail },
    useEnv: hourlyEnv,
    ip: "41.0.2.3",
  });
  check(
    "mail per address is capped each hour",
    hourlyAcc.status === 200 &&
      hourlyFirst.status === 200 &&
      hourlyAfterFirst === hourlyBefore + 1 &&
      hourlySecond.status === 200 &&
      sentCount() === hourlyAfterFirst
  );

  // 20d. Global mail caps protect the mail plan.
  clearLimits("mail:%");
  const minuteEnv = { ...env, MAIL_MINUTE_LIMIT: "1" };
  const minuteA = await signUp("mail-minute-a@example.com", "test-password-1", { ip: "41.0.3.1", useEnv: minuteEnv });
  const minuteB = await signUp("mail-minute-b@example.com", "test-password-1", { ip: "41.0.3.2", useEnv: minuteEnv });
  check(
    "the global mail minute cap stops extra mail",
    minuteA.status === 200 && minuteB.status === 429 && /too many emails/i.test(minuteB.data.error || ""),
    JSON.stringify({ a: minuteA.status, aErr: minuteA.data.error, b: minuteB.status, bErr: minuteB.data.error })
  );
  clearLimits("mail:%");
  const dayEnv = { ...env, MAIL_MINUTE_LIMIT: "100", MAIL_DAILY_LIMIT: "1" };
  const dayA = await signUp("mail-day-a@example.com", "test-password-1", { ip: "41.0.3.3", useEnv: dayEnv });
  const dayB = await signUp("mail-day-b@example.com", "test-password-1", { ip: "41.0.3.4", useEnv: dayEnv });
  check(
    "the global mail daily cap stops extra mail",
    dayA.status === 200 && dayB.status === 429,
    JSON.stringify({ a: dayA.status, aErr: dayA.data.error, b: dayB.status, bErr: dayB.data.error })
  );

  // 20e. Invites have a pending cap per family and a daily cap per account.
  clearLimits("mail:%");
  const capOwner = await signUpVerified("invite-cap-owner@example.com", "test-password-1", { ip: "41.0.4.1" });
  const capToken = capOwner.data.token;
  const pend1 = await call("POST", "/family/invite", {
    token: capToken,
    body: { email: "invite-cap-1@example.com" },
    ip: "41.0.4.2",
  });
  const pend2 = await call("POST", "/family/invite", {
    token: capToken,
    body: { email: "invite-cap-2@example.com" },
    ip: "41.0.4.3",
  });
  const pend3 = await call("POST", "/family/invite", {
    token: capToken,
    body: { email: "invite-cap-3@example.com" },
    ip: "41.0.4.4",
  });
  check("a family can have only 2 pending invites", pend1.status === 200 && pend2.status === 200 && pend3.status === 409);

  const dailyOwner = await signUpVerified("invite-daily-owner@example.com", "test-password-1", { ip: "41.0.5.1" });
  const dailyToken = dailyOwner.data.token;
  let lastInvite = null;
  for (let i = 0; i < 10; i += 1) {
    lastInvite = await call("POST", "/family/invite", {
      token: dailyToken,
      body: { email: `invite-daily-${i}@example.com` },
      ip: "41.0.6.1",
    });
    if (lastInvite.status === 200) {
      await call("POST", `/family/invites/${lastInvite.data.invite.id}/revoke`, { token: dailyToken, ip: "41.0.6.1" });
    }
  }
  const overInvite = await call("POST", "/family/invite", {
    token: dailyToken,
    body: { email: "invite-daily-over@example.com" },
    ip: "41.0.6.1",
  });
  check(
    "an account can send only 10 invites a day",
    lastInvite.status === 200 && overInvite.status === 429 && /too many invitations/i.test(overInvite.data.error || "")
  );

  // 20f. General API limits per IP and per token.
  const apiEnv = { ...env, API_IP_PER_MINUTE: "2", API_TOKEN_PER_MINUTE: "1000" };
  const apiIp = "42.0.0.1";
  const api1 = await call("GET", "/children", { useEnv: apiEnv, ip: apiIp });
  const api2 = await call("GET", "/children", { useEnv: apiEnv, ip: apiIp });
  const api3 = await call("GET", "/children", { useEnv: apiEnv, ip: apiIp });
  check(
    "API requests per IP are limited",
    api1.status === 401 && api2.status === 401 && api3.status === 429 && /too many requests/i.test(api3.data.error || "")
  );
  const apiHealth = await call("GET", "/health", { useEnv: apiEnv, ip: apiIp });
  check("health check is not rate limited", apiHealth.status === 200);

  const tokenEnv = { ...env, API_IP_PER_MINUTE: "1000", API_TOKEN_PER_MINUTE: "1" };
  const tokenIp = "42.0.0.2";
  const tokenFirst = await call("GET", "/children", { useEnv: tokenEnv, token: "api-limit-token", ip: tokenIp });
  const tokenSecond = await call("GET", "/children", { useEnv: tokenEnv, token: "api-limit-token", ip: tokenIp });
  check("API requests per token are limited", tokenFirst.status === 401 && tokenSecond.status === 429);

  // 20g. Parent web page is served at / and /parent.
  const pageRes = await worker.fetch(new Request("https://worker.test/"), env, ctx);
  const pageText = await pageRes.text();
  check(
    "parent web page is served at /",
    pageRes.status === 200 &&
      (pageRes.headers.get("content-type") || "").includes("text/html") &&
      pageText.includes("Netlock for parents") &&
      /content-security-policy/i.test(JSON.stringify([...pageRes.headers]))
  );
  const parentAlias = await worker.fetch(new Request("https://worker.test/parent"), env, ctx);
  check("parent web page answers at /parent too", parentAlias.status === 200);

  // 20h. Move a child to a new phone copies settings, backup, report and apps.
  const moveAcc = await signUpVerified("move-phone@example.com", "test-password-1", { ip: authIp() });
  const moveToken = moveAcc.data.token;
  const oldStart = await call("POST", "/pair/start", {
    body: { name: "Old Phone", platform: "ios", settings: { sites: ["old.example.com"], quietOn: true } },
    ip: "43.0.0.1",
  });
  const oldChild = oldStart.data;
  const oldClaim = await call("POST", "/pair/claim", { body: { code: oldChild.code }, token: moveToken, ip: "43.0.0.2" });
  check("move test: old phone is claimed", oldClaim.status === 200 && oldClaim.data.children.length === 1);
  await childCall("POST", "/apps", oldChild, { apps: [{ id: "com.example.game", name: "Game" }] });
  const oldBackup = await call("POST", `/child/${oldChild.childId}/backup`, { token: moveToken, body: { name: "School" } });
  check("move test: backup saved on old child", oldBackup.status === 200);
  await childCall("POST", "/status", oldChild, { running: true, queries: 5, blocked: 2 });

  const newStart = await call("POST", "/pair/start", {
    body: { name: "New Phone", platform: "android", settings: { sites: ["new.example.com"] } },
    ip: "43.0.0.3",
  });
  const newChild = newStart.data;
  const newClaim = await call("POST", "/pair/claim", {
    body: { code: newChild.code, fromChildId: oldChild.childId },
    token: moveToken,
    ip: "43.0.0.4",
  });
  check(
    "move test: new phone replaces the old phone",
    newClaim.status === 200 && newClaim.data.children.length === 1 && newClaim.data.children[0].childId === newChild.childId
  );
  const copied = newClaim.data.child;
  check(
    "move test: settings are copied from the old phone",
    copied.settings.sites.includes("old.example.com") && copied.settings.quietOn === true
  );
  check(
    "move test: backup, report and apps are copied",
    copied.backups.length === 1 && copied.backups[0].name === "School" &&
      copied.installedApps.some((a) => a.id === "com.example.game") &&
      copied.report.length >= 1
  );
  const oldAfterMove = await call("GET", `/child/${oldChild.childId}`, { token: moveToken });
  check("move test: old child record is gone", oldAfterMove.status === 404);
  const oldSync = await childCall("GET", "/sync", oldChild);
  check("move test: old phone link is ended", oldSync.status === 401);
  const newSync = await childCall("GET", "/sync", newChild);
  check("move test: new phone gets the copied settings on sync", newSync.status === 200 && newSync.data.settings.sites.includes("old.example.com"));

  // At the 2-child cap, replacing a child still works because the old place is freed.
  const extraStart = await call("POST", "/pair/start", { body: { name: "Second Phone", platform: "android" }, ip: "43.0.1.1" });
  const extraClaim = await call("POST", "/pair/claim", { body: { code: extraStart.data.code }, token: moveToken, ip: "43.0.1.2" });
  check("move test: family is full with two children", extraClaim.status === 200 && extraClaim.data.children.length === 2);
  const swapStart = await call("POST", "/pair/start", { body: { name: "Third Phone", platform: "ios" }, ip: "43.0.1.3" });
  const swapClaim = await call("POST", "/pair/claim", {
    body: { code: swapStart.data.code, fromChildId: newChild.childId },
    token: moveToken,
    ip: "43.0.1.4",
  });
  check(
    "move test: a full family can still replace a child phone",
    swapClaim.status === 200 && swapClaim.data.children.length === 2 && swapClaim.data.child.settings.sites.includes("old.example.com")
  );
  const soloAcc = await signUpVerified("solo-move@example.com", "test-password-1", { ip: authIp() });
  const unknownMoveStart = await call("POST", "/pair/start", { body: { name: "Solo" }, ip: "43.0.1.5" });
  const unknownMove = await call("POST", "/pair/claim", {
    body: { code: unknownMoveStart.data.code, fromChildId: "not-a-real-child" },
    token: soloAcc.data.token,
    ip: "43.0.1.6",
  });
  check("move test: an unknown source child is ignored", unknownMove.status === 200 && unknownMove.data.child.settings.sites.length === 0);

  // 20i. Brevo is used when BREVO_API_KEY is set.
  const brevoEnv = { ...env, RESEND_API_KEY: undefined, BREVO_API_KEY: "test-brevo-key" };
  const brevoSignup = await call("POST", "/auth/signup", {
    body: { email: "brevo-parent@example.com", password: "brevo-password-1" },
    ip: authIp(),
    useEnv: brevoEnv,
  });
  const brevoMail = brevoMails[brevoMails.length - 1];
  const brevoCode = String(brevoMail?.payload?.textContent || "").match(/\b(\d{6})\b/);
  check(
    "Brevo sends the verification code",
    brevoSignup.status === 200 &&
      !!brevoMail &&
      brevoMail.headers["api-key"] === "test-brevo-key" &&
      brevoMail.payload.sender?.name === "Netlock" &&
      brevoMail.payload.sender?.email === "test@netlock.local" &&
      brevoMail.payload.to?.[0]?.email === "brevo-parent@example.com" &&
      !!brevoCode
  );
}

console.log(failures === 0 ? "\nAll Worker tests passed." : `\n${failures} test(s) failed.`);
process.exit(failures === 0 ? 0 : 1);
