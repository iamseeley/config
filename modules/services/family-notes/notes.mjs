/* family.seeley.me notes and flags
 *
 * A small HTTP service over SQLite. No dependencies: node:sqlite and node:http
 * are both built in. Caddy sits in front and handles the shared family
 * password, so anyone reaching this is already family; the service itself
 * does no authentication and must never be exposed directly.
 *
 *   node notes.mjs            # PORT, DB_PATH, ADMIN_TOKEN from the environment
 *
 * GET  /api/notes?person=A-20      every note and flag for one person
 * POST /api/notes                  {person, factId?, author, body, kind}
 * GET  /api/counts                 {A-20: 3, ...} so index pages can show a count
 * DELETE /api/notes/:id            requires X-Admin-Token
 */
import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { randomUUID } from "node:crypto";

const PORT = Number(process.env.PORT || 8787);
const DB_PATH = process.env.DB_PATH || "./notes.db";
const ADMIN_TOKEN = process.env.ADMIN_TOKEN || "";
const MAX_BODY = 4000;
const MAX_AUTHOR = 80;

const db = new DatabaseSync(DB_PATH);
db.exec(`
  CREATE TABLE IF NOT EXISTS notes (
    id        TEXT PRIMARY KEY,
    person    TEXT NOT NULL,
    fact_id   TEXT,
    kind      TEXT NOT NULL DEFAULT 'note',
    author    TEXT NOT NULL,
    body      TEXT NOT NULL,
    created   TEXT NOT NULL
  );
  CREATE INDEX IF NOT EXISTS notes_person ON notes(person);
`);

const q = {
  byPerson: db.prepare(
    "SELECT id, person, fact_id, kind, author, body, created FROM notes WHERE person = ? ORDER BY created"
  ),
  counts: db.prepare("SELECT person, COUNT(*) n FROM notes GROUP BY person"),
  insert: db.prepare(
    "INSERT INTO notes (id, person, fact_id, kind, author, body, created) VALUES (?, ?, ?, ?, ?, ?, ?)"
  ),
  remove: db.prepare("DELETE FROM notes WHERE id = ?"),
};

// A person id is ours: A-20 or R-01. Anything else is rejected outright,
// which keeps arbitrary strings out of the table.
const PERSON = /^[AR]-[A-Za-z0-9-]{1,40}$/;
const FACT = /^f-[0-9a-f]{4,12}$/;

const send = (res, code, data) => {
  const body = JSON.stringify(data);
  res.writeHead(code, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "content-length": Buffer.byteLength(body),
  });
  res.end(body);
};

function readBody(req) {
  return new Promise((resolve, reject) => {
    let n = 0;
    const chunks = [];
    req.on("data", (c) => {
      n += c.length;
      if (n > MAX_BODY * 4) {
        reject(new Error("too large"));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on("end", () => {
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}"));
      } catch {
        reject(new Error("bad json"));
      }
    });
    req.on("error", reject);
  });
}

const server = createServer(async (req, res) => {
  const url = new URL(req.url, "http://localhost");

  try {
    if (req.method === "GET" && url.pathname === "/api/notes") {
      const person = url.searchParams.get("person") || "";
      if (!PERSON.test(person)) return send(res, 400, { error: "bad person" });
      return send(res, 200, { notes: q.byPerson.all(person) });
    }

    if (req.method === "GET" && url.pathname === "/api/counts") {
      const out = {};
      for (const r of q.counts.all()) out[r.person] = r.n;
      return send(res, 200, out);
    }

    if (req.method === "POST" && url.pathname === "/api/notes") {
      const b = await readBody(req);
      const person = String(b.person || "");
      const factId = b.factId ? String(b.factId) : null;
      const kind = b.kind === "flag" ? "flag" : "note";
      const author = String(b.author || "").trim().slice(0, MAX_AUTHOR);
      const body = String(b.body || "").trim().slice(0, MAX_BODY);

      if (!PERSON.test(person)) return send(res, 400, { error: "bad person" });
      if (factId && !FACT.test(factId)) return send(res, 400, { error: "bad fact" });
      if (!author) return send(res, 400, { error: "please give your name" });
      if (!body) return send(res, 400, { error: "please write something" });

      const row = {
        id: randomUUID(),
        person,
        fact_id: factId,
        kind,
        author,
        body,
        created: new Date().toISOString(),
      };
      q.insert.run(row.id, row.person, row.fact_id, row.kind, row.author, row.body, row.created);
      return send(res, 201, row);
    }

    if (req.method === "DELETE" && url.pathname.startsWith("/api/notes/")) {
      if (!ADMIN_TOKEN || req.headers["x-admin-token"] !== ADMIN_TOKEN)
        return send(res, 403, { error: "no" });
      const id = url.pathname.slice("/api/notes/".length);
      q.remove.run(id);
      return send(res, 200, { ok: true });
    }

    send(res, 404, { error: "not found" });
  } catch (e) {
    send(res, 400, { error: e.message || "bad request" });
  }
});

server.listen(PORT, "127.0.0.1", () =>
  console.log(`notes service on 127.0.0.1:${PORT}, db ${DB_PATH}`)
);
