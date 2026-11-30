// Shieldbo leaderboard server (the game was called Shielded at first, so the Cloudflare worker is
// still named "shielded", its database "shielded-scores" and its address shielded.daiphung.com): a Cloudflare Worker with a D1 database bound as DB.
// Trimmed from Stardust Salvage's worker.js: only the leaderboard (no stats, no website, no web game).
//   POST /api/score {i, n, b, s, p, v}   a finished game's score -> {ok, rank, score, total, next, now}
//   POST /api/board {b, n, i, since}      the top rows and your own rank -> {rows, me, total, passed, now}
//   POST /api/pilot {i, n}                reserve a new soldier name -> {ok} or 409 {taken}
//   GET  /leaderboard                     the public page: top 100 (add ?board=test for the editor/debug board)
//   GET  /play/                           the web game (site/play/); "/" goes there
// The tables are created on first use. Boards: "all" (the game) and "all_test" (editor and debug builds).
// Deploy: paste this file into the worker's code editor in the Cloudflare dashboard (or `npx wrangler deploy`).

// Soldier names are built only from these words (kid-friendly, no free text: nothing to moderate).
// Keep the lists the same as NAMES in modules/leaderboard.gd.
const NAME_FIRST = ["Sergeant", "Private", "Corporal", "Major", "Captain", "Ranger", "Commando", "Rookie",
  "Steel", "Lucky", "Brave", "Rapid", "Mighty", "Silent", "Bold", "Iron"];
const NAME_SECOND = ["Viper", "Falcon", "Cobra", "Thunder", "Blaze", "Wolf", "Hawk", "Tank", "Rocket", "Bolt",
  "Badger", "Rhino", "Eagle", "Bear", "Bulldog", "Panther", "Shark", "Moose", "Otter", "Fox"];
const BOARDS = ["all", "all_test"];
const MAX_SCORE = 1000000;  // refuses obvious fakes; a real run would need an unbroken streak of ~3,000 blocks to get here

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;
    // The web build may run on other sites (game portals), so the API answers browsers from any page
    if (request.method === "OPTIONS" && path.startsWith("/api/")) {
      return new Response(null, { status: 204, headers: { ...CORS, "Access-Control-Max-Age": "86400" } });
    }
    if (path === "/api/score") return handleScore(request, env);
    if (path === "/api/board") return handleBoard(request, url, env);
    if (path === "/api/pilot") return handlePilot(request, env);
    if (path === "/leaderboard" || path === "/leaderboard/") return leaderboardPage(url, env);
    if (path === "/" || path === "/play") return Response.redirect(new URL("/play/" + url.search, url).toString(), 302);

    // /play/... is the web game (site/play/, Godot's web export). Its engine is kept only as index.wasm.gz: the raw
    // ~40 MB file is over Cloudflare's 25 MB per-file limit, so it is served gzipped whenever the game asks for
    // index.wasm (the same trick as Stardust Salvage).
    if (path.startsWith("/play/") && env.ASSETS) {
      if (path.endsWith("/index.wasm")) {
        const gz = await env.ASSETS.fetch(new Request(new URL(path + ".gz", url), request));
        if (!gz.ok) return gz;
        return new Response(gz.body, {
          encodeBody: "manual",
          headers: { "Content-Type": "application/wasm", "Content-Encoding": "gzip", "Cache-Control": "public, max-age=3600" },
        });
      }
      // Always check for a newer game (index.pck, index.js, index.html) when the page loads: phones otherwise keep
      // playing an old copy after an update. Unchanged files still come from the browser's cache (a tiny ETag check).
      const res = await env.ASSETS.fetch(request);
      const headers = new Headers(res.headers);
      headers.set("Cache-Control", "no-cache");
      return new Response(res.body, { status: res.status, statusText: res.statusText, headers });
    }
    return new Response("Not found", { status: 404, headers: { "Content-Type": "text/plain" } });
  },
};

// Google's pre-launch test phones (Play Console) play the game automatically: keep them off the boards.
const GOOGLE_ASNS = [15169, 19527, 36040, 36384, 36385, 36492, 43515, 139070, 139190, 396982];
function fromGoogleLab(request, d) {
  if (d && Number(d.lab) === 1) return true;
  const asn = Number(request.cf?.asn);
  const org = String(request.cf?.asOrganization ?? "");
  return GOOGLE_ASNS.includes(asn) || (/google/i.test(org) && !/fiber/i.test(org));
}

