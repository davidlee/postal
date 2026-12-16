/** Helpers for the tests that start the launcher: a small host of their own, with a fake `zmx`, sessions and a broker. */
import assert from "node:assert/strict";
import { execFileSync, spawn, type ChildProcessWithoutNullStreams } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";
import type { TestContext } from "node:test";
import { isJsonObject } from "../client/protocol.ts";
import { Arrivals, sleep, within, type Message } from "../client/testing.ts";
import type { Settings } from "./launcher.ts";

export type Environment = Record<string, string>;

const REPOSITORY = resolve(import.meta.dirname, "..");
const FAKE_ZMX = join(import.meta.dirname, "zmx");
const LAUNCHER = join(import.meta.dirname, "launcher.ts");
const HARNESS = [process.execPath, join(import.meta.dirname, "harness.ts")] as const;

/** The path of a program on our own PATH. */
function ourProgram(name: string): string {
  for (const directory of (process.env["PATH"] ?? "").split(":")) {
    const program = join(directory, name);
    if (existsSync(program)) {
      return program;
    }
  }
  throw new Error(`no ${name} on PATH`);
}

/** Waits until CONDITION holds. */
export async function until(condition: () => boolean, what: string): Promise<void> {
  let late = false;
  const poll = async (): Promise<void> => {
    while (!late && !condition()) {
      await sleep(10);
    }
  };
  try {
    await within(poll(), what);
  } finally {
    late = true;
  }
}

/** A process of the test, with a process group of its own, so that its children end with it. */
export class TestProcess {
  readonly pid: number;
  /** The exit code, or null after a signal, once all of its output has been read. */
  readonly ended: Promise<number | null>;
  /** What it wrote to standard error until now. */
  errors = "";
  readonly #child: ChildProcessWithoutNullStreams;
  readonly #lines = new Arrivals<string>();

