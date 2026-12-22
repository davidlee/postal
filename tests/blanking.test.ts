/** What `harness/` gives each harness, run or read as the harness would: the pieces that blank `POSTAL_SOCKET`, and postal's server and hooks. */
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { pathToFileURL } from "node:url";
import { isJsonObject } from "../client/protocol.ts";
import { runScript, startBroker } from "../client/testing.ts";
import { TOOLS } from "../client/tools.ts";
import type { Environment } from "./testing.ts";

const ROOT = resolve(import.meta.dirname, "..");
const CLAUDE = join(ROOT, "harness/claude/settings.json");
const CLAUDE_SERVERS = join(ROOT, "harness/claude/claude.json");
const CODEX = join(ROOT, "harness/codex/config.toml");
const CODEX_HOOKS = join(ROOT, "harness/codex/hooks.json");
const PI = join(ROOT, "harness/pi/postal.ts");

function readJson(path: string): Record<string, unknown> {
  const value: unknown = JSON.parse(readFileSync(path, "utf8"));
  assert.ok(isJsonObject(value), path);
  return value;
}

/** The hook commands of a fragment for an event. No entry has a matcher, so the harness runs all of them. */
function hookCommands(fragment: string, event: string): string[] {
  const hooks = readJson(fragment)["hooks"];
  assert.ok(isJsonObject(hooks));
  const entries: unknown = hooks[event];
  assert.ok(Array.isArray(entries), event);
  return entries.flatMap((entry: unknown) => {
    assert.ok(isJsonObject(entry) && !("matcher" in entry), "no matcher");
    assert.ok(Array.isArray(entry["hooks"]));
    return entry["hooks"].map((hook: unknown) => {
      assert.ok(isJsonObject(hook) && hook["type"] === "command");
      assert.ok(typeof hook["command"] === "string");
      return hook["command"];
    });
  });
}

/** The fragment's one command that writes Claude's environment file. */
function blankingCommand(): string {
  const [command, ...others] = hookCommands(CLAUDE, "SessionStart").filter((text) =>
    text.includes("CLAUDE_ENV_FILE"),
  );
  assert.ok(command !== undefined && others.length === 0, "one blanking command");
  return command;
}

/** A directory of its own for each test. */
function place(t: TestContext): string {
  const directory = mkdtempSync("/tmp/postal-blanking-");
  t.after(() => {
    rmSync(directory, { recursive: true, force: true });
  });
  return directory;
}

/** A home that has postal where `docs/install.md` puts it. */
function installedHome(t: TestContext): string {
  const home = place(t);
  mkdirSync(join(home, ".local/lib"), { recursive: true });
  symlinkSync(ROOT, join(home, ".local/lib/postal"));
  return home;
}

/** Runs a command to its end, as a harness would: without arguments of the test's own, and without output. */
function runSilently(
  command: string,
  args: readonly string[],
  directory: string,
  environment: Environment,
): void {
  const child = spawnSync(command, args, {
    cwd: directory,
    env: { PATH: process.env["PATH"], ...environment },
    input: "",
  });
  assert.ifError(child.error);
  assert.equal(child.status, 0, child.stderr.toString());
  assert.equal(child.stdout.toString() + child.stderr.toString(), "");
}

