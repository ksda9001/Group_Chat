import { ChatService, type ChatEnv } from "./service";
import { json } from "./protocol";

export { ChatService };

const privateRobots = "noindex, nofollow, noarchive";

// Use the serving origin rather than guessing the project's custom domain.
function crawlerDocument(url: URL, method: string): Response | undefined {
  if (method !== "GET" && method !== "HEAD") return undefined;
  const root = new URL("/", url).href;
  const robots = url.pathname === "/robots.txt";
  if (!robots && url.pathname !== "/sitemap.xml") return undefined;
  const text = robots
    ? `User-agent: *\nDisallow: /api\nSitemap: ${new URL("/sitemap.xml", url).href}\n`
    : `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>${root}</loc></url></urlset>\n`;
  return new Response(method === "HEAD" ? null : text, {
    headers: {
      "Content-Type": robots ? "text/plain; charset=utf-8" : "application/xml; charset=utf-8",
      "Cache-Control": "public, max-age=300",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

export default {
  async fetch(request: Request, env: ChatEnv): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/api" || url.pathname.startsWith("/api/")) {
      const origin = request.headers.get("Origin");
      if (origin && origin !== url.origin) return json({ error: "origin_denied" }, 403);
      const id = env.CHAT.idFromName("group-chat-v1");
      return env.CHAT.get(id).fetch(request);
    }

    const crawler = crawlerDocument(url, request.method);
    if (crawler) return crawler;

    const response = await env.ASSETS.fetch(request);
    const secured = new Response(response.body, response);
    const html = response.headers.get("Content-Type")?.startsWith("text/html");
    secured.headers.set("X-Content-Type-Options", "nosniff");
    secured.headers.set("Referrer-Policy", "no-referrer");
    secured.headers.set("Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    secured.headers.set("Content-Security-Policy", "object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'");
    if (url.pathname === "/flutter_bootstrap.js" || html) {
      secured.headers.set("Cache-Control", "no-cache");
    }
    if (!html) return secured;

    secured.headers.set("X-Frame-Options", "DENY");
    const landing = url.pathname === "/" || url.pathname === "/index.html";
    if (!landing) {
      secured.headers.set("X-Robots-Tag", privateRobots);
      if (request.method === "HEAD") return secured;
      // The SPA fallback also serves /admin and unknown paths. Exclude them
      // from search, rather than presenting them as copies of the public page.
      return new HTMLRewriter()
        .on('link[rel="canonical"], meta[property="og:url"]', { element(element) { element.remove(); } })
        .transform(secured);
    }
    const root = new URL("/", url).href;
    const icon = new URL("/icons/Icon-512.png", url).href;
    secured.headers.set("Link", `<${root}>; rel="canonical"`);
    if (request.method === "HEAD") return secured;
    return new HTMLRewriter()
      .on('link[rel="canonical"]', { element(element) { element.setAttribute("href", root); } })
      .on('meta[property="og:url"]', { element(element) { element.setAttribute("content", root); } })
      .on('meta[property="og:image"], meta[name="twitter:image"]', { element(element) { element.setAttribute("content", icon); } })
      .transform(secured);
  },
} satisfies ExportedHandler<ChatEnv>;
