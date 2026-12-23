# 密语 · Group Chat

Flutter 网页、Android 和 iOS 共用一套界面与协议。后端使用 Cloudflare Workers 和支持 SQLite、WebSocket 的 Durable Object。

## 使用方法

1. 打开网页的 `/admin`，或在网页/App 中选择「房间管理」。输入部署时设置的管理员密码。
2. 创建聊天室，填写名称和至少 10 个字符的房间密码，也可使用随机密码按钮。
3. 保存完整邀请链接。把链接和房间密码通过可信渠道分开分享。网页可直接打开邀请链接，App 中可粘贴同一个链接。
4. 访客验证密码后输入用户名，即可发送消息，无需注册。一个房间内在线的用户名不能重名。编辑器支持 Markdown、预览、格式按钮和 Emoji。也可用 `Ctrl+Enter` 或 `⌘+Enter` 发送。
5. 管理员可以关闭、重新开放或删除房间。关闭后在线访客会退出，重新开放后可沿用原邀请。删除会从聊天室的数据库移除消息并使邀请失效。

## 部署到 Cloudflare

需要 Flutter 3.50.4 或兼容的新版本、Node.js 22.19 或更高版本，以及可部署 Workers 和 Durable Objects 的 Cloudflare 账号。Web 静态文件由同一个 Worker 提供，API 使用相同域名。

在仓库根目录执行：

```sh
flutter pub get
flutter build web --release --no-web-resources-cdn --web-content-hash
cd server
npm ci
npx wrangler login
npm run deploy
npx wrangler secret put ADMIN_PASSWORD
npx wrangler secret put ROOM_PASSWORD_PEPPER
```

`ADMIN_PASSWORD` 应使用独立的强密码，至少 16 个字符。`ROOM_PASSWORD_PEPPER` 应为独立随机密钥，至少 32 个字符，可用 `openssl rand -base64 48` 生成。请将其保存在密码管理器中。更换管理员密码会撤销管理员会话。更换房间密码校验用密钥会导致现有房间密码失效。

部署完成后打开 Wrangler 输出的 `workers.dev` 地址。也可在 Worker 的 Domains & Routes 设置中绑定自定义域名。若改用自定义域名，请在最终域名下生成邀请，并在 App 中使用同一地址。

## 构建 Android 和 iOS App

App 可以在首次运行时输入部署好的 HTTPS 站点地址，也可在构建时用 `CHAT_BASE_URL` 预设地址。需要预设时，把示例域名替换为已部署的地址：

```sh
flutter build apk --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
flutter build appbundle --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
flutter build ipa --release --dart-define=CHAT_BASE_URL=https://group-chat.example.com
```

Android 构建需要 Android SDK，商店发布前需要配置自己的发布签名。iOS 构建需要 macOS、Xcode 和 Apple 签名配置。也可以在目标设备上用 `flutter run --dart-define=CHAT_BASE_URL=...` 测试。

## 本地开发与验证

先按上面的方式构建 Web，再运行以下命令：

```sh
cd server
npm ci
cp .dev.vars.example .dev.vars
npm run dev
```

按需修改 `.dev.vars` 的本地密码，默认访问 `http://localhost:8787`。应使用 HTTPS 部署正式实例。根目录运行 `flutter analyze` 和 `flutter test`。在 `server` 运行 `npm run check` 和 `npm test`，后者会启动隔离的本地 Worker，验证实时消息和房间管理流程。

## 消息与密钥

- Flutter 客户端使用 `cryptography` 库进行 AES-256-GCM 加密。正文、Markdown 和 Emoji 都加密后才发送。
- 创建房间的客户端生成 256 位随机密钥，放在链接的 `#key=…` 部分。客户端从中读取密钥，HTTP 请求不会携带该片段。管理员刷新页面或退出登录后，需要从自己保存的邀请中取回完整链接。每个拿到邀请密钥的用户都可解密该房间的密文，请按房间权限分享。
- 后端校验房间密码，按房间存储消息密文、随机数、用户名、发送时间等元数据。每个房间保留最近 300 条消息，客户端加载最新 100 条。房间使用共享密钥，管理界面只提供房间管理。
- Markdown 链接只在点击时打开。图片使用显式链接，客户端不会因接收消息自动请求远程图片。