const clean = (v, max) => String(v ?? "").replace(/[^a-z0-9._-]/gi, "").slice(0, max);
const num = (v) => (Number.isFinite(Number(v)) ? Math.max(0, Math.min(1e9, Math.round(Number(v)))) : null);


function validName(n) {
  const m = /^([A-Za-z]+) ([A-Za-z]+) ([1-9][0-9]?)$/.exec(String(n ?? ""));
  return !!m && NAME_FIRST.includes(m[1]) && NAME_SECOND.includes(m[2]);
}

const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "GET, POST, OPTIONS", "Access-Control-Allow-Headers": "Content-Type" };
const json = (obj, status = 200, cache = "no-store") => new Response(JSON.stringify(obj), {
  status, headers: { "Content-Type": "application/json", "Cache-Control": cache, "Access-Control-Allow-Origin": "*" },
});

async function readJson(request) {
  try {
    const text = await request.text();
    if (text.length > 2000) return null;
    const b = JSON.parse(text);
    return b && typeof b === "object" ? b : null;
  } catch {
    return null;
  }
}

let lbReady = false;
async function ensureLeaderboard(db) {
  if (lbReady) return;
  await db.batch([
    db.prepare(`CREATE TABLE IF NOT EXISTS scores (board TEXT, day INTEGER, install TEXT, name TEXT, country TEXT,
      score INTEGER, ts INTEGER, platform TEXT, version TEXT, PRIMARY KEY (board, day, install))`),
    db.prepare("CREATE INDEX IF NOT EXISTS scores_rank ON scores(board, day, score DESC)"),
    db.prepare("CREATE TABLE IF NOT EXISTS pilots (install TEXT PRIMARY KEY, name TEXT UNIQUE, last_post INTEGER)"),
  ]);
  lbReady = true;
}

// Give this player the name (and rename their rows). False if another player already has it.
async function claimName(db, install, name) {
  const other = await db.prepare("SELECT install FROM pilots WHERE name = ?").bind(name).first();
  if (other && other.install !== install) return false;
  try {
    await db.prepare(`INSERT INTO pilots (install, name, last_post) VALUES (?, ?, 0)
      ON CONFLICT(install) DO UPDATE SET name = excluded.name`).bind(install, name).run();
  } catch {
    return false;  // someone took it a moment ago
  }
  await db.prepare("UPDATE scores SET name = ? WHERE install = ?").bind(name, install).run();
  return true;
}

// Your rank on a board, plus "next": the pilot just above you (the one to beat), and "now" (server time,
// which the game sends back later as "since" to ask who passed it meanwhile).
async function myRank(db, board, day, install) {
  const now = Date.now();
  const total = (await db.prepare("SELECT COUNT(*) AS n FROM scores WHERE board = ? AND day = ?").bind(board, day).first()).n;
  const row = await db.prepare("SELECT score, ts FROM scores WHERE board = ? AND day = ? AND install = ?").bind(board, day, install).first();
  if (!row) return { rank: null, score: null, total, next: null, now };
  // Two counts instead of one with OR, so each can use the (board, day, score) index rather than read the whole board
  const higher = (await db.prepare("SELECT COUNT(*) AS n FROM scores WHERE board = ? AND day = ? AND score > ?")
    .bind(board, day, row.score).first()).n;
  const tiedEarlier = (await db.prepare("SELECT COUNT(*) AS n FROM scores WHERE board = ? AND day = ? AND score = ? AND ts < ?")
    .bind(board, day, row.score, row.ts).first()).n;
  const better = higher + tiedEarlier;
  const above = better ? await db.prepare(`SELECT name, country, score FROM scores WHERE board = ? AND day = ? AND (score > ? OR (score = ? AND ts < ?))
    ORDER BY score ASC, ts DESC LIMIT 1`).bind(board, day, row.score, row.score, row.ts).first() : null;
  const next = above ? { name: above.name, country: above.country || "", score: above.score } : null;
  return { rank: better + 1, score: row.score, total, next, now };
}

async function topRows(db, board, day, limit) {
  const r = await db.prepare("SELECT name, country, score FROM scores WHERE board = ? AND day = ? ORDER BY score DESC, ts ASC LIMIT ?")
    .bind(board, day, limit).all();
  return r.results.map((x, i) => ({ rank: i + 1, name: x.name, country: x.country || "", score: x.score }));
}

