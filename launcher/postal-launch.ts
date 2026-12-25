/**
 * `postal-launch HARNESS [--jail-path DIR]` registers a launch with the broker, as steps 1 to 4 of the SL-003 design,
 * section 2, ask, and prints what its reader needs (SL-004 design, section 2; DEC-013). It starts nothing: `postal-run`
 * or the jail launcher starts the harness, and keeps the pid of the session's process.
 */
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  chmodSync,
  mkdirSync,
  readFileSync,
  readlinkSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
  writeSync,
} from "node:fs";
import { basename, dirname, resolve } from "node:path";
import { nonEmpty, runtimeDirectory, withoutLastSlash } from "../client/runtime-directory.ts";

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

const USAGE = "postal-launch HARNESS [--jail-path DIR]";

/** What a successful registration gives its reader. */
export interface Registered {
  socket: string; // as the harness sees it
  run: string;
  launchDirectory: string; // on the host
}

/**
 * The program: parses argv, calls register, prints, and returns the exit code. Registered: the three lines, 0. Declined
 * by step 1: nothing, 1. Failed: one line on stderr, 1. Usage: one line on stderr, 2.
 */
export function main(argv: readonly string[], settings: Partial<Settings> = {}): 0 | 1 | 2 {
  const request = parse(argv);
  if (typeof request === "string") {
    complain(`postal-launch: usage: ${USAGE}: ${request}`);
    return 2;
  }
  try {
    const registered = register(request.harness, request.jailPath, settings);
    if (registered === undefined) {
      return 1; // Nothing went wrong: the start is outside zmx, or nested in an agent's shell.
    }
    // Only now, with the registration in place, so that no reader sees half a result.
    const { socket, run, launchDirectory } = registered;
    const output = `POSTAL_SOCKET=${socket}\nPOSTAL_RUN=${run}\nPOSTAL_LAUNCH_DIR=${launchDirectory}\n`;
    if (writeSync(1, output) !== Buffer.byteLength(output)) {
      throw new Error("the result was not written whole");
    }
    return 0;
  } catch (error) {
    complain(`postal: no messaging: ${describe(error)}`);
    return 1;
  }
}

/** The harness and the jail path, or why ARGV is not `HARNESS [--jail-path DIR]`. */
function parse(
  argv: readonly string[],
): { harness: string; jailPath: string | undefined } | string {
  const [harness, ...options] = argv;
  if (harness === undefined) {
    return "no harness";
  }
  if (!isHarnessName(harness)) {
    return `the broker refuses the harness name ${harness}`;
  }
  const parsed = parseOptions(options);
  return typeof parsed === "string" ? parsed : { harness, ...parsed };
}

