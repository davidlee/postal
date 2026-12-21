import assert from "node:assert/strict";
import { once } from "node:events";
import test, { type TestContext } from "node:test";
import { Worker } from "node:worker_threads";
import {
  connectAdapter,
  DEFAULT_TIMES,
  PostalUnavailable,
  type Adapter,
  type State,
  type Times,
  type Unavailable,
} from "./connection.ts";
import { LINE_LIMIT } from "./lines.ts";
import { buildRequest, messageLine, type RequestFields, type RequestType } from "./protocol.ts";
import {
  Arrivals,
  freeSocketPath,
  runScript,
  sleep,
  startBroker,
  within,
  FakeBroker,
  type FakeConnection,
  type Message,
} from "./testing.ts";

const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
const SOME_ID = "91be4d2c-7a8f-4e5b-b1c0-d9e8f7a6b5c4";
const CONVERSATION = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f";
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

/** With these, a request fails only when something else than its time limit ends it. */
const PATIENT: Times = { retry: 5, answer: 60_000 };
/** For the tests of the limit itself. */
const SHORT: Times = { retry: 5, answer: 300 };

interface Client {
  adapter: Adapter;
  states: Arrivals<State>;
}

function startAdapter(
  t: TestContext,
  options: { socketPath: string | undefined; run?: string | undefined; wake?: "any" },
  times: Times = PATIENT,
): Client {
  const states = new Arrivals<State>();
  const adapter = connectAdapter(
    {
      run: RUN,
      ...options,
      onState: (state) => {
        states.put(state);
      },
    },
    times,
  );
  t.after(() => adapter.close());
  return { adapter, states };
}

interface Connected extends Client {
  broker: FakeBroker;
  connection: FakeConnection;
  hello: Message;
}

async function startConnected(t: TestContext, times?: Times): Promise<Connected> {
  const broker = await startBroker(t);
  const client = startAdapter(t, { socketPath: broker.socketPath }, times);
  const connection = await broker.connection();
  const hello = await connection.accept();
  await expectStates(client, "connecting", "connected");
  return { ...client, broker, connection, hello };
}

/** The states that come next, and no more than these until now. */
async function expectStates({ states }: Client, ...expected: State[]): Promise<void> {
  const before = states.taken;
  for (const state of expected) {
    assert.equal(await states.next(state), state);
  }
  assert.equal(states.count, before + expected.length);
}

async function accepted(broker: FakeBroker): Promise<FakeConnection> {
  const connection = await broker.connection();
  await connection.accept();
  return connection;
}

/** Shows that the connection works: one more report, answered. */
async function expectReport(adapter: Adapter, connection: FakeConnection): Promise<void> {
  const report = adapter.reportConversation("one more");
  const request = await connection.message();
  assert.equal(request["conversation"], "one more");
  connection.answer(request);
  await within(report, "the answer to one more report");
}

async function expectFailure(answered: Promise<unknown>, reason: RegExp): Promise<void> {
  await assert.rejects(within(answered, "a failure"), reason);
}

/** Checks the error's type too: an error of the broker is no `PostalUnavailable`. */
async function expectUnavailable(answered: Promise<unknown>, reason: Unavailable): Promise<void> {
  await assert.rejects(within(answered, reason), (error) => {
    assert.ok(error instanceof PostalUnavailable, String(error));
    assert.equal(error.reason, reason);
    assert.ok(error.message.startsWith(`${reason}: `), error.message);
    return true;
  });
}

void test("a blank socket path, or a blank run, means no connection", async (t) => {
  const broker = await startBroker(t);
  const { socketPath } = broker;
  const noSocket = /^Error: no socket for postal$/;
  const noRun = /^Error: postal: POSTAL_RUN is missing; no messaging$/;
  for (const blank of [undefined, "", "  ", "\t\n"]) {
    for (const [options, reason] of [
      [{ socketPath: blank }, noSocket],
      [{ socketPath: blank, run: blank }, noSocket], // A nested start (DEC-003) keeps its text.
      [{ socketPath, run: blank }, noRun],
    ] as const) {
      const client = startAdapter(t, options);
      await expectStates(client, "no-socket");
      await expectFailure(client.adapter.reportConversation("x"), reason);
      await expectFailure(client.adapter.request("inbox", {}), reason);
      await client.adapter.close();
      assert.equal(client.states.count, 1);
    }
  }
  // The broker would have seen the connection of an earlier client before this one.
  startAdapter(t, { socketPath });
  await accepted(broker);
  assert.equal(broker.accepted, 1);
});

