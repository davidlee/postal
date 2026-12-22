/** Helpers for the client's tests: a small fake broker, and child processes. */
import assert from "node:assert/strict";
import { type ChildProcess, spawn } from "node:child_process";
import { mkdtemp, rename, rm } from "node:fs/promises";
import { createServer, type Socket } from "node:net";
import { join } from "node:path";
import type { Readable } from "node:stream";
import type { TestContext } from "node:test";
import { isJsonObject } from "./protocol.ts";

/** In milliseconds. Long, for a busy machine: only a test that fails waits for it. */
const LIMIT = 8000;

/** A message as the fake broker reads and writes it. The client's own types would hide its mistakes. */
export type Message = Record<string, unknown>;

function parseMessage(line: string): Message {
  const value: unknown = JSON.parse(line);
  assert.ok(isJsonObject(value), line);
  return value;
}

/** What `promise` gives, or a failure that names what did not happen. Its timer also keeps the test's process alive. */
export async function within<T>(promise: Promise<T>, what: string): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const late = new Promise<never>((_resolve, reject) => {
    timer = setTimeout(() => {
      reject(new Error(`waited too long: ${what}`));
    }, LIMIT);
  });
  try {
    return await Promise.race([promise, late]);
  } finally {
    clearTimeout(timer);
  }
}

export function sleep(milliseconds: number): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, milliseconds);
  });
}

/** Things that arrive one by one, for tests that wait for the next one. */
export class Arrivals<T> {
  count = 0;
  taken = 0;
  readonly #waiting: T[] = [];
  readonly #takers: ((item: T) => void)[] = [];

  put(item: T): void {
    this.count += 1;
    const take = this.#takers.shift();
    if (take === undefined) {
      this.#waiting.push(item);
    } else {
      take(item);
    }
  }

  next(what: string): Promise<T> {
    this.taken += 1;
    const item = this.#waiting.shift();
    const promise = new Promise<T>((resolve) => {
      if (item === undefined) {
        this.#takers.push(resolve);
      } else {
        resolve(item);
      }
    });
    return within(promise, what);
  }
}

/** The broker's side of one connection. */
export class FakeConnection {
  /** Resolves when the connection is gone, whoever ended it. */
  readonly ended: Promise<void>;
  readonly #socket: Socket;
  readonly #messages = new Arrivals<Message>();

  constructor(socket: Socket) {
    this.#socket = socket;
    this.ended = new Promise((resolve) => {
      socket.on("close", () => {
        resolve();
      });
    });
    socket.on("error", () => undefined); // `close` follows.
    let rest = "";
    socket.setEncoding("utf8").on("data", (part: string) => {
      const lines = (rest + part).split("\n");
      rest = lines.pop() ?? "";
      for (const line of lines) {
        this.#messages.put(parseMessage(line));
      }
    });
  }

  /** How many messages have arrived, also those that the test has taken. */
  get received(): number {
    return this.#messages.count;
  }

  message(): Promise<Message> {
    return this.#messages.next("a message from the client");
  }

  /** Reads the hello and accepts it. */
  async accept(): Promise<Message> {
    const hello = await this.message();
    this.answer(hello);
    return hello;
  }

  answer(request: Message, value: object = {}): void {
    this.send({ type: "result", id: request["id"], value });
  }

  refuse(request: Message, code: string): void {
    this.send({ type: "error", id: request["id"], code, message: "the fake broker refuses" });
  }

  send(message: Message): void {
    this.sendText(`${JSON.stringify(message)}\n`);
  }

  sendText(text: string): void {
    this.sendOctets(Buffer.from(text));
  }

  sendOctets(octets: Uint8Array): void {
    this.#socket.write(octets);
  }