function parseOptions(options: readonly string[]): { jailPath: string | undefined } | string {
  const [option, jailPath, ...more] = options;
  if (option === undefined) {
    return { jailPath: undefined };
  }
  if (option !== "--jail-path") {
    return `unknown option ${option}`;
  }
  if (jailPath?.startsWith("/") !== true) {
    return `the jail path ${jailPath ?? "is missing and"} is not absolute`;
  }
  return more.length > 0 ? `unknown argument ${more.join(" ")}` : { jailPath };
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

/**
 * Steps 1 to 4. Undefined when step 1 declines; throws when a later step fails. With JAIL_PATH, the harness sees the
 * launch's directory there, and the registration says `jailed`.
 */
export function register(
  harness: string,
  jailPath: string | undefined,
  settings: Partial<Settings> = {},
): Registered | undefined {
  // Step 1.
  const runtime = messagingRuntimeDirectory(process.env);
  if (runtime === undefined) {
    return undefined;
  }
  const { limit, proc } = { ...DEFAULTS, ...settings };

  // Step 2: the launch ID.
  requireOwnPidNamespace(proc);
  const session = findSession(process.env["ZMX_SESSION"] ?? "", ancestors(proc), limit);
  const id = launchId(session);
  const { launchDirectory, socket } = launchPaths(runtime, id, jailPath);
  const run = randomUUID();
  checkValue("run", run, { path: false });

  // Step 3: the directories.
  for (const directory of ["", "/registrations", "/launches", `/launches/${id}`]) {
    ensureDirectory(`${runtime}${directory}`);
  }

  // Step 4: the registration.
  const registration = {
    version: 1,
    run,
    boot: readFileSync(`${proc}/sys/kernel/random/boot_id`, "utf8").trimEnd(),
    pid_namespace: pidNamespace(proc),
    start_ticks: session.startTicks,
    ...projectAndWorktree(limit),
    harness,
    confinement: jailPath === undefined ? "unjailed" : "jailed",
    send_cap: sendCap(process.env), // Undefined: JSON leaves the field out.
  };
  checkAgainstBroker(registration);
  writeRegistration(`${runtime}/registrations`, id, run, registration);
  return { socket, run, launchDirectory };
}

/**
 * The launch's own send cap, or undefined for the broker's default. The rule is that of `send_cap` in
 * broker/core/registration.lisp. A bad value is only reported: it must not cost the launch its messaging.
 */
function sendCap(environment: NodeJS.ProcessEnv): number | undefined {
  const value = nonEmpty(environment["POSTAL_SEND_CAP"]);
  if (value === undefined) {
    return undefined;
  }
  const cap = Number(value);
  if (/^[1-9]\d*$/.test(value) && cap <= 1000) {
    return cap;
  }
  complain(
    `postal: POSTAL_SEND_CAP is ${JSON.stringify(value)}, not a whole number from 1 to 1000, so the default cap applies`,
  );
  return undefined;
}

/**
 * The launch's directory and socket on the host, and the socket as the harness sees it. Checked before anything is made:
 * the runtime directory comes from the environment, and a newline in it would split a reader's line.
 */
function launchPaths(
  runtime: string,
  id: string,
  jailPath: string | undefined,
): { launchDirectory: string; socket: string } {
  // Not `join`, which would change a path with `..`: the broker does not, and paths must be the same.
  const launchDirectory = `${runtime}/launches/${id}`;
  const hostSocket = `${launchDirectory}/postal.sock`;
  const socket = jailPath === undefined ? hostSocket : `${withoutLastSlash(jailPath)}/postal.sock`;
  checkValue("runtime directory", runtime, { path: true });
  checkValue("launch directory", launchDirectory, { path: true });
  for (const path of [hostSocket, socket]) {
    checkValue("socket path", path, { path: true });
    if (Buffer.byteLength(path) > SOCKET_PATH_LIMIT) {
      throw new Error(`the socket path ${path} is ${String(Buffer.byteLength(path))} bytes`);
    }
  }
  return { launchDirectory, socket };
}

/** A value for a reader of `KEY=VALUE` lines: not empty, no control character, and a path must be absolute. */
function checkValue(what: string, value: string, { path }: { path: boolean }): void {
  if (value === "" || /\p{Cc}/u.test(value) || (path && !value.startsWith("/"))) {
    throw new Error(
      `the ${what} ${JSON.stringify(value)} is empty, has a control character or is not absolute`,
    );
  }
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

/** Step 4's project and worktree: the worktree as git and jj have it, the project as the registry declares it or else as they do. */
function projectAndWorktree(limit: number): { project: string; worktree: string } {
  const derived = derivedProjectAndWorktree(limit);
  return { ...derived, project: declaredProject(limit) ?? derived.project };
}

/** What the shared project registry may call a project: its rule for a name (orrery, docs/projects.md). */
const DECLARED_NAME = /^[a-z0-9_-]+\n$/;

/**
 * The name the shared project registry declares for the current directory, so that orrery, zmux and postal give one
 * repository one project (IMP-012). `orrery-project-for` answers, and reads a linked worktree back to its repository
 * itself. It is optional: where it is missing, fails, or prints anything but one name, there is no declared project,
 * and nothing is said.
 */
function declaredProject(limit: number): string | undefined {
  try {
    const { stdout, status } = ask("orrery-project-for", ["--field", "name", process.cwd()], limit);
    return status === 0 && DECLARED_NAME.test(stdout) ? stdout.trimEnd() : undefined;
  } catch {
    return undefined;
  }
}

/**
 * Step 4's git and jj part. Never guesses: a wrong worktree would put the launch in a wrong group, and the referee runs there.
 * Git first, which also knows a colocated jj workspace; where git knows no repository, the root of the jj workspace
 * (SL-008 design §9); where neither does, the current directory.
 */
function derivedProjectAndWorktree(limit: number): { project: string; worktree: string } {
  // GIT_DIR and GIT_WORK_TREE could name another repository than the one we are in. jj has no variable that does.
  const env = { ...without(process.env, ["GIT_DIR", "GIT_WORK_TREE"]), LC_ALL: "C" };
  const args = ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir"];
  const { stdout, stderr, status } = ask("git", args, limit, env);
  // Without "(or any", older versions of git mean a worktree whose repository has gone.
  if (status !== 0 && stderr.startsWith("fatal: not a git repository (or any")) {
    return (
      jjProjectAndWorktree(limit, env) ?? {
        project: basename(process.cwd()),
        worktree: process.cwd(),
      }
    );
  }
  const [worktree, common, ...rest] = stdout.trimEnd().split("\n");
  if (status !== 0 || worktree === undefined || common === undefined || rest.length > 0) {
    throw new Error(
      `git rev-parse gave no worktree and common directory (exit ${String(status)}): ${stderr}${stdout}`,
    );
  }
  return { project: basename(common.replace(/\/\.git$/, "")), worktree };
}

/** `jj workspace root`. Undefined when there is no jj or the directory is in no jj workspace (RV-042 F-29). */
function jjWorkspaceRoot(limit: number, env: NodeJS.ProcessEnv): string | undefined {
  let answer: Answer;
  try {
    answer = ask("jj", ["workspace", "root"], limit, env);
  } catch (error) {
    if (isError(error, "ENOENT")) {
      return undefined;
    }
    throw error;
  }
  const { stdout, stderr, status } = answer;
  if (status !== 0 && stderr.startsWith("Error: There is no jj repo")) {
    return undefined;
  }
  const root = stdout.replace(/\n$/, "");
  if (status !== 0 || !root.startsWith("/") || /\p{Cc}/u.test(root)) {
    throw new Error(
      `jj workspace root gave no single absolute path (exit ${String(status)}): ${stderr}${stdout}`,
    );
  }
  return root;
}

/**
 * The jj workspace that holds the current directory, and its project: the basename of the main workspace, which is the
 * grandparent of the repository that `.jj/repo` leads to (RV-042 F-30).
 */
function jjProjectAndWorktree(
  limit: number,
  env: NodeJS.ProcessEnv,
): { project: string; worktree: string } | undefined {
  const worktree = jjWorkspaceRoot(limit, env);
  if (worktree === undefined) {
    return undefined;
  }
  let repository: string;
  try {
    repository = realpathSync(repositoryPath(worktree));
    if (!statSync(repository).isDirectory()) {
      throw new Error(`${repository} is not a directory`);
    }
  } catch (error) {
    throw new Error(`${worktree}/.jj/repo leads to no repository directory: ${describe(error)}`);
  }
  return { project: basename(dirname(dirname(repository))), worktree };
}

/** What `<WORKTREE>/.jj/repo` names: itself, or the path in the file, relative to `.jj` and not to the current directory. */
function repositoryPath(worktree: string): string {
  const pointer = `${worktree}/.jj/repo`;
  if (statSync(pointer).isDirectory()) {
    return pointer;
  }
  const target = readFileSync(pointer, "utf8");
  if (target === "") {
    throw new Error("the file is empty");
  }
  return resolve(dirname(pointer), target);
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

/** The broker's rule for a harness name (broker/core/registration.lisp). */
function isHarnessName(name: string): boolean {
  return /^[a-z][a-z0-9-]{0,31}$/.test(name);
}

/** The rules of `parse-registration` (broker/core/registration.lisp) that the launcher can break. */
function checkAgainstBroker(fields: { harness: string; project: string; worktree: string }): void {
  if (!isHarnessName(fields.harness)) {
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

function without(environment: NodeJS.ProcessEnv, names: string[]): NodeJS.ProcessEnv {
  return Object.fromEntries(Object.entries(environment).filter(([name]) => !names.includes(name)));
}

function isError(error: unknown, code: string): boolean {
  return error instanceof Error && "code" in error && error.code === code;
}

function describe(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

function oneLine(text: string): string {
  return text.replaceAll(/\s+/g, " ").trim();
}

/** One line on standard error. One that cannot be written must not hold up the harness. */
function complain(message: string): void {
  try {
    writeSync(2, `${oneLine(message)}\n`);
  } catch {
    // Nobody is listening.
  }
}

if (import.meta.main) {
  process.exitCode = main(process.argv.slice(2));
}