void test("connects once a broker listens, whatever was there before", async (t) => {
  const crashed = await startBroker(t);
  await crashed.stop({ leaveFile: true });
  for (const socketPath of [await freeSocketPath(t), crashed.socketPath]) {
    const client = startAdapter(t, { socketPath });
    const report = client.adapter.reportConversation("early");
    await sleep(50); // About ten attempts, which report no new state.
    await expectStates(client, "connecting");
    const broker = new FakeBroker(socketPath);
    t.after(() => broker.stop());
    await broker.start();
    const connection = await accepted(broker);
    connection.answer(await connection.message());
    await within(report, "the answer");
    await expectStates(client, "connected");
  }
});

void test("reports its state", async (t) => {
  const broker = await startBroker(t);
  const client = startAdapter(t, { socketPath: broker.socketPath });
  for (let round = 0; round < 2; round += 1) {
    const connection = await broker.connection();
    const hello = await connection.message();
    await expectStates(client, "connecting");
    connection.answer(hello);
    await expectStates(client, "connected");
    connection.end();
  }
});

void test("reports no new state for a refused hello", async (t) => {
  const broker = await startBroker(t);
  const client = startAdapter(t, { socketPath: broker.socketPath });
  const codes = ["unsupported-version", "internal", "bad-message", "hello-required", "retired"];
  for (const code of codes) {
    // This side leaves the connection open, so the client has to end it.
    const connection = await broker.connection();
    connection.refuse(await connection.message(), code);
    await within(connection.ended, `the end after ${code}`);
  }
  const full = await broker.connection();
  full.send({ type: "error", id: null, code: "too-many-connections", message: "64" });
  await within(full.ended, "the end after too-many-connections");
  await expectStates(client, "connecting");
  await expectReport(client.adapter, await accepted(broker));
});

void test("onState may use the adapter", async (t) => {
  const broker = await startBroker(t);
  const reports: Promise<void>[] = [];
  const adapter = connectAdapter(
    {
      socketPath: broker.socketPath,
      run: RUN,
      onState: (state) => {
        if (state === "connected") {
          reports.push(adapter.reportConversation("second"));
        } else if (reports.length === 2) {
          void adapter.close();
        }
      },
    },
    PATIENT,
  );
  reports.push(adapter.reportConversation("first"));
  const connection = await accepted(broker);
  assert.equal((await connection.message())["conversation"], "first");
  assert.equal((await connection.message())["conversation"], "second");
  connection.end();
  for (const report of reports) {
    await expectFailure(report, /closed/);
  }
  await sleep(50); // Ten times the pause before an attempt.
  assert.equal(broker.accepted, 1);
});

void test("the first call of onState may use the adapter", async (t) => {
  const broker = await startBroker(t);
  for (const socketPath of [undefined, broker.socketPath]) {
    const states: State[] = [];
    const reports: Promise<void>[] = [];
    const adapter = connectAdapter({
      socketPath,
      run: RUN,
      onState: (state) => {
        states.push(state);
        reports.push(adapter.reportConversation("x"));
        void adapter.close();
      },
    });
    await sleep(0);
    assert.deepEqual(states, [socketPath === undefined ? "no-socket" : "connecting"]);
    await assert.rejects(Promise.all(reports));
  }
  const states = new Arrivals<State>();
  const onState = (state: State): void => {
    states.put(state);
  };
  void connectAdapter({ socketPath: broker.socketPath, run: RUN, onState }).close();
  void connectAdapter({ socketPath: "", run: RUN, onState }).close();
  await sleep(0);
  assert.equal(states.count, 0);
});

