import assert from "node:assert/strict";
import test from "node:test";
import type { Times } from "../client/connection.ts";
import { isJsonObject } from "../client/protocol.ts";
import {
  type Child,
  type FakeBroker,
  type FakeConnection,
  type Message,
  sleep,
  spawnNode,
  within,
} from "../client/testing.ts";
import {
  type FakeTailOutput,
  type PostalResult,
  runPostal,
  startRuntime,
  tailOutput,
} from "./testing.ts";

/** Short, so a test that waits on a failure does not wait long. */
const SHORT: Times = { retry: 50, answer: 1500 };

const HUMAN = "human";
const POSTAL14 = "postal.14@1707990-1797296500";
const POSTAL1 = "postal.1@1707000-1797000000";

const NOW = new Date("2026-12-22T10:30:00.000Z");
const now = (): Date => NOW;
const GAP = "2026-12-22T10:30:00Z gap connection lost; events may be missing";

function withoutId(request: Message): Message {
  const fields: Message = {};
  for (const [key, value] of Object.entries(request)) {
    if (key !== "id") {
      fields[key] = value;
    }
  }
  return fields;
}

function checkHumanHello(hello: Message): void {
  assert.deepEqual(withoutId(hello), { type: "hello", version: 1, role: HUMAN });
}

function messageEvent(number: number, overrides: Message = {}): Message {
  const hex = number.toString(16).padStart(8, "0");
  const text = `Event ${String(number)}.`;
  return {
    type: "event",
    event: "message",
    at: `2026-12-22T10:20:${String(number).padStart(2, "0")}.000Z`,
    message: `${hex}-1111-4111-8111-111111111111`,
    delivery: `${hex}-2222-4222-8222-222222222222`,
    from: POSTAL14,
    from_project: "postal",
    to: HUMAN,
    to_project: null,
    follows: null,
    reply_to: null,
    quiet: false,
    wake: "waiting",
    bytes: text.length,
    text,
    ...overrides,
  };
}

function textOf(value: unknown): string {
  if (typeof value === "string") {
    return value;
  }
  if (typeof value === "number" || typeof value === "boolean") {
    return String(value);
  }
  return "";
}

/** The spec's line for a message event with plain fields. */
function messageLine(event: Message): string {
  const at = new Date(textOf(event["at"])).toISOString().slice(0, 19);
  const plain = (value: unknown): string => {
    const text = textOf(value);
    return text === "" ? "-" : text;
  };
  const short = (value: unknown): string => plain(value).slice(0, 8);
  const party = (value: unknown): string => {
    const text = plain(value);
    if (text === HUMAN) {
      return HUMAN;
    }
    const atIndex = text.indexOf("@");
    return atIndex === -1 ? text : text.slice(0, atIndex);
  };
  return [
    `${at}Z`,
    "message",
    `m:${short(event["message"])}`,
    `d:${short(event["delivery"])}`,
    party(event["from"]),
    plain(event["from_project"]),
    "->",
    party(event["to"]),
    plain(event["to_project"]),
    `wake=${plain(event["wake"])}`,
    plain(event["text"]),
  ].join(" ");
}

function gapCount(tail: FakeTailOutput): number {
  return tail.text.split("\n").filter((line) => line === GAP).length;
}

/** A connection, or an error that names the exit when postal stopped before connecting. */
async function connectionBeforeExit(
  human: FakeBroker,
  running: Promise<PostalResult>,
): Promise<FakeConnection> {
  const exited = running.then((result): never => {
    throw new Error(`postal exited with ${String(result.code)}: ${result.stderr.trim()}`);
  });
  void exited.catch(() => undefined);
  return Promise.race([human.connection(), exited]);
}

async function acceptTailHello(
  human: FakeBroker,
  running: Promise<PostalResult>,
): Promise<FakeConnection> {
  const connection = await connectionBeforeExit(human, running);
  const hello = await connection.message();
  checkHumanHello(hello);
  connection.answer(hello);
  return connection;
}

async function acceptFirstTail(
  human: FakeBroker,
  running: Promise<PostalResult>,
  expected: Message,
): Promise<{ connection: FakeConnection; request: Message }> {
  const connection = await acceptTailHello(human, running);
  const request = await connection.message();
  assert.deepEqual(withoutId(request), expected);
  return { connection, request };
}

