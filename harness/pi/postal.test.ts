import assert from "node:assert/strict";
import test, { type TestContext } from "node:test";
import type { Times } from "../../client/connection.ts";
import { TOOLS } from "../../client/tools.ts";
import {
  FakeBroker,
  freeSocketPath,
  startBroker,
  within,
  type FakeConnection,
  type Message,
} from "../../client/testing.ts";
import postal, { type PiApi, type PiContext, type PiTool } from "./postal.ts";

const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";

/** A request fails here only when something else than its time limit ends it. */
const PATIENT: Times = { retry: 5, answer: 60_000 };
/** For the tests of the limit itself. */
const SHORT: Times = { retry: 5, answer: 300 };

type Event = Parameters<PiApi["on"]>[0];
type Handler = Parameters<PiApi["on"]>[1];

/** The part of pi that the extension uses: it records what the extension registers, and fires events as pi does. */
class FakePi implements PiApi {
  readonly tools: PiTool[] = [];
  readonly #handlers: Record<Event, Handler[]> = { session_start: [], session_shutdown: [] };

  registerTool(tool: PiTool): void {
    this.tools.push(tool);
  }

  on(event: Event, handler: Handler): void {
    this.#handlers[event].push(handler);
  }

  fire(event: Event, ctx: PiContext, payload: object = {}): void {
    for (const handler of this.#handlers[event]) {
      handler(payload, ctx);
    }
  }

  async call(name: string, params: unknown, ctx: PiContext): ReturnType<PiTool["execute"]> {
    const tool = this.tools.find((candidate) => candidate.name === name);
    assert.ok(tool !== undefined, `no tool ${name}`);
    return tool.execute("call-1", params, undefined, undefined, ctx);
  }
}

function sessionContext(id: string): PiContext {
  return { sessionManager: { getSessionId: () => id } };
}

/** What pi gives an extension of an earlier session (EVD-034): reading anything throws. */
function staleContext(): PiContext {
  return {
    get sessionManager(): never {
      throw new Error("This extension ctx is stale after session replacement or reload");
    },
  };
}

/** The extension takes its socket and run from here. Tests run in sequence, so one at a time may use them. */
function useEnvironment(t: TestContext, socket: string | undefined, run = RUN): void {
  const before = { socket: globalThis.postalSocket, run: process.env["POSTAL_RUN"] };
  globalThis.postalSocket = socket;
  process.env["POSTAL_RUN"] = run;
  t.after(() => {
    globalThis.postalSocket = before.socket;
    if (before.run === undefined) {
      delete process.env["POSTAL_RUN"];
    } else {
      process.env["POSTAL_RUN"] = before.run;
    }
  });
}

function load(times: Times = PATIENT): FakePi {
  const pi = new FakePi();
  postal(pi, times);
  return pi;
}

/** Starts a session, and shuts it down after the test (twice is fine). */
function begin(t: TestContext, pi: FakePi, id: string, reason = "startup"): PiContext {
  const ctx = sessionContext(id);
  t.after(() => {
    pi.fire("session_shutdown", ctx);
  });
  pi.fire("session_start", ctx, { type: "session_start", reason });
  return ctx;
}

async function setup(t: TestContext): Promise<{ broker: FakeBroker; pi: FakePi }> {
  const broker = await startBroker(t);
  useEnvironment(t, broker.socketPath);
  return { broker, pi: load() };
}

interface Accepted {
  connection: FakeConnection;
  hello: Message;
  /** Not answered yet. */
  report: Message;
}

async function accepted(broker: FakeBroker): Promise<Accepted> {
  const connection = await broker.connection();
  const hello = await connection.accept();
  return { connection, hello, report: await connection.message() };
}

async function connected(broker: FakeBroker): Promise<Accepted> {
  const result = await accepted(broker);
  result.connection.answer(result.report);
  return result;
}

/**
 * The next request that is not a report. After a restart of the broker a report of `reported` may come first: it is
 * answered. Otherwise the next message must be the request, so that it proves that nothing else was sent.
 */
async function nextRequest(connection: FakeConnection, reported?: string): Promise<Message> {
  for (;;) {
    const message = await connection.message();
    if (message["type"] !== "report-conversation") {
      return message;
    }
    assert.equal(message["conversation"], reported);
    connection.answer(message);
  }
}

async function roundTrip(
  connection: FakeConnection,
  pi: FakePi,
  ctx: PiContext,
  reported?: string,
): Promise<void> {
  const result = pi.call("postal_list_agents", {}, ctx);
  const request = await nextRequest(connection, reported);
  assert.equal(request["type"], "list-agents");
  connection.answer(request, { agents: [] });
  await result;
}

