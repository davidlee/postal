/** The runner `launcher/postal-run`, with a fake `postal-launch` first on PATH and a stub harness that reports what it got. */
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { isJsonObject } from "../client/protocol.ts";
import type { Message } from "../client/testing.ts";
import { SHELL_ADDS, type Environment } from "./testing.ts";

const RUNNER = resolve(import.meta.dirname, "..", "launcher", "postal-run");

/** The fake: records its arguments and environment beside itself, then gives the result in `result.json`. */
const FAKE = `#!${process.execPath}
const { readFileSync, writeFileSync } = require("node:fs");
const { join } = require("node:path");
writeFileSync(join(__dirname, "record.json"), JSON.stringify({ argv: process.argv.slice(2), environment: process.env }));
const { stdout, stderr, status } = JSON.parse(readFileSync(join(__dirname, "result.json"), "utf8"));
process.stderr.write(Buffer.from(stderr, "base64"));
process.stdout.write(stdout);
process.exitCode = status;
`;

/** The stub harness: prints its pid, arguments and environment. */
const HARNESS = `console.log(JSON.stringify({ pid: process.pid, argv: process.argv.slice(2), environment: process.env }));`;

/** What `postal-launch` does in a test: its stdout, its stderr bytes, its exit code. */
interface Result {
  stdout?: string;
  stderr?: Buffer;
  status?: number;
}

/** What a program got, as it reported it. */
interface Received {
  pid: unknown;
  argv: unknown;
  environment: Message;
}

interface Run {
  /** The runner's pid, its exit status and its stderr. */
  pid: number | undefined;
  status: number | null;
  stderr: Buffer;
  /** What the harness got; undefined when it did not start. */
  harness: Received | undefined;
  /** What postal-launch got; undefined when it was not called. */
  launch: Received | undefined;
}

const SOCKET = "/run/user/1000/postal/launches/a/postal.sock";
const RUN_ID = "4f0c8a52-1d4e-4c41-9a35-6a2f0b7c9e10";
const SUCCESS: Result = {
  stdout: `POSTAL_SOCKET=${SOCKET}\nPOSTAL_RUN=${RUN_ID}\nPOSTAL_LAUNCH=/x\n`,
};
const INHERITED: Environment = { POSTAL_SOCKET: "/old/postal.sock", POSTAL_RUN: "old-run" };

/** A directory of its own for each test: `bin/` holds the fake, when there is one, and is the whole PATH. */
function place(t: TestContext): string {
  const directory = mkdtempSync("/tmp/postal-run-");
  t.after(() => {
    rmSync(directory, { recursive: true, force: true });
  });
  mkdirSync(join(directory, "bin"));
  writeFileSync(join(directory, "harness.js"), HARNESS);
  return directory;
}

function installFake(
  directory: string,
  { stdout = "", stderr = Buffer.alloc(0), status = 0 }: Result,
): void {
  writeFileSync(join(directory, "bin", "postal-launch"), FAKE, { mode: 0o755 });
  const result = { stdout, stderr: stderr.toString("base64"), status };
  writeFileSync(join(directory, "bin", "result.json"), JSON.stringify(result));
}

/** Without our shell's own additions, which no runner can avoid. */
function passedOn(environment: Message): Message {
  return Object.fromEntries(Object.entries(environment).filter(([name]) => !SHELL_ADDS.has(name)));
}

/** What a program reported, as JSON in TEXT. */
function received(text: string): Received {
  const value: unknown = JSON.parse(text);
  assert.ok(isJsonObject(value) && isJsonObject(value["environment"]), text);
  return { pid: value["pid"], argv: value["argv"], environment: value["environment"] };
}

/** Runs `postal-run` with RUNNER_ARGUMENTS, PATH being the fake's directory alone. */
function postalRun(
  directory: string,
  runnerArguments: string[],
  environment: Environment = {},
): Run {
  const child = spawnSync(RUNNER, runnerArguments, {
    cwd: directory,
    env: { PATH: join(directory, "bin"), ...environment },
  });
  assert.ifError(child.error);
  const output = child.stdout.toString();
  const record = join(directory, "bin", "record.json");
  return {
    pid: child.pid,
    status: child.status,
    stderr: child.stderr,
    harness: output === "" ? undefined : received(output),
    launch: existsSync(record) ? received(readFileSync(record, "utf8")) : undefined,
  };
}

/** Starts the stub harness through the runner, as `claude`, with ARGS. */
function start(directory: string, environment: Environment = {}, args: string[] = []): Run {
  const harness = [process.execPath, join(directory, "harness.js"), ...args];
  return postalRun(directory, ["claude", ...harness], environment);
}

/** The two variables the harness got, if any. */
function ours(run: Run): Message {
  assert.ok(run.harness !== undefined, "the harness started");
  const { environment } = run.harness;
  const names = ["POSTAL_SOCKET", "POSTAL_RUN"].filter((name) => name in environment);
  return Object.fromEntries(names.map((name) => [name, environment[name]]));
}