void test("tail asks history on the first connection, gaps once and resubscribes without it after a loss", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(["tail", "--history", "5"], runtime, SHORT, now, tail);

  const first = await acceptFirstTail(human, running, {
    type: "tail",
    history: 5,
    full: false,
  });
  first.connection.end();

  assert.equal(await tail.line(), GAP);

  const second = await acceptFirstTail(human, running, { type: "tail", full: false });
  assert.ok(!("history" in second.request), "later requests carry no history key");
  assert.equal(human.accepted, 2);
  assert.equal(gapCount(tail), 1);

  tail.stop();
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(gapCount(tail), 1);
});

void test("tail prints history then live events from one read, gaps once and resubscribes without history", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(["tail", "--history", "5"], runtime, SHORT, now, tail);

  const first = await acceptFirstTail(human, running, {
    type: "tail",
    history: 5,
    full: false,
  });
  const history = messageEvent(1, {
    at: "2026-12-22T10:20:00.000Z",
    message: "11111111-1111-4111-8111-111111111111",
    delivery: "22222222-2222-4222-8222-222222222222",
    from: POSTAL14,
    from_project: "postal",
    to: HUMAN,
    to_project: null,
    wake: "waiting",
    text: "History.",
  });
  const live = messageEvent(2, {
    at: "2026-12-22T10:20:01.000Z",
    message: "33333333-3333-4333-8333-333333333333",
    delivery: "44444444-4444-4444-8444-444444444444",
    from: HUMAN,
    from_project: null,
    to: POSTAL14,
    to_project: "postal",
    wake: "quiet",
    text: "Live.",
  });
  const answer = {
    type: "result",
    id: first.request["id"],
    value: { events: [history], more: false },
  };
  first.connection.sendText(`${JSON.stringify(answer)}\n${JSON.stringify(live)}\n`);

  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:00Z message m:11111111 d:22222222 postal.14 postal -> human - wake=waiting History.",
  );
  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:01Z message m:33333333 d:44444444 human - -> postal.14 postal wake=quiet Live.",
  );

  first.connection.end();
  assert.equal(await tail.line(), GAP);

  const second = await acceptFirstTail(human, running, { type: "tail", full: false });
  assert.ok(!("history" in second.request), "later requests carry no history key");
  assert.equal(human.accepted, 2);
  assert.equal(gapCount(tail), 1);

  tail.stop();
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(gapCount(tail), 1);
});

