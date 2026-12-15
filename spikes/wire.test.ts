import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PassThrough } from "node:stream";
import { test, type TestContext } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { createBroker } from "./broker.ts";
import { connect, lines, type Line, type Role } from "./wire.ts";

async function until(condition: () => boolean, what: string) {
  for (let i = 0; i < 200; i++) {
    if (condition()) return;
    await delay(10);
  }
  assert.fail(`timed out waiting for ${what}`);
}

function setup(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), "postal-"));
  const printed: string[] = [];
  const broker = createBroker(root, (text) => printed.push(text));
  t.after(async () => {
    await broker.shutdown();
    rmSync(root, { recursive: true });
  });
  const log = () =>
    readFileSync(join(root, "broker.log.jsonl"), "utf8").trim().split("\n").map((l) => JSON.parse(l));
  const logged = (type: string) => log().filter((r) => r.line.type === type);
  const socket = (launch: string) => join(root, launch, "probe.sock");
  const adapter = async (launch: string, role: Role) => {
    const received: Line[] = [];
    const before = logged("hello").length;
    const connection = connect(socket(launch), (l) => received.push(l));
    connection.send({ type: "hello", harness: "host", role, pid: process.pid });
    await until(() => logged("hello").length > before, `${role} hello`);
    return { ...connection, received };
  };
  return { broker, printed, log, logged, socket, adapter };
}

test("framing: joins split chunks, reports malformed and partial lines, keeps going", async () => {
  const stream = new PassThrough();
  const good: unknown[] = [];
  const bad: string[] = [];
  lines(stream, (l) => good.push(l), (text) => bad.push(text));
  const bytes = Buffer.from('{"type":"wake","wake_id":"1","body":"é"}\nnot json\n{"a":1}\n{"par');
  const middleOfAccent = bytes.indexOf(0xc3) + 1;
  stream.write(bytes.subarray(0, middleOfAccent));
  stream.end(bytes.subarray(middleOfAccent));
  await until(() => bad.length === 2, "both bad lines");
  assert.deepEqual(good, [{ type: "wake", wake_id: "1", body: "é" }, { a: 1 }]);
  assert.deepEqual(bad, ["not json", '{"par']);
});

test("broker logs a malformed line and still reads the next one", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  const raw = createConnection(socket("a"));
  raw.write('garbage\n{"type":"event","name":"after","data":1}\n');
  await until(() => logged("event").length === 1, "the event after the garbage");
  assert.equal(logged("malformed")[0].line.text, "garbage");
  raw.destroy();
});

test("routing: a wake reaches only the named role, and never falls back", async (t) => {
  const { broker, logged, adapter, printed } = setup(t);
  await broker.open("a");
  const mcp = await adapter("a", "mcp");
  const hook = await adapter("a", "hook");

  broker.wake("a", "mcp", "ping");
  await until(() => mcp.received.length === 1, "the wake");
  const wake = mcp.received[0] as Extract<Line, { type: "wake" }>;
  assert.equal(wake.body, `[postal:${wake.wake_id}] ping`);

  mcp.close();
  await until(() => logged("disconnected").length === 1, "mcp to leave");
  broker.wake("a", "mcp", "ping");
  broker.wake("a", "hook", "ping");
  broker.wake("nowhere", "mcp", "ping");
  assert.equal(logged("dispatch_failed").length, 3);
  assert.match(printed.at(-1)!, /dispatch_failed.*nowhere/);
  await delay(50);
  assert.deepEqual(hook.received, []);
});

test("routing: the newest live connection with the role gets the wake", async (t) => {
  const { broker, adapter } = setup(t);
  await broker.open("a");
  const older = await adapter("a", "hook-wake");
  const newer = await adapter("a", "hook-wake");
  broker.wake("a", "hook-wake", "ping");
  await until(() => newer.received.length === 1, "the wake");
  assert.deepEqual(older.received, []);
});

test("lifecycle: opened is printed only once the socket accepts connections", async (t) => {
  const { broker, printed, adapter } = setup(t);
  const opening = broker.open("a");
  assert.deepEqual(printed, []);
  await opening;
  assert.deepEqual(printed, ["opened a"]);
  await adapter("a", "mcp");
  await broker.open("a");
  assert.match(printed.at(-1)!, /already open/);
});

test("lifecycle: close destroys accepted connections, ignores their data, frees the name", async (t) => {
  const { broker, log, logged, socket, adapter } = setup(t);
  await broker.open("a");
  const old = await adapter("a", "mcp");
  const closing = broker.close("a");
  old.send({ type: "event", name: "late", data: null });
  broker.wake("a", "mcp", "too late");
  await closing;
  old.send({ type: "event", name: "later", data: null });
  assert.equal(log().at(-1).line.type, "closed");
  assert.equal(existsSync(socket("a")), false);
  assert.equal(logged("dispatch_failed").length, 1);

  await broker.open("a");
  const fresh = await adapter("a", "mcp");
  broker.wake("a", "mcp", "ping");
  await until(() => fresh.received.length === 1, "the wake after reopening");
  assert.deepEqual(old.received, []);
  assert.deepEqual(logged("event"), []);
});