void describe("launcher/postal-run", () => {
  void test("gives postal-launch its environment unchanged, a blank POSTAL_SOCKET included", (t) => {
    const directory = place(t);
    installFake(directory, SUCCESS);
    const environment = { POSTAL_SOCKET: "", POSTAL_RUN: "outer", ZMX_SESSION: "s", ODD: "a b\nc" };
    const run = start(directory, environment);
    assert.ok(run.launch !== undefined);
    assert.deepEqual(run.launch.argv, ["claude"]);
    assert.deepEqual(passedOn(run.launch.environment), {
      PATH: join(directory, "bin"),
      ...environment,
    });
  });

  void test("sets both variables from a successful result and passes the arguments intact", (t) => {
    const directory = place(t);
    installFake(directory, SUCCESS);
    const args = ["a b", "", "*", "line\nbreak", "-n", "$HOME"];
    const run = start(directory, { KEPT: "yes" }, args);
    assert.equal(run.status, 0);
    assert.deepEqual(ours(run), { POSTAL_SOCKET: SOCKET, POSTAL_RUN: RUN_ID });
    assert.ok(run.harness !== undefined);
    assert.deepEqual(run.harness.argv, args);
    assert.equal(run.harness.environment["KEPT"], "yes");
  });

  const noResult: [string, Result | undefined][] = [
    ["a decline", { status: 1 }],
    ["a failure", { stderr: Buffer.from("postal-launch: no zmx\n"), status: 1 }],
    ["a missing postal-launch", undefined],
  ];
  for (const [name, result] of noResult) {
    void test(`starts the harness with neither variable after ${name}, removing any it inherited`, (t) => {
      const directory = place(t);
      if (result !== undefined) {
        installFake(directory, result);
      }
      assert.deepEqual(ours(start(directory)), {});
      assert.deepEqual(ours(start(directory, INHERITED)), {});
    });
  }

  void test("reports a missing postal-launch on stderr and still starts the harness", (t) => {
    const directory = place(t);
    const run = start(directory, INHERITED);
    assert.equal(run.status, 0);
    assert.match(run.stderr.toString(), /postal-launch/);
    assert.deepEqual(ours(run), {});
  });

  void test("does not evaluate a value: $(…) in a value stays text", (t) => {
    const directory = place(t);
    const marker = join(directory, "evaluated");
    const socket = `$(touch ${marker})`;
    installFake(directory, { stdout: `POSTAL_SOCKET=${socket}\nPOSTAL_RUN=\`touch ${marker}\`\n` });
    const run = start(directory);
    assert.deepEqual(ours(run), { POSTAL_SOCKET: socket, POSTAL_RUN: `\`touch ${marker}\`` });
    assert.equal(existsSync(marker), false);
  });

  void test("splits a line at the first =, so a value keeps its own first =", (t) => {
    const directory = place(t);
    installFake(directory, { stdout: "POSTAL_SOCKET=/a=b=c\nPOSTAL_RUN==run\n" });
    assert.deepEqual(ours(start(directory)), { POSTAL_SOCKET: "/a=b=c", POSTAL_RUN: "=run" });
  });

  void test("ignores unknown keys", (t) => {
    const directory = place(t);
    const stdout = `NEW_FIELD=1\nPOSTAL_SOCKET=${SOCKET}\nnot a key\nPOSTAL_RUN=${RUN_ID}\nPOSTAL_LATER=x\n`;
    installFake(directory, { stdout });
    const run = start(directory);
    assert.deepEqual(ours(run), { POSTAL_SOCKET: SOCKET, POSTAL_RUN: RUN_ID });
    assert.equal(run.harness?.environment["NEW_FIELD"], undefined);
  });

  const incomplete: [string, string][] = [
    ["without POSTAL_RUN", `POSTAL_SOCKET=${SOCKET}\n`],
    ["without POSTAL_SOCKET", `POSTAL_RUN=${RUN_ID}\n`],
    ["with an empty POSTAL_RUN", `POSTAL_SOCKET=${SOCKET}\nPOSTAL_RUN=\n`],
    ["with an empty POSTAL_SOCKET", `POSTAL_SOCKET=\nPOSTAL_RUN=${RUN_ID}\n`],
  ];
  for (const [name, stdout] of incomplete) {
    void test(`treats a result ${name} as a failure: unknown keys aside, neither variable`, (t) => {
      const directory = place(t);
      installFake(directory, { stdout });
      assert.deepEqual(ours(start(directory, INHERITED)), {});
    });
  }

  void test("gives neither variable for a complete result with a nonzero exit", (t) => {
    const directory = place(t);
    installFake(directory, { ...SUCCESS, status: 3 });
    assert.deepEqual(ours(start(directory, INHERITED)), {});
  });

  void test("lets postal-launch's stderr through byte for byte", (t) => {
    const directory = place(t);
    const stderr = Buffer.from([0x70, 0x6c, 0x0a, 0xff, 0xfe, 0x00, 0x1b, 0x5b, 0x6d, 0x20]);
    installFake(directory, { ...SUCCESS, stderr });
    const run = start(directory);
    assert.deepEqual(run.stderr, stderr);
    assert.deepEqual(ours(run), { POSTAL_SOCKET: SOCKET, POSTAL_RUN: RUN_ID });
  });

  void test("keeps its pid for the harness", (t) => {
    const directory = place(t);
    installFake(directory, SUCCESS);
    const run = start(directory);
    assert.equal(run.harness?.pid, run.pid);
  });

  for (const runnerArguments of [[], ["claude"]]) {
    void test(`exits 2 with ${String(runnerArguments.length)} of the two arguments it needs`, (t) => {
      const directory = place(t);
      installFake(directory, SUCCESS);
      const run = postalRun(directory, runnerArguments);
      assert.equal(run.status, 2);
      assert.match(run.stderr.toString(), /^postal-run: usage: /);
      assert.equal(run.launch, undefined);
      assert.equal(run.harness, undefined);
    });
  }
});
