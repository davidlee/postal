import assert from "node:assert/strict";
import test from "node:test";
import type { Times } from "../client/connection.ts";
import type { Message } from "../client/testing.ts";
import { runPostal, serveOne, startRuntime } from "./testing.ts";

/** Short, so a test that waits on a failure does not wait long. */
const SHORT: Times = { retry: 20, answer: 1000 };

function withoutId(request: Message): Message {
  const fields: Message = {};
  for (const [key, value] of Object.entries(request)) {
    if (key !== "id") {
      fields[key] = value;
    }
  }
  return fields;
}

void test("list prints agents and sends all/retired for --all --retired", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const agents = [
    {
      launch: "postal.2@1707857-1797296380",
      name: "postal.2",
      project: "postal",
      harness: "claude",
      confinement: "jailed",
      connected: true,
      retired: false,
      role: "critical reviewer A",
      summary: "First line\nsecond line",
    },
    {
      launch: "worker@1707900-1797296400",
      name: "worker",
      project: null,
      harness: "codex",
      confinement: "unjailed",
      connected: false,
      retired: false,
      role: null,
      summary: null,
    },
  ];
  const running = runPostal(["list"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "list-agents" });
    },
    { agents, more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    "postal.2 postal claude jailed connected postal.2@1707857-1797296380 critical\\sreviewer\\sA First line second line\n" +
      "worker - codex unjailed disconnected worker@1707900-1797296400 - -\n",
  );

  const retiredAgent = {
    launch: "postal.1@1707000-1797000000",
    name: "postal.1",
    project: "postal",
    harness: "claude",
    confinement: "jailed",
    connected: false,
    retired: true,
    role: "reviewer",
    summary: "Done",
  };
  const runningRetired = runPostal(["list", "--all", "--retired"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "list-agents",
        all: true,
        retired: true,
      });
    },
    { agents: [retiredAgent], more: false },
  );
  const retired = await runningRetired;
  assert.equal(retired.code, 0);
  assert.equal(retired.stderr, "");
  assert.equal(
    retired.stdout,
    "postal.1 postal claude jailed retired postal.1@1707000-1797000000 reviewer Done\n",
  );
});

void test("list --names sends all and prints each live name once", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const agents = [
    { name: "postal.2", retired: false },
    { name: "postal.2", retired: false },
    { name: "old.1", retired: true },
    { name: "worker", retired: false },
  ];
  const running = runPostal(["list", "--names"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "list-agents", all: true });
    },
    { agents, more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "postal.2\nworker\n");
});

void test("send builds its request and prints its IDs and wake", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(
    ["send", "postal.14", "hello there", "--quiet", "--follows", "M:7EF430F4AB"],
    runtime,
    SHORT,
  );
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "send",
        to: "postal.14",
        text: "hello there",
        quiet: true,
        follows: "7ef430f4ab",
      });
    },
    {
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
      wake: "waiting",
    },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "m:e2d94c18 d:b7a1f0e2 wake=waiting\n");
});

void test("send rejects a wrong follows tag and a missing positional without connecting", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const badTag = await runPostal(
    ["send", "postal.14", "hi", "--follows", "d:12345678"],
    runtime,
    SHORT,
  );
  assert.equal(badTag.code, 2);
  assert.ok(badTag.stderr.startsWith("postal: usage:"), badTag.stderr);
  assert.equal(badTag.stdout, "");

  const oneArg = await runPostal(["send", "postal.14"], runtime, SHORT);
  assert.equal(oneArg.code, 2);
  assert.ok(oneArg.stderr.startsWith("postal: usage:"), oneArg.stderr);
  assert.equal(oneArg.stdout, "");
  assert.equal(human.accepted, 0);
});

void test("inbox prints letters and notices, cuts previews, and honors --full", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const longText = "z".repeat(250);
  const cutText = `${"z".repeat(200)}…`;
  const letterWithFollows = {
    delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
    message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
    kind: "message",
    from: "worker@1707900-1797296400",
    from_project: "postal",
    sent_at: "2026-12-20T09:15:00.123Z",
    follows: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
    text: "Please review SL-005.\nThanks.",
  };
  const longLetter = {
    delivery: "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35",
    message: "9d4b2f68-1e7a-4c03-85b9-a0f6c3e1d724",
    kind: "message",
    from: "human",
    from_project: null,
    sent_at: "2026-12-20T09:16:00.000Z",
    follows: null,
    text: longText,
  };
  const notice = {
    delivery: "c0ffee12-3456-4789-abcd-0123456789ab",
    message: "d00dfeed-3456-4789-abcd-0123456789ab",
    kind: "stranded-notice",
    about: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
    recipient: "gone@1707000-1797000000",
    recipient_project: "postal",
    sent_at: "2026-12-20T09:16:30.456Z",
  };

  const running = runPostal(["inbox"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "inbox" });
    },
    { deliveries: [letterWithFollows, longLetter, notice], more: true },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "postal: more entries than shown\n");
  assert.equal(
    result.stdout,
    [
      "2026-12-20T09:15:00Z d:b7a1f0e2 m:e2d94c18 from worker@1707900-1797296400 postal re m:5a1c7e93 Please review SL-005. Thanks.",
      `2026-12-20T09:16:00Z d:0e5f3a9c m:9d4b2f68 from human - - ${cutText}`,
      "2026-12-20T09:16:30Z d:c0ffee12 m:d00dfeed stranded gone@1707000-1797000000 postal about m:5a1c7e93",
    ].join("\n") + "\n",
  );

  const runningFull = runPostal(["inbox", "--full"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "inbox" });
    },
    { deliveries: [longLetter], more: false },
  );
  const full = await runningFull;
  assert.equal(full.code, 0);
  assert.equal(full.stderr, "");
  assert.equal(
    full.stdout,
    `2026-12-20T09:16:00Z d:0e5f3a9c m:9d4b2f68 from human - - ${longText}\n`,
  );
});

