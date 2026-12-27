import test from "node:test";
import assert from "node:assert/strict";
import { access, readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { hkdfSync, pbkdf2Sync, randomBytes } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";
import { build } from "esbuild";
import { Miniflare, convertV4MiniflareOptions } from "miniflare";

const adminPassword = "test-admin";
const roomPassword = "integration-test-room-only";
const server = new URL("../", import.meta.url);

// Run the actual Worker and SQLite Durable Object locally, avoiding CLI
// network-interface discovery. Use built web assets when available, or the
// checked-in bootstrap/metadata for HTTP tests without a Flutter installation.
async function startWorker(t) {
  const config = JSON.parse(await readFile(new URL("wrangler.jsonc", server), "utf8"));
  const built = new URL(`${config.assets.directory}/`, server);
  const assets = await access(new URL("index.html", built))
    .then(() => built, () => new URL("../web/", server));
  const bundle = await build({
    entryPoints: [fileURLToPath(new URL(config.main, server))],
    bundle: true, write: false, format: "esm", platform: "browser",
    external: ["cloudflare:*"],
  });
  const mf = new Miniflare(convertV4MiniflareOptions({
    host: "127.0.0.1", port: 0, modules: true, script: bundle.outputFiles[0].text,
    compatibilityDate: config.compatibility_date,
    durableObjects: Object.fromEntries(config.durable_objects.bindings.map(binding => [binding.name, {
      className: binding.class_name,
      useSQLite: config.migrations.some(m => m.new_sqlite_classes?.includes(binding.class_name)),
    }])),
    bindings: {
      ADMIN_PASSWORD: adminPassword,
      ROOM_PASSWORD_PEPPER: randomBytes(32).toString("base64url"),
    },
    assets: {
      directory: fileURLToPath(assets), binding: config.assets.binding,
      routerConfig: { has_user_worker: true, invoke_user_worker_ahead_of_assets: config.assets.run_worker_first },
      assetConfig: { not_found_handling: config.assets.not_found_handling },
    },
  }));
  t.after(() => mf.dispose());
  return (await mf.ready).origin;
}

function socketEvents(base, room, ticket) {
  const ws = new WebSocket(`${base.replace("http", "ws")}/api/rooms/${room}/socket?ticket=${ticket}`);
  const events = [];
  ws.addEventListener("message", event => events.push(JSON.parse(event.data)));
  return {
    ws,
    async find(predicate) {
      for (let attempt = 0; attempt < 100; attempt++) {
        const event = events.find(predicate);
        if (event) return event;
        await delay(25);
      }
      assert.fail(`Missing WebSocket event. Received: ${JSON.stringify(events)}`);
    },
  };
}

test("private rooms and the public board keep separate memberships and history", { timeout: 90_000 }, async t => {
  const base = await startWorker(t);
  async function request(method, path, { token, body, status = 200 } = {}) {
    const response = await fetch(`${base}/api${path}`, {
      method,
      headers: {
        ...(body && { "Content-Type": "application/json" }),
        ...(token && { Authorization: `Bearer ${token}` }),
      },
      body: body && JSON.stringify(body),
      signal: AbortSignal.timeout(6_000),
    });
    const result = await response.json();
    assert.equal(response.status, status, JSON.stringify(result));
    return result;
  }

  assert.equal((await request("GET", "/admin/rooms", { status: 401 })).error, "session_expired");
  assert.equal((await request("POST", "/admin/login", {
    body: { password: "incorrect" }, status: 401,
  })).error, "wrong_admin_password");
  const { token } = await request("POST", "/admin/login", { body: { password: adminPassword } });
  const salt = randomBytes(16);
  const encode = bytes => Buffer.from(bytes).toString("base64url");
  const encoder = new TextEncoder();
  function keys(password) {
    const master = pbkdf2Sync(password, salt, 600_000, 32, "sha256");
    return Buffer.from(hkdfSync("sha256", master, "", "group-chat/room-credentials/v2", 64));
  }
  const derived = keys(roomPassword);
  const roomKey = randomBytes(32);
  const wrap = { name: "AES-GCM", iv: randomBytes(12), additionalData: encoder.encode(`group-chat/room-key/v2/${encode(salt)}`) };
  const wrappingKey = await crypto.subtle.importKey("raw", derived.subarray(32), "AES-GCM", false, ["encrypt", "decrypt"]);
  const settings = {
    name: "小组会议 Ａ", salt: encode(salt), credential: encode(derived.subarray(0, 32)),
    keyNonce: encode(wrap.iv), wrappedKey: encode(await crypto.subtle.encrypt(wrap, wrappingKey, roomKey)),
  };
  const { room } = await request("POST", "/admin/rooms", { token, body: settings, status: 201 });
  const duplicate = await request("POST", "/admin/rooms", {
    token, body: { ...settings, name: " 小组会议 a " }, status: 409,
  });
  assert.equal(duplicate.error, "room_name_taken");
  const path = `/rooms/${room.id}`;
  const lookup = (status = 200) => request("POST", "/rooms/lookup", {
    body: { name: " 小组会议 a " }, status,
  });
  assert.deepEqual(await lookup(), { roomId: room.id, salt: settings.salt });
  const access = (credential = settings.credential, status = 200) => request("POST", `${path}/unlock`, {
    body: { credential }, status,
  });
  const join = (access, nickname, status = 201) => request("POST", `${path}/join`, {
    body: { ticket: access.ticket, nickname }, status,
  });

  assert.equal((await access(encode(keys("wrong").subarray(0, 32)), 401)).error, "wrong_room_password");
  const aliceAccess = await access();
  assert.equal(aliceAccess.roomName, "小组会议 A");
  const unlockedKey = await crypto.subtle.decrypt(
    { ...wrap, iv: Buffer.from(aliceAccess.keyNonce, "base64url") },
    wrappingKey, Buffer.from(aliceAccess.wrappedKey, "base64url"),
  );
  assert.deepEqual(Buffer.from(unlockedKey), roomKey);
  const alice = await join(aliceAccess, "Alice");
  assert.equal((await join(aliceAccess, "Copied ticket", 401)).error, "access_expired");
  const bobAccess = await access();
  assert.equal((await join(bobAccess, "ＡＬＩＣＥ", 409)).error, "nickname_taken");
  const bob = await join(bobAccess, "小周");
  const aliceTicket = await request("POST", `${path}/socket-ticket`, { token: alice.token });
  const bobTicket = await request("POST", `${path}/socket-ticket`, { token: bob.token });
  const aliceSocket = socketEvents(base, room.id, aliceTicket.ticket);
  const bobSocket = socketEvents(base, room.id, bobTicket.ticket);
  await aliceSocket.find(event => event.type === "snapshot");
  await bobSocket.find(event => event.type === "snapshot");
  await aliceSocket.find(event => event.type === "presence" && event.count === 2);

  const key = await crypto.subtle.importKey("raw", unlockedKey, "AES-GCM", false, ["encrypt", "decrypt"]);
  const plaintext = "**你好，小周！** 🎉";
  const id = randomBytes(16).toString("base64url");
  const nonce = randomBytes(12);
  const encryption = {
    name: "AES-GCM", iv: nonce,
    additionalData: encoder.encode(`group-chat/v1/${room.id}/${alice.memberId}/${id}`),
  };
  const ciphertext = await crypto.subtle.encrypt(encryption, key, encoder.encode(plaintext));
  const envelope = { id, nonce: nonce.toString("base64url"), ciphertext: Buffer.from(ciphertext).toString("base64url") };
  const { message } = await request("POST", `${path}/messages`, { token: alice.token, body: envelope, status: 201 });
  const event = await bobSocket.find(event => event.type === "message");
  assert.deepEqual(event.message, message);
  assert.equal(event.message.nickname, "Alice");
  assert.ok(!JSON.stringify(event).includes(plaintext));
  const decrypted = await crypto.subtle.decrypt(encryption, key, Buffer.from(event.message.ciphertext, "base64url"));
  assert.equal(new TextDecoder().decode(decrypted), plaintext);
  assert.equal((await request("POST", `${path}/messages`, { token: alice.token, body: envelope })).message.seq, message.seq);

  const joinPublic = (nickname, status = 201) => request("POST", "/public-board/join", {
    body: { nickname }, status,
  });
  assert.equal((await joinPublic(" ", 400)).error, "invalid_nickname");
  const publicAlice = await joinPublic("Alice");
  assert.equal((await joinPublic("ＡＬＩＣＥ", 409)).error, "nickname_taken");
  assert.notEqual(publicAlice.roomId, room.id);
  assert.equal(Buffer.from(publicAlice.roomKey, "base64url").length, 32);
  const publicPath = `/rooms/${publicAlice.roomId}`;
  const publicTicket = await request("POST", `${publicPath}/socket-ticket`, { token: publicAlice.token });
  const publicSocket = socketEvents(base, publicAlice.roomId, publicTicket.ticket);
  assert.deepEqual((await publicSocket.find(event => event.type === "snapshot")).messages, []);
  await request("POST", `${path}/socket-ticket`, { token: publicAlice.token, status: 401 });

  const publicKey = await crypto.subtle.importKey(
    "raw", Buffer.from(publicAlice.roomKey, "base64url"), "AES-GCM", false, ["encrypt", "decrypt"],
  );
  const publicNonce = randomBytes(12);
  const publicEncryption = {
    name: "AES-GCM", iv: publicNonce,
    additionalData: encoder.encode(`group-chat/v1/${publicAlice.roomId}/${publicAlice.memberId}/${id}`),
  };
  const publicText = "**公开留言** 🌿";
  const publicEnvelope = {
    id, nonce: encode(publicNonce),
    ciphertext: encode(await crypto.subtle.encrypt(publicEncryption, publicKey, encoder.encode(publicText))),
  };
  const publicMessage = await request("POST", `${publicPath}/messages`, {
    token: publicAlice.token, body: publicEnvelope, status: 201,
  });
  const publicVisitor = await joinPublic("Visitor");
  assert.equal(publicVisitor.roomKey, publicAlice.roomKey);
  const publicVisitorTicket = await request("POST", `${publicPath}/socket-ticket`, { token: publicVisitor.token });
  const visitorSocket = socketEvents(base, publicAlice.roomId, publicVisitorTicket.ticket);
  const publicHistory = (await visitorSocket.find(event => event.type === "snapshot")).messages;
  assert.deepEqual(publicHistory, [publicMessage.message]);
  const openedPublicMessage = await crypto.subtle.decrypt(
    publicEncryption, publicKey, Buffer.from(publicHistory[0].ciphertext, "base64url"),
  );
  assert.equal(new TextDecoder().decode(openedPublicMessage), publicText);
  publicSocket.ws.close();
  visitorSocket.ws.close();
  await request("DELETE", `/admin/rooms/${publicAlice.roomId}`, { token, status: 404 });

  const inventory = await request("GET", "/admin/rooms", { token });
  assert.deepEqual(inventory.rooms.map(row => [row.id, row.messageCount]), [[room.id, 1]]);
  // Fill the existing 300-message retention window. Multiple test-only
  // authenticated senders keep the fixture within per-member rate limits.
  const oldId = message.id;
  const senders = [alice, bob, await join(await access(), "Carol"), await join(await access(), "Dan")];
  for (let index = 0; index < 299; index++) {
    const sender = senders[index % senders.length];
    const historicalId = encode(randomBytes(16));
    const historicalNonce = randomBytes(12);
    const historicalEncryption = {
      name: "AES-GCM", iv: historicalNonce,
      additionalData: encoder.encode(`group-chat/v1/${room.id}/${sender.memberId}/${historicalId}`),
    };
    await request("POST", `${path}/messages`, { token: sender.token, status: 201, body: {
      id: historicalId, nonce: encode(historicalNonce),
      ciphertext: encode(await crypto.subtle.encrypt(historicalEncryption, key, encoder.encode(`History ${index}`))),
    }});
  }
  await request("PATCH", `/admin/rooms/${room.id}`, { token, body: { status: "closed" } });
  await bobSocket.find(event => event.type === "room_closed");
  assert.equal((await lookup(409)).error, "room_closed");

  await request("PATCH", `/admin/rooms/${room.id}`, { token, body: { status: "open" } });
  assert.equal((await request("POST", `${path}/socket-ticket`, { token: alice.token, status: 401 })).error, "session_expired");
  const reopened = await join(await access(), "Alice");
  const current = await request("POST", `${path}/socket-ticket`, { token: reopened.token });
  const reopenedSocket = socketEvents(base, room.id, current.ticket);
  const retainedHistory = (await reopenedSocket.find(event => event.type === "snapshot")).messages;
  assert.equal(retainedHistory.length, 300);
  assert.equal(retainedHistory[0].id, oldId);
  assert.equal(retainedHistory[0].ciphertext, envelope.ciphertext);
  assert.ok(retainedHistory.every((item, index, history) => index === 0 || item.seq > history[index - 1].seq));
  await request("DELETE", `/admin/rooms/${room.id}`, { token });
  await reopenedSocket.find(event => event.type === "room_deleted");
  assert.deepEqual((await request("GET", "/admin/rooms", { token })).rooms, []);
  assert.equal((await lookup(404)).error, "room_not_found");
});


test("public landing metadata and crawler documents never index chat or admin data", { timeout: 30_000 }, async t => {
  const base = await startWorker(t);
  const landing = await fetch(`${base}/?private_hint=never-copy-this`);
  assert.equal(landing.status, 200);
  assert.equal(landing.headers.get("x-robots-tag"), null);
  assert.equal(landing.headers.get("link"), `<${base}/>; rel="canonical"`);
  assert.equal(landing.headers.get("x-frame-options"), "DENY");
  assert.match(landing.headers.get("content-security-policy"), /frame-ancestors 'none'/);
  const html = await landing.text();
  assert.ok(html.includes(`<link rel="canonical" href="${base}/">`));
  assert.ok(html.includes(`property="og:url" content="${base}/"`));
  assert.ok(html.includes(`property="og:image" content="${base}/icons/Icon-512.png"`));
  assert.match(html, /<h1>Message · 私人聊天室与公共留言板<\/h1>/);
  assert.match(html, /flutter-first-frame/);
  assert.ok(!html.includes("never-copy-this"));

  for (const path of ["/admin", "/not-a-real-route"]) {
    const page = await fetch(`${base}${path}`, { headers: { "Sec-Fetch-Mode": "navigate" } });
    assert.match(page.headers.get("x-robots-tag"), /noindex/);
    assert.ok(!(await page.text()).includes('rel="canonical"'));
  }
  const api = await fetch(`${base}/api/health`);
  assert.match(api.headers.get("x-robots-tag"), /noindex/);
  assert.equal(api.headers.get("cache-control"), "no-store");
  const forbidden = await fetch(`${base}/api/health`, { headers: { Origin: "https://unrelated.example" } });
  assert.equal(forbidden.status, 403);
  assert.match(forbidden.headers.get("x-robots-tag"), /noindex/);

  const robots = await fetch(`${base}/robots.txt`);
  assert.match(robots.headers.get("content-type"), /^text\/plain/);
  assert.ok((await robots.text()).includes(`Sitemap: ${base}/sitemap.xml`));
  const sitemap = await fetch(`${base}/sitemap.xml`);
  assert.match(sitemap.headers.get("content-type"), /^application\/xml/);
  const xml = await sitemap.text();
  assert.ok(xml.includes(`<loc>${base}/</loc>`));
  assert.equal([...xml.matchAll(/<loc>/g)].length, 1);
  assert.ok(!xml.includes("/admin") && !xml.includes("/api"));
  const head = await fetch(`${base}/sitemap.xml`, { method: "HEAD" });
  assert.equal(head.status, 200);
  assert.equal(await head.text(), "");
});
