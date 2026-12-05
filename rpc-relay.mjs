// Local JSON-RPC relay for the Aevum testnet public RPC.
// Why: forge's Rust TLS stack fails against rpc-test.qday.info through this
// VM's egress ("peer closed connection without sending TLS close_notify"),
// while Node fetch works (just slowly, ~20 s/call). Forge talks plain HTTP
// to this relay; the relay forwards verbatim with retries and long timeouts.
// Usage: node rpc-relay.mjs  (listens on 127.0.0.1:8546)
import http from "node:http";

const UPSTREAM = "https://rpc-test.qday.info";
const PORT = 8546;

async function forward(body) {
  let lastErr;
  for (let attempt = 1; attempt <= 6; attempt++) {
    try {
      const res = await fetch(UPSTREAM, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body,
        signal: AbortSignal.timeout(180_000),
      });
      return await res.text();
    } catch (err) {
      lastErr = err;
      console.log(`[relay] attempt ${attempt} failed: ${err.message}; retrying`);
      await new Promise((r) => setTimeout(r, 3_000 * attempt));
    }
  }
  throw lastErr;
}

const server = http.createServer((req, res) => {
  if (req.method !== "POST") {
    res.writeHead(405).end();
    return;
  }
  const chunks = [];
  req.on("data", (c) => chunks.push(c));
  req.on("end", async () => {
    const body = Buffer.concat(chunks).toString("utf8");
    let label = "?";
    try {
      const parsed = JSON.parse(body);
      label = Array.isArray(parsed) ? `batch(${parsed.length})` : parsed.method;
    } catch {}
    const t0 = Date.now();
    try {
      const out = await forward(body);
      console.log(`[relay] ${label} ok in ${Date.now() - t0} ms`);
      res.writeHead(200, { "Content-Type": "application/json" }).end(out);
    } catch (err) {
      console.log(`[relay] ${label} FAILED after retries: ${err.message}`);
      res
        .writeHead(502, { "Content-Type": "application/json" })
        .end(JSON.stringify({ jsonrpc: "2.0", id: null, error: { code: -32000, message: `relay upstream failure: ${err.message}` } }));
    }
  });
});

server.listen(PORT, "127.0.0.1", () => console.log(`[relay] listening on http://127.0.0.1:${PORT} -> ${UPSTREAM}`));