  /**
   * Writes lines one at a time, yielding between writes. Destroys the socket and resolves `"bound"`
   * once `unreadLimit` octets wait unread; resolves `"exhausted"` when the lines run out.
   */
  /**
   * Writes LINES as a subscriber's broker would. When UNREAD_LIMIT octets wait unread and do not drain within
   * PATIENCE milliseconds, it closes the connection, as the broker's bound does: "bound". A reader that keeps
   * reading, however slowly, gets every line: "exhausted".
   */
  async publish(
    lines: Iterable<string>,
    { unreadLimit, patience = 500 }: { unreadLimit: number; patience?: number },
  ): Promise<"bound" | "exhausted"> {
    for (const line of lines) {
      this.sendText(line.endsWith("\n") ? line : `${line}\n`);
      if (this.#socket.writableLength >= unreadLimit && !(await this.#drained(patience))) {
        this.#socket.destroy();
        return "bound";
      }
    }
    return "exhausted";
  }

  #drained(patience: number): Promise<boolean> {
    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        this.#socket.off("drain", onDrain);
        resolve(false);
      }, patience);
      const onDrain = (): void => {
        clearTimeout(timer);
        resolve(true);
      };
      this.#socket.once("drain", onDrain);
    });
  }

  /** Reads nothing more. */
  pause(): void {
    this.#socket.pause();
  }

  end(): void {
    this.#socket.destroySoon();
  }
}

/** Listens on a socket of its own, which is gone after the test. */
export class FakeBroker {
  readonly socketPath: string;
  readonly #connections = new Arrivals<FakeConnection>();
  readonly #sockets = new Set<Socket>();
  readonly #server = createServer((socket) => {
    this.#sockets.add(socket);
    this.#connections.put(new FakeConnection(socket));
  });

  constructor(socketPath: string) {
    this.socketPath = socketPath;
  }

  /** How many connections there have been. */
  get accepted(): number {
    return this.#connections.count;
  }

  connection(): Promise<FakeConnection> {
    return this.#connections.next("a connection");
  }

  async start(): Promise<void> {
    await rm(this.socketPath, { force: true });
    await new Promise<void>((resolve) => {
      this.#server.listen(this.socketPath, resolve);
    });
  }

  /** Ends every connection. The file stays with `leaveFile`, as after a crash, and nobody listens there. */
  async stop({ leaveFile = false } = {}): Promise<void> {
    const aside = `${this.socketPath}~`;
    if (leaveFile) {
      await rename(this.socketPath, aside); // Node would delete it.
    }
    for (const socket of this.#sockets) {
      socket.destroy();
    }
    await new Promise<void>((resolve) => {
      this.#server.close(() => {
        resolve();
      });
    });
    if (leaveFile) {
      await rename(aside, this.socketPath);
    }
  }
}

/** A path below a directory of its own: short enough for a socket, and free. */
export async function freeSocketPath(t: TestContext): Promise<string> {
  const directory = await mkdtemp("/tmp/postal-client-");
  t.after(() => rm(directory, { recursive: true, force: true }));
  return join(directory, "s");
}

export async function startBroker(t: TestContext): Promise<FakeBroker> {
  const broker = new FakeBroker(await freeSocketPath(t));
  t.after(() => broker.stop());
  await broker.start();
  return broker;
}

export interface Ended {
  /** Null when a signal ended it. */
  code: number | null;
  output: string;
}

interface Start {
  environment?: Record<string, string>;
  /** Written to standard input, which then closes. Until a promise gives it, the input stays open. */
  input?: string | Promise<string>;
  /** A descriptor for standard output, in place of a pipe. `output` then holds standard error only. */
  stdout?: number;
  /** In milliseconds, for the watchdog. */
  limit?: number;
}

export interface SpawnOptions {
  environment?: Record<string, string>;
  /** In milliseconds, for the watchdog. */
  limit?: number;
  /** Leave standard output unread until `drain()`. */
  withheld?: boolean;
}

interface NodeOptions {
  environment?: Record<string, string>;
  limit?: number;
  stdin?: boolean;
  stdout?: number;
}

