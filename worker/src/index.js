// Netlock family link API. Stores only link data and settings, never browsing history.
// Bind a KV namespace named NETLOCK in wrangler.toml.
//
// One parent phone has one family and up to 10 children. Data is split across
// small keys so that a child phone writing status never overwrites settings a
// parent phone is writing (KV has no transactions).

const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const CODE_LIFE_MS = 10 * 60 * 1000;
const TOKEN_LIFE_MS = 400 * 24 * 60 * 60 * 1000;
const MAX_CHILDREN = 10;
const CLAIM_LIMIT = 5;
const CLAIM_WINDOW_SECONDS = 3600;
const MAX_SITES = 50;
const MAX_ALLOW = 50;
const MAX_BLOCKED_APPS = 100;
const MAX_INSTALLED_APPS = 300;
const MAX_NAME = 60;
const MAX_EVENTS = 20;
const EVENT_DEDUPE_MS = 60 * 1000;

const CORS_HEADERS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization,content-type",
  "access-control-allow-methods": "GET,POST,OPTIONS",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
      ...CORS_HEADERS,
    },
  });
}

function randomText(length) {
  const bytes = new Uint8Array(length);
  crypto.getRandomValues(bytes);
  let out = "";
  for (const b of bytes) out += CODE_ALPHABET[b % CODE_ALPHABET.length];
  return out;
}