void test("reply builds its request and rejects an m-tagged ID", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["reply", "d:B7A1F0E2", "ok"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "reply",
        delivery: "b7a1f0e2",
        text: "ok",
      });
    },
    { message: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40", wake: "waiting" },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "m:5a1c7e93 wake=waiting\n");

  const wrongTag = await runPostal(["reply", "m:b7a1f0e2", "x"], runtime, SHORT);
  assert.equal(wrongTag.code, 2);
  assert.ok(wrongTag.stderr.startsWith("postal: usage:"), wrongTag.stderr);
  assert.equal(wrongTag.stdout, "");
  assert.equal(human.accepted, 1);
});

void test("ack accepts tagged and plain IDs and rejects a five-character ID", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["ack", "b7a1f0e2", "d:0e5f3a9c"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), {
        type: "ack",
        deliveries: ["b7a1f0e2", "0e5f3a9c"],
      });
    },
    {
      acknowledged: [
        "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
        "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35",
      ],
    },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(result.stdout, "acknowledged d:b7a1f0e2\nacknowledged d:0e5f3a9c\n");

  const short = await runPostal(["ack", "b7a1f"], runtime, SHORT);
  assert.equal(short.code, 2);
  assert.ok(short.stderr.startsWith("postal: usage:"), short.stderr);
  assert.equal(short.stdout, "");
  assert.equal(human.accepted, 1);
});

void test("status prints each delivery with the resolved message prefix", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["status", "m:e2d94c18"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "status", message: "e2d94c18" });
    },
    {
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      deliveries: [
        { recipient: "worker@1707900-1797296400", state: "pending", wake: "waiting" },
        {
          recipient: "postal.2@1707857-1797296380",
          to_project: "postal",
          state: "acknowledged",
          wake: "requested",
        },
      ],
    },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  assert.equal(
    result.stdout,
    "m:e2d94c18 worker@1707900-1797296400 - pending wake=waiting\n" +
      "m:e2d94c18 postal.2@1707857-1797296380 postal acknowledged wake=requested\n",
  );
});

void test("a broker refusal exits 1 and prints its code and message on stderr", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const running = runPostal(["inbox"], runtime, SHORT);
  const connection = await human.connection();
  await connection.accept();
  const request = await connection.message();
  assert.deepEqual(withoutId(request), { type: "inbox" });
  connection.refuse(request, "not-yours");
  const result = await running;
  assert.equal(result.code, 1);
  assert.equal(result.stdout, "");
  assert.equal(result.stderr, "postal: not-yours: the fake broker refuses\n");
});

void test("inbox --json prints each delivery object unchanged", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const deliveries = [
    {
      delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
      message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
      kind: "message",
      from: "worker@1707900-1797296400",
      from_project: "postal",
      sent_at: "2026-12-20T09:15:00.123Z",
      follows: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
      text: "Please review SL-005.\nThanks.",
    },
    {
      delivery: "c0ffee12-3456-4789-abcd-0123456789ab",
      message: "d00dfeed-3456-4789-abcd-0123456789ab",
      kind: "stranded-notice",
      about: "5a1c7e93-d0b4-4e28-a7f1-3c6b9d2e8f40",
      recipient: "gone@1707000-1797000000",
      recipient_project: "postal",
      sent_at: "2026-12-20T09:16:30.456Z",
    },
  ];
  const running = runPostal(["inbox", "--json"], runtime, SHORT);
  await serveOne(
    human,
    (request) => {
      assert.deepEqual(withoutId(request), { type: "inbox" });
    },
    { deliveries, more: false },
  );
  const result = await running;
  assert.equal(result.code, 0);
  assert.equal(result.stderr, "");
  const lines = result.stdout.trimEnd().split("\n");
  assert.equal(lines.length, deliveries.length);
  for (const [index, line] of lines.entries()) {
    const parsed: unknown = JSON.parse(line);
    assert.deepEqual(parsed, deliveries[index]);
  }
});

void test("prototype keys as commands are usage errors without a connection", async (t) => {
  const { runtime, human } = await startRuntime(t);
  for (const name of ["constructor", "toString", "__proto__"]) {
    const result = await runPostal([name], runtime, SHORT);
    assert.equal(result.code, 2, name);
    assert.ok(result.stderr.startsWith("postal: usage:"), `${name}: ${result.stderr}`);
  }
  assert.equal(human.accepted, 0);
});

void test("an unknown command and no command are usage errors without a connection", async (t) => {
  const { runtime, human } = await startRuntime(t);
  const unknown = await runPostal(["frobnicate"], runtime, SHORT);
  assert.equal(unknown.code, 2);
  assert.ok(unknown.stderr.startsWith("postal: usage:"), unknown.stderr);
  assert.equal(unknown.stdout, "");

  const none = await runPostal([], runtime, SHORT);
  assert.equal(none.code, 2);
  assert.ok(none.stderr.startsWith("postal: usage:"), none.stderr);
  assert.equal(none.stdout, "");
  assert.equal(human.accepted, 0);
});
