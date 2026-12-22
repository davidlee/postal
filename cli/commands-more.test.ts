import assert from "node:assert/strict";
import test from "node:test";
import type { Times } from "../client/connection.ts";
import { type FakeBroker, type FakeConnection, type Message, sleep } from "../client/testing.ts";
import { acceptHello, type PostalResult, runPostal, serveOne, startRuntime } from "./testing.ts";

/** Short, so a test that waits on a failure does not wait long. */
const SHORT: Times = { retry: 20, answer: 1500 };

function withoutId(request: Message): Message {
  const fields: Message = {};
  for (const [key, value] of Object.entries(request)) {
    if (key !== "id") {
      fields[key] = value;
    }
  }
  return fields;
}

function capValue(overrides: object = {}): object {
  return {
    launch: "postal.14@1707990-1797296500",
    cap: 10,
    source: "override",
    sends: 2,
    turn: true,
    ...overrides,
  };
}

const HUMAN = "human";
const POSTAL14 = "postal.14@1707990-1797296500";
const RETIRED13 = "postal.13@1707000-1797000000";

void test("thread with no name lists human's entries and checks the bare request", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const follows = "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40";
  const entries = [
    {
      kind: "message",
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
      sent_at: "2026-12-22T10:15:02.123Z",
      from: HUMAN,
      from_project: null,
      from_retired: false,
      to: POSTAL14,
      to_project: "postal",
      to_retired: false,
      state: "pending",
      follows,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 32,
      text: "Sections 1-3 reviewed at rev 28.",
    },
    {
      kind: "message",
      message: "9d4b2f68-1e7a-4c03-85b9-a0f6c3e1d724",
      delivery: "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35",
      sent_at: "2026-12-22T10:16:00.000Z",
      from: POSTAL14,
      from_project: "postal",
      from_retired: false,
      to: HUMAN,
      to_project: null,
      to_retired: false,
      state: "acknowledged",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 5,
      text: "Done.",
    },
    {
      kind: "message",
      message: "1a2b3c4d-1111-4111-8111-111111111111",
      delivery: "2b3c4d5e-2222-4222-8222-222222222222",
      sent_at: "2026-12-22T10:17:00.000Z",
      from: RETIRED13,
      from_project: "postal",
      from_retired: true,
      to: HUMAN,
      to_project: null,
      to_retired: false,
      state: "acknowledged",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 9,
      text: "Old mail.",
    },
    {
      kind: "stranded-notice",
      message: "3c4d5e6f-3333-4333-8333-333333333333",
      delivery: "4d5e6f70-4444-4444-8444-444444444444",
      sent_at: "2026-12-22T10:18:00.000Z",
      from: null,
      from_project: null,
      from_retired: null,
      to: HUMAN,
      to_project: null,
      to_retired: false,
      state: "stranded",
      follows: null,
      about: follows,
      retired: RETIRED13,
      retired_project: "postal",
      bytes: 0,
      text: null,
    },
  ];
  const running = runPostal(["thread"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "thread" });
    },
    { address: "human", entries, more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    [
      "2026-12-22T10:15:02Z m:e2d94c18 d:b7a1f0e2 human -> postal.14 postal pending re m:5a1c7e93 Sections 1-3 reviewed at rev 28.",
      "2026-12-22T10:16:00Z m:9d4b2f68 d:0e5f3a9c postal.14 -> human postal acknowledged - Done.",
      "2026-12-22T10:17:00Z m:1a2b3c4d d:2b3c4d5e postal.13@1707000-1797000000 -> human postal acknowledged - Old mail.",
      "2026-12-22T10:18:00Z m:3c4d5e6f d:4d5e6f70 postal -> human postal.13@1707000-1797000000 postal stranded about m:5a1c7e93",
    ].join("\n") + "\n",
  );
});

