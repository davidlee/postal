/** Connecting, reconnecting, matching answers to requests. */
import { randomUUID } from "node:crypto";
import { Socket } from "node:net";
import { LINE_LIMIT, lineSplitter } from "./lines.ts";
import {
  adapterHello,
  buildRequest,
  isConversation,
  messageLine,
  readMessage,
  unknownTypeAnswer,
  wakeResult,
  type Answer,
  type EventMessage,
  type Request,
  type RequestFields,
  type RequestType,
  type Wake,
  type WakeOutcome,
  type WakeRequest,
} from "./protocol.ts";

/** In milliseconds. */
export interface Times {
  /** From a failed or lost connection to the next attempt. */
  retry: number;
  /** From a request to its failure, however often the connection is lost in between. */
  answer: number;
}

export const DEFAULT_TIMES: Times = { retry: 500, answer: 10_000 };

const READ_SIZE = 16 * 1024;

/** In milliseconds: how long our lines may wait for a broker that does not read. */
const UNREAD_LIMIT = 300;

export type State = "no-socket" | "connecting" | "connected";

/** Why a request failed without an answer. */
export type Unavailable = "not-sent" | "no-answer";

const UNAVAILABLE: Record<Unavailable, string> = {
  "not-sent": "postal could not be reached, so nothing was done, and trying again is safe",
  "no-answer":
    "postal did not answer in time, and may have done it or not: check postal_status or postal_inbox before sending again",
};

const CLOSED = "the connection to postal is closed";
const TOO_LONG = "too-long: the request has more than 1 MiB";

/** The time limit of a request has passed. Its message begins with the reason, as that of a broker's error does with its code. */
export class PostalUnavailable extends Error {
  override readonly name = "PostalUnavailable";
  readonly reason: Unavailable;

  constructor(reason: Unavailable) {
    super(`${reason}: ${UNAVAILABLE[reason]}`);
    this.reason = reason;
  }
}

/** How a harness is woken. */
export interface Waker {
  /** Goes into the hello. */
  needs: Wake;
  /** The ID is that of the hint in the broker's log, another for each wake. */
  wake(conversation: string | undefined, id: string): Promise<WakeOutcome>;
}

/**
 * Without `limit`, in milliseconds, the sender's own holds. A request is sent again after a lost connection unless
 * `retransmit` is false.
 */
export type SendRequest = <T extends RequestType>(
  type: T,
  fields: RequestFields<T>,
  limit?: number,
  options?: { retransmit?: boolean },
) => Promise<object>;

export interface Client {
  /**
   * Sends one request, with one ID for the whole wait, also after a reconnect, and gives the value of its result. Fails
   * with `code: message` for an error of the broker, with `PostalUnavailable` after the time limit, and at once without
   * a socket, after `close`, and for a request too long for a line. One that has failed is never sent again.
   */
  request: SendRequest;
  close(): Promise<void>;
}

export interface Adapter extends Client {
  reportConversation(conversation: string): Promise<void>;
}

/** False when the harness was started without this variable, or with a blank one (DEC-003). */
export function isSet(variable: string | undefined): variable is string {
  return variable !== undefined && variable.trim() !== "";
}

/**
 * Reads what has arrived before a failed write ends it. A broker may answer and close while we still write. Node would
 * then close the socket at once, and the answer would be lost.
 */
class PatientSocket extends Socket {
  #patient = true;

  override destroy(error?: Error): this {
    const failedWrite = error !== undefined && "syscall" in error && error.syscall === "write";
    if (!failedWrite || !this.#patient) {
      return super.destroy(error);
    }
    this.#patient = false;
    // Twice, because the first one may run before the next read.
    setImmediate(() => {
      setImmediate(() => {
        super.destroy(error);
      });
    });
    return this;
  }
}

/** One connection to the broker, also used by `report.ts`. */
export interface Connection {
  /** Only after `onAccepted`. */
  send(request: Request): void;
  /** Ends it at once. `onEnd` is still called. */
  close(): void;
  /** Lets the process end while the connection is open. */
  unref(): void;
  pause(): void;
  resume(): void;
}

async function outcomeOf(waker: Waker, { id, conversation }: WakeRequest): Promise<WakeOutcome> {
  try {
    return await waker.wake(conversation, id);
  } catch (error) {
    return { outcome: "uncertain", reason: error instanceof Error ? error.message : String(error) };
  }
}

async function answerToWake(request: WakeRequest, waker: Waker | undefined): Promise<Answer> {
  const { id } = request;
  return waker === undefined
    ? unknownTypeAnswer({ type: "unknown", id, name: "wake" })
    : wakeResult(id, await outcomeOf(waker, request));
}

