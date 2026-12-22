import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test, { type TestContext } from "node:test";
import type { Times } from "../../client/connection.ts";
import { HINT, notice } from "../../client/notice-text.ts";
import { isJsonObject } from "../../client/protocol.ts";
import type { StopTiming } from "../../client/stop-attempt.ts";
import { TOOLS } from "../../client/tools.ts";
import {
  FakeBroker,
  freeSocketPath,
  sleep,
  startBroker,
  within,
  type FakeConnection,
  type Message,
} from "../../client/testing.ts";
import postal, {
  type PiApi,
  type PiContext,
  type PiHandlers,
  type PiMessage,
  type PiTool,
} from "./postal.ts";

const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

/** A request fails here only when something else than its time limit ends it. */
const PATIENT: Times = { retry: 5, answer: 60_000 };
/** For the tests of the limit itself. */
const SHORT: Times = { retry: 5, answer: 300 };

/** The part of pi that the extension uses: it records what the extension registers, and fires events as pi does. */
class FakePi implements PiApi {
  readonly tools: PiTool[] = [];
  readonly sent: { message: PiMessage; options: Parameters<PiApi["sendMessage"]>[1] }[] = [];
  /** What `sendMessage` throws. */
  failure: Error | undefined;
  readonly #handlers: { [E in keyof PiHandlers]: PiHandlers[E][] } = {
    session_start: [],
    session_shutdown: [],
    before_agent_start: [],
    context: [],
    agent_before_settle: [],
    agent_settled: [],
  };

  registerTool(tool: PiTool): void {
    this.tools.push(tool);
  }

  on<E extends keyof PiHandlers>(event: E, handler: PiHandlers[E]): void {
    this.#handlers[event].push(handler);
  }

  sendMessage(message: PiMessage, options: { triggerTurn: true; deliverAs: "followUp" }): void {
    this.sent.push({ message, options });
    if (this.failure !== undefined) {
      throw this.failure;
    }
  }

  fire(event: "session_start" | "session_shutdown", ctx: PiContext, payload: object = {}): void {
    for (const handler of this.#handlers[event]) {
      handler(payload, ctx);
    }
  }

  /** Gives what `before_agent_start` adds to the turn. */
  async startTurn(ctx: PiContext): Promise<{ message: PiMessage } | undefined> {
    const [handler] = this.#handlers.before_agent_start;
    assert.ok(handler !== undefined, "no before_agent_start handler");
    return handler({}, ctx);
  }

  /** What `agent_before_settle` gives for the entries pi proposes. */
  async beforeSettle(
    ctx: PiContext,
    entries: readonly object[] = [],
  ): ReturnType<PiHandlers["agent_before_settle"]> {
    const [handler] = this.#handlers.agent_before_settle;
    assert.ok(handler !== undefined, "no agent_before_settle handler");
    return handler({ entries }, ctx);
  }

  async settled(ctx: PiContext, aborted: boolean): Promise<void> {
    const [handler] = this.#handlers.agent_settled;
    assert.ok(handler !== undefined, "no agent_settled handler");
    await handler({ aborted }, ctx);
  }

  /** A request to the model with these messages. */
  context(messages: readonly unknown[]): void {
    // Unknown, so that a promise, for which pi would wait, is seen.
    const handler: ((...args: Parameters<PiHandlers["context"]>) => unknown) | undefined =
      this.#handlers.context[0];
    assert.ok(handler !== undefined, "no context handler");
    assert.equal(handler({ messages }, sessionContext("s-1")), undefined);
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

/** Quick, so that a pending stop attempt costs little. */
const STOP: StopTiming = { interval: 5, deadline: 500 };

function load(times: Times = PATIENT): FakePi {
  const pi = new FakePi();
  postal(pi, times, STOP);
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

/** A session that is connected and has reported its conversation, `s-1`. */
interface Session {
  broker: FakeBroker;
  pi: FakePi;
  ctx: PiContext;
  connection: FakeConnection;
}

async function openSession(t: TestContext): Promise<Session> {
  const { broker, pi } = await setup(t);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  return { broker, pi, ctx, connection };
}

/** A turn that has been reported, and not answered yet. */
interface Turn {
  report: Message;
  turn: string;
  added: ReturnType<FakePi["startTurn"]>;
}

async function startTurn({ pi, ctx, connection }: Session, own = ctx): Promise<Turn> {
  const added = pi.startTurn(own);
  const report = await nextRequest(connection);
  const { id, turn } = report;
  assert.ok(typeof turn === "string");
  assert.match(turn, UUID);
  const conversation = own.sessionManager.getSessionId();
  assert.deepEqual(report, { type: "report-turn", id, conversation, turn });
  return { report, turn, added };
}

function noticeOf(turn: string, count: number): PiMessage {
  return { customType: "postal", content: notice(count), display: true, details: { turn } };
}

/** Starts a turn while these deliveries wait, and gives the notice that is added to it. */
async function noticedTurn(session: Session, ...deliveries: string[]): Promise<PiMessage> {
  const { report, turn, added } = await startTurn(session);
  session.connection.answer(report, { pending: deliveries.length, deliveries });
  const message = noticeOf(turn, deliveries.length);
  assert.deepEqual(await within(added, "the notice"), { message });
  return message;
}

/** Proves that nothing was sent since the last message that the test has read. */
async function nothingSent({ pi, ctx, connection }: Session): Promise<void> {
  await roundTrip(connection, pi, ctx);
}

async function noticeReport({ connection }: Session, ...deliveries: string[]): Promise<Message> {
  const report = await nextRequest(connection);
  assert.deepEqual(report, { type: "report-notice", id: report["id"], deliveries });
  return report;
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

void test("the hello has the run of POSTAL_RUN, the adapter role, and wake any", async (t) => {
  const { broker, pi } = await setup(t);
  begin(t, pi, "s-1");
  const { hello } = await connected(broker);
  assert.equal(hello["run"], RUN);
  assert.equal(hello["role"], "adapter");
  assert.equal(hello["wake"], "any");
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

const WAKES: { name: string; wake: object; failure?: string; value: object }[] = [
  { name: "a wake", wake: {}, value: { outcome: "requested" } },
  {
    name: "a wake that names a conversation",
    wake: { conversation: "s-1" },
    value: { outcome: "requested" },
  },
  {
    name: "a wake for which sendMessage throws",
    wake: {},
    failure: "stale",
    value: { outcome: "no-effect", reason: "sendMessage failed: stale" },
  },
];

for (const { name, wake, failure, value } of WAKES) {
  void test(`${name} gives the hint to sendMessage once, and its outcome to the broker`, async (t) => {
    const { pi, connection } = await openSession(t);
    pi.failure = failure === undefined ? undefined : new Error(failure);
    const id = randomUUID();
    connection.send({ type: "wake", id, ...wake });
    assert.deepEqual(await connection.message(), { type: "result", id, value });
    assert.deepEqual(pi.sent, [
      {
        message: { customType: "postal", content: HINT, display: true },
        options: { triggerTurn: true, deliverAs: "followUp" },
      },
    ]);
  });
}

void test("before_agent_start reports a new turn each time, with the session ID of its own ctx", async (t) => {
  const session = await openSession(t);
  const turns = new Set<string>();
  for (const id of ["s-1", "s-turn", "s-turn"]) {
    const { report, turn, added } = await startTurn(session, sessionContext(id));
    turns.add(turn);
    session.connection.answer(report, { pending: 0, deliveries: [] });
    assert.equal(await within(added, "the turn"), undefined);
  }
  assert.equal(turns.size, 3);
});

void test("before_agent_start adds the notice, with the turn in its details, for all the mail that waits", async (t) => {
  const session = await openSession(t);
  const { report, turn, added } = await startTurn(session);
  session.connection.answer(report, { pending: 101, deliveries: ["d-1", "d-2"] });
  assert.deepEqual(await within(added, "the notice"), { message: noticeOf(turn, 101) });
});

void test("a turn gets no notice without mail, after a refusal, and for an answer that breaks the protocol", async (t) => {
  const session = await openSession(t);
  const answers = [
    { pending: 0, deliveries: [] },
    {},
    { pending: "1", deliveries: ["d-1"] },
    undefined, // A refusal.
  ];
  for (const answer of answers) {
    const { report, added } = await startTurn(session);
    if (answer === undefined) {
      session.connection.refuse(report, "old-run");
    } else {
      session.connection.answer(report, answer);
    }
    assert.equal(await within(added, "the turn"), undefined);
  }
});

const NO_CONVERSATION: [string, PiContext][] = [
  ["a stale ctx", staleContext()],
  ["an empty session ID", sessionContext("")],
  ["a session ID of 201 characters", sessionContext("a".repeat(201))],
  ["a session ID with a control character", sessionContext("a\nb")],
];

void test("a turn whose ctx gives no conversation starts without a notice, and nothing is sent", async (t) => {
  const session = await openSession(t);
  for (const [name, ctx] of NO_CONVERSATION) {
    assert.equal(await within(session.pi.startTurn(ctx), name), undefined, name);
  }
  await nothingSent(session);
});

void test("a turn before session_start and one after session_shutdown start without a notice", async (t) => {
  const { broker, pi } = await setup(t);
  assert.equal(await within(pi.startTurn(sessionContext("s-1")), "a turn before"), undefined);
  assert.equal(broker.accepted, 0);
  const ctx = begin(t, pi, "s-1");
  const { connection } = await connected(broker);
  pi.fire("session_shutdown", ctx);
  assert.equal(await within(pi.startTurn(ctx), "a turn after"), undefined);
  await within(connection.ended, "the connection to end");
  assert.equal(connection.received, 2); // The hello and the report.
});

void test("without a socket a turn starts at once, without a notice", async (t) => {
  useEnvironment(t, undefined);
  const pi = load();
  const began = performance.now();
  assert.equal(await within(pi.startTurn(begin(t, pi, "s-1")), "the turn"), undefined);
  assert.ok(performance.now() - began < 900);
});

void test("without an answer to report-turn the turn starts after 1 s, and a late answer changes nothing", async (t) => {
  const session = await openSession(t);
  const began = performance.now();
  const { report, turn, added } = await startTurn(session);
  assert.equal(await within(added, "the turn"), undefined);
  assert.ok(performance.now() - began >= 900, "it waited for an answer");
  session.connection.answer(report, { pending: 1, deliveries: ["d-1"] });
  await nothingSent(session);
  session.pi.context([noticeOf(turn, 1)]);
  await nothingSent(session);
});

void test("a broker that comes back gets the conversation, and not the turn that started without it", async (t) => {
  const broker = new FakeBroker(await freeSocketPath(t));
  t.after(() => broker.stop());
  useEnvironment(t, broker.socketPath);
  const pi = load();
  const ctx = begin(t, pi, "s-1");
  assert.equal(await within(pi.startTurn(ctx), "the turn"), undefined);
  await broker.start();
  const { connection, report } = await connected(broker);
  assert.equal(report["type"], "report-conversation");
  assert.equal(report["conversation"], "s-1");
  await roundTrip(connection, pi, ctx);
});

void test("context sends report-notice once, for the deliveries of the turn's answer, when the notice is there", async (t) => {
  const session = await openSession(t);
  const message = await noticedTurn(session, "d-1", "d-2");
  const prompt = { role: "user", content: "hello" };
  session.pi.context([prompt]); // Another extension took it out, for this request.
  await nothingSent(session);
  session.pi.context([prompt, message]);
  session.pi.context([prompt, message]);
  session.connection.answer(await noticeReport(session, "d-1", "d-2"));
  session.pi.context([prompt, message]);
  await nothingSent(session);
});

void test("context knows the notice by its turn: the same words elsewhere do not count", async (t) => {
  const session = await openSession(t);
  const earlier = await noticedTurn(session, "d-1");
  session.pi.context([earlier]);
  session.connection.answer(await noticeReport(session, "d-1"));

  const current = await noticedTurn(session, "d-2");
  assert.equal(current.content, earlier.content);
  const { content, details } = current;
  const others = [
    earlier,
    { customType: "postal", content, display: true },
    { customType: "postal", content, display: true, details: null },
    { customType: "another", content, display: true, details },
    { role: "user", content },
    content,
    null,
  ];
  for (const other of others) {
    session.pi.context([other]);
  }
  await nothingSent(session);
  session.pi.context([...others, current]);
  await noticeReport(session, "d-2");
});

void test("a notice that never got into a request is not reported in a later turn", async (t) => {
  const session = await openSession(t);
  const lost = await noticedTurn(session, "d-1");
  const { report, added } = await startTurn(session);
  session.pi.context([lost]); // While the next turn waits for its answer.
  session.connection.answer(report, { pending: 0, deliveries: [] });
  assert.equal(await within(added, "a turn without mail"), undefined);
  session.pi.context([lost]);
  await nothingSent(session);
  const later = await noticedTurn(session, "d-2");
  session.pi.context([lost, later]);
  await noticeReport(session, "d-2");
});

void test("a report-notice that fails is not sent again, and its failure is not unhandled", async (t) => {
  const session = await openSession(t);
  const refused = await noticedTurn(session, "d-1");
  session.pi.context([refused]);
  session.connection.refuse(await noticeReport(session, "d-1"), "old-run");
  session.pi.context([refused]);
  await nothingSent(session);

  session.pi.context([await noticedTurn(session, "d-2")]);
  await noticeReport(session, "d-2");
  await sleep(1100); // Its limit is 1 s.
  await session.broker.stop();
  await session.broker.start();
  const connection = await session.broker.connection();
  await connection.accept();
  await nothingSent({ ...session, connection });
});

const WORDS = "postal: you hold the turn";
const HOLD = { hold: true, pending: false, words: WORDS };
const ALLOW = { hold: false, pending: false };

/** Settles once, answers the stop-check with `answer`, and gives what pi gets and the attempt ID. */
async function settleOnce(
  session: Session,
  answer: object,
  entries: readonly object[] = [],
): Promise<{ result: Awaited<ReturnType<FakePi["beforeSettle"]>>; attempt: string }> {
  const settling = session.pi.beforeSettle(session.ctx, entries);
  const check = await nextRequest(session.connection);
  assert.equal(check["type"], "stop-check");
  assert.ok(typeof check["attempt"] === "string");
  assert.match(check["attempt"], UUID);
  session.connection.answer(check, answer);
  return { result: await within(settling, "the settle"), attempt: check["attempt"] };
}

void test("agent_before_settle blocks with continue and the words as an entry after pi's own", async (t) => {
  const session = await openSession(t);
  const own = { type: "custom", customType: "other", data: {} };
  const { result } = await settleOnce(session, HOLD, [own]);
  assert.deepEqual(result, {
    entries: [own, { type: "custom_message", customType: "postal", content: WORDS, display: true }],
    continue: true,
  });
});

void test("agent_before_settle: each continuation that settles again is a new attempt ID", async (t) => {
  const session = await openSession(t);
  const first = await settleOnce(session, HOLD);
  const second = await settleOnce(session, HOLD);
  assert.ok(first.result?.continue && second.result?.continue);
  assert.notEqual(first.attempt, second.attempt);
});

void test("agent_before_settle allows pi to settle when the broker does not hold the turn", async (t) => {
  const session = await openSession(t);
  assert.equal((await settleOnce(session, ALLOW)).result, undefined);
});

void test("agent_before_settle lets pi settle when the broker answers with an error", async (t) => {
  const session = await openSession(t);
  const settling = session.pi.beforeSettle(session.ctx);
  session.connection.refuse(await nextRequest(session.connection), "old-run");
  assert.equal(await within(settling, "the settle"), undefined);
});

void test("agent_before_settle with an aborted signal runs no stop attempt", async (t) => {
  const session = await openSession(t);
  const aborted: PiContext = { ...session.ctx, signal: { aborted: true } };
  assert.equal(await session.pi.beforeSettle(aborted), undefined);
  await nothingSent(session);
});

void test("agent_before_settle without a session runs no stop attempt", async () => {
  assert.equal(await load().beforeSettle(sessionContext("s-1")), undefined);
});

void test("agent_settled aborted sends report-interrupt with the turn that before_agent_start reported", async (t) => {
  const session = await openSession(t);
  const { report, turn } = await startTurn(session);
  session.connection.answer(report, { pending: 0, deliveries: [] });
  const settled = session.pi.settled(session.ctx, true);
  const interrupt = await nextRequest(session.connection);
  assert.deepEqual(interrupt, { type: "report-interrupt", id: interrupt["id"], turn });
  session.connection.answer(interrupt, { rally: "3f9a21c0", state: "paused" });
  await within(settled, "the report");
});

void test("agent_settled aborted still reports the turn after the notice was seen (RV-042 F-18)", async (t) => {
  const session = await openSession(t);
  const message = await noticedTurn(session, "d-1");
  const { details } = message;
  assert.ok(isJsonObject(details));
  const turn = details["turn"];
  assert.ok(typeof turn === "string");
  session.pi.context([message]); // `context` clears `unseen`.
  await noticeReport(session, "d-1");
  const settled = session.pi.settled(session.ctx, true);
  const interrupt = await nextRequest(session.connection);
  assert.deepEqual(interrupt, { type: "report-interrupt", id: interrupt["id"], turn });
  session.connection.answer(interrupt, { state: "paused" });
  await within(settled, "the report");
});

void test("agent_settled not aborted sends nothing", async (t) => {
  const session = await openSession(t);
  const { report } = await startTurn(session);
  session.connection.answer(report, { pending: 0, deliveries: [] });
  await session.pi.settled(session.ctx, false);
  await nothingSent(session);
});