void test("does not keep the process alive", async (t) => {
  const script = (socketPath: string, last: string, reports = 1): string => `
    import { connectAdapter } from "./connection.ts";
    const adapter = connectAdapter({
      socketPath: ${JSON.stringify(socketPath)},
      run: "${RUN}",
      onState: (state) => { if (state === "connected") clearTimeout(busy); },
    });
    const busy = setTimeout(() => {}, ${last});
    for (let n = 0; n < ${String(reports)}; n += 1) adapter.reportConversation("never answered");`;
  const alone = runScript(t, script(await freeSocketPath(t), "0"));
  assert.deepEqual(await alone, { code: 0, output: "" }, "nobody listens");

  const broker = await startBroker(t);
  const silent = runScript(t, script(broker.socketPath, "300"));
  assert.deepEqual(await silent, { code: 0, output: "" }, "no answer to the hello");
  await broker.connection();

  // The child stays until it is connected, and then has nothing of its own left.
  const connected = runScript(t, script(broker.socketPath, "60_000"));
  const connection = await accepted(broker);
  await connection.message();
  assert.deepEqual(await connected, { code: 0, output: "" }, "connected");

  // More than the system keeps for a broker that does not read.
  const stuck = runScript(t, script(broker.socketPath, "60_000", 5000));
  const unread = await broker.connection();
  await unread.accept();
  unread.pause();
  assert.deepEqual(await stuck, { code: 0, output: "" }, "connected, and the broker does not read");
});

void test("a report that fails unseen does not end the process", async (t) => {
  const source = `
    import { connectAdapter } from "./connection.ts";
    const options = { socketPath: "${await freeSocketPath(t)}", run: "${RUN}" };
    connectAdapter(options, { retry: 5, answer: 10 }).reportConversation("too late");
    connectAdapter(options).reportConversation("");
    connectAdapter(options, { retry: 5, answer: 10 }).request("inbox", {});
    connectAdapter({ ...options, run: "" }).request("inbox", {});
    connectAdapter({ ...options, run: "" }).reportConversation("no socket");
    const closing = connectAdapter(options);
    closing.reportConversation("closed");
    closing.close();
    setTimeout(() => { console.log("alive"); }, 100);`;
  assert.deepEqual(await runScript(t, source), { code: 0, output: "alive\n" });
});

void test("sends again with the same id, in order", async (t) => {
  const { adapter, broker, connection } = await startConnected(t);
  const reports = ["a", "b", "c"].map((text) => adapter.reportConversation(text));
  const sent = [await connection.message(), await connection.message(), await connection.message()];
  connection.answer(sent[1] ?? {});
  await within(Promise.resolve(reports[1]), "the answer to b");
  connection.end();
  await within(connection.ended, "the end");
  reports.push(adapter.reportConversation("d"));

  const next = await accepted(broker);
  const again = [await next.message(), await next.message(), await next.message()];
  assert.deepEqual(again.slice(0, 2), [sent[0], sent[2]]);
  assert.equal(again[2]?.["conversation"], "d");
  for (const request of again) {
    next.answer(request);
  }
  await within(Promise.all(reports), "all answers");
  assert.equal(new Set([...sent, ...again].map((request) => request["id"])).size, 4);
  await expectReport(adapter, next);
});

void test("sends a request again as it was, however often the connection is lost", async (t) => {
  const { adapter, broker, connection } = await startConnected(t);
  const answered = [
    adapter.request("send", { to: "worker@1-1", text: "one", follows: undefined }),
    adapter.reportConversation("two"),
    adapter.request("ack", { deliveries: [SOME_ID] }),
  ];
  const sent = [await connection.message(), await connection.message(), await connection.message()];
  let current = connection;
  for (let round = 0; round < 2; round += 1) {
    current.end();
    current = await accepted(broker);
    const again = [await current.message(), await current.message(), await current.message()];
    assert.deepEqual(again, sent);
  }
  current.send({ type: "result", id: sent[0]?.["id"], value: { message: "m" } });
  current.send({ type: "result", id: sent[1]?.["id"], value: { more: 1 } });
  current.send({ type: "result", id: sent[2]?.["id"], value: {} });
  assert.deepEqual(await within(Promise.all(answered), "all"), [{ message: "m" }, undefined, {}]);
});

