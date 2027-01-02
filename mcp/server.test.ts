/** The MCP server over two streams, with the fake broker. */
import assert from "node:assert/strict";
import { PassThrough } from "node:stream";
import test, { type TestContext } from "node:test";
import type { Times, Waker } from "../client/connection.ts";
import { isJsonArray, isJsonObject } from "../client/protocol.ts";
import { TOOLS } from "../client/tools.ts";
import {
  Arrivals,
  FakeBroker,
  freeSocketPath,
  startBroker,
  within,
  type FakeConnection,
  type Message,
} from "../client/testing.ts";
import { serve, type McpHarness } from "./server.ts";

const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
/** A call fails after its answer time, so these times make a failing test short. */
const SHORT: Times = { retry: 5, answer: 300 };
/** With this, a call fails only when something else than its time limit ends it. */
const PATIENT: Times = { retry: 5, answer: 30_000 };

const key = (id: unknown): string => JSON.stringify(id);

const NEVER_WOKEN: Waker = {
  needs: "any",
  wake: () => Promise.reject(new Error("no wake belongs to this test")),
};

/** One server on two streams, as a harness sees it. */
class McpSession {
  readonly input = new PassThrough();
  readonly output = new PassThrough();
  readonly done: Promise<void>;
  /** Every line of the output, in order. */
  readonly lines: Message[] = [];
  /** Lines that are no JSON-RPC 2.0 object: every test expects none. */
  readonly strays: string[] = [];
  readonly #ordered = new Arrivals<Message>();
  readonly #byId = new Map<string, Arrivals<Message>>();
  readonly #early: Promise<never>;
  #expectEnd = false;
  #nextId = 1;