void test("tail --project A shows A's mail to human and the human's acks of it, each once, from history and live", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(
    ["tail", "--project", "alpha", "--history", "10"],
    runtime,
    SHORT,
    now,
    tail,
  );
  const first = await acceptFirstTail(human, running, {
    type: "tail",
    history: 10,
    full: false,
  });
  const ackEvent = (
    at: string,
    from: string,
    fromProject: string,
    message: string,
    delivery: string,
  ): Message => ({
    type: "event",
    event: "ack",
    at,
    delivery,
    message,
    from,
    from_project: fromProject,
    to: HUMAN,
    to_project: null,
    retired: null,
    retired_project: null,
  });

  const historyAlpha = messageEvent(1, {
    at: "2026-12-22T10:20:00.000Z",
    message: "a1000001-1111-4111-8111-111111111111",
    delivery: "a1000002-2222-4222-8222-222222222222",
    from: "a1@1-1",
    from_project: "alpha",
    to: HUMAN,
    to_project: null,
    wake: "waiting",
    text: "Alpha history.",
  });
  const historyBeta = messageEvent(2, {
    at: "2026-12-22T10:20:00.000Z",
    message: "b1000001-1111-4111-8111-111111111111",
    delivery: "b1000002-2222-4222-8222-222222222222",
    from: "b1@2-2",
    from_project: "beta",
    to: HUMAN,
    to_project: null,
    wake: "waiting",
    text: "Beta history.",
  });
  const historyAlphaAck = ackEvent(
    "2026-12-22T10:20:01.000Z",
    "a1@1-1",
    "alpha",
    "a1000001-1111-4111-8111-111111111111",
    "a1000002-2222-4222-8222-222222222222",
  );
  const historyBetaAck = ackEvent(
    "2026-12-22T10:20:01.000Z",
    "b1@2-2",
    "beta",
    "b1000001-1111-4111-8111-111111111111",
    "b1000002-2222-4222-8222-222222222222",
  );
  first.connection.answer(first.request, {
    events: [historyAlpha, historyBeta, historyBetaAck, historyAlphaAck],
    more: false,
  });

  const liveAlpha = messageEvent(3, {
    at: "2026-12-22T10:20:10.000Z",
    message: "c1000001-1111-4111-8111-111111111111",
    delivery: "c1000002-2222-4222-8222-222222222222",
    from: "a1@1-1",
    from_project: "alpha",
    to: HUMAN,
    to_project: null,
    wake: "waiting",
    text: "Alpha live.",
  });
  const liveBeta = messageEvent(4, {
    at: "2026-12-22T10:20:10.000Z",
    message: "d1000001-1111-4111-8111-111111111111",
    delivery: "d1000002-2222-4222-8222-222222222222",
    from: "b1@2-2",
    from_project: "beta",
    to: HUMAN,
    to_project: null,
    wake: "waiting",
    text: "Beta live.",
  });
  const liveAlphaAck = ackEvent(
    "2026-12-22T10:20:11.000Z",
    "a1@1-1",
    "alpha",
    "c1000001-1111-4111-8111-111111111111",
    "c1000002-2222-4222-8222-222222222222",
  );
  const liveBetaAck = ackEvent(
    "2026-12-22T10:20:11.000Z",
    "b1@2-2",
    "beta",
    "d1000001-1111-4111-8111-111111111111",
    "d1000002-2222-4222-8222-222222222222",
  );
  first.connection.sendText(
    [liveAlpha, liveBeta, liveBetaAck, liveAlphaAck]
      .map((event) => `${JSON.stringify(event)}\n`)
      .join(""),
  );

  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:00Z message m:a1000001 d:a1000002 a1 alpha -> human - wake=waiting Alpha history.",
  );
  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:01Z ack m:a1000001 d:a1000002 a1 alpha -> human -",
  );
  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:10Z message m:c1000001 d:c1000002 a1 alpha -> human - wake=waiting Alpha live.",
  );
  assert.equal(
    await tail.line(),
    "2026-12-22T10:20:11Z ack m:c1000001 d:c1000002 a1 alpha -> human -",
  );

  assert.equal(tail.text.trimEnd().split("\n").length, 4);
  assert.equal(tail.text.includes("beta"), false);
  tail.stop();
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
});

void test("a failed connect before the broker starts prints no gap", async (t) => {
  const { runtime, human } = await startRuntime(t);
  await human.stop();
  const tail = tailOutput(t);
  const running = runPostal(["tail"], runtime, SHORT, now, tail);

  await sleep(120);
  assert.equal(tail.text, "");
  assert.equal(human.accepted, 0);

  await human.start();
  const { connection, request } = await acceptFirstTail(human, running, {
    type: "tail",
    full: false,
  });
  const live = messageEvent(1);
  connection.answer(request, { events: [], more: false });
  connection.send(live);
  assert.equal(await tail.line(), messageLine(live));
  assert.equal(tail.text.includes("gap"), false);
  assert.equal(human.accepted, 1);

  tail.stop();
  const result = await running;
  assert.equal(result.code, 0);
});