void test("thread NAME --limit 5 --full shows the other party's project and the whole text", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const longText = "x".repeat(300);
  const entries = [
    {
      kind: "message",
      message: "a1b2c3d4-1111-4111-8111-111111111111",
      delivery: "b2c3d4e5-2222-4222-8222-222222222222",
      sent_at: "2026-12-22T11:00:00.000Z",
      from: POSTAL14,
      from_project: "postal",
      from_retired: false,
      to: "other@1-2",
      to_project: "beta",
      to_retired: false,
      state: "pending",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 300,
      text: longText,
    },
    {
      kind: "message",
      message: "c3d4e5f6-3333-4333-8333-333333333333",
      delivery: "d4e5f607-4444-4444-8444-444444444444",
      sent_at: "2026-12-22T11:01:00.000Z",
      from: "other@1-2",
      from_project: "beta",
      from_retired: false,
      to: POSTAL14,
      to_project: "postal",
      to_retired: false,
      state: "acknowledged",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 9,
      text: "beta back",
    },
  ];
  const running = runPostal(["thread", "postal.14", "--limit", "5", "--full"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "thread",
        address: "postal.14",
        limit: 5,
        full: true,
      });
    },
    { address: "postal.14", entries, more: true },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "postal: more entries than shown\n");
  assert.equal(
    result.stdout,
    [
      `2026-12-22T11:00:00Z m:a1b2c3d4 d:b2c3d4e5 postal.14 -> other beta pending - ${longText}`,
      "2026-12-22T11:01:00Z m:c3d4e5f6 d:d4e5f607 other -> postal.14 beta acknowledged - beta back",
    ].join("\n") + "\n",
  );
});

void test("thread rejects a bad limit and extra positionals without connecting", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const badLimit = await runPostal(["thread", "--limit", "x"], runtime, SHORT);
  assert.equal(badLimit.code, 2);
  assert.ok(badLimit.stderr.startsWith("postal: usage:"), badLimit.stderr);
  assert.equal(badLimit.stdout, "");

  const twoNames = await runPostal(["thread", "a", "b"], runtime, SHORT);
  assert.equal(twoNames.code, 2);
  assert.ok(twoNames.stderr.startsWith("postal: usage:"), twoNames.stderr);
  assert.equal(twoNames.stdout, "");
  assert.equal(human.accepted, 0);
});

void test("queues without a name prints ages from the clock and escapes projects", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const now = (): Date => new Date("2026-12-22T10:10:41.123Z");
  const queues = [
    {
      address: POSTAL14,
      project: "postal",
      count: 2,
      oldest_at: "2026-12-22T10:10:00.123Z",
      wake: "waiting",
    },
    {
      address: "human",
      project: "postal",
      count: 1,
      oldest_at: "2026-12-22T10:07:29.123Z",
      wake: "quiet",
    },
    {
      address: "worker@1707900-1797296400",
      project: "critical reviewer A",
      count: 4,
      oldest_at: "2026-12-22T10:10:41.123Z",
      wake: "quiet",
    },
  ];
  const running = runPostal(["queues"], runtime, SHORT, now);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "queues" });
    },
    { queues, deliveries: [], stranded: 0, strandings: [], more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    [
      "postal postal.14 2 41s waiting",
      "postal human 1 3m12s quiet",
      "critical\\sreviewer\\sA worker 4 0s quiet",
      "stranded 0",
    ].join("\n") + "\n",
  );
});

