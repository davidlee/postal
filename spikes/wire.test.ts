import assert from "node:assert/strict";
import { existsSync, writeFileSync } from "node:fs";
import { createConnection } from "node:net";
import { join } from "node:path";
import { PassThrough } from "node:stream";
import { test } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { setup, until } from "./testing.ts";
import { hello, lines, stayConnected, type Line, type Notice, type Wake } from "./wire.ts";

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
  const older = await adapter("a", "mcp");
  const newer = await adapter("a", "mcp");
  broker.wake("a", "mcp", "ping");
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

test("reconnect: an adapter started before the socket exists connects once it does", async (t) => {
  const { broker, logged, socket } = setup(t);
  const adapter = stayConnected(socket("a"), hello("host", "mcp"), () => {});
  t.after(() => adapter.close());
  await delay(50);
  await broker.open("a");
  await until(() => logged("hello").length > 0, "the late hello");
});

test("restart: the same adapter reconnects with the same instance, and the directory survives", async (t) => {
  const { broker, restart, logged, socket } = setup(t);
  await broker.open("a");
  const received: Line[] = [];
  const adapter = stayConnected(socket("a"), hello("host", "mcp"), (line) => received.push(line));
  t.after(() => adapter.close());
  const hellos = () => logged("hello").filter((r) => r.dir === "in");
  await until(() => hellos().length === 1, "the first hello");

  await broker.shutdown();
  assert.equal(existsSync(join(socket("a"), "..")), true);
  writeFileSync(socket("a"), ""); // what a killed broker leaves in the way
  const next = restart();
  await next.open("a");
  await until(() => hellos().length === 2, "the second hello");
  const [first, second] = hellos().map((r) => r.line);
  assert.equal(second.instance, first.instance);
  assert.equal(second.started, first.started);
  next.wake("a", "mcp", "ping");
  await until(() => received.length === 1, "a wake after the restart");
});

test("routing: a wake to #conn reaches only that connection", async (t) => {
  const { broker, logged, adapter } = setup(t);
  await broker.open("a");
  const older = await adapter("a", "mcp");
  const newer = await adapter("a", "mcp");
  broker.wake("a", `#${logged("connected")[0].conn}`, "ping");
  await until(() => older.received.length === 1, "the wake");
  broker.wake("a", "#99", "ping");
  assert.equal(logged("dispatch_failed").length, 1);
  assert.deepEqual(newer.received, []);
});

test("conversation: a wake carries the session of the last main event, and none after a restart", async (t) => {
  const { broker, restart, logged, adapter } = setup(t);
  await broker.open("a");
  const mcp = await adapter("a", "mcp");
  mcp.send({ type: "event", name: "turn", session: "s1", main: true, data: 1 });
  mcp.send({ type: "event", name: "turn", session: "s2", main: true, data: 1 });
  mcp.send({ type: "event", name: "subagent", session: "s3", main: false, data: 1 });
  await until(() => logged("event").length === 3, "the events");
  broker.wake("a", "mcp", "ping");
  await until(() => mcp.received.length === 1, "the wake");
  assert.equal((mcp.received[0] as Wake).session, "s2");

  await broker.shutdown();
  const next = restart();
  await next.open("a");
  const later = await adapter("a", "mcp");
  next.wake("a", "mcp", "ping");
  await until(() => later.received.length === 1, "the wake after the restart");
  assert.equal("session" in later.received[0]!, false);
});

test("notice: offered until a result reports it written, and stalls only once", async (t) => {
  const { broker, logged, adapter } = setup(t);
  await broker.open("a");
  const hook = await adapter("a", "hook");
  const ask = async () => {
    const count = hook.received.length;
    hook.send({ type: "ask" });
    await until(() => hook.received.length > count, "an answer");
    return hook.received.at(-1) as Notice;
  };
  assert.deepEqual(await ask(), { type: "notice" });

  broker.notice("a", "before", "mail");
  const first = await ask();
  assert.equal(first.stall, "before");
  assert.equal(first.body, `[postal:${first.wake_id}] mail`);
  const second = await ask();
  assert.deepEqual(second, { type: "notice", wake_id: first.wake_id, body: first.body });

  hook.send({ type: "result", wake_id: first.wake_id!, ok: true, detail: "written" });
  await until(() => logged("result").length === 1, "the result");
  assert.deepEqual(await ask(), { type: "notice" });
});
