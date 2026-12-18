/** The three pieces that blank `POSTAL_SOCKET` in an agent's shell, each run or read as its harness would (design §5). */
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { pathToFileURL } from "node:url";
import { isJsonObject } from "../client/protocol.ts";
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

/** What the extension left after a load: the kept value and the process's own. */
interface Load {
  kept: unknown;
  environment: unknown;
  postal: unknown;
}

/**
 * Loads the pi extension twice in one fresh `node`, as pi does on `/new`, `/resume` and `/fork`: a distinct query string makes
 * the module run again. Between the loads, POSTAL_SOCKET is set to `/other`.
 */
function loadPiTwice(environment: Environment): Load[] {
  const url = pathToFileURL(PI).href;
  const script = `
    const loads = [];
    for (const query of ["?1", "?2"]) {
      const module = await import(${JSON.stringify(url)} + query);
      loads.push({ kept: globalThis.postalSocket, environment: process.env.POSTAL_SOCKET, postal: typeof module.default === "function" ? module.default() ?? "returns nothing" : "no function" });
      process.env.POSTAL_SOCKET = "/other";
    }
    console.log(JSON.stringify(loads));`;
  const child = spawnSync(process.execPath, ["--input-type=module", "-e", script], {
    env: { PATH: process.env["PATH"], ...environment },
  });
  assert.ifError(child.error);
  assert.equal(child.status, 0, child.stderr.toString());
  const loads: unknown = JSON.parse(child.stdout.toString());
  assert.ok(Array.isArray(loads) && loads.every((load) => isJsonObject(load)));
  return loads.map((load) => ({
    kept: load["kept"],
    environment: load["environment"],
    postal: load["postal"],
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
  void test("blanks POSTAL_SOCKET and keeps its first value in postalSocket, over a second load", () => {
    const loads = loadPiTwice({ POSTAL_SOCKET: "/run/x.sock" });
    const after = { kept: "/run/x.sock", environment: "", postal: "returns nothing" };
    assert.deepEqual(loads, [after, after]);
  });

  void test("keeps an empty value when POSTAL_SOCKET is unset", () => {
    const after = { kept: "", environment: "", postal: "returns nothing" };
    assert.deepEqual(loadPiTwice({}), [after, after]);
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