async function rejectsWith(promise: Promise<unknown>, expected: string | RegExp): Promise<void> {
  await assert.rejects(within(promise, "a rejection"), (error: unknown) => {
    assert.ok(error instanceof Error);
    assert.match(
      error.message,
      typeof expected === "string" ? new RegExp(`^${expected}$`, "u") : expected,
    );
    return true;
  });
}

void test("registerTool is called for exactly the tools of TOOLS, in order", () => {
  const pi = load();
  assert.deepEqual(
    pi.tools.map(({ name, description, parameters }) => ({ name, description, parameters })),
    TOOLS.map(({ name, description, inputSchema }) => ({
      name,
      description,
      parameters: inputSchema,
    })),
  );
  for (const { label } of pi.tools) {
    assert.match(label, /\S/u);
  }
});

void test("loading makes no connection: the first one is that of the session that starts", async (t) => {
  const { broker } = await setup(t);
  load(); // A pi that never starts a session, as one that loads the extension for nothing.
  const started = load();
  begin(t, started, "s-b");
  const { hello, report } = await accepted(broker);
  assert.equal(hello["type"], "hello");
  assert.equal(report["conversation"], "s-b");
  assert.equal(broker.accepted, 1);
});

void test("the hello has the run of POSTAL_RUN and the adapter role, and no wake", async (t) => {
  const { broker, pi } = await setup(t);
  begin(t, pi, "s-1");
  const { hello } = await connected(broker);
  assert.equal(hello["run"], RUN);
  assert.equal(hello["role"], "adapter");
  assert.ok(!("wake" in hello));
});

for (const reason of ["startup", "reload", "new", "resume", "fork"]) {
  void test(`session_start with the reason ${reason} calls reportConversation with getSessionId`, async (t) => {
    const { broker, pi } = await setup(t);
    begin(t, pi, "s-1", reason);
    const { report } = await accepted(broker);
    assert.equal(report["type"], "report-conversation");
    assert.equal(report["conversation"], "s-1");
  });
}

/** The instance and ctx that the session after the switch runs in. */
interface Started {
  pi: FakePi;
  ctx: PiContext;
}

const SWITCHES: { name: string; next: (t: TestContext, pi: FakePi, ctx: PiContext) => Started }[] =
  [
    {
      name: "pi's own: shutdown of the old instance, a new load, start of the new one",
      next: (t, pi, ctx): Started => {
        pi.fire("session_shutdown", ctx);
        const next = load();
        return { pi: next, ctx: begin(t, next, "s-2", "new") };
      },
    },
    {
      name: "shutdown and start of the same instance",
      next: (t, pi, ctx): Started => {
        pi.fire("session_shutdown", ctx);
        return { pi, ctx: begin(t, pi, "s-2", "new") };
      },
    },
    {
      name: "start twice without a shutdown",
      next: (t, pi): Started => ({ pi, ctx: begin(t, pi, "s-2", "new") }),
    },
  ];

for (const { name, next } of SWITCHES) {
  void test(`a switch, ${name}: the old connection ends, and the new one reports the new session`, async (t) => {
    const { broker, pi } = await setup(t);
    const ctx = begin(t, pi, "s-1");
    const first = await connected(broker);
    const second = next(t, pi, ctx);
    await within(first.connection.ended, "the old connection to end");
    const again = await connected(broker);
    assert.equal(again.report["conversation"], "s-2");

    // Only the new session comes back after a restart: the old instance neither reconnects nor reports.
    await broker.stop();
    await broker.start();
    const restarted = await broker.connection();
    await restarted.accept();
    await roundTrip(restarted, second.pi, second.ctx, "s-2");
    assert.equal(broker.accepted, 3);
  });
}

void test("session_shutdown before any start, and twice, does nothing bad", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = sessionContext("s-1");
  assert.doesNotThrow(() => {
    pi.fire("session_shutdown", ctx);
    pi.fire("session_shutdown", ctx);
  });
  const started = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  assert.equal(broker.accepted, 1);
  await roundTrip(connection, pi, started);
});

void test("a reportConversation that failed for want of a broker is made again until the broker has it", async (t) => {
  const broker = new FakeBroker(await freeSocketPath(t));
  t.after(() => broker.stop());
  useEnvironment(t, broker.socketPath);
  const pi = load(SHORT);
  const ctx = begin(t, pi, "s-1");
  // This fails after one answer time, as the report does.
  await rejectsWith(pi.call("postal_list_agents", {}, ctx), /^not-sent/u);
  await broker.start();
  const { connection, report } = await accepted(broker);
  assert.equal(report["conversation"], "s-1");
  connection.answer(report);
});

void test("a report that the broker has accepted is not sent again on that connection", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  await roundTrip(connection, pi, ctx);
  await roundTrip(connection, pi, ctx);
});

