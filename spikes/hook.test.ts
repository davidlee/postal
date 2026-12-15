import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { test, type TestContext } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { isMain } from "./hook.ts";
import { setup, until } from "./testing.ts";

const claude = { session_id: "s1", transcript_path: "/t-s1.jsonl", prompt_id: "p1", hook_event_name: "UserPromptSubmit" };
const codex = { session_id: "s1", transcript_path: "/t-s1.jsonl", turn_id: "t1", hook_event_name: "UserPromptSubmit" };

/** Run a probe script with the given stdin, as a harness would. */
function run(t: TestContext, script: string, args: string[], input: string, env: Record<string, string>) {
  const child = spawn(process.execPath, [join(import.meta.dirname, script), ...args], {
    env: { ...process.env, CLAUDE_ENV_FILE: "", ...env },
  });
  t.after(() => child.kill("SIGKILL"));
  const output = { stdout: "", stderr: "" };
  child.stdout.on("data", (chunk) => (output.stdout += chunk));
  child.stderr.on("data", (chunk) => (output.stderr += chunk));
  const exited = once(child, "close").then(([code]) => code as number | null);
  child.stdin.end(input);
  return { child, output, exited };
}

const runHook = (t: TestContext, harness: string, payload: object, env: Record<string, string>) =>
  run(t, "hook.ts", [harness], JSON.stringify(payload), env);

test("isMain: only a main-session start or prompt, from a thread with a transcript", () => {
  assert.equal(isMain(claude), true);
  assert.equal(isMain({ ...codex, hook_event_name: "SessionStart" }), true);
  assert.equal(isMain({ ...claude, hook_event_name: "Stop" }), false);
  assert.equal(isMain({ ...claude, agent_id: "a1" }), false);
  assert.equal(isMain({ ...codex, transcript_path: null }), false);
  // A Codex reviewer reports the session's ID, but its own thread's transcript.
  assert.equal(isMain({ ...codex, transcript_path: "/t-reviewer.jsonl" }), false);
});

test("hook: the harness's own turn ID and the main flag reach the broker", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  const env = { POSTAL_SOCKET: socket("a") };
  for (const [harness, payload] of Object.entries({ claude, codex })) {
    assert.equal(await runHook(t, harness, payload, env).exited, 0);
  }
  const events = logged("event").map((r) => r.line);
  assert.deepEqual(events.map((e) => [e.turn, e.main]), [["p1", true], ["t1", true]]);
});

test("hook: prints the notice as additionalContext, then reports it written", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  broker.notice("a", "none", "mail");
  const { output, exited } = runHook(t, "claude", claude, { POSTAL_SOCKET: socket("a") });
  assert.equal(await exited, 0);
  const { hookEventName, additionalContext } = JSON.parse(output.stdout).hookSpecificOutput;
  assert.equal(hookEventName, "UserPromptSubmit");
  assert.match(additionalContext, /^\[postal:\w+\] mail$/);
  assert.equal(logged("result")[0].line.detail, "written");
});

test("hook: a sub-agent's prompt is never offered the notice", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  broker.notice("a", "none", "mail");
  const { output, exited } = runHook(t, "claude", { ...claude, agent_id: "a1" }, { POSTAL_SOCKET: socket("a") });
  assert.equal(await exited, 0);
  assert.equal(output.stdout, "");
  assert.equal(logged("ask").length, 0);
});

test("hook: stalled before writing and then killed, it reports nothing", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  broker.notice("a", "before", "mail");
  const { child, output, exited } = runHook(t, "claude", claude, { POSTAL_SOCKET: socket("a") });
  await until(() => logged("notice").length === 1, "the notice to go out");
  await delay(300);
  child.kill("SIGKILL");
  await exited;
  assert.equal(output.stdout, "");
  assert.equal(logged("result").length, 0);
});

test("hook: stalled after reporting, the result is already with the broker", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  broker.notice("a", "after", "mail");
  const { child, output } = runHook(t, "claude", claude, { POSTAL_SOCKET: socket("a") });
  await until(() => logged("result").length === 1, "the result");
  assert.match(output.stdout, /additionalContext/);
  assert.equal(child.exitCode, null);
});

test("hook: SessionStart blanks the variable for Claude's shell", async (t) => {
  const { socket } = setup(t);
  const file = socket("env-file").replace("/probe.sock", "");
  const payload = { ...claude, hook_event_name: "SessionStart" };
  assert.equal(await runHook(t, "claude", payload, { POSTAL_SOCKET: "", CLAUDE_ENV_FILE: file }).exited, 0);
  assert.equal(readFileSync(file, "utf8"), "export POSTAL_SOCKET=\n");
});

test("blank variable: the hook connects nowhere and stays silent", async (t) => {
  const { output, exited } = runHook(t, "claude", claude, { POSTAL_SOCKET: "" });
  assert.equal(await exited, 0);
  assert.deepEqual(output, { stdout: "", stderr: "" });
});

const rpc = (id: number, method: string, params: object) => JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n";

test("blank variable: the MCP server connects nowhere and still answers initialize", async (t) => {
  const { output, exited } = run(t, "codex/stub.ts", [], rpc(1, "initialize", { protocolVersion: "x" }), {
    POSTAL_SOCKET: "",
  });
  assert.equal(await exited, 0);
  assert.equal(JSON.parse(output.stdout).result.serverInfo.name, "postal");
  assert.equal(output.stderr, "");
});

test("postal_probe: returns the request's _meta and logs it", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  const call = rpc(1, "tools/call", { name: "postal_probe", arguments: {}, _meta: { threadId: "th1" } });
  const { output, exited } = run(t, "codex/stub.ts", [], call, { POSTAL_SOCKET: socket("a") });
  await exited;
  assert.deepEqual(JSON.parse(JSON.parse(output.stdout).result.content[0].text), { threadId: "th1" });
  await until(() => logged("event").length === 1, "the logged call");
  assert.equal(logged("event")[0].line.data.threadId, "th1");
});

test("codex: a wake without a conversation reports a failure", async (t) => {
  const { broker, logged, socket } = setup(t);
  await broker.open("a");
  const child = spawn(process.execPath, [join(import.meta.dirname, "codex/stub.ts")], {
    env: { ...process.env, POSTAL_SOCKET: socket("a") },
  });
  t.after(() => child.kill());
  await until(() => logged("hello").length > 0, "the stub's hello");
  broker.wake("a", "mcp", "ping");
  await until(() => logged("result").length === 1, "the result");
  assert.equal(logged("result")[0].line.ok, false);
  assert.match(logged("result")[0].line.detail, /names no conversation/);
});
