import test from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { createServer } from "node:net";
import { mkdir, mkdtemp, rm } from "node:fs/promises";
import { hkdfSync, pbkdf2Sync, randomBytes } from "node:crypto";
import { once } from "node:events";
import { setTimeout as delay } from "node:timers/promises";

const adminPassword = "test-admin";
const roomPassword = "integration-test-room-only";
const worker = new URL("../node_modules/wrangler/bin/wrangler.js", import.meta.url);
const scratch = new URL("../.wrangler/", import.meta.url);

async function startWorker(t) {
  const probe = createServer();
  probe.listen(0, "127.0.0.1");
  await once(probe, "listening");
  const { port } = probe.address();
  await new Promise((resolve, reject) => probe.close(error => error ? reject(error) : resolve()));
  const base = `http://127.0.0.1:${port}`;
  await mkdir(scratch, { recursive: true });
  const directory = await mkdtemp(new URL("test-", scratch).pathname);
  const child = spawn(process.execPath, [
    worker.pathname, "dev", "--ip", "127.0.0.1", "--port", String(port),
    "--persist-to", directory,
    "--var", `ADMIN_PASSWORD:${adminPassword}`,
    "--var", `ROOM_PASSWORD_PEPPER:${randomBytes(32).toString("base64url")}`,
  ], { cwd: new URL("../", import.meta.url), env: { ...process.env, WRANGLER_SEND_METRICS: "false", WRANGLER_HIDE_BANNER: "true" } });
  let output = "";
  for (const stream of [child.stdout, child.stderr]) stream.on("data", data => output += data);
  const exited = once(child, "exit");
  t.after(async () => {
    child.kill("SIGTERM");
    await exited;
    await rm(directory, { recursive: true, force: true });
  });
  for (let attempt = 0; attempt < 100; attempt++) {
    if (child.exitCode !== null) break;
    try {
      const result = await fetch(`${base}/api/health`, { signal: AbortSignal.timeout(500) });
      if (result.ok) return base;
    } catch {
      // The process may still be opening its port.
    }
    await delay(150);
  }
  assert.fail(`Worker failed to start:\n${output}`);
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
  await request("PATCH", `/admin/rooms/${room.id}`, { token, body: { status: "closed" } });
  await bobSocket.find(event => event.type === "room_closed");
  assert.equal((await lookup(409)).error, "room_closed");

  await request("PATCH", `/admin/rooms/${room.id}`, { token, body: { status: "open" } });
  assert.equal((await request("POST", `${path}/socket-ticket`, { token: alice.token, status: 401 })).error, "session_expired");
  const reopened = await join(await access(), "Alice");
  const current = await request("POST", `${path}/socket-ticket`, { token: reopened.token });
  const reopenedSocket = socketEvents(base, room.id, current.ticket);
  assert.equal((await reopenedSocket.find(event => event.type === "snapshot")).messages[0].ciphertext, envelope.ciphertext);
  await request("DELETE", `/admin/rooms/${room.id}`, { token });
  await reopenedSocket.find(event => event.type === "room_deleted");
  assert.deepEqual((await request("GET", "/admin/rooms", { token })).rooms, []);
  assert.equal((await lookup(404)).error, "room_not_found");
});