void test("queues NAME --project --stranded prints deliveries, strandings, then the count", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const deliveries = [
    {
      kind: "message",
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
      sent_at: "2026-12-22T10:10:00.123Z",
      from: "worker@1707900-1797296400",
      from_project: "beta",
      from_retired: false,
      to: POSTAL14,
      to_project: "postal",
      to_retired: false,
      state: "pending",
      follows: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
      about: null,
      retired: null,
      retired_project: null,
      bytes: 14,
      text: "Please review.",
      wake: "waiting",
    },
  ];
  const strandings = [
    {
      kind: "message",
      message: "9d4b2f68-1e7a-4c03-85b9-a0f6c3e1d724",
      delivery: "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35",
      sent_at: "2026-12-22T10:20:00.123Z",
      from: POSTAL14,
      from_project: "postal",
      from_retired: false,
      to: "old@1707000-1797000000",
      to_project: "old",
      to_retired: true,
      state: "stranded",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 9,
      text: "lost mail",
    },
  ];
  const running = runPostal(
    ["queues", "postal.14", "--project", "postal", "--stranded"],
    runtime,
    SHORT,
  );
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "queues",
        name: "postal.14",
        project: "postal",
        stranded: true,
      });
    },
    { queues: [], deliveries, stranded: 1, strandings, more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    [
      "2026-12-22T10:10:00Z m:e2d94c18 d:b7a1f0e2 worker -> postal.14 beta pending re m:5a1c7e93 wake=waiting Please review.",
      "2026-12-22T10:20:00Z m:9d4b2f68 d:0e5f3a9c postal.14 -> old@1707000-1797000000 old lost mail",
      "stranded 1",
    ].join("\n") + "\n",
  );
});

void test("cap uses the admin broker and reports turn certainty and writes", async (t) => {
  const { runtime, human, admin } = await startRuntime(t);
  const running = runPostal(["cap", "postal.14"], runtime, SHORT);
  const { connection } = await acceptHello(admin, (hello) => {
    assert.deepEqual(withoutId(hello), { type: "hello", version: 1, role: "admin" });
  });
  const request = await connection.message();
  assert.deepEqual(withoutId(request), { type: "cap", launch: "postal.14" });
  connection.answer(request, capValue());
  const first = await running;
  assert.equal(first.code, 0);
  assert.equal(first.stderr, "");
  assert.equal(first.stdout, "postal.14 cap=10 source=override sends=2 turn=known\n");

  const runningUnknown = runPostal(["cap", "postal.14"], runtime, SHORT);
  await serveOne(
    admin,
    (next) => {
      assert.deepEqual(withoutId(next), { type: "cap", launch: "postal.14" });
    },
    capValue({ turn: false }),
  );
  const unknown = await runningUnknown;
  assert.equal(unknown.code, 0);
  assert.equal(unknown.stderr, "");
  assert.equal(unknown.stdout, "postal.14 cap=10 source=override sends=2 turn=unknown\n");

  const runningSet = runPostal(["cap", "postal.14", "10"], runtime, SHORT);
  await serveOne(
    admin,
    (next) => {
      assert.deepEqual(withoutId(next), { type: "cap", launch: "postal.14", set: 10 });
    },
    capValue(),
  );
  const set = await runningSet;
  assert.equal(set.code, 0);
  assert.equal(set.stderr, "");
  assert.equal(set.stdout, "postal.14 cap=10 source=override sends=2 turn=known\n");

  const runningClear = runPostal(["cap", "postal.14", "--clear"], runtime, SHORT);
  await serveOne(
    admin,
    (next) => {
      assert.deepEqual(withoutId(next), { type: "cap", launch: "postal.14", set: null });
    },
    capValue(),
  );
  const clear = await runningClear;
  assert.equal(clear.code, 0);
  assert.equal(clear.stderr, "");
  assert.equal(clear.stdout, "postal.14 cap=10 source=override sends=2 turn=known\n");

  const accepted = admin.accepted;
  const conflict = await runPostal(["cap", "postal.14", "5", "--clear"], runtime, SHORT);
  assert.equal(conflict.code, 2);
  assert.ok(conflict.stderr.startsWith("postal: usage:"), conflict.stderr);
  assert.equal(conflict.stdout, "");
  const bad = await runPostal(["cap", "postal.14", "x"], runtime, SHORT);
  assert.equal(bad.code, 2);
  assert.ok(bad.stderr.startsWith("postal: usage:"), bad.stderr);
  assert.equal(bad.stdout, "");
  assert.equal(admin.accepted, accepted);
  assert.equal(human.accepted, 0);
});