  constructor(command: readonly string[], directory: string, environment: Environment) {
    const [program = "", ...rest] = command;
    this.#child = spawn(program, rest, { cwd: directory, env: environment, detached: true });
    this.ended = new Promise((resolve) => {
      this.#child.on("close", resolve);
    });
    this.#child.on("error", (error) => {
      this.errors += error.message;
    });
    this.#child.stdin.on("error", () => undefined); // It has ended.
    this.#child.stderr.setEncoding("utf8").on("data", (part: string) => {
      this.errors += part;
    });
    createInterface({ input: this.#child.stdout }).on("line", (line) => {
      this.#lines.put(line);
    });
    assert.ok(this.#child.pid !== undefined, `${program} did not start`);
    this.pid = this.#child.pid;
  }

  /** The next line of its output, a JSON object. */
  async message(what: string): Promise<Message> {
    const end = this.ended.then((code) => {
      throw new Error(`ended with ${String(code)} before ${what}: ${this.errors}`);
    });
    const value: unknown = JSON.parse(await Promise.race([this.#lines.next(what), end]));
    assert.ok(isJsonObject(value));
    return value;
  }

  write(line: string): void {
    this.#child.stdin.write(`${line}\n`);
  }

  /** Closes its input, which ends it. */
  finish(): Promise<number | null> {
    this.#child.stdin.end();
    return within(this.ended, "the process to end by itself");
  }

  /** Ends it and its children. While it has not been waited for, nobody else can have its pid. */
  async kill(): Promise<void> {
    if (this.#child.exitCode === null && this.#child.signalCode === null) {
      process.kill(-this.pid, "SIGKILL");
    }
    await within(this.ended, "the killed process to end");
  }
}

/** Variables that a session's shell sets for what it starts. */
const SHELL_ADDS = new Set(["PWD", "SHLVL", "_"]);

/** What the stub harness was started with, without those. */
export interface Harness {
  pid: number;
  arguments: unknown;
  environment: Message;
}

/** The process that zmx would have started for a session. It waits for `launch`, so that the fake list can name its pid. */
export class Session extends TestProcess {
  async launch(): Promise<Harness> {
    this.write("go");
    const { pid, arguments: given, environment } = await this.message("the harness starts");
    assert.ok(typeof pid === "number" && isJsonObject(environment));
    const passedOn = Object.entries(environment).filter(([name]) => !SHELL_ADDS.has(name));
    return { pid, arguments: given, environment: Object.fromEntries(passedOn) };
  }

  /** Ends the harness, and leaves the shell that started it. Only for a session with a shell. */
  async endHarness(): Promise<void> {
    this.write("end");
    while (!("ended" in (await this.message("the harness ends")))) {
      // States of its connection.
    }
  }

  async connected(): Promise<void> {
    while ((await this.message("the harness connects"))["state"] !== "connected") {
      // Not yet.
    }
  }
}

// A name that breaks whoever splits /proc/PID/stat at spaces, or at the first parenthesis.
const TAKE_A_BAD_NAME = `printf '%s' 'a) S 1 (' > /proc/self/comm`;

/** The session's command is the launcher itself, as with `zmx attach NAME launcher`. */
const AS_COMMAND = `read -r go; exec "$@"`;

/** The session is a shell. A second shell below it starts the launcher, as often as it is told to. */
const BELOW_A_SHELL = `
${TAKE_A_BAD_NAME}
"$0" -c '
  ${TAKE_A_BAD_NAME.replaceAll("'", `'\\''`)}
  while read -r go; do "$@"; echo "{\\"ended\\":$?}"; done
' sh "$@"
exit $?`;

export interface SessionOptions {
  shell?: boolean;
  /** Shell code that runs before the launcher. */
  before?: string;
  /** Where the harness starts. */
  directory?: string;
  /** Changes to the host's environment. An undefined variable is removed. */
  environment?: Record<string, string | undefined>;
  harness?: string;
  command?: readonly string[];
  arguments?: string[];
  settings?: Partial<Settings>;
}

/** The program, or with settings the same function called from a script, because the program takes none. */
function launcherCommand({
  harness = "claude",
  command = HARNESS,
  arguments: rest = [],
  settings,
}: SessionOptions): string[] {
  if (settings === undefined) {
    return [process.execPath, LAUNCHER, harness, ...command, ...rest];
  }
  const values = [harness, [...command, ...rest], settings].map((value) => JSON.stringify(value));
  const script = `import { launch } from ${JSON.stringify(LAUNCHER)}; launch(${values.join(", ")});`;
  return [process.execPath, "--input-type=module-typescript", "--eval", script];
}

/** A directory below /tmp with all that a launcher may reach: its PATH, a runtime directory, and what the fake zmx says. */
export class TestHost {
  readonly directory = realpathSync(mkdtempSync("/tmp/postal-launcher-"));
  readonly bin = join(this.directory, "bin");
  /** Its name has more bytes than characters. */
  readonly runtime = join(this.directory, "rün");
  /** All of a launcher's environment. Nothing comes from ours. */
  readonly environment: Environment = {
    PATH: this.bin,
    POSTAL_RUNTIME_DIR: this.runtime,
    ZMX_SESSION: "postal.2",
  };
  readonly #cleanups: (() => Promise<void> | void)[] = [];

  constructor(t: TestContext) {
    t.after(() => this.#cleanUp());
    this.#cleanups.push(() => {
      // A launcher that fails may leave a directory that cannot be read.
      execFileSync(ourProgram("chmod"), ["-R", "u+rwx", this.directory]);
      rmSync(this.directory, { recursive: true, force: true });
    });
    mkdirSync(this.bin);
    copyFileSync(FAKE_ZMX, join(this.bin, "zmx"));
    for (const name of ["cat", "git"]) {
      symlinkSync(ourProgram(name), join(this.bin, name));
    }
    this.zmx("");
  }

  /** In reverse order, and each one whatever became of the others. */
  async #cleanUp(): Promise<void> {
    const failures: unknown[] = [];
    for (const cleanUp of this.#cleanups.reverse()) {
      try {
        await cleanUp();
      } catch (error) {
        failures.push(error);
      }
    }
    assert.deepEqual(failures, []);
  }

  /** What `zmx list` prints, and the shell code that it runs then. */
  zmx(list: string, after = ""): void {
    writeFileSync(join(this.bin, "list"), list);
    writeFileSync(join(this.bin, "after"), after);
  }

  /** Puts a shell script in the place of a program on the launcher's PATH. */
  replaceProgram(name: "git" | "zmx", script: string): void {
    const path = join(this.bin, name);
    rmSync(path);
    writeFileSync(path, script);
    chmodSync(path, 0o755);
  }

  /**
   * Fails unless the only programs that a launcher can reach are this host's, with the fake `zmx` among them, and its runtime
   * directory is here too. The user's sessions are on the same machine, and even `zmx list` can destroy one that is starting.
   */
  #checkEnvironment(environment: Environment): void {
    assert.equal(environment["PATH"], this.bin, "PATH is not the host's own directory");
    const zmx = join(this.bin, "zmx");
    assert.ok(lstatSync(zmx).isFile(), "zmx is a link");
    assert.deepEqual(readFileSync(zmx), readFileSync(FAKE_ZMX), "zmx is not the fake");
    for (const name of ["POSTAL_RUNTIME_DIR", "XDG_RUNTIME_DIR"]) {
      const path = resolve(this.directory, environment[name] ?? "");
      assert.ok(`${path}/`.startsWith(`${this.directory}/`), `${name} is ${path}`);
    }
  }

  /** The only place that starts a launcher. */
  startSession(options: SessionOptions = {}): Session {
    const environment: Environment = {};
    for (const [name, value] of Object.entries({ ...this.environment, ...options.environment })) {
      if (value !== undefined) {
        environment[name] = value;
      }
    }
    this.#checkEnvironment(environment);
    const script = `${options.before ?? ""}\n${options.shell === true ? BELOW_A_SHELL : AS_COMMAND}`;
    const shell = ourProgram("sh");
    const command = [shell, "-c", script, shell, ...launcherCommand(options)];
    const session = new Session(command, options.directory ?? this.directory, environment);
    this.#cleanups.push(() => session.kill());
    return session;
  }

  launchDirectory(id: string): string {
    return join(this.runtime, "launches", id);
  }

  socketPath(id: string): string {
    return join(this.launchDirectory(id), "postal.sock");
  }

  /** The names in `registrations/`, temporary ones included. */
  registrations(): string[] {
    try {
      return readdirSync(join(this.runtime, "registrations"));
    } catch {
      return [];
    }
  }

  registrationPath(id: string): string {
    return join(this.runtime, "registrations", `${id}.json`);
  }

  registration(id: string): Message {
    const value: unknown = JSON.parse(readFileSync(this.registrationPath(id), "utf8"));
    assert.ok(isJsonObject(value));
    return value;
  }

  /** Makes a directory with a git repository that has one commit. */
  makeRepository(name: string): string {
    const directory = join(this.directory, name);
    mkdirSync(directory);
    git(directory, "init", "--quiet");
    git(directory, "commit", "--quiet", "--allow-empty", "--message", "first");
    return directory;
  }

  /** Starts the real broker on this host's runtime directory and a scratch database. */
  async startBroker(): Promise<TestProcess> {
    const server = ourVariables("PGHOST", "PGPORT", "PGUSER");
    assert.match(server["PGHOST"] ?? "", /^\/tmp\//, "not the throwaway cluster");
    const tools = { ...server, ...ourVariables("PATH") };
    const database = `postal_test_${randomUUID().slice(-12)}`;
    execFileSync(ourProgram("createdb"), [database], { env: tools });
    this.#cleanups.push(() => {
      execFileSync(ourProgram("dropdb"), ["--force", database], { env: tools });
    });
    const script = join(REPOSITORY, "broker/scripts/start.lisp");
    const command = [
      "--noinform",
      "--non-interactive",
      "--eval",
      END_WITH_THE_TEST,
      "--load",
      script,
    ];
    const broker = new TestProcess([ourProgram("sbcl"), ...command], this.directory, {
      ...tools,
      ...ourVariables("HOME", "CL_SOURCE_REGISTRY"),
      PGDATABASE: database,
      POSTAL_RUNTIME_DIR: this.runtime,
      POSTAL_CHECK_INTERVAL_MS: "50",
    });
    this.#cleanups.push(() => broker.kill());
    await until(() => broker.errors.includes("the broker has started"), "the broker starts");
    return broker;
  }
}

/** Ends the broker when its input closes, at the latest when the test's process ends. */
const END_WITH_THE_TEST = `(sb-thread:make-thread (lambda ()
  (read-line *standard-input* nil)
  (sb-ext:exit :code 99 :abort t)))`;

/** The named variables of our own environment. */
function ourVariables(...names: string[]): Environment {
  return Object.fromEntries(
    names.map((name) => {
      const value = process.env[name];
      assert.ok(
        value !== undefined && value !== "",
        `${name} is not set. Run the tests with \`just test-e2e\`.`,
      );
      return [name, value];
    }),
  );
}

/** Runs git with an invented identity and without the user's configuration. */
export function git(directory: string, ...command: string[]): void {
  const identity = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"];
  execFileSync(ourProgram("git"), [...identity, ...command], {
    cwd: directory,
    env: { GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_SYSTEM: "/dev/null" },
  });
}
