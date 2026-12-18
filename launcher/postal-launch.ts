/**
 * The stub launcher, a model for real ones: `node launcher.ts NAME COMMAND [ARGUMENT...]` registers the launch with the
 * broker if it can, and replaces itself with COMMAND in every case (design.md, "What a launcher must do").
 */
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  accessSync,
  chmodSync,
  constants,
  mkdirSync,
  readFileSync,
  readlinkSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
  writeSync,
} from "node:fs";
import { basename } from "node:path";

/** What only tests change. Nothing outside the code can: no variable and no argument. */
export interface Settings {
  /** In milliseconds: how long to wait for each program that is asked, `zmx` and `git`. */
  limit: number;
  /** Where the proc file system is mounted. */
  proc: string;
}

export const DEFAULTS: Settings = { limit: 5000, proc: "/proc" };

/** The longest path that Linux allows for a Unix socket, in bytes. */
const SOCKET_PATH_LIMIT = 107;

/** Starts COMMAND, an absolute path, as the harness NAME (such as `claude`) in place of this process. Never returns. */
export function launch(
  name: string,
  command: readonly string[],
  settings: Partial<Settings> = {},
): never {
  const environment = without(process.env, ["POSTAL_SOCKET", "POSTAL_RUN"]);
  try {
    const runtime = messagingRuntimeDirectory(process.env);
    if (runtime !== undefined) {
      const { socket, run } = register(name, runtime, { ...DEFAULTS, ...settings });
      environment["POSTAL_SOCKET"] = socket;
      environment["POSTAL_RUN"] = run;
    }
  } catch (error) {
    // Nothing is half-registered that the harness could see: the variables are set only here, after a success.
    complain(`no messaging: ${describe(error)}`);
  }
  return start(command, environment);
}

/** Step 1: the runtime directory if this launch should have messaging, else undefined. */
function messagingRuntimeDirectory(environment: NodeJS.ProcessEnv): string | undefined {
  const session = environment["ZMX_SESSION"] ?? "";
  // Set but blank means that an agent started this harness (DEC-003, DEC-009).
  if (session === "" || environment["POSTAL_SOCKET"] !== undefined) {
    return undefined;
  }
  return runtimeDirectory(environment);
}

/** The broker's rule, `runtime-directory` in broker/runtime-files.lisp. */
function runtimeDirectory(environment: NodeJS.ProcessEnv): string | undefined {
  const own = nonEmpty(environment["POSTAL_RUNTIME_DIR"]);
  const xdg = nonEmpty(environment["XDG_RUNTIME_DIR"]);
  const directory = own ?? (xdg === undefined ? undefined : `${withoutLastSlash(xdg)}/postal`);
  if (directory?.startsWith("/") === false) {
    throw new Error(`the runtime directory ${directory} is not an absolute path`);
  }
  return directory === undefined ? undefined : withoutLastSlash(directory);
}

/** Steps 2 to 5: gives the harness its socket and run, or throws. */
function register(
  name: string,
  runtime: string,
  { limit, proc }: Settings,
): { socket: string; run: string } {
  // Step 2: the launch ID.
  requireOwnPidNamespace(proc);
  const session = findSession(process.env["ZMX_SESSION"] ?? "", ancestors(proc), limit);
  const id = launchId(session);
  // Not `join`, which would change a path with `..`: the broker does not, and paths must be the same.
  const socket = `${runtime}/launches/${id}/postal.sock`;
  if (Buffer.byteLength(socket) > SOCKET_PATH_LIMIT) {
    throw new Error(`the socket path ${socket} is ${String(Buffer.byteLength(socket))} bytes`);
  }

  // Step 3: the directories.
  for (const directory of ["", "/registrations", "/launches", `/launches/${id}`]) {
    ensureDirectory(`${runtime}${directory}`);
  }

  // Step 4: the registration.
  const run = randomUUID();
  const registration = {
    version: 1,
    run,
    boot: readFileSync(`${proc}/sys/kernel/random/boot_id`, "utf8").trimEnd(),
    pid_namespace: pidNamespace(proc),
    start_ticks: session.startTicks,
    ...projectAndWorktree(limit),
    harness: name,
    confinement: "unjailed", // The stub has no jail, so the harness sees the path as we do.
  };
  checkAgainstBroker(registration);
  writeRegistration(`${runtime}/registrations`, id, run, registration);

  // Step 5. A launcher with a jail mounts the launch's directory here, and gives the path inside the jail.
  return { socket, run };
}

