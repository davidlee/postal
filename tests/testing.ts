/** Helpers for the tests that start the launcher: a small host of their own, with a fake `zmx`, sessions and a broker. */
import assert from "node:assert/strict";
import { execFileSync, spawn, type ChildProcessWithoutNullStreams } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  chmodSync,
  closeSync,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readFileSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";
import type { TestContext } from "node:test";
import { isJsonArray, isJsonObject, type Wake, type WakeOutcome } from "../client/protocol.ts";
import {
  Arrivals,
  runNode,
  sleep,
  spawnNode,
  within,
  type Child,
  type Message,
} from "../client/testing.ts";
import type { Settings } from "../launcher/postal-launch.ts";

export type Environment = Record<string, string>;

const REPOSITORY = resolve(import.meta.dirname, "..");
const CLI = join(REPOSITORY, "cli/postal.ts");
const FAKE_ZMX = join(import.meta.dirname, "zmx");
const RUNNER = join(REPOSITORY, "launcher/postal-run");
const SHIM = join(REPOSITORY, "launcher/postal-launch");
/** The program's code, which a test with its own settings imports. */
const PROGRAM = join(REPOSITORY, "launcher/postal-launch.ts");
const MCP_SERVER = join(REPOSITORY, "mcp/postal-mcp.ts");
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
export async function until(
  condition: () => boolean | Promise<boolean>,
  what: string,
): Promise<void> {
  let late = false;
  const poll = async (): Promise<void> => {
    while (!late && !(await condition())) {
      await sleep(10);
    }
  };
  try {
    await within(poll(), what);
  } finally {
    late = true;
  }
}

/** Waits until the launch has retired, with all of its files. The registration is the last to go. */
export async function retires(host: TestHost, id: string): Promise<void> {
  await until(() => !existsSync(host.registrationPath(id)), `${id} retires`);
  assert.notEqual(host.row(id)["retired_at"], null);
  assert.ok(!existsSync(host.launchDirectory(id)));
}

/** A process of the test, with a process group of its own, so that its children end with it. It prints JSON lines. */
export class TestProcess {
  readonly pid: number;
  /** The environment it was started with. */
  readonly environment: Environment;
  /** The exit code, or null after a signal, once all of its output has been read. */
  readonly ended: Promise<number | null>;
  /** What it wrote to standard error until now. */
  errors = "";
  readonly #child: ChildProcessWithoutNullStreams;
  /** Its messages, by the first name in each. So a test can wait for one kind and find the others later. */
  readonly #messages = new Map<string, Arrivals<Message>>();