void test("tail --json prints the raw filtered events and one gap object even when a filter matches nothing", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const firstTail = tailOutput(t);
  const running = runPostal(
    ["tail", "--json", "--from", "postal.1", "--history", "5"],
    runtime,
    SHORT,
    now,
    firstTail,
  );
  const first = await acceptFirstTail(human, running, {
    type: "tail",
    history: 5,
    full: false,
  });
  const filtered = messageEvent(1, { from: POSTAL14, from_project: "postal", text: "Not mine." });
  const matching = messageEvent(2, { from: POSTAL1, from_project: "postal", text: "Mine." });
  first.connection.answer(first.request, { events: [filtered, matching], more: false });
  const liveFiltered = messageEvent(3, {
    from: POSTAL14,
    from_project: "postal",
    text: "Live, not mine.",
  });
  first.connection.send(liveFiltered);

  assert.deepEqual(JSON.parse(await firstTail.line()), matching);
  first.connection.end();
  const gapLine = await firstTail.line();
  firstTail.stop();
  assert.deepEqual(JSON.parse(gapLine), {
    type: "gap",
    at: NOW.toISOString(),
    reason: "connection lost",
  });
  const firstLines = firstTail.text.trimEnd().split("\n");
  assert.equal(firstLines.length, 2);
  for (const line of firstLines) {
    assert.doesNotThrow(() => JSON.parse(line), line);
  }
  const firstResult = await running;
  assert.equal(firstResult.code, 0);

  const secondTail = tailOutput(t);
  const runningNothing = runPostal(
    ["tail", "--json", "--from", "nobody"],
    runtime,
    SHORT,
    now,
    secondTail,
  );
  const second = await acceptFirstTail(human, runningNothing, { type: "tail", full: false });
  second.connection.answer(second.request, {
    events: [messageEvent(4, { from: POSTAL14, from_project: "postal" })],
    more: false,
  });
  second.connection.send(messageEvent(5, { from: POSTAL14, from_project: "postal" }));
  second.connection.end();
  const onlyGap = await secondTail.line();
  secondTail.stop();
  assert.deepEqual(JSON.parse(onlyGap), {
    type: "gap",
    at: NOW.toISOString(),
    reason: "connection lost",
  });
  assert.equal(secondTail.text.trimEnd().split("\n").length, 1);
  const nothingResult = await runningNothing;
  assert.equal(nothingResult.code, 0);
});

void test("an error answer to tail exits 1 without retry and usage errors exit 2 without connecting", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(["tail"], runtime, SHORT, now, tail);
  const { connection, request } = await acceptFirstTail(human, running, {
    type: "tail",
    full: false,
  });
  connection.refuse(request, "wrong-socket");
  const result = await running;
  assert.equal(result.code, 1);
  assert.equal(result.stdout, "");
  assert.equal(result.stderr, "postal: wrong-socket: the fake broker refuses\n");
  assert.equal(human.accepted, 1);

  const before = human.accepted;
  const badArgs: readonly (readonly string[])[] = [
    ["tail", "extra"],
    ["tail", "--unknown"],
    ["tail", "--history", "x"],
    ["tail", "--history", "-1"],
    ["tail", "--history", "501"],
  ];
  for (const argv of badArgs) {
    const usage = await runPostal(argv, runtime, SHORT, now, tailOutput(t));
    assert.equal(usage.code, 2, argv.join(" "));
    assert.ok(usage.stderr.startsWith("postal: usage:"), `${argv.join(" ")}: ${usage.stderr}`);
    assert.equal(usage.stdout, "");
  }
  assert.equal(human.accepted, before);
});

void test("tail pauses while stdout is blocked and drains the rest in order", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  tail.block();
  const running = runPostal(["tail"], runtime, SHORT, now, tail);
  const first = await acceptFirstTail(human, running, { type: "tail", full: false });
  first.connection.answer(first.request, { events: [], more: false });

  const events = [1, 2, 3, 4, 5].map((number) =>
    messageEvent(number, {
      from: HUMAN,
      from_project: null,
      to: POSTAL14,
      to_project: "postal",
      wake: "quiet",
    }),
  );
  const firstEvent = events[0];
  assert.ok(firstEvent !== undefined);
  first.connection.send(firstEvent);
  assert.equal(await tail.line(), messageLine(firstEvent));

  first.connection.sendText(
    events
      .slice(1)
      .map((event) => `${JSON.stringify(event)}\n`)
      .join(""),
  );
  await sleep(120);
  assert.equal(tail.text.trimEnd().split("\n").length, 1);

  tail.drain();
  for (let index = 1; index < events.length; index += 1) {
    const event = events[index];
    assert.ok(event !== undefined);
    assert.equal(await tail.line(), messageLine(event));
  }
  assert.equal(tail.text.trimEnd().split("\n").length, events.length);

  tail.stop();
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
});

const EVENT_BYTES = 16 * 1024;
const EVENT_SUPPLY = 1024;

