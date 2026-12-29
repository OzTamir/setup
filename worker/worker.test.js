import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import worker from "./.cloudflare/output/v1/workers/default/bundle/index.js";

// Exercise the same bundle that cf deploy --prebuilt will publish.
const source = readFileSync(new URL("../install.sh", import.meta.url));
const request = (path, options) =>
  worker.fetch(new Request("https://setup.tamir.sh" + path, options));

test("curl gets the exact installer from this checkout", async () => {
  const res = await request("/", { headers: { Accept: "*/*" } });
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Content-Type"), "text/plain; charset=utf-8");
  assert.equal(res.headers.get("Cache-Control"), "no-store");
  assert.equal(res.headers.get("Vary"), "Accept");
  assert.match(res.headers.get("X-Setup-Commit"), /^[a-f0-9]{40}$/);
  assert.deepEqual(Buffer.from(await res.arrayBuffer()), source);
});

test("browser navigation goes to the repo and the raw URL stays readable", async () => {
  const browser = { headers: { Accept: "text/html,application/xhtml+xml" } };
  const res = await request("/", browser);
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("Location"), "https://github.com/OzTamir/setup");
  assert.equal(res.headers.get("Vary"), "Accept");
  assert.equal(res.body, null);
  const raw = await request("/install.sh", browser);
  assert.equal(raw.status, 200);
  assert.deepEqual(Buffer.from(await raw.arrayBuffer()), source);
});

test("plain HTTP cannot return executable content", async () => {
  const res = await worker.fetch(new Request("http://setup.tamir.sh/"));
  assert.equal(res.status, 308);
  assert.equal(res.headers.get("Location"), "https://setup.tamir.sh/");
  assert.equal(res.body, null);
});

test("HEAD, unknown paths and unsupported methods return no script", async () => {
  for (const [path, method, status] of [
    ["/", "HEAD", 200],
    ["/missing", "GET", 404],
    ["/", "POST", 405],
  ]) {
    const res = await request(path, { method });
    assert.equal(res.status, status);
    assert.equal(res.body, null);
    if (status === 405) assert.equal(res.headers.get("Allow"), "GET, HEAD");
  }
});