/**
 * Step 6: the harness takes our place and keeps our pid, so a session that started with us ends with it. Node leaves
 * SIGPIPE and SIGXFSZ ignored for the harness, which a launcher in another language need not do.
 */
function start(command: readonly string[], environment: NodeJS.ProcessEnv): never {
  const [path = ""] = command;
  try {
    if (process.execve === undefined) {
      throw new Error("process.execve needs Node 22.15 or newer");
    }
    accessSync(path, constants.X_OK); // Most failures show here. One of execve itself aborts Node.
    process.execve(path, [...command], environment);
  } catch (error) {
    complain(`cannot start ${path}: ${describe(error)}`);
  }
  return process.exit(127);
}

// Asking programs

interface Answer {
  stdout: string;
  stderr: string;
  status: number;
}

/** Runs PROGRAM, killing it after LIMIT. Throws unless it ended by itself, and says which program it was. */
function ask(
  program: string,
  args: string[],
  limit: number,
  env: NodeJS.ProcessEnv = process.env,
): Answer {
  const result = spawnSync(program, args, {
    env,
    encoding: "utf8",
    timeout: limit,
    killSignal: "SIGKILL",
  });
  if (result.error !== undefined) {
    throw result.error; // Its message names the program: "spawnSync zmx ETIMEDOUT".
  }
  if (result.status === null) {
    throw new Error(`${program} ended with ${String(result.signal)}`);
  }
  return { stdout: result.stdout, stderr: result.stderr, status: result.status };
}

/** `zmx list`, whose pid column names the process that zmx started. */
interface Session {
  pid: string;
  created: string;
  name: string;
  /** Of that process, from the same read as its ancestry. */
  startTicks: number;
}

const SESSION_LINE = /^(?:  |→ )name=([^\t]*)\tpid=([1-9]\d*)\tclients=\d+\tcreated=(\d+)\t/;

/** Step 2. The name alone is not enough: a shell can carry the variables of another session or zmx directory. */
function findSession(name: string, ancestry: Map<number, number>, limit: number): Session {
  const { stdout, status } = ask("zmx", ["list"], limit);
  if (status !== 0) {
    throw new Error(`zmx list exited with ${String(status)}`);
  }
  for (const line of stdout.split("\n")) {
    const [, found, pid = "", created = ""] = SESSION_LINE.exec(line) ?? [];
    const startTicks = ancestry.get(Number(pid));
    if (found === name && startTicks !== undefined) {
      return { name, pid, created, startTicks };
    }
  }
  throw new Error(`zmx list has no session ${name} with this process or an ancestor of it`);
}

/** The broker's rule for a launch ID (broker/core/launch-id.lisp). */
function launchId({ name, pid, created }: Session): string {
  if (!/^[\w-][\w.-]*$/.test(name)) {
    throw new Error(`${name} is not a safe name for a launch ID`);
  }
  return `${name}@${pid}-${created}`;
}

/** Step 4's git part. Never guesses: a wrong worktree would put the launch in a wrong group. */
function projectAndWorktree(limit: number): { project: string; worktree: string } {
  // GIT_DIR and GIT_WORK_TREE could name another repository than the one we are in.
  const env = { ...without(process.env, ["GIT_DIR", "GIT_WORK_TREE"]), LC_ALL: "C" };
  const args = ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir"];
  const { stdout, stderr, status } = ask("git", args, limit, env);
  // Without "(or any", older versions of git mean a worktree whose repository has gone.
  if (status !== 0 && stderr.startsWith("fatal: not a git repository (or any")) {
    return { project: basename(process.cwd()), worktree: process.cwd() };
  }
  const [worktree, common, ...rest] = stdout.trimEnd().split("\n");
  if (status !== 0 || worktree === undefined || common === undefined || rest.length > 0) {
    throw new Error(
      `git rev-parse gave no worktree and common directory (exit ${String(status)}): ${stderr}${stdout}`,
    );
  }
  return { project: basename(common.replace(/\/\.git$/, "")), worktree };
}

// The proc file system

/** Pids mean something only within one PID namespace, and `/proc` may belong to another one. */
function requireOwnPidNamespace(proc: string): void {
  const status = readFileSync(`${proc}/self/status`, "utf8");
  if (!/^NSpid:\t\d+$/m.test(status)) {
    throw new Error(`${proc}/self/status has no NSpid line with one number`);
  }
}