function spawnedWrapper(argv: readonly string[]): string {
  return `import { main } from "../cli/postal.ts";
// Linux makes a pipe stdout blocking, so write() never returns false and a reader that never pauses would
// pass. Non-blocking, as on macOS, the test's memory bound tells a pausing tail from one that keeps reading.
(process.stdout as unknown as { _handle?: { setBlocking?: (on: boolean) => void } })._handle?.setBlocking?.(false);
process.exitCode = await main(${JSON.stringify(argv)}, process.env, undefined, { retry: 50, answer: 1500 });`;
}

function beforeChildExit<T>(child: Child, promise: Promise<T>): Promise<T> {
  const exited = child.ended.then((result): never => {
    throw new Error(`postal exited with ${String(result.code)}: ${result.output.trim()}`);
  });
  void exited.catch(() => undefined);
  return Promise.race([promise, exited]);
}

async function acceptSpawnedTail(
  child: Child,
  human: FakeBroker,
  expected: Message,
): Promise<{ connection: FakeConnection; request: Message }> {
  const connection = await beforeChildExit(child, human.connection());
  const hello = await beforeChildExit(child, connection.message());
  checkHumanHello(hello);
  connection.answer(hello);
  const request = await beforeChildExit(child, connection.message());
  assert.deepEqual(withoutId(request), expected);
  return { connection, request };
}

function isGapLine(line: string): boolean {
  return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z gap connection lost; events may be missing$/.test(
    line,
  );
}

function numberedEvent(number: number): Message {
  const prefix = `Event ${String(number)} `;
  const text = prefix + "x".repeat(EVENT_BYTES - prefix.length);
  const at = new Date(Date.UTC(2026, 11, 22, 10, 0, 0) + number * 1000).toISOString();
  return messageEvent(number, { at, text, bytes: EVENT_BYTES });
}

function* eventSupply(count: number): Generator<string, void, unknown> {
  for (let number = 1; number <= count; number += 1) {
    yield JSON.stringify(numberedEvent(number));
  }
}

void test("spawned: tail --full bounds memory while stdout is withheld, drains in order and exits 0 on EPIPE", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const child = spawnNode(
    t,
    ["--input-type=module-typescript", "--eval", spawnedWrapper(["tail", "--full"])],
    { environment: { POSTAL_RUNTIME_DIR: runtime }, limit: 10_000, withheld: true },
  );
  const first = await acceptSpawnedTail(child, human, { type: "tail", full: true });
  first.connection.answer(first.request, { events: [], more: false });

  assert.equal(
    await first.connection.publish(eventSupply(EVENT_SUPPLY), { unreadLimit: 1024 * 1024 }),
    "bound",
  );

  child.drain();
  let printed = 0;
  for (;;) {
    const line = await beforeChildExit(child, child.line());
    if (isGapLine(line)) {
      break;
    }
    printed += 1;
    assert.equal(line, messageLine(numberedEvent(printed)));
  }
  assert.ok(printed >= 1, `wrote ${String(printed)} events before the gap`);

  const second = await acceptSpawnedTail(child, human, { type: "tail", full: true });
  assert.ok(!("history" in second.request), "later requests carry no history key");
  second.connection.answer(second.request, { events: [], more: false });
  const after = [numberedEvent(5001), numberedEvent(5002)];
  for (const event of after) {
    second.connection.send(event);
  }
  for (const event of after) {
    assert.equal(await beforeChildExit(child, child.line()), messageLine(event));
  }
  assert.equal(child.lines.count, child.lines.taken);

  child.closeStdout();
  await sleep(20);
  second.connection.send(numberedEvent(5003));
  const result = await within(child.ended, "the spawned tail to exit");
  assert.equal(result.code, 0);
  assert.equal(result.output, "");
});

void test("spawned: tail survives a broker restart with one gap and exits 0 on SIGINT", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const child = spawnNode(
    t,
    ["--input-type=module-typescript", "--eval", spawnedWrapper(["tail", "--history", "5"])],
    { environment: { POSTAL_RUNTIME_DIR: runtime }, limit: 10_000 },
  );
  const first = await acceptSpawnedTail(child, human, { type: "tail", history: 5, full: false });
  const history = [messageEvent(1), messageEvent(2)];
  first.connection.answer(first.request, { events: history, more: false });
  for (const event of history) {
    assert.equal(await beforeChildExit(child, child.line()), messageLine(event));
  }

  await human.stop();
  const gap = await beforeChildExit(child, child.line());
  assert.ok(isGapLine(gap), gap);

  await human.start();
  const second = await acceptSpawnedTail(child, human, { type: "tail", full: false });
  assert.ok(!("history" in second.request), "later requests carry no history key");
  assert.equal(human.accepted, 2);
  second.connection.answer(second.request, { events: [], more: false });
  const live = messageEvent(3);
  second.connection.send(live);
  assert.equal(await beforeChildExit(child, child.line()), messageLine(live));
  assert.equal(child.lines.count, child.lines.taken);

  child.signal("SIGINT");
  const result = await within(child.ended, "the spawned tail to stop");
  assert.equal(result.code, 0);
  assert.equal(result.output, "");
  assert.equal(child.lines.count, child.lines.taken);
});

