import assert from "node:assert/strict";
import test from "node:test";
import { DEFAULT_LIMIT, onShortConnection, reportConversation } from "./report.ts";
import { LINE_LIMIT } from "./lines.ts";
import { isJsonArray, isJsonObject } from "./protocol.ts";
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

function deliveriesOf(value: object): string[] {
  assert.ok(isJsonObject(value));
  const deliveries = value["deliveries"];
  assert.ok(isJsonArray(deliveries));
  const ids: string[] = [];
  for (const delivery of deliveries) {
    if (typeof delivery !== "string") {
      assert.fail("a delivery id must be a string");
    }
    ids.push(delivery);
  }
  return ids;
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

void test("report-turn and report-notice go on one connection, one after the other", async (t) => {
  const broker = await startBroker(t);
  const deliveries = ["41aa", "9c3e"];
  const result = onShortConnection(
    { socketPath: broker.socketPath, run: RUN },
    async (request) => {
      const turn = await request("report-turn", { conversation: "c", turn: "t" });
      const notice = await request("report-notice", { deliveries: deliveriesOf(turn) });
      return { turn, notice };
    },
    PATIENT,
  );
  const connection = await broker.connection();
  const { id: helloId, ...hello } = await connection.message();
  assert.deepEqual(hello, { type: "hello", version: 1, run: RUN, role: "hook" });
  connection.answer({ id: helloId });
  const turn = await connection.message();
  assert.equal(turn["type"], "report-turn");
  assert.equal(turn["conversation"], "c");
  assert.equal(turn["turn"], "t");
  await sleep(30);
  assert.equal(connection.received, 2, "the notice must wait for the answer to the turn");
  connection.answer(turn, { pending: 2, deliveries });
  const notice = await connection.message();
  assert.equal(notice["type"], "report-notice");
  assert.deepEqual(notice["deliveries"], deliveries);
  connection.answer(notice, { ok: true });
  assert.deepEqual(await within(result, "the work's result"), {
    turn: { pending: 2, deliveries },
    notice: { ok: true },
  });
  await within(connection.ended, "the end of the connection");
  assert.equal(broker.accepted, 1);
});

void test("the limit between two requests ends the connection, and a later request is never sent", async (t) => {
  const broker = await startBroker(t);
  const afterTheLimit = Promise.withResolvers<undefined>();
  const workEnded = Promise.withResolvers<undefined>();
  const result = onShortConnection(
    { socketPath: broker.socketPath, run: RUN },
    async (request) => {
      await request("report-turn", { conversation: "c", turn: "t" });
      await afterTheLimit.promise;
      await assert.rejects(request("report-notice", { deliveries: [] }), /has ended/);
      workEnded.resolve(undefined);
      return "work ended";
    },
    400,
  );
  const connection = await broker.connection();
  await connection.accept();
  connection.answer(await connection.message(), { pending: 1, deliveries: [] });
  assert.equal(await within(result, "the limit"), undefined);
  await within(connection.ended, "the end of the connection");
  await sleep(30); // The client has seen it too.
  afterTheLimit.resolve(undefined);
  await within(workEnded.promise, "the end of the work");
  assert.equal(connection.received, 2); // The hello and the turn.
  assert.equal(broker.accepted, 1);
});

void test("the one limit covers both exchanges together", async (t) => {
  const broker = await startBroker(t);
  const limit = 800;
  const order: string[] = [];
  const result = onShortConnection(
    { socketPath: broker.socketPath, run: RUN },
    async (request) => {
      await request("report-turn", { conversation: "c", turn: "t" });
      await request("report-notice", { deliveries: [] });
      return "done";
    },
    limit,
  ).then((value) => {
    order.push(value === undefined ? "given up" : "done");
  });
  const later = sleep(limit).then(() => {
    order.push("the same time has passed");
  });
  const connection = await broker.connection();
  await sleep(50);
  await connection.accept();
  const turn = await connection.message();
  await sleep(500);
  connection.answer(turn, { pending: 0, deliveries: [] });
  const notice = await connection.message();
  assert.equal(notice["type"], "report-notice");
  const answered = sleep(500).then(() => {
    order.push("the second exchange was answered");
    connection.answer(notice, {});
  });
  await Promise.all([result, later, answered]);
  assert.equal(order[0], "given up");
  assert.deepEqual(order, [
    "given up",
    "the same time has passed",
    "the second exchange was answered",
  ]);
  await within(connection.ended, "the end at the limit");
  assert.equal(broker.accepted, 1);
});

void test("the limit fails a request that waits, so that the work can end", async (t) => {
  const broker = await startBroker(t);
  const workEnded = Promise.withResolvers<undefined>();
  const result = onShortConnection(
    { socketPath: broker.socketPath, run: RUN },
    async (request) => {
      await request("report-turn", { conversation: "c", turn: "t" });
      await assert.rejects(request("report-notice", { deliveries: [] }), /has ended/);
      workEnded.resolve(undefined);
      return "work ended";
    },
    400,
  );
  const connection = await broker.connection();
  await connection.accept();
  connection.answer(await connection.message(), { pending: 1, deliveries: [] });
  assert.equal((await connection.message())["type"], "report-notice");
  assert.equal(await within(result, "the limit"), undefined);
  await within(workEnded.promise, "the end of the work");
  await within(connection.ended, "the end of the connection");
});

void test("an error for the first request reaches work, which goes on with the second", async (t) => {
  const broker = await startBroker(t);
  const result = onShortConnection(
    { socketPath: broker.socketPath, run: RUN },
    async (request) => {
      let message = "";
      try {
        await request("report-turn", { conversation: "c", turn: "t" });
      } catch (error) {
        message = error instanceof Error ? error.message : String(error);
      }
      const notice = await request("report-notice", { deliveries: [] });
      return { message, notice };
    },
    PATIENT,
  );
  const connection = await broker.connection();
  await connection.accept();
  const turn = await connection.message();
  connection.refuse(turn, "old-run");
  const notice = await connection.message();
  assert.equal(notice["type"], "report-notice");
  connection.answer(notice, { ok: true });
  assert.deepEqual(await within(result, "the work's result"), {
    message: "old-run: the fake broker refuses",
    notice: { ok: true },
  });
  await within(connection.ended, "the end of the connection");
  assert.equal(broker.accepted, 1);
});

void test("without a connection that is accepted, there is no work", async (t) => {
  const broker = await startBroker(t);
  const good = { socketPath: broker.socketPath, run: RUN };
  const work = (): Promise<string> => Promise.resolve("some work was done");
  for (const place of [
    { ...good, run: undefined },
    { ...good, run: " " },
    { ...good, socketPath: undefined },
    { ...good, socketPath: " \t" },
    { ...good, socketPath: await freeSocketPath(t) },
  ]) {
    const result = onShortConnection(place, work, PATIENT);
    assert.equal(await within(result, "the end"), undefined, JSON.stringify(place));
  }
  const refused = onShortConnection(good, work, PATIENT);
  const connection = await broker.connection();
  connection.refuse(await connection.message(), "unsupported-version");
  assert.equal(await within(refused, "the end"), undefined);
  await within(connection.ended, "the end of the connection");
  assert.equal(broker.accepted, 1);
});

void test("a connection that ends or breaks fails the waiting request, and gives undefined", async (t) => {
  const broker = await startBroker(t);
  const endings: ((connection: FakeConnection) => void)[] = [
    (connection): void => {
      connection.end();
    },
    (connection): void => {
      connection.sendText("[]\n");
    },
    (connection): void => {
      connection.refuse({ id: null }, "bad-json");
    },
  ];
  for (const [index, end] of endings.entries()) {
    let failure: Promise<unknown> = Promise.resolve();
    const result = onShortConnection(
      { socketPath: broker.socketPath, run: RUN },
      (request) => {
        const answered = request("report-notice", { deliveries: [] });
        failure = assert.rejects(answered);
        return answered;
      },
      PATIENT,
    );
    const connection = await broker.connection();
    await connection.accept();
    await connection.message();
    end(connection);
    assert.equal(await within(result, "the end"), undefined, `ending ${String(index)}`);
    await within(failure, "the failure of the request");
    await within(connection.ended, "the end of the connection");
  }
});

void test("work that fails gives undefined, and ends the connection", async (t) => {
  const broker = await startBroker(t);
  const failures: (() => Promise<string>)[] = [
    (): Promise<string> => Promise.reject(new Error("the work failed")),
    (): Promise<string> => {
      throw new Error("the work failed at once");
    },
  ];
  for (const work of failures) {
    const result = onShortConnection({ socketPath: broker.socketPath, run: RUN }, work, PATIENT);
    const connection = await broker.connection();
    await connection.accept();
    assert.equal(await within(result, "the end"), undefined);
    await within(connection.ended, "the end of the connection");
  }
});

void test("a process that uses onShortConnection ends by itself after the result", async (t) => {
  const broker = await startBroker(t);
  const source = (limit: number): string => `
    import { onShortConnection } from "./report.ts";
    const socketPath = ${JSON.stringify(broker.socketPath)};
    const result = await onShortConnection(
      { socketPath, run: "${RUN}" },
      async (request) => {
        const turn = await request("report-turn", { conversation: "c", turn: "t" });
        const notice = await request("report-notice", { deliveries: [] });
        return { turn, notice };
      },
      ${String(limit)},
    );
    console.log(JSON.stringify(result));`;
  const acceptedRun = runScript(t, source(PATIENT));
  const connection = await broker.connection();
  await connection.accept();
  const turn = await connection.message();
  connection.answer(turn, { pending: 1, deliveries: ["d"] });
  const notice = await connection.message();
  connection.answer(notice, {});
  assert.deepEqual(await acceptedRun, {
    code: 0,
    output: '{"turn":{"pending":1,"deliveries":["d"]},"notice":{}}\n',
  });

  const limitedRun = runScript(t, source(SHORT));
  const limitedConnection = await broker.connection();
  assert.deepEqual(await limitedRun, { code: 0, output: "undefined\n" });
  await within(limitedConnection.ended, "the end of the limited connection");
});
