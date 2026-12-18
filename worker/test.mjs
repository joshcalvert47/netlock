// Runs the Worker against an in-memory KV store. No network or Cloudflare
// account needed: node worker/test.mjs
import worker from "./src/index.js";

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

const env = { NETLOCK: new MemoryKV() };
let failures = 0;

function check(name, condition, detail = "") {
  if (condition) {
    console.log(`ok   ${name}`);
  } else {
    failures += 1;
    console.log(`FAIL ${name} ${detail}`);
  }
}

async function call(method, path, { body, token, ip = "1.1.1.1" } = {}) {
  const headers = { "cf-connecting-ip": ip };
  if (body !== undefined) headers["content-type"] = "application/json";
  if (token) headers.authorization = `Bearer ${token}`;
  const request = new Request(`https://worker.test${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const response = await worker.fetch(request, env);
  const data = await response.json().catch(() => ({}));
  return { status: response.status, data };
}

async function startChild(name) {
  const res = await call("POST", "/pair/start", {
    body: { name, platform: "ios", model: "iPhone" },
  });
  return res.data;
}

// 1. Pair first child and create the family.
const childA = await startChild("Mia's iPhone");
check("pair start returns code and secret", childA.code?.length === 8 && !!childA.secret && !!childA.childId);

const badCode = await call("POST", "/pair/claim", { body: { code: "ZZZZZZZZ" }, ip: "2.2.2.2" });
check("wrong code is refused", badCode.status === 404);

const claimA = await call("POST", "/pair/claim", {
  body: { code: childA.code, parentName: "Mum's iPhone" },
  ip: "2.2.2.2",
});
check("first claim returns token and child", claimA.status === 200 && !!claimA.data.token && claimA.data.children.length === 1);
const token = claimA.data.token;

const reuse = await call("POST", "/pair/claim", { body: { code: childA.code }, ip: "2.2.2.2" });
check("code works only once", reuse.status === 404);

// 2. Add a second and third child to the same family.
const childB = await startChild("Leo's iPhone");
const claimB = await call("POST", "/pair/claim", {
  body: { code: childB.code, parentName: "Mum's iPhone" },
  token,
  ip: "2.2.2.2",
});
check("second claim keeps the same token and family", claimB.status === 200 && claimB.data.token === token && claimB.data.children.length === 2);

const childC = await startChild("Ana's iPhone");
const claimC = await call("POST", "/pair/claim", { body: { code: childC.code }, token, ip: "2.2.2.2" });
check("third child joins the family", claimC.status === 200 && claimC.data.children.length === 3);

const list = await call("GET", "/children", { token });
check("children list has all three", list.status === 200 && list.data.children.length === 3);
check("children list has no secrets", !JSON.stringify(list.data).includes(childA.secret));

// 3. Child sync sees the link and the parent name.
const syncA = await call("GET", `/sync?childId=${childA.childId}&secret=${childA.secret}`);
check("child sync is linked", syncA.status === 200 && syncA.data.linked === true && syncA.data.parentName === "Mum's iPhone");
check("child sync has default settings", syncA.data.settings.adultFilter === true && syncA.data.settings.version === 1);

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

const syncA2 = await call("GET", `/sync?childId=${childA.childId}&secret=${childA.secret}`);
check("child sees new settings", syncA2.data.settings.version === 2 && syncA2.data.settings.skinMask === false && syncA2.data.settings.quietOn === true);
check("child sees blocked apps", syncA2.data.settings.blockedApps.includes("com.burbn.instagram"));

// 5. Child status write does not touch settings.
const status = await call("POST", `/status?childId=${childA.childId}&secret=${childA.secret}`, {
  body: { running: true, paused: false, revoked: false, pinSet: true, queries: 120, blocked: 9, canary: "filtered", appVersion: "1.7" },
});
check("status accepted", status.status === 200 && status.data.ok === true);

const childRead = await call("GET", `/child/${childA.childId}`, { token });
check("status and settings both survive", childRead.data.child.status.queries === 120 && childRead.data.child.settings.version === 2);

const appsPost = await call("POST", `/apps?childId=${childA.childId}&secret=${childA.secret}`, {
  body: {
    apps: [
      { id: "com.burbn.instagram", name: "Instagram" },
      { id: "com.burbn.instagram", name: "Instagram again" },
      { id: "com.example.game", name: "" },
      { id: "bad id!", name: "Bad" },
    ],
  },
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
const appsBadAuth = await call("POST", `/apps?childId=${childA.childId}&secret=wrong`, {
  body: { apps: [] },
});
check("app list needs the child secret", appsBadAuth.status === 401);

const throttled = await call("POST", `/status?childId=${childA.childId}&secret=${childA.secret}`, {
  body: { running: false, queries: 999 },
});
check("status is throttled within 20 seconds", throttled.data.throttled === true);

// 6. Ownership: another parent family cannot read or change this child.
const otherChild = await startChild("Other child");
const otherClaim = await call("POST", "/pair/claim", { body: { code: otherChild.code }, ip: "3.3.3.3" });
const otherToken = otherClaim.data.token;
const peek = await call("GET", `/child/${childA.childId}`, { token: otherToken });
check("other family cannot read the child", peek.status === 404);
const poke = await call("POST", `/child/${childA.childId}/settings`, { token: otherToken, body: { skinMask: true } });
check("other family cannot change the child", poke.status === 404);
const badToken = await call("GET", "/children", { token: "nope" });
check("bad token is refused", badToken.status === 401);

// 7. Child cannot write settings or read another child.
const childWrite = await call("POST", `/child/${childA.childId}/settings`, {
  body: { skinMask: true },
});
check("child without parent token cannot write settings", childWrite.status === 401);
const wrongSecret = await call("GET", `/sync?childId=${childA.childId}&secret=wrong`);
check("wrong child secret is refused", wrongSecret.status === 401);

// 7b. Parent-controlled extras and child change events.
const childExtras = await startChild("Extra settings child");
const extrasClaim = await call("POST", "/pair/claim", { body: { code: childExtras.code }, token: otherToken, ip: "3.3.3.3" });
check("extra child joins family", extrasClaim.status === 200);
const extrasDefault = await call("GET", `/sync?childId=${childExtras.childId}&secret=${childExtras.secret}`);
check(
  "new settings fields have defaults",
  extrasDefault.data.settings.dailyLimit === 0 &&
    extrasDefault.data.settings.keepEssentials === true &&
    extrasDefault.data.settings.allowOtherVPN === false &&
    extrasDefault.data.settings.denyRemoval === true &&
    extrasDefault.data.settings.denyInstalls === true
);
const extrasSave = await call("POST", `/child/${childExtras.childId}/settings`, {
  token: otherToken,
  body: { dailyLimit: 5, keepEssentials: false, allowOtherVPN: true, denyRemoval: false, denyInstalls: false },
});
check(
  "new settings fields are saved and clamped",
  extrasSave.data.settings.dailyLimit === 15 &&
    extrasSave.data.settings.keepEssentials === false &&
    extrasSave.data.settings.allowOtherVPN === true &&
    extrasSave.data.settings.denyRemoval === false &&
    extrasSave.data.settings.denyInstalls === false
);

const eventPost = await call("POST", `/event?childId=${childExtras.childId}&secret=${childExtras.secret}`, {
  body: { kind: "pin", detail: "Someone entered a wrong PIN." },
});
check("child event accepted", eventPost.status === 200 && eventPost.data.ok === true && !!eventPost.data.event);
const eventDup = await call("POST", `/event?childId=${childExtras.childId}&secret=${childExtras.secret}`, {
  body: { kind: "pin", detail: "Someone entered a wrong PIN." },
});
check("same event is deduped within a minute", eventDup.data.deduped === true);
await call("POST", `/event?childId=${childExtras.childId}&secret=${childExtras.secret}`, {
  body: { kind: "setting", detail: "Adult filter was turned off on the child phone." },
});
const eventRead = await call("GET", `/child/${childExtras.childId}`, { token: otherToken });
check(
  "parent sees child events newest first",
  eventRead.data.child.events.length === 2 &&
    eventRead.data.child.events[0].detail === "Adult filter was turned off on the child phone."
);
const eventList = await call("GET", "/children", { token: otherToken });
const listedExtra = eventList.data.children.find((c) => c.childId === childExtras.childId);
check("children list carries events", listedExtra && listedExtra.events.length === 2);
const eventOther = await call("GET", `/child/${childA.childId}`, { token: otherToken });
check("other family cannot read child events", eventOther.status === 404);
const eventAuth = await call("POST", `/event?childId=${childExtras.childId}&secret=wrong`, {
  body: { kind: "pin", detail: "x" },
});
check("event needs the child secret", eventAuth.status === 401);

// 8. Rename.
const rename = await call("POST", `/child/${childB.childId}/name`, { token, body: { name: "Leo's iPad" } });
check("rename works", rename.status === 200 && rename.data.name === "Leo's iPad");
const list2 = await call("GET", "/children", { token });
check("renamed child shows in list", list2.data.children.some((c) => c.name === "Leo's iPad"));

// 9. Parent unlink removes the child from the list and stops its sync.
const unlink = await call("POST", `/child/${childB.childId}/unlink`, { token });
check("parent unlink works", unlink.status === 200);
const list3 = await call("GET", "/children", { token });
check("unlinked child is gone from list", list3.data.children.length === 2);
const syncB = await call("GET", `/sync?childId=${childB.childId}&secret=${childB.secret}`);
check("unlinked child sync is refused", syncB.status === 401);

// 10. Child unlink removes itself.
const childUnlink = await call("POST", `/unlink?childId=${childC.childId}&secret=${childC.secret}`);
check("child unlink works", childUnlink.status === 200);
const list4 = await call("GET", "/children", { token });
check("child-unlinked child is gone", list4.data.children.length === 1);

// 11. Child sends its current settings on pair start.
const childD = await call("POST", "/pair/start", {
  body: {
    name: "D's iPhone",
    platform: "ios",
    settings: { skinMask: false, sites: ["school.example.com"], quietOn: true, quietStart: 600, quietEnd: 420 },
  },
});
const syncD = await call("GET", `/sync?childId=${childD.data.childId}&secret=${childD.data.secret}`);
check(
  "initial settings from the child are kept",
  syncD.data.settings.skinMask === false &&
    syncD.data.settings.sites[0] === "school.example.com" &&
    syncD.data.settings.quietStart === 600
);

// 12. Moving a child to another family removes it from the old family.
const childE = await startChild("E's iPhone");
const familyOne = await call("POST", "/pair/claim", { body: { code: childE.code }, ip: "6.6.6.6" });
const familyTwoChild = await startChild("F's iPhone");
const familyTwo = await call("POST", "/pair/claim", { body: { code: familyTwoChild.code }, ip: "7.7.7.7" });
const moveCode = "ABCDEFGH";
await env.NETLOCK.put(`pair:${moveCode}`, JSON.stringify({ childId: childE.childId, expiresAt: Date.now() + 600_000 }));
const move = await call("POST", "/pair/claim", { body: { code: moveCode }, token: familyTwo.data.token, ip: "7.7.7.7" });
check("child moves to the new family", move.status === 200);
const oldRead = await call("GET", `/child/${childE.childId}`, { token: familyOne.data.token });
check("old family can no longer read the moved child", oldRead.status === 404);
const newRead = await call("GET", `/child/${childE.childId}`, { token: familyTwo.data.token });
check("new family can read the moved child", newRead.status === 200);

// 13. Family cap: 10 children.
for (let i = 0; i < 9; i += 1) {
  const extra = await startChild(`Extra ${i}`);
  const res = await call("POST", "/pair/claim", { body: { code: extra.code }, token, ip: "4.4.4.4" });
  if (res.status !== 200) check(`extra child ${i} joins`, false, JSON.stringify(res.data));
}
const eleventh = await startChild("Eleventh");
const full = await call("POST", "/pair/claim", { body: { code: eleventh.code }, token, ip: "4.4.4.4" });
check("11th child is refused", full.status === 409);

// 14. Claim rate limit: 5 wrong codes per IP per hour.
for (let i = 0; i < 5; i += 1) {
  await call("POST", "/pair/claim", { body: { code: "AAAAAAAA" }, ip: "9.9.9.9" });
}
const limited = await call("POST", "/pair/claim", { body: { code: "AAAAAAAA" }, ip: "9.9.9.9" });
check("6th wrong code is rate limited", limited.status === 429);

// 15. Expired code fails.
const expired = await startChild("Expired");
const pairKey = `pair:${expired.code}`;
const stored = await env.NETLOCK.get(pairKey, "json");
stored.expiresAt = Date.now() - 1;
await env.NETLOCK.put(pairKey, JSON.stringify(stored));
const expiredClaim = await call("POST", "/pair/claim", { body: { code: expired.code }, ip: "5.5.5.5" });
check("expired code is refused", expiredClaim.status === 404);

console.log(failures === 0 ? "\nAll Worker tests passed." : `\n${failures} test(s) failed.`);
process.exit(failures === 0 ? 0 : 1);
