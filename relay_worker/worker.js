import { DurableObject } from "cloudflare:workers";

function parseCookies(header) {
  const out = {};
  if (!header) return out;
  for (const part of header.split(";")) {
    const idx = part.indexOf("=");
    if (idx > 0) {
      out[part.slice(0, idx).trim()] = decodeURIComponent(part.slice(idx + 1).trim());
    }
  }
  return out;
}

function isAllowedGuestPath(pathname) {
  return (
    pathname === "/guest" ||
    pathname === "/guest_sdk.js" ||
    pathname.startsWith("/guest_assets/") ||
    pathname.startsWith("/api/guest/")
  );
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, {
        status: 204,
        headers: {
          "Access-Control-Allow-Origin": "*",
          "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
          "Access-Control-Allow-Headers": "Content-Type, X-Castido-Guest-Token",
        },
      });
    }

    if (url.pathname === "/health") {
      return new Response(JSON.stringify({ ok: true, service: "castido-relay" }), {
        headers: { "Content-Type": "application/json" },
      });
    }

    // TV WebSocket endpoint
    if (url.pathname === "/ws") {
      const roomId = (url.searchParams.get("room") || "").trim();
      if (!/^[A-Za-z0-9_-]{4,32}$/.test(roomId)) {
        return new Response("Invalid room", { status: 400 });
      }
      const id = env.CASTIDO_ROOMS.idFromName(roomId);
      return env.CASTIDO_ROOMS.get(id).fetch(request);
    }

    // Only allow safe Guest paths from Internet
    if (!isAllowedGuestPath(url.pathname)) {
      return new Response(JSON.stringify({ ok: false, error: "Blocked by Castido Relay" }), {
        status: 403,
        headers: { "Content-Type": "application/json" },
      });
    }

    let roomId = (url.searchParams.get("room") || "").trim();
    if (!roomId) {
      const cookies = parseCookies(request.headers.get("Cookie"));
      roomId = (cookies.castido_room || "").trim();
    }
    if (!roomId) {
      const ref = request.headers.get("Referer");
      if (ref) {
        try {
          roomId = (new URL(ref).searchParams.get("room") || "").trim();
        } catch (_) {}
      }
    }

    if (!/^[A-Za-z0-9_-]{4,32}$/.test(roomId)) {
      return new Response("Missing or invalid room ID. Please re-scan the TV QR code.", { status: 400 });
    }

    const id = env.CASTIDO_ROOMS.idFromName(roomId);
    return env.CASTIDO_ROOMS.get(id).fetch(request);
  },
};

export class CastidoRoom extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.tvWs = null;
    this.roomSecret = null;
    this.pending = new Map();
    this.seq = 1;
  }

  async fetch(request) {
    const url = new URL(request.url);

    // Handle TV WebSocket connection
    if (url.pathname === "/ws" && request.headers.get("Upgrade") === "websocket") {
      const secret = (url.searchParams.get("secret") || "").trim();
      if (!secret) return new Response("Missing secret", { status: 401 });

      const storedSecret = await this.ctx.storage.get("secret");
      if (storedSecret && storedSecret !== secret && this.tvWs) {
        return new Response("Forbidden: room owned by another TV", { status: 403 });
      }
      await this.ctx.storage.put("secret", secret);
      this.roomSecret = secret;

      if (this.tvWs) {
        try { this.tvWs.close(1000, "Replaced by new TV session"); } catch (_) {}
      }

      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      server.accept();
      this.tvWs = server;

      server.addEventListener("message", (evt) => {
        try {
          const msg = JSON.parse(evt.data);
          if (msg.type === "ping") {
            server.send(JSON.stringify({ type: "pong" }));
            return;
          }
          if (msg.id && this.pending.has(msg.id)) {
            const p = this.pending.get(msg.id);
            this.pending.delete(msg.id);
            clearTimeout(p.timer);
            p.resolve(msg);
          }
        } catch (_) {}
      });

      server.addEventListener("close", () => {
        if (this.tvWs === server) this.tvWs = null;
        for (const [id, p] of this.pending.entries()) {
          clearTimeout(p.timer);
          p.reject(new Error("TV disconnected"));
          this.pending.delete(id);
        }
      });

      return new Response(null, { status: 101, webSocket: client });
    }

    // Forward Guest HTTP request to TV over WebSocket
    if (!this.tvWs) {
      return new Response(
        JSON.stringify({ ok: false, error: "Castido TV is offline or Guest Relay is turned off." }),
        { status: 503, headers: { "Content-Type": "application/json" } }
      );
    }

    const reqId = `r_${this.seq++}_${Date.now()}`;
    const bodyText = request.method === "POST" ? await request.text() : "";
    const guestTok = request.headers.get("x-castido-guest-token") || url.searchParams.get("token") || "";
    const forwardPath = url.pathname + url.search;

    const payloadPromise = new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(reqId);
        reject(new Error("TV timeout"));
      }, 8000);
      this.pending.set(reqId, { resolve, reject, timer });
    });

    this.tvWs.send(JSON.stringify({
      type: "http_req",
      id: reqId,
      method: request.method,
      path: forwardPath,
      guestToken: guestTok,
      body: bodyText,
    }));

    try {
      const tvRes = await payloadPromise;
      const bytes = Uint8Array.from(atob(tvRes.bodyBase64 || ""), (c) => c.charCodeAt(0));
      const headers = new Headers();
      if (tvRes.contentType) headers.set("Content-Type", tvRes.contentType);
      if (tvRes.csp) headers.set("Content-Security-Policy", tvRes.csp);
      if (url.pathname === "/guest" && url.searchParams.get("room")) {
        headers.append(
          "Set-Cookie",
          `castido_room=${encodeURIComponent(url.searchParams.get("room"))}; Path=/; SameSite=Lax`
        );
      }
      return new Response(bytes, { status: tvRes.status || 200, headers });
    } catch (err) {
      return new Response(JSON.stringify({ ok: false, error: err.message }), {
        status: 504,
        headers: { "Content-Type": "application/json" },
      });
    }
  }
}