function randomToken() {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function readJson(request) {
  try {
    const body = await request.json();
    return body && typeof body === "object" ? body : {};
  } catch {
    return {};
  }
}

function cleanName(raw, fallback) {
  const text = String(raw ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, MAX_NAME);
  return text || fallback;
}

function normaliseCode(raw) {
  return String(raw ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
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
    sites: [],
    allow: [],
    blockedApps: [],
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
  const minute = (value, fallback) => {
    if (value === undefined || value === null) return fallback;
    const n = Number(value);
    if (!Number.isFinite(n)) return fallback;
    return Math.min(Math.max(Math.round(n), 0), 1439);
  };
  const bool = (value, fallback) => (typeof value === "boolean" ? value : fallback);
  const dailyLimit = (() => {
    if (body.dailyLimit === undefined || body.dailyLimit === null) return base.dailyLimit ?? 0;
    const n = Number(body.dailyLimit);
    if (!Number.isFinite(n) || n <= 0) return 0;
    return Math.min(Math.max(Math.round(n), 15), 12 * 60);
  })();
  return {
    adultFilter: bool(body.adultFilter, base.adultFilter),
    skinMask: bool(body.skinMask, base.skinMask),
    sites,
    allow,
    blockedApps,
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

function sanitiseEvent(body) {
  const kind = String(body.kind ?? "other").toLowerCase().replace(/[^a-z]/g, "").slice(0, 16) || "other";
  const detail = String(body.detail ?? "")
    .replace(/[\u0000-\u001f]/g, " ")
    .trim()
    .slice(0, 140);
  if (!detail) return null;
  return {
    id: randomToken().slice(0, 16),
    kind,
    detail,
    at: Date.now(),
  };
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
    appVersion: String(body.appVersion ?? "").slice(0, 20),
    lastSeen: Date.now(),
  };
}

// MARK: - Keys

const keyParent = (token) => `parent:${token}`;
const keyFamily = (familyId) => `family:${familyId}`;
const keyMember = (familyId, childId) => `family:${familyId}:child:${childId}`;
const keyMeta = (childId) => `child:${childId}:meta`;
const keySettings = (childId) => `child:${childId}:settings`;
const keyStatus = (childId) => `child:${childId}:status`;
const keyEvents = (childId) => `child:${childId}:events`;
const keyApps = (childId) => `child:${childId}:apps`;
const keyPair = (code) => `pair:${code}`;

// MARK: - Auth

async function parentSession(env, request) {
  const header = request.headers.get("authorization") || "";
  const token = header.replace(/^Bearer\s+/i, "").trim();
  if (!token) return null;
  const entry = await env.NETLOCK.get(keyParent(token), "json");
  if (!entry || !entry.familyId || entry.expiresAt < Date.now()) return null;
  return { token, familyId: entry.familyId };
}

async function childAuth(env, url) {
  const childId = url.searchParams.get("childId") || "";
  const secret = url.searchParams.get("secret") || "";
  if (!childId || !secret) return null;
  const meta = await env.NETLOCK.get(keyMeta(childId), "json");
  if (!meta || meta.secret !== secret) return null;
  return { childId, meta };
}

// MARK: - Records

async function listChildren(env, familyId) {
  const ids = [];
  let cursor;
  do {
    const page = await env.NETLOCK.list({
      prefix: `family:${familyId}:child:`,
      cursor,
      limit: 1000,
    });
    for (const key of page.keys || []) {
      const childId = key.name.slice(`family:${familyId}:child:`.length);
      if (childId) ids.push(childId);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);

  const records = await Promise.all(
    ids.map(async (childId) => {
      const [meta, settings, status, events, apps] = await Promise.all([
        env.NETLOCK.get(keyMeta(childId), "json"),
        env.NETLOCK.get(keySettings(childId), "json"),
        env.NETLOCK.get(keyStatus(childId), "json"),
        env.NETLOCK.get(keyEvents(childId), "json"),
        env.NETLOCK.get(keyApps(childId), "json"),
      ]);
      if (!meta) return null;
      return {
        childId,
        name: meta.name,
        platform: meta.platform || "unknown",
        model: meta.model || "",
        linkedAt: meta.linkedAt || 0,
        settings: fullSettings(settings),
        status: status || {},
        events: Array.isArray(events) ? events : [],
        installedApps: Array.isArray(apps && apps.apps) ? apps.apps : [],
      };
    })
  );
  return records.filter(Boolean).sort((a, b) => (a.linkedAt || 0) - (b.linkedAt || 0));
}

async function isMember(env, familyId, childId) {
  const entry = await env.NETLOCK.get(keyMember(familyId, childId), "json");
  return !!entry;
}

async function loadChild(env, familyId, childId) {
  if (!(await isMember(env, familyId, childId))) return null;
  const [meta, settings, status, events, apps] = await Promise.all([
    env.NETLOCK.get(keyMeta(childId), "json"),
    env.NETLOCK.get(keySettings(childId), "json"),
    env.NETLOCK.get(keyStatus(childId), "json"),
    env.NETLOCK.get(keyEvents(childId), "json"),
    env.NETLOCK.get(keyApps(childId), "json"),
  ]);
  if (!meta) return null;
  return {
    childId,
    name: meta.name,
    platform: meta.platform || "unknown",
    model: meta.model || "",
    linkedAt: meta.linkedAt || 0,
    settings: fullSettings(settings),
    status: status || {},
    events: Array.isArray(events) ? events : [],
    installedApps: Array.isArray(apps && apps.apps) ? apps.apps : [],
  };
}

async function deleteChild(env, childId) {
  await Promise.all([
    env.NETLOCK.delete(keyMeta(childId)),
    env.NETLOCK.delete(keySettings(childId)),
    env.NETLOCK.delete(keyStatus(childId)),
    env.NETLOCK.delete(keyEvents(childId)),
    env.NETLOCK.delete(keyApps(childId)),
  ]);
}

async function recordClaimFailure(env, ip) {
  const key = `claimfail:${ip}`;
  const current = (await env.NETLOCK.get(key, "json")) || { count: 0, expiresAt: 0 };
  const now = Date.now();
  const fresh = current.expiresAt > now ? current : { count: 0, expiresAt: now + CLAIM_WINDOW_SECONDS * 1000 };
  fresh.count += 1;
  await env.NETLOCK.put(key, JSON.stringify(fresh), {
    expirationTtl: Math.max(60, Math.ceil((fresh.expiresAt - now) / 1000)),
  });
}

function claimLimited(record, now) {
  return !!record && record.expiresAt > now && record.count >= CLAIM_LIMIT;
}

// MARK: - Routes

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    const method = request.method;

    if (method === "OPTIONS") {
      return new Response(null, { headers: CORS_HEADERS });
    }

    // Child starts a link. The child phone keeps childId and secret; the
    // parent only ever sees the 8-character code.
    if (path === "/pair/start" && method === "POST") {
      const body = await readJson(request);
      const childId = randomToken().slice(0, 16);
      const secret = randomToken();
      const code = randomText(8);
      const meta = {
        secret,
        name: cleanName(body.name, "Child phone"),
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
      await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
      await env.NETLOCK.put(keySettings(childId), JSON.stringify(initial));
      await env.NETLOCK.put(keyStatus(childId), JSON.stringify({}));
      await env.NETLOCK.put(keyPair(code), JSON.stringify({ childId, expiresAt: Date.now() + CODE_LIFE_MS }), {
        expirationTtl: Math.ceil(CODE_LIFE_MS / 1000),
      });
      return json({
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
      const failKey = `claimfail:${ip}`;
      const fails = await env.NETLOCK.get(failKey, "json");
      if (claimLimited(fails, Date.now())) {
        return json({ error: "Too many wrong codes. Try again in an hour." }, 429);
      }

      const body = await readJson(request);
      const code = normaliseCode(body.code);
      if (code.length !== 8) {
        await recordClaimFailure(env, ip);
        return json({ error: "Enter the 8-character code shown on the child phone." }, 400);
      }

      const pair = await env.NETLOCK.get(keyPair(code), "json");
      if (!pair || pair.expiresAt < Date.now()) {
        await recordClaimFailure(env, ip);
        return json({ error: "That code is wrong or has expired." }, 404);
      }

      const header = request.headers.get("authorization") || "";
      const hasToken = header.trim().length > 0;
      let session = null;
      if (hasToken) {
        session = await parentSession(env, request);
        if (!session) {
          return json({ error: "This parent link has expired. Pair this child again." }, 401);
        }
      }

      const childId = pair.childId;
      const meta = await env.NETLOCK.get(keyMeta(childId), "json");
      if (!meta) {
        await env.NETLOCK.delete(keyPair(code));
        return json({ error: "That child phone is no longer waiting." }, 404);
      }

      let familyId = session?.familyId;
      let token = session?.token;
      if (!familyId) {
        familyId = randomToken().slice(0, 16);
        await env.NETLOCK.put(
          keyFamily(familyId),
          JSON.stringify({
            name: cleanName(body.parentName, "Parent phone"),
            createdAt: Date.now(),
          })
        );
        token = randomToken();
        await env.NETLOCK.put(
          keyParent(token),
          JSON.stringify({ familyId, expiresAt: Date.now() + TOKEN_LIFE_MS })
        );
      }

      const already = await isMember(env, familyId, childId);
      if (!already) {
        const children = await listChildren(env, familyId);
        if (children.length >= MAX_CHILDREN) {
          return json({ error: `This parent phone already has ${MAX_CHILDREN} children.` }, 409);
        }
        await env.NETLOCK.put(
          keyMember(familyId, childId),
          JSON.stringify({ childId, name: meta.name, linkedAt: Date.now() })
        );
      }

      // A child that was linked to another family before must leave that
      // family, or the old parent phone could still read and change it.
      if (meta.familyId && meta.familyId !== familyId) {
        await env.NETLOCK.delete(keyMember(meta.familyId, childId));
      }
      meta.familyId = familyId;
      meta.linkedAt = meta.linkedAt || Date.now();
      await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
      await env.NETLOCK.delete(keyPair(code));
      await env.NETLOCK.delete(failKey);

      const child = await loadChild(env, familyId, childId);
      const children = await listChildren(env, familyId);
      return json({ token, familyId, childId, child, children });
    }

    // Parent: list every linked child.
    if (path === "/children" && method === "GET") {
      const session = await parentSession(env, request);
      if (!session) return json({ error: "This parent link has expired. Pair a child again." }, 401);
      const children = await listChildren(env, session.familyId);
      return json({ familyId: session.familyId, children });
    }

    // Parent routes for one child.
    const childMatch = path.match(/^\/child\/([A-Za-z0-9]+)(?:\/(name|settings|unlink))?$/);
    if (childMatch) {
      const session = await parentSession(env, request);
      if (!session) return json({ error: "This parent link has expired. Pair a child again." }, 401);
      const childId = childMatch[1];
      const action = childMatch[2] || "";
      if (!(await isMember(env, session.familyId, childId))) {
        return json({ error: "That child is not linked to this parent phone." }, 404);
      }

      if (action === "" && method === "GET") {
        const child = await loadChild(env, session.familyId, childId);
        if (!child) return json({ error: "Child phone not found." }, 404);
        return json({ child });
      }

      if (action === "name" && method === "POST") {
        const body = await readJson(request);
        const name = cleanName(body.name, "");
        if (!name) return json({ error: "Enter a name." }, 400);
        const meta = await env.NETLOCK.get(keyMeta(childId), "json");
        if (!meta) return json({ error: "Child phone not found." }, 404);
        meta.name = name;
        await env.NETLOCK.put(keyMeta(childId), JSON.stringify(meta));
        const member = await env.NETLOCK.get(keyMember(session.familyId, childId), "json");
        if (member) {
          member.name = name;
          await env.NETLOCK.put(keyMember(session.familyId, childId), JSON.stringify(member));
        }
        return json({ name });
      }

      if (action === "settings") {
        const existing = await env.NETLOCK.get(keySettings(childId), "json");
        if (method === "GET") {
          return json({ settings: fullSettings(existing) });
        }
        if (method === "POST") {
          const body = await readJson(request);
          const settings = sanitiseSettings(body, existing);
          await env.NETLOCK.put(keySettings(childId), JSON.stringify(settings));
          return json({ settings });
        }
      }

      if (action === "unlink" && method === "POST") {
        await env.NETLOCK.delete(keyMember(session.familyId, childId));
        await deleteChild(env, childId);
        return json({ ok: true });
      }

      return json({ error: "Not found." }, 404);
    }

    // Child phone pulls its link state and settings.
    if (path === "/sync" && method === "GET") {
      const auth = await childAuth(env, url);
      if (!auth) return json({ error: "This link is not valid any more." }, 401);
      const { childId, meta } = auth;
      const familyId = meta.familyId;
      const linked = !!familyId && (await isMember(env, familyId, childId));
      const settings = fullSettings(await env.NETLOCK.get(keySettings(childId), "json"));
      let parentName = null;
      if (linked) {
        const family = await env.NETLOCK.get(keyFamily(familyId), "json");
        parentName = family?.name || "Parent phone";
      }
      return json({
        linked,
        name: meta.name,
        parentName,
        linkedAt: meta.linkedAt || 0,
        settings,
        settingsVersion: settings.version || 0,
        serverTime: Date.now(),
      });
    }

    // Child phone reports its current state.
    if (path === "/status" && method === "POST") {
      const auth = await childAuth(env, url);
      if (!auth) return json({ error: "This link is not valid any more." }, 401);
      const { childId } = auth;
      const existing = await env.NETLOCK.get(keyStatus(childId), "json");
      // Limit writes to one per 20 seconds per child so a retry loop cannot
      // use up the KV write allowance.
      if (existing && existing.lastSeen && Date.now() - existing.lastSeen < 20_000) {
        return json({ ok: true, throttled: true });
      }
      const body = await readJson(request);
      await env.NETLOCK.put(keyStatus(childId), JSON.stringify(sanitiseStatus(body)));
      return json({ ok: true });
    }

    // Child phone reports the apps installed on it, so the parent can choose
    // which ones to block. The parent never sends Screen Time tokens: it sends
    // bundle ids back, and the child phone makes the tokens itself.
    if (path === "/apps" && method === "POST") {
      const auth = await childAuth(env, url);
      if (!auth) return json({ error: "This link is not valid any more." }, 401);
      const body = await readJson(request);
      const apps = sanitiseInstalledApps(body.apps);
      const existing = await env.NETLOCK.get(keyApps(auth.childId), "json");
      const same = existing && JSON.stringify(existing.apps || []) === JSON.stringify(apps);
      if (!same) {
        await env.NETLOCK.put(keyApps(auth.childId), JSON.stringify({ apps, at: Date.now() }));
      }
      return json({ ok: true, count: apps.length });
    }

    // Child phone reports something the parent should know about: a change
    // done on the child phone, a wrong PIN, or protection trouble.
    if (path === "/event" && method === "POST") {
      const auth = await childAuth(env, url);
      if (!auth) return json({ error: "This link is not valid any more." }, 401);
      const { childId, meta } = auth;
      if (!meta.familyId) return json({ error: "This child is not linked." }, 404);
      const body = await readJson(request);
      const event = sanitiseEvent(body);
      if (!event) return json({ error: "Enter an event detail." }, 400);
      const existing = await env.NETLOCK.get(keyEvents(childId), "json");
      const events = Array.isArray(existing) ? existing : [];
      const latest = events[0];
      if (latest && latest.kind === event.kind && latest.detail === event.detail && event.at - latest.at < EVENT_DEDUPE_MS) {
        return json({ ok: true, deduped: true });
      }
      const next = [event, ...events].slice(0, MAX_EVENTS);
      await env.NETLOCK.put(keyEvents(childId), JSON.stringify(next));
      return json({ ok: true, event });
    }

    // Child phone ends the link itself.
    if (path === "/unlink" && method === "POST") {
      const auth = await childAuth(env, url);
      if (!auth) return json({ error: "This link is not valid any more." }, 401);
      const { childId, meta } = auth;
      if (meta.familyId) {
        await env.NETLOCK.delete(keyMember(meta.familyId, childId));
      }
      await deleteChild(env, childId);
      return json({ ok: true });
    }

    return json({ error: "Not found." }, 404);
  },
};