async function capWithoutAnswer(
  admin: FakeBroker,
  runtime: string,
  argv: readonly string[],
  expected: Message,
): Promise<{ result: PostalResult; connections: FakeConnection[] }> {
  const times: Times = { retry: 20, answer: 1500 };
  const before = admin.accepted;
  const connections: FakeConnection[] = [];
  const running = runPostal(argv, runtime, times);
  const finished = running.then((): boolean => true);
  const take = async (): Promise<void> => {
    const { connection } = await acceptHello(admin, (hello) => {
      assert.deepEqual(withoutId(hello), { type: "hello", version: 1, role: "admin" });
    });
    connections.push(connection);
    if (connections.length === 1) {
      const request = await connection.message();
      assert.deepEqual(withoutId(request), expected);
      connection.end();
    }
  };
  const drain = async (): Promise<void> => {
    while (admin.accepted > before + connections.length) {
      await take();
    }
  };
  for (;;) {
    await drain();
    if (await Promise.race([finished, sleep(5).then((): boolean => false)])) {
      break;
    }
  }
  const result = await running;
  await drain();
  return { result, connections };
}

void test("EX-4: a cap write that loses its answer is not resent, for set and --clear", async (t) => {
  const { runtime, human, admin } = await startRuntime(t);
  const cases: { argv: readonly string[]; expected: Message }[] = [
    { argv: ["cap", "postal.14", "10"], expected: { type: "cap", launch: "postal.14", set: 10 } },
    {
      argv: ["cap", "postal.14", "--clear"],
      expected: { type: "cap", launch: "postal.14", set: null },
    },
  ];
  for (const capCase of cases) {
    const before = admin.accepted;
    const { result, connections } = await capWithoutAnswer(
      admin,
      runtime,
      capCase.argv,
      capCase.expected,
    );
    assert.equal(result.code, 1);
    assert.equal(result.stdout, "");
    assert.ok(result.stderr.includes("no-answer"), result.stderr);
    assert.ok(result.stderr.includes("postal cap postal.14"), result.stderr);
    assert.equal(admin.accepted - before, connections.length);
    const [first, ...extras] = connections;
    assert.ok(first !== undefined, "the first connection was made");
    assert.equal(first.received, 2);
    for (const extra of extras) {
      assert.ok(extra.received <= 1, "no extra connection received the cap request");
    }
  }
  assert.equal(human.accepted, 0);
});

void test("control: cap NAME alone is retried with the same request id", async (t) => {
  const { runtime, human, admin } = await startRuntime(t);
  const times: Times = { retry: 20, answer: 1500 };
  const running = runPostal(["cap", "postal.14"], runtime, times);
  const first = await acceptHello(admin, (hello) => {
    assert.deepEqual(withoutId(hello), { type: "hello", version: 1, role: "admin" });
  });
  const firstRequest = await first.connection.message();
  assert.deepEqual(withoutId(firstRequest), { type: "cap", launch: "postal.14" });
  first.connection.end();

  const second = await acceptHello(admin, (hello) => {
    assert.deepEqual(withoutId(hello), { type: "hello", version: 1, role: "admin" });
  });
  const secondRequest = await second.connection.message();
  assert.equal(secondRequest["id"], firstRequest["id"]);
  assert.deepEqual(withoutId(secondRequest), { type: "cap", launch: "postal.14" });
  second.connection.answer(secondRequest, capValue());
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "postal.14 cap=10 source=override sends=2 turn=known\n");
  assert.equal(human.accepted, 0);
});

