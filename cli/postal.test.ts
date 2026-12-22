/** Spawned-process tests for `postal`: the refusal, and liveness against a fake broker. */
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { join } from "node:path";
import test, { type TestContext } from "node:test";
import { FakeBroker, runNode, runScript, sleep } from "../client/testing.ts";

const REFUSAL = "postal: refusing to run inside an agent session (POSTAL_SOCKET is set)\n";

const AGENT = {
  launch: "postal.14@1707990-1797296500",
  name: "postal.14",
  project: "postal",
  harness: "claude",
  confinement: "jailed",
  connected: true,
  retired: false,
  role: "reviewer",
  summary: "Reviewing",
};

const AGENT_LINE =
  "postal.14 postal claude jailed connected postal.14@1707990-1797296500 reviewer Reviewing\n";

async function runtimeDirectory(t: TestContext): Promise<string> {
  const runtime = await mkdtemp("/tmp/postal-cli-");
  t.after(() => rm(runtime, { recursive: true, force: true }));
  return runtime;
}

function humanBroker(t: TestContext, runtime: string): FakeBroker {
  const broker = new FakeBroker(join(runtime, "human.sock"));
  t.after(() => broker.stop());
  return broker;
}

/** A short-times wrapper around the CLI's own entry function. */
function wrapper(argv: readonly string[]): string {
  return `import { main } from "../cli/postal.ts";
process.exitCode = await main(${JSON.stringify(argv)}, process.env, undefined, { retry: 50, answer: 1500 });`;
}

void test("refuses when POSTAL_SOCKET is set, before connecting", async (t) => {
  const runtime = await runtimeDirectory(t);
  const human = humanBroker(t, runtime);
  await human.start();
  const { code, output } = await runNode(t, ["../cli/postal.ts", "list"], {
    environment: { POSTAL_RUNTIME_DIR: runtime, POSTAL_SOCKET: "/tmp/x" },
  });
  assert.equal(code, 2);
  assert.equal(output, REFUSAL);
  await sleep(100);
  assert.equal(human.accepted, 0);
});

void test("refuses when POSTAL_SOCKET is set blank", async (t) => {
  const runtime = await runtimeDirectory(t);
  const human = humanBroker(t, runtime);
  await human.start();
  const { code, output } = await runNode(t, ["../cli/postal.ts", "list"], {
    environment: { POSTAL_RUNTIME_DIR: runtime, POSTAL_SOCKET: "" },
  });
  assert.equal(code, 2);
  assert.equal(output, REFUSAL);
  await sleep(100);
  assert.equal(human.accepted, 0);
});

void test("refuses before parsing arguments", async (t) => {
  const runtime = await runtimeDirectory(t);
  const { code, output } = await runNode(t, ["../cli/postal.ts", "--no-such-flag"], {
    environment: { POSTAL_RUNTIME_DIR: runtime, POSTAL_SOCKET: "" },
  });
  assert.equal(code, 2);
  assert.equal(output, REFUSAL);
});

void test("list waits for a delayed hello and a delayed answer", async (t) => {
  const runtime = await runtimeDirectory(t);
  const human = humanBroker(t, runtime);
  await human.start();
  const running = runNode(t, ["../cli/postal.ts", "list"], {
    environment: { POSTAL_RUNTIME_DIR: runtime },
  });
  const connection = await human.connection();
  const hello = await connection.message();
  assert.equal(hello["type"], "hello");
  await sleep(400);
  connection.answer(hello);
  const request = await connection.message();
  assert.equal(request["type"], "list-agents");
  await sleep(400);
  connection.answer(request, { agents: [AGENT], more: false });
  const { code, output } = await running;
  assert.equal(code, 0);
  assert.equal(output, AGENT_LINE);
});

void test("send waits for a delayed hello and a delayed answer", async (t) => {
  const runtime = await runtimeDirectory(t);
  const human = humanBroker(t, runtime);
  await human.start();
  const running = runNode(t, ["../cli/postal.ts", "send", "postal.14", "hello"], {
    environment: { POSTAL_RUNTIME_DIR: runtime },
  });
  const connection = await human.connection();
  const hello = await connection.message();
  assert.equal(hello["type"], "hello");
  await sleep(400);
  connection.answer(hello);
  const request = await connection.message();
  assert.equal(request["type"], "send");
  assert.equal(request["to"], "postal.14");
  assert.equal(request["text"], "hello");
  await sleep(400);
  connection.answer(request, {
    message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
    delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
    wake: "waiting",
  });
  const { code, output } = await running;
  assert.equal(code, 0);
  assert.equal(output, "m:e2d94c18 d:b7a1f0e2 wake=waiting\n");
});

void test("list waits for a broker that starts late", async (t) => {
  const runtime = await runtimeDirectory(t);
  const running = runNode(t, ["../cli/postal.ts", "list"], {
    environment: { POSTAL_RUNTIME_DIR: runtime },
  });
  await sleep(600);
  const human = humanBroker(t, runtime);
  await human.start();
  const connection = await human.connection();
  await connection.accept();
  const request = await connection.message();
  assert.equal(request["type"], "list-agents");
  connection.answer(request, { agents: [AGENT], more: false });
  const { code, output } = await running;
  assert.equal(code, 0);
  assert.equal(output, AGENT_LINE);
});

void test("send waits for a broker that starts late", async (t) => {
  const runtime = await runtimeDirectory(t);
  const running = runNode(t, ["../cli/postal.ts", "send", "postal.14", "hello"], {
    environment: { POSTAL_RUNTIME_DIR: runtime },
  });
  await sleep(600);
  const human = humanBroker(t, runtime);
  await human.start();
  const connection = await human.connection();
  await connection.accept();
  const request = await connection.message();
  assert.equal(request["type"], "send");
  assert.equal(request["to"], "postal.14");
  assert.equal(request["text"], "hello");
  connection.answer(request, {
    message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
    delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
    wake: "waiting",
  });
  const { code, output } = await running;
  assert.equal(code, 0);
  assert.equal(output, "m:e2d94c18 d:b7a1f0e2 wake=waiting\n");
});

void test("list and send exit 1 at the deadline when no broker starts", async (t) => {
  const runtime = await runtimeDirectory(t);
  const environment = { POSTAL_RUNTIME_DIR: runtime };
  const limit = 8000;
  for (const argv of [["list"], ["send", "postal.14", "hi"]]) {
    const started = performance.now();
    const { code, output } = await runScript(t, wrapper(argv), environment, limit);
    const elapsed = performance.now() - started;
    assert.equal(code, 1, output);
    assert.ok(output.startsWith("postal: "), output);
    assert.ok(output.includes("not-sent") || output.includes("no-answer"), output);
    assert.ok(elapsed >= 1400, `elapsed ${String(elapsed)}ms`);
    assert.ok(elapsed < limit, `elapsed ${String(elapsed)}ms`);
  }
});