void test("sends nothing but hello until that is accepted", async (t) => {
  const broker = await startBroker(t);
  const { adapter } = startAdapter(t, { socketPath: broker.socketPath });
  const report = adapter.reportConversation("early");
  const lost = await broker.connection();
  assert.equal((await lost.message())["type"], "hello");
  await sleep(30); // Time for a wrong client to send more.
  assert.equal(lost.received, 1);
  lost.end();

  const connection = await broker.connection();
  const hello = await connection.message();
  assert.equal(hello["type"], "hello");
  // The answer to something else accepts nothing.
  connection.send({ type: "result", id: SOME_ID, value: {} });
  await sleep(30);
  assert.equal(connection.received, 1);
  connection.answer(hello);
  connection.answer(await connection.message());
  await within(report, "the answer");
});

void test("keeps its instance across reconnects", async (t) => {
  const { broker, connection, hello } = await startConnected(t);
  const { id, instance, started, ...rest } = hello;
  assert.deepEqual(rest, { type: "hello", version: 1, run: RUN, role: "adapter" });
  assert.match(String(id), UUID);
  assert.match(String(instance), UUID);
  assert.equal(started, Math.round(performance.timeOrigin));

  connection.end();
  const again = await (await broker.connection()).accept();
  assert.deepEqual({ ...again, id }, hello);
  assert.notEqual(again["id"], id);

  startAdapter(t, { socketPath: broker.socketPath, wake: "any" });
  const other = await (await broker.connection()).accept();
  assert.notEqual(other["instance"], instance);
  assert.equal(other["wake"], "any");
});

void test("fails after the time limit", async (t) => {
  const { adapter, broker, connection } = await startConnected(t, SHORT);
  const report = adapter.reportConversation("slow");
  const request = await connection.message();
  await expectUnavailable(report, "no-answer");
  // Neither this late answer nor one that nobody asked for changes anything.
  connection.answer(request);
  connection.send({ type: "result", id: SOME_ID, value: {} });
  connection.send({ type: "error", id: null, code: "bad-message", message: "x" });
  await expectReport(adapter, connection);

  const lost = adapter.reportConversation("the broker stops");
  await broker.stop();
  await expectUnavailable(lost, "no-answer");
  await expectUnavailable(adapter.reportConversation("nobody listens"), "not-sent");
  await broker.start();
  await expectReport(adapter, await accepted(broker)); // Without the ones that failed.
});

void test("the time limit runs on across reconnects", async (t) => {
  const { adapter, broker, connection } = await startConnected(t, { retry: 5, answer: 600 });
  const order: string[] = [];
  const report = adapter.reportConversation("x").catch(() => order.push("failed"));
  const later = sleep(600).then(() => order.push("the same time has passed"));
  await connection.message();
  await sleep(200);
  connection.end();
  await (await accepted(broker)).message();
  await within(Promise.all([report, later]), "both");
  assert.equal(order[0], "failed");
});

void test("gives up a hello without an answer and tries again", async (t) => {
  const broker = await startBroker(t);
  const client = startAdapter(t, { socketPath: broker.socketPath }, SHORT);
  const silent = await broker.connection();
  await silent.message();
  await within(silent.ended, "the end of the silent connection");
  await expectReport(client.adapter, await accepted(broker));
  await expectStates(client, "connecting", "connected");
  await sleep(2 * SHORT.answer); // The limit of an accepted hello has no effect.
  assert.equal(broker.accepted, 2);
});

void test("the two reasons tell what to do", () => {
  assert.match(new PostalUnavailable("not-sent").message, /^not-sent: .*again is safe/);
  assert.match(
    new PostalUnavailable("no-answer").message,
    /^no-answer: .*check postal_status or postal_inbox before sending again/,
  );
});

void test("a request is not-sent until it has been written to an accepted connection", async (t) => {
  const broker = await startBroker(t);
  const { adapter } = startAdapter(t, { socketPath: broker.socketPath }, SHORT);
  const unaccepted = adapter.request("inbox", {});
  const silent = await broker.connection();
  assert.equal((await silent.message())["type"], "hello");
  await expectUnavailable(unaccepted, "not-sent");
  assert.equal(silent.received, 1);
});

