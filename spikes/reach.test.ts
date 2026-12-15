import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";

const script = join(import.meta.dirname, "reach.ts");
const root = mkdtempSync(join(tmpdir(), "postal-reach-"));
test.after(() => rmSync(root, { recursive: true }));

async function reach(socket: string) {
  const child = spawn(process.execPath, [script, socket, "host"]);
  let out = "";
  child.stdout.on("data", (chunk) => (out += chunk));
  const [code] = await once(child, "close");
  return { code, out };
}

test("exit 0: a live socket receives the hello", async () => {
  let received = "";
  const server = createServer((s) => s.on("data", (chunk) => (received += chunk)));
  server.listen(join(root, "live.sock"));
  await once(server, "listening");
  const { code, out } = await reach(join(root, "live.sock"));
  server.close();
  assert.equal(code, 0);
  assert.match(out, /^started\n/);
  assert.equal(JSON.parse(received).role, "hook");
});

test("exit 10: a missing socket, with the error code", async () => {
  const { code, out } = await reach(join(root, "missing.sock"));
  assert.equal(code, 10);
  assert.match(out, /^started\n[^]*ENOENT/);
});

test("exit 11: a listener that never accepts", async () => {
  // This listener's event loop blocks for good right after listen().
  const block = `require("net").createServer().listen(process.argv[1], () => {
    require("fs").writeSync(1, "up"); Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0) })`;
  const listener = spawn(process.execPath, ["-e", block, join(root, "stuck.sock")]);
  await once(listener.stdout, "data");
  const { code, out } = await reach(join(root, "stuck.sock"));
  listener.kill("SIGKILL");
  assert.equal(code, 11);
  assert.match(out, /^started\n/);
});