void test("--json prints thread entries and the cap value unchanged, one per line", async (t) => {
  const { runtime, human, admin } = await startRuntime(t);
  const entries = [
    {
      kind: "message",
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
      sent_at: "2026-12-22T10:15:02.123Z",
      from: HUMAN,
      from_project: null,
      from_retired: false,
      to: POSTAL14,
      to_project: "postal",
      to_retired: false,
      state: "pending",
      follows: null,
      about: null,
      retired: null,
      retired_project: null,
      bytes: 32,
      text: "Sections 1-3 reviewed at rev 28.",
    },
    {
      kind: "stranded-notice",
      message: "3c4d5e6f-3333-4333-8333-333333333333",
      delivery: "4d5e6f70-4444-4444-8444-444444444444",
      sent_at: "2026-12-22T10:18:00.000Z",
      from: null,
      from_project: null,
      from_retired: null,
      to: HUMAN,
      to_project: null,
      to_retired: false,
      state: "stranded",
      follows: null,
      about: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
      retired: RETIRED13,
      retired_project: "postal",
      bytes: 0,
      text: null,
    },
  ];
  const runningThread = runPostal(["thread", "--json"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "thread" });
    },
    { address: "human", entries, more: false },
  );
  const threadResult = await runningThread;
  assert.equal(threadResult.code, 0);
  assert.equal(threadResult.stderr, "");
  assert.equal(
    threadResult.stdout,
    entries.map((entry) => JSON.stringify(entry)).join("\n") + "\n",
  );
  const lines = threadResult.stdout.trimEnd().split("\n");
  assert.equal(lines.length, entries.length);
  for (const [index, line] of lines.entries()) {
    const parsed: unknown = JSON.parse(line);
    assert.deepEqual(parsed, entries[index]);
  }

  const value = capValue({ sends: 3 });
  const runningCap = runPostal(["cap", "postal.14", "--json"], runtime, SHORT);
  await serveOne(
    admin,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "cap", launch: "postal.14" });
    },
    value,
  );
  const capResult = await runningCap;
  assert.equal(capResult.code, 0);
  assert.equal(capResult.stderr, "");
  assert.equal(capResult.stdout, `${JSON.stringify(value)}\n`);
  const parsedCap: unknown = JSON.parse(capResult.stdout);
  assert.deepEqual(parsedCap, value);
});

const RALLY = "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813";
const POSTAL15 = "postal.15@1707990-1797296500";
const POSTAL17 = "postal.17@1707990-1797296510";

function rallyObject(overrides: object = {}): object {
  return {
    id: RALLY,
    state: "open",
    opened_at: "2026-12-20T09:15:00.123Z",
    referee: "doctrine-rv",
    reference: "RV-042",
    round: 4,
    limit: 20,
    holder: POSTAL15,
    parties: [
      { launch: POSTAL15, name: "postal.15", label: "responder", opener: true, since_turn: 42 },
      { launch: POSTAL17, name: "postal.17", label: "raiser", opener: false, since_turn: 610 },
    ],
    refusals: 1,
    nudges: 0,
    fault: null,
    end_reason: null,
    ...overrides,
  };
}

void test("rally show prints one block per rally with the short ID, holder, times, no referee and fault", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const stalled = rallyObject({
    id: "7c01d4e2-0000-4000-8000-000000000000",
    state: "stalled",
    round: 2,
    referee: null,
    reference: null,
    holder: POSTAL15,
    fault: null,
    parties: [
      { launch: POSTAL15, name: "postal.15", label: null, opener: true, since_turn: 1865 },
      { launch: POSTAL17, name: "postal.17", label: null, opener: false, since_turn: 12 },
    ],
  });
  const faulted = rallyObject({
    id: "9d8e7f60-0000-4000-8000-000000000000",
    fault: "start-failed",
  });
  const running = runPostal(["rally", "show"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "rally-show" });
    },
    { rallies: [rallyObject(), stalled, faulted] },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    [
      "rally 3f9a21c0 open  round 4/20  postal.15 (responder, holds, 0:42)  postal.17 (raiser, 10:10)  doctrine-rv RV-042",
      "rally 7c01d4e2 stalled  round 2/20  postal.15 (holds, 31:05)  postal.17 (0:12)  no referee",
      "rally 9d8e7f60 open  round 4/20  postal.15 (responder, holds, 0:42)  postal.17 (raiser, 10:10)  doctrine-rv RV-042  fault start-failed",
    ].join("\n") + "\n",
  );
});

