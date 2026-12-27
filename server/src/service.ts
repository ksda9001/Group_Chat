import { DurableObject } from "cloudflare:workers";
import {
  ApiError, base64url, bearer, checkedToken, credentialVerifier, decodeBase64, digest, equalSecrets, json, label,
  messagePattern, publicBoardKey, randomToken, readBody, requiredText, roomPattern,
} from "./protocol";

export type ChatEnv = Env & {
  ADMIN_PASSWORD?: string;
  ROOM_PASSWORD_PEPPER?: string;
};

const MINUTE = 60_000;
const SESSION_LIFETIME = 12 * 60 * MINUTE;
const ACCESS_LIFETIME = 5 * MINUTE;
const TICKET_LIFETIME = 30_000;
// Return every retained message when reconnecting; keep the existing retention policy.
const RETENTION_LIMIT = 300;
const PUBLIC_BOARD_ID = "00000000-0000-4000-8000-000000000001";
const PUBLIC_BOARD_NAME = "Public board";

type RoomSummary = {
  id: string;
  name: string;
  status: "open" | "closed";
  createdAt: number;
  messageCount: number;
};
type RoomRow = { id: string; name: string; status: "open" | "closed"; salt: string; verifier: string };
type RoomEntry = {
  salt: string;
  verifier: string;
  key_nonce: string;
  wrapped_key: string;
};
type Member = { id: string; roomId: string; nickname: string; expiresAt: number; createdAt: number };
type EncryptedMessage = {
  seq: number;
  id: string;
  memberId: string;
  nickname: string;
  sentAt: number;
  nonce: string;
  ciphertext: string;
};
type SocketContext = Pick<Member, "id" | "roomId" | "expiresAt">;

const roomSummaries = `
  SELECT id, name, status, created_at AS createdAt,
    (SELECT COUNT(*) FROM messages WHERE room_id = rooms.id) AS messageCount
  FROM rooms
`;
const messageFields = "seq, id, member_id AS memberId, nickname, sent_at AS sentAt, nonce, ciphertext";

export class ChatService extends DurableObject<ChatEnv> {
  private readonly sql: SqlStorage;
  private cleanupAfter = 0;