/** Connects and says `hello`. Never throws: whatever fails leads to `onEnd`, which is called once, and never before this returns. */
export function openConnection(
  socketPath: string,
  hello: Request,
  events: {
    /** The broker accepted the `hello`. */
    onAccepted: () => void;
    /** An answer after that. */
    onAnswer: (answer: Answer) => void;
    onEnd: () => void;
    /** Without one, the answer to a wake is `unknown-type`. */
    waker?: Waker | undefined;
    onEvent?: ((event: EventMessage) => void) | undefined;
  },
): Connection {
  let accepted = false;
  let unread: NodeJS.Timeout | undefined;
  // What the system has not taken yet keeps the process alive, also after `unref`. So a broker that reads nothing may
  // not hold it for long.
  const endIfUnread = (): void => {
    unread = undefined;
    if (socket.writableLength > 0) {
      socket.destroy();
    }
  };
  const write = (message: Request | Answer): void => {
    socket.write(messageLine(message));
    if (!socket.connecting && socket.writableLength > 0) {
      unread ??= setTimeout(endIfUnread, UNREAD_LIMIT).unref();
    }
  };
  const takeAnswer = (answer: Answer): void => {
    if (accepted) {
      events.onAnswer(answer);
    } else if (answer.type === "result" && answer.id === hello.id) {
      accepted = true;
      events.onAccepted();
    } else if (answer.type === "error" && (answer.id === hello.id || answer.id === null)) {
      socket.destroy();
    }
  };
  const answerWake = async (wake: WakeRequest): Promise<void> => {
    const answer = await answerToWake(wake, events.waker);
    // The broker has given up a wake whose connection has gone.
    if (!socket.destroyed) {
      write(answer);
    }
  };
  const takeLine = (line: string): void => {
    if (socket.destroyed) {
      return; // The rest of a part whose beginning ended the connection.
    }
    const message = readMessage(line);
    if (message === undefined) {
      socket.destroy();
    } else if (message.type === "unknown") {
      write(unknownTypeAnswer(message));
    } else if (message.type === "event" && events.onEvent !== undefined) {
      events.onEvent(message);
    } else if (message.type === "event") {
      write(unknownTypeAnswer({ type: "unknown", id: null, name: "event" }));
    } else if (message.type === "wake") {
      void answerWake(message);
    } else {
      takeAnswer(message);
    }
  };
  const takePart = lineSplitter(takeLine, () => socket.destroy());
  // After a failed write, a stream gives no more `data` events, but `onread` still gets what has arrived.
  const callback = (count: number, buffer: Uint8Array): boolean => {
    takePart(buffer.subarray(0, count));
    return true;
  };
  const socket = new PatientSocket({ onread: { buffer: Buffer.alloc(READ_SIZE), callback } });
  socket.on("error", () => undefined); // `close` follows.
  socket.on("close", () => {
    events.onEnd();
  });
  socket.connect({ path: socketPath }); // A plain text such as "8080" would be a TCP port.
  write(hello);

  return {
    send: write,
    close: (): void => void socket.destroy(),
    unref: (): void => void socket.unref(),
    pause: (): void => void socket.pause(),
    resume: (): void => void socket.resume(),
  };
}

/** Node ends a process for a rejection that nobody looks at. The harness may ignore this one. */
function harmless<T>(promise: Promise<T>): Promise<T> {
  promise.catch(() => undefined);
  return promise;
}

function rejected(message: string): Promise<never> {
  return harmless(Promise.reject(new Error(message)));
}

type Outcome = { ok: true; value: object } | { ok: false; error: Error };

interface Waiting {
  request: Request;
  sent: boolean;
  retransmit: boolean;
  settle: (outcome: Outcome) => void;
}

/** Requests without an answer, in the order in which they were made. */
export class WaitingRequests {
  readonly #waiting = new Map<string, Waiting>();
  readonly #hold: boolean;

  /** With `hold`, each request's time limit keeps the process alive until the request settles. */
  constructor({ hold = false } = {}) {
    this.#hold = hold;
  }

  add(
    request: Request,
    connection: Connection | undefined,
    limit: number,
    retransmit = true,
  ): Promise<object> {
    return new Promise((resolve, reject) => {
      const settle = (outcome: Outcome): void => {
        clearTimeout(timer);
        this.#waiting.delete(request.id);
        if (outcome.ok) {
          resolve(outcome.value);
        } else {
          reject(outcome.error);
        }
      };
      const entry: Waiting = {
        request,
        sent: false,
        retransmit,
        settle,
      };
      const timer = setTimeout(() => {
        const reason: Unavailable = entry.sent ? "no-answer" : "not-sent";
        settle({ ok: false, error: new PostalUnavailable(reason) });
      }, limit);
      if (!this.#hold) {
        timer.unref();
      }
      this.#waiting.set(request.id, entry);
      if (connection !== undefined) {
        this.#write(entry, connection);
      }
    });
  }

  /** The one place that marks a request sent. */
  #write(entry: Waiting, connection: Connection): void {
    entry.sent = true;
    connection.send(entry.request);
  }

  /** Does nothing for an answer to a request that has failed, or that never was. */
  take(answer: Answer): void {
    const outcome: Outcome =
      answer.type === "error"
        ? { ok: false, error: new Error(`${answer.code}: ${answer.message}`) }
        : { ok: true, value: answer.value };
    this.#waiting.get(answer.id ?? "")?.settle(outcome);
  }

  failAll(error: Error): void {
    for (const { settle } of this.#waiting.values()) {
      settle({ ok: false, error });
    }
  }

  /** Fails each written request that may not be sent again. */
  lose(): void {
    for (const entry of this.#waiting.values()) {
      if (entry.sent && !entry.retransmit) {
        entry.settle({ ok: false, error: new PostalUnavailable("no-answer") });
      }
    }
  }

  sendAll(connection: Connection): void {
    this.lose();
    for (const entry of this.#waiting.values()) {
      this.#write(entry, connection);
    }
  }
}

