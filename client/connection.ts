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
  type Answer,
  type Request,
  type RequestFields,
  type RequestType,
  type Wake,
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

export interface Adapter {
  /**
   * Sends one request, with one ID for the whole wait, also after a reconnect, and gives the value of its result. Fails
   * with `code: message` for an error of the broker, with `PostalUnavailable` after the time limit, and at once without
   * a socket, after `close`, and for a request too long for a line.
   */
  request<T extends RequestType>(type: T, fields: RequestFields<T>): Promise<object>;
  reportConversation(conversation: string): Promise<void>;
  close(): Promise<void>;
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
  const takeLine = (line: string): void => {
    if (socket.destroyed) {
      return; // The rest of a part whose beginning ended the connection.
    }
    const message = readMessage(line);
    if (message === undefined) {
      socket.destroy();
    } else if (message.type === "unknown") {
      write(unknownTypeAnswer(message));
    } else if (message.type === "wake") {
      // No waker yet.
      write(unknownTypeAnswer({ type: "unknown", id: message.id, name: "wake" }));
    } else {
      takeAnswer(message);
    }
  };
  const takePart = lineSplitter(takeLine, () => {
    socket.destroy();
  });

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
    close: (): void => {
      socket.destroy();
    },
    unref: (): void => {
      socket.unref();
    },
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
  settle: (outcome: Outcome) => void;
}

/** Requests without an answer, in the order in which they were made. */
class WaitingRequests {
  readonly #limit: number;
  readonly #waiting = new Map<string, Waiting>();

  constructor(limit: number) {
    this.#limit = limit;
  }

  add(request: Request, connection: Connection | undefined): Promise<object> {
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
      const entry: Waiting = { request, sent: false, settle };
      const timer = setTimeout(() => {
        const reason: Unavailable = entry.sent ? "no-answer" : "not-sent";
        settle({ ok: false, error: new PostalUnavailable(reason) });
      }, this.#limit).unref();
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

  sendAll(connection: Connection): void {
    for (const entry of this.#waiting.values()) {
      this.#write(entry, connection);
    }
  }
}

type SendRequest = <T extends RequestType>(type: T, fields: RequestFields<T>) => Promise<object>;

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

/** Connects in the background. Never throws because postal is missing. */
export function connectAdapter(
  options: {
    socketPath: string | undefined; // POSTAL_SOCKET; undefined or blank means no socket (DEC-003)
    run: string | undefined; // POSTAL_RUN; without it there is no connection either
    wake?: Wake;
    onState?: (state: State) => void;
  },
  times: Times = DEFAULT_TIMES,
): Adapter {
  const { socketPath, run, wake, onState } = options;
  if (!isSet(socketPath)) {
    return withoutSocket("no socket for postal", onState);
  }
  if (!isSet(run)) {
    return withoutSocket("postal: POSTAL_RUN is missing; no messaging", onState);
  }

  const started = Math.round(performance.timeOrigin);
  const identity = { run, instance: randomUUID(), started, wake };
  const waiting = new WaitingRequests(times.answer);
  let state: State = "connecting";
  let closed = false;
  let connection: Connection;
  let timer: NodeJS.Timeout; // Limits the hello, or waits for the next attempt.

  // Last in each event, so that `onState` may use the adapter.
  const enter = (next: State): void => {
    if (next !== state) {
      state = next;
      onState?.(next);
    }
  };
  const connect = (): void => {
    connection = openConnection(socketPath, adapterHello({ id: randomUUID(), ...identity }), {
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
        if (!closed) {
          timer = setTimeout(connect, times.retry).unref();
          enter("connecting");
        }
      },
    });
    connection.unref();
    timer = setTimeout(() => {
      connection.close();
    }, times.answer).unref();
  };
  connect();
  // Not before this function has returned, so that the first call, too, may use the adapter.
  queueMicrotask(() => {
    if (!closed) {
      onState?.(state);
    }
  });

  const request = <T extends RequestType>(type: T, fields: RequestFields<T>): Promise<object> => {
    if (closed) {
      return rejected(CLOSED);
    }
    const message = buildRequest(type, randomUUID(), fields);
    if (tooLong(message)) {
      return rejected(TOO_LONG);
    }
    return harmless(waiting.add(message, state === "connected" ? connection : undefined));
  };
  return {
    request,
    reportConversation: (conversation) => harmless(reportThrough(request, conversation)),
    close: (): Promise<void> => {
      closed = true;
      clearTimeout(timer);
      connection.close();
      waiting.failAll(new Error(CLOSED));
      return Promise.resolve();
    },
  };
}
