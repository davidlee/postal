/** Helpers for the client's tests: a small fake broker, and child processes. */
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, rename, rm } from "node:fs/promises";
import { createServer, type Socket } from "node:net";
import { join } from "node:path";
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

/** Runs Node in a process of its own, which is killed if it does not end by itself. */
export function runNode(
  t: TestContext,
  args: readonly string[],
  { environment = {}, input = "", stdout, limit = LIMIT }: Start = {},
): Promise<Ended> {
  const child = spawn(process.execPath, args, {
    cwd: import.meta.dirname, // For imports such as "./report.ts".
    env: environment,
    stdio: ["pipe", stdout ?? "pipe", "pipe"],
    timeout: limit,
    killSignal: "SIGKILL",
  });
  t.after(() => child.kill("SIGKILL"));
  const stdin = child.stdin;
  assert.ok(stdin !== null, "standard input is a pipe");
  stdin.on("error", () => undefined); // It may end without reading.
  void Promise.resolve(input).then((text) => stdin.end(text));
  let output = "";
  for (const stream of [child.stdout, child.stderr]) {
    if (stream !== null) {
      stream.setEncoding("utf8").on("data", (part: string) => {
        output += part;
      });
    }
  }
  return new Promise((resolve, reject) => {
    child.on("error", reject);
    child.on("close", (code) => {
      resolve({ code, output });
    });
  });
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
