import installer from "../install.sh?raw";

const repo = "https://github.com/OzTamir/setup";

export default {
  async fetch(request) {
    const url = new URL(request.url);
    const headers = new Headers({
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "X-Setup-Commit": __SETUP_COMMIT__,
    });

    if (!["GET", "HEAD"].includes(request.method)) {
      headers.set("Allow", "GET, HEAD");
      return new Response(null, { status: 405, headers });
    }
    if (url.pathname !== "/" && url.pathname !== "/install.sh") {
      return new Response(null, { status: 404, headers });
    }
    if (url.protocol !== "https:") {
      headers.set("Location", "https://setup.tamir.sh" + url.pathname);
      return new Response(null, { status: 308, headers });
    }

    // Browsers request HTML at the root. /install.sh always serves the raw file.
    if (url.pathname === "/") {
      headers.set("Vary", "Accept");
      if (request.headers.get("Accept")?.includes("text/html")) {
        headers.set("Location", repo);
        return new Response(null, { status: 302, headers });
      }
    }
    headers.set("Content-Type", "text/plain; charset=utf-8");
    return new Response(request.method === "HEAD" ? null : installer, { headers });
  },
};
