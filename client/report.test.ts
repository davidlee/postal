import assert from "node:assert/strict";
import test from "node:test";
import { DEFAULT_LIMIT, reportConversation } from "./report.ts";
import { LINE_LIMIT } from "./lines.ts";
import {
  freeSocketPath,
  runScript,
  sleep,
  startBroker,
  within,
  type Ended,
  type FakeConnection,
} from "./testing.ts";

const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";

/** In milliseconds. With this limit, a report ends only when something else ends it. */
const PATIENT = 60_000;
const SHORT = 100;

function report(socketPath: string, limit: number): Promise<boolean> {
  return within(reportConversation({ socketPath, run: RUN, conversation: "x" }, limit), "the end");
}

void test("resolves to true when accepted", async (t) => {
  const broker = await startBroker(t);
  const result = report(broker.socketPath, PATIENT);
  const connection = await broker.connection();
  const { id: helloId, ...hello } = await connection.message();
  assert.deepEqual(hello, { type: "hello", version: 1, run: RUN, role: "hook" });
  await sleep(30); // Time for a wrong client to send more.
  assert.equal(connection.received, 1);
  connection.answer({ id: helloId });
  const { id, ...request } = await connection.message();
  assert.deepEqual(request, { type: "report-conversation", conversation: "x" });
  connection.answer({ id: helloId }); // Accepts no report.
  connection.send({ type: "wake", id: helloId });
  assert.equal((await connection.message())["code"], "unknown-type");
  connection.answer({ id });
  assert.equal(await result, true);
  await within(connection.ended, "the end of the connection");
});

void test("resolves to false when refused", async (t) => {
  const broker = await startBroker(t);
  const endings: ((connection: FakeConnection) => Promise<void>)[] = [
    async (connection): Promise<void> => {
      connection.refuse(await connection.message(), "unsupported-version");
    },
    async (connection): Promise<void> => {
      await connection.accept();
      connection.refuse(await connection.message(), "old-run");
    },
    async (connection): Promise<void> => {
      await connection.accept();
      await connection.message();
      connection.refuse({ id: null }, "bad-json");
    },
    async (connection): Promise<void> => {
      await connection.accept();
      await connection.message();
      connection.end();
    },
    async (connection): Promise<void> => {
      await connection.accept();
      await connection.message();
      connection.sendText("[]\n");
    },
    async (connection): Promise<void> => {
      await connection.accept();
      connection.sendText("x".repeat(LINE_LIMIT + 1));
    },
  ];
  for (const [index, end] of endings.entries()) {
    const result = report(broker.socketPath, PATIENT);
    const connection = await broker.connection();
    await end(connection);
    assert.equal(await result, false, `ending ${String(index)}`);
    await within(connection.ended, "the end of the connection");
  }
  assert.equal(broker.accepted, endings.length); // One attempt each.
});

void test("gives up after the time limit", async (t) => {
  const broker = await startBroker(t);
  const stalls: ((connection: FakeConnection) => Promise<void>)[] = [
    async (): Promise<void> => {
      // No answer to the hello.
    },
    async (connection): Promise<void> => {
      await connection.accept();
    },
    async (connection): Promise<void> => {
      const { id } = await connection.message();
      connection.sendText(`{"type":"result","id":"${String(id)}"`);
    },
    async (connection): Promise<void> => {
      await connection.accept();
      sendForEver(connection, `${JSON.stringify({ type: "wake" })}\n`);
    },
    async (connection): Promise<void> => {
      await connection.accept();
      sendForEver(connection, "x");
    },
  ];
  for (const [index, stall] of stalls.entries()) {
    const result = report(broker.socketPath, SHORT);
    const connection = await broker.connection();
    await stall(connection);
    assert.equal(await result, false, `stall ${String(index)}`);
    await within(connection.ended, "the end of the connection");
  }
});

void test("the time limit covers everything together", async (t) => {
  const broker = await startBroker(t);
  const order: string[] = [];
  const result = report(broker.socketPath, 400).then(() => order.push("given up"));
  const later = sleep(400).then(() => order.push("the same time has passed"));
  const connection = await broker.connection();
  await sleep(100);
  await connection.accept();
  await Promise.all([result, later]);
  assert.equal(order[0], "given up");
});

/** Until the client has gone. */
function sendForEver(connection: FakeConnection, text: string): void {
  const timer = setInterval(() => {
    connection.sendText(text);
  }, 1);
  void connection.ended.then(() => {
    clearInterval(timer);
  });
}

void test("resolves to false without a connection", async (t) => {
  const broker = await startBroker(t);
  const crashed = await startBroker(t);
  await crashed.stop({ leaveFile: true });
  const good = { socketPath: broker.socketPath, run: RUN, conversation: "x" };
  const cases = [
    { ...good, socketPath: undefined },
    { ...good, socketPath: "" },
    { ...good, socketPath: " \t" },
    { ...good, socketPath: await freeSocketPath(t) },
    { ...good, socketPath: crashed.socketPath },
    { ...good, socketPath: `/tmp/${"x".repeat(200)}` },
    { ...good, socketPath: "65536" }, // A file's name, not a port.
    { ...good, run: undefined },
    { ...good, run: " " },
    { ...good, conversation: "" },
    { ...good, conversation: "x".repeat(201) },
  ];
  for (const options of cases) {
    const result = reportConversation(options, PATIENT);
    assert.equal(await within(result, "the end"), false, JSON.stringify(options));
  }
  // The broker would have seen the connection of an earlier case before this one.
  const result = report(broker.socketPath, PATIENT);
  (await broker.connection()).end();
  assert.equal(await result, false);
  assert.equal(broker.accepted, 1);
});

void test("a process that only waits for it gets the result and then ends", async (t) => {
  const broker = await startBroker(t);
  const run = (limit: number): Promise<Ended> =>
    runScript(
      t,
      `import { reportConversation } from "./report.ts";
      const socketPath = ${JSON.stringify(broker.socketPath)};
      console.log(await reportConversation({ socketPath, run: "${RUN}", conversation: "x" }, ${String(limit)}));`,
    );
  // A timer that is left over would hold this process for a minute.
  const accepted = run(PATIENT);
  const connection = await broker.connection();
  await connection.accept();
  connection.answer(await connection.message());
  assert.deepEqual(await accepted, { code: 0, output: "true\n" });

  const silent = run(SHORT);
  await broker.connection();
  assert.deepEqual(await silent, { code: 0, output: "false\n" });
});

void test("the default is 1 s", async (t) => {
  assert.equal(DEFAULT_LIMIT, 1000);
  const timers = t.mock.method(globalThis, "setTimeout");
  const result = reportConversation({
    socketPath: await freeSocketPath(t),
    run: RUN,
    conversation: "x",
  });
  assert.equal(await result, false);
  assert.deepEqual(
    timers.mock.calls.map((call) => call.arguments[1]),
    [1000],
  );
});