void test("a request that was written stays no-answer, whatever happens to the connection", async (t) => {
  const times = { retry: 5, answer: 600 };
  const client = await startConnected(t, times);
  const { adapter, broker, connection } = client;
  const written = adapter.request("inbox", {});
  await connection.message();
  await broker.stop();
  await expectStates(client, "connecting");
  const later = adapter.request("status", { message: SOME_ID }); // Nobody has it yet.
  await sleep(50); // About ten attempts.
  await broker.start();
  const next = await accepted(broker);
  assert.deepEqual(
    [(await next.message())["type"], (await next.message())["type"]],
    ["inbox", "status"],
  );
  await broker.stop();
  await Promise.all([
    expectUnavailable(written, "no-answer"),
    expectUnavailable(later, "no-answer"),
  ]);
});

void test("an error answer fails the report, and the connection stays", async (t) => {
  const { adapter, connection } = await startConnected(t);
  for (const code of ["internal", "old-run"]) {
    const report = adapter.reportConversation("x");
    connection.refuse(await connection.message(), code);
    await expectFailure(report, new RegExp(`${code}.*the fake broker refuses`));
  }
  await expectReport(adapter, connection);
});

void test("an error answer fails the request with its code and message", async (t) => {
  const { adapter, connection } = await startConnected(t);
  const answered = adapter.request("inbox", {});
  const { id } = await connection.message();
  connection.send({ type: "error", id, code: "not-yours", message: "no: it is not" });
  await assert.rejects(within(answered, "the error"), (error) => {
    assert.ok(error instanceof Error && !(error instanceof PostalUnavailable));
    assert.equal(error.message, "not-yours: no: it is not");
    return true;
  });
  await expectReport(adapter, connection);
});

void test("a request sends its fields with an id, and gives the value of the result", async (t) => {
  const { adapter, connection } = await startConnected(t);
  const ids = new Set<unknown>();
  const expectRequest = async <T extends RequestType>(
    type: T,
    fields: RequestFields<T>,
    sent: object = fields,
  ): Promise<void> => {
    const answered = adapter.request(type, fields);
    const { id, ...rest } = await connection.message();
    assert.match(String(id), UUID);
    ids.add(id);
    assert.deepEqual(rest, { type, ...sent });
    const value = { of: type, "é\n": [null, { deep: [1, "😀"] }] };
    connection.send({ type: "result", id, value });
    assert.deepEqual(await within(answered, type), value);
  };
  await expectRequest("list-agents", {});
  await expectRequest("list-agents", { all: false });
  await expectRequest("self-identify", { conversation: { current: true } });
  await expectRequest(
    "self-identify",
    { conversation: { id: "c" }, role: null, summary: undefined, refs: ["a"] },
    { conversation: { id: "c" }, role: null, refs: ["a"] },
  );
  await expectRequest("send", {
    to: "worker@1-1",
    text: "\u0000\n😀",
    quiet: true,
    follows: SOME_ID,
  });
  await expectRequest("inbox", {});
  await expectRequest("reply", { delivery: SOME_ID, text: "x" });
  await expectRequest("ack", { deliveries: [SOME_ID, SOME_ID] });
  await expectRequest("status", { message: SOME_ID });
  await expectRequest("report-conversation", { conversation: "c" });
  assert.equal(ids.size, 10);
});

void test("a request that is too long for a line fails at once, and the others go on", async (t) => {
  const { adapter, broker, connection } = await startConnected(t);
  const waiting = adapter.request("inbox", {});
  const first = await connection.message();
  const empty = buildRequest("reply", SOME_ID, { delivery: SOME_ID, text: "" });
  const room = LINE_LIMIT - (Buffer.byteLength(messageLine(empty)) - 1);
  // Two octets each, so that counting characters is wrong.
  const longest = "é".repeat(Math.floor(room / 2)) + "x".repeat(room % 2);
  const tooLong = adapter.request("reply", { delivery: SOME_ID, text: `${longest}x` });
  await expectFailure(tooLong, /^Error: too-long: the request has more than 1 MiB$/);
  const fits = adapter.request("reply", { delivery: SOME_ID, text: longest });
  const second = await connection.message();
  assert.equal(second["text"], longest);
  connection.answer(second);
  connection.answer(first);
  await within(Promise.all([fits, waiting]), "both answers");
  assert.equal(broker.accepted, 1);
});

