# Message · Group Chat

[简体中文](README.md)

A shared Flutter interface and protocol for web, Android and iOS. Cloudflare Workers and a SQLite-backed Durable Object handle real-time WebSocket messages. Guests can enter a password-protected room or the public message board without an account.

## Decide and try a local room

Useful for temporary password-protected group chat or public boards without accounts. A display username is not verified real-world identity. Private rooms use client-side encryption, but the public board is accessible to everyone and its key is supplied by the server. This is not permanent archival storage or an anonymity guarantee (latest 300 messages per room).

```bash
git clone https://github.com/ksda9001/Group_Chat.git
cd Group_Chat
# Select the feature branch while its PR is open; skip after merge
git switch dot/group-chat-seo-history-20261227
flutter pub get
flutter build web --release --no-web-resources-cdn --web-content-hash
cd server
npm ci
cp .dev.vars.example .dev.vars
npm run dev
```

Choose separate random local-only values in `.dev.vars`: `ADMIN_PASSWORD` (10+ characters) and `ROOM_PASSWORD_PEPPER` (32+ characters). Open the local URL (typically http://localhost:8787), then `/admin`; create a test room `local-demo-room`. Join from two independent browser windows under different test names and send “hello” plus a Markdown message; both should receive the records. Close/reopen a disposable room to check disconnection/history, never delete a real room as a test. On Windows use `Copy-Item .dev.vars.example .dev.vars`.

| Symptom | Troubleshoot |
|---|---|
| Entry fails | Confirm room/password, open state and unique online name; do not reset the pepper. |
| Missing old history | Latest 300 messages only; verify original storage, pepper, Worker and version. |
| Blank web or failed App connection | Verify Flutter web assets, Worker static path and HTTPS endpoint; backend tests cannot establish real UI coverage. |
| Unfamiliar link/image | Open remote resources only intentionally; do not enter credentials on untrusted pages. |

Source: [Flutter client](lib/), [Worker](server/src/), [room crypto](lib/src/room_crypto.dart), [backend tests](server/test/), [client tests](test/).

## Use

1. The administrator opens `/admin`, or Room management in the web/app, and authenticates with the configured admin password.
2. Create a room with a unique name and a 10–128-character password (random-password option available).
3. Share the room name and password only with intended participants. Guests enter both, verify the password and choose a username. Simultaneously online usernames must be unique within the room.
4. Send Markdown, formatting, preview and emoji via the editor; Ctrl+Enter or Cmd+Enter sends.
5. Administrators may close, reopen or delete a room. Closing disconnects users; reopened rooms keep their existing name/password. Deleting a room removes its messages from storage: back up before destructive operations.

The public message board is separate from password-protected rooms; anyone can see its messages after joining under a username. Light/dark preference is remembered locally.

## Develop and test

Require Flutter 3.50.4 or a compatible newer version, Node.js 22.19+, and a Workers/Durable Objects account for deployment.

```sh
flutter pub get
flutter build web --release --no-web-resources-cdn --web-content-hash
flutter analyze
flutter test
cd server
npm ci
cp .dev.vars.example .dev.vars
npm run dev
npm run check
npm test
```

Use disposable local credentials and storage. The local endpoint is normally http://localhost:8787. Backend tests start an isolated Worker and cover live messages, room management, retained history and SEO. Without a Flutter web build, HTTP tests use the static checked-in entry page rather than verifying the Dart-rendered interface.

## Deploy to Cloudflare

Build web first as above. From `server/`, use your own Wrangler login and:

```sh
npm run deploy
npx wrangler secret put ADMIN_PASSWORD
npx wrangler secret put ROOM_PASSWORD_PEPPER
```

For a **new** deployment, choose a unique random admin password (at least 10 characters), and an independently generated random pepper (at least 32 characters; e.g. generated locally with `openssl rand -base64 48`). Store values in a secure password manager, not Git. An existing service must preserve the original pepper; changing it makes existing room passwords invalid and public-board history unreadable. Changing the admin password revokes admin sessions. Never reset existing Durable Object/SQLite storage. Use HTTPS and a verified Workers/custom hostname.

### Android and iOS

The user can enter the HTTPS service URL on first launch, or configure a default:

```sh
flutter build apk --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
flutter build appbundle --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
flutter build ipa --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
```

Replace the example with the actual deployment. Android requires Android SDK and release signing; iOS requires macOS, Xcode and Apple signing. Use `flutter run --dart-define=CHAT_BASE_URL=...` for authorized target-device testing.

## Message protection and data model

- Flutter uses AES-256-GCM for message text, Markdown and emoji. When creating a private room, the client creates an independent 256-bit chat key; PBKDF2/HKDF derive password-based entry credentials and wrapping material with a random salt. The visitor unwraps the key locally; room password and plaintext chat key are not sent directly to the server.
- The public board uses a separate key delivered by the server on join. It is **public**, not a private end-to-end chat room.
- Server storage includes ciphertext, nonce, usernames, timestamps and other metadata; each room retains the latest 300 messages, all accessible to the updated client. Use long unique room passwords.
- Remote images are not fetched automatically from incoming Markdown; links open only when explicitly clicked.
- Preserve existing Durable Object name, `CHAT` binding, SQLite tables/migrations, key derivation, original pepper and history. Upgrade using the same deployment and storage after backup/verification.
- Only the public entry page has indexed product information/share metadata and sitemap. Admin, other SPA paths and API are noindex. Rooms, password data and messages are excluded from public metadata; noindex is not an authentication mechanism.

Current feature-branch changes have backend/local storage compatibility tests, but complete Flutter build and target-device UI testing were not verified during that change. Do not treat this README as a production deployment confirmation.