const RALLY = "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813";
const POSTAL15_A = "postal.15@1707990-1797296500";
const POSTAL17_B = "postal.17@1707990-1797296510";

function party(launch: string): Message {
  return { launch, name: launch.slice(0, launch.indexOf("@")) };
}

function rallyEvent(event: string, at: string, overrides: Message = {}): Message {
  return {
    type: "event",
    event,
    at,
    rally: RALLY,
    project: "postal",
    referee: "doctrine-rv",
    reference: "RV-042",
    parties: [party(POSTAL15_A), party(POSTAL17_B)],
    ...overrides,
  };
}

function turnPassed(at: string, overrides: Message = {}): Message {
  return rallyEvent("turn-passed", at, {
    from: POSTAL15_A,
    to: POSTAL17_B,
    round: 5,
    limit: 20,
    ...overrides,
  });
}

function noticeEvent(kind: string, number: number, text: string): Message {
  return messageEvent(number, {
    event: kind,
    at: `2026-12-22T10:21:0${String(number)}.000Z`,
    from: undefined,
    from_project: undefined,
    follows: undefined,
    reply_to: undefined,
    quiet: undefined,
    rally: RALLY,
    to: POSTAL17_B,
    to_project: "postal",
    text,
  });
}

// Over the streaming stub, history and live frames, then the client stopped (RV-045 F-13).
void test("tail prints turn-notice, rally-notice and a directional turn-passed event from history and live frames", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(["tail", "--history", "5"], runtime, SHORT, now, tail);
  const first = await acceptFirstTail(human, running, { type: "tail", history: 5, full: false });
  first.connection.answer(first.request, {
    events: [
      rallyEvent("rally-opened", "2026-12-22T10:20:00.000Z"),
      noticeEvent("turn-notice", 1, "Your turn."),
    ],
    more: false,
  });
  first.connection.send(turnPassed("2026-12-22T10:21:05.000Z"));
  first.connection.send(noticeEvent("rally-notice", 2, "The rally ended."));
  first.connection.send(
    rallyEvent("referee-faulted", "2026-12-22T10:21:06.000Z", { code: "start-failed" }),
  );
  first.connection.send(
    rallyEvent("rally-ended", "2026-12-22T10:21:07.000Z", {
      reason: "limit",
      referee: null,
      reference: null,
    }),
  );

  const lines: string[] = [];
  for (let count = 0; count < 6; count += 1) {
    lines.push(await tail.line());
  }
  tail.stop();
  assert.equal((await running).code, 0);
  assert.deepEqual(lines, [
    "2026-12-22T10:20:00Z rally-opened 3f9a21c0 postal doctrine-rv RV-042 postal.15 postal.17",
    "2026-12-22T10:21:01Z turn-notice m:00000001 d:00000001 postal -> postal.17 postal rally 3f9a21c0 wake=waiting Your turn.",
    "2026-12-22T10:21:05Z turn-passed 3f9a21c0 postal doctrine-rv RV-042 postal.15 -> postal.17 round 5/20",
    "2026-12-22T10:21:02Z rally-notice m:00000002 d:00000002 postal -> postal.17 postal rally 3f9a21c0 wake=waiting The rally ended.",
    "2026-12-22T10:21:06Z referee-faulted 3f9a21c0 postal doctrine-rv RV-042 postal.15 postal.17 start-failed",
    "2026-12-22T10:21:07Z rally-ended 3f9a21c0 postal - - postal.15 postal.17 limit",
  ]);
});