void test("answers unknown-type to a request of the broker", async (t) => {
  const broker = await startBroker(t);
  const { adapter } = startAdapter(t, { socketPath: broker.socketPath });
  const connection = await broker.connection();
  const hello = await connection.message();
  const answer = { type: "error", code: "unknown-type", message: "unknown type: wake" };
  connection.send({ type: "wake", id: SOME_ID });
  assert.deepEqual(await connection.message(), { ...answer, id: SOME_ID });
  connection.send({ type: "wake", id: SOME_ID, conversation: CONVERSATION });
  assert.deepEqual(await connection.message(), { ...answer, id: SOME_ID });
  connection.answer(hello);
  connection.send({ type: "wake", id: "1" });
  assert.deepEqual(await connection.message(), { ...answer, id: null });
  connection.send({ type: "wake", id: SOME_ID, conversation: CONVERSATION });
  assert.deepEqual(await connection.message(), { ...answer, id: SOME_ID });
  await expectReport(adapter, connection);
  assert.equal(broker.accepted, 1);
});

void test("ignores unknown fields in an answer", async (t) => {
  const broker = await startBroker(t);
  const { adapter } = startAdapter(t, { socketPath: broker.socketPath });
  const connection = await broker.connection();
  const hello = await connection.message();
  connection.send({ type: "result", id: hello["id"], value: { new: 1 }, new: {} });
  const report = adapter.reportConversation("x");
  const { id } = await connection.message();
  connection.send({ type: "error", id, code: "brand-new", message: "x", new: [] });
  await expectFailure(report, /brand-new/);
});

void test("reads answers in parts, and several in one part", async (t) => {
  const { adapter, connection } = await startConnected(t);
  const reports = ["a", "b"].map((text) => adapter.reportConversation(text));
  const lines = [await connection.message(), await connection.message()]
    .map(({ id }) => `${JSON.stringify({ type: "result", id, value: { é: "😀" } })}\n`)
    .join("");
  for (const octet of Buffer.from(lines.slice(0, 120))) {
    connection.sendOctets(Uint8Array.of(octet));
    await sleep(0);
  }
  connection.sendText(lines.slice(120));
  await within(Promise.all(reports), "both answers");
});

void test("ends a connection that breaks the protocol, and connects again", async (t) => {
  const { adapter, broker, connection } = await startConnected(t);
  const report = adapter.reportConversation("x");
  let current = connection;
  for (const text of ["[]\n", "no JSON\n", "x".repeat(LINE_LIMIT + 1)]) {
    const { id } = await current.message();
    // What comes after the bad line counts no more.
    current.sendText(`${text}${JSON.stringify({ type: "error", id, code: "x", message: "" })}\n`);
    await within(current.ended, "the end");
    current = await accepted(broker);
  }
  current.answer(await current.message());
  await within(report, "the answer");
});

void test("ends a connection to a broker that writes and does not read", async (t) => {
  const { broker, connection } = await startConnected(t);
  connection.pause();
  const request = `${JSON.stringify({ type: "x".repeat(1000) })}\n`;
  connection.sendText(request.repeat(4000));
  await accepted(broker);
});

void test("more reports at once than the system takes all arrive", async (t) => {
  const { adapter, broker, connection } = await startConnected(t);
  const texts = Array.from({ length: 2000 }, (_, index) => String(index));
  const reports = texts.map((text) => adapter.reportConversation(text));
  for (const text of texts) {
    const request = await connection.message();
    assert.equal(request["conversation"], text);
    connection.answer(request);
  }
  await within(Promise.all(reports), "all answers");
  await sleep(400); // Longer than lines may stay unread.
  assert.equal(broker.accepted, 1);
});

void test("close ends everything at once", async (t) => {
  const client = await startConnected(t);
  const { adapter, broker, connection } = client;
  const reports = [adapter.reportConversation("a"), adapter.request("inbox", {})];
  await connection.message();
  await within(adapter.close(), "the close");
  reports.push(adapter.reportConversation("after"), adapter.request("inbox", {}));
  for (const report of reports) {
    await expectFailure(report, /closed/);
  }
  await within(connection.ended, "the end");
  await within(adapter.close(), "a second close");
  await sleep(50); // Ten times the pause before an attempt.
  assert.equal(broker.accepted, 1);
  assert.equal(client.states.count, 2);
});