function reportThrough(send: SendRequest, conversation: string): Promise<void> {
  if (!isConversation(conversation)) {
    // The broker would refuse it, and one that is too long for a line would cost the connection.
    return Promise.reject(new Error("a conversation has 1 to 200 characters, no control ones"));
  }
  return send("report-conversation", { conversation }).then(() => undefined);
}

function tooLong(request: Request): boolean {
  return Buffer.byteLength(messageLine(request)) - 1 > LINE_LIMIT;
}

/** An adapter whose every call fails with REASON. */
function withoutSocket(reason: string, onState?: (state: State) => void): Adapter {
  let closed = false;
  queueMicrotask(() => {
    if (!closed) {
      onState?.("no-socket");
    }
  });
  const fail = (): Promise<never> => rejected(reason);
  return {
    request: fail,
    reportConversation: fail,
    close: (): Promise<void> => {
      closed = true;
      return Promise.resolve();
    },
  };
}

/** What each hello of one adapter says. */
function newIdentity(
  run: string,
  waker: Waker | undefined,
): Omit<Parameters<typeof adapterHello>[0], "id"> {
  const started = Math.round(performance.timeOrigin);
  return { run, instance: randomUUID(), started, wake: waker?.needs };
}

/** Connects in the background, or in the foreground so that a waiting request holds the process. */
export function connectClient(
  options: {
    socketPath: string;
    hello: () => Request;
    waker?: Waker | undefined;
    onState?: ((state: State) => void) | undefined;
    onEvent?: ((event: EventMessage) => void) | undefined;
    foreground?: boolean;
  },
  times: Times = DEFAULT_TIMES,
): Client {
  const { socketPath, hello, waker, onState, onEvent, foreground = false } = options;
  const waiting = new WaitingRequests({ hold: foreground });
  let state: State = "connecting";
  let closed = false;
  let connection: Connection;
  let timer: NodeJS.Timeout; // Limits the hello, or waits for the next attempt.
  // Last in each event, so that `onState` may use the client.
  const enter = (next: State): void => {
    if (next !== state) {
      state = next;
      onState?.(next);
    }
  };
  const connect = (): void => {
    connection = openConnection(socketPath, hello(), {
      onAccepted: () => {
        clearTimeout(timer);
        waiting.sendAll(connection);
        enter("connected");
      },
      onAnswer: (answer) => {
        waiting.take(answer);
      },
      onEnd: () => {
        clearTimeout(timer);
        waiting.lose();
        if (!closed) {
          timer = setTimeout(connect, times.retry).unref();
          enter("connecting");
        }
      },
      waker,
      onEvent,
    });
    connection.unref();
    timer = setTimeout(() => {
      connection.close();
    }, times.answer).unref();
  };
  connect();
  // Not before this function has returned, so that the first call, too, may use the client.
  queueMicrotask(() => {
    if (!closed) {
      onState?.(state);
    }
  });
  const request: SendRequest = (type, fields, limit = times.answer, requestOptions) => {
    if (closed) {
      return rejected(CLOSED);
    }
    const message = buildRequest(type, randomUUID(), fields);
    if (tooLong(message)) {
      return rejected(TOO_LONG);
    }
    const to = state === "connected" ? connection : undefined;
    return harmless(waiting.add(message, to, limit, requestOptions?.retransmit));
  };
  return {
    request,
    close: (): Promise<void> => {
      closed = true;
      clearTimeout(timer);
      connection.close();
      waiting.failAll(new Error(CLOSED));
      return Promise.resolve();
    },
  };
}

/** Connects in the background. Never throws because postal is missing. */
export function connectAdapter(
  options: {
    socketPath: string | undefined; // POSTAL_SOCKET; undefined or blank means no socket (DEC-003)
    run: string | undefined; // POSTAL_RUN; without it there is no connection either
    waker?: Waker;
    onState?: (state: State) => void;
  },
  times: Times = DEFAULT_TIMES,
): Adapter {
  const { socketPath, run, waker, onState } = options;
  if (!isSet(socketPath)) {
    return withoutSocket("no socket for postal", onState);
  }
  if (!isSet(run)) {
    return withoutSocket("postal: POSTAL_RUN is missing; no messaging", onState);
  }

  const identity = newIdentity(run, waker);
  const client = connectClient(
    {
      socketPath,
      hello: () => adapterHello({ id: randomUUID(), ...identity }),
      waker,
      onState,
      foreground: false,
    },
    times,
  );
  return {
    request: client.request,
    reportConversation: (conversation) => harmless(reportThrough(client.request, conversation)),
    close: (): Promise<void> => client.close(),
  };
}
