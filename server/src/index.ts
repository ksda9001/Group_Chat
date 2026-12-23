import { ChatService, type ChatEnv } from "./service";
import { json } from "./protocol";

export { ChatService };

export default {
  async fetch(request: Request, env: ChatEnv): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/api" || url.pathname.startsWith("/api/")) {
      const origin = request.headers.get("Origin");
      if (origin && origin !== url.origin) return json({ error: "origin_denied" }, 403);
      const id = env.CHAT.idFromName("group-chat-v1");
      return env.CHAT.get(id).fetch(request);
    }

    const response = await env.ASSETS.fetch(request);
    const secured = new Response(response.body, response);
    secured.headers.set("X-Content-Type-Options", "nosniff");
    secured.headers.set("Referrer-Policy", "no-referrer");
    secured.headers.set("Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    secured.headers.set("Content-Security-Policy", "object-src 'none'; base-uri 'self'; form-action 'self'");
    if (url.pathname === "/flutter_bootstrap.js" || response.headers.get("Content-Type")?.startsWith("text/html")) {
      secured.headers.set("Cache-Control", "no-cache");
    }
    return secured;
  },
} satisfies ExportedHandler<ChatEnv>;