  constructor(command: readonly string[], directory: string, environment: Environment) {
    const [program = "", ...rest] = command;
    this.#child = spawn(program, rest, { cwd: directory, env: environment, detached: true });
    this.environment = environment;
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
      const value: unknown = JSON.parse(line);
      assert.ok(isJsonObject(value), line);
      this.#arrivals(Object.keys(value)[0] ?? "").put(value);
    });
    assert.ok(this.#child.pid !== undefined, `${program} did not start`);
    this.pid = this.#child.pid;
  }

  #arrivals(kind: string): Arrivals<Message> {
    const arrivals = this.#messages.get(kind) ?? new Arrivals<Message>();
    this.#messages.set(kind, arrivals);
    return arrivals;
  }

  /** The next message whose first name is KIND. */
  async message(kind: string): Promise<Message> {
    const end = this.ended.then((code) => {
      throw new Error(`ended with ${String(code)} before a message ${kind}: ${this.errors}`);
    });
    return Promise.race([this.#arrivals(kind).next(`a message ${kind}`), end]);
  }

  /** Drops the messages of KIND that nobody has taken. */
  protected forget(kind: string): void {
    this.#messages.delete(kind);
  }

  write(line: string): void {
    this.#child.stdin.write(`${line}\n`);
  }

  /** Closes its input, which ends it. */
  finish(): Promise<number | null> {
    this.#child.stdin.end();
    return within(this.ended, "the process to end by itself");
  }

  /** Asks it to end, and gives its exit code. */
  stop(): Promise<number | null> {
    this.#child.kill("SIGTERM");
    return within(this.ended, "the process to stop");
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
export const SHELL_ADDS = new Set(["PWD", "SHLVL", "_"]);

/** What the stub harness was started with, without those. */
export interface Harness {
  pid: number;
  arguments: unknown;
  environment: Message;
}

const CREATED = "1797296380";

export interface Entry {
  name?: string;
  pid: number;
  created?: string;
  lead?: string;
  command?: string;
}

/** A session's line, as zmx 1.0.2 prints it. Its `project` label is always wrong: it keeps its first value. */
export function line({
  name = "postal.2",
  pid,
  created = CREATED,
  lead = "  ",
  command = "zsh",
}: Entry): string {
  return `${lead}name=${name}\tpid=${String(pid)}\tclients=1\tcreated=${created}\tcwd=file://host/home/\tcmd=${command}\tproject=label\tid=2\n`;
}

/** The launch ID of a session that `line` describes. */
export function launchId({ pid, name = "postal.2" }: Entry, created = CREATED): string {
  return `${name}@${String(pid)}-${created}`;
}

/** The process that zmx would have started for a session. It waits for `launch`, so that the fake list can name its pid. */
export class Session extends TestProcess {
  async launch(): Promise<Harness> {
    this.write("go");
    const { pid, arguments: given, environment } = await this.message("pid");
    assert.ok(typeof pid === "number" && isJsonObject(environment));
    const passedOn = Object.entries(environment).filter(([name]) => !SHELL_ADDS.has(name));
    return { pid, arguments: given, environment: Object.fromEntries(passedOn) };
  }

  /** Ends the harness, and leaves the shell that started it. Only for a session with a shell. */
  async endHarness(): Promise<void> {
    this.write("end");
    await this.message("ended");
    this.forget("state");
  }

  /** The next state of the harness's connection. */
  async state(): Promise<unknown> {
    return (await this.message("state"))["state"];
  }

  async connected(): Promise<void> {
    while ((await this.state()) !== "connected") {
      // Not yet.
    }
  }

  /** Lets the harness's adapter report a conversation, and gives what became of it: null, or the failure. */
  async report(conversation: string): Promise<unknown> {
    this.write(`report ${conversation}`);
    return (await this.message("report"))["failure"];
  }

  /** Runs a hook in the harness. */
  hook(conversation: string): Promise<Message> {
    this.write(`hook ${conversation}`);
    return this.message("hook");
  }

  /** The conversation of the next wake that the harness gets, or null for a wake without one. */
  async wake(): Promise<unknown> {
    return (await this.message("wake"))["wake"];
  }

  /** Chooses what the harness answers to a wake from now on. */
  async outcome(name: WakeOutcome["outcome"], reason = ""): Promise<void> {
    this.write(`outcome ${name} ${reason}`);
    await this.message("outcome");
  }

  /** The value that the command NAME gives. Rejects with its failure. */
  async #ask(name: string, ...words: string[]): Promise<Message> {
    this.write([name, ...words].join(" "));
    const { [name]: value, failure } = await this.message(name);
    if (!isJsonObject(value)) {
      throw new Error(String(failure));
    }
    return value;
  }

  /** Starts a turn as a hook does, the notice's report included, and gives the answer to the turn's report. */
  turn(conversation: string, turn: string): Promise<Message> {
    return this.#ask("turn", conversation, turn);
  }

  send(to: string, text: string): Promise<Message> {
    return this.#ask("send", to, text);
  }

  reply(delivery: string, text: string): Promise<Message> {
    return this.#ask("reply", delivery, text);
  }

  /** The deliveries that the harness's inbox shows. */
  async inbox(): Promise<Message[]> {
    const { deliveries } = await this.#ask("inbox");
    assert.ok(isJsonArray(deliveries) && deliveries.every(isJsonObject));
    return deliveries;
  }

  /** The state of the wake that a message of the harness has caused. The message has one recipient. */
  async wakeStatus(message: unknown): Promise<unknown> {
    const { deliveries } = await this.#ask("status", String(message));
    assert.ok(isJsonArray(deliveries) && deliveries.length === 1 && isJsonObject(deliveries[0]));
    return deliveries[0]["wake"];
  }
}

/** Starts a session that is the only one in the list of `zmx`, and its launcher. */
export async function launchListed(
  host: TestHost,
  { name = "postal.2", created = CREATED, ...options }: ListedOptions = {},
): Promise<{ session: Session; harness: Harness; id: string }> {
  const environment = { ZMX_SESSION: name, ...options.environment };
  const session = host.startSession({ ...options, environment });
  host.zmx(line({ name, pid: session.pid, created }));
  const id = launchId({ name, pid: session.pid }, created);
  return { session, harness: await session.launch(), id };
}

export interface ListedOptions extends SessionOptions {
  name?: string;
  created?: string;
}

/** What a client needs: the two variables of its harness. */
export interface Place {
  socketPath: string;
  run: string;
}

/** A session whose launcher has registered it. */
export interface Launched extends Place {
  session: Session;
  id: string;
}

export function placeOf({ environment }: Harness): Place {
  const { POSTAL_SOCKET: socketPath, POSTAL_RUN: run } = environment;
  assert.ok(typeof socketPath === "string" && typeof run === "string", "no messaging");
  return { socketPath, run };
}

export async function startLaunch(host: TestHost, options?: ListedOptions): Promise<Launched> {
  const { session, harness, id } = await launchListed(host, options);
  return { session, id, ...placeOf(harness) };
}

/** The real broker, and what `broker.lisp` adds to it. */
export class Broker extends TestProcess {
  /** The instances of the adapters attached to the launch, newest first. */
  async attached(id: string): Promise<string[]> {
    this.write(`attached ${id}`);
    const { attached } = await this.message("attached");
    assert.ok(Array.isArray(attached));
    return attached.map(String);
  }

  /** Lets it accept connections and answer nothing. Gives a function that ends this. Until then only `kill` ends it. */
  async hang(): Promise<() => void> {
    this.write("hang");
    await this.message("hangs");
    return () => {
      this.write("go on");
    };
  }
}

/** The MCP server, as a harness starts it. The test is its client, with one request at a time. */
export class McpServer extends TestProcess {
  #lastId = 0;

  /** Gives the result of one request. The next line must be its answer, so an answer too many fails the request after it. */
  async request(method: string, parameters: object = {}): Promise<Message> {
    this.#lastId += 1;
    const id = this.#lastId;
    this.write(JSON.stringify({ jsonrpc: "2.0", id, method, params: parameters }));
    const { result, ...rest } = await this.message("jsonrpc");
    assert.deepEqual(rest, { jsonrpc: "2.0", id });
    assert.ok(isJsonObject(result));
    return result;
  }

  /** Calls a tool, and gives the text that the agent reads. That of an error begins with `isError: `. */
  async call(tool: string, input: object = {}, meta: object = {}): Promise<string> {
    const result = await this.request("tools/call", { name: tool, arguments: input, _meta: meta });
    const { content, isError } = result;
    assert.ok(Array.isArray(content) && content.length === 1);
    const part: unknown = content[0];
    assert.ok(isJsonObject(part) && part["type"] === "text" && typeof part["text"] === "string");
    return `${isError === true ? "isError: " : ""}${part["text"]}`;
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
  /** With it, the harness can be woken. */
  needs?: Wake;
  command?: readonly string[];
  arguments?: string[];
  /** For this host's `postal-launch` from now on. */
  settings?: Partial<Settings>;
  /** What the session runs in place of the runner and the harness. */
  program?: readonly string[];
}

/** The shipped runner, which starts the harness after `postal-launch` from the host's PATH. */
function launcherCommand({
  harness = "claude",
  command = HARNESS,
  needs,
  arguments: rest = [],
}: SessionOptions): string[] {
  return [RUNNER, harness, ...command, ...(needs === undefined ? [] : ["--needs", needs]), ...rest];
}

/**
 * What the host's `postal-launch` runs: the real shim by its absolute path, never through a link, since the shim finds
 * `postal-launch.ts` beside its own path (RV-026 F-1). With settings, the same `main` called from a script, because the
 * program takes none.
 */
function launcherScript(settings: Partial<Settings> | undefined): string {
  if (settings === undefined) {
    return `#!/bin/sh\nexec ${shellWord(SHIM)} "$@"\n`;
  }
  const script = `import { main } from ${JSON.stringify(PROGRAM)}; process.exitCode = main(process.argv.slice(1), ${JSON.stringify(settings)});`;
  return `#!/bin/sh\nexec node --input-type=module-typescript --eval ${shellWord(script)} -- "$@"\n`;
}

/** TEXT as one word of sh. */
function shellWord(text: string): string {
  return `'${text.replaceAll("'", `'\\''`)}'`;
}

/** What the program alone did. */
export interface Outcome {
  status: number;
  stdout: string;
  stderr: string;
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
  /** Of every broker of this host. */
  readonly #database = `postal_test_${randomUUID().slice(-12)}`;
  #databaseExists = false;
  readonly #cleanups: (() => Promise<void> | void)[] = [];
  readonly #test: TestContext;

  constructor(t: TestContext) {
    this.#test = t;
    t.after(() => this.#cleanUp());
    this.#cleanups.push(() => {
      // A launcher that fails may leave a directory that cannot be read.
      execFileSync(ourProgram("chmod"), ["-R", "u+rwx", this.directory]);
      rmSync(this.directory, { recursive: true, force: true });
    });
    mkdirSync(this.bin);
    copyFileSync(FAKE_ZMX, join(this.bin, "zmx"));
    writeFileSync(join(this.bin, "sleep"), '#!/bin/sh\necho "sleep $1" > "$0.log"\n', {
      mode: 0o755,
    });
    for (const name of ["cat", "git"]) {
      symlinkSync(ourProgram(name), join(this.bin, name));
    }
    symlinkSync(process.execPath, join(this.bin, "node"));
    this.#installLauncher(undefined);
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

  /** Puts `postal-launch` on the PATH, with SETTINGS for every launch of this host from now on. */
  #installLauncher(settings: Partial<Settings> | undefined): void {
    const path = join(this.bin, "postal-launch");
    rmSync(path, { force: true });
    writeFileSync(path, launcherScript(settings), { mode: 0o755 });
  }

  /** Puts the real `jj` of our PATH on the launcher's PATH; a host has none until then. */
  linkJj(): void {
    symlinkSync(ourProgram("jj"), join(this.bin, "jj"));
  }

  /** Puts a shell script in the place of a program on the launcher's PATH, which may have had none (`jj`, the registry's). */
  replaceProgram(name: "git" | "jj" | "zmx" | "orrery-project-for", script: string): void {
    const path = join(this.bin, name);
    rmSync(path, { force: true });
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
    const changed = Object.entries({ ...this.environment, ...options.environment });
    const environment = Object.fromEntries(
      changed.filter((entry): entry is [string, string] => entry[1] !== undefined),
    );
    this.#checkEnvironment(environment);
    if (options.settings !== undefined) {
      this.#installLauncher(options.settings);
    }
    const script = `${options.before ?? ""}\n${options.shell === true ? BELOW_A_SHELL : AS_COMMAND}`;
    const shell = ourProgram("sh");
    const command = [shell, "-c", script, shell, ...(options.program ?? launcherCommand(options))];
    const session = new Session(command, options.directory ?? this.directory, environment);
    this.#cleanups.push(() => session.kill());
    return session;
  }

  /**
   * Runs `postal-launch ARGUMENTS` alone, as the session's own command, and gives what it did. Its output goes to files,
   * since a session's output is read as JSON lines; STDOUT may name another file, such as `/dev/full`. PREPARE runs once
   * the session's pid is known, before the program starts.
   */
  async runLauncher(
    launcherArguments: readonly string[],
    {
      stdout = join(this.directory, "stdout"),
      prepare,
      ...options
    }: SessionOptions & { stdout?: string; prepare?: (session: Session) => void } = {},
  ): Promise<Outcome & { session: Session }> {
    const stderr = join(this.directory, "stderr");
    const script = `exec postal-launch "$@" > ${shellWord(stdout)} 2> ${shellWord(stderr)}`;
    const shell = ourProgram("sh");
    const session = this.startSession({
      ...options,
      program: [shell, "-c", script, shell, ...launcherArguments],
    });
    this.zmx(line({ pid: session.pid }));
    prepare?.(session);
    session.write("go");
    const status = await session.ended;
    assert.ok(status !== null, "postal-launch ended by a signal");
    const read = (path: string): string =>
      path.startsWith(this.directory) ? readFileSync(path, "utf8") : "";
    return { status, stdout: read(stdout), stderr: read(stderr), session };
  }

  /** Starts `postal-mcp.ts --harness HARNESS` with the two variables of its launch and those of OTHERS, and nothing of ours. */
  startMcpServer(harness: string, { socketPath, run }: Place, others: Environment = {}): McpServer {
    const command = [process.execPath, MCP_SERVER, "--harness", harness];
    const environment = { ...others, POSTAL_SOCKET: socketPath, POSTAL_RUN: run };
    const server = new McpServer(command, this.directory, environment);
    this.#cleanups.push(() => server.kill());
    return server;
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

  /**
   * Starts the real broker on this host's runtime directory and a scratch database. After another one has ended, this is
   * a restart. The interval, in milliseconds, is the time between two checks.
   */
  async startBroker({
    checkInterval = 50,
    notify,
    referees = {},
  }: {
    checkInterval?: number;
    notify?: string;
    /** The referee registry: each name with the absolute path of its program. */
    referees?: Record<string, string>;
  } = {}): Promise<Broker> {
    this.#ensureDatabase();
    // PostgreSQL may hold the lock of a killed broker for a moment.
    const connections = `select count(*) from pg_stat_activity where datname = '${this.#database}'`;
    await until(() => query("postgres", connections) === "0", "the last broker's connection ends");
    const command = [
      ourProgram("sbcl"),
      "--noinform",
      "--non-interactive",
      "--load",
      join(import.meta.dirname, "broker.lisp"),
      "--load",
      join(REPOSITORY, "broker/scripts/start.lisp"),
    ];
    const broker = new Broker(command, this.directory, {
      ...databaseServer(),
      ...ourVariables("PATH", "HOME", "CL_SOURCE_REGISTRY"),
      PGDATABASE: this.#database,
      POSTAL_RUNTIME_DIR: this.runtime,
      POSTAL_CHECK_INTERVAL_MS: String(checkInterval),
      POSTAL_NOTIFY: notify ?? "",
      ...Object.fromEntries(
        Object.entries(referees).map(([name, path]) => [
          `POSTAL_REFEREE_${name.toUpperCase().replaceAll("-", "_")}`,
          path,
        ]),
      ),
    });
    this.#cleanups.push(() => broker.kill());
    await until(() => broker.errors.includes("the broker has started"), "the broker starts");
    return broker;
  }

  /** The CLI's environment: only PATH, HOME and the runtime directory, and never POSTAL_SOCKET. */
  #postalEnvironment(runtime: string): Record<string, string> {
    return {
      ...ourVariables("PATH", "HOME"),
      POSTAL_RUNTIME_DIR: runtime,
    };
  }

  /** Runs `node cli/postal.ts ARGUMENTS` with only PATH, HOME and the runtime directory. */
  async postal(
    args: readonly string[],
    { runtime = this.runtime, limit }: { runtime?: string; limit?: number } = {},
  ): Promise<Outcome> {
    const stdoutPath = join(this.directory, `postal-stdout-${randomUUID()}`);
    const descriptor = openSync(stdoutPath, "w");
    let ended: { code: number | null; output: string };
    try {
      ended = await runNode(this.#test, [CLI, ...args], {
        environment: this.#postalEnvironment(runtime),
        ...(limit === undefined ? {} : { limit }),
        stdout: descriptor,
      });
    } finally {
      closeSync(descriptor);
    }
    assert.ok(ended.code !== null, "postal ended by a signal");
    return { status: ended.code, stdout: readFileSync(stdoutPath, "utf8"), stderr: ended.output };
  }

  /** Spawns `node cli/postal.ts ARGUMENTS` as a line-reading child with the same environment as `postal`. */
  postalChild(
    t: TestContext,
    args: readonly string[],
    { runtime = this.runtime }: { runtime?: string } = {},
  ): Child {
    return spawnNode(t, [CLI, ...args], { environment: this.#postalEnvironment(runtime) });
  }

  /**
   * A recording notifier under `host.bin`, for `startBroker({ notify: path })`. Each call's arguments are appended
   * NUL-separated, followed by a record separator (0x1e); `calls()` decodes them.
   */
  recorder(): { path: string; calls(): string[][] } {
    const name = `notifier-${randomUUID()}`;
    const path = join(this.bin, name);
    const callsPath = join(this.directory, `${name}.calls`);
    const script = `#!/bin/sh
for arg in "$@"; do
  printf '%s\\0' "$arg" >> ${shellWord(callsPath)}
done
printf '\\036' >> ${shellWord(callsPath)}
`;
    writeFileSync(path, script, { mode: 0o755 });
    chmodSync(path, 0o755);
    const calls = (): string[][] => {
      if (!existsSync(callsPath)) {
        return [];
      }
      const data = readFileSync(callsPath, "utf8");
      if (data === "") {
        return [];
      }
      const records = data.split("\x1e");
      records.pop();
      return records.map((record) => {
        const args = record.split("\0");
        args.pop();
        return args;
      });
    };
    return { path, calls };
  }

  /**
   * A stub referee under `host.bin`, for `startBroker({ referees: { name: path } })`. It prints what `answer` last set
   * and then records the call, so `calls()` has only the runs that have answered. Without an answer it fails.
   */
  stubReferee(): {
    path: string;
    answer(answer: object): void;
    calls(): { reference: string; directory: string }[];
  } {
    const name = `referee-${randomUUID()}`;
    const path = join(this.bin, name);
    const answerPath = join(this.directory, `${name}.answer`);
    const callsPath = join(this.directory, `${name}.calls`);
    const script = `#!/bin/sh
cat ${shellWord(answerPath)} || exit 1
printf '%s\\t%s\\n' "$1" "$(pwd)" >> ${shellWord(callsPath)}
`;
    writeFileSync(path, script, { mode: 0o755 });
    chmodSync(path, 0o755);
    const answer = (value: object): void => {
      // A rename, so that a run never reads half an answer.
      writeFileSync(`${answerPath}.new`, JSON.stringify(value));
      renameSync(`${answerPath}.new`, answerPath);
    };
    const calls = (): { reference: string; directory: string }[] =>
      existsSync(callsPath)
        ? readFileSync(callsPath, "utf8")
            .split("\n")
            .filter((entry) => entry !== "")
            .map((entry) => {
              const [reference = "", directory = ""] = entry.split("\t");
              return { reference, directory };
            })
        : [];
    return { path, answer, calls };
  }

  /** Every public table's rows as one stable string, compared before and after read-only commands. */
  snapshot(): string {
    const tables = query(
      this.#database,
      "select table_name from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE' order by table_name",
    )
      .split("\n")
      .filter((table) => table !== "");
    return tables
      .map((table) => {
        const identifier = `"${table.replaceAll('"', '""')}"`;
        const rows = query(
          this.#database,
          `select coalesce(json_agg(t order by t::text), '[]'::json) from ${identifier} t`,
        );
        return `${table}: ${rows}`;
      })
      .join("\n");
  }

  #ensureDatabase(): void {
    if (!this.#databaseExists) {
      query("postgres", `create database ${this.#database}`);
      this.#databaseExists = true;
      this.#cleanups.push(() => {
        query("postgres", `drop database ${this.#database} with (force)`);
      });
    }
  }

  /** The launch's whole row in the database. */
  row(id: string): Message {
    const text = query(
      this.#database,
      `select row_to_json(launches) from launches where id = '${id}'`,
    );
    assert.notEqual(text, "", `${id} is not stored`);
    const value: unknown = JSON.parse(text);
    assert.ok(isJsonObject(value));
    return value;
  }

  /** The status of the wake of each turn notice of the rally, oldest first. */
  turnNoticeWakes(rally: string): string[] {
    const text = query(
      this.#database,
      `select w.status from messages m join deliveries d on d.message = m.id join wakes w on w.delivery = d.id
       where m.rally = '${rally}' and m.kind = 'turn-notice' order by m.sent_at, w.delivery`,
    );
    return text === "" ? [] : text.split("\n");
  }

  /** How many connections have a transaction open. A check has one for a moment. */
  openTransactions(): number {
    const others = "datname = current_database() and pid <> pg_backend_pid()";
    return Number(
      query(
        this.#database,
        `select count(*) from pg_stat_activity where ${others} and xact_start is not null`,
      ),
    );
  }
}

/** Where the throwaway PostgreSQL is. */
function databaseServer(): Environment {
  const server = ourVariables("PGHOST", "PGPORT", "PGUSER");
  assert.match(resolve(server["PGHOST"] ?? ""), /^\/tmp\//, "not the throwaway cluster");
  return server;
}

/** What the throwaway PostgreSQL answers to one statement. */
function query(database: string, statement: string): string {
  const command = ["-X", "--tuples-only", "--no-align", "--dbname", database];
  return execFileSync(ourProgram("psql"), [...command, "--command", statement], {
    env: databaseServer(),
    encoding: "utf8",
  }).trim();
}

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

/** Runs the real jj without the user's configuration. */
export function jj(directory: string, ...command: string[]): void {
  execFileSync(ourProgram("jj"), command, { cwd: directory, env: { JJ_CONFIG: "/dev/null" } });
}

/** Runs git with an invented identity and without the user's configuration. */
export function git(directory: string, ...command: string[]): void {
  const identity = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"];
  execFileSync(ourProgram("git"), [...identity, ...command], {
    cwd: directory,
    env: { GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_SYSTEM: "/dev/null" },
  });
}