void test("close before it is connected", async (t) => {
  const broker = await startBroker(t);
  const greeting = startAdapter(t, { socketPath: broker.socketPath });
  const connection = await broker.connection();
  const hello = await connection.message();
  const waiting = startAdapter(t, { socketPath: await freeSocketPath(t) });
  await sleep(20);
  for (const { adapter } of [greeting, waiting]) {
    const report = adapter.reportConversation("x");
    await within(adapter.close(), "the close");
    await expectFailure(report, /closed/);
  }
  connection.answer(hello);
  await within(connection.ended, "the end");
  await sleep(50);
  assert.equal(broker.accepted, 1);
  assert.deepEqual([greeting.states.count, waiting.states.count], [1, 1]);
});

void test("close between two attempts", async (t) => {
  const broker = new FakeBroker(await freeSocketPath(t));
  t.after(() => broker.stop());
  const { adapter } = startAdapter(t, broker, { ...PATIENT, retry: 200 });
  await sleep(50); // The first attempt has failed.
  await adapter.close();
  await broker.start();
  await sleep(300);
  assert.equal(broker.accepted, 0);
});

void test("a text that is no conversation fails and is not sent", async (t) => {
  const { adapter, connection } = await startConnected(t);
  for (const text of ["", "a\nb", "😀".repeat(201)]) {
    await expectFailure(adapter.reportConversation(text), /1 to 200 characters/);
  }
  const longest = `\uD83D${"😀".repeat(199)}`;
  const report = adapter.reportConversation(longest);
  const request = await connection.message();
  assert.equal(request["conversation"], `�${"😀".repeat(199)}`);
  connection.answer(request);
  await within(report, "the answer");
});

/** A broker in a thread of its own. It accepts the hello, answers one report, and is gone. */
const ANSWERS_ONCE = `
  const { parentPort, workerData: { socketPath, gone } } = require("node:worker_threads");
  const server = require("node:net").createServer((socket) => {
    server.close();
    socket.on("close", () => { Atomics.store(gone, 0, 1); Atomics.notify(gone, 0); });
    socket.on("data", (part) => {
      const { id, type } = JSON.parse(part);
      const answered = () => { if (type !== "hello") socket.destroy(); };
      socket.write(JSON.stringify({ type: "result", id, value: {} }) + "\\n", answered);
    });
  });
  server.listen(socketPath, () => parentPort.postMessage("listening"));`;

// This process is blocked while the broker answers the first report and closes. The second report then finds a closed
// connection before that answer has been read. Nobody listens any more, so the first one cannot be sent again.
void test("reads what has arrived before a failed write ends the connection", async (t) => {
  const socketPath = await freeSocketPath(t);
  const gone = new Int32Array(new SharedArrayBuffer(4));
  const worker = new Worker(ANSWERS_ONCE, { eval: true, workerData: { socketPath, gone } });
  t.after(() => worker.terminate());
  await within(once(worker, "message"), "the broker's thread");
  const client = startAdapter(t, { socketPath });
  await expectStates(client, "connecting", "connected");
  const first = client.adapter.reportConversation("first");
  assert.notEqual(Atomics.wait(gone, 0, 0, 5000), "timed-out");
  const others = ["second", "third"].map((text) => client.adapter.reportConversation(text));
  await within(first, "the answer that had arrived");
  await client.adapter.close();
  for (const other of others) {
    await expectFailure(other, /closed/);
  }
});

void test("the defaults are 500 ms and 10 s", async (t) => {
  assert.deepEqual(DEFAULT_TIMES, { retry: 500, answer: 10_000 });
  const broker = await startBroker(t);
  const timers = t.mock.method(globalThis, "setTimeout");
  const adapter = connectAdapter({ socketPath: broker.socketPath, run: RUN });
  t.after(() => adapter.close());
  const connection = await broker.connection();
  await connection.message();
  connection.end();
  await accepted(broker);
  const delays = new Set(timers.mock.calls.map((call) => call.arguments[1]));
  assert.ok(delays.has(500) && delays.has(10_000), [...delays].join());
});