// POST /api/score {i, n, b, s, p, v}: post a finished game's score
async function handleScore(request, env) {
  if (request.method !== "POST") return json({ ok: false }, 405);
  if (!env.DB) return json({ ok: false }, 503);
  const b = await readJson(request);
  if (!b) return json({ ok: false, error: "bad" }, 400);
  const install = clean(b.i, 40);
  const name = String(b.n ?? "");
  const board = String(b.b ?? "");
  if (install.length < 16 || !BOARDS.includes(board) || !validName(name)) return json({ ok: false, error: "bad" }, 400);
  if (fromGoogleLab(request, b)) return json({ ok: false, error: "rejected" }, 422);  // Google's test phones stay off the boards
  const day = 0;  // Shieldbo has one all-time board (the day column is kept so a Daily board can be added later)
  const score = num(b.s) ?? 0;
  if (score <= 0 || score > MAX_SCORE) return json({ ok: false, error: "rejected" }, 422);
  await ensureLeaderboard(env.DB);
  const now = Date.now();
  const pilot = await env.DB.prepare("SELECT name, last_post FROM pilots WHERE install = ?").bind(install).first();
  if (pilot && now - (pilot.last_post || 0) < 10000) return json({ ok: false, error: "slow" }, 429);
  if (!pilot || pilot.name !== name) {
    if (!(await claimName(env.DB, install, name))) return json({ ok: false, taken: true }, 409);
  }
  await env.DB.prepare("UPDATE pilots SET last_post = ? WHERE install = ?").bind(now, install).run();
  const country = clean(request.cf?.country, 2).toUpperCase() || null;
  await env.DB.prepare(`INSERT INTO scores (board, day, install, name, country, score, ts, platform, version)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(board, day, install) DO UPDATE SET name = excluded.name, country = COALESCE(excluded.country, scores.country),
      platform = excluded.platform, version = excluded.version,
      ts = CASE WHEN excluded.score > scores.score THEN excluded.ts ELSE scores.ts END,
      score = MAX(scores.score, excluded.score)`)
    .bind(board, day, install, name, country, score, now, clean(b.p, 12), clean(b.v, 12)).run();
  return json({ ok: true, ...(await myRank(env.DB, board, day, install)) });
}

// POST /api/board {b, n, i, since}: the top rows and (with i) your own rank. GET works too, without "me".
// With "since" (a "now" from an earlier answer): "passed" = pilots above you whose best was set after that
// (closest first; the game works out how many really passed it from its old rank).
async function handleBoard(request, url, env) {
  const b = request.method === "POST" ? (await readJson(request)) || {} : Object.fromEntries(url.searchParams);
  if (!env.DB) return json({ rows: [], me: null, total: 0 });
  const board = String(b.b ?? "all");
  if (!BOARDS.includes(board)) return json({ error: "board" }, 400);
  await ensureLeaderboard(env.DB);
  const day = 0;
  const limit = Math.max(1, Math.min(100, Math.floor(Number(b.n)) || 10));
  const install = request.method === "POST" ? clean(b.i, 40) : "";
  const rows = await topRows(env.DB, board, day, limit);
  const me = install.length >= 16 ? await myRank(env.DB, board, day, install) : null;
  const total = me ? me.total : (await env.DB.prepare("SELECT COUNT(*) AS n FROM scores WHERE board = ? AND day = ?").bind(board, day).first()).n;
  const since = Number(b.since) || 0;
  let passed = [];
  if (me && me.score != null && since > 0) {
    passed = (await env.DB.prepare(`SELECT name, country, score FROM scores WHERE board = ? AND day = ? AND score > ? AND ts > ?
      ORDER BY score ASC LIMIT 5`).bind(board, day, me.score, since).all()).results.map((r) => ({ name: r.name, country: r.country || "", score: r.score }));
  }
  return json({ board, day, rows, me, total, passed, now: Date.now() });
}

// POST /api/pilot {i, n}: a new pilot name (re-rolled in the game)
async function handlePilot(request, env) {
  if (request.method !== "POST") return json({ ok: false }, 405);
  if (!env.DB) return json({ ok: false }, 503);
  const b = await readJson(request);
  const install = clean(b?.i, 40);
  const name = String(b?.n ?? "");
  if (install.length < 16 || !validName(name)) return json({ ok: false, error: "bad" }, 400);
  await ensureLeaderboard(env.DB);
  if (!(await claimName(env.DB, install, name))) return json({ ok: false, taken: true }, 409);
  return json({ ok: true });
}