  constructor(
    harness: McpHarness,
    socketPath: string | undefined,
    times: Times,
    run: string | undefined,
    waker: Waker,
  ) {
    let rest = "";
    this.output.setEncoding("utf8").on("data", (part: string) => {
      const pieces = (rest + part).split("\n"); // Not readline: it splits at U+2028 too.
      rest = pieces.pop() ?? "";
      pieces.forEach((piece) => {
        this.#take(piece);
      });
    });
    this.output.on("error", () => undefined);
    const { input, output } = this;
    this.done = serve({ harness, waker, socketPath, run, input, output }, times);
    // A server that ends before its input does would leave every wait to its time limit.
    this.#early = new Promise<never>((_resolve, reject) => {
      this.done.then(() => {
        if (!this.#expectEnd) {
          reject(new Error("serve ended before its input or output did"));
        }
      }, reject);
    });
    this.#early.catch(() => undefined);
  }

  #arrivals(id: unknown): Arrivals<Message> {
    const found = this.#byId.get(key(id)) ?? new Arrivals<Message>();
    this.#byId.set(key(id), found);
    return found;
  }

  #take(line: string): void {
    let value: unknown;
    try {
      value = JSON.parse(line);
    } catch {
      value = undefined;
    }
    if (!isJsonObject(value) || value["jsonrpc"] !== "2.0") {
      this.strays.push(line);
      return;
    }
    this.lines.push(value);
    this.#ordered.put(value);
    this.#arrivals(value["id"]).put(value);
  }

  /** What `promise` gives, or a failure as soon as the server has ended early. */
  until<T>(promise: Promise<T>): Promise<T> {
    return Promise.race([promise, this.#early]);
  }

  /** The next line of the output, whatever it answers. */
  next(): Promise<Message> {
    return this.until(this.#ordered.next("a line of the output"));
  }

  answer(id: unknown): Promise<Message> {
    return this.until(this.#arrivals(id).next(`the answer to ${key(id)}`));
  }

  write(data: string | Uint8Array): Promise<void> {
    return new Promise((resolve) => {
      this.input.write(data, () => {
        resolve();
      });
    });
  }

  send(message: Message): Promise<void> {
    return this.write(`${JSON.stringify({ jsonrpc: "2.0", ...message })}\n`);
  }

  /** Sends a request and gives its ID, which is a number of its own unless given. */
  async request(method: string, params?: unknown, id: unknown = this.#nextId++): Promise<unknown> {
    await this.send({ id, method, ...(params === undefined ? {} : { params }) });
    return id;
  }

  async ask(method: string, params?: unknown): Promise<Message> {
    return this.answer(await this.request(method, params));
  }

  /** Sends a tools/call and gives the ID of its answer. */
  call(name: unknown, args?: unknown, meta?: unknown): Promise<unknown> {
    const params = {
      name,
      ...(args === undefined ? {} : { arguments: args }),
      ...(meta === undefined ? {} : { _meta: meta }),
    };
    return this.request("tools/call", params);
  }

  /** The text of a call that works, or with `isError` of one that fails the way a tool does: a result, no protocol error. */
  async text(isError: boolean, name: unknown, args?: unknown, meta?: unknown): Promise<string> {
    const answer = await this.answer(await this.call(name, args, meta));
    const result = resultText(answer);
    assert.equal(result.isError, isError ? true : undefined, result.text);
    return result.text;
  }

  ok(name: string, args?: unknown, meta?: unknown): Promise<string> {
    return this.text(false, name, args, meta);
  }

  fails(name: unknown, args?: unknown, meta?: unknown): Promise<string> {
    return this.text(true, name, args, meta);
  }

  /** Ends the server's input or output the way `end` says, and expects `serve` to end with it. */
  closeBy(end: (input: PassThrough, output: PassThrough) => void): void {
    this.#expectEnd = true;
    end(this.input, this.output);
  }

  async stop(): Promise<void> {
    if (!this.input.destroyed) {
      this.closeBy((input) => input.end());
    }
    await within(this.done, "the end of the server");
    assert.deepEqual(this.strays, []);
  }
}

function startSession(
  t: TestContext,
  {
    harness = "claude",
    socketPath,
    times = PATIENT,
    waker = NEVER_WOKEN,
  }: Partial<SessionOptions> = {},
  run: string | undefined = RUN,
): McpSession {
  const session = new McpSession(harness, socketPath, times, run, waker);
  t.after(() => session.stop());
  return session;
}

interface SessionOptions {
  harness: McpHarness;
  socketPath: string | undefined;
  times: Times;
  waker: Waker;
}

interface Connected {
  session: McpSession;
  broker: FakeBroker;
  connection: FakeConnection;
}

/** A server whose broker has accepted its hello. */
async function startConnected(
  t: TestContext,
  options: Partial<Omit<SessionOptions, "socketPath">> = {},
): Promise<Connected> {
  const broker = await startBroker(t);
  const session = startSession(t, { ...options, socketPath: broker.socketPath });
  const connection = await session.until(broker.connection());
  await session.until(connection.accept());
  return { session, broker, connection };
}

function resultOf(answer: Message): Message {
  assert.ok(!("error" in answer), JSON.stringify(answer));
  const { result } = answer;
  assert.ok(isJsonObject(result), JSON.stringify(answer));
  return result;
}

function resultText(answer: Message): { text: string; isError: unknown } {
  const result = resultOf(answer);
  const { content } = result;
  assert.ok(isJsonArray(content) && content.length === 1, JSON.stringify(answer));
  const [item] = content;
  assert.ok(isJsonObject(item) && item["type"] === "text", JSON.stringify(answer));
  const text = item["text"];
  assert.equal(typeof text, "string");
  assert.deepEqual(
    Object.keys(result).filter((name) => name !== "content" && name !== "isError"),
    [],
  );
  return { text: String(text), isError: result["isError"] };
}

/** Answers the request that arrives next, as the broker would, and gives it. */
async function answerNext(
  { session, connection }: Pick<Connected, "session" | "connection">,
  value: object = {},
): Promise<Message> {
  const request = await session.until(connection.message());
  connection.answer(request, value);
  return request;
}

/** A request without its type and ID: what the tool's input became. */
function fieldsOf(request: Message): Message {
  return Object.fromEntries(
    Object.entries(request).filter(([name]) => name !== "type" && name !== "id"),
  );
}

interface ToolCase {
  tool: string;
  input: Message;
  type: string;
  value: object;
  text: string;
}

/** Each tool with valid input, the request type it makes, and a broker's value for it. */
const SEVEN: readonly ToolCase[] = (
  [
    ["postal_list_agents", "list-agents", { all: true }, { agents: [] }],
    ["postal_self_identify", "self-identify", { role: "r" }, { applied: true }],
    ["postal_send", "send", { to: "a", text: "hi" }, { message: "m" }],
    ["postal_inbox", "inbox", {}, { deliveries: [] }],
    ["postal_reply", "reply", { delivery: "d", text: "t" }, { message: "m" }],
    ["postal_ack", "ack", { deliveries: ["d"] }, {}],
    ["postal_status", "status", { message: "m" }, { state: "x" }],
  ] as const
).map(([tool, type, input, value]) => ({
  tool,
  type,
  input,
  value,
  text: type === "inbox" ? "No mail is waiting." : JSON.stringify(value),
}));

const ID_KINDS: readonly unknown[] = [7, "abc", 0, ""];

/** An answer is exactly `jsonrpc`, the request's own `id` (type kept) and a `result`. */
function expectResultFor(answer: Message, id: unknown, result?: unknown): void {
  const { result: given, ...rest } = answer;
  assert.deepEqual(rest, { jsonrpc: "2.0", id });
  assert.ok(isJsonObject(given), JSON.stringify(answer));
  if (result !== undefined) {
    assert.deepEqual(given, result);
  }
}

void test("initialize, tools/list and ping answer before any broker is there", async (t) => {
  const down = await freeSocketPath(t);
  const silent = await startBroker(t); // Accepts the connection and never answers the hello.
  const listed = TOOLS.map(({ name, description, inputSchema }) => ({
    name,
    description,
    inputSchema,
  }));
  // No broker, no socket, and a hello without an answer.
  for (const socketPath of [down, undefined, silent.socketPath]) {
    const session = startSession(t, { socketPath });
    if (socketPath === silent.socketPath) {
      await session.until(silent.connection()); // Now the broker holds a connection and waits.
    }
    for (const id of ID_KINDS) {
      expectResultFor(await session.answer(await session.request("initialize", {}, id)), id);
      expectResultFor(
        await session.answer(await session.request("tools/list", undefined, id)),
        id,
        { tools: listed },
      );
      expectResultFor(await session.answer(await session.request("ping", undefined, id)), id, {});
    }
  }
});

void test("initialize answers with the version it was given, or 2025-06-18", async (t) => {
  const session = startSession(t, { socketPath: undefined });
  const cases: [unknown, string][] = [
    [{ protocolVersion: "2024-11-05" }, "2024-11-05"],
    [{ protocolVersion: "2099-01-01" }, "2099-01-01"],
    [{}, "2025-06-18"],
    [undefined, "2025-06-18"],
    [{ protocolVersion: 5 }, "2025-06-18"],
    [{ protocolVersion: null }, "2025-06-18"],
  ];
  for (const [params, version] of cases) {
    const result = resultOf(await session.ask("initialize", params));
    assert.equal(result["protocolVersion"], version);
    assert.deepEqual(result["capabilities"], { tools: {} });
    const { serverInfo } = result;
    assert.ok(isJsonObject(serverInfo) && serverInfo["name"] === "postal");
    assert.equal(typeof serverInfo["version"], "string");
  }
});

void test("a bad line gets a JSON-RPC error, and the server goes on", async (t) => {
  const session = startSession(t, { socketPath: undefined });
  const full = (value: object): string => JSON.stringify({ jsonrpc: "2.0", ...value });
  const cases: [string, number][] = [
    ["this is no JSON", -32700],
    ['{"jsonrpc":', -32700],
    ["[1]", -32600],
    ["[]", -32600],
    ["7", -32600],
    ["null", -32600],
    ['"ping"', -32600],
    [full({ id: null, method: "ping" }), -32600],
    [full({ id: {}, method: "ping" }), -32600],
    [full({ id: true, method: "ping" }), -32600],
    [full({ id: 1, method: 5 }), -32600],
    [full({ id: 1, method: null }), -32600],
    [full({ method: {} }), -32600],
  ];
  for (const [line, code] of cases) {
    await session.write(`${line}\n`);
    const { error, ...rest } = await session.next();
    assert.deepEqual(rest, { jsonrpc: "2.0", id: null }, line);
    assert.ok(isJsonObject(error) && error["code"] === code, line);
    const id = await session.request("ping");
    expectResultFor(await session.next(), id, {});
  }
});

void test("an unknown method with an id is -32601 with that id", async (t) => {
  const session = startSession(t, { socketPath: undefined });
  for (const method of ["no/such", "", "constructor", "toString", "__proto__", "hasOwnProperty"]) {
    for (const id of ID_KINDS) {
      const { error, ...rest } = await session.answer(await session.request(method, undefined, id));
      assert.deepEqual(rest, { jsonrpc: "2.0", id }, method);
      assert.ok(isJsonObject(error) && error["code"] === -32601, method);
    }
  }
});

void test("a notification, or an answer to us, gets no answer", async (t) => {
  const { session, connection } = await startConnected(t);
  const quiet: Message[] = [
    { method: "notifications/initialized" },
    { method: "ping" },
    { method: "initialize", params: {} },
    { method: "tools/list" },
    { method: "tools/call", params: { name: "postal_inbox" } },
    { method: "tools/call", params: { name: "postal_nope" } },
    { method: "tools/call" },
    { method: "constructor" },
    { method: "no/such" },
    { id: 3, result: {} },
    { id: "x", error: { code: -32601, message: "no" } },
  ];
  for (const message of quiet) {
    await session.send(message);
  }
  const id = await session.request("ping");
  expectResultFor(await session.next(), id, {}); // The first line of the output.
  assert.equal(session.lines.length, 1);
  assert.equal(connection.received, 1); // The hello.
});

void test("tools/call sends the tool's request, with its arguments as fields", async (t) => {
  const connected = await startConnected(t);
  const { session, connection } = connected;
  for (const { tool, input, type, value, text } of SEVEN) {
    const id = await session.call(tool, input);
    const request = await answerNext(connected, value);
    assert.equal(request["type"], type);
    assert.equal(typeof request["id"], "string");
    const claim = type === "self-identify" ? { conversation: { current: true } } : {};
    assert.deepEqual(fieldsOf(request), { ...input, ...claim });
    assert.deepEqual(await session.answer(id), {
      jsonrpc: "2.0",
      id,
      result: { content: [{ type: "text", text }] },
    });
  }
  // The arguments may be missing where nothing is required.
  for (const tool of ["postal_list_agents", "postal_inbox", "postal_self_identify"]) {
    const reply = session.ok(tool);
    await answerNext(connected, { deliveries: [] });
    assert.ok((await reply).length > 0);
  }
  assert.equal(connection.received, 1 + SEVEN.length + 3);
});

void test("tools/call passes awkward text unchanged, however the input is cut", async (t) => {
  const connected = await startConnected(t);
  const { session } = connected;
  const text = 'a\u2028b\u2029c\rd\ne "q" \\ \u{1F600} \u00e9 z';
  const line = Buffer.from(
    `${JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "postal_send", arguments: { to: "a", text } } })}\n`,
  );
  const inMiddleOfEmoji = line.indexOf(Buffer.from("\u{1F600}")) + 2;
  const cuts: [string, Buffer[]][] = [
    ["whole", [line]],
    ["cut in an emoji", [line.subarray(0, inMiddleOfEmoji), line.subarray(inMiddleOfEmoji)]],
    ["byte by byte", Array.from(line, (_octet, at) => line.subarray(at, at + 1))],
  ];
  for (const [what, parts] of cuts) {
    session.lines.length = 0;
    for (const part of parts) {
      await session.write(part);
    }
    const request = await answerNext(connected);
    assert.equal(request["text"], text, what);
    assert.equal((await session.answer(1))["id"], 1);
  }
  // Two requests in one part.
  const second = Buffer.from(line.toString().replace('"id":1', '"id":2'));
  await session.write(Buffer.concat([line, second]));
  for (const id of [1, 2]) {
    assert.equal((await answerNext(connected))["text"], text);
    assert.equal((await session.answer(id))["id"], id);
  }
});

void test("an inbox answer with U+2028 is one line, unchanged", async (t) => {
  const connected = await startConnected(t);
  const text = "first\u2028second\u2029third";
  const delivery = {
    kind: "message",
    delivery: "d1",
    message: "m1",
    from: "f",
    from_name: "n",
    from_confinement: "jail",
    sent_at: "now",
    follows: null,
    text,
  };
  const reply = connected.session.ok("postal_inbox");
  await answerNext(connected, { deliveries: [delivery], more: false });
  const body = await reply;
  assert.ok(body.includes(`--- begin message d1 ---\n${text}\n--- end message d1 ---`));
  assert.equal(connected.session.lines.length, 1);
});

void test("a failure is a result with isError, never a JSON-RPC error", async (t) => {
  const connected = await startConnected(t);
  const { session } = connected;

  const refused = session.fails("postal_send", { to: "a", text: "b" });
  connected.connection.refuse(
    await session.until(connected.connection.message()),
    "no-such-launch",
  );
  assert.equal(await refused, "no-such-launch: the fake broker refuses");

  const bad: [string, unknown][] = [
    ["a missing field", {}],
    ["an unknown field", { to: "a", text: "b", extra: 1 }],
    ["a bad type", { to: 5, text: "b" }],
    ["arguments that are no object", "x"],
    ["null arguments", null],
    ["an array", []],
  ];
  for (const [what, args] of bad) {
    assert.match(await session.fails("postal_send", args), /^bad input/, what);
  }
  for (const name of ["postal_nope", "constructor", "toString", "__proto__", ""]) {
    assert.ok((await session.fails(name)).includes(name), name);
  }
  for (const name of [undefined, 5, null, {}, ["postal_inbox"]]) {
    assert.ok((await session.fails(name)).length > 0, JSON.stringify(name));
  }
  const noParams = resultText(await session.ask("tools/call"));
  assert.equal(noParams.isError, true);
  for (const params of [null, 5, "x", []]) {
    assert.equal(resultText(await session.ask("tools/call", params)).isError, true);
  }
  assert.equal(connected.connection.received, 2); // The hello and the one refused.
});

void test("a claude call claims the current conversation, with or without _meta", async (t) => {
  const connected = await startConnected(t);
  for (const meta of [undefined, {}, { threadId: "thread-1" }]) {
    const reply = connected.session.ok("postal_self_identify", { summary: "s" }, meta);
    const request = await answerNext(connected);
    assert.deepEqual(request["conversation"], { current: true });
    assert.equal(request["summary"], "s");
    assert.ok(!("_meta" in request));
    await reply;
  }
});

void test("a codex call claims the thread ID of its own _meta", async (t) => {
  const connected = await startConnected(t, { harness: "codex" });
  for (const id of ["thread-1", "thread-2", "thread-1", "\u{1F600} é".repeat(30)]) {
    const reply = connected.session.ok(
      "postal_self_identify",
      { role: "r" },
      { threadId: id, other: 1 },
    );
    const request = await answerNext(connected);
    assert.deepEqual(request["conversation"], { id });
    assert.deepEqual(fieldsOf(request), { role: "r", conversation: { id } });
    await reply;
  }
});

void test("a codex call without a usable thread ID fails and sends nothing", async (t) => {
  const connected = await startConnected(t, { harness: "codex" });
  const { session } = connected;
  const metas: [string, unknown][] = [
    ["no _meta", undefined],
    ["_meta null", null],
    ["_meta that is no object", "thread-x"],
    ["_meta without threadId", {}],
    ["an empty threadId", { threadId: "" }],
    ["a threadId that is a number", { threadId: 5 }],
    ["a threadId that is null", { threadId: null }],
    ["a threadId of 201 characters", { threadId: "x".repeat(201) }],
    ["a threadId with a control character", { threadId: "a\nb" }],
    ["only a sessionId", { sessionId: "thread-x" }],
  ];
  for (const [what, meta] of metas) {
    const earlier = session.ok("postal_self_identify", {}, { threadId: "earlier" });
    assert.deepEqual((await answerNext(connected))["conversation"], { id: "earlier" });
    await earlier;
    assert.ok((await session.fails("postal_self_identify", {}, meta)).includes("thread ID"), what);
    // Had the failed call sent something, it would arrive before this one.
    const later = session.ok("postal_self_identify", {}, { threadId: "later" });
    assert.deepEqual((await answerNext(connected))["conversation"], { id: "later" }, what);
    await later;
  }
});

void test("the six other tools need no thread ID from codex", async (t) => {
  const connected = await startConnected(t, { harness: "codex" });
  for (const { tool, input, type, value, text } of SEVEN.filter(
    ({ tool }) => tool !== "postal_self_identify",
  )) {
    const reply = connected.session.ok(tool, input);
    const request = await answerNext(connected, value);
    assert.equal(request["type"], type);
    assert.deepEqual(fieldsOf(request), input);
    assert.equal(await reply, text);
  }
});

void test("without a socket, or a blank one, every tool fails at once", async (t) => {
  for (const socketPath of [undefined, "", "  "]) {
    const session = startSession(t, { socketPath, times: PATIENT });
    for (const { tool, input } of SEVEN) {
      assert.equal(await session.fails(tool, input), "no socket for postal");
    }
  }
  const codex = startSession(t, { harness: "codex", socketPath: "", times: PATIENT });
  assert.match(await codex.fails("postal_inbox"), /codex resume <thread-id>/);
  const noRun = startSession(t, { socketPath: await freeSocketPath(t) }, "");
  assert.equal(await noRun.fails("postal_inbox"), "postal: POSTAL_RUN is missing; no messaging");
});

void test("a broker that is down gives not-sent after the wait", async (t) => {
  const session = startSession(t, { socketPath: await freeSocketPath(t), times: SHORT });
  const text = await session.fails("postal_send", { to: "a", text: "b" });
  assert.ok(text.startsWith("not-sent"), text);
  assert.deepEqual((await session.ask("ping"))["result"], {}); // Still serving.
});

void test("a broker that starts during the wait gets the call", async (t) => {
  const socketPath = await freeSocketPath(t);
  const session = startSession(t, { socketPath, times: { retry: 5, answer: 5000 } });
  const reply = session.ok("postal_send", { to: "a", text: "late" });
  const broker = new FakeBroker(socketPath);
  t.after(() => broker.stop());
  await broker.start();
  const connection = await session.until(broker.connection());
  await session.until(connection.accept());
  const request = await answerNext({ session, connection }, { message: "m" });
  assert.equal(request["text"], "late");
  assert.equal(await reply, '{"message":"m"}');
});

void test("a restart of the broker during a call gives one answer, from the same request", async (t) => {
  const first = await startBroker(t);
  const session = startSession(t, {
    socketPath: first.socketPath,
    times: { retry: 5, answer: 5000 },
  });
  const connection = await session.until(first.connection());
  await session.until(connection.accept());
  const id = await session.call("postal_send", { to: "a", text: "again" });
  const request = await session.until(connection.message());
  await first.stop();

  const second = new FakeBroker(first.socketPath);
  t.after(() => second.stop());
  await second.start();
  const again = await session.until(second.connection());
  await session.until(again.accept());
  const repeated = await session.until(again.message());
  assert.deepEqual(repeated, request); // The same ID, the same content.
  again.answer(repeated, { message: "m" });
  assert.equal(resultText(await session.answer(id)).text, '{"message":"m"}');
  await session.ask("ping");
  assert.equal(session.lines.filter((line) => line["id"] === id).length, 1);
});

void test("the hello says what the waker needs, and the waker gets each wake's conversation", async (t) => {
  for (const needs of ["any", "conversation"] as const) {
    const wakes: unknown[] = [];
    const wake: Waker["wake"] = (conversation) => {
      wakes.push(conversation);
      return Promise.resolve({ outcome: "requested" });
    };
    const broker = await startBroker(t);
    const session = startSession(t, { socketPath: broker.socketPath, waker: { needs, wake } });
    const connection = await session.until(broker.connection());
    assert.equal((await session.until(connection.accept()))["wake"], needs);
    connection.send({ type: "wake", id: RUN, conversation: "thread 1" });
    const outcome = await session.until(connection.message());
    assert.deepEqual(outcome, { type: "result", id: RUN, value: { outcome: "requested" } });
    assert.deepEqual(wakes, ["thread 1"]);
  }
});

void test("a wake that has not ended delays no answer, and not the server's end", async (t) => {
  const wakes = new Arrivals<string | undefined>();
  const wake: Waker["wake"] = (conversation) => {
    wakes.put(conversation);
    return new Promise(() => undefined);
  };
  const { session, connection } = await startConnected(t, { waker: { needs: "any", wake } });
  connection.send({ type: "wake", id: RUN });
  assert.equal(await session.until(wakes.next("the wake")), undefined);
  resultOf(await session.ask("initialize"));
  const listed = session.ok("postal_list_agents");
  assert.equal((await answerNext({ session, connection }))["type"], "list-agents");
  await listed;
  session.closeBy((input) => input.end());
  await within(session.done, "the end of serve");
});

void test("a call whose answer is lost, with no connection again, gives no-answer", async (t) => {
  const { session, broker, connection } = await startConnected(t, { times: SHORT });
  const failed = session.fails("postal_send", { to: "a", text: "b" });
  await session.until(connection.message());
  await broker.stop();
  const text = await failed;
  assert.ok(text.startsWith("no-answer"), text);
});

void test("calls do not wait for each other, and may be answered in any order", async (t) => {
  const connected = await startConnected(t);
  const { session, connection } = connected;
  const slow = await session.call("postal_send", { to: "a", text: "slow" });
  const slowRequest = await session.until(connection.message());
  assert.deepEqual((await session.ask("ping"))["result"], {});
  const quick = await session.call("postal_list_agents", {});
  const quickRequest = await session.until(connection.message());
  connection.answer(quickRequest, { agents: [] });
  assert.equal(resultText(await session.answer(quick)).text, '{"agents":[]}');
  assert.deepEqual((await session.ask("ping"))["result"], {});
  connection.answer(slowRequest, { message: "m" });
  assert.equal(resultText(await session.answer(slow)).text, '{"message":"m"}');
});

void test("a tools/call line of more than 1 MiB gives a too-long isError, and the server goes on", async (t) => {
  const { session, connection } = await startConnected(t);
  const text = await session.fails("postal_send", { to: "a", text: "x".repeat(2 ** 20 + 1000) });
  assert.ok(text.startsWith("too-long"), text);
  assert.deepEqual((await session.ask("ping"))["result"], {});
  assert.equal(connection.received, 1);
});

void test("the end of the input ends the server and its connection", async (t) => {
  const { session, connection } = await startConnected(t);
  session.closeBy((input) => input.end());
  await within(session.done, "the end of serve");
  await within(connection.ended, "the end of the connection");
});

void test("the end of the input ends the server while a call waits for a broker that is down", async (t) => {
  const session = startSession(t, { socketPath: await freeSocketPath(t), times: PATIENT });
  await session.call("postal_send", { to: "a", text: "b" });
  await session.ask("ping"); // The call has been read.
  session.closeBy((input) => input.end());
  await within(session.done, "the end of serve");
});

void test("a failed output ends the server and its connection", async (t) => {
  const { session, connection } = await startConnected(t);
  session.closeBy((_input, output) => output.destroy(new Error("EPIPE")));
  await within(session.done, "the end of serve");
  await within(connection.ended, "the end of the connection");
});

void test("a destroyed input ends the server and its connection, without a rejection", async (t) => {
  const { session, connection } = await startConnected(t);
  session.closeBy((input) => input.destroy(new Error("the input broke")));
  await within(session.done, "the end of serve");
  await within(connection.ended, "the end of the connection");
});