  constructor(ctx: DurableObjectState, env: ChatEnv) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS rooms (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, status TEXT NOT NULL,
        salt TEXT NOT NULL, verifier TEXT NOT NULL, created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS room_entry_keys (
        room_id TEXT PRIMARY KEY REFERENCES rooms(id) ON DELETE CASCADE,
        name_key TEXT NOT NULL UNIQUE, key_nonce TEXT NOT NULL, wrapped_key TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS admin_sessions (token TEXT PRIMARY KEY, expires_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS members (
        id TEXT PRIMARY KEY, room_id TEXT NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
        nickname TEXT NOT NULL, name_key TEXT NOT NULL, token TEXT NOT NULL UNIQUE,
        expires_at INTEGER NOT NULL, created_at INTEGER NOT NULL, UNIQUE(room_id, name_key)
      );
      CREATE TABLE IF NOT EXISTS access_tickets (
        token TEXT PRIMARY KEY, room_id TEXT NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS access_tickets_room ON access_tickets(room_id);
      CREATE TABLE IF NOT EXISTS socket_tickets (
        token TEXT PRIMARY KEY, member_id TEXT NOT NULL REFERENCES members(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS socket_tickets_member ON socket_tickets(member_id);
      CREATE TABLE IF NOT EXISTS messages (
        seq INTEGER PRIMARY KEY AUTOINCREMENT, room_id TEXT NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
        id TEXT NOT NULL, member_id TEXT NOT NULL, nickname TEXT NOT NULL, sent_at INTEGER NOT NULL,
        nonce TEXT NOT NULL, ciphertext TEXT NOT NULL, UNIQUE(room_id, id)
      );
      CREATE INDEX IF NOT EXISTS messages_room_sequence ON messages(room_id, seq DESC);
      CREATE TABLE IF NOT EXISTS rate_limits (
        bucket TEXT PRIMARY KEY, attempts INTEGER NOT NULL, reset_at INTEGER NOT NULL
      );
    `);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(request: Request): Promise<Response> {
    try {
      if (!this.env.ADMIN_PASSWORD || this.env.ADMIN_PASSWORD.length < 10 ||
          !this.env.ROOM_PASSWORD_PEPPER || this.env.ROOM_PASSWORD_PEPPER.length < 32) {
        throw new ApiError(503, "server_not_configured");
      }
      this.cleanup();
      return await this.route(request);
    } catch (error) {
      if (error instanceof ApiError) return json({ error: error.code }, error.status, error.retryAfter);
      console.error("Chat service request failed", error instanceof Error ? error.name : "unknown");
      return json({ error: "server_error" }, 500);
    }
  }

  private async route(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const { method } = request;
    const segments = url.pathname.split("/");
    const ip = request.headers.get("CF-Connecting-IP") ?? "local";
    if (url.pathname === "/api/health" && method === "GET") return json({ status: "ok" });

    if (segments[2] === "admin") {
      if (url.pathname === "/api/admin/login" && method === "POST") return this.adminLogin(request, ip);
      if (url.pathname === "/api/admin/session" && method === "DELETE") {
        this.sql.exec("DELETE FROM admin_sessions WHERE token = ?", await this.adminToken(request));
        return json({ ok: true });
      }
      if (url.pathname === "/api/admin/rooms") {
        if (method === "GET") {
          await this.requireAdmin(request);
          return json({ rooms: this.sql.exec<RoomSummary>(roomSummaries + " WHERE id != ? ORDER BY created_at DESC", PUBLIC_BOARD_ID).toArray() });
        }
        if (method === "POST") return this.createRoom(request);
      }
      if (segments[3] === "rooms" && segments.length === 5 && roomPattern.test(segments[4])) {
        if (segments[4] !== PUBLIC_BOARD_ID && (method === "PATCH" || method === "DELETE")) {
          return this.manageRoom(request, segments[4]);
        }
      }
    }
    if (url.pathname === "/api/public-board/join" && method === "POST") {
      return this.joinPublicBoard(request, ip);
    }
    if (url.pathname === "/api/rooms/lookup" && method === "POST") return this.lookupRoom(request, ip);
    if (segments[2] === "rooms" && segments.length === 5 && roomPattern.test(segments[3])) {
      const roomId = segments[3];
      switch (segments[4]) {
        case "unlock":
          if (method === "POST") return this.unlockRoom(request, roomId, ip);
          break;
        case "join":
          if (method === "POST" && roomId !== PUBLIC_BOARD_ID) return this.joinRoom(request, roomId);
          break;
        case "session":
          if (method === "DELETE") return this.leaveRoom(request, roomId);
          break;
        case "socket-ticket":
          if (method === "POST") return this.issueSocketTicket(request, roomId);
          break;
        case "socket":
          if (method === "GET") return this.upgradeSocket(request, url, roomId);
          break;
        case "messages":
          if (method === "POST") return this.postMessage(request, roomId);
          break;
      }
    }
    throw new ApiError(404, "not_found");
  }

  private one<T extends Record<string, SqlStorageValue>>(query: string, ...params: SqlStorageValue[]): T | undefined {
    return this.sql.exec<T>(query, ...params).toArray()[0];
  }

  private cleanup(): void {
    const now = Date.now();
    if (now < this.cleanupAfter) return;
    this.cleanupAfter = now + MINUTE;
    for (const table of ["access_tickets", "socket_tickets", "members", "admin_sessions"]) {
      this.sql.exec(`DELETE FROM ${table} WHERE expires_at <= ?`, now);
    }
    this.sql.exec("DELETE FROM rate_limits WHERE reset_at <= ?", now);
  }

  private limit(bucket: string, maximum: number, window: number): void {
    const now = Date.now();
    const row = this.one<{ attempts: number; reset_at: number }>(`
      INSERT INTO rate_limits(bucket, attempts, reset_at) VALUES (?, 1, ?)
      ON CONFLICT(bucket) DO UPDATE SET
        attempts = CASE WHEN reset_at <= ? THEN 1 ELSE attempts + 1 END,
        reset_at = CASE WHEN reset_at <= ? THEN excluded.reset_at ELSE reset_at END
      RETURNING attempts, reset_at
    `, bucket, now + window, now, now)!;
    if (row.attempts > maximum) {
      throw new ApiError(429, "rate_limited", Math.max(1, Math.ceil((row.reset_at - now) / 1000)));
    }
  }

  private async adminToken(request: Request): Promise<string> {
    return digest(`admin:${this.env.ADMIN_PASSWORD}:${bearer(request)}`);
  }

  private async requireAdmin(request: Request): Promise<void> {
    const token = await this.adminToken(request);
    if (!this.one("SELECT 1 FROM admin_sessions WHERE token = ? AND expires_at > ?", token, Date.now())) {
      throw new ApiError(401, "session_expired");
    }
  }

  private async adminLogin(request: Request, ip: string): Promise<Response> {
    this.limit(`admin:${ip}`, 8, 15 * MINUTE);
    const body = await readBody(request);
    const password = requiredText(body.password, 1, 256, "invalid_password");
    if (!await equalSecrets(password, this.env.ADMIN_PASSWORD!)) throw new ApiError(401, "wrong_admin_password");
    const token = randomToken();
    const lookup = await digest(`admin:${this.env.ADMIN_PASSWORD}:${token}`);
    this.sql.exec("INSERT INTO admin_sessions VALUES (?, ?)", lookup, Date.now() + SESSION_LIFETIME);
    this.sql.exec("DELETE FROM rate_limits WHERE bucket = ?", `admin:${ip}`);
    return json({ token });
  }

  private async readRoomEntry(body: Record<string, unknown>): Promise<RoomEntry> {
    const salt = base64url(decodeBase64(body.salt, 16, 16));
    const credential = base64url(decodeBase64(body.credential, 32, 32));
    const keyNonce = base64url(decodeBase64(body.keyNonce, 12, 12));
    const wrappedKey = base64url(decodeBase64(body.wrappedKey, 48, 48));
    return {
      salt,
      verifier: await credentialVerifier(credential, salt, this.env.ROOM_PASSWORD_PEPPER!),
      key_nonce: keyNonce,
      wrapped_key: wrappedKey,
    };
  }

  private async createRoom(request: Request): Promise<Response> {
    const body = await readBody(request);
    const name = label(body.name, 60, "invalid_room_name");
    const nameKey = name.toLowerCase();
    const entry = await this.readRoomEntry(body);
    await this.requireAdmin(request);
    if (this.one("SELECT 1 FROM room_entry_keys WHERE name_key = ?", nameKey)) {
      throw new ApiError(409, "room_name_taken");
    }
    const room: RoomSummary = {
      id: crypto.randomUUID(), name, status: "open", createdAt: Date.now(), messageCount: 0,
    };
    this.ctx.storage.transactionSync(() => {
      this.sql.exec("INSERT INTO rooms VALUES (?, ?, 'open', ?, ?, ?)",
        room.id, name, entry.salt, entry.verifier, room.createdAt);
      this.sql.exec("INSERT INTO room_entry_keys (room_id, name_key, key_nonce, wrapped_key) VALUES (?, ?, ?, ?)",
        room.id, nameKey, entry.key_nonce, entry.wrapped_key);
    });
    return json({ room }, 201);
  }

  private async manageRoom(request: Request, roomId: string): Promise<Response> {
    const deleting = request.method === "DELETE";
    const status = deleting ? "deleted" : (await readBody(request)).status;
    if (!deleting && status !== "open" && status !== "closed") throw new ApiError(400, "invalid_status");
    await this.requireAdmin(request);
    const room = this.getRoom(roomId);
    this.ctx.storage.transactionSync(() => {
      if (deleting) {
        this.sql.exec("DELETE FROM rooms WHERE id = ?", roomId);
      } else {
        this.sql.exec("UPDATE rooms SET status = ? WHERE id = ?", status as string, roomId);
        if (status === "closed") {
          this.sql.exec("DELETE FROM access_tickets WHERE room_id = ?", roomId);
          this.sql.exec("DELETE FROM members WHERE room_id = ?", roomId);
        }
      }
    });
    if (status !== "open") {
      this.terminateSockets(roomId, deleting ? 4002 : 4001, deleting ? "room_deleted" : "room_closed");
    }
    return deleting ? json({ ok: true }) : json({ room: { id: room.id, name: room.name, status } });
  }

  private getRoom(id: string, mustBeOpen = false): RoomRow {
    const room = this.one<RoomRow>("SELECT id, name, status, salt, verifier FROM rooms WHERE id = ?", id);
    if (!room) throw new ApiError(404, "room_not_found");
    if (mustBeOpen && room.status !== "open") throw new ApiError(409, "room_closed");
    return room;
  }

  private async lookupRoom(request: Request, ip: string): Promise<Response> {
    this.limit(`lookup:${ip}`, 60, 10 * MINUTE);
    const body = await readBody(request);
    const nameKey = label(body.name, 60, "invalid_room_name").toLowerCase();
    const entry = this.one<{ room_id: string }>("SELECT room_id FROM room_entry_keys WHERE name_key = ?", nameKey);
    if (!entry) throw new ApiError(404, "room_not_found");
    const room = this.getRoom(entry.room_id, true);
    return json({ roomId: room.id, salt: room.salt });
  }

  private async unlockRoom(request: Request, roomId: string, ip: string): Promise<Response> {
    const room = this.getRoom(roomId, true);
    const entry = this.one<Pick<RoomEntry, "key_nonce" | "wrapped_key">>(
      "SELECT key_nonce, wrapped_key FROM room_entry_keys WHERE room_id = ?", roomId,
    );
    if (!entry) throw new ApiError(404, "room_not_found");
    this.limit(`access:${roomId}:${ip}`, 12, 10 * MINUTE);
    const body = await readBody(request);
    const credential = base64url(decodeBase64(body.credential, 32, 32));
    const expected = await credentialVerifier(credential, room.salt, this.env.ROOM_PASSWORD_PEPPER!);
    if (!await equalSecrets(expected, room.verifier)) throw new ApiError(401, "wrong_room_password");

    const ticket = randomToken();
    const token = await digest(ticket);
    this.getRoom(roomId, true);
    this.sql.exec("INSERT INTO access_tickets VALUES (?, ?, ?)", token, roomId, Date.now() + ACCESS_LIFETIME);
    this.sql.exec("DELETE FROM rate_limits WHERE bucket = ?", `access:${roomId}:${ip}`);
    return json({ ticket, roomName: room.name, keyNonce: entry.key_nonce, wrappedKey: entry.wrapped_key });
  }

  private async joinRoom(request: Request, roomId: string): Promise<Response> {
    const body = await readBody(request);
    const nickname = label(body.nickname, 24, "invalid_nickname");
    const token = randomToken();
    const [access, lookup] = await Promise.all([
      digest(checkedToken(body.ticket, "access_expired")), digest(token),
    ]);
    const room = this.getRoom(roomId, true);
    return json(this.registerMember(room, nickname, token, lookup, access), 201);
  }

  private async joinPublicBoard(request: Request, ip: string): Promise<Response> {
    this.limit(`public-board:${ip}`, 40, 10 * MINUTE);
    const body = await readBody(request);
    const nickname = label(body.nickname, 24, "invalid_nickname");
    const token = randomToken();
    const [lookup, roomKey] = await Promise.all([
      digest(token), publicBoardKey(this.env.ROOM_PASSWORD_PEPPER!),
    ]);
    this.sql.exec(
      "INSERT OR IGNORE INTO rooms (id, name, status, salt, verifier, created_at) VALUES (?, ?, 'open', '', '', ?)",
      PUBLIC_BOARD_ID, PUBLIC_BOARD_NAME, Date.now(),
    );
    const room = this.getRoom(PUBLIC_BOARD_ID, true);
    return json({
      ...this.registerMember(room, nickname, token, lookup),
      roomId: room.id,
      roomKey,
    }, 201);
  }

  private registerMember(room: RoomRow, nickname: string, token: string, lookup: string, access?: string) {
    const roomId = room.id;
    const nameKey = nickname.toLowerCase();
    const now = Date.now();
    if (access && !this.one("SELECT 1 FROM access_tickets WHERE token = ? AND room_id = ? AND expires_at > ?", access, roomId, now)) {
      throw new ApiError(401, "access_expired");
    }
    const existing = this.one<{ id: string; created_at: number; expires_at: number }>(
      "SELECT id, created_at, expires_at FROM members WHERE room_id = ? AND name_key = ?", roomId, nameKey,
    );
    if (existing && existing.expires_at > now &&
        (existing.created_at + TICKET_LIFETIME > now || this.liveSockets(existing.id).length > 0)) {
      throw new ApiError(409, "nickname_taken");
    }
    const member: Member = { id: crypto.randomUUID(), roomId, nickname, createdAt: now, expiresAt: now + SESSION_LIFETIME };
    this.ctx.storage.transactionSync(() => {
      if (existing) this.sql.exec("DELETE FROM members WHERE id = ?", existing.id);
      this.sql.exec("INSERT INTO members VALUES (?, ?, ?, ?, ?, ?, ?)",
        member.id, roomId, nickname, nameKey, lookup, member.expiresAt, now);
      if (access) this.sql.exec("DELETE FROM access_tickets WHERE token = ?", access);
    });
    return { token, memberId: member.id, nickname, roomName: room.name };
  }

  private async requireMember(request: Request, roomId: string): Promise<Member> {
    const token = await digest(bearer(request));
    this.getRoom(roomId, true);
    const member = this.one<Member>(`
      SELECT id, room_id AS roomId, nickname, expires_at AS expiresAt, created_at AS createdAt
      FROM members WHERE room_id = ? AND token = ? AND expires_at > ?
    `, roomId, token, Date.now());
    if (!member) throw new ApiError(401, "session_expired");
    return member;
  }

  private async leaveRoom(request: Request, roomId: string): Promise<Response> {
    const member = await this.requireMember(request, roomId);
    this.sql.exec("DELETE FROM members WHERE id = ?", member.id);
    this.terminateSockets(member.id, 4003, "session_expired");
    this.broadcastPresence(roomId);
    return json({ ok: true });
  }

  private async issueSocketTicket(request: Request, roomId: string): Promise<Response> {
    const ticket = randomToken();
    const lookup = await digest(ticket);
    const member = await this.requireMember(request, roomId);
    this.limit(`socket:${member.id}`, 20, MINUTE);
    this.sql.exec("INSERT INTO socket_tickets VALUES (?, ?, ?)", lookup, member.id, Date.now() + TICKET_LIFETIME);
    return json({ ticket });
  }

  private async upgradeSocket(request: Request, url: URL, roomId: string): Promise<Response> {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") throw new ApiError(426, "upgrade_required");
    const lookup = await digest(checkedToken(url.searchParams.get("ticket")));
    this.getRoom(roomId, true);
    const member = this.one<Member>(`
      SELECT m.id, m.room_id AS roomId, m.nickname, m.expires_at AS expiresAt, m.created_at AS createdAt
      FROM socket_tickets t JOIN members m ON m.id = t.member_id
      WHERE t.token = ? AND m.room_id = ? AND t.expires_at > ? AND m.expires_at > ?
    `, lookup, roomId, Date.now(), Date.now());
    if (!member) throw new ApiError(401, "session_expired");
    this.sql.exec("DELETE FROM socket_tickets WHERE token = ?", lookup);
    this.terminateSockets(member.id, 4000, "socket_replaced");
    const pair = new WebSocketPair();
    const [client, server] = [pair[0], pair[1]];
    this.ctx.acceptWebSocket(server, [roomId, member.id]);
    const attachment: SocketContext = { id: member.id, roomId, expiresAt: member.expiresAt };
    server.serializeAttachment(attachment);
    const messages = this.sql.exec<EncryptedMessage>(
      `SELECT ${messageFields} FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT ?`, roomId, RETENTION_LIMIT,
    ).toArray().reverse();
    this.send(server, { type: "snapshot", messages });
    this.broadcastPresence(roomId);
    return new Response(null, { status: 101, webSocket: client });
  }

  private async postMessage(request: Request, roomId: string): Promise<Response> {
    const body = await readBody(request);
    const member = await this.requireMember(request, roomId);
    const id = requiredText(body.id, 22, 22, "invalid_envelope");
    if (!messagePattern.test(id)) throw new ApiError(400, "invalid_envelope");
    const nonce = base64url(decodeBase64(body.nonce, 12, 12));
    const ciphertext = base64url(decodeBase64(body.ciphertext, 17, 12_016));
    const existing = this.one<EncryptedMessage>(`SELECT ${messageFields} FROM messages WHERE room_id = ? AND id = ?`, roomId, id);
    if (existing) {
      if (existing.memberId !== member.id || existing.nonce !== nonce || existing.ciphertext !== ciphertext) {
        throw new ApiError(409, "message_conflict");
      }
      return json({ message: existing });
    }
    this.limit(`message:${member.id}`, 90, MINUTE);
    const message = this.ctx.storage.transactionSync(() => {
      const row = this.one<EncryptedMessage>(`
        INSERT INTO messages (room_id, id, member_id, nickname, sent_at, nonce, ciphertext)
        VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING ${messageFields}
      `, roomId, id, member.id, member.nickname, Date.now(), nonce, ciphertext)!;
      this.sql.exec(`
        DELETE FROM messages WHERE room_id = ? AND seq <= (
          SELECT seq FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT 1 OFFSET ?
        )
      `, roomId, roomId, RETENTION_LIMIT);
      return row;
    });
    this.broadcast(roomId, { type: "message", message });
    return json({ message }, 201);
  }

  private liveSockets(tag: string): WebSocket[] {
    const now = Date.now();
    return this.ctx.getWebSockets(tag).filter(socket => {
      if (socket.readyState !== WebSocket.OPEN) return false;
      const context = socket.deserializeAttachment() as SocketContext | null;
      if (context && context.expiresAt > now) return true;
      this.close(socket, 4003, "session_expired");
      return false;
    });
  }

  private send(socket: WebSocket, message: unknown): void {
    try {
      socket.send(JSON.stringify(message));
    } catch {
      this.close(socket, 1011, "connection_error");
    }
  }

  private close(socket: WebSocket, code: number, reason: string): void {
    try {
      socket.close(code, reason);
    } catch {
      // The peer can disconnect before the close frame is delivered.
    }
  }

  private terminateSockets(tag: string, code: number, reason: string): void {
    for (const socket of this.liveSockets(tag)) {
      this.send(socket, { type: reason });
      this.close(socket, code, reason);
    }
  }

  private broadcast(roomId: string, message: unknown): void {
    for (const socket of this.liveSockets(roomId)) this.send(socket, message);
  }

  private broadcastPresence(roomId: string): void {
    const sockets = this.liveSockets(roomId);
    const members = new Set(sockets.map(socket => (socket.deserializeAttachment() as SocketContext).id));
    for (const socket of sockets) this.send(socket, { type: "presence", count: members.size });
  }

  webSocketMessage(socket: WebSocket): void {
    this.close(socket, 1008, "receive_only");
  }

  webSocketClose(socket: WebSocket): void {
    const context = socket.deserializeAttachment() as SocketContext | null;
    this.close(socket, 1000, "closed");
    if (context) this.broadcastPresence(context.roomId);
  }

  webSocketError(socket: WebSocket): void {
    this.webSocketClose(socket);
  }
}
