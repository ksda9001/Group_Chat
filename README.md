# Message

[English](README.en.md)

**无需注册即可进入密码聊天室或公共留言板。** 安装/加入与管理权限分开；部署时请保留现有 Durable Object、SQLite 数据和独立密钥。本文描述当前功能分支，完整 Flutter 界面仍需实机验证。

Flutter 网页、Android 和 iOS 共用一套界面与协议。后端使用 Cloudflare Workers 和支持 SQLite、WebSocket 的 Durable Object。

## 快速判断与演示

适合临时密码群聊及公共留言板：无需账号，但用户名并非经过认证的真实身份。私密房间使用客户端加密，公共留言板人人可读，服务器能提供其密钥。不是永久存档或匿名通信保障；每房间仅保留最新 300 条。

在独立本地环境尝试两个测试访客（不操作线上数据）：

```bash
git clone https://github.com/ksda9001/Group_Chat.git
cd Group_Chat
# 当前 PR 尚未合并时切换到功能分支；合并后跳过此行
git switch dot/group-chat-seo-history-20261227
flutter pub get
flutter build web --release --no-web-resources-cdn --web-content-hash
cd server
npm ci
cp .dev.vars.example .dev.vars
npm run dev
```

编辑本地 `.dev.vars`，将两个占位值替换为仅供测试的不同随机值（`ADMIN_PASSWORD` 至少 10 字符、`ROOM_PASSWORD_PEPPER` 至少 32 字符）。访问打印的本地地址通常为 http://localhost:8787，打开 `/admin` 创建 `local-demo-room`；两个独立浏览器窗口用不同测试名加入，分别发送 **hello** 和一条 Markdown 消息；应在双方看到记录。关闭并重新打开房间可验证授权断开与历史读取；不要在正式房间进行删除实验。Windows 用 PowerShell 的 `Copy-Item .dev.vars.example .dev.vars` 替代 cp。

| 常见问题 | 排查 |
|---|---|
| 无法进入 | 检查输入的房间名称/密码、是否已关闭、是否在线重名；不要重置 pepper。 |
| 加载不到旧消息 | 每房最多 300 条；确认原存储、原 pepper、正确 Worker 及版本。 |
| 网页空白或 App 连不上 | 确认 Flutter Web 已成功生成、Worker 静态资源路径和 HTTPS 服务地址；后台测试不能替代真实 UI。 |
| 不明链接/图片 | 只在明确点击后打开远程资源；不输入不可信密码和资料。 |

结构：[Flutter 客户端](lib/) · [Worker](server/src/) · [房间密钥](lib/src/room_crypto.dart) · [后端测试](server/test/) · [客户端测试](test/)。

## 使用方法

1. 打开网页的 `/admin`，或在网页/App 中选择「房间管理」。输入部署时设置的管理员密码。
2. 创建聊天室，填写唯一名称和 10 至 128 个字符的房间密码，也可使用随机密码按钮。
3. 将名称和房间密码告诉访客。访客打开网页或 App，填写这两个字段。
4. 验证密码后输入用户名，即可发送消息，无需注册。一个房间内在线的用户名不能重名。编辑器支持 Markdown、预览、格式按钮和 Emoji。也可用 `Ctrl+Enter` 或 `⌘+Enter` 发送。
5. 管理员可以关闭、重新开放或删除房间。关闭后在线访客会退出，重新开放后可沿用原名称和密码。删除会从聊天室的数据库移除消息。

「公共留言板」位于「加入聊天室」上方。所有访客都可填写用户名加入，并查看留言板的消息。它与密码聊天室分别保存消息。

使用桌面侧栏底部或手机顶栏的图标切换白色和深色模式。客户端会记住选择。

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

`ADMIN_PASSWORD` 至少 10 个字符，建议使用独立的随机密码。`ROOM_PASSWORD_PEPPER` 应为独立随机密钥，至少 32 个字符，可用 `openssl rand -base64 48` 生成。请将其保存在密码管理器中。更换管理员密码会撤销管理员会话。更换 `ROOM_PASSWORD_PEPPER` 会导致现有房间密码失效，且历史公共留言将无法解密。

部署完成后打开 Wrangler 输出的 `workers.dev` 地址。也可在 Worker 的 Domains & Routes 设置中绑定自定义域名。若改用自定义域名，在 App 中填写该域名作为服务器地址即可。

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

按需修改 `.dev.vars` 的本地密码，默认访问 `http://localhost:8787`。应使用 HTTPS 部署正式实例。根目录运行 `flutter analyze` 和 `flutter test`。在 `server` 运行 `npm run check` 和 `npm test`，后者会启动隔离的本地 Worker，验证实时消息和房间管理流程、历史记录和 SEO；未构建 Flutter Web 时，HTTP 测试使用仓库中的静态入口文件，不验证 Dart 界面的实际渲染。

## 消息与密钥

- Flutter 客户端使用 `cryptography` 库进行 AES-256-GCM 加密。正文、Markdown 和 Emoji 都加密后才发送。
- 创建密码聊天室的客户端生成独立的 256 位聊天密钥。客户端用房间密码和随机盐通过 PBKDF2 和 HKDF 派生入口凭据及密钥加密材料，上传入口凭据和加密后的聊天密钥。访客在本机解开密钥，房间密码和聊天密钥均不会直接发送给服务器。
- 公共留言板使用单独的聊天密钥。服务器在访客加入时提供密钥，客户端会在发送前加密留言。
- 后端按房间存储消息密文、随机数、用户名、发送时间等元数据。每个房间仍保留最近 300 条消息，客户端现在可加载并查看全部 300 条已保留消息。房间密码用于保护共享密钥，请选用长随机密码。
- Markdown 链接只在点击时打开。图片使用显式链接，客户端不会因接收消息自动请求远程图片。

## 搜索引擎与数据兼容性

只有公共入口提供可索引的产品介绍、分享元数据和单 URL sitemap（使用实际访问域名，不写死部署地址）。管理页、其他 SPA 路径和 JSON API 返回 noindex；聊天室记录、房间密码和会话不出现在 sitemap 或公开网页元数据中。公共留言板不是私密聊天室。

本次优化保留原有 Durable Object 名称、SQLite 表和迁移、房间密钥派生、密码、消息密文与消息保留策略。升级时使用既有 Worker、CHAT 绑定和原 ROOM_PASSWORD_PEPPER，不要清空存储、重建 Durable Object 或更换 pepper。