// GET /leaderboard: the public page, top 100 all-time, in the game's Contra colours. ?board=test shows the board
// that editor and debug builds post to (handy while testing; real players never land there).
async function leaderboardPage(url, env) {
  const flag = (cc) => (/^[A-Z]{2}$/.test(cc || "") ? String.fromCodePoint(...[...cc].map((c) => 0x1f1e6 + c.charCodeAt(0) - 65)) : "");
  const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const fmt = (v) => Number(v || 0).toLocaleString("en-AU");
  const test = url.searchParams.get("board") === "test";
  const board = test ? "all_test" : "all";
  // Cloudflare doesn't cache a Worker's answers on its own: keep each page for 60 s at the edge so a shared link
  // doesn't run the top-100 query on every view
  const cache = caches.default;
  const hit = await cache.match(url.toString());
  if (hit) return hit;
  let rows = [];
  let total = 0;
  let down = !env.DB;
  try {
    if (env.DB) {
      await ensureLeaderboard(env.DB);
      rows = await topRows(env.DB, board, 0, 100);
      total = (await env.DB.prepare("SELECT COUNT(*) AS n FROM scores WHERE board = ? AND day = 0").bind(board).first()).n;
    }
  } catch {
    down = true;  // a database hiccup: say so (not "no scores"), and don't cache it
  }
  const medal = (n) => (n <= 3 ? `<span class="m m${n}">${n}</span>` : String(n));
  const table = rows.length
    ? `<div class="board"><table>${rows.map((r) => `<tr><td class="r">${medal(r.rank)}</td><td class="f">${flag(r.country)}</td><td class="n">${esc(r.name)}</td><td class="s">${fmt(r.score)}</td></tr>`).join("")}</table></div>`
    : `<div class="empty">${down ? "Scores are unavailable right now. Try again soon." : "No scores yet. Be the first!"}</div>`;
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Leaderboard · Shieldbo</title>
<meta name="description" content="Top soldiers in Shieldbo: block the missiles, rockets, lasers and Tesla bolts with nothing but a shield.">
<style>:root{--top:#08081a;--bottom:#0c3214;--card:#101018;--line:#24242e;--text:#fcfcfc;--muted:#bcbcbc;--gold:#f8b800;--red:#f83800;--blue:#3cbcfc}
*{box-sizing:border-box}html{background:var(--top)}body{margin:0;min-height:100vh;background:linear-gradient(var(--top),var(--bottom));color:var(--text);
font:16px/1.4 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
.wrap{max-width:640px;margin:0 auto;padding:24px 16px 40px}
h1{font-weight:900;letter-spacing:1px;color:var(--text);margin:4px 0 0;font-size:40px;text-shadow:0 3px 0 var(--red)}
.sub{color:var(--gold);margin:4px 0 18px;font-weight:700;text-transform:uppercase;letter-spacing:1px;font-size:14px}
.test{display:inline-block;background:var(--red);color:var(--text);border-radius:6px;padding:2px 8px;margin-left:6px;font-size:12px}
.board{border:2px solid var(--gold);border-radius:10px;overflow:hidden;background:var(--card)}table{width:100%;border-collapse:collapse}
td{padding:11px 12px;border-bottom:1px solid var(--line)}tr:nth-child(even) td{background:#15151f}tr:last-child td{border-bottom:0}
td.r{width:56px;text-align:center;color:var(--muted);font-weight:700}td.f{width:34px;font-size:20px;padding-left:0;padding-right:0}
td.n{font-weight:600}td.s{text-align:right;font-variant-numeric:tabular-nums;font-weight:800;color:var(--gold)}
.m{display:inline-block;width:30px;height:30px;line-height:30px;border-radius:6px;color:#101018;font-weight:800}
.m1{background:var(--gold)}.m2{background:var(--muted)}.m3{background:#fca044}
.empty{padding:28px;text-align:center;color:var(--muted);background:var(--card);border:2px solid var(--gold);border-radius:10px}
.foot{color:var(--muted);font-size:14px;margin-top:16px}.foot a{color:var(--blue)}</style></head>
<body><div class="wrap"><h1>SHIELDBO</h1><p class="sub">Leaderboard · all-time best${test ? '<span class="test">TEST BOARD</span>' : ""}</p>
${table}
<p class="foot">${fmt(total)} soldier${total === 1 ? "" : "s"} on this board. Soldier names are made up by the game; no personal details are shown.${test ? ' <a href="/leaderboard">See the real board</a>' : ""}</p>
<p class="foot"><a href="/play/" style="color:var(--gold);font-weight:800">PLAY SHIELDBO IN YOUR BROWSER</a></p>
</div></body></html>`;
  const res = new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": down ? "no-store" : "public, max-age=60" } });
  if (!down) await cache.put(url.toString(), res.clone());
  return res;
}
