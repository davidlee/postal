/** The three pieces that blank `POSTAL_SOCKET` in an agent's shell, each run or read as its harness would (design §5). */
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { pathToFileURL } from "node:url";
import { isJsonObject } from "../client/protocol.ts";
import { runScript, startBroker } from "../client/testing.ts";
import { TOOLS } from "../client/tools.ts";
import type { Environment } from "./testing.ts";

const ROOT = resolve(import.meta.dirname, "..");
const CLAUDE = join(ROOT, "harness/claude/settings.json");
const CODEX = join(ROOT, "harness/codex/config.toml");
const PI = join(ROOT, "harness/pi/postal.ts");

function readJson(path: string): Record<string, unknown> {
  const value: unknown = JSON.parse(readFileSync(path, "utf8"));
  assert.ok(isJsonObject(value), path);
  return value;
}

/** The one hook command of the fragment's one `SessionStart` entry, which has no matcher. */
function sessionStartCommand(): string {
  const hooks = readJson(CLAUDE)["hooks"];
  assert.ok(isJsonObject(hooks));
  const entries = hooks["SessionStart"];
  assert.ok(Array.isArray(entries) && entries.length === 1, "one SessionStart entry");
  const entry: unknown = entries[0];
  assert.ok(isJsonObject(entry) && !("matcher" in entry), "no matcher");
  const commands = entry["hooks"];
  assert.ok(Array.isArray(commands) && commands.length === 1, "one hook");
  const hook: unknown = commands[0];
  assert.ok(
    isJsonObject(hook) && hook["type"] === "command" && typeof hook["command"] === "string",
  );
  return hook["command"];
}

/** A directory of its own for each test. */
function place(t: TestContext): string {
  const directory = mkdtempSync("/tmp/postal-blanking-");
  t.after(() => {
    rmSync(directory, { recursive: true, force: true });
  });
  return directory;
}

/** Runs the hook command with `sh -c`, as Claude runs a command hook. */
function runHook(directory: string, environment: Environment): void {
  const child = spawnSync("sh", ["-c", sessionStartCommand()], {
    cwd: directory,
    env: { PATH: process.env["PATH"], ...environment },
  });
  assert.ifError(child.error);
  assert.equal(child.status, 0, child.stderr.toString());
  assert.equal(child.stderr.toString(), "");
}

/** What the extension left after a load: the kept value, the process's own, the tools, and what one of them gives. */
interface Load {
  kept: unknown;
  environment: unknown;
  tools: unknown;
  inbox: unknown;
}

/**
 * Loads the pi extension twice in one fresh `node`, with a session each time, as pi does on `/new`, `/resume` and `/fork`:
 * a distinct query string makes the module run again. Between the loads, POSTAL_SOCKET is set to `/other`.
 */
async function loadPiTwice(t: TestContext, environment: Environment): Promise<Load[]> {
  const script = `
    const loads = [];
    const alive = setInterval(() => undefined, 1000); // The client lets the process end.
    for (const query of ["?1", "?2"]) {
      const { default: postal } = await import(${JSON.stringify(pathToFileURL(PI).href)} + query);
      const tools = new Map();
      const handlers = new Map();
      postal({
        registerTool: (tool) => tools.set(tool.name, tool),
        on: (event, handler) => handlers.set(event, handler),
      });
      const ctx = { sessionManager: { getSessionId: () => "session" + query } };
      handlers.get("session_start")({}, ctx);
      const inbox = await tools.get("postal_inbox").execute("1", {}, undefined, undefined, ctx).then(
        (result) => result.content[0].text,
        (error) => error.message,
      );
      const environment = process.env.POSTAL_SOCKET;
      loads.push({ kept: globalThis.postalSocket, environment, tools: [...tools.keys()], inbox });
      handlers.get("session_shutdown")({}, ctx);
      process.env.POSTAL_SOCKET = "/other";
    }
    clearInterval(alive);
    console.log(JSON.stringify(loads));`;
  const { code, output } = await runScript(t, script, environment);
  assert.equal(code, 0, output);
  const loads: unknown = JSON.parse(output);
  assert.ok(Array.isArray(loads) && loads.every((load) => isJsonObject(load)));
  return loads.map((load) => ({
    kept: load["kept"],
    environment: load["environment"],
    tools: load["tools"],
    inbox: load["inbox"],
  }));
}

void describe("harness/claude/settings.json", () => {
  void test("its SessionStart hook, run by sh, appends export POSTAL_SOCKET= to CLAUDE_ENV_FILE", (t) => {
    const directory = place(t);
    const file = join(directory, "env");
    writeFileSync(file, "a=1\n");
    runHook(directory, { CLAUDE_ENV_FILE: file });
    assert.equal(readFileSync(file, "utf8"), "a=1\nexport POSTAL_SOCKET=\n");
  });

  for (const [name, environment] of [
    ["unset", {}],
    ["empty", { CLAUDE_ENV_FILE: "" }],
  ] satisfies [string, Environment][]) {
    void test(`its hook does nothing when CLAUDE_ENV_FILE is ${name}`, (t) => {
      const directory = place(t);
      runHook(directory, environment);
      assert.deepEqual(readdirSync(directory), []);
    });
  }
});

void describe("harness/pi/postal.ts", () => {
  const tools = TOOLS.map(({ name }) => name);

  void test("each load blanks POSTAL_SOCKET, gives registerTool the tools, and connects with the first value", async (t) => {
    const broker = await startBroker(t);
    const loads = loadPiTwice(t, { POSTAL_SOCKET: broker.socketPath, POSTAL_RUN: "run" });
    for (const conversation of ["session?1", "session?2"]) {
      const connection = await broker.connection();
      assert.equal((await connection.accept())["run"], "run");
      const report = await connection.message();
      assert.equal(report["conversation"], conversation);
      connection.answer(report);
      connection.answer(await connection.message(), { deliveries: [], more: false });
      await connection.ended;
    }
    const after = { kept: broker.socketPath, environment: "", tools, inbox: "No mail is waiting." };
    assert.deepEqual(await loads, [after, after]);
  });

  void test("without POSTAL_SOCKET, it keeps an empty value and its tools fail", async (t) => {
    const after = { kept: "", environment: "", tools, inbox: "no socket for postal" };
    assert.deepEqual(await loadPiTwice(t, { POSTAL_RUN: "run" }), [after, after]);
  });

  void test("package.json names it as a pi package, with no dependencies", () => {
    const manifest = readJson(join(ROOT, "package.json"));
    const keywords = manifest["keywords"];
    assert.ok(Array.isArray(keywords) && keywords.includes("pi-package"));
    assert.deepEqual(manifest["pi"], { extensions: ["./harness/pi/postal.ts"] });
    assert.equal("dependencies" in manifest, false);
  });
});

void describe("harness/codex/config.toml", () => {
  void test("sets POSTAL_SOCKET empty in its shell_environment_policy table (a text check)", () => {
    const lines = readFileSync(CODEX, "utf8").split("\n");
    const table = lines.indexOf("[shell_environment_policy]");
    assert.notEqual(table, -1);
    const rest = lines.slice(table + 1);
    const next = rest.findIndex((line) => line.startsWith("["));
    const body = next === -1 ? rest : rest.slice(0, next);
    assert.ok(body.includes('set = { POSTAL_SOCKET = "" }'));
  });
});