void test("tail --json prints the notice kinds and the rally events as the broker sends them", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(["tail", "--json", "--history", "5"], runtime, SHORT, now, tail);
  const first = await acceptFirstTail(human, running, { type: "tail", history: 5, full: false });
  const history = [
    noticeEvent("turn-notice", 1, "Your turn."),
    rallyEvent("rally-opened", "2026-12-22T10:20:00.000Z"),
  ];
  const live = [turnPassed("2026-12-22T10:21:05.000Z"), noticeEvent("rally-notice", 2, "Over.")];
  first.connection.answer(first.request, { events: history, more: false });
  for (const event of live) {
    first.connection.send(event);
  }
  const printed: unknown[] = [];
  for (let count = 0; count < 4; count += 1) {
    printed.push(JSON.parse(await tail.line()));
  }
  tail.stop();
  assert.equal((await running).code, 0);
  assert.deepEqual(printed, JSON.parse(JSON.stringify([...history, ...live])));
});

/** The event and rally of each event that `tail ARGS` prints from a history answer, in order. */
async function printedBy(
  t: Parameters<typeof startRuntime>[0],
  args: string[],
  events: Message[],
): Promise<string[]> {
  const { runtime, human } = await startRuntime(t);
  const tail = tailOutput(t);
  const running = runPostal(
    ["tail", "--json", "--history", "9", ...args],
    runtime,
    SHORT,
    now,
    tail,
  );
  const first = await acceptFirstTail(human, running, { type: "tail", history: 9, full: false });
  first.connection.answer(first.request, { events, more: false });
  first.connection.end();
  const printed: string[] = [];
  for (let line = await tail.line(); !line.includes('"gap"'); line = await tail.line()) {
    const event: unknown = JSON.parse(line);
    assert.ok(isJsonObject(event), line);
    printed.push(`${textOf(event["event"])} ${textOf(event["rally"])}`);
  }
  tail.stop();
  await running;
  return printed;
}

const POSTAL15_E = "postal.15@2000000-1800000000";
const PASSED = turnPassed("2026-12-22T10:21:01.000Z");
const STALLED = rallyEvent("rally-stalled", "2026-12-22T10:21:02.000Z");
const NOTICE_TO_17 = noticeEvent("turn-notice", 3, "Your turn.");
const BETA = rallyEvent("rally-stalled", "2026-12-22T10:21:04.000Z", {
  rally: "beta-rally",
  project: "beta",
  parties: [party("beta.1@3-3"), party("beta.2@4-4")],
});
const REUSED = rallyEvent("rally-paused", "2026-12-22T10:21:05.000Z", {
  rally: "reused-rally",
  parties: [party(POSTAL15_E), party("postal.18@5-5")],
});
const ALL = [PASSED, STALLED, NOTICE_TO_17, BETA, REUSED];
const P = `turn-passed ${RALLY}`;
const S = `rally-stalled ${RALLY}`;
const N = `turn-notice ${textOf(NOTICE_TO_17["rally"])}`;

void test("tail filters rally events: --from and --to, --project, a reused name (RV-042 F-27)", async (t) => {
  const cases: [string[], string[]][] = [
    [[], [P, S, N, "rally-stalled beta-rally", "rally-paused reused-rally"]],
    // turn-passed is directional; every other rally event matches when either party does.
    [
      ["--from", "postal.15"],
      [P, S, "rally-paused reused-rally"],
    ],
    [
      ["--to", "postal.15"],
      [S, "rally-paused reused-rally"],
    ],
    [["--from", "postal.17"], [S]],
    [
      ["--to", "postal.17"],
      [P, S, N],
    ],
    [
      ["--from", "postal.15", "--to", "postal.17"],
      [P, S],
    ],
    // A notice has no sender.
    [["--from", "postal.17", "--project", "postal"], [S]],
    [
      ["--project", "postal"],
      [P, S, N, "rally-paused reused-rally"],
    ],
    [["--project", "beta"], ["rally-stalled beta-rally"]],
    // A reused name matches every launch of it; a full launch ID only that launch.
    [["--from", POSTAL15_E], ["rally-paused reused-rally"]],
    [["--to", POSTAL15_A], [S]],
  ];
  for (const [args, expected] of cases) {
    assert.deepEqual(await printedBy(t, args, ALL), expected, args.join(" "));
  }
});
