/** The hook program as a harness runs it: a process with an event on standard input. */
import assert from "node:assert/strict";
import { join } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { freeSocketPath, runNode, sleep, startBroker, type Ended } from "../client/testing.ts";

const PROGRAM = join(import.meta.dirname, "postal-hook.ts");
const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
const SESSION = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f";

/** An event as both harnesses send it (EVD-035). */
const EVENT = {
  session_id: SESSION,
  transcript_path: `/home/x/sessions/${SESSION}.jsonl`,
  cwd: "/home/x",
  hook_event_name: "SessionStart",
  source: "startup",
  model: "m",
};
const PROMPT = { ...EVENT, hook_event_name: "UserPromptSubmit", prompt: "Grüße\n" };

/** Exit code 0, and nothing that a harness could show to the agent. */
const SILENT: Ended = { code: 0, output: "" };

function hook(
  t: TestContext,
  environment: Record<string, string>,
  input: string | Promise<string> = JSON.stringify(EVENT),
): Promise<Ended> {
  return runNode(t, [PROGRAM], { environment, input });
}

/** What `postal-run` gives a launch. */
function launch(socketPath: string): Record<string, string> {
  return { POSTAL_SOCKET: socketPath, POSTAL_RUN: RUN };
}

/** Every hook exits in silence, and before a process that waits that long: so a busy machine delays both. */
async function endBefore(t: TestContext, limit: number, hooks: Promise<Ended>[]): Promise<void> {
  const clock = runNode(t, ["--eval", `setTimeout(() => undefined, ${String(limit)})`]);
  const first = await Promise.race([clock.then(() => "the clock"), Promise.all(hooks)]);
  assert.deepEqual(
    first,
    hooks.map(() => SILENT),
  );
}

void describe("postal-hook.ts", () => {
  for (const event of [EVENT, PROMPT]) {
    void test(`reports the conversation of a main session's ${event.hook_event_name}`, async (t) => {
      const broker = await startBroker(t);
      const ended = hook(t, launch(broker.socketPath), JSON.stringify(event));
      const connection = await broker.connection();
      const hello = await connection.accept();
      assert.deepEqual([hello["role"], hello["run"]], ["hook", RUN]);
      const report = await connection.message();
      assert.equal(report["type"], "report-conversation");
      assert.equal(report["conversation"], SESSION);
      connection.answer(report);
      await endBefore(t, 900, [ended]);
    });
  }

  void test("never connects for a sub-agent's event, another event or bad input", async (t) => {
    const broker = await startBroker(t);
    const inputs = [
      ...[
        { ...EVENT, agent_id: "a1" },
        { ...PROMPT, agent_id: "a1" },
        { ...PROMPT, transcript_path: "/home/x/sessions/other.jsonl" },
        { ...EVENT, hook_event_name: "Stop" },
        { ...EVENT, session_id: 1 },
        null,
        [],
      ].map((event) => JSON.stringify(event)),
      "",
      "{",
      `${JSON.stringify(EVENT)}}`,
    ];
    await endBefore(
      t,
      900,
      inputs.map((input) => hook(t, launch(broker.socketPath), input)),
    );
    // The broker would have seen a connection of an earlier one before this one.
    const last = hook(t, launch(broker.socketPath));
    (await broker.connection()).end();
    assert.deepEqual(await last, SILENT);
    assert.equal(broker.accepted, 1);
  });

  void test("exits 0 in silence when postal is not there or refuses", async (t) => {
    const crashed = await startBroker(t);
    await crashed.stop({ leaveFile: true });
    const broker = await startBroker(t);
    const refused = hook(t, launch(broker.socketPath));
    const connection = await broker.connection();
    connection.refuse(await connection.message(), "old-run");
    await endBefore(t, 900, [
      refused,
      hook(t, { POSTAL_RUN: RUN }),
      hook(t, launch("")),
      hook(t, launch(" ")),
      hook(t, launch(await freeSocketPath(t))),
      hook(t, launch(crashed.socketPath)),
      hook(t, { POSTAL_SOCKET: broker.socketPath }),
      hook(t, { POSTAL_SOCKET: broker.socketPath, POSTAL_RUN: "" }),
    ]);
    assert.equal(broker.accepted, 1);
  });

  void test("exits 0 within one limit of 1 s for its input and the broker together", async (t) => {
    const silent = await startBroker(t);
    const lateEvent = sleep(600).then(() => JSON.stringify(EVENT));
    const never = new Promise<string>(() => undefined);
    await endBefore(t, 1400, [
      hook(t, launch(silent.socketPath)),
      hook(t, launch(silent.socketPath), never),
      hook(t, launch(silent.socketPath), lateEvent),
    ]);
    assert.equal(silent.accepted, 2, "the late event was still reported");
  });
});