/** Runs the blanking command with `sh -c`, as Claude runs a command hook. */
function runHook(directory: string, environment: Environment): void {
  runSilently("sh", ["-c", blankingCommand()], directory, environment);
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

/** What each of the four events asks of the stub broker first, and the timeout (s) that the harness gives the hook. */
const HOOK_EVENTS = [
  { event: "SessionStart", first: "report-conversation", timeout: undefined },
  { event: "UserPromptSubmit", first: "report-turn", timeout: undefined },
  { event: "Stop", first: "stop-check", timeout: 5 },
  { event: "Interrupt", first: "report-interrupt", timeout: 2 },
] as const;

/** The `timeout` of the fragment's one postal-hook.ts command for an event (RV-042 F-23). */
function hookTimeout(fragment: string, event: string): unknown {
  const hooks = readJson(fragment)["hooks"];
  assert.ok(isJsonObject(hooks));
  const entries: unknown = hooks[event];
  assert.ok(Array.isArray(entries));
  const found = entries.flatMap((entry: unknown): Record<string, unknown>[] => {
    assert.ok(isJsonObject(entry) && Array.isArray(entry["hooks"]));
    return entry["hooks"].flatMap((hook: unknown) =>
      isJsonObject(hook) &&
      typeof hook["command"] === "string" &&
      hook["command"].includes("postal-hook.ts")
        ? [hook]
        : [],
    );
  });
  assert.equal(found.length, 1, event);
  return found[0]?.["timeout"];
}

/**
 * Each of the fragment's "SessionStart", "UserPromptSubmit", "Stop" and "Interrupt" hooks, run by sh from a home laid out
 * as installed, reports to the stub broker what its event is for, and the shipped timeouts are Stop 5 s and Interrupt 2 s
 * (RV-042 F-23, RV-045 F-14).
 */
function checkHooksRunFromTheHome(fragment: string): void {
  for (const { event, first, timeout } of HOOK_EVENTS) {
    void test(`its ${event} hook runs postal-hook.ts from the home`, async (t) => {
      assert.equal(hookTimeout(fragment, event), timeout);
      const broker = await startBroker(t);
      const home = installedHome(t);
      const commands = hookCommands(fragment, event).filter((text) =>
        text.includes("postal-hook.ts"),
      );
      assert.equal(commands.length, 1);
      const hook = spawn("sh", ["-c", ...commands], {
        env: {
          PATH: process.env["PATH"],
          HOME: home,
          POSTAL_SOCKET: broker.socketPath,
          POSTAL_RUN: "run",
        },
        stdio: ["pipe", "inherit", "inherit"],
      });
      t.after(() => hook.kill("SIGKILL"));
      hook.stdin.end(
        JSON.stringify({
          hook_event_name: event,
          session_id: "s1",
          transcript_path: "/s1.jsonl",
          turn_id: "t1",
        }),
      );
      const connection = await broker.connection();
      await connection.accept();
      const report = await connection.message();
      assert.equal(report["type"], first);
      connection.answer(report, event === "Stop" ? { hold: false, pending: false } : {});
      await connection.ended;
    });
  }
}

void describe("harness/claude/settings.json", () => {
  void test("its blanking SessionStart hook, run by sh, appends export POSTAL_SOCKET= to CLAUDE_ENV_FILE", (t) => {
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
    void test(`its blanking hook does nothing when CLAUDE_ENV_FILE is ${name}`, (t) => {
      const directory = place(t);
      runHook(directory, environment);
      assert.deepEqual(readdirSync(directory), []);
    });
  }

  checkHooksRunFromTheHome(CLAUDE);
});

void describe("harness/claude/claude.json", () => {
  void test("its server starts from the home, when Claude has expanded ${HOME}", (t) => {
    const servers = readJson(CLAUDE_SERVERS)["mcpServers"];
    assert.ok(isJsonObject(servers) && isJsonObject(servers["postal"]));
    assert.deepEqual(Object.keys(servers), ["postal"]);
    const { command, args } = servers["postal"];
    assert.ok(command === "node" && Array.isArray(args));
    const home = installedHome(t);
    const expanded = args.map((arg) => String(arg).replace("${HOME}", home));
    assert.deepEqual(expanded.slice(1), ["--harness", "claude"]);
    runSilently(command, expanded, home, {});
  });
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
  /** The lines of a table, without comments. Node cannot read TOML. */
  function table(header: string): string[] {
    const lines = readFileSync(CODEX, "utf8").split("\n");
    const start = lines.indexOf(header);
    assert.notEqual(start, -1, header);
    const rest = lines.slice(start + 1);
    const next = rest.findIndex((line) => line.startsWith("["));
    const body = next === -1 ? rest : rest.slice(0, next);
    return body.filter((line) => line !== "" && !line.startsWith("#"));
  }

  void test("sets POSTAL_SOCKET empty in its shell_environment_policy table", () => {
    assert.deepEqual(table("[shell_environment_policy]"), ['set = { POSTAL_SOCKET = "" }']);
  });

  void test("its server is required, gets its three variables, and starts from the home", (t) => {
    const [command, args, ...others] = table("[mcp_servers.postal]");
    assert.equal(command, 'command = "sh"');
    const passedOn = 'env_vars = ["POSTAL_SOCKET", "POSTAL_RUN", "CODEX_HOME"]';
    assert.deepEqual(others, ["required = true", passedOn]);
    const list: unknown = JSON.parse(args?.replace("args = ", "") ?? "");
    assert.ok(Array.isArray(list) && list.length === 2);
    const [option, script] = list.map(String);
    assert.equal(option, "-c");
    assert.match(script ?? "", / --harness codex$/);
    const home = installedHome(t);
    runSilently("sh", ["-c", script ?? ""], home, { HOME: home });
  });

  void test("has no hooks: they are in hooks.json (RV-032 F-8)", () => {
    const lines = readFileSync(CODEX, "utf8").split("\n");
    assert.deepEqual(
      lines.filter((line) => line.startsWith("[")),
      ["[shell_environment_policy]", "[mcp_servers.postal]"],
    );
  });
});

void describe("harness/codex/hooks.json", () => {
  void test("has only the SessionStart, UserPromptSubmit, Stop and Interrupt hooks, each the command of Claude's", () => {
    const hooks = readJson(CODEX_HOOKS)["hooks"];
    assert.ok(isJsonObject(hooks));
    assert.deepEqual(Object.keys(hooks), ["SessionStart", "UserPromptSubmit", "Stop", "Interrupt"]);
    for (const event of Object.keys(hooks)) {
      const claude = hookCommands(CLAUDE, event).filter((text) => text.includes("postal-hook.ts"));
      assert.deepEqual(hookCommands(CODEX_HOOKS, event), claude);
    }
  });

  checkHooksRunFromTheHome(CODEX_HOOKS);
});