function pidNamespace(proc: string): number {
  const link = readlinkSync(`${proc}/self/ns/pid`);
  const number = /^pid:\[(\d+)\]$/.exec(link)?.[1];
  if (number === undefined) {
    throw new Error(`${proc}/self/ns/pid is ${link}, not pid:[NUMBER]`);
  }
  return Number(number);
}

/** The start time of this process and of each of its ancestors, by pid. */
function ancestors(proc: string): Map<number, number> {
  const startTicks = new Map<number, number>();
  let pid = process.pid;
  while (pid > 0 && !startTicks.has(pid)) {
    const stat = readStat(proc, pid);
    if (stat === undefined) {
      break; // /proc may hide the processes of other users.
    }
    startTicks.set(pid, stat.startTicks);
    pid = stat.parent;
  }
  return startTicks;
}

/** Fields 4 and 22 of `/proc/PID/stat`, counted after the last `)`: a process chooses its own name, `)` included. */
function readStat(proc: string, pid: number): { parent: number; startTicks: number } | undefined {
  let text: string;
  try {
    text = readFileSync(`${proc}/${String(pid)}/stat`, "latin1");
  } catch {
    return undefined;
  }
  const fields = /^ \S+ (\d+) (?:\S+ ){17}(\d+) /.exec(text.slice(text.lastIndexOf(")") + 1));
  return fields === null ? undefined : { parent: Number(fields[1]), startTicks: Number(fields[2]) };
}

// Files

/** Creates what is missing with mode 0700, whatever the umask, and leaves what exists as it is. */
function ensureDirectory(path: string): void {
  try {
    mkdirSync(path, { mode: 0o700 });
    chmodSync(path, 0o700); // The umask does not apply to it.
  } catch (error) {
    if (!isError(error, "EEXIST")) {
      throw error;
    }
    if (!statSync(path).isDirectory()) {
      throw new Error(`${path} is not a directory`);
    }
  }
}

/** Writes the file under a name that starts with `.`, which the broker skips, and then renames it into place. */
function writeRegistration(directory: string, id: string, run: string, registration: object): void {
  const temporary = `${directory}/.${id}.${run}.json`;
  try {
    writeFileSync(temporary, JSON.stringify(registration), { flag: "wx", mode: 0o600 });
    chmodSync(temporary, 0o600);
    renameSync(temporary, `${directory}/${id}.json`);
  } catch (error) {
    rmSync(temporary, { force: true });
    throw error;
  }
}

/** The rules of `parse-registration` (broker/core/registration.lisp) that the launcher can break. */
function checkAgainstBroker(fields: { harness: string; project: string; worktree: string }): void {
  if (!/^[a-z][a-z0-9-]{0,31}$/.test(fields.harness)) {
    throw new Error(`the harness name ${fields.harness} is not allowed`);
  }
  if (!/^.{0,200}$/su.test(fields.project)) {
    throw new Error("the project name has more than 200 characters");
  }
  if (!fields.worktree.startsWith("/")) {
    throw new Error(`the worktree ${fields.worktree} is not an absolute path`);
  }
  if (/\p{Cc}/u.test(fields.project + fields.worktree)) {
    throw new Error("the project or the worktree has a control character");
  }
}

// Small things

function withoutLastSlash(path: string): string {
  return path.replace(/\/+$/, "");
}

function nonEmpty(value: string | undefined): string | undefined {
  return value === undefined || value === "" ? undefined : value;
}

function without(environment: NodeJS.ProcessEnv, names: string[]): NodeJS.ProcessEnv {
  return Object.fromEntries(Object.entries(environment).filter(([name]) => !names.includes(name)));
}

function isError(error: unknown, code: string): boolean {
  return error instanceof Error && "code" in error && error.code === code;
}

/** One line. */
function describe(error: unknown): string {
  return (error instanceof Error ? error.message : String(error)).replaceAll(/\s+/g, " ").trim();
}

/** A standard error that cannot be written must not hold up the harness. */
function complain(message: string): void {
  try {
    writeSync(2, `postal: ${message}\n`);
  } catch {
    // Nobody is listening.
  }
}

if (import.meta.main) {
  const [name = "", ...command] = process.argv.slice(2);
  launch(name, command);
}