void test("rally show R sends the short ID, and says when more were left out", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["rally", "show", "3F9A21C0"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "rally-show", rally: "3f9a21c0" });
    },
    { rallies: [rallyObject()], more: true },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stdout.split("\n").length, 2);
  assert.equal(result.stderr, "postal: more entries than shown\n");
});

void test("rally show --json prints the answer as it is", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const value = { rallies: [rallyObject()], more: false };
  const running = runPostal(["rally", "show", "--json"], runtime, SHORT);
  await serveOne(human, () => undefined, value);
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stdout, `${JSON.stringify(value)}\n`);
});

void test("rally stop takes a short ID and prints how the rally ended", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["rally", "stop", "3f9a21c0"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "rally-stop", rally: "3f9a21c0" });
    },
    { rally: RALLY, state: "ended", reason: "stopped" },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "rally 3f9a21c0 ended stopped\n");
});

void test("rally usage errors exit 2 without connecting", async (t) => {
  const { runtime, human } = await startRuntime(t);
  for (const argv of [
    ["rally"],
    ["rally", "list"],
    ["rally", "stop"],
    ["rally", "stop", "3f9a2"],
    ["rally", "show", "a", "b"],
  ]) {
    const result = await runPostal(argv, runtime, SHORT);
    assert.equal(result.code, 2, argv.join(" "));
    assert.ok(result.stderr.startsWith("postal: usage:"), result.stderr);
  }
  assert.equal(human.accepted, 0);
});

const NOTICE = {
  kind: "turn-notice",
  message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
  delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
  sent_at: "2026-12-22T10:15:02.123Z",
  from: null,
  from_project: null,
  from_retired: null,
  to: POSTAL14,
  to_project: "postal",
  to_retired: false,
  state: "pending",
  follows: null,
  about: null,
  retired: null,
  retired_project: null,
  rally: RALLY,
  bytes: 21,
  text: "It is your turn now.",
};

void test("thread and queues show the turn notice and the rally notice as from postal", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const rallyNotice = {
    ...NOTICE,
    kind: "rally-notice",
    message: "1a2b3c4d-1111-4111-8111-111111111111",
    delivery: "2b3c4d5e-2222-4222-8222-222222222222",
    text: "The rally ended.",
  };
  const runningThread = runPostal(["thread"], runtime, SHORT);
  await serveOne(human, () => undefined, {
    address: "human",
    entries: [NOTICE, rallyNotice],
    more: false,
  });
  const thread = await runningThread;
  assert.equal(thread.code, 0);
  assert.equal(
    thread.stdout,
    [
      "2026-12-22T10:15:02Z m:e2d94c18 d:b7a1f0e2 postal -> postal.14 postal pending turn-notice rally 3f9a21c0 It is your turn now.",
      "2026-12-22T10:15:02Z m:1a2b3c4d d:2b3c4d5e postal -> postal.14 postal pending rally-notice rally 3f9a21c0 The rally ended.",
    ].join("\n") + "\n",
  );

  const runningQueues = runPostal(["queues", "postal.14"], runtime, SHORT);
  await serveOne(human, () => undefined, {
    queues: [],
    deliveries: [{ ...NOTICE, wake: "waiting" }],
    stranded: 0,
    more: false,
  });
  const queues = await runningQueues;
  assert.equal(queues.code, 0);
  assert.equal(
    queues.stdout,
    [
      "2026-12-22T10:15:02Z m:e2d94c18 d:b7a1f0e2 postal -> postal.14 postal pending turn-notice rally 3f9a21c0 wake=waiting It is your turn now.",
      "stranded 0",
    ].join("\n") + "\n",
  );
});