function startNode(
  t: TestContext,
  args: readonly string[],
  { environment = {}, limit = LIMIT, stdin = false, stdout }: NodeOptions,
): ChildProcess {
  const child = spawn(process.execPath, args, {
    cwd: import.meta.dirname, // For imports such as "./report.ts".
    env: environment,
    stdio: [stdin ? "pipe" : "ignore", stdout ?? "pipe", "pipe"],
    timeout: limit,
    killSignal: "SIGKILL",
  });
  t.after(() => {
    child.kill("SIGKILL");
  });
  return child;
}

function endedWhen(child: ChildProcess, output: () => string): Promise<Ended> {
  return new Promise((resolve, reject) => {
    child.on("error", reject);
    child.on("close", (code) => {
      resolve({ code, output: output() });
    });
  });
}

function collect(stream: Readable, take: (part: string) => void): void {
  stream.setEncoding("utf8").on("data", take);
}

/** Runs Node in a process of its own, which is killed if it does not end by itself. */
export function runNode(
  t: TestContext,
  args: readonly string[],
  { environment = {}, input = "", stdout, limit = LIMIT }: Start = {},
): Promise<Ended> {
  const child = startNode(t, args, {
    environment,
    limit,
    stdin: true,
    ...(stdout === undefined ? {} : { stdout }),
  });
  const stdin = child.stdin;
  assert.ok(stdin !== null, "standard input is a pipe");
  stdin.on("error", () => undefined); // It may end without reading.
  void Promise.resolve(input).then((text) => stdin.end(text));
  let output = "";
  for (const stream of [child.stdout, child.stderr]) {
    if (stream !== null) {
      collect(stream, (part) => {
        output += part;
      });
    }
  }
  return endedWhen(child, () => output);
}

/** A spawned Node process whose standard output is read line by line. */
export class Child {
  /** Standard output's complete lines, without their newlines. */
  readonly lines = new Arrivals<string>();
  /** Resolves when it ends. `output` holds standard error only. */
  readonly ended: Promise<Ended>;
  readonly #process: ChildProcess;
  readonly #stdout: Readable;
  #rest = "";

  constructor(t: TestContext, args: readonly string[], options: SpawnOptions = {}) {
    const { environment = {}, limit = LIMIT, withheld = false } = options;
    const child = startNode(t, args, { environment, limit });
    const stdout = child.stdout;
    const stderr = child.stderr;
    assert.ok(stdout !== null, "standard output is a pipe");
    assert.ok(stderr !== null, "standard error is a pipe");
    this.#process = child;
    this.#stdout = stdout;
    stdout.on("error", () => undefined);
    collect(stdout, (part) => {
      this.#take(part);
    });
    if (withheld) {
      stdout.pause();
    }
    let output = "";
    collect(stderr, (part) => {
      output += part;
    });
    this.ended = endedWhen(child, () => output);
  }

  /** The next complete line of standard output, without its newline. */
  line(): Promise<string> {
    return this.lines.next("a line from the child");
  }

  /** Stops reading standard output until `drain()`. */
  withhold(): void {
    this.#stdout.pause();
  }

  drain(): void {
    this.#stdout.resume();
  }

  /** Ends the read end: the child's next write to standard output fails with EPIPE. */
  closeStdout(): void {
    this.#stdout.destroy();
  }

  signal(name: NodeJS.Signals): void {
    this.#process.kill(name);
  }

  #take(part: string): void {
    const lines = (this.#rest + part).split("\n");
    this.#rest = lines.pop() ?? "";
    for (const line of lines) {
      this.lines.put(line);
    }
  }
}

/** Spawns Node with standard output read line by line; killed after the test like `runNode`. */
export function spawnNode(
  t: TestContext,
  args: readonly string[],
  options: SpawnOptions = {},
): Child {
  return new Child(t, args, options);
}

/** Runs TypeScript with `runNode`. */
export function runScript(
  t: TestContext,
  source: string,
  environment: Record<string, string> = {},
  limit?: number,
): Promise<Ended> {
  return runNode(t, ["--input-type=module-typescript", "--eval", source], {
    environment,
    ...(limit === undefined ? {} : { limit }),
  });
}
