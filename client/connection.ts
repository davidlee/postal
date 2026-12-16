/** Connecting, reconnecting, matching answers to requests. */
import { randomUUID } from "node:crypto";
import { Socket } from "node:net";
import { lineSplitter } from "./lines.ts";
import {
  adapterHello,
  conversationReport,
  isConversation,
  messageLine,
  readMessage,
  unknownTypeAnswer,
  type Answer,
  type ErrorAnswer,
  type Request,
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

export interface Adapter {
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
  const write = (message: Request | ErrorAnswer): void => {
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
function harmless(promise: Promise<void>): Promise<void> {
  promise.catch(() => undefined);
  return promise;
}

/** Requests without an answer, in the order in which they were made. */
class WaitingRequests {
  readonly #limit: number;
  readonly #waiting = new Map<string, { request: Request; settle: (error?: Error) => void }>();

  constructor(limit: number) {
    this.#limit = limit;
  }

  add(request: Request): Promise<void> {
    return new Promise((resolve, reject) => {
      const settle = (error?: Error): void => {
        clearTimeout(timer);
        this.#waiting.delete(request.id);
        if (error === undefined) {
          resolve();
        } else {
          reject(error);
        }
      };
      const timer = setTimeout(() => {
        settle(new Error("no answer from postal in time"));
      }, this.#limit).unref();
      this.#waiting.set(request.id, { request, settle });
    });
  }

  /** Does nothing for an answer to a request that has failed, or that never was. */
  take(answer: Answer): void {
    const error =
      answer.type === "error" ? new Error(`${answer.code}: ${answer.message}`) : undefined;
    this.#waiting.get(answer.id ?? "")?.settle(error);
  }

  failAll(error: Error): void {
    for (const { settle } of this.#waiting.values()) {
      settle(error);
    }
  }

  sendAll(connection: Connection): void {
    for (const { request } of this.#waiting.values()) {
      connection.send(request);
    }
  }
}

function withoutSocket(onState?: (state: State) => void): Adapter {
  let closed = false;
  queueMicrotask(() => {
    if (!closed) {
      onState?.("no-socket");
    }
  });
  return {
    reportConversation: () => harmless(Promise.reject(new Error("no socket for postal"))),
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
  if (!isSet(socketPath) || !isSet(run)) {
    return withoutSocket(onState);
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

  const report = (conversation: string): Promise<void> => {
    if (closed) {
      return Promise.reject(new Error("the connection to postal is closed"));
    }
    if (!isConversation(conversation)) {
      // The broker would refuse it, and one that is too long for a line would cost the connection.
      return Promise.reject(new Error("a conversation has 1 to 200 characters, no control ones"));
    }
    const request = conversationReport({ id: randomUUID(), conversation });
    const answered = waiting.add(request);
    if (state === "connected") {
      connection.send(request);
    }
    return answered;
  };
  return {
    reportConversation: (conversation) => harmless(report(conversation)),
    close: (): Promise<void> => {
      closed = true;
      clearTimeout(timer);
      connection.close();
      waiting.failAll(new Error("the connection to postal is closed"));
      return Promise.resolve();
    },
  };
}