void test("a report that the broker refuses is not made again, and its failure is not unhandled", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection, report } = await accepted(broker);
  connection.refuse(report, "bad-conversation");
  // The answers come after the refusal on the same connection, so a second report would be sent before these.
  await roundTrip(connection, pi, ctx);
  await roundTrip(connection, pi, ctx);
});

for (const socket of [undefined, ""]) {
  void test(`without a socket (${JSON.stringify(socket)}): session_start does not throw, a call fails with its text`, async (t) => {
    useEnvironment(t, socket);
    const pi = load();
    const ctx = begin(t, pi, "s-1"); // A throw fails the test.
    await rejectsWith(pi.call("postal_list_agents", {}, ctx), "no socket for postal");
  });
}

const CALLS: { tool: string; type: string; params: Record<string, unknown> }[] = [
  { tool: "postal_list_agents", type: "list-agents", params: { all: true } },
  { tool: "postal_send", type: "send", params: { to: "peer", text: "hello", quiet: true } },
  { tool: "postal_reply", type: "reply", params: { delivery: "d-1", text: "yes" } },
  { tool: "postal_ack", type: "ack", params: { deliveries: ["d-1", "d-2"] } },
  { tool: "postal_status", type: "status", params: { message: "m-1" } },
];

for (const { tool, type, params } of CALLS) {
  void test(`${tool} sends its params as the fields of a request, and gives a text result`, async (t) => {
    const { broker, pi } = await setup(t);
    const ctx = begin(t, pi, "s-1");
    const { connection } = await connected(broker);
    const result = pi.call(tool, params, ctx);
    const request = await nextRequest(connection);
    assert.equal(request["type"], type);
    assert.deepEqual(Object.keys(request).sort(), ["id", "type", ...Object.keys(params)].sort());
    for (const [name, value] of Object.entries(params)) {
      assert.deepEqual(request[name], value);
    }
    const value = { answered: type };
    connection.answer(request, value);
    assert.deepEqual(await result, {
      content: [{ type: "text", text: JSON.stringify(value) }],
      details: {},
    });
  });
}

void test("a refusal by the broker rejects with an Error of its code and message", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  const result = pi.call("postal_send", { to: "peer", text: "hello" }, ctx);
  connection.refuse(await nextRequest(connection), "unknown-recipient");
  await rejectsWith(result, "unknown-recipient: the fake broker refuses");
});

void test("bad input rejects with an Error, and nothing is sent", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  await rejectsWith(pi.call("postal_send", { to: "peer" }, ctx), "bad input: missing field: text");
  await roundTrip(connection, pi, ctx);
});

void test("postal_self_identify sends the getSessionId of the ctx of its own call, not that of session_start", async (t) => {
  const { broker, pi } = await setup(t);
  begin(t, pi, "s-start");
  const { connection } = await connected(broker);
  for (const id of ["s-call-a", "s-call-b"]) {
    const result = pi.call("postal_self_identify", { role: "builder" }, sessionContext(id));
    const request = await nextRequest(connection);
    assert.equal(request["type"], "self-identify");
    assert.deepEqual(request["conversation"], { id });
    connection.answer(request, { applied: true });
    await result;
  }
});

void test("postal_self_identify with a stale ctx rejects, and nothing is sent", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  await rejectsWith(pi.call("postal_self_identify", { role: "builder" }, staleContext()), /stale/u);
  // The next message is this call's, so nothing went before it.
  await roundTrip(connection, pi, ctx);
});

void test("a tool call before any session_start rejects at once, for want of a session", async (t) => {
  const { broker, pi } = await setup(t);
  await rejectsWith(pi.call("postal_list_agents", {}, sessionContext("s-1")), /session/u);
  assert.equal(broker.accepted, 0);
});

void test("a tool call after session_shutdown rejects at once, and is not sent", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  pi.fire("session_shutdown", ctx);
  await rejectsWith(pi.call("postal_list_agents", {}, ctx), /session/u);
  await within(connection.ended, "the connection to end");
  assert.equal(connection.received, 2); // The hello and the report.
});

void test("two calls at once each get their own answer, also when the broker answers in the other order", async (t) => {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  const first = pi.call("postal_send", { to: "peer", text: "one" }, ctx);
  const second = pi.call("postal_send", { to: "peer", text: "two" }, ctx);
  const requests = [await nextRequest(connection), await nextRequest(connection)];
  for (const request of requests.reverse()) {
    connection.answer(request, { echo: request["text"] });
  }
  const text = async (call: ReturnType<FakePi["call"]>): Promise<string> =>
    (await within(call, "an answer")).content[0]?.text ?? "";
  assert.equal(await text(first), JSON.stringify({ echo: "one" }));
  assert.equal(await text(second), JSON.stringify({ echo: "two" }));
});
